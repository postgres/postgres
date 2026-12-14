
# Copyright (c) 2026, PostgreSQL Global Development Group

# Test parallel autovacuum behavior

use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

if ($ENV{enable_injection_points} ne 'yes')
{
	plan skip_all => 'Injection points not supported by this build';
}

# Before each test we should disable autovacuum for 'test_autovac' table and
# generate some dead tuples in it.
sub prepare_for_next_test
{
	my ($node, $test_number) = @_;

	$node->safe_psql(
		'postgres', qq{
		ALTER TABLE test_autovac SET (autovacuum_enabled = false);
		UPDATE test_autovac SET col_1 = $test_number;
	});
}

my $node = PostgreSQL::Test::Cluster->new('main');

$node->init('auth_extra' => [ '--create-role', 'regress_dbowner' ]);

# Limit to one autovacuum worker and disable autovacuum logging globally
# (enabled only on the test table) so that log checks below match only
# activity on the expected table.
#
# Effectively disable autovacuum for all tables except the ones the test
# re-enables via reloptions.  A worker spawned by catalog churn would skew
# the cost balance, and an injection point attached below would trap it,
# eating the only free worker slot.
$node->append_conf(
	'postgresql.conf', qq{
autovacuum_max_workers = 1
autovacuum_worker_slots = 2
autovacuum_max_parallel_workers = 2
max_worker_processes = 10
max_parallel_workers = 10
log_min_messages = debug2
autovacuum_naptime = '1s'
min_parallel_index_scan_size = 0
log_autovacuum_min_duration = -1
autovacuum_vacuum_threshold = 100000
autovacuum_analyze_threshold = 100000
autovacuum_vacuum_insert_threshold = -1
});
$node->start;

# Check if the extension injection_points is available, as it may be
# possible that this script is run with installcheck, where the module
# would not be installed by default.
if (!$node->check_extension('injection_points'))
{
	plan skip_all => 'Extension injection_points not installed';
}

# Create all functions needed for testing
$node->safe_psql(
	'postgres', qq{
	CREATE EXTENSION injection_points;
});

my $indexes_num = 3;
my $initial_rows_num = 10_000;
my $autovacuum_parallel_workers = 2;

# Create table and fill it with some data
$node->safe_psql(
	'postgres', qq{
	CREATE TABLE test_autovac (
		id SERIAL PRIMARY KEY,
		col_1 INTEGER,  col_2 INTEGER,  col_3 INTEGER,  col_4 INTEGER
	) WITH (autovacuum_parallel_workers = $autovacuum_parallel_workers,
			autovacuum_vacuum_threshold = 50,
			log_autovacuum_min_duration = 0);

	INSERT INTO test_autovac
	SELECT
		g AS col1,
		g + 1 AS col2,
		g + 2 AS col3,
		g + 3 AS col4
	FROM generate_series(1, $initial_rows_num) AS g;
});

# Create specified number of b-tree indexes on the table
$node->safe_psql(
	'postgres', qq{
	DO \$\$
	DECLARE
		i INTEGER;
	BEGIN
		FOR i IN 1..$indexes_num LOOP
			EXECUTE format('CREATE INDEX idx_col_\%s ON test_autovac (col_\%s);', i, i);
		END LOOP;
	END \$\$;
});

# Test 1 :
# Our table has enough indexes and appropriate reloptions, so autovacuum must
# be able to process it in parallel mode. Just check if it can do it.

prepare_for_next_test($node, 1);
my $log_offset = -s $node->logfile;

$node->safe_psql(
	'postgres', qq{
	ALTER TABLE test_autovac SET (autovacuum_enabled = true);
});

# Wait for parallel autovacuum to complete; check worker count matches reloptions.
$node->wait_for_log(
	qr/parallel workers: index vacuum: 2 planned, 2 launched in total/,
	$log_offset);
ok(1, "parallel autovacuum on test_autovac table");

# Test 2:
# Check whether parallel autovacuum leader can propagate cost-based parameters
# to the parallel workers.

prepare_for_next_test($node, 2);
$log_offset = -s $node->logfile;

$node->safe_psql(
	'postgres', qq{
	SELECT injection_points_attach('autovacuum-start-parallel-vacuum', 'wait');

	ALTER TABLE test_autovac SET (autovacuum_parallel_workers = 1, autovacuum_enabled = true);
});

