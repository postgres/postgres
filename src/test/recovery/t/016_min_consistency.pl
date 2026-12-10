
# Copyright (c) 2021-2026, PostgreSQL Global Development Group

# Test for checking consistency of on-disk pages for a cluster with
# the minimum recovery LSN, ensuring that the updates happen across
# all processes.  In this test, the updates from the startup process
# and the checkpointer (which triggers non-startup code paths) are
# both checked.

use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

# Find the largest LSN in the set of pages part of the given relation
# file.  This is used for offline checks of page consistency.  The LSN
# is historically stored as a set of two numbers of 4 byte-length
# located at the beginning of each page.
sub find_largest_lsn
{
	my $blocksize = int(shift);
	my $filename = shift;
	my ($max_hi, $max_lo) = (0, 0);
	open(my $fh, "<:raw", $filename)
	  or die "failed to open $filename: $!";
	my ($buf, $len);
	while ($len = read($fh, $buf, $blocksize))
	{
		$len == $blocksize
		  or die "read only $len of $blocksize bytes from $filename";
		my ($hi, $lo) = unpack("LL", $buf);

		if ($hi > $max_hi or ($hi == $max_hi and $lo > $max_lo))
		{
			($max_hi, $max_lo) = ($hi, $lo);
		}
	}
	defined($len) or die "read error on $filename: $!";
	close($fh);

	return sprintf("%X/%08X", $max_hi, $max_lo);
}

# Check the data consistency of the instance while offline, by comparing
# the on-disk relation blocks and pg_controldata.
sub check_offline_consistency
{
	my ($node, $relpath, $blocksize, $test_name) = @_;
	my $data_dir = $node->data_dir;
	my $offline_max_lsn = find_largest_lsn($blocksize, "$data_dir/$relpath");

	# Fetch minRecoveryPoint from the control file itself
	my ($stdout, $stderr) = run_command([ 'pg_controldata', $data_dir ]);
	my ($offline_recovery_lsn) =
	  $stdout =~ /^Minimum recovery ending location:\s*(.*)$/m;
	die "No minRecoveryPoint in control file found\n"
	  unless defined($offline_recovery_lsn);

	# minRecoveryPoint should never be older than the maximum LSN for all
	# the pages on disk.
	ok($offline_recovery_lsn ge $offline_max_lsn, $test_name);
}

# Initialize primary node.  Small WAL segments make crash recovery
# request restartpoints sooner and more often; that is for the last
# part of this test.
my $primary = PostgreSQL::Test::Cluster->new('primary');
$primary->init(allows_streaming => 1, extra => ['--wal-segsize=1']);

# Set shared_buffers to a very low value to enforce discard and flush
# of PostgreSQL buffers on standby, enforcing other processes than the
# startup process to update the minimum recovery LSN in the control
# file.  Autovacuum is disabled so as there is no risk of having other
# processes than the checkpointer doing page flushes.
$primary->append_conf("postgresql.conf", <<EOF);
shared_buffers = 128kB
autovacuum = off
EOF

# Start the primary
$primary->start;

# setup/start a standby
$primary->backup('bkp');
my $standby = PostgreSQL::Test::Cluster->new('standby');
$standby->init_from_backup($primary, 'bkp', has_streaming => 1);
$standby->start;

