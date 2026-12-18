/*-------------------------------------------------------------------------
 *
 * tableam_indexscan.h
 *	  Helpers for table AM index scan callbacks.
 *
 * Table AMs can use these functions to implement xs_getnext_slot callbacks.
 * See access/tableam.h.
 *
 * Portions Copyright (c) 1996-2026, PostgreSQL Global Development Group
 * Portions Copyright (c) 1994, Regents of the University of California
 *
 * src/include/access/tableam_indexscan.h
 *
 *-------------------------------------------------------------------------
 */
#ifndef TABLEAM_INDEXSCAN_H
#define TABLEAM_INDEXSCAN_H

#include "access/amapi.h"
#include "access/genam.h"
#include "access/relscan.h"
#include "executor/tuptable.h"
#include "pgstat.h"
#include "utils/rel.h"

extern void tableam_index_batchscan_reset_slow(IndexScanDesc scan);
extern void tableam_index_batchscan_end(IndexScanDesc scan);
extern void tableam_index_batchscan_markpos(IndexScanDesc scan);
extern void tableam_index_batchscan_restrpos(IndexScanDesc scan);
extern void tableam_index_batchscan_dirchange(IndexScanDesc scan);
extern void tableam_index_scanpos_killitem(IndexScanDesc scan);
extern void tableam_index_batch_release(IndexScanDesc scan, IndexScanBatch batch);
extern pg_attribute_cold void tableam_index_fill_ios_names(IndexScanDesc scan,
														   TupleTableSlot *slot);


/*
 * Fetch the next matching TID for the scan (or the first) through the
 * amgettuple interface.
 *
 * Returns true when a TID was found (the index AM will have saved it in
 * scan->xs_heaptid), or false when we're out of index entries.
 */
static inline bool
tableam_index_getnext_tid(IndexScanDesc scan, ScanDirection direction)
{
	bool		found;

	found = scan->indexRelation->rd_indam->amgettuple(scan, direction);

	/* Reset kill flag immediately for safety */
	scan->kill_prior_tuple = false;
	scan->xs_heap_continue = false;

	/* If we're out of index entries, we're done */
	if (!found)
		return false;

	Assert(ItemPointerIsValid(&scan->xs_heaptid));

	pgstat_count_index_tuples(scan->indexRelation, 1);

	return true;
}

/*
 * Fill an index-only scan's result slot from the data the index AM returned.
 *
 * The data is provided in either HeapTuple (xs_hitup) or IndexTuple (xs_itup)
 * format.  An index AM may fill both, in which case the heap format is used,
 * since it's a bit cheaper to fill a slot from.
 *
 * Called by table AMs from their xs_getnext_slot callbacks.
 */
static inline void
tableam_index_fill_ios_slot(IndexScanDesc scan, TupleTableSlot *slot)
{
	ExecClearTuple(slot);

	/*
	 * We must deform the tuple using the tupdesc the index AM formed it with
	 * (xs_hitupdesc or xs_itupdesc), not the slot's tupdesc.  The datums
	 * returned by the index AM must be binary compatible, but the descriptors
	 * may align each column differently in certain rare cases. (Actually,
	 * btree's "name" opclass stores cstring tuples that _aren't_ even binary
	 * compatible, in the strictest sense.  tableam_index_fill_ios_names
	 * handles that.)
	 */
	if (scan->xs_hitup)
	{
		Assert(slot->tts_tupleDescriptor->natts == scan->xs_hitupdesc->natts);

		heap_deform_tuple(scan->xs_hitup, scan->xs_hitupdesc,
						  slot->tts_values, slot->tts_isnull);
	}
	else if (scan->xs_itup)
	{
		Assert(slot->tts_tupleDescriptor->natts == scan->xs_itupdesc->natts);

		index_deform_tuple(scan->xs_itup, scan->xs_itupdesc,
						   slot->tts_values, slot->tts_isnull);

		/*
		 * Copy all name columns stored as cstrings back into NAMEDATALEN
		 * bytes of xs_name_cstring_buf.  We mark this branch as unlikely as
		 * generally "name" is used only for the system catalogs and this
		 * would have to be a user query running on those or some other user
		 * table with an index on a name column.
		 */
		if (unlikely(scan->xs_name_cstring_attnums != NULL))
			tableam_index_fill_ios_names(scan, slot);
	}
	else
		elog(ERROR, "no data returned for index-only scan");

	ExecStoreVirtualTuple(slot);
}

