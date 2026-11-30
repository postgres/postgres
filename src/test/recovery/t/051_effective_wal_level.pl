# Copyright (c) 2025-2026, PostgreSQL Global Development Group
#
# Test that effective_wal_level changes upon logical replication slot creation
# and deletion.

use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

# Check both wal_level and effective_wal_level values on the given node
# are expected.
sub test_wal_level
{
	my ($node, $expected, $msg) = @_;

	is( $node->safe_psql(
			'postgres',
			qq[select current_setting('wal_level'), current_setting('effective_wal_level');]
		),
		"$expected",
		"$msg");
}

# Wait for the checkpointer to decrease effective_wal_level to 'replica'.
sub wait_for_logical_decoding_disabled
{
	my ($node) = @_;

	$node->poll_query_until('postgres',
		qq[select current_setting('effective_wal_level') = 'replica';]);
}

# Close a background psql session and wait for its server backend to finish
# exit processing so that its local injection point names can be safely reused.
sub quit_and_wait
{
	my ($node, $background_psql, $backend_pid) = @_;

	die "invalid backend PID: $backend_pid" unless $backend_pid =~ /^\d+$/;
	$background_psql->quit;
	$node->poll_query_until('postgres',
		qq[select count(*) = 0 from pg_stat_activity where pid = $backend_pid]
	) or die "timed out waiting for backend $backend_pid to exit";
}

# Initialize the primary server with wal_level = 'replica'.
my $primary = PostgreSQL::Test::Cluster->new('primary');
$primary->init(allows_streaming => 1);
$primary->append_conf('postgresql.conf', "log_min_messages = debug1");
$primary->start();

# Check both initial wal_level and effective_wal_level values.
test_wal_level($primary, "replica|replica",
	"wal_level and effective_wal_level start with the same value 'replica'");

# Create a physical slot and verify that it doesn't affect effective_wal_level.
$primary->safe_psql('postgres',
	qq[select pg_create_physical_replication_slot('test_phy_slot', false, false)]
);
test_wal_level($primary, "replica|replica",
	"effective_wal_level doesn't change with a new physical slot");
$primary->safe_psql('postgres',
	qq[select pg_drop_replication_slot('test_phy_slot')]);

# Create a temporary logical slot but exit without releasing it explicitly.
# This enables logical decoding but skips disabling it and delegates to the
# checkpointer.
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_tmp_slot', 'test_decoding', true)]
);
ok( $primary->log_contains(
		"logical decoding is enabled upon creating a new logical replication slot"
	),
	"logical decoding has been enabled upon creating a temp slot");

# Wait for the checkpointer to disable logical decoding.
wait_for_logical_decoding_disabled($primary);

# Test that logical decoding is disabled after repack
$primary->safe_psql('postgres', qq[create table foo(a int primary key)]);
$primary->safe_psql('postgres', qq[repack (concurrently) foo;]);
ok( $primary->log_contains(
		"logical decoding is enabled upon creating a new logical replication slot"
	),
	"logical decoding enabled by repack");

# Wait for the checkpointer to disable logical decoding.
wait_for_logical_decoding_disabled($primary);
test_wal_level($primary, "replica|replica",
	"logical decoding disabled after repack");

# Test that a backend applies an XLogLogicalInfo update that it received
# while its transaction block was in the failed state, once the block ends.
# The failed transaction keeps its XID until ROLLBACK, so the update is
# deferred; it must not be carried over into the next transaction.
my $psql_aborted = $primary->background_psql('postgres', on_error_stop => 0);
$psql_aborted->query_safe(q[begin; select pg_current_xact_id();]);
my ($aborted_out, $aborted_ret) = $psql_aborted->query(q[select 1/0;]);
is($aborted_ret, 1, "transaction block failed");
$psql_aborted->{stderr} = '';

# Enable logical decoding while the backend is idle in the failed transaction
# block.  This waits for all backends to absorb the barrier.
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_aborted_slot', 'test_decoding')]
);

# Check the value in the transaction right after ROLLBACK.  Note that both
# commands need to be sent together, as query_safe() appends an empty query
# that would run in its own transaction and apply the deferred update.
is( $psql_aborted->query_safe(
		q[rollback; select current_setting('effective_wal_level');]),
	'logical',
	"effective_wal_level is updated after rolling back a failed transaction block"
);
$psql_aborted->quit;

$primary->safe_psql('postgres',
	qq[select pg_drop_replication_slot('test_aborted_slot')]);
wait_for_logical_decoding_disabled($primary);

# Create a new logical slot and check that effective_wal_level must be increased
# to 'logical'.
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_slot', 'pgoutput')]);
test_wal_level($primary, "replica|logical",
	"effective_wal_level increased to 'logical' upon a logical slot creation"
);

