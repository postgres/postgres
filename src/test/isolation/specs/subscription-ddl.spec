# Test concurrent subscription DDL across DROP SUBSCRIPTION, ALTER
# SUBSCRIPTION, ALTER SUBSCRIPTION ... OWNER TO, and REASSIGN OWNED BY.

setup
{
	SET client_min_messages = 'error';
	CREATE ROLE regress_sub_ddl_user1 SUPERUSER;
	CREATE ROLE regress_sub_ddl_user2 SUPERUSER;
	CREATE ROLE regress_sub_ddl_user3 SUPERUSER;
	CREATE SUBSCRIPTION regress_sub_ddl
		CONNECTION 'dbname=regress_doesnotexist'
		PUBLICATION regress_pub
		WITH (connect = false, slot_name = NONE, enabled = false);
	ALTER SUBSCRIPTION regress_sub_ddl OWNER TO regress_sub_ddl_user1;
}

teardown
{
	SET client_min_messages = 'error';
	DROP SUBSCRIPTION IF EXISTS regress_sub_ddl;
	DROP ROLE regress_sub_ddl_user1;
	DROP ROLE regress_sub_ddl_user2;
	DROP ROLE regress_sub_ddl_user3;
}

session s1
setup { SET client_min_messages = 'warning'; SET deadlock_timeout = '100ms'; }
step s1_begin { BEGIN; }
step s1_alter_disable { ALTER SUBSCRIPTION regress_sub_ddl DISABLE; }
step s1_alter_owner_user2 { ALTER SUBSCRIPTION regress_sub_ddl OWNER TO regress_sub_ddl_user2; }
step s1_alter_owner_user3 { ALTER SUBSCRIPTION regress_sub_ddl OWNER TO regress_sub_ddl_user3; }
step s1_reassign_owner { REASSIGN OWNED BY regress_sub_ddl_user1 TO regress_sub_ddl_user2; }
step s1_drop_sub { DROP SUBSCRIPTION regress_sub_ddl; }
step s1_commit { COMMIT; }
step s1_check_state
{
	SELECT subname, subowner::regrole
	FROM pg_subscription
	WHERE subname = 'regress_sub_ddl';
}

session s2
setup { SET client_min_messages = 'warning'; SET deadlock_timeout = '100ms'; }
step s2_drop_sub { DROP SUBSCRIPTION regress_sub_ddl; }
step s2_alter_disable { ALTER SUBSCRIPTION regress_sub_ddl DISABLE; }
step s2_alter_owner { ALTER SUBSCRIPTION regress_sub_ddl OWNER TO regress_sub_ddl_user2; }
step s2_reassign_owner { REASSIGN OWNED BY regress_sub_ddl_user1 TO regress_sub_ddl_user2; }

# Ownership changes must lock the subscription before updating the
# pg_subscription row. Otherwise, a transaction that changes the owner
# (locking the tuple) before running another command on the subscription
# deadlocks with a concurrent ALTER SUBSCRIPTION or DROP SUBSCRIPTION that
# locks the subscription before modifying the row. (Those commands still read
# pg_subscription before locking, so s2 fails with a concurrent update error
# once s1 commits.)
permutation s1_begin s1_alter_owner_user2 s2_alter_disable s1_alter_disable s1_commit s1_check_state
permutation s1_begin s1_reassign_owner s2_drop_sub s1_alter_disable s1_commit

# When ALTER SUBSCRIPTION ... OWNER TO waits for the subscription lock,
# locking via get_object_address() before reading pg_subscription avoids
# concurrent-update errors and catches concurrent drops.
permutation s1_begin s1_alter_disable s2_alter_owner s1_commit s1_check_state
permutation s1_begin s1_drop_sub s2_alter_owner s1_commit

# When REASSIGN OWNED BY waits for the subscription lock, a subscription that
# was concurrently reassigned to another owner or dropped must be skipped.
permutation s1_begin s1_alter_owner_user3 s2_reassign_owner s1_commit s1_check_state
permutation s1_begin s1_drop_sub s2_reassign_owner s1_commit
