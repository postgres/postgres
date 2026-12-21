# Copyright (c) 2025-2026, PostgreSQL Global Development Group

# Test conflicts in logical replication
use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

###############################
# Setup
###############################

# Create a publisher node. Prepared transactions are needed by the two_phase
# tests at the end.
my $node_publisher = PostgreSQL::Test::Cluster->new('publisher');
$node_publisher->init(allows_streaming => 'logical');
$node_publisher->append_conf('postgresql.conf',
	"max_prepared_transactions = 10");
$node_publisher->start;

# Create a subscriber node
my $node_subscriber = PostgreSQL::Test::Cluster->new('subscriber');
$node_subscriber->init(allows_streaming => 'logical');
$node_subscriber->append_conf('postgresql.conf',
	"max_prepared_transactions = 10");
$node_subscriber->start;

# Create a table on publisher
$node_publisher->safe_psql('postgres',
	"CREATE TABLE conf_tab (a int PRIMARY KEY, b int UNIQUE, c int UNIQUE);");

$node_publisher->safe_psql('postgres',
	"CREATE TABLE conf_tab_2 (a int PRIMARY KEY, b int UNIQUE, c int UNIQUE);"
);

# Create same table on subscriber
$node_subscriber->safe_psql('postgres',
	"CREATE TABLE conf_tab (a int PRIMARY key, b int UNIQUE, c int UNIQUE);");

$node_subscriber->safe_psql(
	'postgres', qq[
	 CREATE TABLE conf_tab_2 (a int PRIMARY KEY, b int, c int, unique(a,b)) PARTITION BY RANGE (a);
	 CREATE TABLE conf_tab_2_p1 PARTITION OF conf_tab_2 FOR VALUES FROM (MINVALUE) TO (100);
]);

# Setup logical replication
my $publisher_connstr = $node_publisher->connstr . ' dbname=postgres';
$node_publisher->safe_psql('postgres',
	"CREATE PUBLICATION pub_tab FOR TABLE conf_tab, conf_tab_2");