/* ----------------------------------------------------------------------------
 * Elementary batch ring buffer operations
 * ----------------------------------------------------------------------------
 */

StaticAssertDecl(INDEX_SCAN_MAX_BATCHES <= PG_INT8_MAX + 1,
				 "tableam_index_batch_loaded relies on int8 ring buffer arithmetic");
StaticAssertDecl((INDEX_SCAN_MAX_BATCHES & (INDEX_SCAN_MAX_BATCHES - 1)) == 0,
				 "INDEX_SCAN_MAX_BATCHES must be a power of 2");

/*
 * Sets up the batch ring buffer structure for use by an index scan.
 *
 * Called by index_beginscan_internal during amgetbatch scans, just before it
 * calls the table AM's index_scan_begin callback.
 */
static inline void
tableam_index_batch_init_ringbuf(IndexScanDesc scan)
{
	Assert(scan->indexRelation->rd_indam->amgetbatch != NULL);

	scan->batchringbuf.scanPos.valid = false;
	scan->batchringbuf.markPos.valid = false;

	scan->batchringbuf.markBatch = NULL;
	scan->batchringbuf.headBatch = 0;
	scan->batchringbuf.nextBatch = 0;

	scan->usebatchring = true;
}

/*
 * How many batches are currently loaded in the ring buffer?
 */
static inline uint8
tableam_index_batch_count(IndexScanDesc scan)
{
	return (uint8) (scan->batchringbuf.nextBatch -
					scan->batchringbuf.headBatch);
}

/*
 * Have we loaded the maximum number of batches?
 */
static inline bool
tableam_index_batch_full(IndexScanDesc scan)
{
	return tableam_index_batch_count(scan) == INDEX_SCAN_MAX_BATCHES;
}

/*
 * Do we already have a batch loaded at 'idx' offset in scan's ring buffer?
 *
 * NOTE: a stale batch idx can alias a currently-loaded range due to
 * wraparound, producing a false positive.  False negatives are not possible.
 */
static inline bool
tableam_index_batch_loaded(IndexScanDesc scan, uint8 idx)
{
	return (int8) (idx - scan->batchringbuf.headBatch) >= 0 &&
		(int8) (idx - scan->batchringbuf.nextBatch) < 0;
}

/*
 * Return batch for the provided index.
 */
static inline IndexScanBatch
tableam_index_batch(IndexScanDesc scan, uint8 idx)
{
	IndexScanBatch batch;

	Assert(tableam_index_batch_loaded(scan, idx));

	batch = scan->batchbuf[idx & (INDEX_SCAN_MAX_BATCHES - 1)];

	pg_assume(batch != NULL);
	Assert(batch->firstItem >= 0 && batch->firstItem <= batch->lastItem);

	return batch;
}

/*
 * Append given batch to scan's batch ring buffer.
 */
static inline void
tableam_index_batch_append(IndexScanDesc scan, IndexScanBatch batch)
{
	BatchRingBuffer *ringbuf = &scan->batchringbuf;
	uint8		nextBatch = ringbuf->nextBatch;

	Assert(!tableam_index_batch_full(scan));
	Assert(batch->firstItem >= 0 && batch->firstItem <= batch->lastItem);

	scan->batchbuf[nextBatch & (INDEX_SCAN_MAX_BATCHES - 1)] = batch;
	ringbuf->nextBatch++;
}

/*
 * Drop the batch's TID recycling interlock via amunguardbatch
 *
 * Called by the table AM when it's safe to drop whatever interlock the index
 * AM holds to prevent unsafe concurrent TID recycling by VACUUM (typically a
 * buffer pin on the batch's index page in batch's opaque area).
 */
static inline void
tableam_index_batch_unguard(IndexScanDesc scan, IndexScanBatch batch)
{
	/* Should be called exactly once iff !batchImmediateUnguard */
	Assert(!scan->batchImmediateUnguard);
	Assert(batch->isGuarded);

	scan->indexRelation->rd_indam->amunguardbatch(scan, batch);

	batch->isGuarded = false;
}

/*
 * Reset ring buffer and related positional state used during an amgetbatch
 * index scan.
 *
 * Table AMs call here when rescanning.  Batches that are still loaded get
 * released (and cached for reuse during the next rescan), as does the scan's
 * markBatch.
 *
 * Every scan begins with an index_rescan call, made before any batch is
 * loaded.  There is nothing to reset then, so we handle that case inline to
 * avoid a function call.
 */