# Wait until parallel autovacuum is inited
$node->wait_for_event('autovacuum worker',
	'autovacuum-start-parallel-vacuum');

# Update the shared cost-based delay parameters.
$node->safe_psql(
	'postgres', qq{
	ALTER SYSTEM SET autovacuum_vacuum_cost_limit = 500;
	ALTER SYSTEM SET autovacuum_vacuum_cost_delay = 5;
	ALTER SYSTEM SET vacuum_cost_page_miss = 10;
	ALTER SYSTEM SET vacuum_cost_page_dirty = 10;
	ALTER SYSTEM SET vacuum_cost_page_hit = 10;
	ALTER SYSTEM SET track_cost_delay_timing = on;
	SELECT pg_reload_conf();
});

# Resume the leader process to update the shared parameters during heap scan (i.e.
# vacuum_delay_point() is called) and launch a parallel vacuum worker, but it stops
# before vacuuming indexes due to the injection point.
$node->safe_psql(
	'postgres', qq{
	SELECT injection_points_wakeup('autovacuum-start-parallel-vacuum');
});

# Check whether parallel worker successfully updated all parameters during
# index processing.
$node->wait_for_log(
	qr/parallel autovacuum worker updated cost params: cost_limit=500, cost_delay=5, cost_page_miss=10, cost_page_dirty=10, cost_page_hit=10, track_cost_delay_timing=yes/,
	$log_offset);

# Cleanup
$node->safe_psql(
	'postgres', qq{
	SELECT injection_points_detach('autovacuum-start-parallel-vacuum');
});

ok(1,
	"vacuum delay parameter changes are propagated to parallel vacuum workers"
);

# Test 3:
# Check whether a cost limit rebalance reaches the parallel workers. The
# leader pauses right after taking the shared cost param snapshot
# (balance = 1, limit 500), then a second autovacuum worker joins the
# balance (balance = 2, limit 250) and is held there for the rest of the
# test. After resume, the parallel workers' first parameter load must show
# the rebalanced 250, not the snapshotted 500.

# Second worker's table lives in another database: no cost reloptions, so it
# participates in balancing.
$node->safe_psql('postgres', 'CREATE DATABASE regress_db2');
$node->safe_psql(
	'regress_db2', qq{
	CREATE TABLE filler (id int)
		WITH (autovacuum_enabled = false, autovacuum_vacuum_threshold = 50);
	INSERT INTO filler SELECT g FROM generate_series(1, 1000) g;
});

# Allow a second autovacuum worker.
$node->safe_psql(
	'postgres', qq{
	ALTER SYSTEM SET autovacuum_max_workers = 2;
	SELECT pg_reload_conf();
});

prepare_for_next_test($node, 3);
$node->safe_psql('regress_db2', 'UPDATE filler SET id = id + 1');

my $db2oid = $node->safe_psql('postgres',
	"SELECT oid FROM pg_database WHERE datname = 'regress_db2'");
my $filleroid =
  $node->safe_psql('regress_db2', "SELECT 'filler'::regclass::oid");

$log_offset = -s $node->logfile;

# Pause the leader after the shared cost param snapshot. The leader is past
# the hold point below by then, so that one only catches the second worker.
$node->safe_psql('postgres',
	"SELECT injection_points_attach('autovacuum-start-parallel-vacuum', 'wait')"
);
$node->safe_psql('postgres',
	'ALTER TABLE test_autovac SET (autovacuum_enabled = true)');
$node->wait_for_event('autovacuum worker',
	'autovacuum-start-parallel-vacuum');

# Second worker -> balance = 2. Hold it there: if it were allowed to finish,
# the balance would drop back to 1 before the leader resumes.
$node->safe_psql('postgres',
	"SELECT injection_points_attach('autovacuum-worker-cost-balanced', 'wait')"
);
$node->safe_psql('regress_db2',
	'ALTER TABLE filler SET (autovacuum_enabled = true)');