# Restart the server and check again.
$primary->restart();
test_wal_level($primary, "replica|logical",
	"effective_wal_level remains 'logical' even after a server restart");

# Create and drop another logical slot, then verify that effective_wal_level remains
# 'logical'.
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_slot2', 'pgoutput')]);
$primary->safe_psql('postgres',
	qq[select pg_drop_replication_slot('test_slot2')]);
test_wal_level($primary, "replica|logical",
	"effective_wal_level stays 'logical' as one slot remains");

# Verify that the server cannot start with wal_level='minimal' when there is
# at least one replication slot.
$primary->adjust_conf('postgresql.conf', 'wal_level', 'minimal');
$primary->adjust_conf('postgresql.conf', 'max_wal_senders', '0');
$primary->stop;

command_fails(
	[
		'pg_ctl',
		'--pgdata' => $primary->data_dir,
		'--log' => $primary->logfile,
		'start',
	],
	"cannot start server with wal_level='minimal' as there is in-use logical slot"
);

my $logfile = slurp_file($primary->logfile());
like(
	$logfile,
	qr/logical replication slot "test_slot" exists, but "wal_level" < "replica"/,
	'logical slots requires logical decoding enabled at server startup');

# Revert the modified settings.
$primary->adjust_conf('postgresql.conf', 'wal_level', 'replica');
$primary->adjust_conf('postgresql.conf', 'max_wal_senders', '10');

# Add other settings to test if we disable logical decoding when invalidating the last
# logical slot.
$primary->append_conf(
	'postgresql.conf',
	qq[
min_wal_size = 32MB
max_wal_size = 32MB
max_slot_wal_keep_size = 16MB
]);
$primary->start;

# Advance WAL and verify that the slot gets invalidated.
$primary->advance_wal(2);
$primary->safe_psql('postgres', qq[CHECKPOINT]);
is( $primary->safe_psql(
		'postgres',
		qq[
select invalidation_reason = 'wal_removed' from pg_replication_slots where slot_name = 'test_slot';
			     ]),
	't',
	'test_slot gets invalidated due to wal_removed');

# Verify that logical decoding is disabled after invalidating the last logical slot.
wait_for_logical_decoding_disabled($primary);
test_wal_level($primary, "replica|replica",
	"effective_wal_level got decreased to 'replica' after invalidating the last logical slot"
);

# Revert the modified settings, and restart the server.
$primary->adjust_conf('postgresql.conf', 'max_slot_wal_keep_size', undef);
$primary->adjust_conf('postgresql.conf', 'min_wal_size', undef);
$primary->adjust_conf('postgresql.conf', 'max_wal_size', undef);
$primary->restart;

# Recreate the logical slot to enable logical decoding again.
$primary->safe_psql('postgres',
	qq[select pg_drop_replication_slot('test_slot')]);
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_slot', 'pgoutput')]);

# Take backup during the effective_wal_level being 'logical'. But note that
# replication slots are not included in the backup.
$primary->backup('my_backup');

# Initialize standby1 node.
my $standby1 = PostgreSQL::Test::Cluster->new('standby1');
$standby1->init_from_backup($primary, 'my_backup', has_streaming => 1);
$standby1->start;

# Creating a logical slot on standby should succeed as the primary enables
# it.
$primary->wait_for_replay_catchup($standby1);
$standby1->create_logical_slot_on_standby($primary, 'standby1_slot',
	'postgres');

# Promote the standby1 node that has one logical slot. So effective_wal_level
# remains 'logical' even after the promotion.
$standby1->promote;
test_wal_level($standby1, "replica|logical",
	"effective_wal_level remains 'logical' even after the promotion");

# Confirm if we can create a logical slot after the promotion.
$standby1->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('standby1_slot2', 'pgoutput')]
);
$standby1->stop;

# Initialize standby2 node and start it with wal_level = 'logical'.
my $standby2 = PostgreSQL::Test::Cluster->new('standby2');
$standby2->init_from_backup($primary, 'my_backup', has_streaming => 1);
$standby2->append_conf('postgresql.conf', qq[wal_level = 'logical']);
$standby2->start();
$standby2->backup('my_backup3');

# Initialize cascade standby and start with wal_level = 'replica'.
my $cascade = PostgreSQL::Test::Cluster->new('cascade');
$cascade->init_from_backup($standby2, 'my_backup3', has_streaming => 1);
$cascade->adjust_conf('postgresql.conf', 'wal_level', 'replica');
$cascade->start();

