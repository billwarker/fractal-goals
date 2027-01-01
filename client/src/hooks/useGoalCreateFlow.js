import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';

import { invalidateGoalAssociationQueries } from '../components/goals/goalDetailQueryUtils';
import { DRAFT_NEW_GOAL_ID } from '../components/flowTree/flowTreeTreeUtils';
import { defaultId } from '../offline/outboxTransport';
import { buildConditionPayload, validateConditionDraft } from '../utils/goalConditions';
import {
    CREATE_STEP, createDetailsErrors, createErrorFromResponse, createStepForField, parentCapacityMessage,
} from '../utils/goalCreateRules';
import { getTypeDisplayName, getValidChildTypes } from '../utils/goalHelpers';
import { logError } from '../utils/logger';
import { formatError } from '../utils/mutationNotify';
import { isNetworkError } from '../utils/networkErrors';
import notify from '../utils/notify';
import { isDirectLink } from '../utils/goalActivitySources';

const idsOf = (items) => (items || []).map((item) => String(item.id));
const sameIds = (left, right) => [...left].sort().join() === [...right].sort().join();

/**
 * The create flow: which step is open, what is wrong with the draft and where, and one safe submit.
 *
 * Everything the user chose goes in one request, so a goal is never half saved, and the draft keeps one
 * id for its lifetime, so no number of taps or retries makes a second goal.
 */
