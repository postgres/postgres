/*
 * contrib/btree_gist/btree_interval.c
 */
#include "postgres.h"

#include "btree_gist.h"
#include "btree_utils_num.h"
#include "common/int.h"
#include "common/int128.h"
#include "utils/fmgrprotos.h"
#include "utils/rel.h"
#include "utils/sortsupport.h"
#include "utils/timestamp.h"

typedef struct
{
	Interval	lower,
				upper;
} intvKEY;

/* GiST support functions */
PG_FUNCTION_INFO_V1(gbt_intv_compress);
PG_FUNCTION_INFO_V1(gbt_intv_fetch);
PG_FUNCTION_INFO_V1(gbt_intv_decompress);
PG_FUNCTION_INFO_V1(gbt_intv_union);
PG_FUNCTION_INFO_V1(gbt_intv_picksplit);
PG_FUNCTION_INFO_V1(gbt_intv_consistent);
PG_FUNCTION_INFO_V1(gbt_intv_distance);
PG_FUNCTION_INFO_V1(gbt_intv_penalty);
PG_FUNCTION_INFO_V1(gbt_intv_same);
PG_FUNCTION_INFO_V1(gbt_intv_sortsupport);


static bool
gbt_intvgt(const void *a, const void *b, FmgrInfo *flinfo)
{
	return DatumGetBool(DirectFunctionCall2(interval_gt, IntervalPGetDatum(a), IntervalPGetDatum(b)));
}

static bool
gbt_intvge(const void *a, const void *b, FmgrInfo *flinfo)
{
	return DatumGetBool(DirectFunctionCall2(interval_ge, IntervalPGetDatum(a), IntervalPGetDatum(b)));
}

static bool
gbt_intveq(const void *a, const void *b, FmgrInfo *flinfo)
{
	return DatumGetBool(DirectFunctionCall2(interval_eq, IntervalPGetDatum(a), IntervalPGetDatum(b)));
}

static bool
gbt_intvle(const void *a, const void *b, FmgrInfo *flinfo)
{
	return DatumGetBool(DirectFunctionCall2(interval_le, IntervalPGetDatum(a), IntervalPGetDatum(b)));
}

static bool
gbt_intvlt(const void *a, const void *b, FmgrInfo *flinfo)
{
	return DatumGetBool(DirectFunctionCall2(interval_lt, IntervalPGetDatum(a), IntervalPGetDatum(b)));
}

static int
gbt_intvkey_cmp(const void *a, const void *b, FmgrInfo *flinfo)
{
	intvKEY    *ia = (intvKEY *) (((const Nsrt *) a)->t);
	intvKEY    *ib = (intvKEY *) (((const Nsrt *) b)->t);
	int			res;

	res = DatumGetInt32(DirectFunctionCall2(interval_cmp, IntervalPGetDatum(&ia->lower), IntervalPGetDatum(&ib->lower)));
	if (res == 0)
		return DatumGetInt32(DirectFunctionCall2(interval_cmp, IntervalPGetDatum(&ia->upper), IntervalPGetDatum(&ib->upper)));

	return res;
}


static double
intr2num(const Interval *i)
{
	if (INTERVAL_IS_NOEND(i))
		return get_float8_infinity();
	else if (INTERVAL_IS_NOBEGIN(i))
		return -get_float8_infinity();
	else
		return INTERVAL_TO_SEC(i);
}

static float8
gbt_intv_dist(const void *a, const void *b, FmgrInfo *flinfo)
{
	double		da = intr2num((const Interval *) a);
	double		db = intr2num((const Interval *) b);

	/* Inf - Inf would yield NaN, but we want to return zero instead */
	if (da == db)
		return 0.0;
	else
		return fabs(da - db);
}

/*
 * INTERVALSIZE should be the actual size-on-disk of an Interval, as shown
 * in pg_type.  This might be less than sizeof(Interval) if the compiler
 * insists on adding alignment padding at the end of the struct.  (Note:
 * this concern is obsolete with the current definition of Interval, but
 * was real before a separate "day" field was added to it.)
 */
#define INTERVALSIZE 16