static inline void
tableam_index_batchscan_reset(IndexScanDesc scan)
{
	if (tableam_index_batch_count(scan) == 0)
	{
		/* No batch loaded since the last reset (or since the scan began) */
		Assert(!scan->batchringbuf.scanPos.valid);
		Assert(!scan->batchringbuf.markPos.valid);
		Assert(scan->batchringbuf.markBatch == NULL);
		Assert(scan->batchringbuf.headBatch == 0);

		return;
	}

	tableam_index_batchscan_reset_slow(scan);
}

/* ----------------------------------------------------------------------------
 * Elementary batch position operations
 * ----------------------------------------------------------------------------
 */

/*
 * Advance position to its next item in the batch.
 *
 * Advance to the next item within the provided batch (or to the previous item,
 * when scanning backwards).
 *
 * Returns true if the position could be advanced.  Returns false when there
 * are no more items from the batch remaining in the given scan direction.
 */
static inline bool
tableam_index_pos_advance(ScanDirection direction,
						  IndexScanBatch batch, BatchRingItemPos *pos)
{
	/*
	 * On entry, pos->item must be valid, and must actually point to a valid
	 * item for this batch.  There is exactly one exception: pos->item may
	 * initially sit one step outside the batch when caller just flipped its
	 * scan direction.  pos->item will point to a valid item once we return
	 * (we _must_ return true when passed a just-stepped-off-batch position).
	 *
	 * This precondition ensures that callers actually step to the next batch
	 * when indicated (or flip the scan direction instead, which can happen
	 * right after a cursor tries to step off the final batch in the given
	 * scan direction).  Table AMs must avoid ambiguous positional states.
	 */
	Assert(pos->valid);

	if (ScanDirectionIsForward(direction))
	{
		/* Precondition: valid-or-just-before-start item position */
		Assert(pos->item >= batch->firstItem - 1);
		Assert(pos->item <= batch->lastItem);

		if (++pos->item > batch->lastItem)
			return false;
	}
	else						/* ScanDirectionIsBackward */
	{
		/* Precondition: valid-or-just-past-end item position */
		Assert(pos->item >= batch->firstItem);
		Assert(pos->item <= batch->lastItem + 1);

		if (--pos->item < batch->firstItem)
			return false;
	}

	/* Advanced within batch */
	return true;
}

/*
 * Position pos at the start of newBatch (in the given scan direction).
 *
 * When we're called, pos should point to a batch that caller just finished
 * consuming from (or be invalid, when no batch has been loaded for caller's
 * scan yet).  When we return, pos will point to newBatch, the next batch from
 * the ring buffer.  We'll have also set pos's item offset to newBatch's
 * initial item in the given direction.
 */
static inline void
tableam_index_pos_startbatch(ScanDirection direction,
							 IndexScanBatch newBatch, BatchRingItemPos *pos)
{
	Assert(newBatch->dir == direction);
	Assert(newBatch->firstItem >= 0 && newBatch->firstItem <= newBatch->lastItem);

	/* Increment batch (might wrap), or initialize it to zero */
	if (pos->valid)
		pos->batch++;
	else
		pos->batch = 0;

	pos->valid = true;

	if (ScanDirectionIsForward(direction))
		pos->item = newBatch->firstItem;
	else
		pos->item = newBatch->lastItem;
}

/* ----------------------------------------------------------------------------
 * scanPos advancement functions
 * ----------------------------------------------------------------------------
 */

/*
 * Try to advance the scan's scanPos to the next matching item from the
 * scan's existing scanBatch, moving in the given scan direction.
 *
 * Sets *scanBatch to the ring buffer's existing scanBatch, or to NULL when no
 * batch has been loaded yet (the first call here for the entire scan).
 *
 * Returns true when scanPos was advanced, in which case the scan should
 * process the item that scanPos now points to.  Returns false when there are
 * no more matching items remaining in scanBatch (or when no scanBatch has
 * been loaded yet).  Caller responds to a false return by passing *scanBatch
 * to tableam_index_fetch_next_batch as its priorBatch argument, advancing the
 * scan to its next batch.
 */