# Regardless of their wal_level values, effective_wal_level values on the
# standby and the cascaded standby depend on the primary's value, 'logical'.
test_wal_level($standby2, "logical|logical",
	"check wal_level and effective_wal_level on standby");
test_wal_level($cascade, "replica|logical",
	"check wal_level and effective_wal_level on cascaded standby");

# Drop the primary's last logical slot, decreasing effective_wal_level to
# 'replica' on all nodes.
$primary->safe_psql('postgres',
	qq[select pg_drop_replication_slot('test_slot')]);
wait_for_logical_decoding_disabled($primary);

$primary->wait_for_replay_catchup($standby2);
$standby2->wait_for_replay_catchup($cascade, $primary);

test_wal_level($primary, "replica|replica",
	"effective_wal_level got decreased to 'replica' on primary");
test_wal_level($standby2, "logical|replica",
	"effective_wal_level got decreased to 'replica' on standby");
test_wal_level($cascade, "replica|replica",
	"effective_wal_level got decreased to 'replica' on cascaded standby");

# Promote standby2, increasing effective_wal_level to 'logical' as its wal_level
# is set to 'logical'.
$standby2->promote;

# Verify that effective_wal_level is increased to 'logical' on the cascaded standby.
$standby2->wait_for_replay_catchup($cascade);
test_wal_level($cascade, "replica|logical",
	"effective_wal_level got increased to 'logical' on standby as the new primary has wal_level='logical'"
);

$standby2->stop;
$cascade->stop;

# Initialize standby3 node and start it.
my $standby3 = PostgreSQL::Test::Cluster->new('standby3');
$standby3->init_from_backup($primary, 'my_backup', has_streaming => 1);
$standby3->start;

# Create logical slots on both nodes.
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_slot', 'pgoutput')]);
$primary->wait_for_replay_catchup($standby3);
$standby3->create_logical_slot_on_standby($primary, 'standby3_slot',
	'postgres');

# Drop the logical slot from the primary, decreasing effective_wal_level to
# 'replica' on the primary, which leads to invalidating the logical slot on the
# standby due to 'wal_level_insufficient'.
$primary->safe_psql('postgres',
	qq[select pg_drop_replication_slot('test_slot')]);
wait_for_logical_decoding_disabled($primary);
test_wal_level($primary, "replica|replica",
	"effective_wal_level got decreased to 'replica' on the primary to invalidate standby's slots"
);
$standby3->poll_query_until(
	'postgres', qq[
select invalidation_reason = 'wal_level_insufficient' from pg_replication_slots where slot_name = 'standby3_slot'
			    ]);

# Restart the server to verify that the slot is successfully restored during
# startup.
$standby3->restart;

# Check that the logical decoding is not enabled on the standby3. Note that it still has
# the invalidated logical slot.
test_wal_level($standby3, "replica|replica",
	"effective_wal_level got decreased to 'replica' on standby");

my ($result, $stdout, $stderr) = $standby3->psql('postgres',
	qq[select pg_logical_slot_get_changes('standby3_slot', null, null)]);
like(
	$stderr,
	qr/ERROR:  logical decoding on standby requires "effective_wal_level" >= "logical" on the primary/,
	"cannot use logical decoding on standby as it is disabled on primary");

# Restart the primary with setting wal_level = 'logical' and create a new logical
# slot.
$primary->append_conf('postgresql.conf', qq[wal_level = 'logical']);
$primary->restart;
$primary->safe_psql('postgres',
	qq[select pg_create_logical_replication_slot('test_slot', 'pgoutput')]);

# effective_wal_level should be 'logical' on both nodes.
$primary->wait_for_replay_catchup($standby3);
test_wal_level($primary, "logical|logical",
	"check WAL levels on the primary node");
test_wal_level($standby3, "replica|logical",
	"effective_wal_level got increased to 'logical' again on standby");

# Set wal_level to 'replica' and restart the primary. Since one logical slot
# is still present on the primary, effective_wal_level remains 'logical' even
# if wal_level got decreased to 'replica'.
$primary->adjust_conf('postgresql.conf', 'wal_level', 'replica');
$primary->restart;
$primary->wait_for_replay_catchup($standby3);

# Verify that the effective_wal_level remains 'logical' on both nodes
test_wal_level($primary, "replica|logical",
	"effective_wal_level remains 'logical' on primary even after setting wal_level to 'replica'"
);
test_wal_level($standby3, "replica|logical",
	"effective_wal_level remains 'logical' on standby even after setting wal_level to 'replica' on primary"
);

# Promote the standby3 and verify that effective_wal_level got decreased to
# 'replica' after the promotion since there is no valid logical slot.
$standby3->promote;
test_wal_level($standby3, "replica|replica",
	"effective_wal_level got decreased to 'replica' as there is no valid logical slot"
);

