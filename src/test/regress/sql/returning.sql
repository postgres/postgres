--
-- Test INSERT/UPDATE/DELETE RETURNING
--

-- Simple cases

CREATE TEMP TABLE foo (f1 serial, f2 text, f3 int default 42);

INSERT INTO foo (f2,f3)
  VALUES ('test', DEFAULT), ('More', 11), (upper('more'), 7+9)
  RETURNING *, f1+f3 AS sum;

SELECT * FROM foo;

UPDATE foo SET f2 = lower(f2), f3 = DEFAULT RETURNING foo.*, f1+f3 AS sum13;

SELECT * FROM foo;

DELETE FROM foo WHERE f1 > 2 RETURNING f3, f2, f1, least(f1,f3);

SELECT * FROM foo;

-- Subplans and initplans in the RETURNING list

INSERT INTO foo SELECT f1+10, f2, f3+99 FROM foo
  RETURNING *, f1+112 IN (SELECT q1 FROM int8_tbl) AS subplan,
    EXISTS(SELECT * FROM int4_tbl) AS initplan;

UPDATE foo SET f3 = f3 * 2
  WHERE f1 > 10
  RETURNING *, f1+112 IN (SELECT q1 FROM int8_tbl) AS subplan,
    EXISTS(SELECT * FROM int4_tbl) AS initplan;

DELETE FROM foo
  WHERE f1 > 10
  RETURNING *, f1+112 IN (SELECT q1 FROM int8_tbl) AS subplan,
    EXISTS(SELECT * FROM int4_tbl) AS initplan;

-- Joins

UPDATE foo SET f3 = f3*2
  FROM int4_tbl i
  WHERE foo.f1 + 123455 = i.f1
  RETURNING foo.*, i.f1 as "i.f1";

SELECT * FROM foo;

DELETE FROM foo
  USING int4_tbl i
  WHERE foo.f1 + 123455 = i.f1
  RETURNING foo.*, i.f1 as "i.f1";

SELECT * FROM foo;

-- Check inheritance cases

CREATE TEMP TABLE foochild (fc int) INHERITS (foo);

INSERT INTO foochild VALUES(123,'child',999,-123);

ALTER TABLE foo ADD COLUMN f4 int8 DEFAULT 99;

SELECT * FROM foo;
SELECT * FROM foochild;

UPDATE foo SET f4 = f4 + f3 WHERE f4 = 99 RETURNING *;

SELECT * FROM foo;
SELECT * FROM foochild;

UPDATE foo SET f3 = f3*2
  FROM int8_tbl i
  WHERE foo.f1 = i.q2
  RETURNING *;

SELECT * FROM foo;
SELECT * FROM foochild;

DELETE FROM foo
  USING int8_tbl i
  WHERE foo.f1 = i.q2
  RETURNING *;

SELECT * FROM foo;
SELECT * FROM foochild;

DROP TABLE foochild;

-- Rules and views

CREATE TEMP VIEW voo AS SELECT f1, f2 FROM foo;

CREATE RULE voo_i AS ON INSERT TO voo DO INSTEAD
  INSERT INTO foo VALUES(new.*, 57);

INSERT INTO voo VALUES(11,'zit');
-- fails:
INSERT INTO voo VALUES(12,'zoo') RETURNING *, f1*2;

-- fails, incompatible list:
CREATE OR REPLACE RULE voo_i AS ON INSERT TO voo DO INSTEAD
  INSERT INTO foo VALUES(new.*, 57) RETURNING *;

CREATE OR REPLACE RULE voo_i AS ON INSERT TO voo DO INSTEAD
  INSERT INTO foo VALUES(new.*, 57) RETURNING f1, f2;

-- should still work
INSERT INTO voo VALUES(13,'zit2');
-- works now
INSERT INTO voo VALUES(14,'zoo2') RETURNING *;

SELECT * FROM foo;
SELECT * FROM voo;