static pg_always_inline bool
tableam_index_scanpos_advance(IndexScanDesc scan, ScanDirection direction,
							  IndexScanBatch *scanBatch, BatchRingItemPos *scanPos)
{
	BatchRingBuffer *batchringbuf = &scan->batchringbuf;

	if (!scanPos->valid)
	{
		/* First call here for the entire scan */
		Assert(tableam_index_batch_count(scan) == 0);

		*scanBatch = NULL;
		return false;
	}

	/*
	 * scanPos is valid, so scanBatch must already be loaded in batch ring
	 * buffer.  We rely on that here.
	 */
	pg_assume(batchringbuf->headBatch == scanPos->batch);

	*scanBatch = tableam_index_batch(scan, scanPos->batch);

	return tableam_index_pos_advance(direction, *scanBatch, scanPos);
}

/*
 * Fetch the next batch of matching items for the scan (or the first).
 *
 * Called when caller's current batch (passed to us as priorBatch) has no more
 * matching items in the given scan direction.  Caller passes a NULL
 * priorBatch on the first call here for the scan.
 *
 * Returns the next batch to be processed by caller in the given scan
 * direction, or NULL when there are no more matches in that direction.
 * Returned batch will have already been appended to the scan's ring buffer
 * (though not necessarily during this call).
 *
 * We don't free any batches here; that is a separate step performed by
 * tableam_index_scanpos_nextbatch.  Caller also needs to advance their
 * position to the start of the returned batch.
 */
static pg_always_inline IndexScanBatch
tableam_index_fetch_next_batch(IndexScanDesc scan, ScanDirection direction,
							   IndexScanBatch priorBatch, BatchRingItemPos *pos)
{
	IndexScanBatch batch = NULL;
	BatchRingBuffer *batchringbuf PG_USED_FOR_ASSERTS_ONLY = &scan->batchringbuf;

	Assert(scan->usebatchring);

	/* First call for the scan (no priorBatch) must be for scanPos */
	Assert(priorBatch || pos == &batchringbuf->scanPos);

	if (priorBatch)
	{
		/*
		 * There is nothing to do when priorBatch is already known to be the
		 * last batch in the given scan direction
		 */
		if (ScanDirectionIsForward(direction) ?
			priorBatch->knownEndForward :
			priorBatch->knownEndBackward)
			return NULL;

		if (unlikely(priorBatch->dir != direction))
		{
			/*
			 * We detected a change in scan direction across batches.
			 *
			 * Prepare scan's batchringbuf state for us to get the next batch
			 * for the opposite scan direction to the one used when priorBatch
			 * was returned by amgetbatch
			 */
			tableam_index_batchscan_dirchange(scan);

			/* priorBatch is now batchringbuf's only batch */
			Assert(pos->batch == batchringbuf->headBatch);
			Assert(tableam_index_batch_count(scan) == 1);
		}
		else if (tableam_index_batch_loaded(scan, pos->batch + 1))
		{
			/* Next batch already loaded for us */
			batch = tableam_index_batch(scan, pos->batch + 1);

			Assert(batch->dir == direction);
			return batch;
		}

		/*
		 * Assert priorBatch preconditions for calling amgetbatch.
		 *
		 * priorBatch had better be for the last valid batch currently in the
		 * ring buffer (batches must stay in scan order).  If it isn't then we
		 * should have already returned some existing loaded batch earlier.
		 */
		Assert(!tableam_index_batch_full(scan));
		Assert(tableam_index_batch_count(scan) > 0 &&
			   priorBatch->dir == direction &&
			   tableam_index_batch(scan, batchringbuf->nextBatch - 1) == priorBatch);
	}

	batch = scan->indexRelation->rd_indam->amgetbatch(scan, priorBatch,
													  direction);
	if (!batch)
	{
		if (priorBatch)
		{
			/*
			 * There are no further matches to be found in the caller's scan
			 * direction after priorBatch.  Remember that priorBatch is the
			 * last batch with matching items.
			 */
			if (ScanDirectionIsForward(direction))
				priorBatch->knownEndForward = true;
			else
				priorBatch->knownEndBackward = true;
		}

		return NULL;
	}

	/* We got the batch from the index AM */
	Assert(batch->dir == direction);

	/*
	 * priorBatch is the batch that pos points to, so pos is valid iff caller
	 * passed a priorBatch.  The amgetbatch call can't have changed that.
	 */
	pg_assume(pos->valid == (priorBatch != NULL));

	/* Append batch to the end of ring buffer/write it to buffer index */
	tableam_index_batch_append(scan, batch);

	/*
	 * Note: when this is the scan's first batch, no batch can precede it, so
	 * we could mark it as the last batch in the opposite scan direction here.
	 * We don't bother, since the index AM generally does that itself (and
	 * nothing breaks when the flag is left unset).
	 */
	return batch;
}

