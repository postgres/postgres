# Checks waiting for the LSN using the WAIT FOR command.
# Tests standby modes (standby_replay/standby_write/standby_flush) on standby
# and primary_flush mode on primary.
use strict;
use warnings FATAL => 'all';

use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

# Helper functions to control walreceiver for testing wait conditions.
# These allow us to stop WAL streaming so waiters block, then resume it.
my $saved_primary_conninfo;

# Stop the walreceiver on $node by clearing primary_conninfo and waiting
# until pg_stat_wal_receiver becomes empty.  Used to freeze the
# walreceiver-tracked positions (writtenUpto, flushedUpto) so a fencepost
# test can rely on them not advancing.  The previous value is saved for
# resume_walreceiver().
sub stop_walreceiver
{
	my ($node) = @_;
	$saved_primary_conninfo = $node->safe_psql(
		'postgres', qq[
		SELECT pg_catalog.quote_literal(setting)
		FROM pg_settings
		WHERE name = 'primary_conninfo';
	]);
	$node->safe_psql(
		'postgres', qq[
		ALTER SYSTEM SET primary_conninfo = '';
		SELECT pg_reload_conf();
	]);

	$node->poll_query_until('postgres',
		"SELECT NOT EXISTS (SELECT * FROM pg_stat_wal_receiver);");
}

# Restart the walreceiver on $node by restoring primary_conninfo to the
# value captured by stop_walreceiver() and waiting until walreceiver
# reconnects.  Must be paired with a prior stop_walreceiver() call.
sub resume_walreceiver
{
	my ($node) = @_;
	$node->safe_psql(
		'postgres', qq[
		ALTER SYSTEM SET primary_conninfo = $saved_primary_conninfo;
		SELECT pg_reload_conf();
	]);

	$node->poll_query_until('postgres',
		"SELECT EXISTS (SELECT * FROM pg_stat_wal_receiver);");
}

# Verify the wait predicate "target <= currentLSN" at the boundary.
# Given $current_lsn (the frozen position for $mode), check that:
#   target == current        -> success (predicate is <=)
#   target == current - 1    -> success
#   target == current + 1    -> timeout
# The caller must ensure that the relevant LSN position on $node is
# actually frozen (e.g. walreceiver stopped and replay paused), otherwise
# the "+1" case may racily succeed.  Returns ($lsn_minus, $lsn_plus) so
# the caller can reuse them, e.g. to drive an async wakeup test.
sub check_wait_for_lsn_fencepost
{
	my ($node, $mode, $current_lsn, $label) = @_;

	my $lsn_minus = $node->safe_psql('postgres',
		"SELECT ('$current_lsn'::pg_lsn - 1)::text");
	my $lsn_plus = $node->safe_psql('postgres',
		"SELECT ('$current_lsn'::pg_lsn + 1)::text");

	foreach my $case (
		[ $current_lsn, 'success', 'target == current succeeds', '5s' ],
		[ $lsn_minus, 'success', 'target == current - 1 succeeds', '5s' ],
		[ $lsn_plus, 'timeout', 'target == current + 1 times out', '500ms' ])
	{
		my ($target_lsn, $expected, $desc, $timeout) = @$case;
		my $output = $node->safe_psql(
			'postgres', qq[
			WAIT FOR LSN '${target_lsn}'
				WITH (MODE '$mode', timeout '$timeout', no_throw);]);

		is($output, $expected, "$label: $desc");
	}

	return ($lsn_minus, $lsn_plus);
}

# Initialize primary node
my $node_primary = PostgreSQL::Test::Cluster->new('primary');
$node_primary->init(allows_streaming => 1);
$node_primary->start;

# And some content and take a backup
$node_primary->safe_psql('postgres',
	"CREATE TABLE wait_test AS SELECT generate_series(1,10) AS a");
my $backup_name = 'my_backup';
$node_primary->backup($backup_name);

# Create a streaming standby with a 1 second delay from the backup
my $node_standby = PostgreSQL::Test::Cluster->new('standby');
my $delay = 1;
$node_standby->init_from_backup($node_primary, $backup_name,
	has_streaming => 1);
$node_standby->append_conf(
	'postgresql.conf', qq[
	recovery_min_apply_delay = '${delay}s'
]);
$node_standby->start;

# 1. Make sure that WAIT FOR works: add new content to
# primary and memorize primary's flush LSN, then wait for that LSN to be
# replayed on standby.
#
# Here and in the other checks of standby modes that compare a position with
# the target after WAIT, take the target from pg_current_wal_flush_lsn().  The
# commit is flushed, and unlike pg_current_wal_insert_lsn(), the flush LSN
# never points past a page header, which WAIT would treat as the page start
# (see section 11e).  The checks of primary_flush mode need a target that
# isn't flushed yet; see section 3.
$node_primary->safe_psql('postgres',
	"INSERT INTO wait_test VALUES (generate_series(11, 20))");
my $lsn1 =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_flush_lsn()");
my $output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn1}' WITH (timeout '1d');
	SELECT pg_lsn_cmp(pg_last_wal_replay_lsn(), '${lsn1}'::pg_lsn);
]);

# Make sure the current LSN on standby is at least as big as the LSN we
# observed on primary's before.
ok((split("\n", $output))[-1] >= 0,
	"standby reached the same LSN as primary after WAIT FOR");

# 2. Check that new data is visible after calling WAIT FOR
$node_primary->safe_psql('postgres',
	"INSERT INTO wait_test VALUES (generate_series(21, 30))");
my $lsn2 =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_insert_lsn()");
$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn2}';
	SELECT count(*) FROM wait_test;
]);

# Make sure the count(*) on standby reflects the recent changes on primary
ok((split("\n", $output))[-1] eq 30,
	"standby reached the same LSN as primary");

# 3. Check that WAIT FOR works with standby_write, standby_flush, and
# primary_flush modes.
$node_primary->safe_psql('postgres',
	"INSERT INTO wait_test VALUES (generate_series(31, 40))");
my $lsn_write =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_flush_lsn()");
$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn_write}' WITH (MODE 'standby_write', timeout '1d');
	SELECT pg_lsn_cmp((SELECT written_lsn FROM pg_stat_wal_receiver), '${lsn_write}'::pg_lsn);
]);

ok( (split("\n", $output))[-1] >= 0,
	"standby wrote WAL up to target LSN after WAIT FOR with MODE 'standby_write'"
);

$node_primary->safe_psql('postgres',
	"INSERT INTO wait_test VALUES (generate_series(41, 50))");
my $lsn_flush =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_flush_lsn()");
$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn_flush}' WITH (MODE 'standby_flush', timeout '1d');
	SELECT pg_lsn_cmp(pg_last_wal_receive_lsn(), '${lsn_flush}'::pg_lsn);
]);

ok( (split("\n", $output))[-1] >= 0,
	"standby flushed WAL up to target LSN after WAIT FOR with MODE 'standby_flush'"
);

# Check primary_flush mode on primary.  The flush LSN would be reached
# already, so take the target from the end of a nontransactional logical
# message that isn't flushed when written.  Like the flush LSN, the end of a
# record never points past a page header.
my $lsn_primary_flush = $node_primary->safe_psql('postgres',
	"SELECT pg_logical_emit_message(false, 'wait_test', 'x', false)");
$output = $node_primary->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn_primary_flush}' WITH (MODE 'primary_flush', timeout '1d');
	SELECT pg_lsn_cmp(pg_current_wal_flush_lsn(), '${lsn_primary_flush}'::pg_lsn);
]);

ok( (split("\n", $output))[-1] >= 0,
	"primary flushed WAL up to target LSN after WAIT FOR with MODE 'primary_flush'"
);

