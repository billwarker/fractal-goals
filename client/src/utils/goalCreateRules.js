import { findGoalNodeById, getGoalNodeChildren, getGoalNodeId } from './goalNodeModel';

export const CREATE_STEP = { DETAILS: 0, ACTIVITIES: 1, COMPLETION: 2, SEQUENCE: 3 };

const STEP_BY_FIELD = {
    name: CREATE_STEP.DETAILS,
    description: CREATE_STEP.DETAILS,
    deadline: CREATE_STEP.DETAILS,
    started_at: CREATE_STEP.DETAILS,
    type: CREATE_STEP.DETAILS,
    level_id: CREATE_STEP.DETAILS,
    parent_id: CREATE_STEP.DETAILS,
    activity_ids: CREATE_STEP.ACTIVITIES,
    group_ids: CREATE_STEP.ACTIVITIES,
    activity_definition_id: CREATE_STEP.ACTIVITIES,
    condition: CREATE_STEP.COMPLETION,
    completion_condition: CREATE_STEP.COMPLETION,
    sequence: CREATE_STEP.SEQUENCE,
};

/** The create step a field lives on; null for one the form doesn't show. */
export function createStepForField(field) {
    if (!field) return null;
    return STEP_BY_FIELD[String(field).split('.')[0]] ?? null;
}

/** What the Details step can tell is missing before the server is asked. */
export function createDetailsErrors({ name, description, descriptionRequired = false }) {
    const errors = {};
    if (!name?.trim()) errors.name = 'Goal Name is required';
    if (descriptionRequired && !description?.trim()) errors.description = 'This level needs a description';
    return errors;
}

/** Says a parent already holds as many goals as its level allows, matching the server's count; null otherwise. */
export function parentCapacityMessage(parentGoal, parentLevel, treeData) {
    const limit = parentLevel?.max_children;
    if (!parentGoal || limit == null) return null;
    const node = (treeData && findGoalNodeById(treeData, getGoalNodeId(parentGoal))) || parentGoal;
    const count = getGoalNodeChildren(node).filter((child) => !(child.deleted_at ?? child.attributes?.deleted_at)).length;
    if (count < limit) return null;
    const name = node.name ?? node.attributes?.name ?? 'This goal';
    return limit === 0
        ? `“${name}” can’t have child goals at its level.`
        : `“${name}” already has ${count} child ${count === 1 ? 'goal' : 'goals'}, the most its level allows. Move, delete or raise the limit first.`;
}

/** The server's refusal as { field, message }: its own `field`, or the first failed validation detail. */
export function createErrorFromResponse(error) {
    const data = error?.response?.data;
    if (!data || typeof data !== 'object') return { field: null, message: null };
    const detail = Array.isArray(data.details) ? data.details[0] : null;
    if (detail) return { field: detail.field || null, message: detail.message || data.error || null };
    return { field: data.field || null, message: typeof data.error === 'string' ? data.error : null };
}