/*
 * Count the scanBatch items that scanPos returned since the last call here
 * (or since scanPos entered scanBatch) in the index's statistics.
 *
 * An item counts as an index entry returned by the scan once scanPos returns
 * it.  Items that scanPos never reaches don't count.  We count in bulk, from
 * how far scanPos moved, in order to keep the counter out of the hot
 * per-tuple code path.
 *
 * Called before scanPos moves to another batch or to a restored mark, and
 * before scanBatch is released.  When the scan changes direction in between
 * calls here, only the net movement of scanPos gets counted.
 */
static inline void
tableam_index_scanpos_count(IndexScanDesc scan)
{
	BatchRingBuffer *batchringbuf = &scan->batchringbuf;
	BatchRingItemPos *scanPos = &batchringbuf->scanPos;
	IndexScanBatch scanBatch;
	int			item,
				counted,
				nreturned;

	/* Nothing to count before scanPos is positioned on its first batch */
	if (!scanPos->valid)
		return;

	scanBatch = tableam_index_batch(scan, scanPos->batch);
	item = scanPos->item;
	counted = batchringbuf->countedItem;

	/*
	 * scanPos can be one step outside of scanBatch, in either direction.  No
	 * item was returned when scanPos took that step.
	 */
	if (likely(item >= counted))
		nreturned = Min(item, scanBatch->lastItem) -
			Min(counted, scanBatch->lastItem);
	else
		nreturned = Max(counted, scanBatch->firstItem) -
			Max(item, scanBatch->firstItem);

	pgstat_count_index_tuples(scan->indexRelation, nreturned);
	batchringbuf->countedItem = item;
}

/*
 * Position scanPos at the start of newScanBatch (in the given scan
 * direction), and remove the scan's old scanBatch from the ring buffer.
 *
 * Called after tableam_index_fetch_next_batch returns newScanBatch, the next
 * batch that scanPos will consume matching items from.  We release the
 * now-obsolescent old scanBatch (the ring buffer's head batch), freeing up
 * its ring buffer slot.  (When newScanBatch is the scan's first batch, there
 * is no old scanBatch for us to release.)
 */
static pg_always_inline void
tableam_index_scanpos_nextbatch(IndexScanDesc scan, ScanDirection direction,
								IndexScanBatch newScanBatch)
{
	BatchRingBuffer *batchringbuf = &scan->batchringbuf;
	BatchRingItemPos *scanPos = &batchringbuf->scanPos;
	bool		releaseOldHeadBatch = scanPos->valid;
	IndexScanBatch headBatch;

	/* Count the items that scanPos returned from old scanBatch (if any) */
	tableam_index_scanpos_count(scan);

	pg_assume(scanPos->valid == releaseOldHeadBatch);

	/* Position scanPos to the start of new scanBatch */
	tableam_index_pos_startbatch(direction, newScanBatch, scanPos);
	Assert(tableam_index_batch(scan, scanPos->batch) == newScanBatch);

	/* scanPos hasn't returned any of the items from new scanBatch yet */
	if (ScanDirectionIsForward(direction))
		batchringbuf->countedItem = newScanBatch->firstItem - 1;
	else
		batchringbuf->countedItem = newScanBatch->lastItem + 1;

	if (!releaseOldHeadBatch)
	{
		/* newScanBatch is the scan's first and only batch */
		Assert(batchringbuf->headBatch == scanPos->batch);
		return;
	}

	headBatch = tableam_index_batch(scan, batchringbuf->headBatch);

	Assert(headBatch != newScanBatch);
	Assert(batchringbuf->headBatch != scanPos->batch);

	/* free obsolescent head batch (unless it is scan's markBatch) */
	tableam_index_batch_release(scan, headBatch);

	/* Remove the batch from the ring buffer (even if it's markBatch) */
	batchringbuf->headBatch++;

	/* Postconditions for having freed up a ring buffer slot */
	Assert(!tableam_index_batch_full(scan));
	Assert(batchringbuf->headBatch == scanPos->batch);
}

#endif							/* TABLEAM_INDEXSCAN_H */