static const gbtree_ninfo tinfo =
{
	gbt_t_intv,
	sizeof(Interval),
	32,							/* sizeof(gbtreekey32) */
	gbt_intvgt,
	gbt_intvge,
	gbt_intveq,
	gbt_intvle,
	gbt_intvlt,
	gbt_intvkey_cmp,
	gbt_intv_dist
};


Interval *
abs_interval(Interval *a)
{
	static const Interval zero = {0, 0, 0};

	if (DatumGetBool(DirectFunctionCall2(interval_lt,
										 IntervalPGetDatum(a),
										 IntervalPGetDatum(&zero))))
		a = DatumGetIntervalP(DirectFunctionCall1(interval_um,
												  IntervalPGetDatum(a)));

	return a;
}

PG_FUNCTION_INFO_V1(interval_dist);
Datum
interval_dist(PG_FUNCTION_ARGS)
{
	Interval   *a = PG_GETARG_INTERVAL_P(0);
	Interval   *b = PG_GETARG_INTERVAL_P(1);
	Interval   *result = palloc_object(Interval);

	/*
	 * Treat same-sign infinities as equal, as ts_dist does, while any other
	 * case involving an infinite input yields interval +Infinity.
	 */
	if (INTERVAL_NOT_FINITE(a) || INTERVAL_NOT_FINITE(b))
	{
		if ((INTERVAL_IS_NOBEGIN(a) && INTERVAL_IS_NOBEGIN(b)) ||
			(INTERVAL_IS_NOEND(a) && INTERVAL_IS_NOEND(b)))
		{
			result->month = 0;
			result->day = 0;
			result->time = 0;
		}
		else
			INTERVAL_NOEND(result);
		PG_RETURN_INTERVAL_P(result);
	}

	/*
	 * Instead of applying abs_interval(), we arrange to subtract the smaller
	 * input from the larger one.  Otherwise we'd need a non-overflowing
	 * version of abs_interval().
	 */
	if (DatumGetBool(DirectFunctionCall2(interval_lt,
										 IntervalPGetDatum(a),
										 IntervalPGetDatum(b))))
	{
		Interval   *tmp = a;

		a = b;
		b = tmp;
	}

	/*
	 * Do what interval_mi() would do, unless that results in a field
	 * overflow.  We must not throw an out-of-range error here.
	 */
	if (pg_sub_s32_overflow(a->month, b->month, &result->month) ||
		pg_sub_s32_overflow(a->day, b->day, &result->day) ||
		pg_sub_s64_overflow(a->time, b->time, &result->time) ||
		INTERVAL_NOT_FINITE(result))
	{
		/*
		 * A field overflowed, but we may be able to represent the difference
		 * in an alternate fashion.  Compute the difference in the linear form
		 * that interval comparison uses (a month is 30 days, a day is 24
		 * hours).  Then try to convert back to some valid interval
		 * representation.  Return +Infinity only if there is no valid
		 * equivalent interval.
		 */
		INT128		span = int64_to_int128(a->time);
		int32		usecs;
		int32		secs;
		int32		days;
		int64		months;

		int128_add_int64_mul_int64(&span,
								   a->month * INT64CONST(30) + a->day,
								   USECS_PER_DAY);
		int128_sub_int64(&span, b->time);
		int128_sub_int64_mul_int64(&span,
								   b->month * INT64CONST(30) + b->day,
								   USECS_PER_DAY);
		/* span cannot be negative now, since we forced a >= b */
		int128_div_mod_int32(&span, USECS_PER_SEC, &usecs);
		int128_div_mod_int32(&span, SECS_PER_DAY, &secs);
		int128_div_mod_int32(&span, DAYS_PER_MONTH, &days);

		/*
		 * span is now in months, and could be large, but days, secs, and
		 * usecs are all bounded to typical ranges.  Fill the month field
		 * first and let any excess spill into the day and then the time
		 * field, so that we return +Infinity only for a span beyond every
		 * finite interval.
		 */
		months = int128_to_int64(span);
		if (months <= PG_INT32_MAX)
		{
			result->month = (int32) months;
			result->day = days;
			result->time = secs * USECS_PER_SEC + usecs;
		}
		else
		{
			int64		xdays;
			int64		xtime;

			result->month = PG_INT32_MAX;
			xdays = (months - PG_INT32_MAX) * DAYS_PER_MONTH + days;
			if (xdays <= PG_INT32_MAX)
			{
				result->day = (int32) xdays;
				result->time = secs * USECS_PER_SEC + usecs;
			}
			else if (pg_mul_s64_overflow(xdays - PG_INT32_MAX, USECS_PER_DAY,
										 &xtime) ||
					 pg_add_s64_overflow(xtime, secs * USECS_PER_SEC + usecs,
										 &xtime))
			{
				/* The difference can't fit, must report +Infinity */
				INTERVAL_NOEND(result);
			}
			else
			{
				/*
				 * In the edge case where xtime comes out as exactly
				 * PG_INT64_MAX, we'll be setting result to +Infinity here,
				 * but that's fine.  There are no larger finite intervals.
				 */
				result->day = PG_INT32_MAX;
				result->time = xtime;
			}
		}
	}

	PG_RETURN_INTERVAL_P(result);
}


