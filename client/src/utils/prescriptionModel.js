// Pure helpers for planned values ("prescriptions") on template and plan items.
// Shape: { schema: 1, notes?, tags?, duration_seconds?, metrics?: Entry[], sets?: { metrics: Entry[], notes?, tags? }[] }
// where Entry = { metric_id, split_id, value }. The server re-validates everything.

export const PRESCRIPTION_SCHEMA_VERSION = 1;
export const MAX_PRESCRIPTION_SETS = 50;
export const MAX_PLANNED_DURATION_SECONDS = 24 * 60 * 60;

/**
 * @typedef {{ metric_id: string, split_id: string | null, value: number }} PrescriptionEntry
 * @typedef {{ metrics: PrescriptionEntry[], notes?: string | null, tags?: string[] }} PrescriptionSet
 * @typedef {{ schema: number, notes?: string | null, tags?: string[], duration_seconds?: number, metrics?: PrescriptionEntry[], sets?: PrescriptionSet[] }} Prescription
 */

export function getActiveMetricDefinitions(definition) {
    return (definition?.metric_definitions || []).filter((metric) => metric.is_active !== false);
}

export function getActiveSplitDefinitions(definition) {
    if (!definition?.has_splits) return [];
    return [...(definition?.split_definitions || [])].sort((left, right) => (left.order ?? 0) - (right.order ?? 0));
}

/** One column per metric, or per split × metric for split activities. */
export function getPrescriptionColumns(definition) {
    const metrics = getActiveMetricDefinitions(definition);
    const splits = getActiveSplitDefinitions(definition);
    if (splits.length === 0) {
        return metrics.map((metric) => ({ key: metric.id, metric, split: null }));
    }
    return splits.flatMap((split) => metrics.map((metric) => ({
        key: `${split.id}:${metric.id}`,
        metric,
        split,
    })));
}

export function getEntryValue(entries, metricId, splitId = null) {
    const entry = (entries || []).find((candidate) => (
        candidate.metric_id === metricId && (candidate.split_id ?? null) === (splitId ?? null)
    ));
    return entry ? entry.value : null;
}

export function setEntryValue(entries, metricId, splitId, value) {
    const remaining = (entries || []).filter((candidate) => !(
        candidate.metric_id === metricId && (candidate.split_id ?? null) === (splitId ?? null)
    ));
    if (value === '' || value == null || !Number.isFinite(Number(value))) return remaining;
    return [...remaining, { metric_id: metricId, split_id: splitId ?? null, value: Number(value) }];
}

function cleanNote(note) {
    const trimmed = typeof note === 'string' ? note.trim() : '';
    return trimmed || null;
}

// Planned tags are activity tag binding ids, applied to the instance or set when the session starts.
function cleanTags(tags) {
    return [...new Set((tags || []).filter((tagId) => typeof tagId === 'string' && tagId))];
}

/** `{ duration_seconds }` when a planned duration is a whole number of seconds the server accepts, else `{}`. */
function cleanDuration(prescription) {
    const seconds = Math.round(Number(prescription.duration_seconds));
    return seconds >= 1 && seconds <= MAX_PLANNED_DURATION_SECONDS ? { duration_seconds: seconds } : {};
}

/** Drop empty parts; return null when nothing is planned. */
export function normalizePrescription(prescription) {
    if (!prescription) return null;
    const notes = cleanNote(prescription.notes);
    const tags = cleanTags(prescription.tags);
    const sets = (prescription.sets || []).map((plannedSet) => {
        const setTags = cleanTags(plannedSet.tags);
        return {
            metrics: plannedSet.metrics || [],
            notes: cleanNote(plannedSet.notes),
            ...(setTags.length ? { tags: setTags } : {}),
        };
    });
    const metrics = prescription.metrics || [];
    const duration = cleanDuration(prescription);
    if (!notes && tags.length === 0 && !duration.duration_seconds && sets.length === 0 && metrics.length === 0) return null;
    return {
        schema: PRESCRIPTION_SCHEMA_VERSION,
        ...(notes ? { notes } : {}),
        ...(tags.length ? { tags } : {}),
        ...duration,
        ...(sets.length > 0 ? { sets } : {}),
        ...(sets.length === 0 && metrics.length > 0 ? { metrics } : {}),
    };
}

export function withPrescriptionNotes(prescription, notes) {
    return normalizePrescription({ ...(prescription || {}), notes });
}

export function withPrescriptionTags(prescription, tags) {
    return normalizePrescription({ ...(prescription || {}), tags });
}

/** How long the activity should take, in seconds; null clears it. */
export function withPlannedDuration(prescription, seconds) {
    return normalizePrescription({ ...(prescription || {}), duration_seconds: seconds });
}

export function withSetTags(prescription, setIndex, tags) {
    const sets = [...(prescription?.sets || [])];
    sets[setIndex] = { ...(sets[setIndex] || { metrics: [] }), tags };
    return normalizePrescription({ ...(prescription || {}), sets });
}

