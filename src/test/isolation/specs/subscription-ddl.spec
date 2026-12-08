# Test concurrent subscription DDL, covering conflict log table lock ordering
# and post-lock tuple fetching across DROP SUBSCRIPTION and ALTER SUBSCRIPTION.

setup
{
	SET client_min_messages = 'error';
	CREATE ROLE regress_sub_ddl_user1;
	CREATE ROLE regress_sub_ddl_user2;
	CREATE SUBSCRIPTION regress_sub_ddl
		CONNECTION 'dbname=regress_doesnotexist'
		PUBLICATION regress_pub
		WITH (connect = false, slot_name = NONE, enabled = false,
			  conflict_log_destination = 'table');
	ALTER SUBSCRIPTION regress_sub_ddl OWNER TO regress_sub_ddl_user1;
	CREATE FUNCTION regress_lock_clt() RETURNS void LANGUAGE plpgsql AS $$
	DECLARE
		clt regclass;
	BEGIN
		SELECT subconflictlogrelid INTO clt
		FROM pg_subscription
		WHERE subname = 'regress_sub_ddl';
		EXECUTE format('SELECT count(*) FROM %s', clt);
	END;
	$$;
}

teardown
{
	SET client_min_messages = 'error';
	DROP FUNCTION regress_lock_clt();
	DROP SUBSCRIPTION IF EXISTS regress_sub_ddl;
	DROP ROLE regress_sub_ddl_user1;
	DROP ROLE regress_sub_ddl_user2;
}

session s1
setup { SET client_min_messages = 'warning'; SET deadlock_timeout = '100ms'; }
step s1_begin { BEGIN; }
step s1_alter_log { ALTER SUBSCRIPTION regress_sub_ddl SET (conflict_log_destination = 'log'); }
step s1_alter_table { ALTER SUBSCRIPTION regress_sub_ddl SET (conflict_log_destination = 'table'); }
step s1_drop_sub { DROP SUBSCRIPTION regress_sub_ddl; }
step s1_commit { COMMIT; }
step s1_check_state
{
	SELECT s.subname, s.subowner::regrole, s.subconflictlogdest,
		   c.relowner::regrole AS clt_owner
	FROM pg_subscription s
	LEFT JOIN pg_class c ON c.oid = s.subconflictlogrelid
	WHERE s.subname = 'regress_sub_ddl';
}
step s1_check_orphan_clt
{
	SELECT count(*) AS orphan_clts
	FROM pg_class c
	WHERE c.relnamespace = 'pg_conflict'::regnamespace
	  AND NOT EXISTS (SELECT 1 FROM pg_subscription s
					  WHERE s.subconflictlogrelid = c.oid);
}

session s2
setup { SET client_min_messages = 'warning'; SET deadlock_timeout = '100ms'; }
step s2_drop_sub { DROP SUBSCRIPTION regress_sub_ddl; }
step s2_alter_owner { ALTER SUBSCRIPTION regress_sub_ddl OWNER TO regress_sub_ddl_user2; }
step s2_alter_log { ALTER SUBSCRIPTION regress_sub_ddl SET (conflict_log_destination = 'log'); }

session s3
step s3_lock_clt { BEGIN; SELECT regress_lock_clt(); }
step s3_commit { COMMIT; }

# DROP SUBSCRIPTION and ALTER SUBSCRIPTION ... OWNER TO must both lock the
# conflict log table before modifying the pg_subscription row. Hold a lock on
# the conflict log table in s3 so ALTER OWNER queues ahead of DROP on that
# lock. If DROP deleted the pg_subscription row before locking the table,
# ALTER OWNER would acquire the table lock once s3 commits and deadlock
# waiting for DROP to finish deleting the row.
permutation s3_lock_clt s2_alter_owner s1_drop_sub s3_commit

# DROP SUBSCRIPTION must lock the subscription before reading pg_subscription.
# When s1 creates a conflict log table while DROP SUBSCRIPTION waits for the
# subscription lock, reading pg_subscription beforehand would either fail with
# a concurrent tuple update or miss the new table and leave it orphaned.
permutation s1_alter_log s1_begin s1_alter_table s2_drop_sub s1_commit s1_check_orphan_clt

# Likewise, when s1 drops the conflict log table while another ALTER
# SUBSCRIPTION waits for the subscription lock to drop it too, reading
# pg_subscription before locking would attempt to drop an already-removed
# table and fail with a cache lookup error.
permutation s1_begin s1_alter_log s2_alter_log s1_commit s1_check_state