# 4. Check that waiting for unreachable LSN triggers the timeout.  The
# unreachable LSN must be well in advance.  So WAL records issued by
# the concurrent autovacuum could not affect that.
my $lsn3 =
  $node_primary->safe_psql('postgres',
	"SELECT pg_current_wal_insert_lsn() + 10000000000");
my $stderr;
$node_standby->safe_psql('postgres',
	"WAIT FOR LSN '${lsn2}' WITH (timeout '10ms');");
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${lsn3}' WITH (timeout '1000ms');",
	stderr => \$stderr);
ok( $stderr =~ /timed out while waiting for target LSN/,
	"get timeout on waiting for unreachable LSN");

$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn2}' WITH (timeout '0.1s', no_throw);]);
ok($output eq "success",
	"WAIT FOR returns correct status after successful waiting");
$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn3}' WITH (timeout '10ms', no_throw);]);
ok($output eq "timeout", "WAIT FOR returns correct status after timeout");

# 4a. Check that aborting a subtransaction during WAIT FOR LSN cleans up the
# shared wait-state.  Poll pg_stat_activity before canceling the first WAIT
# FOR to ensure that the backend has registered itself in the waiters heap.
# After rolling back to the savepoint, a second WAIT FOR in the same backend
# must be able to register itself again.
my $subxact_lsn = $node_primary->safe_psql('postgres',
	"SELECT pg_current_wal_insert_lsn() + 10000000000");
my $subxact_appname = 'wait_for_lsn_subxact_cleanup';
my $subxact_session =
  $node_primary->background_psql('postgres', on_error_stop => 0);
$subxact_session->query_until(
	qr/start/, qq[
	SET application_name = '$subxact_appname';
	BEGIN;
	SAVEPOINT wait_cleanup;
	\\echo start
	WAIT FOR LSN '${subxact_lsn}' WITH (MODE 'primary_flush');
	ROLLBACK TO wait_cleanup;
	WAIT FOR LSN '${subxact_lsn}'
		WITH (MODE 'primary_flush', timeout '10ms', no_throw);
	COMMIT;
]);
$node_primary->poll_query_until(
	'postgres',
	"SELECT count(*) = 1 FROM pg_stat_activity
	 WHERE application_name = '$subxact_appname'
	   AND wait_event = 'WaitForWalFlush'"
) or die "WAIT FOR LSN did not enter the primary_flush wait path";
my $subxact_cancelled = $node_primary->safe_psql(
	'postgres',
	"SELECT pg_cancel_backend(pid) FROM pg_stat_activity
	 WHERE application_name = '$subxact_appname'
	   AND wait_event = 'WaitForWalFlush'"
);
is($subxact_cancelled, 't', "canceled WAIT FOR LSN in subtransaction");
$subxact_session->quit;
chomp($subxact_session->{stdout});
like(
	$subxact_session->{stderr},
	qr/canceling statement due to user request/,
	"query cancel interrupted WAIT FOR LSN in subtransaction");
is($subxact_session->{stdout},
	"timeout", "second WAIT FOR LSN timed out after savepoint rollback");
unlike(
	$subxact_session->{stderr},
	qr/server closed the connection unexpectedly/,
	"WAIT FOR LSN after savepoint rollback did not disconnect");

# 5. Check mode validation: standby modes error on primary, primary mode errors
# on standby, and primary_flush works on primary.  Also check that WAIT FOR
# triggers an error if called within a function, procedure, anonymous DO block,
# or inside a transaction with an isolation level higher than READ COMMITTED.

# Test standby_flush on primary - should error
$node_primary->psql(
	'postgres',
	"WAIT FOR LSN '${lsn3}' WITH (MODE 'standby_flush');",
	stderr => \$stderr);
ok($stderr =~ /recovery is not in progress/,
	"get an error when running standby_flush on the primary");

# Test primary_flush on standby - should error
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${lsn3}' WITH (MODE 'primary_flush');",
	stderr => \$stderr);
ok($stderr =~ /recovery is in progress/,
	"get an error when running primary_flush on the standby");

# A transaction-snapshot-mode transaction has no snapshot until its first
# query, so WAIT FOR is allowed before that point.  The target is already
# replayed here, so the command returns immediately.
$output = $node_standby->safe_psql('postgres',
	"BEGIN ISOLATION LEVEL REPEATABLE READ; WAIT FOR LSN '${lsn2}'; COMMIT;");
ok($output eq "success",
	"WAIT FOR is allowed before the transaction snapshot is taken");

$node_standby->psql(
	'postgres',
	"BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT 1; WAIT FOR LSN '${lsn3}';",
	stderr => \$stderr);
ok( $stderr =~
	  /WAIT cannot be executed while the current transaction holds a snapshot/,
	"get an error when running in a transaction with an isolation level higher than REPEATABLE READ"
);
ok( $stderr =~
	  /isolation level higher than READ COMMITTED, so it holds a snapshot/,
	"the isolation level is given as the reason when it is the reason");

# The same error at READ COMMITTED must not blame the isolation level.
$node_standby->psql(
	'postgres',
	"BEGIN; DECLARE c CURSOR FOR SELECT 1; WAIT FOR LSN '${lsn3}';",
	stderr => \$stderr);
ok( $stderr =~
	  /WAIT cannot be executed while the current transaction holds a snapshot/,
	"get an error when a cursor holds a snapshot");
unlike(
	$stderr,
	qr/isolation level/,
	"the isolation level is not blamed at READ COMMITTED");

# Test wrapping WAIT FOR into function, procedure, and anonymous DO block --
# should error
$node_primary->safe_psql(
	'postgres', qq[
CREATE FUNCTION pg_wal_replay_wait_wrap(target_lsn pg_lsn) RETURNS void AS \$\$
  BEGIN
    EXECUTE format('WAIT FOR LSN %L;', target_lsn);
  END
\$\$
LANGUAGE plpgsql;

CREATE PROCEDURE pg_wal_replay_wait_proc(target_lsn pg_lsn) AS \$\$
  BEGIN
    EXECUTE format('WAIT FOR LSN %L;', target_lsn);
  END
\$\$
LANGUAGE plpgsql;
]);

$node_primary->wait_for_catchup($node_standby);
$node_standby->psql(
	'postgres',
	"SELECT pg_wal_replay_wait_wrap('${lsn3}');",
	stderr => \$stderr);
ok($stderr =~ /WAIT can only be executed as a top-level statement/,
	"get an error when running within a function");

$node_standby->psql(
	'postgres',
	"CALL pg_wal_replay_wait_proc('${lsn3}');",
	stderr => \$stderr);
ok($stderr =~ /WAIT can only be executed as a top-level statement/,
	"get an error when running within a procedure");

$node_standby->psql(
	'postgres',
	"DO \$\$ BEGIN EXECUTE format('WAIT FOR LSN %L;', '${lsn3}'); END \$\$;",
	stderr => \$stderr);
ok($stderr =~ /WAIT can only be executed as a top-level statement/,
	"get an error when running within a DO block");

# 6. Check parameter validation error cases on standby before promotion
my $test_lsn =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_insert_lsn()");

# Test negative timeout
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (timeout '-1000ms');",
	stderr => \$stderr);
ok($stderr =~ /timeout cannot be negative/, "get error for negative timeout");

# Test out of range timeout
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (timeout '2147483648ms');",
	stderr => \$stderr);
ok($stderr =~ /invalid timeout value: "2147483648ms"/,
	"get error for out of range timeout");

# Test unknown parameter with WITH clause
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (unknown_param 'value');",
	stderr => \$stderr);
ok($stderr =~ /option "unknown_param" not recognized/,
	"get error for unknown parameter");

# Test duplicate TIMEOUT parameter with WITH clause
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (timeout '1000', timeout '2000');",
	stderr => \$stderr);
ok( $stderr =~ /conflicting or redundant options/,
	"get error for duplicate TIMEOUT parameter");