CREATE OR REPLACE RULE voo_u AS ON UPDATE TO voo DO INSTEAD
  UPDATE foo SET f1 = new.f1, f2 = new.f2 WHERE f1 = old.f1
  RETURNING f1, f2;

update voo set f1 = f1 + 1 where f2 = 'zoo2';
update voo set f1 = f1 + 1 where f2 = 'zoo2' RETURNING *, f1*2;

SELECT * FROM foo;
SELECT * FROM voo;

CREATE OR REPLACE RULE voo_d AS ON DELETE TO voo DO INSTEAD
  DELETE FROM foo WHERE f1 = old.f1
  RETURNING f1, f2;

DELETE FROM foo WHERE f1 = 13;
DELETE FROM foo WHERE f2 = 'zit' RETURNING *;

SELECT * FROM foo;
SELECT * FROM voo;

-- Check use of a whole-row variable for an un-flattenable view
CREATE TEMP VIEW foo_v AS SELECT * FROM foo OFFSET 0;
UPDATE foo SET f2 = foo_v.f2 FROM foo_v WHERE foo_v.f1 = foo.f1
  RETURNING foo_v;
SELECT * FROM foo;

-- Check use of a whole-row variable for an inlined set-returning function
CREATE FUNCTION foo_f() RETURNS SETOF foo AS
  $$ SELECT * FROM foo OFFSET 0 $$ LANGUAGE sql STABLE;
UPDATE foo SET f2 = foo_f.f2 FROM foo_f() WHERE foo_f.f1 = foo.f1
  RETURNING foo_f;
SELECT * FROM foo;
DROP FUNCTION foo_f();

-- As above, but SRF is defined to return a composite type
CREATE TYPE foo_t AS (f1 int, f2 text, f3 int, f4 int8);
CREATE FUNCTION foo_f() RETURNS SETOF foo_t AS
  $$ SELECT * FROM foo OFFSET 0 $$ LANGUAGE sql STABLE;
UPDATE foo SET f2 = foo_f.f2 FROM foo_f() WHERE foo_f.f1 = foo.f1
  RETURNING foo_f;
SELECT * FROM foo;
DROP FUNCTION foo_f();
DROP TYPE foo_t;

-- Try a join case

CREATE TEMP TABLE joinme (f2j text, other int);
INSERT INTO joinme VALUES('more', 12345);
INSERT INTO joinme VALUES('zoo2', 54321);
INSERT INTO joinme VALUES('other', 0);

CREATE TEMP VIEW joinview AS
  SELECT foo.*, other FROM foo JOIN joinme ON (f2 = f2j);

SELECT * FROM joinview;

CREATE RULE joinview_u AS ON UPDATE TO joinview DO INSTEAD
  UPDATE foo SET f1 = new.f1, f3 = new.f3
    FROM joinme WHERE f2 = f2j AND f2 = old.f2
    RETURNING foo.*, other;

UPDATE joinview SET f1 = f1 + 1 WHERE f3 = 57 RETURNING *, other + 1;

SELECT * FROM joinview;
SELECT * FROM foo;
SELECT * FROM voo;

-- Check aliased target relation
INSERT INTO foo AS bar DEFAULT VALUES RETURNING *; -- ok
INSERT INTO foo AS bar DEFAULT VALUES RETURNING foo.*; -- fails, wrong name
INSERT INTO foo AS bar DEFAULT VALUES RETURNING bar.*; -- ok
INSERT INTO foo AS bar DEFAULT VALUES RETURNING bar.f3; -- ok

--
-- Test RETURNING OLD/NEW.
--
-- Start with new data, to ensure predictable TIDs.
--
TRUNCATE foo;
INSERT INTO foo VALUES (1, 'xxx', 10, 20), (2, 'more', 42, 141), (3, 'zoo2', 57, 99);