/**************************************************
 * GiST support functions
 **************************************************/

Datum
gbt_intv_compress(PG_FUNCTION_ARGS)
{
	GISTENTRY  *entry = (GISTENTRY *) PG_GETARG_POINTER(0);
	GISTENTRY  *retval = entry;

	if (entry->leafkey || INTERVALSIZE != sizeof(Interval))
	{
		char	   *r = (char *) palloc(2 * INTERVALSIZE);

		retval = palloc_object(GISTENTRY);

		if (entry->leafkey)
		{
			Interval   *key = DatumGetIntervalP(entry->key);

			memcpy(r, key, INTERVALSIZE);
			memcpy(r + INTERVALSIZE, key, INTERVALSIZE);
		}
		else
		{
			intvKEY    *key = (intvKEY *) DatumGetPointer(entry->key);

			memcpy(r, &key->lower, INTERVALSIZE);
			memcpy(r + INTERVALSIZE, &key->upper, INTERVALSIZE);
		}
		gistentryinit(*retval, PointerGetDatum(r),
					  entry->rel, entry->page,
					  entry->offset, false);
	}

	PG_RETURN_POINTER(retval);
}

Datum
gbt_intv_fetch(PG_FUNCTION_ARGS)
{
	GISTENTRY  *entry = (GISTENTRY *) PG_GETARG_POINTER(0);

	PG_RETURN_POINTER(gbt_num_fetch(entry, &tinfo));
}

Datum
gbt_intv_decompress(PG_FUNCTION_ARGS)
{
	GISTENTRY  *entry = (GISTENTRY *) PG_GETARG_POINTER(0);
	GISTENTRY  *retval = entry;

	if (INTERVALSIZE != sizeof(Interval))
	{
		intvKEY    *r = palloc_object(intvKEY);
		char	   *key = DatumGetPointer(entry->key);

		retval = palloc_object(GISTENTRY);
		memcpy(&r->lower, key, INTERVALSIZE);
		memcpy(&r->upper, key + INTERVALSIZE, INTERVALSIZE);

		gistentryinit(*retval, PointerGetDatum(r),
					  entry->rel, entry->page,
					  entry->offset, false);
	}
	PG_RETURN_POINTER(retval);
}


Datum
gbt_intv_consistent(PG_FUNCTION_ARGS)
{
	GISTENTRY  *entry = (GISTENTRY *) PG_GETARG_POINTER(0);
	Interval   *query = PG_GETARG_INTERVAL_P(1);
	StrategyNumber strategy = (StrategyNumber) PG_GETARG_UINT16(2);
#ifdef NOT_USED
	Oid			subtype = PG_GETARG_OID(3);
#endif
	bool	   *recheck = (bool *) PG_GETARG_POINTER(4);
	intvKEY    *kkk = (intvKEY *) DatumGetPointer(entry->key);
	GBT_NUMKEY_R key;

	/* All cases served by this function are exact */
	*recheck = false;

	key.lower = (GBT_NUMKEY *) &kkk->lower;
	key.upper = (GBT_NUMKEY *) &kkk->upper;

	PG_RETURN_BOOL(gbt_num_consistent(&key, query, &strategy,
									  GIST_LEAF(entry), &tinfo, fcinfo->flinfo));
}