# Test duplicate NO_THROW parameter with WITH clause
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (no_throw, no_throw);",
	stderr => \$stderr);
ok( $stderr =~ /conflicting or redundant options/,
	"get error for duplicate NO_THROW parameter");

# Test syntax error - options without WITH keyword
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' (timeout '100ms');",
	stderr => \$stderr);
ok($stderr =~ /syntax error/,
	"get syntax error when options specified without WITH keyword");

# Test syntax error - missing LSN
$node_standby->psql('postgres', "WAIT FOR TIMEOUT 1000;", stderr => \$stderr);
ok($stderr =~ /syntax error/, "get syntax error for missing LSN");

# Test invalid LSN format
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN 'invalid_lsn';",
	stderr => \$stderr);
ok($stderr =~ /invalid input syntax for type pg_lsn/,
	"get error for invalid LSN format");

# Test invalid timeout format
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (timeout 'invalid');",
	stderr => \$stderr);
ok($stderr =~ /invalid timeout value/,
	"get error for invalid timeout format");

# Test new WITH clause syntax
$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn2}' WITH (timeout '0.1s', no_throw);]);
ok($output eq "success", "WAIT FOR WITH clause syntax works correctly");

$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn3}' WITH (timeout 100, no_throw);]);
ok($output eq "timeout",
	"WAIT FOR WITH clause returns correct timeout status");

# Test maximum timeout
$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn2}' WITH (timeout '2147483647ms', no_throw);]);
ok($output eq "success", "maximum timeout value is accepted");

# Test WITH clause error case - invalid option
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (invalid_option 'value');",
	stderr => \$stderr);
ok( $stderr =~ /option "invalid_option" not recognized/,
	"get error for invalid WITH clause option");

# Test invalid MODE value
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (MODE 'invalid');",
	stderr => \$stderr);
ok($stderr =~ /unrecognized value for WAIT option "mode": "invalid"/,
	"get error for invalid MODE value");

# Test duplicate MODE parameter
$node_standby->psql(
	'postgres',
	"WAIT FOR LSN '${test_lsn}' WITH (MODE 'standby_replay', MODE 'standby_write');",
	stderr => \$stderr);
ok( $stderr =~ /conflicting or redundant options/,
	"get error for duplicate MODE parameter");

# An unsatisfied standby_replay wait must be rejected when the backend holds
# a lock.  The relation lock covers the direct two-process cycle, while the
# advisory lock is the return edge in the indirect three-process cycle.  The
# short timeout keeps these tests bounded if the check regresses.
$node_standby->psql(
	'postgres', qq[
	BEGIN;
	SELECT count(*) FROM wait_test;
	WAIT FOR LSN '${lsn3}' WITH (timeout '100ms');],
	stderr => \$stderr);
like(
	$stderr,
	qr/cannot wait for a standby LSN while holding locks/,
	"reject replay wait while holding a relation lock");

$node_standby->psql(
	'postgres', qq[
	BEGIN;
	SELECT pg_advisory_xact_lock(42);
	WAIT FOR LSN '${lsn3}' WITH (timeout '100ms');],
	stderr => \$stderr);
like(
	$stderr,
	qr/cannot wait for a standby LSN while holding locks/,
	"reject replay wait while holding an advisory lock");

# A wait whose target has already been reached returns without sleeping, so it
# cannot join a cycle and stays allowed regardless of the locks held.
my $reached = $node_standby->safe_psql(
	'postgres', qq[
	BEGIN;
	LOCK TABLE wait_test IN ACCESS SHARE MODE;
	WAIT FOR LSN '${lsn1}';]);
is($reached, 'success',
	"allow an already-reached wait while holding a relation lock");

# 7a. Check the scenario of multiple standby_replay waiters.  We make 5
# background psql sessions each waiting for a corresponding insertion.  When
# waiting is finished, stored procedures logs if there are visible as many
# rows as should be.
$node_primary->safe_psql(
	'postgres', qq[
CREATE FUNCTION log_count(i int) RETURNS void AS \$\$
  DECLARE
    count int;
  BEGIN
    SELECT count(*) FROM wait_test INTO count;
    IF count >= 31 + i THEN
      RAISE LOG 'count %', i;
    END IF;
  END
\$\$
LANGUAGE plpgsql;

CREATE FUNCTION log_wait_done(prefix text, i int) RETURNS void AS \$\$
  BEGIN
    RAISE LOG '% %', prefix, i;
  END
\$\$
LANGUAGE plpgsql;
]);

$node_standby->safe_psql('postgres', "SELECT pg_wal_replay_pause();");

my @psql_sessions;
for (my $i = 0; $i < 5; $i++)
{
	$node_primary->safe_psql('postgres',
		"INSERT INTO wait_test VALUES (${i});");
	my $lsn =
	  $node_primary->safe_psql('postgres',
		"SELECT pg_current_wal_insert_lsn()");
	$psql_sessions[$i] = $node_standby->background_psql('postgres');
	$psql_sessions[$i]->query_until(
		qr/start/, qq[
		\\echo start
		WAIT FOR LSN '${lsn}';
		SELECT log_count(${i});
	]);
}

my $log_offset = -s $node_standby->logfile;
$node_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume();");
for (my $i = 0; $i < 5; $i++)
{
	$node_standby->wait_for_log("count ${i}", $log_offset);
	$psql_sessions[$i]->quit;
}

ok(1, 'multiple standby_replay waiters reported consistent data');

# 7b. Check the scenario of multiple standby_write waiters.
# Stop walreceiver to ensure waiters actually block.
stop_walreceiver($node_standby);

# Generate WAL on primary (standby won't receive it yet)
my @write_lsns;
for (my $i = 0; $i < 5; $i++)
{
	$node_primary->safe_psql('postgres',
		"INSERT INTO wait_test VALUES (100 + ${i});");
	$write_lsns[$i] =
	  $node_primary->safe_psql('postgres',
		"SELECT pg_current_wal_flush_lsn()");
}

# Start standby_write waiters (they will block since walreceiver is stopped)
my @write_sessions;
for (my $i = 0; $i < 5; $i++)
{
	$write_sessions[$i] = $node_standby->background_psql('postgres');
	$write_sessions[$i]->query_until(
		qr/start/, qq[
		\\echo start
		WAIT FOR LSN '$write_lsns[$i]' WITH (MODE 'standby_write', timeout '1d');
		SELECT log_wait_done('write_done', $i);
	]);
}

# Verify waiters are blocked
$node_standby->poll_query_until('postgres',
	"SELECT count(*) = 5 FROM pg_stat_activity WHERE wait_event = 'WaitForWalWrite'"
);

# Restore walreceiver to unblock waiters
my $write_log_offset = -s $node_standby->logfile;
resume_walreceiver($node_standby);

# Wait for all waiters to complete and close sessions
for (my $i = 0; $i < 5; $i++)
{
	$node_standby->wait_for_log("write_done $i", $write_log_offset);
	$write_sessions[$i]->quit;
}

# Verify on standby that WAL was written up to the target LSN
$output = $node_standby->safe_psql('postgres',
	"SELECT pg_lsn_cmp((SELECT written_lsn FROM pg_stat_wal_receiver), '$write_lsns[4]'::pg_lsn);"
);

ok($output >= 0,
	"multiple standby_write waiters: standby wrote WAL up to target LSN");

# 7c. Check the scenario of multiple standby_flush waiters.
# Stop walreceiver to ensure waiters actually block.
stop_walreceiver($node_standby);

# Generate WAL on primary (standby won't receive it yet)
my @flush_lsns;
for (my $i = 0; $i < 5; $i++)
{
	$node_primary->safe_psql('postgres',
		"INSERT INTO wait_test VALUES (200 + ${i});");
	$flush_lsns[$i] =
	  $node_primary->safe_psql('postgres',
		"SELECT pg_current_wal_flush_lsn()");
}

