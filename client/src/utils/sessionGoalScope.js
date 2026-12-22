import { getGoalNodeChildren, normalizeGoalNode } from './goalNodeModel';

export function mergeUniqueIds(existing = [], additions = []) {
    return Array.from(new Set([
        ...(Array.isArray(existing) ? existing : []),
        ...(Array.isArray(additions) ? additions : []),
    ].filter(Boolean).map((id) => String(id))));
}

/** A circuit run's activity instances: each slot's (activities with sets) and each round member's. */
function circuitRunInstanceIds(run) {
    if (!run) return [];
    return [
        ...(run.slots || []).map((slot) => slot?.activity_instance_id),
        ...(run.rounds || []).flatMap((round) => (round?.members || []).map((member) => member?.activity_instance_id)),
    ];
}

/**
 * The activity instances the session's sections show, circuit members included: a section lists a
 * circuit as one item, and its members live on the run.
 */
export function getCurrentSessionInstanceIds(localSessionData, circuitRuns = []) {
    if (!localSessionData || !Array.isArray(localSessionData.sections)) {
        return null;
    }
    const runById = new Map((Array.isArray(circuitRuns) ? circuitRuns : []).map((run) => [String(run?.id), run]));

    return new Set(
        localSessionData.sections
            .flatMap((section) => {
                if (Array.isArray(section?.items)) {
                    return section.items.flatMap((item) => {
                        if (item?.type === 'activity') return [item.activity_instance_id];
                        if (item?.type === 'circuit') return circuitRunInstanceIds(runById.get(String(item.circuit_run_id)));
                        return [];
                    });
                }
                return section?.activity_ids || [];
            })
            .filter(Boolean)
            .map((instanceId) => String(instanceId))
    );
}

/** The live instances the session's sections show (all live ones when sections aren't loaded). */
export function getCurrentSessionInstances({ activityInstances, localSessionData, circuitRuns }) {
    const currentSessionInstanceIds = getCurrentSessionInstanceIds(localSessionData, circuitRuns);
    return (Array.isArray(activityInstances) ? activityInstances : []).filter((instance) => (
        instance
        && !instance.deleted_at
        && (!currentSessionInstanceIds || currentSessionInstanceIds.has(String(instance.id)))
    ));
}

export function getCurrentSessionActivityDefIds({
    activityInstances,
    localSessionData,
    circuitRuns,
    sessionGoalsView,
}) {
    if (Array.isArray(activityInstances)) {
        return new Set(
            getCurrentSessionInstances({ activityInstances, localSessionData, circuitRuns })
                .map((instance) => instance.activity_definition_id || instance.activity_id)
                .filter(Boolean)
                .map((activityId) => String(activityId))
        );
    }

    return new Set(
        (sessionGoalsView?.session_activity_ids || [])
            .filter(Boolean)
            .map((activityId) => String(activityId))
    );
}

/** Every goal an instance counts toward: its definition's and group's, plus its own one-off links. */
export function instanceGoalIds(instance, activityGoalIdsByActivity = {}) {
    const definitionId = instance?.activity_definition_id || instance?.activity_id;
    return new Set(
        [...(activityGoalIdsByActivity[String(definitionId)] || []), ...(instance?.associated_goal_ids || [])]
            .map((goalId) => String(goalId)),
    );
}

/** Normalized goals by id, and each goal's parent, from a session goal tree. */
export function indexGoalTree(tree) {
    const nodeById = new Map();
    const parentById = new Map();
    const stack = tree ? [{ node: tree, parentId: null }] : [];
    while (stack.length > 0) {
        const { node, parentId } = stack.pop();
        const id = String(node.id);
        nodeById.set(id, normalizeGoalNode(node, { parentId }));
        if (parentId) parentById.set(id, String(parentId));
        getGoalNodeChildren(node).forEach((child) => stack.push({ node: child, parentId: node.id }));
    }
    return { nodeById, parentById };
}

/** Drops every goal with a descendant in the set, leaving the lowest goal on each branch. */
export function lowestGoalIdsPerBranch(goalIds, parentById) {
    const ids = new Set(goalIds);
    const ancestors = new Set();
    ids.forEach((goalId) => {
        const visited = new Set([goalId]);
        let current = parentById.get(goalId);
        while (current && !visited.has(current)) {
            visited.add(current);
            ancestors.add(current);
            current = parentById.get(current);
        }
    });
    return [...ids].filter((goalId) => !ancestors.has(goalId));
}
