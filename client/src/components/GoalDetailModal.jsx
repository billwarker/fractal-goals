import React, { useMemo, useState } from 'react';
import { useGoalLevels } from '../contexts/GoalLevelsContext';
import { useGoalAssociationMutations } from '../hooks/useGoalAssociationMutations';
import useCreateGoalDraft from '../hooks/useCreateGoalDraft';
import useGoalDetailController from '../hooks/useGoalDetailController';
import { useGoalForm } from '../hooks/useGoalForm';
import useGoalDetailOnboardingVisits from '../hooks/useGoalDetailOnboardingVisits';
import useInitialGoalDetailView from '../hooks/useInitialGoalDetailView';
import { useGoalNotes } from '../hooks/useGoalNotes';
import { useGoalDescriptionAttachments } from '../hooks/useGoalDescriptionAttachments';
import { useGoalAssociations } from '../hooks/useGoalQueries';
import { getActiveLineageIds } from '../hooks/useFlowTreeMetrics';
import useLevelDefaultDeadline from '../hooks/useLevelDefaultDeadline';
import { getChildType, getValidChildTypes } from '../utils/goalHelpers';
import { flattenGoalTree } from '../utils/goalNodeModel';
import { buildConditionPayload, validateConditionDraft } from '../utils/goalConditions';
import { isSMART } from '../utils/smartHelpers';
import notify from '../utils/notify';
import { prepareActivityDefinitionCopy, prepareActivityDefinitionDraft } from '../utils/activityBuilder';
import { shouldPromptCompletionNote } from '../utils/goalCompletionNote';
import { buildLiveSmartGoal, getParentGoalInfo } from './goals/goalDetailUtils';
import GoalDetailModalRenderSurface from './goalDetail/GoalDetailModalRenderSurface';
import { GOAL_DETAIL_NAVIGATION_EVENT } from '../utils/navigationEvents';
import { logError } from '../utils/logger';
import { goalFormChanges } from '../utils/goalFormPayload';
/**
 * GoalDetailModal Component
 * 
 * A comprehensive, shared component for viewing and editing goal details.
 * Supports two display modes:
 * - "modal" (default): Renders as a fixed overlay modal
 * - "panel": Renders inline as a sidebar panel
 * 
 * Session Relationships:
 * - ShortTermGoals: Sessions are CHILDREN (sessions reference this goal as parent_id)
 * - ImmediateGoals: Sessions are PARENTS (this goal's parent_id is a session)
 */
