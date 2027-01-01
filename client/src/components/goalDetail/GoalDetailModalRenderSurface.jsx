import { Suspense, useEffect, useMemo, useState } from 'react';

import { prepareActivityDefinitionCopy, prepareActivityDefinitionDraft } from '../../utils/activityBuilder';
import { getProgramsAffectedByGoalCompletion } from '../../utils/goalCompletionPrograms';
import { deadlineContextForGoal } from '../../utils/goalDeadlineRules';
import { findGoalNodeById } from '../../utils/goalNodeModel';
import { getGoalCompletionCondition, getGoalCondition } from '../../utils/goalConditions';
import { lazyWithRetry } from '../../utils/lazyWithRetry';
import { useAttachmentDraft } from '../../hooks/useAttachmentDraft';
import { useSequenceCompletionChoice } from '../../hooks/useGoalSequenceQueries';
import notify from '../../utils/notify';
import ConfirmationModal from '../ConfirmationModal';
import ModalBackdrop from '../atoms/ModalBackdrop';
import ViewToggleTabs from '../common/ViewToggleTabs';
import GoalCompletionModal from '../goals/GoalCompletionModal';
import GoalCreateFlow from '../goals/GoalCreateFlow';
import GoalCreateStepper from '../goals/GoalCreateStepper';
import GoalEditForm from '../goals/GoalEditForm';
import GoalHeader from '../goals/GoalHeader';
import GoalIconPickerView from '../goals/GoalIconPickerView';
import GoalUncompletionModal from '../goals/GoalUncompletionModal';
import GoalViewMode from '../goals/GoalViewMode';
import LoadingState from '../common/LoadingState';
import { useCanEdit } from '../../support/supportSession';
import GoalDetailModalFooter from './GoalDetailModalFooter';
import GoalDetailModalPortal from './GoalDetailModalPortal';
import styles from '../GoalDetailModal.module.css';

