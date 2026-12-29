// Where a circuit's tags show on the sessions page. The server puts a circuit's and a round's
// tags on their members too, so each tag shows once, at the level it was set.
// Checked with the iPhone's CircuitSummaryTags against tests/fixtures/circuit_summary_tags_cases.json.

const scopeTags = (tags) => (tags || []).map((tag) => ({ ...tag, id: tag.definition_id || tag.id }));

const without = (tags, ...shown) => {
    const ids = new Set(shown.flat().map((tag) => tag.id));
    return (tags || []).filter((tag) => !ids.has(tag.id));
};

/**
 * @param {Record<string, any>} circuit a serialized circuit run
 * @param {Map<string, Record<string, any>>} instancesById
 * @returns {{circuit: Array, rounds: Array<{tags: Array, members: Array<{activity: Array, set: Array}>}>}}
 *   Per member: its activity's own tags (once per activity instance) and its set's own tags.
 */
export function circuitSummaryTags(circuit, instancesById) {
    const slots = new Map((circuit?.slots || []).map((slot) => [slot.id, slot]));
    const circuitTags = scopeTags(circuit?.tags);
    const shownInstances = new Set();
    return {
        circuit: circuitTags,
        rounds: (circuit?.rounds || []).map((round) => {
            const roundTags = scopeTags(round.tags);
            return {
                tags: roundTags,
                members: (round.members || []).map((member) => {
                    const instance = instancesById.get(
                        member.activity_instance_id || slots.get(member.circuit_run_slot_id)?.activity_instance_id,
                    );
                    if (!instance) return { activity: [], set: [] };
                    const isFirst = !shownInstances.has(instance.id);
                    shownInstances.add(instance.id);
                    // A set-based activity spans every round, so one round's tags never cover it.
                    const activity = member.activity_set_id
                        ? without(instance.tags, circuitTags)
                        : without(instance.tags, circuitTags, roundTags);
                    const set = member.activity_set_id
                        ? instance.sets?.find((row) => row.id === member.activity_set_id)
                        : null;
                    return {
                        activity: isFirst ? activity : [],
                        set: without(set?.tags, instance.tags || [], circuitTags, roundTags),
                    };
                }),
            };
        }),
    };
}
