# Copyright (c) 2026, PostgreSQL Global Development Group
#
# Promote a standby that has received, but not replayed, WAL that truncates
# a table while its summarizer waits for WAL.  Check that old and new
# timeline summaries meet at the switch point.
#
# Verify that incremental backups restore the expected rows using summaries
# of replayed WAL.  Then simulate an older release's summary containing an
# unreplayed truncation and verify that restoration still succeeds.

use strict;
use warnings FATAL => 'all';
use File::Copy;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $mode = $ENV{PG_TEST_PG_COMBINEBACKUP_MODE} || '--copy';

my $primary = PostgreSQL::Test::Cluster->new('primary');
$primary->init(allows_streaming => 1);
$primary->append_conf('postgresql.conf', <<EOF);
summarize_wal = on
autovacuum = off
EOF
$primary->start;

# Use uncompressed inline rows large enough to fit only one per heap page.
my $block_size = $primary->safe_psql('postgres', 'SHOW block_size');
my $pad_size = $block_size / 2;
$primary->safe_psql('postgres', <<EOF);
CREATE TABLE t (id int, pad text STORAGE PLAIN);
INSERT INTO t SELECT g, repeat('x', $pad_size) FROM generate_series(1, 4) g;
VACUUM t;
EOF
$primary->backup('full');
my $full_path = $primary->backup_dir . '/full';

# Generate changes that the standby will replay before promotion.
$primary->safe_psql('postgres', "UPDATE t SET pad = pad || 'o' WHERE id > 2");
$primary->safe_psql('postgres',
	"INSERT INTO t VALUES (5, repeat('x', $pad_size))");

# A checkpoint creates a summary boundary.  Generate WAL after it before
# setting the recovery target.
$primary->safe_psql('postgres', 'CHECKPOINT');
$primary->safe_psql('postgres', 'CREATE TABLE marker ()');
my $target_lsn = $primary->lsn('flush');

# Truncate the heap to two blocks after the recovery target.
$primary->safe_psql('postgres', 'DELETE FROM t WHERE id > 2');
$primary->safe_psql('postgres', 'VACUUM t');
is( $primary->safe_psql(
		'postgres', "SELECT pg_relation_size('t') / $block_size"),
	'2',
	'VACUUM truncates the heap after the target');

# Create a summary boundary after the truncation.
$primary->safe_psql('postgres', 'CHECKPOINT');
my $end_lsn = $primary->safe_psql('postgres',
	'SELECT redo_lsn FROM pg_control_checkpoint()');

# Pause replay at the recovery target, but receive WAL through the truncation.
# Wait for the summarizer to reach replay and wait for WAL before promotion.
my $standby = PostgreSQL::Test::Cluster->new('standby');
$standby->init_from_backup($primary, 'full', has_streaming => 1);
$standby->append_conf('postgresql.conf', <<EOF);
recovery_target_lsn = '$target_lsn'
recovery_target_inclusive = false
recovery_target_action = 'pause'
EOF
$standby->start;

$standby->poll_query_until('postgres',
	"SELECT pg_get_wal_replay_pause_state() = 'paused'")
  or die "timed out waiting for standby to pause";
$standby->poll_query_until('postgres',
	"SELECT pg_last_wal_receive_lsn() >= '$end_lsn'")
  or die "timed out waiting for standby to receive up to $end_lsn";
$standby->poll_query_until('postgres',
	'SELECT pending_lsn >= pg_last_wal_replay_lsn() FROM pg_get_wal_summarizer_state()'
) or die "timed out waiting for standby to summarize up to replay";
$standby->poll_query_until('postgres',
		"SELECT EXISTS (SELECT FROM pg_stat_activity "
	  . "WHERE backend_type = 'walsummarizer' "
	  . "AND wait_event = 'WalSummarizerWal')")
  or die "timed out waiting for summarizer to wait for WAL";
is( $standby->safe_psql(
		'postgres',
		'SELECT pending_lsn = pg_last_wal_replay_lsn() FROM pg_get_wal_summarizer_state()'
	),
	't',
	'the summarizer stops at the replay position');

# Promotion switches timelines at the end of the last replayed record.
my $switch_lsn = $standby->lsn('replay');
$standby->promote;