# Start standby_flush waiters (they will block since walreceiver is stopped)
my @flush_sessions;
for (my $i = 0; $i < 5; $i++)
{
	$flush_sessions[$i] = $node_standby->background_psql('postgres');
	$flush_sessions[$i]->query_until(
		qr/start/, qq[
		\\echo start
		WAIT FOR LSN '$flush_lsns[$i]' WITH (MODE 'standby_flush', timeout '1d');
		SELECT log_wait_done('flush_done', $i);
	]);
}

# Verify waiters are blocked
$node_standby->poll_query_until('postgres',
	"SELECT count(*) = 5 FROM pg_stat_activity WHERE wait_event = 'WaitForWalFlush'"
);

# Restore walreceiver to unblock waiters
my $flush_log_offset = -s $node_standby->logfile;
resume_walreceiver($node_standby);

# Wait for all waiters to complete and close sessions
for (my $i = 0; $i < 5; $i++)
{
	$node_standby->wait_for_log("flush_done $i", $flush_log_offset);
	$flush_sessions[$i]->quit;
}

# Verify on standby that WAL was flushed up to the target LSN
$output = $node_standby->safe_psql('postgres',
	"SELECT pg_lsn_cmp(pg_last_wal_receive_lsn(), '$flush_lsns[4]'::pg_lsn);"
);

ok($output >= 0,
	"multiple standby_flush waiters: standby flushed WAL up to target LSN");

# 7d. Check the scenario of mixed standby mode waiters (standby_replay,
# standby_write, standby_flush) running concurrently.  We start 6 sessions:
# 2 for each mode, all waiting for the same target LSN.  We stop the
# walreceiver and pause replay to ensure all waiters block.  Then we resume
# replay and restart the walreceiver to verify they unblock and complete
# correctly.

# Stop walreceiver first to ensure we can control the flow without hanging
# (stopping it after pausing replay can hang if the startup process is paused).
stop_walreceiver($node_standby);

# Pause replay
$node_standby->safe_psql('postgres', "SELECT pg_wal_replay_pause();");

# Generate WAL on primary
$node_primary->safe_psql('postgres',
	"INSERT INTO wait_test VALUES (generate_series(301, 310));");
my $mixed_target_lsn =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_flush_lsn()");

# Start 6 waiters: 2 for each mode
my @mixed_sessions;
my @mixed_modes = ('standby_replay', 'standby_write', 'standby_flush');
for (my $i = 0; $i < 6; $i++)
{
	$mixed_sessions[$i] = $node_standby->background_psql('postgres');
	$mixed_sessions[$i]->query_until(
		qr/start/, qq[
		\\echo start
		WAIT FOR LSN '${mixed_target_lsn}' WITH (MODE '$mixed_modes[$i % 3]', timeout '1d');
		SELECT log_wait_done('mixed_done', $i);
	]);
}

# Verify all waiters are blocked
$node_standby->poll_query_until('postgres',
	"SELECT count(*) = 6 FROM pg_stat_activity WHERE wait_event LIKE 'WaitForWal%'"
);

# Resume replay (waiters should still be blocked as no WAL has arrived)
my $mixed_log_offset = -s $node_standby->logfile;
$node_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume();");
$node_standby->poll_query_until('postgres',
	"SELECT NOT pg_is_wal_replay_paused();");

# Restore walreceiver to allow WAL to arrive
resume_walreceiver($node_standby);

# Wait for all sessions to complete and close them
for (my $i = 0; $i < 6; $i++)
{
	$node_standby->wait_for_log("mixed_done $i", $mixed_log_offset);
	$mixed_sessions[$i]->quit;
}

# Verify all modes reached the target LSN
$output = $node_standby->safe_psql(
	'postgres', qq[
	SELECT pg_lsn_cmp((SELECT written_lsn FROM pg_stat_wal_receiver), '${mixed_target_lsn}'::pg_lsn) >= 0 AND
	       pg_lsn_cmp(pg_last_wal_receive_lsn(), '${mixed_target_lsn}'::pg_lsn) >= 0 AND
	       pg_lsn_cmp(pg_last_wal_replay_lsn(), '${mixed_target_lsn}'::pg_lsn) >= 0;
]);

ok($output eq 't',
	"mixed mode waiters: all modes completed and reached target LSN");

# 7e. Check the scenario of multiple primary_flush waiters on primary.
# We start 5 background sessions waiting for different LSNs with primary_flush
# mode.  Each waiter logs when done.  As in section 3, the targets are ends of
# logical messages that aren't flushed when written.
my @primary_flush_lsns;
for (my $i = 0; $i < 5; $i++)
{
	$primary_flush_lsns[$i] = $node_primary->safe_psql('postgres',
		"SELECT pg_logical_emit_message(false, 'wait_test', '$i', false)");
}

my $primary_flush_log_offset = -s $node_primary->logfile;

# Start primary_flush waiters
my @primary_flush_sessions;
for (my $i = 0; $i < 5; $i++)
{
	$primary_flush_sessions[$i] = $node_primary->background_psql('postgres');
	$primary_flush_sessions[$i]->query_until(
		qr/start/, qq[
		\\echo start
		WAIT FOR LSN '$primary_flush_lsns[$i]' WITH (MODE 'primary_flush', timeout '1d');
		SELECT log_wait_done('primary_flush_done', $i);
	]);
}

# The WAL writer flushes the messages soon, so waiters should complete quickly
for (my $i = 0; $i < 5; $i++)
{
	$node_primary->wait_for_log("primary_flush_done $i",
		$primary_flush_log_offset);
	$primary_flush_sessions[$i]->quit;
}

# Verify on primary that WAL was flushed up to the target LSN
$output = $node_primary->safe_psql('postgres',
	"SELECT pg_lsn_cmp(pg_current_wal_flush_lsn(), '$primary_flush_lsns[4]'::pg_lsn);"
);

ok($output >= 0,
	"multiple primary_flush waiters: primary flushed WAL up to target LSN");

# 8. Check that the standby promotion terminates all standby wait modes.  Start
# waiting for unreachable LSNs with standby_replay, standby_write, and
# standby_flush modes, then promote.  Check the log for the relevant error
# messages.  Also, check that waiting for already replayed LSN doesn't cause
# an error even after promotion.
my $lsn4 =
  $node_primary->safe_psql('postgres',
	"SELECT pg_current_wal_insert_lsn() + 10000000000");

my $lsn5 =
  $node_primary->safe_psql('postgres', "SELECT pg_current_wal_insert_lsn()");

# Start background sessions waiting for unreachable LSN with all modes
my @wait_modes = ('standby_replay', 'standby_write', 'standby_flush');
my @wait_sessions;
for (my $i = 0; $i < 3; $i++)
{
	$wait_sessions[$i] = $node_standby->background_psql('postgres');
	$wait_sessions[$i]->query_until(
		qr/start/, qq[
		\\echo start
		WAIT FOR LSN '${lsn4}' WITH (MODE '$wait_modes[$i]');
	]);
}

# Make sure standby will be promoted at least at the primary insert LSN we
# have just observed.  Use pg_switch_wal() to force the insert LSN to be
# written then wait for standby to catchup.
$node_primary->safe_psql('postgres', 'SELECT pg_switch_wal();');
$node_primary->wait_for_catchup($node_standby);

$log_offset = -s $node_standby->logfile;
$node_standby->promote;

# Wait for all three sessions to get the error (each mode has distinct message)
$node_standby->wait_for_log(qr/Recovery ended before target LSN.*was written/,
	$log_offset);
$node_standby->wait_for_log(qr/Recovery ended before target LSN.*was flushed/,
	$log_offset);
$node_standby->wait_for_log(
	qr/Recovery ended before target LSN.*was replayed/, $log_offset);