export default function useGoalCreateFlow({
    mode, rootId, parentGoal, parentLevel, treeData, goalType, levelConfig,
    form, conditionActivity, setConditionErrors, setCompletionCondition, setSelectedChildType,
    associatedActivities, associatedActivityGroups, initialActivities, initialActivityGroups,
    draftSequence, isDefaultDeadline,
    onCreate, onCreateComplete, onAssociationsChanged, onClose, onDirtyChange, contentScrollRef,
}) {
    const queryClient = useQueryClient();
    const isCreate = mode === 'create';
    const { name, description, deadline, startedAt, completionCondition, conditionDraft } = form;
    const [step, setStep] = useState(CREATE_STEP.DETAILS);
    const [nextAction, setNextAction] = useState('done');
    const [pickerMinimized, setPickerMinimized] = useState(false);
    const [levelNote, setLevelNote] = useState(null);
    const [isCreating, setIsCreating] = useState(false);
    const [discardOpen, setDiscardOpen] = useState(false);
    const [madeLibraryItems, setMadeLibraryItems] = useState(false);
    // Each error remembers the value it was about, so changing that value clears it.
    const [reported, setReported] = useState({});
    const [focusRequest, setFocusRequest] = useState(null);
    const inFlightRef = useRef(false);
    const draftIdRef = useRef(null);
    const uncertainPayloadRef = useRef(null);

    const currentValues = useMemo(() => ({
        name,
        description,
        deadline,
        started_at: startedAt,
        type: goalType,
        level_id: goalType,
        activity_ids: idsOf(associatedActivities).join(),
        group_ids: idsOf(associatedActivityGroups).join(),
        completion_condition: completionCondition,
        condition: JSON.stringify([completionCondition, conditionDraft ?? null]),
        sequence: JSON.stringify(draftSequence ?? null),
    }), [
        associatedActivities, associatedActivityGroups, completionCondition, conditionDraft, deadline,
        description, draftSequence, goalType, name, startedAt,
    ]);
    const errors = useMemo(() => Object.fromEntries(
        Object.entries(reported)
            .filter(([field, entry]) => entry.value === currentValues[field])
            .map(([field, entry]) => [field, entry.message]),
    ), [currentValues, reported]);
    const errorSteps = useMemo(() => new Set(
        Object.keys(errors).map(createStepForField).filter((value) => value !== null),
    ), [errors]);

    const descriptionRequired = Boolean(levelConfig?.description_required);
    const capacityMessage = isCreate ? parentCapacityMessage(parentGoal, parentLevel, treeData) : null;

    /** Show problems, opening the first step that has one and focusing the field. */
    const report = useCallback((problems) => {
        const fields = Object.keys(problems);
        setReported(Object.fromEntries(fields.map((field) => [
            field, { message: problems[field], value: currentValues[field] },
        ])));
        if (fields.length === 0) return;
        const first = fields.reduce((best, field) => (
            (createStepForField(field) ?? Infinity) < (createStepForField(best) ?? Infinity) ? field : best
        ));
        const target = createStepForField(first);
        if (target !== null) setStep(target);
        setFocusRequest((previous) => ({ field: first, key: (previous?.key ?? 0) + 1 }));
    }, [currentValues]);

    const goToStep = useCallback((next) => {
        if (inFlightRef.current) return;
        if (next > CREATE_STEP.DETAILS) {
            const problems = createDetailsErrors({ name, description, descriptionRequired });
            if (Object.keys(problems).length > 0) {
                report(problems);
                return;
            }
        }
        setStep(next);
        contentScrollRef.current?.scrollTo?.({ top: 0, behavior: 'smooth' });
    }, [contentScrollRef, description, descriptionRequired, name, report]);

    /** A new level can rule out choices already made: those reset, and the form says so. */
    const changeLevel = useCallback((nextType) => {
        const notes = [];
        const levelName = getTypeDisplayName(nextType);
        if (getValidChildTypes(nextType).length === 0) {
            if (completionCondition === 'children') {
                setCompletionCondition('manual');
                notes.push(`Completion is manual again: ${levelName}s have no child goals.`);
            }
            if (nextAction === 'child') setNextAction('done');
        }
        if (nextType !== goalType && draftSequence?.stepIds?.length >= 2) {
            notes.push('The sequence was cleared: it only orders goals at the same level.');
        }
        setLevelNote(notes.length ? notes.join(' ') : null);
        setSelectedChildType(nextType);
    }, [completionCondition, draftSequence?.stepIds?.length, goalType, nextAction, setCompletionCondition, setSelectedChildType]);

    const isDirty = isCreate && Boolean(
        name !== (form.startingValues?.name ?? '')
        || (form.icon ?? null) !== (form.startingValues?.icon ?? null)
        || description !== (form.startingValues?.description ?? '')
        || startedAt !== (form.startingValues?.startedAt ?? '')
        || (deadline !== (form.startingValues?.deadline ?? '') && !isDefaultDeadline(deadline))
        || completionCondition !== (form.startingValues?.completionCondition ?? 'manual')
        || (conditionDraft ?? null) !== (form.startingValues?.conditionDraft ?? null)
        || form.inheritParentActivities !== Boolean(form.startingValues?.inheritParentActivities)
        || !sameIds(idsOf(associatedActivities), idsOf(initialActivities))
        || !sameIds(idsOf(associatedActivityGroups), idsOf(initialActivityGroups))
        || draftSequence
    );

    useEffect(() => {
        if (isCreate) onDirtyChange?.(isDirty);
    }, [isCreate, isDirty, onDirtyChange]);

    const requestClose = useCallback(() => {
        if (isCreate && inFlightRef.current) return;
        if (isDirty) setDiscardOpen(true);
        else onClose();
    }, [isCreate, isDirty, onClose]);

    const buildPayload = () => {
        draftIdRef.current ??= defaultId();
        const id = draftIdRef.current;
        const activityIds = associatedActivities.filter(isDirectLink).map((activity) => activity.id);
        const groupIds = associatedActivityGroups.map((group) => group.id);
        const stepIds = draftSequence?.stepIds || [];
        return {
            id,
            name,
            ...(form.icon ? { icon: form.icon } : {}),
            description,
            deadline: deadline || null,
            type: goalType,
            parent_id: parentGoal?.attributes?.id || parentGoal?.id,
            inherit_parent_activities: form.inheritParentActivities,
            track_activities: form.trackActivities,
            completion_condition: completionCondition,
            ...(completionCondition === 'activity_threshold' ? { condition: buildConditionPayload(conditionDraft) } : {}),
            ...(startedAt ? { started_at: startedAt } : {}),
            ...(activityIds.length ? { activity_ids: activityIds } : {}),
            ...(groupIds.length ? { group_ids: groupIds } : {}),
            ...(stepIds.length >= 2 && stepIds.includes(DRAFT_NEW_GOAL_ID) ? {
                sequence: {
                    ...(draftSequence.trackId ? { track_id: draftSequence.trackId } : {}),
                    goal_ids: stepIds.map((stepId) => (stepId === DRAFT_NEW_GOAL_ID ? id : stepId)),
                },
            } : {}),
        };
    };

    const submit = async () => {
        // The ref answers the second of two quick taps, before the disabled button has rendered.
        if (inFlightRef.current) return;
        const conditionProblems = completionCondition === 'activity_threshold'
            ? validateConditionDraft(conditionDraft, conditionActivity)
            : {};
        setConditionErrors(conditionProblems);
        const problems = createDetailsErrors({ name, description, descriptionRequired });
        if (capacityMessage) problems.parent_id = capacityMessage;
        if (Object.keys(conditionProblems).length > 0) problems.condition = 'Finish the completion threshold, or choose Manual.';
        report(problems);
        if (Object.keys(problems).length > 0) return;

        const payload = buildPayload();
        const signature = JSON.stringify(payload);
        inFlightRef.current = true;
        setIsCreating(true);
        try {
            const goal = await onCreate(payload);
            const goalId = goal?.id || goal?.attributes?.id;
            if (!goalId) return;
            draftIdRef.current = null;
            const goalName = goal.name || goal.attributes?.name || name;
            if (goal._alreadyCreated && uncertainPayloadRef.current && uncertainPayloadRef.current !== signature) {
                notify.warning(`“${goalName}” was already created by your earlier try. Edit it to add your latest changes.`);
            } else {
                notify.success(goal._pendingSync
                    ? `“${goalName}” is saved here and will sync when you’re online`
                    : `Goal created: ${goalName}`);
            }
            uncertainPayloadRef.current = null;
            if (payload.activity_ids || payload.group_ids) {
                // The goal is saved; the views that show its links catch up on their own.
                Promise.resolve(invalidateGoalAssociationQueries(queryClient, rootId, goalId))
                    .catch((error) => logError('Refreshing the new goal’s activities failed:', error));
                onAssociationsChanged?.();
            }
            onCreateComplete?.(nextAction, goal, goalType);
        } catch (error) {
            logError('Goal creation failed:', error);
            const { field, message } = createErrorFromResponse(error);
            const lost = isNetworkError(error);
            if (lost || error?.response?.status >= 500) uncertainPayloadRef.current = signature;
            const text = message || (lost
                ? 'No answer from the server. Try again: it won’t make a second goal.'
                : formatError(error));
            // Said beside the field or above the form, which are announced: a toast would cover the phone's Create button.
            report({ [field || 'general']: text });
        } finally {
            inFlightRef.current = false;
            setIsCreating(false);
        }
    };

    useEffect(() => {
        if (!isCreate || discardOpen) return undefined;
        const onKeyDown = (event) => {
            if (event.key !== 'Escape' || event.defaultPrevented) return;
            // A dialog, menu or picker opened over the form handles its own Escape.
            if (event.target?.closest?.('[role="dialog"]:not([aria-label="New goal"]), [role="menu"], [role="listbox"]')) return;
            if (document.querySelectorAll('[role="dialog"]:not([aria-label="New goal"])').length > 0) return;
            requestClose();
        };
        document.addEventListener('keydown', onKeyDown);
        return () => document.removeEventListener('keydown', onKeyDown);
    }, [discardOpen, isCreate, requestClose]);

    return {
        step,
        goToStep,
        nextAction,
        setNextAction,
        pickerMinimized,
        setPickerMinimized,
        canChain: Boolean(onCreateComplete),
        levelNote,
        changeLevel,
        errors,
        errorSteps,
        focusRequest,
        capacityMessage,
        descriptionRequired,
        isCreating,
        isDirty,
        submit,
        requestClose,
        noteLibraryItem: () => setMadeLibraryItems(true),
        discard: {
            isOpen: discardOpen,
            title: 'Discard this goal?',
            message: `What you’ve entered will be lost.${madeLibraryItems ? ' Activities and groups you made stay in your library.' : ''}`,
            confirmText: 'Discard',
            cancelText: 'Keep editing',
            onClose: () => setDiscardOpen(false),
            onConfirm: onClose,
        },
    };
}