function GoalDetailModal({
    isOpen,
    onClose,
    goal,
    onUpdate,
    activityDefinitions: activityDefinitionsRaw = [],
    evidenceGoalIds: evidenceGoalIdsRaw = null,
    onToggleCompletion,
    onDelete,
    onAddChild,  // Handler for adding child goals
    rootId,
    treeData,
    displayMode = 'modal',  // 'modal' or 'panel'
    programs: programsRaw = [],  // For showing associated programs on completion
    activityGroups: activityGroupsRaw,  // For activities modal grouping
    // Create mode props
    mode = 'view',  // 'view', 'edit', or 'create'
    onCreate,  // Function to call when creating a new goal
    onCreateComplete, // Optional (nextAction, newGoal, goalType) callback after associations & sequence persist
    initialChildType = null, // Optional initial level when chaining sibling creation
    parentGoal,  // Parent goal for context when creating
    onGoalSelect, // Optional host action for selecting goals
    onSequencingChange, // Optional: told the goal id while Options → Sequence is open (null when it closes)
    onDraftGoalChange, // Optional: receives live create-mode draft goal for FlowTree preview (null when inactive)
    chartExpansion, // Optional { goalId, expand, collapse }: the Goals page shows a goal chart in place of the tree
    programScope, // Optional { goalIds: Set, name }: the program the host page is scoped to
    conditionSnapshot = null, // Published landing condition analytics for read-only goals
    onAssociationsChanged, // Callback when activity associations change
    onMobileCollapse,
    readOnly = false, portalTarget = null, overlayClassName = '',
    initialActivities = [], initialActivityGroups = [], // Create-mode associations
    initialCompletion = null, // Create-mode { completionCondition, conditionDraft, name?, deadline? } seed
    initialView = 'goal', initialViewKey = 0,
    initialReviewNote = null, // With initialView 'goal-review': the review to edit; the modal closes when it's done
}) {
    const {
        getGoalColor = () => '#4caf50',
        getGoalTextColor = () => '#ffffff',
        getGoalSecondaryColor = () => '#2e7d32',
        getGoalIcon = () => 'circle',
        getLevelByName = () => null,
        getLevelCharacteristics = () => ({}),
    } = useGoalLevels() || {};
    // Normalize activityDefinitions to always be an array (handles null case)
    const activityDefinitions = useMemo(() => (Array.isArray(activityDefinitionsRaw) ? activityDefinitionsRaw : []),
        [activityDefinitionsRaw]
    );
    const evidenceGoalIds = useMemo(() => {
        if (evidenceGoalIdsRaw instanceof Set) {
            return evidenceGoalIdsRaw;
        }
        if (Array.isArray(evidenceGoalIdsRaw)) {
            return new Set(evidenceGoalIdsRaw.map((goalId) => String(goalId)).filter(Boolean));
        }
        return null;
    }, [evidenceGoalIdsRaw]);
    const activityGroupsFromProps = useMemo(
        () => (Array.isArray(activityGroupsRaw) ? activityGroupsRaw : []),
        [activityGroupsRaw]
    );
    const programs = Array.isArray(programsRaw) ? programsRaw : [];

    const {
        name, setName,
        description, setDescription,
        deadline, setDeadline,
        startedAt, setStartedAt,
        completionCondition, setCompletionCondition,
        conditionDraft, setConditionDraft,
        inheritParentActivities, setInheritParentActivities,
        trackActivities,
        reviewCadence, setReviewCadence,
        reviewsOn, setReviewsOn,
        resetForm, values, startingValues,
        errors, validateForm
    } = useGoalForm(goal, mode, initialCompletion);
    // In create mode, compute all valid child types for the parent.
    // Default immediately to the requested initialChildType (if valid) or the next level down.
    const parentType = parentGoal?.attributes?.type || parentGoal?.type;
    const validChildTypes = mode === 'create' ? getValidChildTypes(parentType) : [];
    const defaultChildType = (initialChildType && validChildTypes.includes(initialChildType))
        ? initialChildType
        : (validChildTypes[0] ?? getChildType(parentType));
    const [selectedChildType, setSelectedChildType] = useState(defaultChildType);
    const [createStep, setCreateStep] = useState(0);
    const [createNextAction, setCreateNextAction] = useState('done');
    const [createPickerMinimized, setCreatePickerMinimized] = useState(false);
    const [activitiesAssociateAction, setActivitiesAssociateAction] = useState(null);
    const [activitiesAssociateCancelAction, setActivitiesAssociateCancelAction] = useState(null);
    const [isActivitiesAssociationMode, setIsActivitiesAssociationMode] = useState(false);
    const [activityPickerFooterActions, setActivityPickerFooterActions] = useState(null);
    const [activityBuilderReturnView, setActivityBuilderReturnView] = useState('activity-associator');
    const [activityBuilderTemplate, setActivityBuilderTemplate] = useState(null);
    const [isActivityBuilderOpen, setIsActivityBuilderOpen] = useState(false);
    const [conditionErrors, setConditionErrors] = useState({});
    // The review the Review view edits; null writes a new one.
    const [reviewNote, setReviewNote] = useState(initialReviewNote);
    const updateConditionDraft = React.useCallback((draft) => {
        setConditionDraft(draft);
        setConditionErrors({});
    }, [setConditionDraft]);
    const goalHeaderRef = React.useRef(null);
    const contentScrollRef = React.useRef(null);
    const [goalHeaderStickyOffset, setGoalHeaderStickyOffset] = useState(0);
    // Reset when the parent changes (e.g. modal reused for a different goal)
    React.useEffect(() => {
        if (mode === 'create') {
            setSelectedChildType(defaultChildType);
        }
    // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [parentType, mode]);

    // Derive goal type. In create mode, use the confirmed selected type (or default for
    // single-option cases). If the picker is still showing, fall back to defaultChildType
    // for color/header purposes only — the form won't render yet.
    const goalType = mode === 'create'
        ? (selectedChildType || defaultChildType)
        : (goal?.attributes?.type || goal?.type);
    const goalId = mode === 'create' ? null : (goal?.attributes?.id || goal?.id);
    // Description media is edited with the goal (not on create: it needs a saved goal to attach to).
    const descriptionMedia = useGoalDescriptionAttachments(rootId, goalId, mode !== 'create' && !readOnly);
    const markOnboardingView = useGoalDetailOnboardingVisits({ displayMode, goalId, isOpen, mode, readOnly, rootId });
    const queryRootId = readOnly ? null : rootId;
    const queryGoalId = readOnly ? null : goalId;
    const goalColor = getGoalColor(goalType);
    const goalSecondaryColor = getGoalSecondaryColor(goalType);
    const goalIsSmart = isSMART(goal);
    const depGoalId = goal?.attributes?.id || goal?.id;

    // In read-only mode (e.g. the public landing page) the Activities, Timeline,
    // and Notes tabs cannot hit authenticated endpoints, so their data is embedded
    // in the goal snapshot itself. Read it off the goal attributes here.
    const readOnlyAssociatedActivities = useMemo(() => (
        readOnly && Array.isArray(goal?.attributes?.associated_activities)
            ? goal.attributes.associated_activities
            : null
    ), [readOnly, goal?.attributes?.associated_activities]);
    const readOnlyTimelineEntries = useMemo(() => (
        readOnly && Array.isArray(goal?.attributes?.timeline_events)
            ? goal.attributes.timeline_events
            : null
    ), [readOnly, goal?.attributes?.timeline_events]);
    const readOnlyNotes = useMemo(() => (
        readOnly && Array.isArray(goal?.attributes?.notes)
            ? goal.attributes.notes
            : null
    ), [readOnly, goal?.attributes?.notes]);
    const {
        notes: goalNotes,
        isLoading: goalNotesLoading,
        createNote: createGoalNote,
        deleteGoalCompletionNotes,
    } = useGoalNotes(queryRootId, queryGoalId);
    const visibleGoalNotes = readOnly ? readOnlyNotes : goalNotes;
    const goalCompletionNote = useMemo(() => (
        (visibleGoalNotes || []).find((note) => (
            note.note_kind === 'goal_completion' || note.note_type === 'goal_completion_note'
        )) || null
    ), [visibleGoalNotes]);
    // Only once the notes are in, so the prompt never flashes for a goal that has its note.
    const promptCompletionNote = !readOnly && mode !== 'create' && !goalNotesLoading
        && shouldPromptCompletionNote(goal, goalCompletionNote);

    const {
        isEditing,
        setIsEditing,
        localCompletedAt,
        isCompleted,
        viewState,
        setViewState,
        handleClose,
        handleCancel,
        handleCompletionConfirm,
        handleUncompletionConfirm,
    } = useGoalDetailController({
        goal,
        goalId,
        mode,
        onClose,
        onToggleCompletion,
        onBeforeCompletionConfirm: async ({ noteContent, attachments = [] }) => {
            const trimmedContent = noteContent?.trim();
            if (!trimmedContent && !attachments.length) return;
            await createGoalNote({
                // Notes need text; attached evidence alone gets a plain label.
                content: trimmedContent || 'Completion evidence',
                context_type: 'goal',
                context_id: goalId,
                goal_id: goalId,
                note_kind: 'goal_completion',
                ...(attachments.length ? { attachments } : {}),
            });
        },
        onBeforeUncompletionConfirm: async () => {
            await deleteGoalCompletionNotes();
        },
        resetForm,
    });
    useInitialGoalDetailView({ goalId, initialView, initialViewKey, isOpen, mode, setViewState });
    const textColor = getGoalTextColor(goalType);
    const completedColor = getGoalColor('Completed');
    const completedSecondaryColor = getGoalSecondaryColor('Completed');
    const completedTextColor = getGoalTextColor('Completed');
    const displayGoalColor = mode !== 'create' && isCompleted ? completedColor : goalColor;
    const displayGoalSecondaryColor = mode !== 'create' && isCompleted ? completedSecondaryColor : goalSecondaryColor;
    const displayTextColor = mode !== 'create' && isCompleted ? completedTextColor : textColor;
    React.useEffect(() => {
        const handleNavigationIntent = () => {
            if (displayMode === 'modal' && !isOpen) return;
            handleClose();
        };

        window.addEventListener(GOAL_DETAIL_NAVIGATION_EVENT, handleNavigationIntent);
        return () => {
            window.removeEventListener(GOAL_DETAIL_NAVIGATION_EVENT, handleNavigationIntent);
        };
    }, [displayMode, handleClose, isOpen]);

    // Use centralized React Query hooks for fetches
    const {
        activities: fetchedActivities,
        groups: fetchedGroups,
    } = useGoalAssociations(queryRootId, mode === 'create' ? null : queryGoalId);

    const {
        activityGroups,
        setActivityGroups,
        associatedActivities,
        setAssociatedActivities,
        associatedActivityGroups,
        setAssociatedActivityGroups,
        refreshAssociations,
        persistAssociations,
        attachInlineCreatedActivity,
    } = useGoalAssociationMutations({
        rootId,
        goalId: depGoalId,
        mode,
        isOpen,
        activityGroupsRaw: activityGroupsFromProps,
        initialActivities,
        initialActivityGroups,
        fetchedActivities,
        fetchedGroups,
        onAssociationsChanged,
    });
    const readOnlyAssociatedActivityGroups = useMemo(() => {
        if (!readOnly) return null;
        if (Array.isArray(goal?.attributes?.associated_activity_groups)) {
            return goal.attributes.associated_activity_groups;
        }
        const ids = Array.isArray(goal?.attributes?.associated_activity_group_ids)
            ? goal.attributes.associated_activity_group_ids
            : [];
        if (ids.length === 0) return [];
        const groupsById = new Map((activityGroups || []).map((group) => [group.id, group]));
        return ids.map((id) => groupsById.get(id) || { id, name: 'Linked group' });
    }, [
        activityGroups,
        goal?.attributes?.associated_activity_group_ids,
        goal?.attributes?.associated_activity_groups,
        readOnly,
    ]);

    const conditionActivity = useMemo(() => (
        activityDefinitions.find((activity) => activity.id === conditionDraft?.activity_definition_id) || null
    ), [activityDefinitions, conditionDraft?.activity_definition_id]);

    const handleSave = async () => {
        const nextConditionErrors = completionCondition === 'activity_threshold'
            ? validateConditionDraft(conditionDraft, conditionActivity)
            : {};
        setConditionErrors(nextConditionErrors);
        const formValid = validateForm();
        if (!formValid || Object.keys(nextConditionErrors).length > 0) {
            notify.error('Please fix the errors before saving.');
            return;
        }
        if (descriptionMedia.draft.isBusy) {
            notify.error(descriptionMedia.draft.busyReason || 'Wait for uploads to finish.');
            return;
        }

        const completionFields = {
            completion_condition: completionCondition,
            ...(completionCondition === 'activity_threshold' ? { condition: buildConditionPayload(conditionDraft) } : {}),
            ...(startedAt ? { started_at: startedAt } : {}),
        };
        const payload = mode === 'create' ? {
            name,
            description,
            deadline: deadline || null,
            type: goalType,
            parent_id: parentGoal?.attributes?.id || parentGoal?.id,
            inherit_parent_activities: inheritParentActivities,
            track_activities: trackActivities,
            ...completionFields,
            ...(descriptionMedia.loaded ? { attachments: descriptionMedia.draft.payload() } : {}),
        } : goalFormChanges({
            values,
            startingValues,
            usesReviews: Boolean(levelConfig.uses_reviews),
            attachments: descriptionMedia.loaded ? descriptionMedia.draft.payload() : null,
            savedAttachments: descriptionMedia.saved,
        });

        if (mode === 'create') {
            try {
                const newGoal = await onCreate(payload);

                // Persist any pending activity/group associations using the new goal's ID
                const newGoalId = newGoal?.id || newGoal?.attributes?.id;
                const hasPendingActivities = associatedActivities.length > 0;
                const hasPendingGroups = associatedActivityGroups.length > 0;

                if (newGoalId && (hasPendingActivities || hasPendingGroups)) {
                    const ok = await persistAssociations(null, null, newGoalId);
                    if (ok) {
                        notify.success(`Goal created with ${hasPendingActivities ? associatedActivities.length + ' activities' : ''}${hasPendingActivities && hasPendingGroups ? ' and ' : ''}${hasPendingGroups ? associatedActivityGroups.length + ' groups' : ''} associated`);
                    } else {
                        notify.error('Goal created, but failed to associate activities');
                    }
                } else if (newGoalId) {
                    notify.success(`Goal created: ${newGoal?.name || newGoal?.attributes?.name || name}`);
                }

                await persistDraftSequence(newGoalId);
                if (newGoalId && onCreateComplete) {
                    const effectiveNextAction = (createNextAction === 'child' && getValidChildTypes(goalType).length === 0)
                        ? 'done'
                        : createNextAction;
                    onCreateComplete(effectiveNextAction, newGoal, goalType);
                }
            } catch (err) {
                logError('Goal creation failed EXCEPTION:', err);
                if (err.response) {
                    logError('Goal creation error response:', err.response.data);
                }
                notify.error('Failed to create goal: ' + (err.response?.data?.error || err.message));
            }
        } else {
            if (payload) await onUpdate?.(goalId, payload);
            resetForm();
            void descriptionMedia.refresh();

            // Persist activity and group associations
            await persistAssociations();

            notify.success('Goal updated');
            setIsEditing(false);
        }
    };

    const childType = getChildType(goalType);
    // The goal's own (possibly customised) level; a type key alone only finds the built-in defaults.
    const levelConfig = {
        ...(getLevelByName(goalType) || {}),
        ...getLevelCharacteristics(mode === 'create' ? goalType : goal),
    };
    useLevelDefaultDeadline({
        mode,
        levelConfig,
        deadline,
        setDeadline,
        enabled: mode === 'create',
    });

    const parentGoalInfo = getParentGoalInfo({ mode, parentGoal, goal, treeData });
    const parentGoalName = parentGoalInfo?.name;
    const parentGoalColor = parentGoalInfo?.type ? getGoalColor(parentGoalInfo.type) : null;
    const isPaused = Boolean(
        goal?.paused
        || goal?.attributes?.paused
    );

    const goalStatus = useMemo(() => {
        if (mode === 'create') {
            return 'active';
        }

        if (isPaused) {
            return 'paused';
        }

        if (!depGoalId || !treeData) {
            return 'active';
        }

        if (evidenceGoalIds === null) {
            return 'active';
        }

        const flattenedTree = flattenGoalTree(treeData, { includeRoot: true });
        const parentById = new Map(
            flattenedTree.map((node) => [String(node.id), node.parent_id ? String(node.parent_id) : null])
        );
        const nodeById = new Map(
            flattenedTree.map((node) => [String(node.id), node])
        );
        const activeEvidenceGoalIds = evidenceGoalIds || new Set();
        if (activeEvidenceGoalIds.size === 0) {
            return 'inactive';
        }

        const activeLineageIds = getActiveLineageIds(activeEvidenceGoalIds, parentById, nodeById);
        return activeLineageIds.has(String(depGoalId)) ? 'active' : 'inactive';
    }, [depGoalId, evidenceGoalIds, isPaused, mode, treeData]);

    React.useEffect(() => {
        if (!shouldMeasureStickyHeader(viewState)) {
            setGoalHeaderStickyOffset(0);
            return undefined;
        }

        const headerElement = goalHeaderRef.current;
        if (!headerElement) {
            return undefined;
        }

        const updateOffset = () => {
            setGoalHeaderStickyOffset(Math.max(0, headerElement.getBoundingClientRect().height + (parseFloat(getComputedStyle(headerElement).top) || 0)));
        };

        updateOffset();

        if (typeof ResizeObserver === 'undefined') {
            window.addEventListener('resize', updateOffset);
            return () => window.removeEventListener('resize', updateOffset);
        }

        const observer = new ResizeObserver(updateOffset);
        observer.observe(headerElement);
        return () => observer.disconnect();
    }, [viewState, name, deadline, goalStatus]);

    const handleQuickGoalNote = async (content, attachments = []) => {
        if (!rootId || !goalId) {
            return;
        }
        await createGoalNote({
            content,
            context_type: 'goal',
            context_id: goalId,
            goal_id: goalId,
            attachments,
        });
    };

    const registerActivitiesAssociateAction = React.useCallback((handler) => {
        setActivitiesAssociateAction(() => handler);
    }, []);

    const registerActivitiesAssociateCancelAction = React.useCallback((handler) => {
        setActivitiesAssociateCancelAction(() => handler);
    }, []);

    const registerActivityPickerFooterActions = React.useCallback((actions) => {
        setActivityPickerFooterActions(actions);
    }, []);

    // Manual completion is always available; on a goal that completes on its own it is an override.
    const completionFooterState = useMemo(() => {
        const canToggleCompletion = !isPaused && Boolean(onToggleCompletion);
        const label = isPaused ? 'Paused' : isCompleted ? 'Mark Incomplete' : 'Mark Complete';
        return { canShowManual: canToggleCompletion, canToggleCompletion, label };
    }, [isCompleted, isPaused, onToggleCompletion]);

    const handleCompletionFooterClick = () => {
        if (readOnly || !completionFooterState.canToggleCompletion || isPaused) {
            return;
        }
        setViewState(isCompleted ? 'uncomplete-confirm' : 'complete-confirm');
    };

    const handleEditDetails = () => {
        if (readOnly) return;
        setViewState('goal');
        setIsEditing(true);
    };

    React.useEffect(() => {
        if (viewState !== 'goal-activities' || !isActivitiesAssociationMode) {
            return;
        }

        const schedule = typeof requestAnimationFrame === 'function'
            ? requestAnimationFrame
            : (callback) => window.setTimeout(callback, 0);

        schedule(() => {
            contentScrollRef.current?.scrollTo?.({ top: 0, behavior: 'smooth' });
        });
    }, [isActivitiesAssociationMode, viewState]);

    const handleCreateStepChange = React.useCallback((nextStep) => {
        if (nextStep > 0 && !validateForm()) {
            notify.error('Please enter a goal name first.');
            return;
        }
        setCreateStep(nextStep);
        contentScrollRef.current?.scrollTo?.({ top: 0, behavior: 'smooth' });
    }, [validateForm]);

    const handleCreateActivityFromActivities = React.useCallback((seed) => {
        setActivityBuilderReturnView(mode === 'create' ? 'goal' : 'goal-activities');
        setActivityBuilderTemplate(prepareActivityDefinitionDraft(seed));
        setIsActivityBuilderOpen(true);
    }, [mode]);

    const handleCopyActivityFromActivities = React.useCallback((activity) => {
        setActivityBuilderReturnView(mode === 'create' ? 'goal' : 'goal-activities');
        setActivityBuilderTemplate(prepareActivityDefinitionCopy(activity));
        setIsActivityBuilderOpen(true);
    }, [mode]);

    const handleCancelActivitiesFlow = () => {
        activitiesAssociateCancelAction?.();
    };

    const handleGoalViewNavigation = (nextViewState) => {
        if (mode !== 'create' && isEditing && viewState === 'goal' && nextViewState !== 'goal') {
            resetForm();
            setIsEditing(false);
        }
        if (nextViewState !== 'goal-activities') {
            setIsActivitiesAssociationMode(false);
            setActivityPickerFooterActions(null);
        }
        setViewState(nextViewState);
        markOnboardingView(nextViewState);
    };

    const canAddChildGoal = !readOnly && Boolean(onAddChild && childType && goalType !== 'ImmediateGoal' && !isCompleted);

    const handleAddChildGoal = () => {
        if (!canAddChildGoal) {
            return;
        }
        if (displayMode === 'modal' && handleClose) {
            handleClose();
        }
        onAddChild(goal);
    };

    const goalForSmart = buildLiveSmartGoal(goal, {
        description,
        completionCondition,
        associatedActivityIds: associatedActivities ? associatedActivities.map((a) => a.id) : [],
        deadline,
        inheritParentActivities,
        reviewsOn,
        reviewCadence,
        reviewLevel: {
            uses_reviews: Boolean(levelConfig.uses_reviews),
            review_cadence_value: levelConfig.review_cadence_value ?? null,
        },
    });
    const draftGoalIsSmart = isSMART(goalForSmart);
    const {
        draftSequence,
        setDraftSequence,
        persistDraftSequence,
    } = useCreateGoalDraft({
        mode,
        rootId,
        parentGoal,
        parentType,
        selectedChildType,
        isPickingLevel: false,
        name,
        description,
        deadline,
        startedAt,
        goalType,
        levelConfig,
        draftGoalIsSmart,
        onDraftGoalChange,
    });

    // For modal mode, check isOpen
    if (displayMode === 'modal' && !isOpen) return null;
    // Allow rendering without goal in create mode
    if (!goal && mode !== 'create') return null;

    return (
        <GoalDetailModalRenderSurface
            activitiesAssociateAction={activitiesAssociateAction}
            activityBuilderReturnView={activityBuilderReturnView}
            activityBuilderTemplate={activityBuilderTemplate}
            activityDefinitions={activityDefinitions}
            activityGroups={activityGroups}
            activityPickerFooterActions={activityPickerFooterActions}
            associatedActivities={associatedActivities}
            associatedActivityGroups={associatedActivityGroups}
            attachInlineCreatedActivity={attachInlineCreatedActivity}
            canAddChildGoal={canAddChildGoal}
            childType={childType}
            completedColor={completedColor}
            completedSecondaryColor={completedSecondaryColor}
            completedTextColor={completedTextColor}
            completionCondition={completionCondition}
            conditionDraft={conditionDraft}
            conditionErrors={conditionErrors}
            completionFooterState={completionFooterState}
            conditionSnapshot={conditionSnapshot}
            contentScrollRef={contentScrollRef}
            createStep={createStep}
            onCreateStepChange={handleCreateStepChange}
            createNextAction={createNextAction}
            onCreateNextActionChange={setCreateNextAction}
            createPickerMinimized={createPickerMinimized}
            onCreatePickerMinimizedChange={setCreatePickerMinimized}
            canChainCreate={Boolean(onCreateComplete)}
            deadline={deadline}
            description={description}
            descriptionAttachments={mode !== 'create' && !readOnly ? descriptionMedia.draft : null}
            draftSequence={draftSequence}
            setDraftSequence={setDraftSequence}
            displayGoalColor={displayGoalColor}
            displayGoalSecondaryColor={displayGoalSecondaryColor}
            displayMode={displayMode}
            displayTextColor={displayTextColor}
            errors={errors}
            goal={goal}
            goalColor={goalColor}
            goalCompletionNote={goalCompletionNote}
            promptCompletionNote={promptCompletionNote}
            goalForSmart={goalForSmart}
            goalHeaderRef={goalHeaderRef}
            goalHeaderStickyOffset={goalHeaderStickyOffset}
            goalId={goalId}
            goalIsSmart={mode === 'create' ? draftGoalIsSmart : goalIsSmart}
            goalStatus={goalStatus}
            goalType={goalType}
            getGoalColor={getGoalColor}
            getGoalIcon={getGoalIcon}
            getGoalSecondaryColor={getGoalSecondaryColor}
            handleAddChildGoal={handleAddChildGoal}
            handleCancel={handleCancel}
            handleCancelActivitiesFlow={handleCancelActivitiesFlow}
            handleClose={handleClose}
            handleCompletionConfirm={handleCompletionConfirm}
            handleCompletionFooterClick={handleCompletionFooterClick}
            handleCopyActivityFromActivities={handleCopyActivityFromActivities}
            handleCreateActivityFromActivities={handleCreateActivityFromActivities}
            handleEditDetails={handleEditDetails}
            handleGoalViewNavigation={handleGoalViewNavigation}
            onTimelineExplore={() => markOnboardingView('timeline')}
            handleQuickGoalNote={handleQuickGoalNote}
            handleSave={handleSave}
            handleUncompletionConfirm={handleUncompletionConfirm}
            inheritParentActivities={inheritParentActivities}
            isActivitiesAssociationMode={isActivitiesAssociationMode}
            isActivityBuilderOpen={isActivityBuilderOpen}
            isCompleted={isCompleted}
            isEditing={isEditing}
            isPaused={isPaused}
            levelConfig={levelConfig}
            localCompletedAt={localCompletedAt}
            mode={mode}
            name={name}
            onDelete={onDelete}
            onGoalSelect={onGoalSelect}
            onSequencingChange={onSequencingChange}
            chartExpansion={chartExpansion}
            programScope={programScope}
            onMobileCollapse={onMobileCollapse}
            onToggleCompletion={onToggleCompletion}
            parentGoal={parentGoal}
            parentGoalColor={parentGoalColor}
            parentGoalName={parentGoalName}
            parentType={parentType}
            persistAssociations={persistAssociations}
            programs={programs}
            portalTarget={portalTarget} overlayClassName={overlayClassName}
            readOnly={readOnly}
            readOnlyAssociatedActivities={readOnlyAssociatedActivities}
            readOnlyAssociatedActivityGroups={readOnlyAssociatedActivityGroups}
            readOnlyNotes={readOnlyNotes}
            reviewNote={reviewNote}
            setReviewNote={setReviewNote}
            closeAfterReview={initialView === 'goal-review' && Boolean(initialReviewNote) && reviewNote === initialReviewNote}
            readOnlyTimelineEntries={readOnlyTimelineEntries}
            refreshAssociations={refreshAssociations}
            registerActivitiesAssociateAction={registerActivitiesAssociateAction}
            registerActivitiesAssociateCancelAction={registerActivitiesAssociateCancelAction}
            registerActivityPickerFooterActions={registerActivityPickerFooterActions}
            rootId={rootId}
            setActivityBuilderReturnView={setActivityBuilderReturnView}
            setActivityBuilderTemplate={setActivityBuilderTemplate}
            setActivityGroups={setActivityGroups}
            setAssociatedActivities={setAssociatedActivities}
            setAssociatedActivityGroups={setAssociatedActivityGroups}
            setCompletionCondition={setCompletionCondition}
            setConditionDraft={updateConditionDraft}
            setStartedAt={setStartedAt}
            startedAt={startedAt}
            reviewCadence={reviewCadence}
            setReviewCadence={setReviewCadence}
            reviewsOn={reviewsOn}
            setReviewsOn={setReviewsOn}
            setDeadline={setDeadline}
            setDescription={setDescription}
            setInheritParentActivities={setInheritParentActivities}
            setIsActivitiesAssociationMode={setIsActivitiesAssociationMode}
            setIsActivityBuilderOpen={setIsActivityBuilderOpen}
            setIsEditing={setIsEditing}
            setName={setName}
            setSelectedChildType={setSelectedChildType}
            setViewState={setViewState}
            textColor={textColor}
            treeData={treeData}
            validChildTypes={validChildTypes}
            viewState={viewState}
        />
    );
}

function shouldMeasureStickyHeader(viewState) {
    return viewState === 'goal' || viewState === 'goal-timeline' || viewState === 'goal-activities';
}

export default GoalDetailModal;