# Cleanup the invalidated slot.
$standby3->safe_psql('postgres',
	qq[select pg_drop_replication_slot('standby3_slot')]);

$standby3->stop;

if (   $ENV{enable_injection_points} eq 'yes'
	&& $primary->check_extension('injection_points'))
{
	# Test the race condition at end of the recovery between the startup and logical
	# decoding status change. This test requires injection points enabled.

	# Initialize standby4 and start it.
	my $standby4 = PostgreSQL::Test::Cluster->new('standby4');
	$standby4->init_from_backup($primary, 'my_backup', has_streaming => 1);
	$standby4->start;

	# Both servers have one logical slot.
	$primary->wait_for_replay_catchup($standby4);
	$standby4->create_logical_slot_on_standby($primary, 'standby4_slot',
		'postgres');

	# Enable and attach the injection point on the standby4.
	$primary->safe_psql('postgres', 'create extension injection_points');
	$primary->wait_for_replay_catchup($standby4);
	$standby4->safe_psql('postgres',
		qq[select injection_points_attach('startup-logical-decoding-status-change-end-of-recovery', 'wait');]
	);

	# Trigger promotion with no wait, and wait for the startup process to reach
	# the injection point.
	$standby4->safe_psql('postgres', qq[select pg_promote(false)]);
	note('promote the standby and waiting for injection_point');
	$standby4->wait_for_event('startup',
		'startup-logical-decoding-status-change-end-of-recovery');
	note(
		"injection_point 'startup-logical-decoding-status-change-end-of-recovery' is reached"
	);

	# Drop the logical slot, requesting to disable logical decoding to the checkpointer.
	$standby4->safe_psql('postgres',
		qq[select pg_drop_replication_slot('standby4_slot');]);

	# Resume the startup process to complete the recovery.
	$standby4->safe_psql('postgres',
		qq[select injection_points_wakeup('startup-logical-decoding-status-change-end-of-recovery')]
	);

	# Verify that logical decoding got disabled after the recovery.
	wait_for_logical_decoding_disabled($standby4);
	test_wal_level($standby4, "replica|replica",
		"effective_wal_level properly got decreased to 'replica'");
	$standby4->stop;

	# Test the abort process of logical decoding activation. We drop the primary's
	# slot to decrease its effective_wal_level to 'replica'.
	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('test_slot')]);
	wait_for_logical_decoding_disabled($primary);
	test_wal_level($primary, "replica|replica",
		"effective_wal_level got decreased to 'replica' on primary");

	# Test that concurrent activations don't write redundant status-change records.

	# Start a psql session and stop it in the middle of the activation process.
	my $psql_create_slot = $primary->background_psql('postgres');
	my $psql_create_slot_pid =
	  $psql_create_slot->query_safe('select pg_backend_pid()');
	$psql_create_slot->query_until(
		qr/create_slot_1/,
		q(\echo create_slot_1
select injection_points_set_local();
select injection_points_attach('logical-decoding-activation', 'wait');
select pg_create_logical_replication_slot('slot_1', 'test_decoding');
));
	$primary->wait_for_event('client backend', 'logical-decoding-activation');
	note("injection_point 'logical-decoding-activation' is reached");

	# A second backend concurrently enables logical decoding and finishes creating
	# its slot, writing the status-change record. The slot reserves its decoding
	# start point after its own status-change record.
	$primary->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('slot_2', 'test_decoding')]
	);
	test_wal_level($primary, "replica|logical",
		"logical decoding enabled by the first of two concurrent activations"
	);

	# Resume the first backend to complete the slot creation. It must not write
	# a second redundant status-change record as logical decoding is already
	# enabled.
	$primary->safe_psql('postgres',
		qq[select injection_points_wakeup('logical-decoding-activation')]);

	# Let the released backend finish creating its slot.
	quit_and_wait($primary, $psql_create_slot, $psql_create_slot_pid);

	# Decode from slot_2, whose start point precedes where a redundant
	# status-change record would have been written; this fails in xlog_decode()
	# if one exists.
	is( $primary->safe_psql(
			'postgres',
			qq[SELECT count(*) FROM pg_logical_slot_get_changes('slot_2', NULL, NULL, 'skip-empty-xacts', '1')]
		),
		0,
		'decoding a concurrently-created slot succeeds');

	# Restore the disabled state for the tests that follow.
	$primary->safe_psql(
		'postgres',
		qq[
select pg_drop_replication_slot('slot_1');
select pg_drop_replication_slot('slot_2');
]);
	wait_for_logical_decoding_disabled($primary);

	# Test logging a standby snapshot during the activation. An assertion in
	# LogStandbySnapshot() fails if ProcArrayLock is released too early.

	# Use a transaction with an XID to delay its XLogLogicalInfo cache update.
	# Disable debug_parallel_query so pg_log_standby_snapshot() runs in the
	# leader backend where the local injection point is attached.
	my $psql_snapshot = $primary->background_psql('postgres');
	$psql_snapshot->query_safe(
		q[
set debug_parallel_query = off;
select injection_points_set_local();
select injection_points_attach('log-standby-snapshot', 'wait');
begin;
select pg_current_xact_id();
]);

	# Stop the activation right before enabling logical decoding.
	$psql_create_slot = $primary->background_psql('postgres');
	$psql_create_slot_pid =
	  $psql_create_slot->query_safe('select pg_backend_pid()');
	$psql_create_slot->query_until(
		qr/create_slot_snapshot/,
		q(\echo create_slot_snapshot
select injection_points_set_local();
select injection_points_attach('logical-decoding-activation', 'wait');
select pg_create_logical_replication_slot('slot_snapshot', 'test_decoding');
));
	$primary->wait_for_event('client backend', 'logical-decoding-activation');

	# Stop logging a standby snapshot before collecting running transactions.
	$psql_snapshot->query_until(
		qr/log_snapshot/,
		q(\echo log_snapshot
select pg_log_standby_snapshot();
));
	$primary->wait_for_event('client backend', 'log-standby-snapshot');

	# Let the activation complete, then resume logging the snapshot.
	my $snapshot_log_offset = -s $primary->logfile;
	$primary->safe_psql('postgres',
		qq[select injection_points_wakeup('logical-decoding-activation')]);
	$primary->wait_for_log(
		"logical decoding is enabled upon creating a new logical replication slot",
		$snapshot_log_offset);
	$primary->safe_psql('postgres',
		qq[select injection_points_wakeup('log-standby-snapshot')]);

	# The slot creation waits for the transaction to finish.
	$psql_snapshot->query_safe('commit');
	$psql_snapshot->quit;
	quit_and_wait($primary, $psql_create_slot, $psql_create_slot_pid);
	test_wal_level($primary, "replica|logical",
		"standby snapshot is logged during the activation of logical decoding"
	);

	# Restore the disabled state for the tests that follow.
	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('slot_snapshot')]);
	wait_for_logical_decoding_disabled($primary);

	# Test a race when logical decoding activation is concurrently interrupted.

	# Start a psql session to test the case where the activation process is
	# interrupted.
	$psql_create_slot =
	  $primary->background_psql('postgres', on_error_stop => 0);
	$psql_create_slot_pid =
	  $psql_create_slot->query_safe('select pg_backend_pid()');

	# Start the logical decoding activation process upon creating the logical
	# slot, but it will wait due to the injection point.
	$psql_create_slot->query_until(
		qr/create_slot_canceled/,
		q(\echo create_slot_canceled
select injection_points_set_local();
select injection_points_attach('logical-decoding-activation', 'wait');
select pg_create_logical_replication_slot('slot_canceled', 'pgoutput');
));

	$primary->wait_for_event('client backend', 'logical-decoding-activation');
	note("injection_point 'logical-decoding-activation' is reached");

	# Cancel the backend initiated by $psql_create_slot, aborting its activation
	# process.
	$primary->safe_psql(
		'postgres',
		qq[
select pg_cancel_backend(pid) from pg_stat_activity where query ~ 'slot_canceled' and pid <> pg_backend_pid()
]);

	# Verify that the backend aborted the activation process.
	$primary->wait_for_log("aborting logical decoding activation process");
	wait_for_logical_decoding_disabled($primary);
	pass("the activation process aborted");

	quit_and_wait($primary, $psql_create_slot, $psql_create_slot_pid);

	# Test concurrent activation processes run and one is interrupted.
	$psql_create_slot =
	  $primary->background_psql('postgres', on_error_stop => 0);
	$psql_create_slot_pid =
	  $psql_create_slot->query_safe('select pg_backend_pid()');

	# Start a psql session and stops in the middle of the activation
	# process.
	$psql_create_slot->query_until(
		qr/create_slot_canceled/,
		q(\echo create_slot_canceled
select injection_points_set_local();
select injection_points_attach('logical-decoding-activation', 'wait');
select pg_create_logical_replication_slot('slot_canceled2', 'pgoutput');
));
	$primary->wait_for_event('client backend', 'logical-decoding-activation');
	note("injection_point 'logical-decoding-activation' is reached");

	# Another backend concurrently enables logical decoding.
	$primary->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('test_slot2', 'pgoutput')]
	);

	# Concurrent slot creation should not be blocked. So wait until
	# test_slot2 is created and logical decoding is enabled.
	test_wal_level($primary, "replica|logical",
		"the concurrent activation has done properly");

	# Cancel the backend initiated by $psql_create_slot, aborting its activation
	# process.
	my $log_offset = -s $primary->logfile;
	$primary->safe_psql(
		'postgres',
		qq[
select pg_cancel_backend(pid) from pg_stat_activity where query ~ 'slot_canceled2' and pid <> pg_backend_pid()
]);
	# Canceling the backend should not affect the concurrent slot creation.
	$primary->wait_for_log("canceling statement due to user request",
		$log_offset);
	test_wal_level($primary, "replica|logical",
		"effective_wal_level remains 'logical' even after the concurrent activation is interrupted"
	);

	quit_and_wait($primary, $psql_create_slot, $psql_create_slot_pid);

	# Test races between the deactivation of logical decoding and slot
	# creation during recovery. Logical decoding can be deactivated while a
	# logical slot is being created on a standby, either by replaying an
	# XLOG_LOGICAL_DECODING_STATUS_CHANGE record or by the end-of-recovery
	# transition upon promotion. Slot creation paths must detect the
	# deactivation after creating their slot and fail cleanly, instead
	# of leaving a slot that cannot be decoded.

	# Restore the disabled state, and disable autovacuum so that the primary
	# assigns no XIDs, keeping the slot synchronization test below
	# deterministic.
	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('test_slot2')]);
	wait_for_logical_decoding_disabled($primary);
	$primary->safe_psql(
		'postgres', qq[
alter system set autovacuum = off;
select pg_reload_conf();
]);

	# Initialize standby5 node, setting up the requirements for slot
	# synchronization.
	$primary->safe_psql('postgres',
		qq[select pg_create_physical_replication_slot('phys_slot')]);
	my $standby5 = PostgreSQL::Test::Cluster->new('standby5');
	$standby5->init_from_backup($primary, 'my_backup', has_streaming => 1);
	my $connstr = $primary->connstr;
	$standby5->append_conf(
		'postgresql.conf', qq[
primary_slot_name = 'phys_slot'
primary_conninfo = '$connstr dbname=postgres'
hot_standby_feedback = on
]);
	$standby5->start;

	# Test that slot synchronization doesn't persist a slot whose remote
	# slot information was fetched before a deactivation was replayed.
	# Otherwise, the slot would survive with a restart_lsn preceding the
	# deactivation, as the slot invalidation performed by the replay cannot
	# find the slot that is not created yet.

	# Enable logical decoding by creating a failover slot, and wait for the
	# standby to replay the activation.
	$primary->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('sync_slot', 'test_decoding', false, false, true)]
	);
	$primary->wait_for_replay_catchup($standby5);
	test_wal_level($standby5, "replica|logical",
		"logical decoding got activated on standby5");

	# Start slot synchronization, stopping it after fetching the remote slot
	# information but before creating the local slot.  Note that this point
	# waits when reaching the creation of slot "sync_slot".
	my $psql_sync_slot = $standby5->background_psql('postgres');
	my $psql_sync_slot_pid =
	  $psql_sync_slot->query_safe('select pg_backend_pid()');
	$psql_sync_slot->query_until(
		qr/sync_slots/,
		q(\echo sync_slots
select injection_points_set_local();
select injection_points_attach('replication-slot-create-begin', 'wait', 'sync_slot');
select pg_sync_replication_slots();
));
	$standby5->wait_for_event('client backend',
		'replication-slot-create-begin');
	note("injection_point 'replication-slot-create-begin' is reached");

	# Drop the last logical slot on the primary and wait for the standby to
	# replay the deactivation.
	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('sync_slot')]);
	wait_for_logical_decoding_disabled($primary);
	$primary->wait_for_replay_catchup($standby5);
	test_wal_level($standby5, "replica|replica",
		"logical decoding got deactivated on standby5");

	# Resume the slot synchronization; it must skip persisting the slot.
	$log_offset = -s $standby5->logfile;
	$standby5->safe_psql('postgres',
		qq[select injection_points_wakeup('replication-slot-create-begin')]);
	$standby5->wait_for_log(
		qr/could not synchronize replication slot "sync_slot"/, $log_offset);
	quit_and_wait($standby5, $psql_sync_slot, $psql_sync_slot_pid);
	is( $standby5->safe_psql(
			'postgres', qq[select count(*) from pg_replication_slots]),
		'0',
		"no synced slot is left behind on standby5");

	# Test the same race, but where the slot is re-created on the primary
	# before the slot synchronization resumes. Logical decoding is enabled
	# again at the time the local slot is created, so checking the logical
	# decoding status alone cannot tell that the remote slot information
	# predates the deactivation.

	$primary->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('sync_slot', 'test_decoding', false, false, true)]
	);
	$primary->wait_for_replay_catchup($standby5);
	test_wal_level($standby5, "replica|logical",
		"logical decoding got activated on standby5 for the re-creation test"
	);

	$psql_sync_slot = $standby5->background_psql('postgres');
	$psql_sync_slot_pid =
	  $psql_sync_slot->query_safe('select pg_backend_pid()');
	$psql_sync_slot->query_until(
		qr/sync_slots/,
		q(\echo sync_slots
select injection_points_set_local();
select injection_points_attach('replication-slot-create-begin', 'wait', 'sync_slot');
select pg_sync_replication_slots();
));
	$standby5->wait_for_event('client backend',
		'replication-slot-create-begin');
	note("injection_point 'replication-slot-create-begin' is reached");

	# Drop and re-create the slot, and wait for the standby to replay both
	# the deactivation and the activation.
	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('sync_slot')]);
	wait_for_logical_decoding_disabled($primary);
	$primary->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('sync_slot', 'test_decoding', false, false, true)]
	);
	my $restart_lsn = $primary->safe_psql('postgres',
		qq[select restart_lsn from pg_replication_slots where slot_name = 'sync_slot']
	);
	$primary->wait_for_replay_catchup($standby5);
	test_wal_level($standby5, "replica|logical",
		"logical decoding got deactivated and activated again on standby5");

	# Resume the slot synchronization. It must drop the slot created from
	# the stale information, and re-create it from the re-created remote slot
	# on retry.
	$log_offset = -s $standby5->logfile;
	$standby5->safe_psql(
		'postgres', qq[
select injection_points_detach('replication-slot-create-begin');
select injection_points_wakeup('replication-slot-create-begin');
]);
	$standby5->wait_for_log(
		qr/could not synchronize replication slot "sync_slot".*\n.*DETAIL:  Logical decoding was disabled after the remote slot's restart LSN/,
		$log_offset);
	$standby5->poll_query_until('postgres',
		qq[select restart_lsn >= '$restart_lsn' from pg_replication_slots where slot_name = 'sync_slot']
	  )
	  or die
	  "timed out waiting for the slot to be re-created from the re-created remote slot";

	# Drop the remote slot so that the slot synchronization has nothing left
	# to retry, keeping logical decoding enabled with another slot as the
	# slot synchronization requires it.
	$primary->safe_psql(
		'postgres', qq[
select pg_create_logical_replication_slot('test_slot4', 'test_decoding');
select pg_drop_replication_slot('sync_slot');
]);
	$primary->wait_for_replay_catchup($standby5);
	quit_and_wait($standby5, $psql_sync_slot, $psql_sync_slot_pid);

	# The slot created on retry may or may not have been persisted by the
	# time the remote slot was dropped. One more synchronization cycle
	# drops the local slot either way.
	$standby5->safe_psql('postgres', qq[select pg_sync_replication_slots()]);

	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('test_slot4')]);
	wait_for_logical_decoding_disabled($primary);
	$primary->wait_for_replay_catchup($standby5);
	is( $standby5->safe_psql(
			'postgres', qq[select count(*) from pg_replication_slots]),
		'0',
		"no synced slot is left behind on standby5 after the re-creation test"
	);

	# Test that logical slot creation on a standby fails cleanly if logical
	# decoding is concurrently deactivated by the end-of-recovery transition
	# upon promotion.

	# Enable logical decoding again.
	$primary->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('test_slot3', 'test_decoding')]
	);
	$primary->wait_for_replay_catchup($standby5);
	test_wal_level($standby5, "replica|logical",
		"logical decoding got activated again on standby5");

	# Hold the startup process right after the end-of-recovery status
	# change, before recovery actually ends.
	$standby5->safe_psql('postgres',
		qq[select injection_points_attach('startup-logical-decoding-status-change-end-of-recovery', 'wait')]
	);

	# Start creating a logical slot, stopping it before creating the slot.
	$psql_create_slot =
	  $standby5->background_psql('postgres', on_error_stop => 0);
	$psql_create_slot_pid =
	  $psql_create_slot->query_safe('select pg_backend_pid()');
	# Note that this point waits when reaching the creation of slot
	# "standby5_slot".
	$psql_create_slot->query_until(
		qr/create_standby5_slot/,
		q(\echo create_standby5_slot
select injection_points_set_local();
select injection_points_attach('replication-slot-create-begin', 'wait', 'standby5_slot');
select pg_create_logical_replication_slot('standby5_slot', 'test_decoding');
));
	$standby5->wait_for_event('client backend',
		'replication-slot-create-begin');
	note("injection_point 'replication-slot-create-begin' is reached");

	# Promote the standby without waiting; the startup process deactivates
	# logical decoding as no logical slot, and stops at the injection point,
	# still in recovery.
	$standby5->safe_psql('postgres', qq[select pg_promote(false)]);
	$standby5->wait_for_event('startup',
		'startup-logical-decoding-status-change-end-of-recovery');

	# Resume the slot creation; it must fail cleanly.
	$log_offset = -s $standby5->logfile;
	$standby5->safe_psql('postgres',
		qq[select injection_points_wakeup('replication-slot-create-begin')]);
	$standby5->wait_for_log(
		qr/ERROR: .* logical decoding on standby requires "effective_wal_level" >= "logical" on the primary/,
		$log_offset);
	quit_and_wait($standby5, $psql_create_slot, $psql_create_slot_pid);
	is( $standby5->safe_psql(
			'postgres', qq[select count(*) from pg_replication_slots]),
		'0',
		"no slot is left behind on standby5");

	# Let the promotion complete.
	$standby5->safe_psql('postgres',
		qq[select injection_points_wakeup('startup-logical-decoding-status-change-end-of-recovery')]
	);
	$standby5->safe_psql('postgres',
		qq[select injection_points_detach('startup-logical-decoding-status-change-end-of-recovery')]
	);
	$standby5->poll_query_until('postgres',
		qq[select not pg_is_in_recovery()])
	  or die "timed out waiting for promotion";

	# Retrying the slot creation on the promoted standby5 must succeed and
	# activate logical decoding.
	$standby5->safe_psql('postgres',
		qq[select pg_create_logical_replication_slot('standby5_slot', 'test_decoding')]
	);
	test_wal_level($standby5, "replica|logical",
		"logical decoding got activated on the promoted standby5 after retry"
	);
	$standby5->stop;

	# Test that logical slot creation during end-of-recovery activation does
	# not reserve a restart_lsn preceding the status-change record.

	# Disable logical decoding on the primary so that standby6 starts with
	# logical decoding disabled, then activates it upon promotion due to its
	# local wal_level = 'logical'.
	$primary->safe_psql('postgres',
		qq[select pg_drop_replication_slot('test_slot3')]);
	wait_for_logical_decoding_disabled($primary);

	my $standby6 = PostgreSQL::Test::Cluster->new('standby6');
	$standby6->init_from_backup($primary, 'my_backup', has_streaming => 1);
	$standby6->append_conf('postgresql.conf', qq[wal_level = 'logical']);
	$standby6->start;
	$primary->wait_for_replay_catchup($standby6);

	# Promote standby6 without waiting and pause the startup process right
	# after it enables logical decoding and writes the status-change record,
	# while RecoveryInProgress() is still true.
	$standby6->safe_psql(
		'postgres', qq[
select injection_points_attach('startup-logical-decoding-status-change-end-of-recovery', 'wait');
select pg_promote(false);
]);
	$standby6->wait_for_event('startup',
		'startup-logical-decoding-status-change-end-of-recovery');

	# Start creating a logical slot and wait until ReplicationSlotReserveWal()
	# sets restart_lsn while the server is still in recovery.
	$psql_create_slot =
	  $standby6->background_psql('postgres', on_error_stop => 0);
	$psql_create_slot->query_until(
		qr/create_standby6_slot/,
		q(\echo create_standby6_slot
select pg_create_logical_replication_slot('standby6_slot', 'test_decoding');
));
	$standby6->poll_query_until('postgres',
		qq[select restart_lsn is not null from pg_replication_slots where slot_name = 'standby6_slot']
	) or die "timed out waiting for standby6_slot to reserve WAL";

	# Complete promotion and log a standby snapshot so that the slot creation
	# can finish finding its decoding start point.
	$standby6->safe_psql(
		'postgres', qq[
select injection_points_detach('startup-logical-decoding-status-change-end-of-recovery');
select injection_points_wakeup('startup-logical-decoding-status-change-end-of-recovery');
]);
	$standby6->poll_query_until('postgres',
		qq[select not pg_is_in_recovery()])
	  or die "timed out waiting for standby6 promotion";
	$standby6->safe_psql('postgres', qq[select pg_log_standby_snapshot()]);
	$psql_create_slot->quit;

	is($psql_create_slot->{stderr},
		'',
		"logical slot creation succeeds during end-of-recovery activation");
	$standby6->stop;
}

$primary->stop;

done_testing();
