-- interval check

CREATE TABLE intervaltmp (a interval);

\copy intervaltmp from 'data/interval.data'

SET enable_seqscan=on;

SELECT count(*) FROM intervaltmp WHERE a <  '199 days 21:21:23';

SELECT count(*) FROM intervaltmp WHERE a <= '199 days 21:21:23';

SELECT count(*) FROM intervaltmp WHERE a  = '199 days 21:21:23';

SELECT count(*) FROM intervaltmp WHERE a >= '199 days 21:21:23';

SELECT count(*) FROM intervaltmp WHERE a >  '199 days 21:21:23';

SELECT a, a <-> '199 days 21:21:23' FROM intervaltmp ORDER BY a <-> '199 days 21:21:23' LIMIT 3;

CREATE INDEX intervalidx ON intervaltmp USING gist ( a );

SET enable_seqscan=off;

SELECT count(*) FROM intervaltmp WHERE a <  '199 days 21:21:23'::interval;

SELECT count(*) FROM intervaltmp WHERE a <= '199 days 21:21:23'::interval;

SELECT count(*) FROM intervaltmp WHERE a  = '199 days 21:21:23'::interval;

SELECT count(*) FROM intervaltmp WHERE a >= '199 days 21:21:23'::interval;

SELECT count(*) FROM intervaltmp WHERE a >  '199 days 21:21:23'::interval;

EXPLAIN (COSTS OFF)
SELECT a, a <-> '199 days 21:21:23' FROM intervaltmp ORDER BY a <-> '199 days 21:21:23' LIMIT 3;
SELECT a, a <-> '199 days 21:21:23' FROM intervaltmp ORDER BY a <-> '199 days 21:21:23' LIMIT 3;

SET enable_indexonlyscan=off;

EXPLAIN (COSTS OFF)
SELECT a, a <-> '199 days 21:21:23' FROM intervaltmp ORDER BY a <-> '199 days 21:21:23' LIMIT 3;
SELECT a, a <-> '199 days 21:21:23' FROM intervaltmp ORDER BY a <-> '199 days 21:21:23' LIMIT 3;

-- the <-> operator must not report overflow
SELECT 'infinity'::interval <-> 'infinity'::interval AS same_pos,
       '-infinity'::interval <-> '-infinity'::interval AS same_neg,
       'infinity'::interval <-> '-infinity'::interval AS opposite,
       '1 day'::interval <-> 'infinity'::interval AS finite_inf;
SELECT '178000000 years'::interval <-> '-178000000 years'::interval AS sub_overflow;
SELECT '-178956970 years -7 months'::interval <-> '1 mon'::interval AS negate_overflow;
SELECT make_interval(days => 178956971, hours => -2147483647) <-> make_interval(hours => 2147483647) AS fields_cancel;
SELECT make_interval(hours => -2147483647) <-> make_interval(hours => 2147483647) AS time_overflow;
SELECT (make_interval(months => -2147483648) <-> '0') <
       (make_interval(months => -2147483647, days => -2147483647) <-> '0') AS monotonic;

-- KNN order must agree with the <-> operator
CREATE TABLE intervalknn (a interval);
INSERT INTO intervalknn VALUES ('-infinity'), ('0'),
  (make_interval(days => 178956971, hours => -2147483647));
CREATE INDEX intervalknnidx ON intervalknn USING gist (a);
SELECT a, a <-> '-178000000 years' FROM intervalknn ORDER BY a <-> '-178000000 years';
SELECT a, a <-> make_interval(hours => 2147483647) FROM intervalknn ORDER BY a <-> make_interval(hours => 2147483647);