const ActivityAssociator = lazyWithRetry(() => import('./ActivityAssociator'), 'components/goalDetail/ActivityAssociator');
const InlineActivityBuilder = lazyWithRetry(() => import('./InlineActivityBuilderModal'), 'components/goalDetail/InlineActivityBuilderModal');
const GoalOptionsView = lazyWithRetry(() => import('../goals/GoalOptionsView'), 'components/goals/GoalOptionsView');
const GoalNotesView = lazyWithRetry(() => import('./GoalNotesView'), 'components/goalDetail/GoalNotesView');
const GoalReviewPrompt = lazyWithRetry(
    () => import('./GoalReviewSection').then((module) => ({ default: module.GoalReviewPrompt })),
    'components/goalDetail/GoalReviewSection:prompt',
);
const GoalReviewComposer = lazyWithRetry(
    () => import('./GoalReviewSection').then((module) => ({ default: module.GoalReviewComposer })),
    'components/goalDetail/GoalReviewSection:composer',
);
const GoalCompletionNotePrompt = lazyWithRetry(
    () => import('./GoalCompletionNoteSection').then((module) => ({ default: module.GoalCompletionNotePrompt })),
    'components/goalDetail/GoalCompletionNoteSection:prompt',
);
const GoalCompletionNoteComposer = lazyWithRetry(
    () => import('./GoalCompletionNoteSection').then((module) => ({ default: module.GoalCompletionNoteComposer })),
    'components/goalDetail/GoalCompletionNoteSection:composer',
);
const GoalActivityHeatmap = lazyWithRetry(() => import('./GoalActivityHeatmap'), 'components/goalDetail/GoalActivityHeatmap');
function GoalDetailModalRenderSurface({
    activitiesAssociateAction,
    activityBuilderReturnView,
    activityBuilderTemplate,
    activityDefinitions,
    activityGroups,
    activityPickerFooterActions,
    associatedActivities,
    associatedActivityGroups,
    attachInlineCreatedActivity,
    canAddChildGoal,
    childType,
    completedColor,
    completedSecondaryColor,
    completedTextColor,
    completionCondition,
    completionFooterState,
    conditionDraft,
    conditionErrors,
    conditionSnapshot,
    contentScrollRef,
    createFlow,
    deadline,
    description,
    descriptionAttachments,
    draftSequence = null,
    setDraftSequence,
    displayGoalColor,
    displayGoalSecondaryColor,
    displayMode,
    displayTextColor,
    errors,
    goal,
    goalColor,
    goalCompletionNote,
    promptCompletionNote = false,
    goalForSmart,
    goalHeaderRef,
    goalHeaderStickyOffset,
    goalId,
    goalIsSmart,
    goalStatus,
    goalType,
    getGoalColor,
    getGoalIcon,
    getGoalSecondaryColor,
    handleAddChildGoal,
    handleCancel,
    handleCancelActivitiesFlow,
    handleClose,
    handleCompletionConfirm,
    handleCompletionFooterClick,
    handleCopyActivityFromActivities,
    handleCreateActivityFromActivities,
    handleEditDetails,
    handleGoalViewNavigation,
    onTimelineExplore,
    handleQuickGoalNote,
    handleSave,
    handleUncompletionConfirm,
    inheritParentActivities,
    isActivitiesAssociationMode,
    isActivityBuilderOpen,
    isCompleted,
    isEditing,
    isPaused,
    levelConfig,
    localCompletedAt,
    mode,
    name,
    icon = null,
    setIcon = () => {},
    onDelete,
    onGoalSelect,
    onSequencingChange,
    onDeletePreviewChange,
    chartExpansion,
    programScope,
    onMobileCollapse,
    onToggleCompletion,
    parentGoal,
    parentGoalColor,
    parentGoalName,
    persistAssociations,
    portalTarget,
    overlayClassName,
    programs,
    readOnly,
    readOnlyAssociatedActivities,
    readOnlyAssociatedActivityGroups,
    readOnlyNotes,
    readOnlyTimelineEntries,
    reviewNote = null,
    setReviewNote = () => {},
    closeAfterReview = false,
    refreshAssociations,
    registerActivitiesAssociateAction,
    registerActivitiesAssociateCancelAction,
    registerActivityPickerFooterActions,
    rootId,
    setActivityBuilderReturnView,
    setActivityBuilderTemplate,
    setActivityGroups,
    setAssociatedActivities,
    setAssociatedActivityGroups,
    setCompletionCondition,
    setConditionDraft,
    setDeadline,
    setDescription,
    setInheritParentActivities,
    setIsActivitiesAssociationMode,
    setIsActivityBuilderOpen,
    setIsEditing,
    setName,
    setSelectedChildType,
    setStartedAt,
    startedAt,
    reviewCadence,
    setReviewCadence,
    reviewsOn,
    setReviewsOn,
    setViewState,
    textColor,
    treeData,
    validChildTypes,
    viewState,
}) {
    // Intentionally refresh the preview timestamp when entering a new modal subview.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    const completionPreviewDate = useMemo(() => new Date(), [viewState]);
    const openReview = (note) => {
        setReviewNote(note);
        setViewState('goal-review');
    };
    // An edit opened from outside the goal returns there, one from the Notes tab to the notes; a new review to the goal.
    const finishReview = () => {
        if (closeAfterReview) handleClose();
        else setViewState(reviewNote ? 'goal-notes' : 'goal');
    };
    // The host may hold the goal as it was when opened, so the banner a new review settles is put away here.
    const [reviewedGoalId, setReviewedGoalId] = useState(null);
    const handleReviewSaved = ({ deadline: movedTo, addChild } = {}) => {
        if (!reviewNote) setReviewedGoalId(goalId);
        if (movedTo) setDeadline(movedTo);
        finishReview();
        if (addChild) handleAddChildGoal();
    };
    // An Options sub-view (e.g. Sequence) may put its primary action in the footer beside Cancel.
    // The Options and Review sub-views put their primary action in the modal footer.
    const [subViewFooterAction, setSubViewFooterAction] = useState(null);
    const programsAffectedByCompletion = useMemo(() => (
        getProgramsAffectedByGoalCompletion({
            programs,
            treeData,
            goalId,
            mode: 'complete',
            referenceDate: completionPreviewDate,
        })
    ), [completionPreviewDate, goalId, programs, treeData]);
    // The parent whose due date the edit form checks against: the create-mode parent, else the
    // goal's parent in the tree.
    const deadlineParentGoal = useMemo(() => {
        if (mode === 'create') return parentGoal || null;
        const parentId = goal?.attributes?.parent_id || goal?.parent_id;
        return parentId && treeData && !Array.isArray(treeData) ? findGoalNodeById(treeData, parentId) : null;
    }, [goal?.attributes?.parent_id, goal?.parent_id, mode, parentGoal, treeData]);
    const programsAffectedByUncompletion = useMemo(() => (
        getProgramsAffectedByGoalCompletion({
            programs,
            treeData,
            goalId,
            mode: 'uncomplete',
            completedAt: localCompletedAt || goal?.attributes?.completed_at || goal?.completed_at,
        })
    ), [
        goal?.attributes?.completed_at,
        goal?.completed_at,
        goalId,
        localCompletedAt,
        programs,
        treeData,
    ]);
    const savedConditionActivityId = getGoalCompletionCondition(goal) === 'activity_threshold'
        ? (getGoalCondition(goal)?.activity_definition_id ?? null)
        : null;
    const uncompletionCompletedAt = localCompletedAt || goal?.attributes?.completed_at || goal?.completed_at;
    const [completionNoteDraft, setCompletionNoteDraft] = useState('');
    // Pictures, video and audio for the completion note, saved to the user's cloud storage.
    const completionAttachments = useAttachmentDraft(rootId);
    const resetCompletionAttachments = completionAttachments.reset;
    const canEdit = useCanEdit();
    const sequenceChoice = useSequenceCompletionChoice({ rootId, goalId, goal, viewState, readOnly });
    // A snapshot (readOnly) or an admin's read-only support session shows no edit actions.
    const editLocked = readOnly || !canEdit;
    const [isPickingIcon, setIsPickingIcon] = useState(false);
    const [iconPickerDraft, setIconPickerDraft] = useState(null);
    const levelDefaultIcon = getGoalIcon(goalType);
    const isIconPickerOpen = isPickingIcon && isEditing && !editLocked && viewState === 'goal';
    const resolvedGoalIcon = isIconPickerOpen
        ? (iconPickerDraft || levelDefaultIcon)
        : (isEditing ? (icon || levelDefaultIcon) : getGoalIcon(goal || goalType));
    const handleOpenIconPicker = () => {
        if (!isEditing || editLocked || viewState !== 'goal') return;
        if (isIconPickerOpen) {
            setIsPickingIcon(false);
            return;
        }
        setIconPickerDraft(icon ?? null);
        setIsPickingIcon(true);
    };
    const handleCancelIconPicker = () => {
        setIsPickingIcon(false);
    };
    const handleApplyIconPicker = () => {
        setIcon(iconPickerDraft ?? null);
        setIsPickingIcon(false);
    };
    useEffect(() => {
        if (!isEditing || viewState !== 'goal') {
            setIsPickingIcon(false);
        }
    }, [isEditing, viewState]);
    useEffect(() => {
        if (viewState !== 'complete-confirm') {
            setCompletionNoteDraft('');
            resetCompletionAttachments();
        }
    }, [viewState, resetCompletionAttachments]);

    const createStep = createFlow.step;
    const renderGoalContent = () => {
        if (isIconPickerOpen) {
            return (
                <GoalIconPickerView
                    selectedIcon={iconPickerDraft}
                    levelDefaultIcon={levelDefaultIcon}
                    onSelectIcon={setIconPickerDraft}
                    goalColor={displayGoalColor}
                    goalSecondaryColor={isCompleted || goalIsSmart ? displayGoalSecondaryColor : null}
                    goalIsSmart={goalIsSmart}
                    isRootGoal={mode !== 'create' && !(goal?.parent_id || goal?.attributes?.parent_id)}
                />
            );
        }

        if (mode === 'create') {
            return (
                <GoalCreateFlow
                    step={createStep} onStepChange={createFlow.goToStep}
                    nextAction={createFlow.nextAction} onNextActionChange={createFlow.setNextAction}
                    canChainCreate={createFlow.canChain} rootId={rootId}
                    descriptionRequired={createFlow.descriptionRequired} levelNote={createFlow.levelNote}
                    capacityMessage={createFlow.capacityMessage} focusRequest={createFlow.focusRequest}
                    goalType={goalType} goalColor={displayGoalColor} goalSecondaryColor={displayGoalSecondaryColor}
                    goalIcon={resolvedGoalIcon} goalTextColor={displayTextColor} goalIsSmart={goalIsSmart}
                    getGoalColor={getGoalColor} getGoalSecondaryColor={getGoalSecondaryColor} getGoalIcon={getGoalIcon}
                    parentGoal={parentGoal} deadlineParentGoal={deadlineParentGoal}
                    levelConfig={levelConfig} treeData={treeData} programScope={programScope}
                    validChildTypes={validChildTypes} onLevelChange={setSelectedChildType}
                    name={name} setName={setName} description={description} setDescription={setDescription}
                    deadline={deadline} setDeadline={setDeadline} startedAt={startedAt} setStartedAt={setStartedAt}
                    completionCondition={completionCondition} setCompletionCondition={setCompletionCondition}
                    conditionDraft={conditionDraft} setConditionDraft={setConditionDraft} conditionErrors={conditionErrors}
                    activityDefinitions={activityDefinitions} activityGroups={activityGroups} setActivityGroups={setActivityGroups}
                    associatedActivities={associatedActivities} setAssociatedActivities={setAssociatedActivities}
                    associatedActivityGroups={associatedActivityGroups} setAssociatedActivityGroups={setAssociatedActivityGroups}
                    inheritParentActivities={inheritParentActivities} setInheritParentActivities={setInheritParentActivities}
                    onCreateActivity={handleCreateActivityFromActivities} onCopyActivity={handleCopyActivityFromActivities}
                    refreshAssociations={refreshAssociations}
                    pickerMinimized={createFlow.pickerMinimized} onPickerMinimizedChange={createFlow.setPickerMinimized}
                    draftSequence={draftSequence} onDraftSequenceChange={setDraftSequence} errors={errors}
                />
            );
        }

        return (
            <>
                {isEditing ? (
                    /* ============ EDIT MODE ============ */
                    <GoalEditForm
                        mode={mode}
                        goal={goal}
                        goalId={goalId}
                        rootId={rootId}
                        goalType={goalType}
                        goalColor={displayGoalColor}
                        goalSecondaryColor={displayGoalSecondaryColor}
                        goalIcon={resolvedGoalIcon}
                        goalIsSmart={goalIsSmart}
                        getGoalColor={getGoalColor}
                        getGoalSecondaryColor={getGoalSecondaryColor}
                        getGoalIcon={getGoalIcon}
                        textColor={displayTextColor}
                        parentGoal={parentGoal}
                        parentGoalName={parentGoalName}
                        parentGoalColor={parentGoalColor}
                        deadlineParentGoal={deadlineParentGoal}
                        levelConfig={levelConfig}
                        treeData={treeData}
                        programScope={programScope}
                        isCompleted={isCompleted}
                        validChildTypes={validChildTypes}
                        onLevelChange={setSelectedChildType}
                        name={name} setName={setName}
                        description={description} setDescription={setDescription}
                        descriptionAttachments={descriptionAttachments}
                        deadline={deadline} setDeadline={setDeadline}
                        startedAt={startedAt} setStartedAt={setStartedAt}
                        reviewCadence={reviewCadence} setReviewCadence={setReviewCadence}
                        reviewsOn={reviewsOn} setReviewsOn={setReviewsOn}
                        completionCondition={completionCondition} setCompletionCondition={setCompletionCondition}
                        conditionDraft={conditionDraft} setConditionDraft={setConditionDraft}
                        conditionErrors={conditionErrors}
                        associatedActivities={associatedActivities} setAssociatedActivities={setAssociatedActivities}
                        associatedActivityGroups={associatedActivityGroups} setAssociatedActivityGroups={setAssociatedActivityGroups}
                        inheritParentActivities={inheritParentActivities}
                        activityDefinitions={activityDefinitions}
                        activityGroups={activityGroups} setActivityGroups={setActivityGroups}
                        setViewState={setViewState}
                        draftSequence={draftSequence}
                        onDraftSequenceChange={setDraftSequence}
                        refreshAssociations={refreshAssociations}
                        handleCancel={handleCancel}
                        handleSave={handleSave}
                        showActions={false}
                        errors={errors}
                    />
                ) : (
                    /* ============ VIEW MODE ============ */
                    <>
                    {promptCompletionNote && goalId ? (
                        <Suspense fallback={<div aria-busy="true" />}>
                            <GoalCompletionNotePrompt rootId={rootId} goalId={goalId} onWrite={() => setViewState('completion-note')} />
                        </Suspense>
                    ) : null}
                    {!editLocked && goalId && reviewedGoalId !== goalId ? (
                        <Suspense fallback={<div aria-busy="true" />}>
                            <GoalReviewPrompt rootId={rootId} goal={goal} goalId={goalId} onReview={() => openReview(null)} />
                        </Suspense>
                    ) : null}
                    <GoalViewMode
                        mode={mode}
                        goal={goal}
                        goalId={goalId}
                        rootId={rootId}
                        goalType={goalType}
                        goalColor={displayGoalColor}
                        textColor={displayTextColor}
                        parentGoalName={parentGoalName}
                        parentGoalColor={parentGoalColor}
                        isCompleted={isCompleted}
                        levelConfig={levelConfig}
                        childType={childType}
                        displayMode={displayMode}
                        programs={programs}
                        associatedActivities={readOnly ? (readOnlyAssociatedActivities || []) : associatedActivities}
                        activityDefinitions={readOnly ? (readOnlyAssociatedActivities || []) : activityDefinitions}
                        conditionSnapshot={conditionSnapshot}
                        portalTarget={portalTarget}
                        onCompleteNow={editLocked || isPaused || !onToggleCompletion ? undefined : () => setViewState('complete-confirm')}
                        chartExpansion={chartExpansion}
                        treeData={treeData}
                        description={description}
                        deadline={deadline}
                        goalCompletionNote={goalCompletionNote}
                        setViewState={setViewState}
                        onClose={handleClose}
                        onGoalSelect={onGoalSelect}
                        readOnly={readOnly}
                    />
                    </>
                )
                }
            </>
        );
    };

    const READ_ONLY_VIEW_STATES = ['goal', 'goal-activities', 'goal-notes', ...(Array.isArray(readOnlyTimelineEntries) ? ['goal-timeline'] : [])];
    let content;
    if (readOnly && !READ_ONLY_VIEW_STATES.includes(viewState)) {
        content = renderGoalContent();
    } else if (viewState === 'complete-confirm') {
        content = (
            <GoalCompletionModal
                programs={programsAffectedByCompletion}
                goal={goal}
                activityDefinitions={activityDefinitions}
                completionDate={completionPreviewDate}
                accentColor={goalColor}
                goalType={goalType}
                completionNote={completionNoteDraft}
                onCompletionNoteChange={setCompletionNoteDraft}
                attachmentDraft={rootId ? completionAttachments : null}
                sequenceNextStep={sequenceChoice.nextStep}
                beginNext={sequenceChoice.beginNext}
                onBeginNextChange={sequenceChoice.setBeginNext}
            />
        );
    } else if (viewState === 'uncomplete-confirm') {
        content = (
            <GoalUncompletionModal
                programs={programsAffectedByUncompletion}
                goal={goal}
                activityDefinitions={activityDefinitions}
                completedAt={uncompletionCompletedAt}
                accentColor={completedColor}
                goalType={goalType}
                goalCompletionNote={goalCompletionNote}
                sequenceResumedStep={sequenceChoice.resumedStep}
                pauseNext={sequenceChoice.pauseNext}
                onPauseNextChange={sequenceChoice.setPauseNext}
            />
        );
    } else if (viewState === 'activity-associator') {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <ActivityAssociator
                    associatedActivities={associatedActivities}
                    setAssociatedActivities={setAssociatedActivities}
                    associatedActivityGroups={associatedActivityGroups}
                    setAssociatedActivityGroups={setAssociatedActivityGroups}
                    activityDefinitions={activityDefinitions}
                    activityGroups={activityGroups}
                    setActivityGroups={setActivityGroups}
                    rootId={rootId}
                    goalId={goalId}
                    parentGoalId={mode === 'create' ? (parentGoal?.attributes?.id || parentGoal?.id) : (goal?.attributes?.parent_id || goal?.parent_id)}
                    treeData={treeData}
                    goalName={name}
                    isEditing={true}
                    conditionActivityId={savedConditionActivityId}
                    viewMode="selector"
                    onCloseSelector={() => setViewState('goal')}
                    goalType={goalType}
                    headerColor="var(--color-text-primary)"
                    goalColor={displayGoalColor}
                    goalTextColor={displayTextColor}
                    onClose={handleClose}
                    onSave={!isEditing ? persistAssociations : undefined}
                    onRefreshAssociations={refreshAssociations}
                    inheritParentActivities={inheritParentActivities}
                    setInheritParentActivities={setInheritParentActivities}
                    startInDiscovery={mode === 'create' && associatedActivities.length === 0 && associatedActivityGroups.length === 0}
                    onCreateActivity={(seed) => {
                        setActivityBuilderReturnView('activity-associator');
                        setActivityBuilderTemplate(prepareActivityDefinitionDraft(seed));
                        setIsActivityBuilderOpen(true);
                    }}
                    onCopyActivity={(activity) => {
                        setActivityBuilderReturnView('activity-associator');
                        setActivityBuilderTemplate(prepareActivityDefinitionCopy(activity));
                        setIsActivityBuilderOpen(true);
                    }}
                />
            </Suspense>
        );
    } else if (viewState === 'goal-activities' && readOnly) {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <ActivityAssociator
                    associatedActivities={readOnlyAssociatedActivities || []}
                    setAssociatedActivities={() => {}}
                    associatedActivityGroups={readOnlyAssociatedActivityGroups || []}
                    setAssociatedActivityGroups={() => {}}
                    activityDefinitions={activityDefinitions}
                    activityGroups={activityGroups}
                    setActivityGroups={() => {}}
                    rootId={rootId}
                    goalId={goalId}
                    parentGoalId={goal?.attributes?.parent_id || goal?.parent_id}
                    goalName={name}
                    embedded
                    readOnly
                    inheritParentActivities={inheritParentActivities}
                    dividerColor={displayGoalColor}
                    goalColor={displayGoalColor}
                    goalTextColor={displayTextColor}
                />
            </Suspense>
        );
    } else if (viewState === 'goal-activities') {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <ActivityAssociator
                    associatedActivities={associatedActivities}
                    setAssociatedActivities={setAssociatedActivities}
                    associatedActivityGroups={associatedActivityGroups}
                    setAssociatedActivityGroups={setAssociatedActivityGroups}
                    activityDefinitions={activityDefinitions}
                    activityGroups={activityGroups}
                    setActivityGroups={setActivityGroups}
                    rootId={rootId}
                    goalId={goalId}
                    parentGoalId={mode === 'create' ? (parentGoal?.attributes?.id || parentGoal?.id) : (goal?.attributes?.parent_id || goal?.parent_id)}
                    treeData={treeData}
                    goalName={name}
                    isEditing={true}
                    conditionActivityId={savedConditionActivityId}
                    embedded
                    useFooterAssociateAction
                    registerAssociateAction={registerActivitiesAssociateAction}
                    registerAssociateCancelAction={registerActivitiesAssociateCancelAction}
                    onAssociationFlowChange={setIsActivitiesAssociationMode}
                    registerPickerFooterActions={registerActivityPickerFooterActions}
                    onClose={handleClose}
                    onSave={mode === 'create' ? undefined : persistAssociations}
                    onRefreshAssociations={refreshAssociations}
                    inheritParentActivities={inheritParentActivities}
                    setInheritParentActivities={setInheritParentActivities}
                    dividerColor={displayGoalColor}
                    goalColor={displayGoalColor}
                    goalTextColor={displayTextColor}
                    startInDiscovery={mode === 'create' && associatedActivities.length === 0 && associatedActivityGroups.length === 0}
                    onCreateActivity={handleCreateActivityFromActivities}
                    onCopyActivity={handleCopyActivityFromActivities}
                />
            </Suspense>
        );
    } else if (viewState === 'goal-options') {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <GoalOptionsView
                    goal={goal}
                    goalId={goalId}
                    rootId={rootId}
                    goalColor={displayGoalColor}
                    textColor={displayTextColor}
                    goalType={goalType}
                    treeData={treeData}
                    onGoalSelect={onGoalSelect}
                    setViewState={setViewState}
                    setIsEditing={setIsEditing}
                    onDelete={onDelete}
                    onSequencingChange={onSequencingChange}
                    onDeletePreviewChange={onDeletePreviewChange}
                    programScope={programScope}
                    registerFooterAction={setSubViewFooterAction}
                />
            </Suspense>
        );
    } else if (viewState === 'goal-notes') {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <GoalNotesView
                    rootId={rootId}
                    goalId={goalId}
                    hideComposer
                    readOnlyNotes={readOnlyNotes}
                    onEditReview={editLocked ? undefined : openReview}
                />
            </Suspense>
        );
    } else if (viewState === 'goal-review') {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <GoalReviewComposer
                    key={reviewNote?.id || 'new'}
                    rootId={rootId}
                    goal={goal}
                    goalId={goalId}
                    editingNote={reviewNote}
                    onDone={handleReviewSaved}
                    onCancel={finishReview}
                    canAddChild={canAddChildGoal}
                    deadlineContext={deadlineContextForGoal(goal, {
                        parent: deadlineParentGoal, children: goal?.children || [], level: levelConfig,
                    })}
                    registerFooterAction={editLocked ? undefined : setSubViewFooterAction}
                />
            </Suspense>
        );
    } else if (viewState === 'completion-note') {
        content = (
            <Suspense fallback={<div aria-busy="true" />}>
                <GoalCompletionNoteComposer
                    rootId={rootId}
                    goalId={goalId}
                    onDone={() => setViewState('goal')}
                    registerFooterAction={setSubViewFooterAction}
                />
            </Suspense>
        );
    } else if (viewState === 'goal-timeline') {
        content = (
            <Suspense fallback={<LoadingState label="Loading timeline…" />}>
                <GoalActivityHeatmap
                    key={goalId}
                    rootId={rootId}
                    goalId={goalId}
                    goal={goal}
                    snapshotEntries={readOnly ? readOnlyTimelineEntries : null}
                    onExplore={onTimelineExplore}
                />
            </Suspense>
        );
    } else {
        content = renderGoalContent();
    }

    const shouldShowPersistentHeader = (viewState === 'goal' || viewState === 'goal-review' || viewState === 'completion-note' || viewState === 'goal-options' || viewState === 'goal-notes' || viewState === 'goal-timeline' || viewState === 'goal-activities' || viewState === 'complete-confirm' || viewState === 'uncomplete-confirm');
    if (shouldShowPersistentHeader) {
        const headerTabs = mode === 'create' ? (
            <GoalCreateStepper
                activeStep={createStep}
                onStepSelect={createFlow.goToStep}
                errorSteps={createFlow.errorSteps}
                goalColor={displayGoalColor}
                goalTextColor={displayTextColor}
                stepIndicators={{
                    details: Boolean(name?.trim()),
                    activities: associatedActivities.length > 0 || associatedActivityGroups.length > 0 || inheritParentActivities,
                    completion: completionCondition !== 'manual',
                    sequence: Boolean(draftSequence?.stepIds?.length >= 2),
                }}
            />
        ) : (
            <ViewToggleTabs
                items={[
                    { value: 'goal', label: 'Details' },
                    ...(!readOnly || Array.isArray(readOnlyTimelineEntries) ? [{ value: 'goal-timeline', label: 'Timeline' }] : []),
                    { value: 'goal-activities', label: 'Activities' },
                    { value: 'goal-notes', label: 'Notes' },
                ]}
                value={viewState}
                onChange={handleGoalViewNavigation}
                ariaLabel="Goal detail views"
                className={styles.goalViewTabs}
                style={{
                    '--view-toggle-panel-bg': 'var(--color-bg-surface)',
                }}
            />
        );

        content = (
            <>
                <GoalHeader
                    mode={mode}
                    name={name}
                    goal={goalForSmart}
                    goalType={goalType}
                    goalColor={displayGoalColor}
                    goalSecondaryColor={isCompleted || goalIsSmart ? displayGoalSecondaryColor : null}
                    goalIcon={resolvedGoalIcon}
                    goalIsSmart={goalIsSmart}
                    onIconClick={isEditing && !editLocked && viewState === 'goal' ? handleOpenIconPicker : null}
                    isIconPickerOpen={isIconPickerOpen}
                    parentGoal={parentGoal}
                    parentGoalColor={parentGoal ? getGoalColor(parentGoal) : null}
                    parentGoalSecondaryColor={parentGoal ? getGoalSecondaryColor(parentGoal) : null}
                    parentGoalIcon={parentGoal ? getGoalIcon(parentGoal) : null}
                    parentGoalIsSmart={Boolean(parentGoal && (parentGoal.is_smart || parentGoal.attributes?.is_smart))}
                    onClose={handleClose}
                    onCollapse={onMobileCollapse}
                    deadline={deadline}
                    goalStatus={goalStatus}
                    isCompleted={isCompleted}
                    completedAt={localCompletedAt || goal?.attributes?.completed_at || goal?.completed_at}
                    headerTabs={headerTabs}
                    headerRef={goalHeaderRef}
                />
                <div
                    className={styles.afterHeaderContent}
                    style={{ '--goal-detail-sticky-offset': `${goalHeaderStickyOffset}px` }}
                >
                    {content}
                </div>
            </>
        );
    }

    const showGoalNoteComposer = !editLocked
        && viewState === 'goal-notes'
        && mode !== 'create'
        && Boolean(rootId && goalId)
        && !['complete-confirm', 'uncomplete-confirm'].includes(viewState);
    const showCreateFooter = viewState === 'goal'
        && mode === 'create'
        && isEditing
        && !isIconPickerOpen;
    const showEditFooter = viewState === 'goal'
        && mode !== 'create'
        && !editLocked
        && isEditing
        && !isIconPickerOpen;
    const showIconPickerFooter = isIconPickerOpen;
    const showDetailFooter = viewState === 'goal'
        && mode !== 'create'
        && !editLocked
        && !isEditing;
    const showActivitiesFooter = viewState === 'goal-activities'
        && !editLocked
        && Boolean(activitiesAssociateAction);
    const showCompletionConfirmFooter = (viewState === 'complete-confirm' || viewState === 'uncomplete-confirm')
        && mode !== 'create'
        && !editLocked;
    const showOptionsFooter = (viewState === 'goal-options' || viewState === 'goal-review' || viewState === 'completion-note')
        && mode !== 'create'
        && !editLocked;
    const completionConfirmAccentColor = viewState === 'uncomplete-confirm' ? completedColor : goalColor;
    const completionConfirmTextColor = viewState === 'uncomplete-confirm' ? completedTextColor : textColor;
    const isAssociationFlowActive = isActivitiesAssociationMode;
    const footerContent = (
        <GoalDetailModalFooter
            showGoalNoteComposer={showGoalNoteComposer}
            handleQuickGoalNote={handleQuickGoalNote}
            rootId={rootId}
            showCreateFooter={showCreateFooter}
            showIconPickerFooter={showIconPickerFooter}
            onCancelIconPicker={handleCancelIconPicker}
            onApplyIconPicker={handleApplyIconPicker}
            createStep={createStep}
            onCreateStepChange={createFlow.goToStep}
            createNextAction={createFlow.canChain ? createFlow.nextAction : 'done'}
            isCreating={createFlow.isCreating}
            createStepHasContent={
                createStep === 1
                    ? (associatedActivities.length > 0 || associatedActivityGroups.length > 0 || inheritParentActivities)
                    : createStep === 2
                        ? completionCondition !== 'manual'
                        : true
            }
            showEditFooter={showEditFooter}
            handleCancel={handleCancel}
            handleSave={handleSave}
            displayGoalColor={displayGoalColor}
            displayTextColor={displayTextColor}
            showActivitiesFooter={showActivitiesFooter}
            showCompletionConfirmFooter={showCompletionConfirmFooter}
            isUncompletionConfirm={viewState === 'uncomplete-confirm'}
            completionConfirmAccentColor={completionConfirmAccentColor}
            completionConfirmTextColor={completionConfirmTextColor}
            onCancelCompletionConfirm={() => setViewState('goal')}
            onConfirmCompletion={() => handleCompletionConfirm(
                completionPreviewDate, completionNoteDraft, sequenceChoice.completionOptions, completionAttachments.payload(),
            )}
            confirmCompletionBlocked={completionAttachments.isBusy ? completionAttachments.busyReason : ''}
            onConfirmUncompletion={() => handleUncompletionConfirm(sequenceChoice.uncompletionOptions)}
            isAssociationFlowActive={isAssociationFlowActive}
            activityPickerFooterActions={activityPickerFooterActions}
            handleCancelActivitiesFlow={handleCancelActivitiesFlow}
            activitiesAssociateAction={activitiesAssociateAction}
            showOptionsFooter={showOptionsFooter}
            onCancelOptions={viewState === 'goal-review' ? finishReview : () => handleGoalViewNavigation('goal')}
            optionsFooterAction={['goal-options', 'goal-review', 'completion-note'].includes(viewState) ? subViewFooterAction : null}
            showDetailFooter={showDetailFooter}
            handleEditDetails={handleEditDetails}
            handleGoalViewNavigation={handleGoalViewNavigation}
            canAddChildGoal={canAddChildGoal}
            handleAddChildGoal={handleAddChildGoal}
            onToggleCompletion={onToggleCompletion}
            handleCompletionFooterClick={handleCompletionFooterClick}
            completionFooterState={completionFooterState}
            isCompleted={isCompleted}
            isPaused={isPaused}
            completedColor={completedColor}
            completedSecondaryColor={completedSecondaryColor}
            displayGoalSecondaryColor={displayGoalSecondaryColor}
            completedTextColor={completedTextColor}
        />
    );

    const activityBuilderModal = isActivityBuilderOpen ? (
        <Suspense fallback={<div aria-busy="true" />}>
            <InlineActivityBuilder
                rootId={rootId}
                goalId={goalId}
                activityGroups={activityGroups}
                activityTemplate={activityBuilderTemplate}
                onSuccess={async (newActivity) => {
                    if (newActivity && newActivity.id) {
                        const attachment = await attachInlineCreatedActivity(newActivity);
                        if (goalId && !attachment.associatedImmediately) {
                            notify.error(`Created "${newActivity.name}", but could not associate it with this goal.`);
                        }
                    }
                }}
                onCancel={() => {
                    setActivityBuilderTemplate(null);
                    setIsActivityBuilderOpen(false);
                    setViewState(activityBuilderReturnView);
                }}
            />
        </Suspense>
    ) : null;
    const discardPrompt = mode === 'create' ? <ConfirmationModal layer="top" {...createFlow.discard} /> : null;
    if (displayMode === 'panel') {
        return (
            <>
                <div className={`${styles.panelContainer} ${readOnly ? styles.readOnlySurface : ''}`} data-tour="goal-detail">
                    <div className={styles.panelContent} ref={contentScrollRef}>
                        {content}
                    </div>
                    {footerContent && (
                        <div className={styles.panelNoteComposer}>
                            {footerContent}
                        </div>
                    )}
                </div>
                {activityBuilderModal}
                {discardPrompt}
            </>
        );
    }

    const modalMarkup = (
        <ModalBackdrop
            className={`${styles.modalOverlay} ${overlayClassName}`}
            onClose={handleClose}
        >
            <div
                role="dialog"
                aria-modal="true"
                data-parity-surface="modal"
                aria-label={mode === 'create' ? 'New goal' : (goal?.attributes?.name || goal?.name || name || 'Goal details')}
                onClick={(e) => e.stopPropagation()}
                className={`${styles.modalContent} ${readOnly ? styles.readOnlySurface : ''}`}
                style={{ '--goal-detail-accent': displayGoalColor }}
            >
                <div className={styles.modalScrollArea} ref={contentScrollRef} data-tour="goal-detail">
                    {content}
                </div>
                {footerContent && (
                    <div className={styles.modalNoteComposer}>
                        {footerContent}
                    </div>
                )}
            </div>
            {activityBuilderModal}
        </ModalBackdrop>
    );

    return (
        <>
            <GoalDetailModalPortal portalTarget={portalTarget}>{modalMarkup}</GoalDetailModalPortal>
            {discardPrompt}
        </>
    );
}

export default GoalDetailModalRenderSurface;