ok(1, 'promotion interrupted all wait modes');

$node_standby->safe_psql('postgres', "WAIT FOR LSN '${lsn5}';");

ok(1, 'wait for already replayed LSN exits immediately even after promotion');

$output = $node_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${lsn4}' WITH (timeout '10ms', no_throw);]);
ok($output eq "not in recovery",
	"WAIT FOR returns correct status after standby promotion");


$node_standby->stop;
$node_primary->stop;

# If we send \q with $session->quit the command can be sent to the session
# already closed. So \q is in initial script, here we only finish IPC::Run.
for (my $i = 0; $i < 3; $i++)
{
	$wait_sessions[$i]->{run}->finish;
}

# 9. Archive-only standby tests: verify standby_write/standby_flush work
# without a walreceiver.  These exercises the replay-position floor in
# GetCurrentLSNForWaitType().
#
# We set up a separate primary with archiving and an archive-only standby
# (has_restoring, no has_streaming), so no walreceiver ever starts and the
# shared walreceiver positions (writtenUpto, flushedUpto) stay at their
# zero-initialized values.

my $arc_primary = PostgreSQL::Test::Cluster->new('arc_primary');
$arc_primary->init(has_archiving => 1, allows_streaming => 1);
$arc_primary->start;

$arc_primary->safe_psql('postgres',
	"CREATE TABLE arc_test AS SELECT generate_series(1,10) AS a");

my $arc_backup_name = 'arc_backup';
$arc_primary->backup($arc_backup_name);

# Generate WAL that will be archived and replayed on the standby.
$arc_primary->safe_psql('postgres',
	"INSERT INTO arc_test VALUES (generate_series(11, 20))");
my $arc_target_lsn =
  $arc_primary->safe_psql('postgres', "SELECT pg_current_wal_insert_lsn()");

# Force WAL to be archived by switching segments, then wait for archiving.
my $arc_segment = $arc_primary->safe_psql('postgres',
	"SELECT pg_walfile_name(pg_current_wal_lsn())");
$arc_primary->safe_psql('postgres', "SELECT pg_switch_wal()");
$arc_primary->poll_query_until('postgres',
	qq{SELECT last_archived_wal >= '$arc_segment' FROM pg_stat_archiver}, 't')
  or die "Timed out waiting for WAL archiving on arc_primary";

# Create an archive-only standby: has_restoring but NOT has_streaming.
# No primary_conninfo means no walreceiver will start.
my $arc_standby = PostgreSQL::Test::Cluster->new('arc_standby');
$arc_standby->init_from_backup($arc_primary, $arc_backup_name,
	has_restoring => 1);
$arc_standby->start;

# Wait for the standby to replay past our target LSN via archive recovery.
$arc_standby->poll_query_until('postgres',
	qq{SELECT pg_wal_lsn_diff(pg_last_wal_replay_lsn(), '$arc_target_lsn') >= 0}
) or die "Timed out waiting for archive replay on arc_standby";

# Sanity: verify no walreceiver is running.
$output = $arc_standby->safe_psql('postgres',
	"SELECT count(*) FROM pg_stat_wal_receiver");
is($output, '0', "arc_standby has no walreceiver");

# 9a. Getter fallback: standby_write/standby_flush succeed immediately when
# the target LSN has already been replayed, even though writtenUpto and
# flushedUpto are zero.  GetCurrentLSNForWaitType() returns
# Max(walrcv_pos, replay), so replay >= target satisfies the check on the
# first loop iteration without ever sleeping.

$output = $arc_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${arc_target_lsn}'
		WITH (MODE 'standby_write', timeout '3s', no_throw);]);
ok($output eq "success",
	"standby_write succeeds on archive-only standby (getter fallback)");

$output = $arc_standby->safe_psql(
	'postgres', qq[
	WAIT FOR LSN '${arc_target_lsn}'
		WITH (MODE 'standby_flush', timeout '3s', no_throw);]);
ok($output eq "success",
	"standby_flush succeeds on archive-only standby (getter fallback)");

# 9b. Replay waker: standby_write/standby_flush waiters that go to sleep
# (target > replay at entry) are woken when replay catches up.  This tests
# that PerformWalRecovery() calls WaitLSNWakeup for STANDBY_WRITE and
# STANDBY_FLUSH, not just STANDBY_REPLAY.
#
# Pause replay, archive more WAL, start background waiters, then resume
# replay and verify the waiters complete.

$arc_standby->safe_psql('postgres', "SELECT pg_wal_replay_pause()");

# Generate more WAL and archive it.
$arc_primary->safe_psql('postgres',
	"INSERT INTO arc_test VALUES (generate_series(21, 30))");
my $arc_target_lsn2 =
  $arc_primary->safe_psql('postgres', "SELECT pg_current_wal_insert_lsn()");

my $arc_segment2 = $arc_primary->safe_psql('postgres',
	"SELECT pg_walfile_name(pg_current_wal_lsn())");
$arc_primary->safe_psql('postgres', "SELECT pg_switch_wal()");
$arc_primary->poll_query_until('postgres',
	qq{SELECT last_archived_wal >= '$arc_segment2' FROM pg_stat_archiver},
	't')
  or die "Timed out waiting for WAL archiving on arc_primary (round 2)";

# Start background waiters.  With replay paused, target > replay, so they
# will sleep on WaitLatch.  They can only be woken by the replay-loop
# WaitLSNWakeup calls.
my $arc_write_session = $arc_standby->background_psql('postgres');
$arc_write_session->query_until(
	qr/start/, qq[
	\\echo start
	WAIT FOR LSN '${arc_target_lsn2}'
		WITH (MODE 'standby_write', timeout '1d', no_throw);
]);

my $arc_flush_session = $arc_standby->background_psql('postgres');
$arc_flush_session->query_until(
	qr/start/, qq[
	\\echo start
	WAIT FOR LSN '${arc_target_lsn2}'
		WITH (MODE 'standby_flush', timeout '1d', no_throw);
]);

# Verify both waiters are blocked.
$arc_standby->poll_query_until('postgres',
	"SELECT count(*) = 2 FROM pg_stat_activity WHERE wait_event LIKE 'WaitForWal%'"
) or die "Timed out waiting for arc_standby waiters to block";

# Resume replay.  The startup process should wake the STANDBY_WRITE and
# STANDBY_FLUSH waiters as it replays past arc_target_lsn2.
$arc_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume()");

$arc_write_session->quit;
$arc_flush_session->quit;
chomp($arc_write_session->{stdout});
chomp($arc_flush_session->{stdout});

is($arc_write_session->{stdout},
	'success',
	"standby_write waiter woken by replay on archive-only standby");
is($arc_flush_session->{stdout},
	'success',
	"standby_flush waiter woken by replay on archive-only standby");

$arc_standby->stop;
$arc_primary->stop;

# 10. Fresh-shmem walreceiver startup (29e7dbf5e4d).
# RequestXLogStreaming() initializes writtenUpto/flushedUpto to the
# segment-aligned receiveStart only when receiveStart was invalid.
# Restart the standby with the primary stopped, so the walreceiver cannot
# connect and advance these values past the initial one before we observe it.

my $rcv_primary = PostgreSQL::Test::Cluster->new('rcv_primary');
$rcv_primary->init(allows_streaming => 1);
# No background WAL during our probes.
$rcv_primary->append_conf('postgresql.conf', 'autovacuum = off');
$rcv_primary->start;
$rcv_primary->safe_psql('postgres',
	"CREATE TABLE rcv_test AS SELECT generate_series(1,10) AS a");

my $rcv_backup = 'rcv_backup';
$rcv_primary->backup($rcv_backup);

my $rcv_standby = PostgreSQL::Test::Cluster->new('rcv_standby');
$rcv_standby->init_from_backup($rcv_primary, $rcv_backup, has_streaming => 1);
$rcv_standby->start;