-- Error cases
INSERT INTO foo DEFAULT VALUES RETURNING WITH (nonsuch AS something) *;
INSERT INTO foo DEFAULT VALUES RETURNING WITH (new AS foo) *;
INSERT INTO foo DEFAULT VALUES RETURNING WITH (old AS o, new AS n, old AS o) *;
INSERT INTO foo DEFAULT VALUES RETURNING WITH (old AS o, new AS n, new AS n) *;
INSERT INTO foo DEFAULT VALUES RETURNING WITH (old AS x, new AS x) *;

-- INSERT has NEW, but not OLD
EXPLAIN (verbose, costs off)
INSERT INTO foo VALUES (4)
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;
INSERT INTO foo VALUES (4)
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

-- INSERT ... ON CONFLICT ... UPDATE has OLD and NEW
CREATE UNIQUE INDEX foo_f1_idx ON foo (f1);
EXPLAIN (verbose, costs off)
INSERT INTO foo VALUES (4, 'conflict'), (5, 'ok')
  ON CONFLICT (f1) DO UPDATE SET f2 = excluded.f2||'ed', f3 = -1
  RETURNING WITH (OLD AS o, NEW AS n)
            o.tableoid::regclass, o.ctid, o.*,
            n.tableoid::regclass, n.ctid, n.*, *;
INSERT INTO foo VALUES (4, 'conflict'), (5, 'ok')
  ON CONFLICT (f1) DO UPDATE SET f2 = excluded.f2||'ed', f3 = -1
  RETURNING WITH (OLD AS o, NEW AS n)
            o.tableoid::regclass, o.ctid, o.*,
            n.tableoid::regclass, n.ctid, n.*, *;

-- UPDATE has OLD and NEW
EXPLAIN (verbose, costs off)
UPDATE foo SET f4 = 100 WHERE f1 = 5
  RETURNING old.tableoid::regclass, old.ctid, old.*, old,
            new.tableoid::regclass, new.ctid, new.*, new,
            old.f4::text||'->'||new.f4::text AS change;
UPDATE foo SET f4 = 100 WHERE f1 = 5
  RETURNING old.tableoid::regclass, old.ctid, old.*, old,
            new.tableoid::regclass, new.ctid, new.*, new,
            old.f4::text||'->'||new.f4::text AS change;

-- DELETE has OLD, but not NEW
EXPLAIN (verbose, costs off)
DELETE FROM foo WHERE f1 = 5
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;
DELETE FROM foo WHERE f1 = 5
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

-- Parenthesized OLD and NEW
INSERT INTO foo VALUES (6, 'paren-test', 60, 600)
  RETURNING old, (old).f4, (old).*,
            new, (new).f4, (new).*;
UPDATE foo SET f4 = 700 WHERE f1 = 6
  RETURNING old, (old).f4, (old).*,
            new, (new).f4, (new).*;
DELETE FROM foo WHERE f1 = 6
  RETURNING old, (old).f4, (old).*,
            new, (new).f4, (new).*;

-- RETURNING OLD and NEW from subquery
EXPLAIN (verbose, costs off)
INSERT INTO foo VALUES (5, 'subquery test')
  RETURNING (SELECT max(old.f4 + x) FROM generate_series(1, 10) x) old_max,
            (SELECT max(new.f4 + x) FROM generate_series(1, 10) x) new_max;
INSERT INTO foo VALUES (5, 'subquery test')
  RETURNING (SELECT max(old.f4 + x) FROM generate_series(1, 10) x) old_max,
            (SELECT max(new.f4 + x) FROM generate_series(1, 10) x) new_max;

EXPLAIN (verbose, costs off)
UPDATE foo SET f4 = 100 WHERE f1 = 5
  RETURNING (SELECT old.f4 = new.f4),
            (SELECT max(old.f4 + x) FROM generate_series(1, 10) x) old_max,
            (SELECT max(new.f4 + x) FROM generate_series(1, 10) x) new_max;
UPDATE foo SET f4 = 100 WHERE f1 = 5
  RETURNING (SELECT old.f4 = new.f4),
            (SELECT max(old.f4 + x) FROM generate_series(1, 10) x) old_max,
            (SELECT max(new.f4 + x) FROM generate_series(1, 10) x) new_max;