# Force a summary boundary so we can check the new timeline's summary.
$standby->safe_psql('postgres', 'CHECKPOINT');

# Old and new timeline summaries must meet at the switch point.
my $result = $standby->poll_query_until('postgres',
		"SELECT EXISTS (SELECT FROM pg_available_wal_summaries() "
	  . "WHERE tli = 2 AND start_lsn = '$switch_lsn')");
ok($result, "summarization resumed on timeline 2 at $switch_lsn");
is( $standby->safe_psql(
		'postgres',
		'SELECT max(end_lsn) FROM pg_available_wal_summaries() WHERE tli = 1'
	),
	$switch_lsn,
	"timeline 1 summaries end at $switch_lsn");

# Wait for the primary to write the summary containing the truncation,
# which we will copy to the standby below.
$primary->poll_query_until('postgres',
		"SELECT EXISTS (SELECT FROM pg_available_wal_summaries() "
	  . "WHERE tli = 1 AND end_lsn >= '$end_lsn')")
  or die "timed out waiting for the primary to summarize up to $end_lsn";
$primary->stop;

# Do not read t on the promoted standby before its backups.  With data
# checksums enabled, setting hint bits could WAL-log pages on the new
# timeline and hide missing block references in the old summaries.

# Take an incremental backup using summaries of replayed WAL only.
# The received WAL containing the truncation has not been replayed.
$standby->command_ok(
	[
		'pg_basebackup', '--no-sync',
		'--pgdata' => $primary->backup_dir . '/incr2',
		'--checkpoint' => 'fast',
		'--incremental' => "$full_path/backup_manifest",
	],
	'incremental backup when a truncation follows the target');

# An older summarizer could include an unreplayed truncation, then move the
# summary's end LSN back to the switch point at promotion.  Simulate this
# by replacing the standby's last old-timeline summary with the primary's
# summary having the same start LSN, keeping the standby's filename.
my $last_start = $standby->safe_psql('postgres',
		'SELECT start_lsn FROM pg_available_wal_summaries() '
	  . 'WHERE tli = 1 ORDER BY end_lsn DESC LIMIT 1');

my $prefix = sprintf '00000001%08s%08s', split(m@/@, $last_start);
my $primary_dir = $primary->data_dir . '/pg_wal/summaries';
my ($primary_summary) =
  grep { /^$prefix[0-9A-F]{16}\.summary$/ } slurp_dir($primary_dir);
die "no summary of the primary starts at $last_start"
  unless defined $primary_summary;

my $standby_summary = sprintf '%s/pg_wal/summaries/%s%08s%08s.summary',
  $standby->data_dir, $prefix, split(m@/@, $switch_lsn);
copy("$primary_dir/$primary_summary", $standby_summary)
  or die
  "could not copy $primary_dir/$primary_summary to $standby_summary: $!";

is( $standby->safe_psql(
		'postgres',
		"SELECT EXISTS (SELECT FROM pg_wal_summary_contents(1, '$last_start', '$switch_lsn') "
		  . "WHERE relfilenode = pg_relation_filenode('t') "
		  . 'AND relforknumber = 0 AND is_limit_block)'),
	't',
	'the summary ending at the switch point records the truncation');

$standby->command_ok(
	[
		'pg_basebackup', '--no-sync',
		'--pgdata' => $primary->backup_dir . '/incr3',
		'--checkpoint' => 'fast',
		'--incremental' => "$full_path/backup_manifest",
	],
	'incremental backup with an unreplayed truncation in the summary');

my $contents_sql = 'SELECT id, right(pad, 1) FROM t ORDER BY id';
my $expected = "1|x\n2|x\n3|o\n4|o\n5|x";
is($standby->safe_psql('postgres', $contents_sql),
	$expected, 'standby has the rows replayed before the target');
$standby->stop;

for my $backup ('incr2', 'incr3')
{
	my $restored = PostgreSQL::Test::Cluster->new("restored_$backup");
	$restored->init_from_backup(
		$primary, $backup,
		combine_with_prior => ['full'],
		combine_mode => $mode);
	$restored->start;

	is($restored->safe_psql('postgres', $contents_sql),
		$expected, "$backup restores the expected rows");
	$restored->stop;
}

done_testing();