# Switch WAL segments mid-stream so the replay ends mid-segment after the
# upcoming standby restart.  That guarantees the initial value <
# final replay LSN.
$rcv_primary->safe_psql('postgres',
	"INSERT INTO rcv_test VALUES (generate_series(11, 100))");
$rcv_primary->safe_psql('postgres', "SELECT pg_switch_wal()");
$rcv_primary->safe_psql('postgres',
	"INSERT INTO rcv_test VALUES (generate_series(101, 110))");
$rcv_primary->wait_for_catchup($rcv_standby);

# Restart the standby with the primary down: WalRcvData is initialized, but
# the walreceiver cannot connect and update writtenUpto/flushedUpto.  So,
# the initial flushedUpto stays observable via pg_last_wal_receive_lsn().
$rcv_standby->stop;
$rcv_primary->stop;
$rcv_standby->start;

$rcv_standby->poll_query_until('postgres',
	"SELECT pg_last_wal_receive_lsn() IS NOT NULL;")
  or die "walreceiver initial value did not become visible";

# Freeze the replay so the (received, replay] window stays observable.
$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_pause()");
$rcv_standby->poll_query_until('postgres',
	"SELECT pg_get_wal_replay_pause_state() = 'paused'")
  or die "Timed out waiting for rcv_standby replay to pause";

my $rcv_receive =
  $rcv_standby->safe_psql('postgres', "SELECT pg_last_wal_receive_lsn()");
my $rcv_replay =
  $rcv_standby->safe_psql('postgres', "SELECT pg_last_wal_replay_lsn()");
my $rcv_gap = $rcv_standby->safe_psql('postgres',
	"SELECT pg_wal_lsn_diff('$rcv_replay'::pg_lsn, '$rcv_receive'::pg_lsn) > 0"
);
ok($rcv_gap eq 't',
	"replay sits ahead of initial walreceiver flush position");

my $rcv_receive_offset = $rcv_standby->safe_psql(
	'postgres',
	"SELECT mod(pg_wal_lsn_diff('$rcv_receive'::pg_lsn, '0/0'::pg_lsn),
				setting::numeric)::int
	   FROM pg_settings
	  WHERE name = 'wal_segment_size'");
is($rcv_receive_offset, '0',
	"initial walreceiver flush position is segment-aligned");

# WAIT FOR an $rcv_replay LSN succeeds in standby_write / standby_flush
# modes thanks to GetCurrentLSNForWaitType() taking replay LSN as the floor.
# We observe flushedUpto directly via pg_last_wal_receive_lsn().  writtenUpto
# is covered indirectly: without the replay-position floor, standby_write would
# wait at the seeded segment-start position and time out.
foreach my $rcv_mode ('standby_write', 'standby_flush')
{
	$output = $rcv_standby->safe_psql(
		'postgres', qq[
		WAIT FOR LSN '${rcv_replay}'
			WITH (MODE '$rcv_mode', timeout '5s', no_throw);]);
	ok($output eq "success",
		"$rcv_mode succeeds for already-replayed LSN after standby restart");
}

# Restore primary and resume replay so section 11 can reuse the clusters.
# Generate fresh WAL after reconnecting so the walreceiver advances its
# flush position past the replay position before we freeze both frontiers.
$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume()");
$rcv_primary->start;
$rcv_primary->safe_psql('postgres',
	"INSERT INTO rcv_test VALUES (generate_series(111, 120))");
$rcv_primary->wait_for_catchup($rcv_standby);

# 11. Off-by-one boundary checks for the wait predicate target <=
# currentLSN.  Stop the walreceiver before pausing replay (stopping
# after pause can hang -- see section 7d) so both replay and
# walreceiver positions are frozen.
#
# If a frozen position is at a WAL page start, current + 1 points into the
# page header, which WAIT treats as current itself (see section 11e).  Avoid
# that by generating more WAL and freezing again.
my ($replay_lsn, $flush_lsn, $off_page_start);
for (my $attempt = 0;; $attempt++)
{
	stop_walreceiver($rcv_standby);
	$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_pause()");
	$rcv_standby->poll_query_until('postgres',
		"SELECT pg_get_wal_replay_pause_state() = 'paused'")
	  or die "Timed out waiting for rcv_standby replay to pause";

	($replay_lsn, $flush_lsn, $off_page_start) = split(
		/\|/,
		$rcv_standby->safe_psql(
			'postgres', q[
		SELECT r, f, (r - '0/0') % b <> 0 AND (f - '0/0') % b <> 0
		FROM pg_last_wal_replay_lsn() r, pg_last_wal_receive_lsn() f,
			 CAST(current_setting('wal_block_size') AS int) b
	]));
	last if $off_page_start eq 't';

	die "frozen rcv_standby positions keep landing on a WAL page start"
	  if $attempt >= 10;
	$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume()");
	resume_walreceiver($rcv_standby);
	$rcv_primary->safe_psql('postgres',
		"SELECT pg_logical_emit_message(false, 'p', 'x', true)");
	$rcv_primary->wait_for_catchup($rcv_standby);
}

# 11a. standby_replay exact fencepost.  The replay position is frozen, so this
# probes the standby_replay predicate directly.
my (undef, $replay_lsn_plus) =
  check_wait_for_lsn_fencepost($rcv_standby, 'standby_replay', $replay_lsn,
	'standby_replay');

# 11b. standby_flush exact fencepost.  pg_last_wal_receive_lsn() exposes the
# flushed walreceiver position even after walreceiver exits, so this probes
# the standby_flush predicate directly.  standby_write has no stable
# SQL-visible boundary once walreceiver is stopped; it is covered by the
# replay-floor and waiter wakeup tests above.
my $flush_covers_replay = $rcv_standby->safe_psql('postgres',
	"SELECT pg_wal_lsn_diff('$flush_lsn'::pg_lsn, '$replay_lsn'::pg_lsn) >= 0"
);
ok($flush_covers_replay eq 't',
	"standby_flush boundary is not masked by replay floor");

check_wait_for_lsn_fencepost($rcv_standby, 'standby_flush', $flush_lsn,
	'standby_flush');

# 11c. A sleeping waiter at current + 1 wakes once replay advances
# past it.  Start the waiter while replay is still paused so it is
# guaranteed to sleep at replay_lsn_plus regardless of whether
# flush_lsn > replay_lsn.  Then resume replay and restart the
# walreceiver to deliver new WAL.
$rcv_primary->safe_psql('postgres',
	"INSERT INTO rcv_test VALUES (generate_series(200, 210))");

my $boundary_session = $rcv_standby->background_psql('postgres');
$boundary_session->query_until(
	qr/start/, qq[
	\\echo start
	WAIT FOR LSN '${replay_lsn_plus}'
		WITH (MODE 'standby_replay', timeout '1d', no_throw);
]);

$rcv_standby->poll_query_until('postgres',
	"SELECT count(*) > 0 FROM pg_stat_activity WHERE wait_event = 'WaitForWalReplay'"
) or die "Boundary waiter did not sleep";

$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume()");
resume_walreceiver($rcv_standby);
$boundary_session->quit;
chomp($boundary_session->{stdout});
is($boundary_session->{stdout},
	'success',
	"standby_replay: waiter at current + 1 wakes when replay advances");