EXPLAIN (verbose, costs off)
DELETE FROM foo WHERE f1 = 5
  RETURNING (SELECT max(old.f4 + x) FROM generate_series(1, 10) x) old_max,
            (SELECT max(new.f4 + x) FROM generate_series(1, 10) x) new_max;
DELETE FROM foo WHERE f1 = 5
  RETURNING (SELECT max(old.f4 + x) FROM generate_series(1, 10) x) old_max,
            (SELECT max(new.f4 + x) FROM generate_series(1, 10) x) new_max;

-- DELETE turned into UPDATE by a rule has OLD and NEW
CREATE RULE foo_del_rule AS ON DELETE TO foo DO INSTEAD
  UPDATE foo SET f2 = f2||' (deleted)', f3 = -1, f4 = -1 WHERE f1 = OLD.f1
  RETURNING *;
EXPLAIN (verbose, costs off)
DELETE FROM foo WHERE f1 = 4 RETURNING old.*,new.*, *;
DELETE FROM foo WHERE f1 = 4 RETURNING old.*,new.*, *;

-- system columns are not available when the query is rewritten by a rule
DELETE FROM foo WHERE f1 = 4 RETURNING tableoid;
DELETE FROM foo WHERE f1 = 4 RETURNING old.ctid;
DELETE FROM foo WHERE f1 = 4 RETURNING new.xmin;

-- UPDATE on view with rule
EXPLAIN (verbose, costs off)
UPDATE joinview SET f3 = f3 + 1 WHERE f3 = 57
  RETURNING old.*, new.*, *, new.f3 - old.f3 AS delta_f3;
UPDATE joinview SET f3 = f3 + 1 WHERE f3 = 57
  RETURNING old.*, new.*, *, new.f3 - old.f3 AS delta_f3;

-- UPDATE on view with INSTEAD OF trigger
CREATE FUNCTION joinview_upd_trig_fn() RETURNS trigger
LANGUAGE plpgsql AS
$$
BEGIN
  RAISE NOTICE 'UPDATE: % -> %', old, new;
  UPDATE foo SET f1 = new.f1, f3 = new.f3, f4 = new.f4 * 10
    FROM joinme WHERE f2 = f2j AND f2 = old.f2
    RETURNING new.f1, new.f4 INTO new.f1, new.f4;  -- should fail
  RETURN NEW;
END;
$$;
CREATE TRIGGER joinview_upd_trig INSTEAD OF UPDATE ON joinview
  FOR EACH ROW EXECUTE FUNCTION joinview_upd_trig_fn();
DROP RULE joinview_u ON joinview;
UPDATE joinview SET f3 = f3 + 1, f4 = 7 WHERE f3 = 58
  RETURNING old.*, new.*, *, new.f3 - old.f3 AS delta_f3;  -- should fail

CREATE OR REPLACE FUNCTION joinview_upd_trig_fn() RETURNS trigger
LANGUAGE plpgsql AS
$$
BEGIN
  RAISE NOTICE 'UPDATE: % -> %', old, new;
  UPDATE foo SET f1 = new.f1, f3 = new.f3, f4 = new.f4 * 10
    FROM joinme WHERE f2 = f2j AND f2 = old.f2
    RETURNING WITH (new AS n) new.f1, n.f4 INTO new.f1, new.f4;  -- now ok
  RETURN NEW;
END;
$$;
EXPLAIN (verbose, costs off)
UPDATE joinview SET f3 = f3 + 1, f4 = 7 WHERE f3 = 58
  RETURNING old.*, new.*, *, new.f3 - old.f3 AS delta_f3;
UPDATE joinview SET f3 = f3 + 1, f4 = 7 WHERE f3 = 58
  RETURNING old.*, new.*, *, new.f3 - old.f3 AS delta_f3;  -- should succeed

-- Test wholerow & dropped column handling
ALTER TABLE foo DROP COLUMN f3 CASCADE;
UPDATE foo SET f4 = f4 + 1 RETURNING old.f3;  -- should fail
UPDATE foo SET f4 = f4 + 1 RETURNING old, new;

