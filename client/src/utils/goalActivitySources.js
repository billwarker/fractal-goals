/**
 * How Goal Details words the ways an activity reaches a goal, from the `sources` the server lists on each
 * entry (services/effective_goal_activities.py). Ported by the iPhone's GoalActivities.swift.
 */

const CHILD_KINDS = new Set(['descendant', 'descendant_group']);

/** Only a link row between the activity and this goal: what saving the goal's links may send. */
export function isDirectLink(activity) {
    if (!activity) return false;
    if (typeof activity.has_direct_link === 'boolean') return activity.has_direct_link;
    // A picked definition (no flags yet) is a new direct link; a group member never is.
    return activity.has_direct_association !== false && !activity.from_linked_group && !activity.one_off_only;
}

function distinctGoals(sources) {
    const goals = new Map();
    sources.forEach((source) => {
        if (source.goal_id && !goals.has(source.goal_id)) goals.set(source.goal_id, source);
    });
    return [...goals.values()];
}

/** The badge on a card the goal only inherits ("↑ inherited from HSPU", "↑ via HSPU's Push group"). */
export function inheritedCaption(activity) {
    if (activity?.inherited_from_parent && !activity?.inherited_from_children) return '↓ inherited from parent';
    const childSources = (activity?.sources || []).filter((source) => CHILD_KINDS.has(source.kind));
    const goals = distinctGoals(childSources);
    if (goals.length === 0) {
        const names = activity?.inherited_source_goal_names || [];
        if (names.length > 1) return `↑ inherited from ${names.length} child goals`;
        return names[0] ? `↑ inherited from ${names[0]}` : '↑ inherited from child';
    }
    if (goals.length > 1) return `↑ inherited from ${goals.length} child goals`;
    const [goal] = goals;
    const fromGoal = childSources.filter((source) => source.goal_id === goal.goal_id);
    const groupOnly = fromGoal.every((source) => source.kind === 'descendant_group');
    return groupOnly && goal.group_name
        ? `↑ via ${goal.goal_name}'s ${goal.group_name} group`
        : `↑ inherited from ${goal.goal_name}`;
}

/**
 * The caption on a "Logged one-off" card: on this goal ("one-off · 3 times, last Dec 12") or from the
 * descendants it was logged on ("one-off · from HSPU").
 */
export function oneOffCaption(activity, formatDate = (iso) => iso) {
    const sources = (activity?.sources || []).filter((source) => source.kind === 'one_off' || source.kind === 'one_off_descendant');
    const onGoal = sources.some((source) => source.kind === 'one_off');
    if (onGoal) {
        const count = activity?.one_off?.instance_count || 0;
        const last = activity?.one_off?.last_linked_at;
        const times = `${count} ${count === 1 ? 'time' : 'times'}`;
        return last ? `one-off · ${times}, last ${formatDate(last)}` : `one-off · ${times}`;
    }
    const goals = distinctGoals(sources);
    if (goals.length > 1) return `one-off · from ${goals.length} child goals`;
    return goals[0]?.goal_name ? `one-off · from ${goals[0].goal_name}` : 'one-off · from a child goal';
}