Datum
gbt_intv_distance(PG_FUNCTION_ARGS)
{
	GISTENTRY  *entry = (GISTENTRY *) PG_GETARG_POINTER(0);
	Interval   *query = PG_GETARG_INTERVAL_P(1);
#ifdef NOT_USED
	Oid			subtype = PG_GETARG_OID(3);
#endif
	intvKEY    *kkk = (intvKEY *) DatumGetPointer(entry->key);
	GBT_NUMKEY_R key;

	key.lower = (GBT_NUMKEY *) &kkk->lower;
	key.upper = (GBT_NUMKEY *) &kkk->upper;

	PG_RETURN_FLOAT8(gbt_num_distance(&key, query, GIST_LEAF(entry),
									  &tinfo, fcinfo->flinfo));
}


Datum
gbt_intv_union(PG_FUNCTION_ARGS)
{
	GistEntryVector *entryvec = (GistEntryVector *) PG_GETARG_POINTER(0);
	void	   *out = palloc(sizeof(intvKEY));

	*(int *) PG_GETARG_POINTER(1) = sizeof(intvKEY);
	PG_RETURN_POINTER(gbt_num_union(out, entryvec, &tinfo, fcinfo->flinfo));
}


Datum
gbt_intv_penalty(PG_FUNCTION_ARGS)
{
	intvKEY    *origentry = (intvKEY *) DatumGetPointer(((GISTENTRY *) PG_GETARG_POINTER(0))->key);
	intvKEY    *newentry = (intvKEY *) DatumGetPointer(((GISTENTRY *) PG_GETARG_POINTER(1))->key);
	float	   *result = (float *) PG_GETARG_POINTER(2);
	double		iorg[2],
				inew[2];

	iorg[0] = intr2num(&origentry->lower);
	iorg[1] = intr2num(&origentry->upper);
	inew[0] = intr2num(&newentry->lower);
	inew[1] = intr2num(&newentry->upper);

	float_penalty_num(result, iorg[0], iorg[1], inew[0], inew[1]);

	PG_RETURN_POINTER(result);
}

Datum
gbt_intv_picksplit(PG_FUNCTION_ARGS)
{
	PG_RETURN_POINTER(gbt_num_picksplit((GistEntryVector *) PG_GETARG_POINTER(0),
										(GIST_SPLITVEC *) PG_GETARG_POINTER(1),
										&tinfo, fcinfo->flinfo));
}

Datum
gbt_intv_same(PG_FUNCTION_ARGS)
{
	intvKEY    *b1 = (intvKEY *) PG_GETARG_POINTER(0);
	intvKEY    *b2 = (intvKEY *) PG_GETARG_POINTER(1);
	bool	   *result = (bool *) PG_GETARG_POINTER(2);

	*result = gbt_num_same((void *) b1, (void *) b2, &tinfo, fcinfo->flinfo);
	PG_RETURN_POINTER(result);
}

static int
gbt_intv_ssup_cmp(Datum x, Datum y, SortSupport ssup)
{
	intvKEY    *arg1 = (intvKEY *) DatumGetPointer(x);
	intvKEY    *arg2 = (intvKEY *) DatumGetPointer(y);

	/* for leaf items we expect lower == upper, so only compare lower */
	return DatumGetInt32(DirectFunctionCall2(interval_cmp,
											 IntervalPGetDatum(&arg1->lower),
											 IntervalPGetDatum(&arg2->lower)));
}

Datum
gbt_intv_sortsupport(PG_FUNCTION_ARGS)
{
	SortSupport ssup = (SortSupport) PG_GETARG_POINTER(0);

	ssup->comparator = gbt_intv_ssup_cmp;
	ssup->ssup_extra = NULL;

	PG_RETURN_VOID();
}
