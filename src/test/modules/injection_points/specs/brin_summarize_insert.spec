# Test that BRIN range summarization does not lose concurrently inserted
# values.
#
# summarize_range() inserts a placeholder index tuple, scans the heap pages
# of the range, and then replaces the placeholder with the summary it has
# computed.  A concurrent insert into the range, between the scan and that
# update, adds its value to the placeholder tuple instead.  The summarizer
# must notice that the placeholder changed and union it with its own
# summary, so that the final index tuple covers the inserted value too.
#
# Exercise this for the opclasses whose "union" support functions differ.

setup
{
	CREATE EXTENSION injection_points;

	CREATE TABLE brin_summ_minmax (v int) WITH (autovacuum_enabled = off);
	INSERT INTO brin_summ_minmax SELECT generate_series(1, 100);
	CREATE INDEX brin_summ_minmax_idx ON brin_summ_minmax
		USING brin (v int4_minmax_ops) WITH (pages_per_range = 128);

	CREATE TABLE brin_summ_multi (v int) WITH (autovacuum_enabled = off);
	INSERT INTO brin_summ_multi SELECT generate_series(1, 100);
	CREATE INDEX brin_summ_multi_idx ON brin_summ_multi
		USING brin (v int4_minmax_multi_ops) WITH (pages_per_range = 128);

	CREATE TABLE brin_summ_bloom (v int) WITH (autovacuum_enabled = off);
	INSERT INTO brin_summ_bloom SELECT generate_series(1, 100);
	CREATE INDEX brin_summ_bloom_idx ON brin_summ_bloom
		USING brin (v int4_bloom_ops) WITH (pages_per_range = 128);
}
teardown
{
	DROP TABLE brin_summ_minmax, brin_summ_multi, brin_summ_bloom;
	DROP EXTENSION injection_points;
}

# The summarizing session stops after the heap scan, before it tries to
# replace the placeholder tuple.
session s1
setup	{
	SELECT injection_points_set_local();
	SELECT injection_points_attach('brin-summarize-after-scan', 'wait');
}
step s1_desumm_minmax	{ SELECT brin_desummarize_range('brin_summ_minmax_idx', 0); }
step s1_summ_minmax		{ SELECT brin_summarize_range('brin_summ_minmax_idx', 0); }
step s1_desumm_multi	{ SELECT brin_desummarize_range('brin_summ_multi_idx', 0); }
step s1_summ_multi		{ SELECT brin_summarize_range('brin_summ_multi_idx', 0); }
step s1_desumm_bloom	{ SELECT brin_desummarize_range('brin_summ_bloom_idx', 0); }
step s1_summ_bloom		{ SELECT brin_summarize_range('brin_summ_bloom_idx', 0); }

session s2
setup	{ SET enable_seqscan = off; }
step s2_wakeup	{
	SELECT injection_points_detach('brin-summarize-after-scan');
	SELECT injection_points_wakeup('brin-summarize-after-scan');
}
step s2_insert_minmax	{ INSERT INTO brin_summ_minmax VALUES (5000); }
step s2_insert_multi	{ INSERT INTO brin_summ_multi VALUES (5000); }
step s2_insert_bloom	{ INSERT INTO brin_summ_bloom VALUES (5000); }
step s2_check_minmax	{
	EXPLAIN (COSTS OFF) SELECT count(*) FROM brin_summ_minmax WHERE v = 5000;
	SELECT count(*) FROM brin_summ_minmax WHERE v = 5000;
}
step s2_check_multi	{
	EXPLAIN (COSTS OFF) SELECT count(*) FROM brin_summ_multi WHERE v = 5000;
	SELECT count(*) FROM brin_summ_multi WHERE v = 5000;
}
step s2_check_bloom	{
	EXPLAIN (COSTS OFF) SELECT count(*) FROM brin_summ_bloom WHERE v = 5000;
	SELECT count(*) FROM brin_summ_bloom WHERE v = 5000;
}

permutation
	s1_desumm_minmax
	s1_summ_minmax
	s2_insert_minmax
	s2_wakeup(s1_summ_minmax)
	s2_check_minmax

permutation
	s1_desumm_multi
	s1_summ_multi
	s2_insert_multi
	s2_wakeup(s1_summ_multi)
	s2_check_multi

permutation
	s1_desumm_bloom
	s1_summ_bloom
	s2_insert_bloom
	s2_wakeup(s1_summ_bloom)
	s2_check_bloom