-- INSERT/DELETE on zero column table
CREATE TABLE zerocol();
INSERT INTO zerocol SELECT RETURNING old.*, new.*, *;
INSERT INTO zerocol SELECT
  RETURNING old.tableoid::regclass, old.ctid,
            new.tableoid::regclass, new.ctid, ctid, *;
DELETE FROM zerocol
  RETURNING old.tableoid::regclass, old.ctid,
            new.tableoid::regclass, new.ctid, ctid, *;
DROP TABLE zerocol;

-- Test schema-qualified table name in RETURNING list
CREATE TABLE public.tt(a int, b int);
INSERT INTO public.tt VALUES (1, 10);
UPDATE public.tt SET b = b * 2 RETURNING a, b, old.b, new.b, tt.b, public.tt.b;
DROP TABLE public.tt;

-- Test cross-partition updates and attribute mapping
CREATE TABLE foo_parted (a int, b float8, c text) PARTITION BY LIST (a);
CREATE TABLE foo_part_s1 PARTITION OF foo_parted FOR VALUES IN (1);
CREATE TABLE foo_part_s2 PARTITION OF foo_parted FOR VALUES IN (2);
CREATE TABLE foo_part_d1 (c text, a int, b float8);
ALTER TABLE foo_parted ATTACH PARTITION foo_part_d1 FOR VALUES IN (3);
CREATE TABLE foo_part_d2 (b float8, c text, a int);
ALTER TABLE foo_parted ATTACH PARTITION foo_part_d2 FOR VALUES IN (4);

INSERT INTO foo_parted
  VALUES (1, 17.1, 'P1'), (2, 17.2, 'P2'), (3, 17.3, 'P3'), (4, 17.4, 'P4')
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

UPDATE foo_parted SET a = 2, b = b + 1, c = c || '->P2' WHERE a = 1
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

UPDATE foo_parted SET a = 1, b = b + 1, c = c || '->P1' WHERE a = 3
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

UPDATE foo_parted SET a = 3, b = b + 1, c = c || '->P3' WHERE a = 1
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

UPDATE foo_parted SET a = 4, b = b + 1, c = c || '->P4' WHERE a = 3
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

-- cross-partition update that uses ReturningExpr nodes, without returning
-- old/new table values
CREATE VIEW foo_parted_v AS SELECT *, 'xxx' AS dummy FROM foo_parted;
UPDATE foo_parted_v SET a = 1, c = c || '->P1' WHERE a = 2 AND c = 'P2'
  RETURNING 'P2:'||old.dummy, 'P1:'||new.dummy;

DELETE FROM foo_parted
  RETURNING old.tableoid::regclass, old.ctid, old.*,
            new.tableoid::regclass, new.ctid, new.*, *;

DROP TABLE foo_parted CASCADE;

-- Test deparsing
CREATE FUNCTION foo_update()
  RETURNS void
  LANGUAGE sql
BEGIN ATOMIC
  WITH u1 AS (
    UPDATE foo SET f1 = f1 + 1 RETURNING old.*, new.*
  ), u2 AS (
    UPDATE foo SET f1 = f1 + 1 RETURNING WITH (OLD AS "old foo") "old foo".*, new.*
  ), u3 AS (
    UPDATE foo SET f1 = f1 + 1 RETURNING WITH (NEW AS "new foo") old.*, "new foo".*
  )
  UPDATE foo SET f1 = f1 + 1
    RETURNING WITH (OLD AS o, NEW AS n)
              o.*, n.*, o, n, o.f1 = n.f1, o = n,
              (SELECT o.f2 = n.f2),
              (SELECT count(*) FROM foo WHERE foo.f1 = o.f4),
              (SELECT count(*) FROM foo WHERE foo.f4 = n.f4),
              (SELECT count(*) FROM foo WHERE foo = o),
              (SELECT count(*) FROM foo WHERE foo = n);