export function withSetValue(prescription, setIndex, metricId, splitId, value) {
    const sets = [...(prescription?.sets || [])];
    const current = sets[setIndex] || { metrics: [] };
    sets[setIndex] = { ...current, metrics: setEntryValue(current.metrics, metricId, splitId, value) };
    return normalizePrescription({ ...(prescription || {}), sets });
}

export function withSetNotes(prescription, setIndex, notes) {
    const sets = [...(prescription?.sets || [])];
    sets[setIndex] = { ...(sets[setIndex] || { metrics: [] }), notes };
    return normalizePrescription({ ...(prescription || {}), sets });
}

export function withFlatValue(prescription, metricId, splitId, value) {
    return normalizePrescription({
        ...(prescription || {}),
        metrics: setEntryValue(prescription?.metrics, metricId, splitId, value),
    });
}

/** Append a set that repeats the last planned set's values, the usual next step when programming. */
export function withAddedSet(prescription) {
    const sets = [...(prescription?.sets || [])];
    if (sets.length >= MAX_PRESCRIPTION_SETS) return prescription;
    const last = sets[sets.length - 1];
    sets.push({ metrics: last ? last.metrics.map((entry) => ({ ...entry })) : [], notes: null });
    return normalizePrescription({ ...(prescription || {}), sets });
}

export function withRemovedSet(prescription, setIndex) {
    const sets = (prescription?.sets || []).filter((_, index) => index !== setIndex);
    return normalizePrescription({ ...(prescription || {}), sets });
}

export function countPlannedValues(prescription) {
    if (!prescription) return 0;
    if (prescription.sets) return prescription.sets.length;
    return (prescription.metrics || []).length;
}

/** Short summary for collapsed rows, e.g. "3 sets · 30m", "4 rounds" or "2 values · notes". */
export function summarizePrescription(prescription) {
    if (!prescription) return '';
    const parts = [];
    if (prescription.rounds?.length) {
        parts.push(`${prescription.rounds.length} round${prescription.rounds.length === 1 ? '' : 's'}`);
    } else if (prescription.sets?.length) {
        parts.push(`${prescription.sets.length} set${prescription.sets.length === 1 ? '' : 's'}`);
    } else if (prescription.metrics?.length) {
        parts.push(`${prescription.metrics.length} value${prescription.metrics.length === 1 ? '' : 's'}`);
    }
    if (prescription.duration_seconds) parts.push(formatPlannedDuration(prescription.duration_seconds));
    if (
        prescription.notes
        || prescription.sets?.some((plannedSet) => plannedSet.notes)
        || prescription.rounds?.some((plannedRound) => plannedRound.notes)
    ) parts.push('notes');
    if (
        prescription.tags?.length
        || prescription.sets?.some((plannedSet) => plannedSet.tags?.length)
        || prescription.rounds?.some((plannedRound) => (
            plannedRound.tags?.length || plannedRound.slots?.some((slot) => slot.tags?.length)
        ))
    ) parts.push('tags');
    return parts.join(' · ');
}

// Circuit plans: { schema: 1, notes?, tags?, duration_seconds?, rounds: [{ notes?, tags?, slots: [{ slot_id, metrics: Entry[], tags? }] }] }.
// A round with no values still counts: it plans how many rounds the session starts with.
// Tags (catalog tag ids) apply to the run, a round, or one member of a round when the session starts.

export const MAX_CIRCUIT_PLAN_ROUNDS = 100;

/** A circuit's slots with the activity definition each one records. */
export function getCircuitPlanSlots(circuit, activityById = new Map()) {
    return [...(circuit?.slots || [])]
        .sort((left, right) => (left.sort_order ?? 0) - (right.sort_order ?? 0))
        .map((slot) => ({
            id: slot.id,
            activity_definition_id: slot.activity_definition_id,
            definition: activityById.get(slot.activity_definition_id) || slot.activity || null,
        }))
        .filter((slot) => slot.definition);
}

export function normalizeCircuitPrescription(prescription) {
    if (!prescription) return null;
    const notes = cleanNote(prescription.notes);
    const tags = cleanTags(prescription.tags);
    const rounds = (prescription.rounds || []).map((plannedRound) => {
        const roundTags = cleanTags(plannedRound.tags);
        const slots = (plannedRound.slots || []).flatMap((slot) => {
            const slotTags = cleanTags(slot.tags);
            const metrics = slot.metrics || [];
            if (!metrics.length && !slotTags.length) return [];
            return [{ slot_id: slot.slot_id, metrics, ...(slotTags.length ? { tags: slotTags } : {}) }];
        });
        return {
            slots,
            notes: cleanNote(plannedRound.notes),
            ...(roundTags.length ? { tags: roundTags } : {}),
        };
    });
    const duration = cleanDuration(prescription);
    if (!notes && !tags.length && !duration.duration_seconds && rounds.length === 0) return null;
    return {
        schema: PRESCRIPTION_SCHEMA_VERSION,
        ...(notes ? { notes } : {}),
        ...(tags.length ? { tags } : {}),
        ...duration,
        ...(rounds.length ? { rounds } : {}),
    };
}