# 11d. A standby_write waiter removed from the waiters heap by a stale wakeup
# must re-register if its target has not actually been reached.
SKIP:
{
	skip 'Required test extension is not installed', 2
	  unless $rcv_primary->check_extension('test_wait_lsn');

	$rcv_primary->safe_psql('postgres', 'CREATE EXTENSION test_wait_lsn');
	$rcv_primary->wait_for_catchup($rcv_standby);

	# Stop streaming before generating the target.  This keeps both the
	# walreceiver write position and the replay position below the target.
	stop_walreceiver($rcv_standby);
	$rcv_primary->safe_psql('postgres', 'INSERT INTO rcv_test VALUES (300)');
	# Take the target from the flush LSN, like section 1 does: the checks below
	# compare the registered waiter with the target exactly.
	my $stale_target = $rcv_primary->safe_psql('postgres',
		'SELECT pg_current_wal_flush_lsn()');

	# Keep WAIT FOR untimed.  After streaming resumes below, its own timeout
	# could wake the backend and make the completion check pass even if the
	# WAL-progress wakeup were lost.
	my $stale_waiter_name = 'wait_for_lsn_stale_wakeup';
	my $stale_session = $rcv_standby->background_psql('postgres',
		connstr => $rcv_standby->connstr('postgres')
		  . " application_name=$stale_waiter_name");

	$stale_session->set_query_timer_restart();

	my $stale_waiter_pid = $rcv_standby->safe_psql(
		'postgres',
		"SELECT pid FROM pg_stat_activity
		 WHERE application_name = '$stale_waiter_name'");
	die "could not determine stale waiter PID: '$stale_waiter_pid'"
	  unless $stale_waiter_pid =~ /^[0-9]+$/;

	$stale_session->query_until(
		qr/started/, qq[
		\\echo started
		WAIT FOR LSN '$stale_target' WITH (MODE 'standby_write');
		\\echo completed
	]);

	$rcv_standby->poll_query_until(
		'postgres', qq[
		SELECT test_wait_lsn_waiter_is_registered(
			$stale_waiter_pid, 'standby_write', '$stale_target')
	]
	) or die "standby_write waiter did not register";

	# The write position is below the target because the receiver was stopped
	# before the target was generated.  Verify that replay is below it too.
	$rcv_standby->safe_psql(
		'postgres', qq[
		SELECT pg_wal_lsn_diff(
			'$stale_target'::pg_lsn, pg_last_wal_replay_lsn()) > 0
	]) eq 't'
	  or die "standby replay reached the target before the stale wakeup";

	# Simulate the state left by a wakeup that became stale before the waiter
	# could recheck its target.  The helper removes the waiter from the heap
	# and wakes it without changing the actual write or replay positions.  To
	# the waiter, this is indistinguishable from the position reaching the
	# target and then decreasing before the recheck.
	$rcv_standby->safe_psql('postgres',
		"SELECT test_wait_lsn_wakeup('standby_write', '$stale_target')");

	# The position is still below the target, so the waiter must restore its
	# heap registration before sleeping again.
	ok( $rcv_standby->poll_query_until(
			'postgres', qq[
		SELECT test_wait_lsn_waiter_is_registered(
			$stale_waiter_pid, 'standby_write', '$stale_target')
	]),
		"standby_write waiter re-registers after a stale wakeup"
	) or die "standby_write waiter did not re-register";

	# Reach the target for real; WAL progress should wake the re-registered waiter.
	resume_walreceiver($rcv_standby);

	like(
		$stale_session->query_until(qr/completed/, ''),
		qr/^success\r?\ncompleted/m,
		"standby_write waiter completes once the target is reached");
	$stale_session->quit;
}

# 11e. When the last record ends exactly at a WAL page boundary,
# pg_current_wal_insert_lsn() points past the next page's header, while the
# flush, write, and replay positions stay at the boundary.  WAIT must treat
# both positions as the same point instead of waiting for unrelated WAL.
#
# A WAL switch gets there without depending on record and header sizes: the
# switch record is flushed up to the segment end, and the insert LSN then
# points past the next segment's long page header.  Write a record first so
# that the switch is not a no-op, and retry if other WAL gets in the way.  A
# long page header takes at most 40 bytes, and any record after it would add
# at least 24 more.
#
# Then freeze the standby at the boundary, so that the checks below cannot be
# satisfied by WAL written later.  Stop the walreceiver before pausing replay,
# as in section 11, and retry if the standby already got past the boundary.
my $past_header_lsn;
for (my $attempt = 0; $attempt < 10 && !defined($past_header_lsn); $attempt++)
{
	$rcv_primary->safe_psql('postgres',
		"SELECT pg_logical_emit_message(false, 'p', 'x', false)");
	$rcv_primary->safe_psql('postgres', "SELECT pg_switch_wal()");
	my $lsns = $rcv_primary->safe_psql(
		'postgres', qq[
		SELECT insert_lsn, flush_lsn
		FROM (SELECT pg_current_wal_insert_lsn() AS insert_lsn,
					 pg_current_wal_flush_lsn() AS flush_lsn) s
		WHERE (flush_lsn - '0/0'::pg_lsn) %
			  pg_size_bytes(current_setting('wal_segment_size')) = 0
		  AND insert_lsn - flush_lsn BETWEEN 1 AND 40
	]);
	next if $lsns eq '';
	my ($insert_lsn, $flush_lsn) = split(/\|/, $lsns);

	$rcv_standby->poll_query_until('postgres',
		"SELECT pg_last_wal_replay_lsn() >= '$flush_lsn'::pg_lsn")
	  or die "rcv_standby did not replay up to the page boundary";
	stop_walreceiver($rcv_standby);
	$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_pause()");
	$rcv_standby->poll_query_until('postgres',
		"SELECT pg_get_wal_replay_pause_state() = 'paused'")
	  or die "Timed out waiting for rcv_standby replay to pause";

	my $frozen_at_boundary = $rcv_standby->safe_psql(
		'postgres', qq[
		SELECT pg_last_wal_replay_lsn() = '$flush_lsn'::pg_lsn AND
			   pg_last_wal_receive_lsn() <= '$flush_lsn'::pg_lsn
	]);
	if ($frozen_at_boundary eq 't')
	{
		$past_header_lsn = $insert_lsn;
	}
	else
	{
		$rcv_standby->safe_psql('postgres', "SELECT pg_wal_replay_resume()");
		resume_walreceiver($rcv_standby);
	}
}
ok(defined($past_header_lsn),
	"insert LSN points past a WAL page header after the last record")
  or die "could not make the last WAL record end at a segment boundary";

# The timeout only bounds the failure case; the targets are reached already.
is( $rcv_primary->safe_psql(
		'postgres', qq[
		WAIT FOR LSN '$past_header_lsn'
			WITH (MODE 'primary_flush', timeout '3s', no_throw);
	]),
	'success',
	"primary_flush: target past a page header is reached at the boundary");

foreach my $mode ('standby_replay', 'standby_write', 'standby_flush')
{
	is( $rcv_standby->safe_psql(
			'postgres', qq[
			WAIT FOR LSN '$past_header_lsn'
				WITH (MODE '$mode', timeout '3s', no_throw);
		]),
		'success',
		"$mode: target past a page header is reached at the boundary");
}

$rcv_standby->stop;
$rcv_primary->stop;

# 12. Timeline switch on a cascade standby.  A WAIT FOR LSN waiter on
# a cascade standby must survive its upstream's promotion: the
# cascade walreceiver reconnects on the new timeline and replay
# continues across the boundary.

my $tl_primary = PostgreSQL::Test::Cluster->new('tl_primary');
$tl_primary->init(allows_streaming => 1);
$tl_primary->append_conf('postgresql.conf', 'autovacuum = off');
$tl_primary->start;
$tl_primary->safe_psql('postgres',
	"CREATE TABLE tl_test AS SELECT generate_series(1, 10) AS a");

my $tl_backup = 'tl_backup';
$tl_primary->backup($tl_backup);

my $tl_standby1 = PostgreSQL::Test::Cluster->new('tl_standby1');
$tl_standby1->init_from_backup($tl_primary, $tl_backup, has_streaming => 1);
$tl_standby1->start;

# standby2 cascades from standby1.
my $tl_backup2 = 'tl_backup2';
$tl_standby1->backup($tl_backup2);

my $tl_standby2 = PostgreSQL::Test::Cluster->new('tl_standby2');
$tl_standby2->init_from_backup($tl_standby1, $tl_backup2, has_streaming => 1);
$tl_standby2->start;

$tl_primary->safe_psql('postgres',
	"INSERT INTO tl_test VALUES (generate_series(11, 20))");
$tl_primary->wait_for_catchup($tl_standby1);
$tl_standby1->wait_for_catchup($tl_standby2);

# Target LSN well past current insert LSN, so reaching it requires
# WAL produced on the new timeline.  Pause replay on standby2 to
# guarantee the waiter is asleep when the switch happens.
my $tl_target = $tl_primary->safe_psql('postgres',
	"SELECT (pg_current_wal_insert_lsn() + 65536)::text");

$tl_standby2->safe_psql('postgres', "SELECT pg_wal_replay_pause()");
$tl_standby2->poll_query_until('postgres',
	"SELECT pg_get_wal_replay_pause_state() = 'paused'")
  or die "Timed out waiting for tl_standby2 replay to pause";

my $tl_session = $tl_standby2->background_psql('postgres');
$tl_session->query_until(
	qr/start/, qq[
	\\echo start
	WAIT FOR LSN '${tl_target}'
		WITH (MODE 'standby_replay', timeout '1d', no_throw);
]);

$tl_standby2->poll_query_until('postgres',
	"SELECT count(*) > 0 FROM pg_stat_activity WHERE wait_event = 'WaitForWalReplay'"
) or die "Cascade waiter did not sleep before promotion";

# Promote standby1 to TLI 2; produce enough WAL on the new timeline
# to push past tl_target and force a segment switch.
$tl_standby1->promote;
$tl_standby1->safe_psql('postgres',
	"INSERT INTO tl_test VALUES (generate_series(21, 1020))");
$tl_standby1->safe_psql('postgres', "SELECT pg_switch_wal()");

$tl_standby2->safe_psql('postgres', "SELECT pg_wal_replay_resume()");

$tl_standby2->poll_query_until('postgres',
	"SELECT received_tli > 1 FROM pg_stat_wal_receiver")
  or die "tl_standby2 did not follow upstream timeline switch";

$tl_session->quit;
chomp($tl_session->{stdout});
is($tl_session->{stdout}, 'success',
	"WAIT FOR LSN survives upstream promotion and timeline switch on cascade standby"
);

$tl_standby2->stop;
$tl_standby1->stop;
$tl_primary->stop;

# This final test needs an injection-point-enabled build.  Earlier test nodes
# have already been stopped, so check the extensions on its dedicated node.
if ($ENV{enable_injection_points} ne 'yes')
{
	done_testing();
	exit;
}

# 13. AdvanceXLInsertBuffer() asks XLogWrite() only to write WAL, but completing
# a segment also advances the flush position.  Verify that this implicit flush
# wakes primary_flush waiters.
my $flush_wake_primary = PostgreSQL::Test::Cluster->new('flush_wake_primary');
$flush_wake_primary->init(extra => ['--wal-segsize=1']);
$flush_wake_primary->append_conf(
	'postgresql.conf', qq[
wal_buffers = 4
autovacuum = off
checkpoint_timeout = '1h'
max_wal_size = '1GB'
bgwriter_lru_maxpages = 0
]);
$flush_wake_primary->start;

# The modules may be absent under installcheck.
if (   !$flush_wake_primary->check_extension('injection_points')
	|| !$flush_wake_primary->check_extension('test_wait_lsn'))
{
	$flush_wake_primary->stop;
	done_testing();
	exit;
}

is( $flush_wake_primary->safe_psql(
		'postgres',
		"SELECT setting::int FROM pg_settings WHERE name = 'wal_segment_size'"
	),
	1024 * 1024,
	'dedicated node runs with 1MB WAL segments');

# Keep the WAL writer out of XLogBackgroundFlush(), whose ordinary flush
# wakeup would mask the path under test.
$flush_wake_primary->safe_psql(
	'postgres', q[
	CREATE EXTENSION injection_points;
	CREATE EXTENSION test_wait_lsn;
	SELECT injection_points_attach('walwriter-before-background-flush', 'wait');
]);
$flush_wake_primary->wait_for_event('walwriter',
	'walwriter-before-background-flush');

my $writer = $flush_wake_primary->background_psql('postgres');
$writer->set_query_timer_restart;

# Begin in a fresh segment, then round the insert pointer up to its end.
$writer->query_safe('SELECT pg_switch_wal()');
my $target_lsn = $writer->query_safe(
	q[
	WITH p AS
	(
		SELECT pg_current_wal_insert_lsn() AS lsn,
			   setting::numeric AS segsz
		FROM pg_settings
		WHERE name = 'wal_segment_size'
	)
	SELECT lsn + (segsz - (lsn - '0/0'::pg_lsn) % segsz)
	FROM p
]);

is( $writer->query_safe(
		"SELECT pg_current_wal_flush_lsn() < '$target_lsn'::pg_lsn"),
	't',
	'wakeup target is not flushed initially');

my $waiter = $flush_wake_primary->background_psql('postgres');
$waiter->set_query_timer_restart;
my $waiter_pid = $waiter->query_safe('SELECT pg_backend_pid()');

$flush_wake_primary->safe_psql(
	'postgres', q[
	SELECT injection_points_attach('wait-for-lsn-after-register', 'wait');
]);

$waiter->query_until(
	qr/^wait_started\r?$/m, qq[
	\\echo wait_started
	WAIT FOR LSN '$target_lsn'
		WITH (MODE 'primary_flush', no_throw);
	\\echo wait_finished
]);
$flush_wake_primary->wait_for_event('client backend',
	'wait-for-lsn-after-register');

is( $flush_wake_primary->safe_psql(
		'postgres', qq[
		SELECT test_wait_lsn_waiter_is_registered(
			$waiter_pid, 'primary_flush', '$target_lsn')
	]),
	't',
	'primary_flush waiter is registered before the implicit flush');

# A 2MB nontransactional, non-flushing logical message assigns no XID and
# dirties no relation buffers.  With four WAL buffers, it must recycle through
# the target.  Keep its transaction open so implicit transaction completion
# cannot call XLogSetAsyncXactLSN(); the xid-less rollback writes no WAL.
$writer->query_safe('BEGIN');
$writer->query_safe(
	q[
	SELECT pg_logical_emit_message(
		false, 'wfl', repeat('x', 2 * 1024 * 1024), false)
]);

is( $writer->query_safe(
		"SELECT pg_current_wal_flush_lsn() >= '$target_lsn'::pg_lsn"),
	't',
	'finishing a segment advanced flush through the target');

# The waiter is still parked, so only a progress waker can remove it.
is( $flush_wake_primary->safe_psql(
		'postgres', qq[
		SELECT test_wait_lsn_waiter_is_registered(
			$waiter_pid, 'primary_flush', '$target_lsn')
	]),
	'f',
	'implicit segment flush removes the primary_flush waiter');

$flush_wake_primary->safe_psql(
	'postgres', q[
	SELECT injection_points_detach('wait-for-lsn-after-register');
	SELECT injection_points_wakeup('wait-for-lsn-after-register');
]);

like($waiter->query_until(qr/^wait_finished\r?$/m, ''),
	qr/^success\r?$/m, 'primary_flush waiter returns success after release');

# Detach first so that the WAL writer cannot immediately re-enter the point.
$flush_wake_primary->safe_psql(
	'postgres', q[
	SELECT injection_points_detach('walwriter-before-background-flush');
	SELECT injection_points_wakeup('walwriter-before-background-flush');
]);

$writer->query_safe('ROLLBACK');
$writer->quit;
$waiter->quit;
$flush_wake_primary->stop;

done_testing();