# Create base table whose data consistency is checked.
$primary->safe_psql(
	'postgres', "
CREATE TABLE test1 (a int) WITH (fillfactor = 10);
INSERT INTO test1 SELECT generate_series(1, 10000);");

# Take a checkpoint and enforce post-checkpoint full page writes
# which makes the startup process replay those pages, updating
# minRecoveryPoint.
$primary->safe_psql('postgres', 'CHECKPOINT;');
$primary->safe_psql('postgres', 'UPDATE test1 SET a = a + 1;');

# Wait for last record to have been replayed on the standby.
$primary->wait_for_catchup($standby);

# Fill in the standby's shared buffers with the data filled in
# previously.
$standby->safe_psql('postgres', 'SELECT count(*) FROM test1;');

# Update the table again, this does not generate full page writes so
# the standby will replay records associated with it, but the startup
# process will not flush those pages.
$primary->safe_psql('postgres', 'UPDATE test1 SET a = a + 1;');

# Extract from the relation the last block created and its relation
# file, this will be used at the end of the test for sanity checks.
my $blocksize = $primary->safe_psql('postgres',
	"SELECT setting::int FROM pg_settings WHERE name = 'block_size';");
my $last_block = $primary->safe_psql('postgres',
	"SELECT pg_relation_size('test1')::int / $blocksize - 1;");
my $relfilenode = $primary->safe_psql('postgres',
	"SELECT pg_relation_filepath('test1'::regclass);");

# Wait for last record to have been replayed on the standby.
$primary->wait_for_catchup($standby);

# Issue a restart point on the standby now, which makes the checkpointer
# update minRecoveryPoint.
$standby->safe_psql('postgres', 'CHECKPOINT;');

# Now shut down the primary violently so as the standby does not
# receive the shutdown checkpoint, making sure that the startup
# process does not flush any pages on its side.  The standby is
# cleanly stopped, which makes the checkpointer update minRecoveryPoint
# with the restart point created at shutdown.
$primary->stop('immediate');
$standby->stop('fast');

check_offline_consistency($standby, $relfilenode, $blocksize,
	"Check offline that table data is consistent with minRecoveryPoint");

# Now restart the crashed primary as a standby.  It does crash recovery
# first, then switches to archive recovery, where minRecoveryPoint has to
# keep moving.  Generate enough WAL that crash recovery requests
# restartpoints, one for each new segment.  The checkpointer has to handle
# one of them before the switch to archive recovery for the test to detect
# what we want.  This is not guaranteed in practice, but a smaller WAL
# segment size combined with a larger table increase our odds.
$primary->start;
$standby->start;
$primary->safe_psql('postgres', 'CHECKPOINT;');
$primary->safe_psql('postgres',
	"CREATE TABLE big AS SELECT repeat('x', 200) FROM generate_series(1, 20000);"
);
$primary->wait_for_catchup($standby);
$primary->stop('immediate');
$standby->promote;

# Large enough that the startup process does not write out pages itself.
$primary->append_conf(
	'postgresql.conf', qq(
shared_buffers = 128MB
min_wal_size = 2MB
max_wal_size = 2MB
log_min_messages = debug2
));
$primary->enable_streaming($standby);
my $log_offset = -s $primary->logfile;
$primary->start;

# Report if the checkpointer has handled a restartpoint request before the
# switch to archive recovery.
my $log = slurp_file($primary->logfile, $log_offset);
my $skip_pos = index($log, 'skipping restartpoint, already performed');
my $switch_pos =
  index($log, 'reached end of WAL in pg_wal, entering archive recovery');
if ($skip_pos >= 0 && $switch_pos >= 0 && $skip_pos < $switch_pos)
{
	note "XXX: restartpoint handled during crash recovery";
}
else
{
	diag "XXX: no restartpoint handled during crash recovery";
}

# This page is written out by the next restartpoint.
$standby->safe_psql('postgres', 'CREATE TABLE test2 (a int);');
my $relfilenode2 = $standby->safe_psql('postgres',
	"SELECT pg_relation_filepath('test2'::regclass);");
$standby->safe_psql('postgres', 'CHECKPOINT;');
$standby->safe_psql('postgres', 'INSERT INTO test2 VALUES (1);');
$standby->wait_for_catchup($primary);
$primary->safe_psql('postgres', 'CHECKPOINT;');
$standby->stop('immediate');
$primary->stop('fast');

check_offline_consistency($primary, $relfilenode2, $blocksize,
	"Check offline that table data is consistent with minRecoveryPoint after crash recovery"
);

done_testing();