# Create the subscription
my $appname = 'sub_tab';
$node_subscriber->safe_psql(
	'postgres',
	"CREATE SUBSCRIPTION sub_tab
	 CONNECTION '$publisher_connstr application_name=$appname'
	 PUBLICATION pub_tab WITH (conflict_log_destination=all)");

# Wait for initial table sync to finish
$node_subscriber->wait_for_subscription_sync($node_publisher, $appname);

##################################################
# INSERT data on Pub and Sub
##################################################

# Insert data in the publisher table
$node_publisher->safe_psql('postgres',
	"INSERT INTO conf_tab VALUES (1,1,1);");

# Insert data in the subscriber table
$node_subscriber->safe_psql('postgres',
	"INSERT INTO conf_tab VALUES (2,2,2), (3,3,3), (4,4,4);");

##################################################
# Test multiple_unique_conflicts due to INSERT
##################################################
my $log_offset = -s $node_subscriber->logfile;

$node_publisher->safe_psql('postgres',
	"INSERT INTO conf_tab VALUES (2,3,4);");

# Confirm that this causes an error on the subscriber
$node_subscriber->wait_for_log(
	qr/conflict detected on relation \"public.conf_tab\": conflict=multiple_unique_conflicts.*
.*Could not apply remote change: remote row \(2, 3, 4\).*
.*Key already exists in unique index \"conf_tab_pkey\", modified in transaction .*: key \(a\)=\(2\), local row \(2, 2, 2\).*
.*Key already exists in unique index \"conf_tab_b_key\", modified in transaction .*: key \(b\)=\(3\), local row \(3, 3, 3\).*
.*Key already exists in unique index \"conf_tab_c_key\", modified in transaction .*: key \(c\)=\(4\), local row \(4, 4, 4\)./,
	$log_offset);

# Verify the contents of the Conflict Log Table (CLT)
# ERROR-level conflicts halt replication and are reported only to server logs,
# so the CLT should remain empty.
my $subid = $node_subscriber->safe_psql('postgres',
	"SELECT oid FROM pg_subscription WHERE subname = 'sub_tab';");
my $clt = "pg_conflict.pg_conflict_log_$subid";

my $conflict_count =
  $node_subscriber->safe_psql('postgres', "SELECT count(*) FROM $clt;");
is($conflict_count, '0',
	'Verified multiple_unique_conflicts is not logged into conflict log table'
);

pass('multiple_unique_conflicts detected during insert');

# Truncate table to get rid of the error
$node_subscriber->safe_psql('postgres', "TRUNCATE conf_tab;");

##################################################
# Test multiple_unique_conflicts due to UPDATE
##################################################
$log_offset = -s $node_subscriber->logfile;

# Insert data in the publisher table
$node_publisher->safe_psql('postgres',
	"INSERT INTO conf_tab VALUES (5,5,5);");

# Insert data in the subscriber table
$node_subscriber->safe_psql('postgres',
	"INSERT INTO conf_tab VALUES (6,6,6), (7,7,7), (8,8,8);");

$node_publisher->safe_psql('postgres',
	"UPDATE conf_tab set a=6, b=7, c=8 where a=5;");

# Confirm that this causes an error on the subscriber
$node_subscriber->wait_for_log(
	qr/conflict detected on relation \"public.conf_tab\": conflict=multiple_unique_conflicts.*
.*Could not apply remote change: remote row \(6, 7, 8\), replica identity \(a\)=\(5\).*
.*Key already exists in unique index \"conf_tab_pkey\", modified in transaction .*: key \(a\)=\(6\), local row \(6, 6, 6\).*
.*Key already exists in unique index \"conf_tab_b_key\", modified in transaction .*: key \(b\)=\(7\), local row \(7, 7, 7\).*
.*Key already exists in unique index \"conf_tab_c_key\", modified in transaction .*: key \(c\)=\(8\), local row \(8, 8, 8\)./,
	$log_offset);

# Verify that the CLT still does not contain ERROR-level conflicts
$conflict_count =
  $node_subscriber->safe_psql('postgres', "SELECT count(*) FROM $clt;");
is($conflict_count, '0',
	'Verified multiple_unique_conflicts during UPDATE is not logged into conflict log table'
);

pass('multiple_unique_conflicts detected during update');

# Truncate table to get rid of the error
$node_subscriber->safe_psql('postgres', "TRUNCATE conf_tab;");


##################################################
# Test multiple_unique_conflicts due to INSERT on a leaf partition
##################################################

# Insert data in the subscriber table
$node_subscriber->safe_psql('postgres',
	"INSERT INTO conf_tab_2 VALUES (55,2,3);");

# Insert data in the publisher table
$node_publisher->safe_psql('postgres',
	"INSERT INTO conf_tab_2 VALUES (55,2,3);");

$node_subscriber->wait_for_log(
	qr/conflict detected on relation \"public.conf_tab_2_p1\": conflict=multiple_unique_conflicts.*
.*Could not apply remote change: remote row \(55, 2, 3\).*
.*Key already exists in unique index \"conf_tab_2_p1_pkey\", modified in transaction .*: key \(a\)=\(55\), local row \(55, 2, 3\).*
.*Key already exists in unique index \"conf_tab_2_p1_a_b_key\", modified in transaction .*: key \(a, b\)=\(55, 2\), local row \(55, 2, 3\)./,
	$log_offset);

pass('multiple_unique_conflicts detected on a leaf partition during insert');

###############################################################################
# Setup a bidirectional logical replication between node_A & node_B
###############################################################################

# Initialize nodes. Enable the track_commit_timestamp on both nodes to detect
# the conflict when attempting to update a row that was previously modified by
# a different origin.

# node_A. Increase the log_min_messages setting to DEBUG2 to debug test
# failures. Disable autovacuum to avoid generating xid that could affect the
# replication slot's xmin value.
my $node_A = $node_publisher;
$node_A->append_conf(
	'postgresql.conf',
	qq{track_commit_timestamp = on
	autovacuum = off
	log_min_messages = 'debug2'});
$node_A->restart;

# node_B
my $node_B = $node_subscriber;
$node_B->append_conf('postgresql.conf', "track_commit_timestamp = on");
$node_B->restart;

# Create table on node_A
$node_A->safe_psql('postgres', "CREATE TABLE tab (a int PRIMARY KEY, b int)");

# Create the same table on node_B
$node_B->safe_psql('postgres', "CREATE TABLE tab (a int PRIMARY KEY, b int)");

my $subname_AB = 'tap_sub_a_b';
my $subname_BA = 'tap_sub_b_a';

# Setup logical replication
# node_A (pub) -> node_B (sub)
my $node_A_connstr = $node_A->connstr . ' dbname=postgres';
$node_A->safe_psql('postgres', "CREATE PUBLICATION tap_pub_A FOR TABLE tab");
$node_B->safe_psql(
	'postgres', "
	CREATE SUBSCRIPTION $subname_BA
	CONNECTION '$node_A_connstr application_name=$subname_BA'
	PUBLICATION tap_pub_A
	WITH (origin = none, retain_dead_tuples = true, conflict_log_destination = 'all')"
);

# node_B (pub) -> node_A (sub)
my $node_B_connstr = $node_B->connstr . ' dbname=postgres';
$node_B->safe_psql('postgres', "CREATE PUBLICATION tap_pub_B FOR TABLE tab");
$node_A->safe_psql(
	'postgres', "
	CREATE SUBSCRIPTION $subname_AB
	CONNECTION '$node_B_connstr application_name=$subname_AB'
	PUBLICATION tap_pub_B
	WITH (origin = none, copy_data = off, conflict_log_destination = 'all')");

# Wait for initial table sync to finish
$node_A->wait_for_subscription_sync($node_B, $subname_AB);
$node_B->wait_for_subscription_sync($node_A, $subname_BA);

is(1, 1, 'Bidirectional replication setup is complete');

# Confirm that the conflict detection slot is created on Node B and the xmin
# value is valid.
ok( $node_B->poll_query_until(
		'postgres',
		"SELECT xmin IS NOT NULL from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the xmin value of slot 'pg_conflict_detection' is valid on Node B");

##################################################
# Check that the retain_dead_tuples option can be enabled only for disabled
# subscriptions. Validate the NOTICE message during the subscription DDL, and
# ensure the conflict detection slot is created upon enabling the
# retain_dead_tuples option.
##################################################

# Alter retain_dead_tuples for enabled subscription
my ($cmdret, $stdout, $stderr) = $node_A->psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (retain_dead_tuples = true)");
like(
	$stderr,
	qr/ERROR:  cannot set option \"retain_dead_tuples\" for enabled subscription/,
	"altering retain_dead_tuples is not allowed for enabled subscription");

# Disable the subscription
$node_A->psql('postgres', "ALTER SUBSCRIPTION $subname_AB DISABLE;");

# Wait for the apply worker to stop
$node_A->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_stat_activity WHERE backend_type = 'logical replication apply worker'"
);

# Enable retain_dead_tuples for disabled subscription
($cmdret, $stdout, $stderr) = $node_A->psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (retain_dead_tuples = true);");
like(
	$stderr,
	qr/NOTICE:  deleted rows to detect conflicts would not be removed until the subscription is enabled/,
	"altering retain_dead_tuples is allowed for disabled subscription");

# Re-enable the subscription
$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB ENABLE;");

# Confirm that the conflict detection slot is created on Node A and the xmin
# value is valid.
ok( $node_A->poll_query_until(
		'postgres',
		"SELECT xmin IS NOT NULL from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the xmin value of slot 'pg_conflict_detection' is valid on Node A");

##################################################
# Check the WARNING when changing the origin to ANY, if retain_dead_tuples is
# enabled. This warns of the possibility of receiving changes from origins
# other than the publisher.
##################################################

($cmdret, $stdout, $stderr) = $node_A->psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (origin = any);");
like(
	$stderr,
	qr/WARNING:  subscription "tap_sub_a_b" enabled retain_dead_tuples but might not reliably detect conflicts for changes from different origins/,
	"warn of the possibility of receiving changes from origins other than the publisher"
);

# Reset the origin to none
$node_A->psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (origin = none);");

###############################################################################
# Check that dead tuples on node A cannot be cleaned by VACUUM until the
# concurrent transactions on Node B have been applied and flushed on Node A.
# Also, check that an update_deleted conflict is detected when updating a row
# that was deleted by a different origin.
###############################################################################

# Insert a record
$node_A->safe_psql('postgres', "INSERT INTO tab VALUES (1, 1), (2, 2);");
$node_A->wait_for_catchup($subname_BA);

my $result = $node_B->safe_psql('postgres', "SELECT * FROM tab;");
is( $result, qq(1|1
2|2), 'check replicated insert on node B');

# Disable the logical replication from node B to node A
$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB DISABLE");

# Wait for the apply worker to stop
$node_A->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_stat_activity WHERE backend_type = 'logical replication apply worker'"
);

my $log_location = -s $node_B->logfile;

$node_B->safe_psql('postgres', "UPDATE tab SET b = 3 WHERE a = 1;");
$node_A->safe_psql('postgres', "DELETE FROM tab WHERE a = 1;");

($cmdret, $stdout, $stderr) =
  $node_A->psql('postgres', qq(VACUUM (verbose) public.tab;));

like(
	$stderr,
	qr/1 are dead but not yet removable/,
	'the deleted column is non-removable');

# Ensure the DELETE is replayed on Node B
$node_A->wait_for_catchup($subname_BA);

# Check the conflict detected on Node B
my $logfile = slurp_file($node_B->logfile(), $log_location);
like(
	$logfile,
	qr/conflict detected on relation "public.tab": conflict=delete_origin_differs.*
.*DETAIL:.* Deleting the row that was modified locally in transaction [0-9]+ at .*: local row \(1, 3\), replica identity \(a\)=\(1\)./,
	'delete target row was modified in tab');

my $subid_BA = $node_B->safe_psql('postgres',
	"SELECT oid FROM pg_subscription WHERE subname = '$subname_BA';");
my $clt_BA = "pg_conflict.pg_conflict_log_$subid_BA";
my $clt_check_ba = $node_B->poll_query_until('postgres',
	"SELECT count(*) > 0 FROM $clt_BA WHERE conflict_type = 'delete_origin_differs';"
);
is($clt_check_ba, 1, 'delete_origin_differs logged into CLT on Node B');

my $clt_row_ba = $node_B->safe_psql('postgres',
	"SELECT replica_identity_full, replica_identity::text, (local_conflicts[1]->>'xid') IS NOT NULL FROM $clt_BA WHERE conflict_type = 'delete_origin_differs';"
);
is($clt_row_ba, 'f|{"a":"1"}|t',
	'delete_origin_differs records RI key columns and local conflict xid');

$log_location = -s $node_A->logfile;

$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB ENABLE;");
$node_B->wait_for_catchup($subname_AB);

$logfile = slurp_file($node_A->logfile(), $log_location);
like(
	$logfile,
	qr/conflict detected on relation "public.tab": conflict=update_deleted.*
.*DETAIL:.* Could not find the row to be updated: remote row \(1, 3\), replica identity \(a\)=\(1\).
.*The row to be updated was deleted locally in transaction [0-9]+ at .*/,
	'update target row was deleted in tab');

my $subid_AB = $node_A->safe_psql('postgres',
	"SELECT oid FROM pg_subscription WHERE subname = '$subname_AB';");
my $clt_AB = "pg_conflict.pg_conflict_log_$subid_AB";
my $clt_check_ab = $node_A->poll_query_until('postgres',
	"SELECT count(*) > 0 FROM $clt_AB WHERE conflict_type = 'update_deleted';"
);
is($clt_check_ab, 1, 'update_deleted logged into CLT on Node A');

my $clt_row_ab = $node_A->safe_psql('postgres',
	"SELECT replica_identity_full, replica_identity::text, (local_conflicts[1]->>'xid') IS NOT NULL FROM $clt_AB WHERE conflict_type = 'update_deleted';"
);
is($clt_row_ab, 'f|{"a":"1"}|t',
	'update_deleted records RI key columns and local conflict xid');

# Remember the next transaction ID to be assigned
my $next_xid = $node_A->safe_psql('postgres', "SELECT txid_current() + 1;");

# Confirm that the xmin value is advanced to the latest nextXid. If no
# transactions are running, the apply worker selects nextXid as the candidate
# for the non-removable xid. See GetOldestActiveTransactionId().
ok( $node_A->poll_query_until(
		'postgres',
		"SELECT xmin = $next_xid from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the xmin value of slot 'pg_conflict_detection' is updated on Node A");

###############################################################################
# Ensure that the deleted tuple needed to detect an update_deleted conflict is
# accessible via a sequential table scan.
###############################################################################

# Drop the primary key from tab on node A and set REPLICA IDENTITY to FULL to
# enforce sequential scanning of the table.
$node_A->safe_psql('postgres', "ALTER TABLE tab REPLICA IDENTITY FULL");
$node_B->safe_psql('postgres', "ALTER TABLE tab REPLICA IDENTITY FULL");
$node_A->safe_psql('postgres', "ALTER TABLE tab DROP CONSTRAINT tab_pkey;");

# Disable the logical replication from node B to node A
$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB DISABLE");

# Wait for the apply worker to stop
$node_A->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_stat_activity WHERE backend_type = 'logical replication apply worker'"
);

$node_B->safe_psql('postgres', "UPDATE tab SET b = 4 WHERE a = 2;");
$node_A->safe_psql('postgres', "DELETE FROM tab WHERE a = 2;");

$log_location = -s $node_A->logfile;

$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB ENABLE;");
$node_B->wait_for_catchup($subname_AB);

$logfile = slurp_file($node_A->logfile(), $log_location);
like(
	$logfile,
	qr/conflict detected on relation "public.tab": conflict=update_deleted.*
.*DETAIL:.* Could not find the row to be updated: remote row \(2, 4\), replica identity full \(2, 2\).*
.*The row to be updated was deleted locally in transaction [0-9]+ at .*/,
	'update target row was deleted in tab');

my $clt_row_ab_full = $node_A->safe_psql('postgres',
	"SELECT replica_identity_full, replica_identity IS NULL, (local_conflicts[1]->>'xid') IS NOT NULL FROM $clt_AB WHERE replica_identity_full = true;"
);
is($clt_row_ab_full, 't|t|t',
	'update_deleted with REPLICA IDENTITY FULL sets replica_identity_full=true and replica_identity=NULL'
);

###############################################################################
# Check that a user-defined CAST (t AS json) is not used when recording the
# replica identity.
#
# Each key value is formatted with its data type's output function, as in the
# server log; a user-defined cast to json is never consulted. Calling it would
# execute user code that the apply worker otherwise never calls, and its output
# could be arbitrarily large, unrelated to the size of the original value. Even
# a tiny key could thus produce a json value exceeding the 1GB column limit and
# cause the apply worker to fail.
###############################################################################

my $cast_ddl = qq{
	CREATE TYPE ri_color AS ENUM ('red', 'green');
	CREATE FUNCTION ri_color_to_json(ri_color) RETURNS json
	  AS \$\$ SELECT '"cast-was-used"'::json \$\$ LANGUAGE sql IMMUTABLE;
	CREATE CAST (ri_color AS json) WITH FUNCTION ri_color_to_json(ri_color);
	CREATE TABLE tab_cast (a ri_color PRIMARY KEY, b int);
};

$node_A->safe_psql('postgres', $cast_ddl);
$node_B->safe_psql('postgres', $cast_ddl);

$node_A->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_A ADD TABLE tab_cast");
$node_B->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_BA REFRESH PUBLICATION");
$node_B->wait_for_subscription_sync($node_A, $subname_BA);

# Replicate a row, remove it locally, then delete it on node_A so that the
# delete cannot find its target and the replica identity gets recorded.
$node_A->safe_psql('postgres', "INSERT INTO tab_cast VALUES ('red', 1)");
$node_A->wait_for_catchup($subname_BA);
$node_B->safe_psql('postgres', "DELETE FROM tab_cast");
$node_A->safe_psql('postgres', "DELETE FROM tab_cast WHERE a = 'red'");
$node_A->wait_for_catchup($subname_BA);

my $clt_check_cast = $node_B->poll_query_until('postgres',
	"SELECT count(*) > 0 FROM $clt_BA WHERE relname = 'tab_cast';");
is($clt_check_cast, 1,
	'delete_missing on tab_cast logged into CLT on Node B');

my $clt_row_cast = $node_B->safe_psql('postgres',
	"SELECT replica_identity::text FROM $clt_BA WHERE relname = 'tab_cast';");
is($clt_row_cast, '{"a":"red"}',
	'replica identity is rendered by the type output function, not by a cast to json'
);

# Restore tap_pub_A to publishing only 'tab'. Later tests subscribe to it from
# another database, which does not have tab_cast.
$node_A->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_A DROP TABLE tab_cast");
$node_B->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_BA REFRESH PUBLICATION");

my $cast_cleanup = q{
	DROP TABLE tab_cast;
	DROP TYPE ri_color CASCADE;
};

$node_A->safe_psql('postgres', $cast_cleanup);
$node_B->safe_psql('postgres', $cast_cleanup);

###############################################################################
# Check that a replica identity value too large to record is replaced by a
# marker rather than stored, and that has_omitted_values flags the row.
###############################################################################

$node_A->safe_psql('postgres',
	"CREATE TABLE tab_big (a text PRIMARY KEY, b int)");
$node_B->safe_psql('postgres',
	"CREATE TABLE tab_big (a text PRIMARY KEY, b int)");

$node_A->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_A ADD TABLE tab_big");
$node_B->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_BA REFRESH PUBLICATION");
$node_B->wait_for_subscription_sync($node_A, $subname_BA);

# One key at the cap (64kB), recorded verbatim, and one over it, omitted.
$node_A->safe_psql(
	'postgres', qq{
	INSERT INTO tab_big VALUES (repeat('s', 65536), 1);
	INSERT INTO tab_big VALUES (repeat('L', 65537), 2);
});
$node_A->wait_for_catchup($subname_BA);
$node_B->safe_psql('postgres', "DELETE FROM tab_big");
$node_A->safe_psql('postgres', "DELETE FROM tab_big");
$node_A->wait_for_catchup($subname_BA);

my $clt_check_big = $node_B->poll_query_until('postgres',
	"SELECT count(*) = 2 FROM $clt_BA WHERE relname = 'tab_big';");
is($clt_check_big, 1,
	'both delete_missing conflicts on tab_big logged into CLT');

my $clt_row_small = $node_B->safe_psql(
	'postgres',
	"SELECT has_omitted_values, length(replica_identity->>'a')
	 FROM $clt_BA
	 WHERE relname = 'tab_big' AND NOT has_omitted_values;");
is($clt_row_small, 'f|65536',
	'a replica identity value at the cap is recorded verbatim');

my $clt_row_big = $node_B->safe_psql(
	'postgres',
	"SELECT has_omitted_values,
	        replica_identity->'a'->>'omitted',
	        replica_identity->'a'->>'length'
	 FROM $clt_BA
	 WHERE relname = 'tab_big' AND has_omitted_values;");
is($clt_row_big, 't|true|65537',
	'an oversized replica identity value is replaced by a marker recording its length'
);

# Restore tap_pub_A to publishing only 'tab', as the later tests expect.
$node_A->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_A DROP TABLE tab_big");
$node_B->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_BA REFRESH PUBLICATION");
$node_A->safe_psql('postgres', "DROP TABLE tab_big");
$node_B->safe_psql('postgres', "DROP TABLE tab_big");

###############################################################################
# Ensure that a deferrable primary key is not used to match deleted tuples in
# a sequential table scan. Such a key cannot serve as a replica identity, so
# the whole tuple must be compared, and a deleted row that only shares the key
# value must not be reported as update_deleted.
###############################################################################

# Create the table and publish it from node B only, so that local changes on
# node A are not sent back. Skip the initial copy, so that node A never has
# the row from node B.
$node_B->safe_psql(
	'postgres', "
	CREATE TABLE tab_defer (a int, b int);
	ALTER TABLE tab_defer REPLICA IDENTITY FULL;
	INSERT INTO tab_defer VALUES (1, 1);");
$node_A->safe_psql('postgres', "CREATE TABLE tab_defer (a int, b int)");
$node_B->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_B ADD TABLE tab_defer");
$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB REFRESH PUBLICATION WITH (copy_data = false)"
);
$node_A->wait_for_subscription_sync($node_B, $subname_AB);

# Disable the logical replication from node B to node A
$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB DISABLE");

# Wait for the apply worker to stop
$node_A->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_stat_activity WHERE backend_type = 'logical replication apply worker'"
);

# The primary key is created after the conflict detection slot's xmin, so it
# cannot be used to find deleted tuples and a sequential scan is used instead.
# Then delete a local row that has the same key but a different value.
$node_A->safe_psql(
	'postgres', "
	ALTER TABLE tab_defer ADD PRIMARY KEY (a) DEFERRABLE;
	INSERT INTO tab_defer VALUES (1, 10);
	DELETE FROM tab_defer WHERE a = 1;");

$node_B->safe_psql('postgres', "UPDATE tab_defer SET b = 2 WHERE a = 1;");

$log_location = -s $node_A->logfile;

$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB ENABLE;");
$node_B->wait_for_catchup($subname_AB);

$logfile = slurp_file($node_A->logfile(), $log_location);
like(
	$logfile,
	qr/conflict detected on relation "public.tab_defer": conflict=update_missing.*
.*DETAIL:.* Could not find the row to be updated: remote row \(1, 2\), replica identity full \(1, 1\)/,
	'deleted row matching only the deferrable primary key is not reported as update_deleted'
);

# Clean up
$node_B->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_B DROP TABLE tab_defer");
$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB REFRESH PUBLICATION");
$node_A->safe_psql('postgres', "DROP TABLE tab_defer");
$node_B->safe_psql('postgres', "DROP TABLE tab_defer");

###############################################################################
# Check that the search for a deleted tuple rechecks a candidate found through
# a lossy replica identity index (a GiST index on a multirange, which stores
# only the bounding range), instead of blaming the transaction that deleted an
# unrelated row.
#
# The publisher updates a row that never existed on the subscriber, while the
# subscriber locally deleted a different row whose multirange key shares the
# same bounding range. Without a recheck, the deleted row would be accepted
# as the update target and the conflict would be misreported as update_deleted
# instead of update_missing.
#
# The conflict is also checked in the conflict log table, because the key is a
# multirange stored by a GiST opclass whose opckeytype (anyrange) differs from
# the type of the value.
###############################################################################

# Publisher table holding the row that will be updated.
$node_B->safe_psql(
	'postgres', "
	CREATE TABLE tab_mr (id int4multirange, valid_at daterange, v int);
	ALTER TABLE tab_mr REPLICA IDENTITY FULL;
	INSERT INTO tab_mr VALUES ('{[1,5)}', '[2000-01-01,2010-01-01)', 1);
	ALTER PUBLICATION tap_pub_B ADD TABLE tab_mr;
");

# Subscriber table with the lossy replica identity index. The index is
# created before the conflict detection slot's xmin is pinned below, so that
# it can be used to find deleted tuples.
$node_A->safe_psql('postgres',
	"CREATE TABLE tab_mr (id int4multirange, valid_at daterange, v int, PRIMARY KEY (id, valid_at WITHOUT OVERLAPS))"
);

$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB REFRESH PUBLICATION WITH (copy_data = false)"
);
$node_A->wait_for_subscription_sync($node_B, $subname_AB);

# Pin the conflict detection slot's xmin: hold an open transaction with an
# assigned transaction ID so that oldest_nonremovable_xid cannot advance past
# it. This keeps the row deleted below retained and recently dead, making the
# test independent of timing.
my $holder = $node_A->background_psql('postgres');
$holder->query_safe('BEGIN');
my $pinned_xid = $holder->query_safe('SELECT txid_current()');

ok( $node_A->poll_query_until(
		'postgres',
		"SELECT xmin = $pinned_xid FROM pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"conflict detection slot xmin pinned at $pinned_xid");

# Insert and locally delete the row: a different multirange with the
# same bounding range as the publisher's key.
$node_A->safe_psql(
	'postgres', "
	INSERT INTO tab_mr VALUES ('{[1,2),[3,5)}', '[2000-01-01,2010-01-01)', 9);
	DELETE FROM tab_mr WHERE id = '{[1,2),[3,5)}';
");

$log_location = -s $node_A->logfile;

# The publisher updates its row; the old key sent is '{[1,5)}'.
$node_B->safe_psql('postgres',
	"UPDATE tab_mr SET v = 2 WHERE id = '{[1,5)}'");

$node_B->wait_for_catchup($subname_AB);

$logfile = slurp_file($node_A->logfile(), $log_location);

# The decoy row must not be mistaken for the update target.
like(
	$logfile,
	qr/conflict detected on relation "public.tab_mr": conflict=update_missing.*
.*DETAIL:.* Could not find the row to be updated: remote row \(\Q{[1,5)}\E, \Q[2000-01-01,2010-01-01)\E, 2\), replica identity \(id, valid_at\)=\(\Q{[1,5)}\E, \Q[2000-01-01,2010-01-01)\E\)/,
	'update target reported as missing');

ok( $logfile !~ /conflict detected on relation "public.tab_mr": conflict=update_deleted/,
	'deleted row sharing the bounding range is not reported as update_deleted');

# The replica identity key must be recorded in a form that matches the value.
is( $node_A->safe_psql(
		'postgres',
		"SELECT replica_identity::text FROM $clt_AB
		 WHERE relname = 'tab_mr' AND conflict_type = 'update_missing';"),
	'{"id":"{[1,5)}","valid_at":"[2000-01-01,2010-01-01)"}',
	'replica identity of a multirange key recorded in the conflict log table');

# Clean up
$holder->query_safe('COMMIT');
ok($holder->quit, 'release the pinned transaction');
$node_B->safe_psql('postgres',
	"ALTER PUBLICATION tap_pub_B DROP TABLE tab_mr");
$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB REFRESH PUBLICATION");
$node_A->safe_psql('postgres', "DROP TABLE tab_mr");
$node_B->safe_psql('postgres', "DROP TABLE tab_mr");

###############################################################################
# Check that the xmin value of the conflict detection slot can be advanced when
# the subscription has no tables.
###############################################################################

# Remove the table from the publication
$node_B->safe_psql('postgres', "ALTER PUBLICATION tap_pub_B DROP TABLE tab");

$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB REFRESH PUBLICATION");

# Remember the next transaction ID to be assigned
$next_xid = $node_A->safe_psql('postgres', "SELECT txid_current() + 1;");

# Confirm that the xmin value is advanced to the latest nextXid. If no
# transactions are running, the apply worker selects nextXid as the candidate
# for the non-removable xid. See GetOldestActiveTransactionId().
ok( $node_A->poll_query_until(
		'postgres',
		"SELECT xmin = $next_xid from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the xmin value of slot 'pg_conflict_detection' is updated on Node A");

# Re-add the table to the publication for further tests
$node_B->safe_psql('postgres', "ALTER PUBLICATION tap_pub_B ADD TABLE tab");

$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB REFRESH PUBLICATION WITH (copy_data = false)"
);

###############################################################################
# Test that publisher's transactions marked with DELAY_CHKPT_IN_COMMIT prevent
# concurrently deleted tuples on the subscriber from being removed. This test
# also acts as a safeguard to prevent developers from moving the commit
# timestamp acquisition before marking DELAY_CHKPT_IN_COMMIT in
# RecordTransactionCommitPrepared.
###############################################################################

my $injection_points_supported = $node_B->check_extension('injection_points');

# This test depends on an injection point to block the prepared transaction
# commit after marking DELAY_CHKPT_IN_COMMIT flag.
if ($injection_points_supported != 0)
{
	$node_B->append_conf(
		'postgresql.conf',
		"shared_preload_libraries = 'injection_points'
		max_prepared_transactions = 1");
	$node_B->restart;

	# Disable the subscription on Node B for testing only one-way
	# replication.
	$node_B->psql('postgres', "ALTER SUBSCRIPTION $subname_BA DISABLE;");

	# Wait for the apply worker to stop
	$node_B->poll_query_until('postgres',
		"SELECT count(*) = 0 FROM pg_stat_activity WHERE backend_type = 'logical replication apply worker'"
	);

	# Truncate the table to cleanup existing dead rows in the table. Then insert
	# a new row.
	$node_B->safe_psql(
		'postgres', qq(
		TRUNCATE tab;
		INSERT INTO tab VALUES(1, 1);
	));

	$node_B->wait_for_catchup($subname_AB);

	# Create the injection_points extension on the publisher node and attach to the
	# commit-after-delay-checkpoint injection point.
	$node_B->safe_psql(
		'postgres',
		"CREATE EXTENSION injection_points;
		 SELECT injection_points_attach('commit-after-delay-checkpoint', 'wait');"
	);

	# Start a background session on the publisher node to perform an update and
	# pause at the injection point.
	my $pub_session = $node_B->background_psql('postgres');
	$pub_session->query_until(
		qr/starting_bg_psql/,
		q{
			\echo starting_bg_psql
			BEGIN;
			UPDATE tab SET b = 2 WHERE a = 1;
			PREPARE TRANSACTION 'txn_with_later_commit_ts';
			COMMIT PREPARED 'txn_with_later_commit_ts';
		}
	);

	# Wait until the backend enters the injection point
	$node_B->wait_for_event('client backend',
		'commit-after-delay-checkpoint');

	# Confirm the update is suspended
	$result = $node_B->safe_psql('postgres', 'SELECT * FROM tab WHERE a = 1');
	is($result, qq(1|1), 'publisher sees the old row');

	# Delete the row on the subscriber. The deleted row should be retained due to a
	# transaction on the publisher, which is currently marked with the
	# DELAY_CHKPT_IN_COMMIT flag.
	$node_A->safe_psql('postgres', "DELETE FROM tab WHERE a = 1;");

	# Get the commit timestamp for the delete
	my $sub_ts = $node_A->safe_psql('postgres',
		"SELECT timestamp FROM pg_last_committed_xact();");

	$log_location = -s $node_A->logfile;

	# Confirm that the apply worker keeps requesting publisher status, while
	# awaiting the prepared transaction to commit. Thus, the request log should
	# appear more than once.
	$node_A->wait_for_log(qr/sending publisher status request message/,
		$log_location);

	$log_location = -s $node_A->logfile;

	$node_A->wait_for_log(qr/sending publisher status request message/,
		$log_location);

	# Confirm that the dead tuple cannot be removed
	($cmdret, $stdout, $stderr) =
	  $node_A->psql('postgres', qq(VACUUM (verbose) public.tab;));

	like(
		$stderr,
		qr/1 are dead but not yet removable/,
		'the deleted column is non-removable');

	$log_location = -s $node_A->logfile;

	# Wakeup and detach the injection point on the publisher node. The prepared
	# transaction should now commit.
	$node_B->safe_psql(
		'postgres',
		"SELECT injection_points_wakeup('commit-after-delay-checkpoint');
		 SELECT injection_points_detach('commit-after-delay-checkpoint');"
	);

	# Close the background session on the publisher node
	ok($pub_session->quit, "close publisher session");

	# Confirm that the transaction committed
	$result = $node_B->safe_psql('postgres', 'SELECT * FROM tab WHERE a = 1');
	is($result, qq(1|2), 'publisher sees the new row');

	# Ensure the UPDATE is replayed on subscriber
	$node_B->wait_for_catchup($subname_AB);

	$logfile = slurp_file($node_A->logfile(), $log_location);
	like(
		$logfile,
		qr/conflict detected on relation "public.tab": conflict=update_deleted.*
.*DETAIL:.* Could not find the row to be updated: remote row \(1, 2\), replica identity full \(1, 1\).*
.*The row to be updated was deleted locally in transaction [0-9]+ at .*/,
		'update target row was deleted in tab');

	# Remember the next transaction ID to be assigned
	$next_xid = $node_A->safe_psql('postgres', "SELECT txid_current() + 1;");

	# Confirm that the xmin value is advanced to the latest nextXid after the
	# prepared transaction on the publisher has been committed.
	ok( $node_A->poll_query_until(
			'postgres',
			"SELECT xmin = $next_xid from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
		),
		"the xmin value of slot 'pg_conflict_detection' is updated on subscriber"
	);

	# Get the commit timestamp for the publisher's update
	my $pub_ts = $node_B->safe_psql('postgres',
		"SELECT pg_xact_commit_timestamp(xmin) from tab where a=1;");

	# Check that the commit timestamp for the update on the publisher is later than
	# or equal to the timestamp of the local deletion, as the commit timestamp
	# should be assigned after marking the DELAY_CHKPT_IN_COMMIT flag.
	$result = $node_B->safe_psql('postgres',
		"SELECT '$pub_ts'::timestamp >= '$sub_ts'::timestamp");
	is($result, qq(t),
		"pub UPDATE's timestamp is later than that of sub's DELETE");

	# Re-enable the subscription for further tests
	$node_B->psql('postgres', "ALTER SUBSCRIPTION $subname_BA ENABLE;");
}

###############################################################################
# Check that dead tuple retention stops due to the wait time surpassing
# max_retention_duration.
###############################################################################

# Create a physical slot
$node_B->safe_psql('postgres',
	"SELECT * FROM pg_create_physical_replication_slot('blocker');");

# Add the inactive physical slot to synchronized_standby_slots
$node_B->append_conf('postgresql.conf',
	"synchronized_standby_slots = 'blocker'");
$node_B->reload;

# Enable failover to activate the synchronized_standby_slots setting
$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB DISABLE;");
$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (failover = true);");
$node_A->safe_psql('postgres', "ALTER SUBSCRIPTION $subname_AB ENABLE;");

# Insert a record
$node_B->safe_psql('postgres', "INSERT INTO tab VALUES (5, 5);");

# Advance the xid on Node A to trigger the next cycle of oldest_nonremovable_xid
# advancement.
$node_A->safe_psql('postgres', "SELECT txid_current() + 1;");

$log_offset = -s $node_A->logfile;

# Set max_retention_duration to a minimal value to initiate retention stop.
$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (max_retention_duration = 1);");

# Confirm that the retention is stopped
$node_A->wait_for_log(
	qr/logical replication worker for subscription "tap_sub_a_b" has stopped retaining the information for detecting conflicts/,
	$log_offset);

ok( $node_A->poll_query_until(
		'postgres',
		"SELECT xmin IS NULL from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the xmin value of slot 'pg_conflict_detection' is invalid on Node A");

$result = $node_A->safe_psql('postgres',
	"SELECT subretentionactive FROM pg_subscription WHERE subname='$subname_AB';"
);
is($result, qq(f), 'retention is inactive');

###############################################################################
# Check that dead tuple retention resumes when the max_retention_duration is set
# 0.
###############################################################################

$log_offset = -s $node_A->logfile;

# Set max_retention_duration to 0
$node_A->safe_psql('postgres',
	"ALTER SUBSCRIPTION $subname_AB SET (max_retention_duration = 0);");

# Drop the physical slot and reset the synchronized_standby_slots setting. We
# change this after setting max_retention_duration to 0, ensuring consistent
# results in the test as the resumption becomes possible immediately after
# resetting synchronized_standby_slots, due to the smaller max_retention_duration
# value of 1ms.
$node_B->safe_psql('postgres',
	"SELECT * FROM pg_drop_replication_slot('blocker');");
$node_B->adjust_conf('postgresql.conf', 'synchronized_standby_slots', "''");
$node_B->reload;

# Confirm that the retention resumes
$node_A->wait_for_log(
	qr/logical replication worker for subscription "tap_sub_a_b" will resume retaining the information for detecting conflicts
.*DETAIL:.* Retention is re-enabled because max_retention_duration has been set to unlimited.*/,
	$log_offset);

ok( $node_A->poll_query_until(
		'postgres',
		"SELECT xmin IS NOT NULL from pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the xmin value of slot 'pg_conflict_detection' is valid on Node A");

$result = $node_A->safe_psql('postgres',
	"SELECT subretentionactive FROM pg_subscription WHERE subname='$subname_AB';"
);
is($result, qq(t), 'retention is active');

###############################################################################
# Check that the conflict detection slot's xmin is re-initialized when a
# database newly appears among the databases with retain_dead_tuples
# subscriptions.
#
# The slot's xmin is advanced according to the per-database horizons of the
# databases seen so far. Without re-initialization, a worker started in a
# newly retaining database whose oldest active transaction ID is older would
# be seeded with a value newer than its database's horizon.
###############################################################################

# Create a second database on node B, with the same table.
$node_B->safe_psql('postgres', "CREATE DATABASE dbb");
$node_B->safe_psql('dbb', "CREATE TABLE tab (a int PRIMARY KEY, b int)");

# Hold a transaction with an assigned transaction ID open in dbb, pinning its
# oldest active transaction ID.
my $dbb_session = $node_B->background_psql('dbb');
$dbb_session->query_safe(
	q{
	BEGIN;
	SELECT txid_current();
});

# Push the transaction ID counter clearly past the pinned transaction ID and
# wait for the slot's xmin to advance past it. Only the apply worker in the
# postgres database drives the slot's xmin here, and postgres has no old
# transaction running.
$next_xid = $node_B->safe_psql('postgres', "SELECT txid_current() + 1");
ok( $node_B->poll_query_until(
		'postgres',
		"SELECT xmin::text::bigint >= $next_xid FROM pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"slot xmin advanced past the transaction ID pinned in dbb");

# Create the second retention subscription in dbb. The launcher must
# re-initialize the slot's xmin before launching dbb's apply worker.
my $subname_BA2 = 'tap_sub_b_a2';
$node_B->safe_psql(
	'dbb',
	"CREATE SUBSCRIPTION $subname_BA2
	 CONNECTION '$node_A_connstr application_name=$subname_BA2'
	 PUBLICATION tap_pub_A
	 WITH (retain_dead_tuples = true, origin = none)");
$node_B->wait_for_subscription_sync($node_A, $subname_BA2, 'dbb');

# The slot's xmin must regress to the horizon pinned in dbb.
ok( $node_B->poll_query_until(
		'postgres',
		"SELECT xmin::text::bigint < $next_xid FROM pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"slot xmin regressed to the horizon pinned in dbb");

# Once the pinned transaction commits, the xmin must be able to advance
# again.
$dbb_session->query_safe("COMMIT;");
ok($dbb_session->quit, 'close pinned session');

$next_xid = $node_B->safe_psql('postgres', "SELECT txid_current() + 1");
ok( $node_B->poll_query_until(
		'postgres',
		"SELECT xmin::text::bigint >= $next_xid FROM pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"slot xmin advances again after the pinned transaction commits");

# Clean up the second database.
$node_B->safe_psql('dbb', "DROP SUBSCRIPTION $subname_BA2");
$node_B->safe_psql('postgres', "DROP DATABASE dbb");

###############################################################################
# Check that the replication slot pg_conflict_detection is dropped after
# removing all the subscriptions.
###############################################################################

$node_B->safe_psql('postgres', "DROP SUBSCRIPTION $subname_BA");

ok( $node_B->poll_query_until(
		'postgres',
		"SELECT count(*) = 0 FROM pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the slot 'pg_conflict_detection' has been dropped on Node B");

$node_A->safe_psql('postgres', "DROP SUBSCRIPTION $subname_AB");

ok( $node_A->poll_query_until(
		'postgres',
		"SELECT count(*) = 0 FROM pg_replication_slots WHERE slot_name = 'pg_conflict_detection'"
	),
	"the slot 'pg_conflict_detection' has been dropped on Node A");

###############################################################################
# A conflict log table is system-managed and cannot be altered directly, so
# moving it to another tablespace must be rejected.
###############################################################################
(undef, undef, $stderr) = $node_subscriber->psql('postgres',
	"ALTER TABLE $clt SET TABLESPACE pg_default");
like(
	$stderr,
	qr/cannot alter conflict log table "pg_conflict_log_\d+"/,
	"moving a conflict log table with ALTER TABLE SET TABLESPACE is rejected"
);

###############################################################################
# ALTER TABLE ALL IN TABLESPACE must skip conflict log tables, the same way it
# skips catalog and TOAST tables, instead of failing.  Use an isolated database
# so the bulk move only touches the objects created here.
###############################################################################
$node_subscriber->safe_psql('postgres', "CREATE DATABASE clt_ts_test");
$node_subscriber->safe_psql(
	'clt_ts_test',
	"CREATE SUBSCRIPTION sub_ts_test
	     CONNECTION 'dbname=nonexistent'
	     PUBLICATION pub
	     WITH (connect=false, conflict_log_destination='table')");

# A plain user table that should be moved, alongside the CLT that must not be.
$node_subscriber->safe_psql('clt_ts_test', "CREATE TABLE user_tbl (i int)");

# Create a tablespace backed by a directory inside the data dir.
my $ts_dir = $node_subscriber->data_dir . '/backup_space';
mkdir($ts_dir)
  or die "could not create tablespace directory $ts_dir: $!";
$node_subscriber->safe_psql('postgres',
	"CREATE TABLESPACE backup_space LOCATION '$ts_dir'");

# The bulk move succeeds: the user table is relocated while the CLT is skipped.
$node_subscriber->safe_psql('clt_ts_test',
	"ALTER TABLE ALL IN TABLESPACE pg_default SET TABLESPACE backup_space");

is( $node_subscriber->safe_psql(
		'clt_ts_test',
		"SELECT reltablespace <> 0 FROM pg_class WHERE relname = 'user_tbl'"),
	't',
	"ALTER TABLE ALL IN TABLESPACE moves an ordinary user table");

is( $node_subscriber->safe_psql(
		'clt_ts_test',
		"SELECT count(*) FROM pg_class c JOIN pg_subscription s
		   ON c.relname = 'pg_conflict_log_' || s.oid
		 WHERE s.subname = 'sub_ts_test' AND c.reltablespace <> 0"),
	'0',
	"ALTER TABLE ALL IN TABLESPACE skips the conflict log table");

# Cleanup.  The subscription has no real publisher connection, so detach its
# slot before dropping it.
$node_subscriber->safe_psql('clt_ts_test',
	"ALTER SUBSCRIPTION sub_ts_test DISABLE");
$node_subscriber->safe_psql('clt_ts_test',
	"ALTER SUBSCRIPTION sub_ts_test SET (slot_name = NONE)");
$node_subscriber->safe_psql('clt_ts_test', "DROP SUBSCRIPTION sub_ts_test");
$node_subscriber->safe_psql('postgres', "DROP DATABASE clt_ts_test");
$node_subscriber->safe_psql('postgres', "DROP TABLESPACE backup_space");

###############################################################################
# Check that the conflict log table can't be dropped by ALTER SUBSCRIPTION ...
# SET (conflict_log_destination = 'log') unless the subscription is disabled
# and has no prepared transactions, nor can the subscription be dropped or
# have its owner changed while prepared transactions exist.
###############################################################################
$node_publisher->safe_psql(
	'postgres', qq[
	CREATE TABLE tab_2pc (a int PRIMARY KEY);
	CREATE PUBLICATION pub_2pc FOR TABLE tab_2pc;
]);
$node_subscriber->safe_psql('postgres',
	"CREATE TABLE tab_2pc (a int PRIMARY KEY)");

my $appname_2pc = 'sub_2pc';
$node_subscriber->safe_psql(
	'postgres',
	"CREATE SUBSCRIPTION sub_2pc
	 CONNECTION '$publisher_connstr application_name=$appname_2pc'
	 PUBLICATION pub_2pc
	 WITH (two_phase = true, conflict_log_destination = 'table')");
$node_subscriber->wait_for_subscription_sync($node_publisher, $appname_2pc);
$node_subscriber->poll_query_until('postgres',
	"SELECT subtwophasestate = 'e' FROM pg_subscription WHERE subname = 'sub_2pc'"
) or die "Timed out while waiting for two_phase to be enabled";

my $clt_2pc = $node_subscriber->safe_psql('postgres',
	"SELECT subconflictlogrelid::regclass FROM pg_subscription WHERE subname = 'sub_2pc'"
);

# Replicate a row, then remove it locally so that the remote DELETE of it
# raises a delete_missing conflict.
$node_publisher->safe_psql('postgres', "INSERT INTO tab_2pc VALUES (1)");
$node_publisher->wait_for_catchup($appname_2pc);
$node_subscriber->safe_psql('postgres', "DELETE FROM tab_2pc");

$node_publisher->safe_psql(
	'postgres', qq[
	BEGIN;
	DELETE FROM tab_2pc WHERE a = 1;
	PREPARE TRANSACTION 'gx_2pc';
]);
$node_publisher->wait_for_catchup($appname_2pc);

# The prepared transaction on the subscriber holds the lock taken to record
# the conflict.
is( $node_subscriber->safe_psql(
		'postgres',
		"SELECT count(*) FROM pg_locks
		 WHERE relation = '$clt_2pc'::regclass AND pid IS NULL AND granted"),
	'1',
	'prepared transaction holds a lock on the conflict log table');

# Fail - the subscription is enabled
($cmdret, $stdout, $stderr) = $node_subscriber->psql('postgres',
	"ALTER SUBSCRIPTION sub_2pc SET (conflict_log_destination = 'log')");
like(
	$stderr,
	qr/ERROR:  cannot set option "conflict_log_destination" for enabled subscription/,
	"changing conflict_log_destination to 'log' is not allowed for enabled subscription"
);

$node_subscriber->safe_psql(
	'postgres', qq[
	CREATE ROLE regress_2pc_owner;
	GRANT CREATE ON DATABASE postgres TO regress_2pc_owner;
]);

# Fail - prepared transactions exist; the apply worker is stopped before the
# check and restarted by the launcher.
$log_offset = -s $node_subscriber->logfile;

($cmdret, $stdout, $stderr) = $node_subscriber->psql('postgres',
	"ALTER SUBSCRIPTION sub_2pc OWNER TO regress_2pc_owner");
like(
	$stderr,
	qr/ERROR:  cannot change owner of subscription "sub_2pc" when prepared transactions exist/,
	"changing subscription owner fails when prepared transactions exist");

$node_subscriber->wait_for_log(
	qr/FATAL: ( [A-Z0-9]+:)? terminating logical replication worker due to administrator command/,
	$log_offset);

$node_subscriber->wait_for_log(
	qr/LOG: ( [A-Z0-9]+:)? logical replication apply worker for subscription "sub_2pc" has started/,
	$log_offset);

# Disable the subscription and wait for the apply worker to stop
$node_subscriber->safe_psql('postgres', "ALTER SUBSCRIPTION sub_2pc DISABLE");
$node_subscriber->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_stat_subscription WHERE subname = 'sub_2pc' AND pid IS NOT NULL"
) or die "Timed out while waiting for the apply worker to stop";

# Fail - prepared transactions exist
($cmdret, $stdout, $stderr) = $node_subscriber->psql('postgres',
	"ALTER SUBSCRIPTION sub_2pc SET (conflict_log_destination = 'log')");
like(
	$stderr,
	qr/ERROR:  cannot alter option "conflict_log_destination" when prepared transactions exist/,
	"changing conflict_log_destination to 'log' is not allowed when prepared transactions exist"
);

($cmdret, $stdout, $stderr) =
  $node_subscriber->psql('postgres', "DROP SUBSCRIPTION sub_2pc");
like(
	$stderr,
	qr/ERROR:  cannot drop subscription "sub_2pc" when prepared transactions exist/,
	"dropping subscription with a conflict log table is not allowed when prepared transactions exist"
);

# Resolve the prepared transaction: commit it on the publisher and let the
# apply worker apply COMMIT PREPARED.
$node_publisher->safe_psql('postgres', "COMMIT PREPARED 'gx_2pc'");
$node_subscriber->safe_psql('postgres', "ALTER SUBSCRIPTION sub_2pc ENABLE");
$node_subscriber->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_prepared_xacts")
  or die
  "Timed out while waiting for the prepared transaction to be resolved";
is( $node_subscriber->safe_psql(
		'postgres',
		"SELECT count(*) FROM $clt_2pc WHERE conflict_type = 'delete_missing'"
	),
	'1',
	'conflict recorded by the prepared transaction is committed');

# With the subscription disabled and no prepared transactions, changing the
# owner and dropping the conflict log table both succeed.
$node_subscriber->safe_psql('postgres', "ALTER SUBSCRIPTION sub_2pc DISABLE");
$node_subscriber->poll_query_until('postgres',
	"SELECT count(*) = 0 FROM pg_stat_subscription WHERE subname = 'sub_2pc' AND pid IS NOT NULL"
) or die "Timed out while waiting for the apply worker to stop";

$node_subscriber->safe_psql(
	'postgres', qq[
	ALTER SUBSCRIPTION sub_2pc OWNER TO regress_2pc_owner;
	ALTER SUBSCRIPTION sub_2pc OWNER TO CURRENT_USER;
]);

$node_subscriber->safe_psql('postgres',
	"ALTER SUBSCRIPTION sub_2pc SET (conflict_log_destination = 'log')");
is( $node_subscriber->safe_psql(
		'postgres',
		"SELECT subconflictlogrelid FROM pg_subscription WHERE subname = 'sub_2pc'"
	),
	'0',
	"conflict_log_destination is changed to 'log' for disabled subscription without prepared transactions"
);

# Clean up
$node_subscriber->safe_psql('postgres', "DROP SUBSCRIPTION sub_2pc");
$node_subscriber->safe_psql(
	'postgres', qq[
	REVOKE CREATE ON DATABASE postgres FROM regress_2pc_owner;
	DROP ROLE regress_2pc_owner;
	DROP TABLE tab_2pc;
]);
$node_publisher->safe_psql(
	'postgres', qq[
	DROP PUBLICATION pub_2pc;
	DROP TABLE tab_2pc;
]);

done_testing();
