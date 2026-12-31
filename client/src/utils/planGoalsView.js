// A dated plan's goals in the shape of the server's session goals view
// (services/goal_tree_service.py `get_session_goals_view_payload`), so the session page's
// goals view model and hierarchy render a plan exactly as they render a session.
import { effectiveGoalIdsByActivity, goalRecordsFromTree } from './effectiveGoalActivities';

function goalId(node) {
    const id = node?.id ?? node?.attributes?.id;
    return id == null ? null : String(id);
}

function indexTree(root) {
    const parentById = new Map();
    const stack = root ? [root] : [];
    while (stack.length) {
        const node = stack.pop();
        const id = goalId(node);
        (node.children || []).forEach((child) => {
            parentById.set(goalId(child), id);
            stack.push(child);
        });
    }
    return parentById;
}

function pruneTree(node, visibleIds) {
    if (!node || !visibleIds.has(goalId(node))) return null;
    return {
        ...node,
        children: (node.children || [])
            .map((child) => pruneTree(child, visibleIds))
            .filter(Boolean),
    };
}

/** Activity definition ids a plan's sections use, circuits counting their member activities. */
export function planSectionActivityIds(sections, circuitById = new Map()) {
    const ids = new Set();
    (sections || []).forEach((section) => (section.items || []).forEach((item) => {
        if (item.type === 'circuit') {
            (circuitById.get(item.circuit_definition_id)?.slots || []).forEach((slot) => {
                if (slot.activity_definition_id) ids.add(String(slot.activity_definition_id));
            });
            return;
        }
        const activityId = item.activity_definition_id || item.activity_id;
        if (activityId) ids.add(String(activityId));
    }));
    return [...ids].sort();
}

/**
 * `scopeGoalIds` stand in for a session's manual goals: the program day's goals, else the
 * program's (as for sessions started from that day). Each plan activity contributes its
 * effective goals, as the server resolves them (utils/effectiveGoalActivities.js): the goals
 * linking it or a group above it, their ancestors, and children inheriting from them. The tree
 * keeps those goals, their ancestors, and the root, like the server's pruned session tree.
 */
export function buildPlanGoalsView({
    goalTree,
    scopeGoalIds = [],
    activityIds = [],
    activities = [],
    activityGroups = [],
}) {
    if (!goalTree) return null;
    const parentById = indexTree(goalTree);
    const knownIds = new Set([goalId(goalTree), ...parentById.keys()]);

    // Links from the tree's goals and from the activity and group catalogs (either may be the fresher).
    const goals = goalRecordsFromTree(goalTree);
    const goalById = new Map(goals.map((goal) => [goal.id, goal]));
    const link = (goalIdValue, key, id) => {
        const goal = goalById.get(String(goalIdValue));
        if (goal && !goal[key].includes(String(id))) goal[key].push(String(id));
    };
    (activities || []).forEach((activity) => (activity.associated_goal_ids || []).forEach((id) => link(id, 'associated_activity_ids', activity.id)));
    (activityGroups || []).forEach((group) => (group.associated_goal_ids || []).forEach((id) => link(id, 'associated_activity_group_ids', group.id)));
    const knownActivityIds = new Set((activities || []).map((activity) => String(activity.id)));
    const planActivityIds = (activityIds || []).map(String).filter((id) => knownActivityIds.has(id));
    const activityGoalIdsByActivity = effectiveGoalIdsByActivity({
        goals, groups: activityGroups, activities, activityIds: planActivityIds,
    });

    const manualGoalIds = [...new Set((scopeGoalIds || []).map(String))].filter((id) => knownIds.has(id));
    const automaticGoalIds = [...new Set(Object.values(activityGoalIdsByActivity).flat())].sort();
    const visibleIds = new Set([goalId(goalTree)]);
    [...manualGoalIds, ...automaticGoalIds].forEach((id) => {
        let current = id;
        while (current && !visibleIds.has(current)) {
            visibleIds.add(current);
            current = parentById.get(current);
        }
    });

    return {
        goal_tree: pruneTree(goalTree, visibleIds),
        session_goal_ids: [...new Set([...manualGoalIds, ...automaticGoalIds])],
        manual_goal_ids: manualGoalIds,
        automatic_goal_ids: automaticGoalIds,
        session_activity_ids: [...(activityIds || [])].map(String),
        activity_goal_ids_by_activity: activityGoalIdsByActivity,
    };
}

/** Whether `goalId` is in a plan goals view's tree. */
export function planGoalsViewHasGoal(view, id) {
    if (!view?.goal_tree || id == null) return false;
    const target = String(id);
    const stack = [view.goal_tree];
    while (stack.length) {
        const node = stack.pop();
        if (goalId(node) === target) return true;
        stack.push(...(node.children || []));
    }
    return false;
}