END;

\sf foo_update
DROP FUNCTION foo_update;

-- Deparsing must print the OLD/NEW aliases of the ModifyTable that owns a
-- RETURNING list also inside its SubPlans, even when a data-modifying CTE
-- has set different aliases.
CREATE TABLE returning_e1 (k int, c int);
CREATE TABLE returning_e2 (k int, c int);

EXPLAIN (VERBOSE, COSTS OFF)
WITH x AS (UPDATE returning_e2 SET c = c + 1
           RETURNING WITH (OLD AS o, NEW AS n) o.k)
UPDATE returning_e1 SET c = c + 1
  RETURNING WITH (OLD AS p, NEW AS q) p.c,
    (SELECT count(*) FROM returning_e2 WHERE returning_e2.c = p.c) AS m,
    (SELECT count(*) FROM returning_e2 WHERE returning_e2.c = q.c) AS m2;

-- likewise when a SubPlan compares values returned by the CTE
EXPLAIN (VERBOSE, COSTS OFF)
WITH x AS (UPDATE returning_e2 SET c = c + 1
           RETURNING WITH (OLD AS o, NEW AS n) n.k, o.c AS oc)
UPDATE returning_e1 SET c = c + 1
  RETURNING WITH (OLD AS p) p.c,
    (SELECT count(*) FROM x WHERE x.oc = p.c) AS m;

DROP TABLE returning_e1, returning_e2;

-- Test that the planner does not fold OLD/NEW IS NULL tests to constants
-- based on NOT NULL constraints, since OLD is NULL for INSERT and NEW is
-- NULL for DELETE.
CREATE TEMP TABLE ret_nn (a int NOT NULL);

-- INSERT has no OLD row, should return true
INSERT INTO ret_nn VALUES (1) RETURNING old.a IS NULL;

-- DELETE has no NEW row, should return true
DELETE FROM ret_nn WHERE a = 1 RETURNING new.a IS NULL;

-- MERGE: DELETE should have new.a IS NULL, INSERT should have old.a IS NULL
INSERT INTO ret_nn VALUES (2);
MERGE INTO ret_nn USING (VALUES (2), (3)) AS src(a) ON ret_nn.a = src.a
  WHEN MATCHED THEN DELETE
  WHEN NOT MATCHED THEN INSERT VALUES (src.a)
  RETURNING merge_action(), old.a IS NULL, new.a IS NULL;

DROP TABLE ret_nn;

--
-- Bug #19929: OLD/NEW in subplans
--
CREATE TABLE ret_sp (a int PRIMARY KEY, b text);
CREATE VIEW ret_spv AS SELECT a, b, COALESCE(a, 0) AS c FROM ret_sp;

-- test original crash
INSERT INTO ret_sp VALUES (1, 'one') RETURNING old.a IN (SELECT 1);
UPDATE ret_sp SET a = a + 10 RETURNING old.a IN (SELECT 1), new.a IN (SELECT 11);
DELETE FROM ret_sp RETURNING EXISTS (SELECT WHERE new.a = 11);

MERGE INTO ret_sp t USING (VALUES (1)) AS s(k) ON t.a = s.k
  WHEN NOT MATCHED THEN INSERT VALUES (s.k, 'one')
  RETURNING merge_action(), old.a IN (SELECT 1), new.a IN (SELECT 1);

MERGE INTO ret_sp t USING (VALUES (1)) AS s(k) ON t.a = s.k
  WHEN MATCHED THEN DELETE
  RETURNING merge_action(), old.a IN (SELECT 1), new.a IN (SELECT 1);

-- test system/wholerow columns
INSERT INTO ret_sp VALUES (1, 'one')
  RETURNING old.a IN (SELECT 1) AS old_a_hashed,
            old.a < ANY (SELECT 5) AS old_a_nonhashed,
            old::text IN (SELECT '(,)') AS old_whole_in,
            EXISTS (SELECT WHERE old::text = '(,)') AS old_whole_exists,
            old.tableoid IN (SELECT 0::oid) AS old_tableoid,
            new.a IN (SELECT 1) AS new_a,
            new::text IN (SELECT '(1,one)') AS new_whole_in,
            new.tableoid IN (SELECT 'ret_sp'::regclass::oid) AS new_tableoid;