$node->wait_for_log(
	qr/VacuumUpdateCosts\(db=$db2oid, rel=$filleroid, dobalance=yes, cost_limit=250,/,
	$log_offset);

$node->safe_psql('postgres',
	"SELECT injection_points_wakeup('autovacuum-start-parallel-vacuum')");
$node->safe_psql('postgres',
	"SELECT injection_points_detach('autovacuum-start-parallel-vacuum')");

# First param load must show the rebalanced limit.
$node->wait_for_log(
	qr/parallel autovacuum worker updated cost params: cost_limit=\d+,/,
	$log_offset);
my $log = slurp_file($node->logfile, $log_offset);
my @limits =
  $log =~ /parallel autovacuum worker updated cost params: cost_limit=(\d+),/g;
note("parallel worker cost_limit sequence: @limits");
is($limits[0], '250', 'parallel workers see the rebalanced cost limit');

# Release the second worker.
$node->safe_psql('postgres',
	"SELECT injection_points_wakeup('autovacuum-worker-cost-balanced')");
$node->safe_psql('postgres',
	"SELECT injection_points_detach('autovacuum-worker-cost-balanced')");

# Test 4:
# Check that DROP DATABASE FORCE run by a non-superuser terminates both an
# autovacuum worker and its parallel workers.
$node->safe_psql(
	'postgres', qq{
	DROP TABLE test_autovac;
	CREATE ROLE regress_dbowner LOGIN IN ROLE pg_signal_backend;
	ALTER DATABASE regress_db2 OWNER TO regress_dbowner;
	SELECT injection_points_attach('parallel-vacuum-worker-start', 'wait');
});

$node->safe_psql(
	'regress_db2', qq{
	CREATE TABLE tbl_fddb (a int, b int)
	  WITH (autovacuum_parallel_workers = 1, autovacuum_vacuum_threshold = 1);
	INSERT INTO tbl_fddb SELECT g, g FROM generate_series(1, 100) g;
	CREATE INDEX tbl_fddb_a ON tbl_fddb (a);
	CREATE INDEX tbl_fddb_b ON tbl_fddb (b);
	DELETE FROM tbl_fddb;
});

$node->wait_for_event('parallel worker', 'parallel-vacuum-worker-start');

$log_offset = -s $node->logfile;

my $psql_err = '';
$node->psql(
	'postgres',
	'DROP DATABASE regress_db2 WITH (FORCE)',
	connstr => $node->connstr('postgres') . ' user=regress_dbowner',
	stderr => \$psql_err);
is($psql_err, '', 'no error from DROP DATABASE FORCE');

ok( $node->log_contains(
		qr/FATAL: .*terminating background worker "parallel worker" due to administrator command/,
		$log_offset),
	'DROP DATABASE FORCE terminates parallel autovacuum workers');

# No wakeup, the held worker is already gone.
$node->safe_psql('postgres',
	"SELECT injection_points_detach('parallel-vacuum-worker-start')");

# Test 5:
# Check that a role with privileges of pg_signal_autovacuum_worker can
# terminate a parallel worker launched by an autovacuum worker.
$node->safe_psql(
	'postgres', qq{
	CREATE ROLE regress_signal_av IN ROLE pg_signal_autovacuum_worker;
	SELECT injection_points_attach('parallel-vacuum-worker-start', 'wait');
	CREATE TABLE tbl_signal (a int, b int)
	  WITH (autovacuum_parallel_workers = 1, autovacuum_vacuum_threshold = 1);
	INSERT INTO tbl_signal SELECT g, g FROM generate_series(1, 100) g;
	CREATE INDEX tbl_signal_a ON tbl_signal (a);
	CREATE INDEX tbl_signal_b ON tbl_signal (b);
	DELETE FROM tbl_signal;
});

$node->wait_for_event('parallel worker', 'parallel-vacuum-worker-start');

my $worker_pid = $node->safe_psql(
	'postgres', qq{
	SELECT pid FROM pg_stat_activity
	WHERE backend_type = 'parallel worker'
	  AND wait_event = 'parallel-vacuum-worker-start';
});

# Detach the injection point so that it doesn't hold the parallel worker
# again when autovacuum retries the table.  The held worker keeps waiting.
$node->safe_psql('postgres',
	"SELECT injection_points_detach('parallel-vacuum-worker-start')");

$log_offset = -s $node->logfile;

my $result = $node->safe_psql(
	'postgres', qq{
	SET ROLE regress_signal_av;
	SELECT pg_terminate_backend($worker_pid);
});
is($result, 't',
	'pg_signal_autovacuum_worker can terminate parallel autovacuum workers');

$node->wait_for_log(
	qr/FATAL: .*terminating background worker "parallel worker" due to administrator command/,
	$log_offset);

$node->stop;
done_testing();