export function getCircuitRoundEntries(prescription, roundIndex, slotId) {
    return prescription?.rounds?.[roundIndex]?.slots?.find((slot) => slot.slot_id === slotId)?.metrics || [];
}

export function withCircuitRoundValue(prescription, roundIndex, slotId, metricId, splitId, value) {
    const rounds = [...(prescription?.rounds || [])];
    const current = rounds[roundIndex] || { slots: [] };
    const slots = [...(current.slots || [])];
    const slotIndex = slots.findIndex((slot) => slot.slot_id === slotId);
    const existing = slotIndex >= 0 ? slots[slotIndex] : { slot_id: slotId, metrics: [] };
    const nextSlot = { ...existing, metrics: setEntryValue(existing.metrics, metricId, splitId, value) };
    if (slotIndex >= 0) slots[slotIndex] = nextSlot;
    else slots.push(nextSlot);
    rounds[roundIndex] = { ...current, slots };
    return normalizeCircuitPrescription({ ...(prescription || {}), rounds });
}

/** Append a round that repeats the last one's values, the usual next step when programming. */
export function withAddedRound(prescription) {
    const rounds = [...(prescription?.rounds || [])];
    if (rounds.length >= MAX_CIRCUIT_PLAN_ROUNDS) return prescription;
    const last = rounds[rounds.length - 1];
    rounds.push({
        // Values repeat; tags don't, as for an added set.
        slots: last ? last.slots.map((slot) => ({ slot_id: slot.slot_id, metrics: slot.metrics.map((entry) => ({ ...entry })) })) : [],
        notes: null,
    });
    return normalizeCircuitPrescription({ ...(prescription || {}), rounds });
}

export function withRemovedRound(prescription, roundIndex) {
    const rounds = (prescription?.rounds || []).filter((_, index) => index !== roundIndex);
    return normalizeCircuitPrescription({ ...(prescription || {}), rounds });
}

export function withRoundNotes(prescription, roundIndex, notes) {
    const rounds = [...(prescription?.rounds || [])];
    rounds[roundIndex] = { ...(rounds[roundIndex] || { slots: [] }), notes };
    return normalizeCircuitPrescription({ ...(prescription || {}), rounds });
}

export function withCircuitNotes(prescription, notes) {
    return normalizeCircuitPrescription({ ...(prescription || {}), notes });
}

export function withCircuitTags(prescription, tags) {
    return normalizeCircuitPrescription({ ...(prescription || {}), tags });
}

export function withCircuitDuration(prescription, seconds) {
    return normalizeCircuitPrescription({ ...(prescription || {}), duration_seconds: seconds });
}

/** A planned duration as it is typed ("30m", "1h30m", "45s"), or "" without one. */
export function formatPlannedDuration(seconds) {
    const total = Math.round(Number(seconds) || 0);
    if (total <= 0) return '';
    return [[Math.floor(total / 3600), 'h'], [Math.floor((total % 3600) / 60), 'm'], [total % 60, 's']]
        .filter(([amount]) => amount > 0)
        .map(([amount, unit]) => `${amount}${unit}`)
        .join('');
}

export function withRoundTags(prescription, roundIndex, tags) {
    const rounds = [...(prescription?.rounds || [])];
    rounds[roundIndex] = { ...(rounds[roundIndex] || { slots: [] }), tags };
    return normalizeCircuitPrescription({ ...(prescription || {}), rounds });
}

/** One round member's tags; `slotId` is the circuit definition's slot. */
export function withCircuitSlotTags(prescription, roundIndex, slotId, tags) {
    const rounds = [...(prescription?.rounds || [])];
    const current = rounds[roundIndex] || { slots: [] };
    const slots = [...(current.slots || [])];
    const slotIndex = slots.findIndex((slot) => slot.slot_id === slotId);
    const nextSlot = { ...(slotIndex >= 0 ? slots[slotIndex] : { slot_id: slotId, metrics: [] }), tags };
    if (slotIndex >= 0) slots[slotIndex] = nextSlot;
    else slots.push(nextSlot);
    rounds[roundIndex] = { ...current, slots };
    return normalizeCircuitPrescription({ ...(prescription || {}), rounds });
}

export function getCircuitRoundTags(prescription, roundIndex, slotId = null) {
    const plannedRound = prescription?.rounds?.[roundIndex];
    if (slotId == null) return plannedRound?.tags || [];
    return plannedRound?.slots?.find((slot) => slot.slot_id === slotId)?.tags || [];
}