UPDATE ret_sp SET a = a + 10
  RETURNING old.a IN (SELECT 1) AS old_hashed,
            new.a IN (SELECT 11) AS new_hashed,
            old.a < ANY (SELECT 5) AS old_nonhashed,
            new.a > ALL (SELECT 5 UNION ALL SELECT 10) AS new_all,
            ROW(old.a, new.a) < ANY (SELECT 5, 20) AS rowcmp_nonhashed,
            (old.a, new.a) = ANY (SELECT 1, 11) AS rowcmp_hashed,
            old::text IN (SELECT '(1,one)') AS old_whole,
            new::text IN (SELECT '(11,one)') AS new_whole,
            old.tableoid IN (SELECT 'ret_sp'::regclass::oid) AS old_tableoid,
            new.tableoid IN (SELECT 'ret_sp'::regclass::oid) AS new_tableoid;

DELETE FROM ret_sp
  RETURNING new.a IN (SELECT 11) AS new_a_hashed,
            new.a < ANY (SELECT 15) AS new_a_nonhashed,
            new.tableoid::text IN (SELECT '0') AS new_tableoid,
            EXISTS (SELECT WHERE new::text = '(,)') AS new_whole_exists,
            EXISTS (SELECT WHERE new.a = 11) AS new_a_exists,
            old.a IN (SELECT 11) AS old_a_hashed,
            old.a < ANY (SELECT 15) AS old_a_nonhashed,
            old::text IN (SELECT '(11,one)') AS old_whole_in,
            old.tableoid IN (SELECT 'ret_sp'::regclass::oid) AS old_tableoid;

MERGE INTO ret_sp t USING (VALUES (1)) AS s(k) ON t.a = s.k
  WHEN NOT MATCHED THEN INSERT VALUES (s.k, 'one')
  RETURNING merge_action(),
            EXISTS (SELECT WHERE old::text = '(,)') AS old_whole_exists,
            EXISTS (SELECT WHERE new::text = '(1,one)') AS new_whole_exists;

MERGE INTO ret_sp t USING (VALUES (-1)) AS s(k) ON t.a = s.k
  WHEN NOT MATCHED BY SOURCE THEN DELETE
  RETURNING merge_action(),
            old::text IN (SELECT '(1,one)') AS old_whole,
            new::text IN (SELECT '(,)') AS new_whole;

-- test nested subplans
INSERT INTO ret_sp VALUES (1, 'one')
  RETURNING (SELECT old.a IN (SELECT 1)) AS nested_param,
            ((old.a IN (SELECT 1)) IS NULL) IN (SELECT true) AS nested_lhs_hashed,
            ((old.a IN (SELECT 1)) IS NULL) >= ANY (SELECT true) AS nested_lhs_nonhashed,
            (SELECT old::text IN (SELECT '(,)')) AS nested_whole;

UPDATE ret_sp SET a = a + 10
  RETURNING (SELECT new.a IN (SELECT 11)) AS nested_param,
            ((new.a IN (SELECT 11)) IS NULL) IN (SELECT false) AS nested_lhs_hashed,
            ((new.a IN (SELECT 11)) IS NULL) <= ANY (SELECT false) AS nested_lhs_nonhashed;

DELETE FROM ret_sp
  RETURNING (SELECT new.a IN (SELECT 11)) AS nested_param,
            ((new.a IN (SELECT 11)) IS NULL) IN (SELECT true) AS nested_lhs_hashed,
            ((new.a IN (SELECT 11)) IS NULL) >= ANY (SELECT true) AS nested_lhs_nonhashed,
            (SELECT new::text IN (SELECT '(,)')) AS nested_whole;

-- test ReturningExpr nodes using auto-updatable view
INSERT INTO ret_spv VALUES (1, 'one')
  RETURNING old.c IN (SELECT 0) AS old_c_hashed,
            old.c < ANY (SELECT 5) AS old_c_nonhashed,
            new.c IN (SELECT 1) AS new_c;

UPDATE ret_spv SET a = a + 10
  RETURNING old.c IN (SELECT 1) AS old_c,
            new.c IN (SELECT 11) AS new_c;

DELETE FROM ret_spv
  RETURNING new.c IN (SELECT 0) AS new_c_hashed,
            new.c < ANY (SELECT 15) AS new_c_nonhashed,
            old.c IN (SELECT 11) AS old_c;

-- test INSERT ... ON CONFLICT DO UPDATE
INSERT INTO ret_sp VALUES (1, 'uno') ON CONFLICT (a) DO UPDATE SET b = excluded.b
  RETURNING old.b IN (SELECT 'uno') AS old_b,
            new.b IN (SELECT 'uno') AS new_b,
            old::text IN (SELECT '(1,uno)') AS old_whole,
            new::text IN (SELECT '(1,uno)') AS new_whole;

INSERT INTO ret_sp VALUES (1, 'one') ON CONFLICT (a) DO UPDATE SET b = excluded.b
  RETURNING old.b IN (SELECT 'uno') AS old_b,
            new.b IN (SELECT 'one') AS new_b,
            old::text IN (SELECT '(1,uno)') AS old_whole,
            new::text IN (SELECT '(1,one)') AS new_whole;

-- check that a hashed subplan clears OLD_IS_NULL between rows
WITH ins AS (
  INSERT INTO ret_sp VALUES (2, 'two'), (1, 'updated')
    ON CONFLICT (a) DO UPDATE SET b = excluded.b
    RETURNING new.a AS id,
              old::text IN (SELECT '(1,one)'::text) AS old_matches
)
SELECT * FROM ins ORDER BY id DESC;

DELETE FROM ret_sp;

-- test with JIT forced on
BEGIN;
SET LOCAL jit = on;
SET LOCAL jit_above_cost = 0;

INSERT INTO ret_sp VALUES (1, 'one')
  RETURNING old.a IN (SELECT 1) AS old_a_hashed,
            old.a < ANY (SELECT 5) AS old_a_nonhashed,
            EXISTS (SELECT WHERE old::text = '(,)') AS old_whole_exists,
            old.tableoid::text IN (SELECT '0') AS old_tableoid,
            new.a IN (SELECT 1) AS new_a;

UPDATE ret_sp SET a = a + 10
  RETURNING old.a IN (SELECT 1) AS old_a_hashed,
            new.a IN (SELECT 11) AS new_a_hashed,
            ROW(old.a, new.a) < ANY (SELECT 5, 20) AS rowcmp,
            old::text IN (SELECT '(1,one)') AS old_whole,
            new::text IN (SELECT '(11,one)') AS new_whole;

DELETE FROM ret_sp
  RETURNING new.a IN (SELECT 1) AS new_a_hashed,
            new.a < ANY (SELECT 5) AS new_a_nonhashed,
            EXISTS (SELECT WHERE new::text = '(,)') AS new_whole_exists,
            new.tableoid::text IN (SELECT '0') AS new_tableoid,
            old.a IN (SELECT 11) AS old_a;

ROLLBACK;

DROP VIEW ret_spv;
DROP TABLE ret_sp;

-- test cases for bug #20042
CREATE TEMP TABLE t (a int);
CREATE TEMP VIEW v AS SELECT a, (SELECT a) AS sub FROM t;

INSERT INTO v(a) VALUES (1) RETURNING (SELECT old.sub IN (SELECT 1));
INSERT INTO v(a) VALUES (1) RETURNING (SELECT new.sub IN (SELECT 1));
UPDATE v SET a = 2 RETURNING (SELECT old.sub IN (SELECT 1));
DELETE FROM v RETURNING (SELECT new.sub IN (SELECT 1));
