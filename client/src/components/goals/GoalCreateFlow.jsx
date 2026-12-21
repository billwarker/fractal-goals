import React, { Suspense } from 'react';

import { useTimezone } from '../../contexts/TimezoneContext';
import { getISOYMDInTimezone } from '../../utils/dateUtils';
import { deadlineContextForGoal, deadlineWarnings, describeDeadlineWarning } from '../../utils/goalDeadlineRules';
import { formatDueDate } from '../../utils/goalDueFormat';
import { getTypeDisplayName, getValidChildTypes } from '../../utils/goalHelpers';
import { isExecutionGoalType } from '../../utils/goalNodeModel';
import { lazyWithRetry } from '../../utils/lazyWithRetry';
import GoalIcon from '../atoms/GoalIcon';
import Input from '../atoms/Input';
import LoadingState from '../common/LoadingState';
import ViewToggleTabs from '../common/ViewToggleTabs';
import CompletionConditionEditor from '../goalDetail/CompletionConditionEditor';
import GoalCreateSequenceSection from './GoalCreateSequenceSection';
import styles from '../GoalDetailModal.module.css';

const ActivityAssociator = lazyWithRetry(
    () => import('../goalDetail/ActivityAssociator'),
    'components/goalDetail/ActivityAssociator',
);

const NEXT_ACTION_OPTIONS_BASE = [
    { value: 'done', label: 'Finish' },
    { value: 'sibling', label: 'Add next sibling' },
];

/**
 * Single-screen, 4-step sequential goal creation flow:
 * 0: Details (Name, Goal level, Description, Start date / Deadline)
 * 1: Activities (Embedded ActivityAssociator, opens directly in picker when empty)
 * 2: Completion (CompletionConditionEditor with inline catalog fallback)
 * 3: Sequence + Next action (Order with siblings, choose Finish / Add sibling / Add child)
 */
export default function GoalCreateFlow({
    step,
    onStepChange,
    nextAction,
    onNextActionChange,
    canChainCreate = false,
    rootId,
    goalType,
    goalColor,
    goalSecondaryColor,
    goalIcon,
    goalTextColor,
    goalIsSmart,
    getGoalColor,
    getGoalSecondaryColor,
    getGoalIcon,
    parentGoal,
    deadlineParentGoal,
    levelConfig,
    treeData,
    programScope,
    validChildTypes = [],
    onLevelChange,
    name,
    setName,
    description,
    setDescription,
    deadline,
    setDeadline,
    startedAt,
    setStartedAt,
    completionCondition,
    setCompletionCondition,
    conditionDraft,
    setConditionDraft,
    conditionErrors = {},
    activityDefinitions = [],
    activityGroups = [],
    setActivityGroups,
    associatedActivities = [],
    setAssociatedActivities,
    associatedActivityGroups = [],
    setAssociatedActivityGroups,
    inheritParentActivities = false,
    setInheritParentActivities,
    onCreateActivity,
    onCopyActivity,
    refreshAssociations,
    pickerMinimized = false,
    onPickerMinimizedChange = null,
    draftSequence,
    onDraftSequenceChange,
    errors = {},
}) {
    const { timezone } = useTimezone();
    const today = getISOYMDInTimezone(new Date(), timezone || 'UTC');
    const canCompleteViaChildren = getValidChildTypes(goalType).length > 0;
    const parentGoalId = parentGoal?.attributes?.id || parentGoal?.id || null;

    // Include directly associated activities plus activities belonging to any linked group (or its subgroups).
    const availableActivityIds = React.useMemo(() => {
        const ids = new Set((associatedActivities || []).map((activity) => String(activity.id)));
        const linkedGroupIds = new Set((associatedActivityGroups || []).map((group) => String(group.id)));
        if (linkedGroupIds.size > 0) {
            const expandedGroupIds = new Set(linkedGroupIds);
            const queue = [...linkedGroupIds];
            while (queue.length > 0) {
                const currentId = queue.shift();
                (activityGroups || []).forEach((group) => {
                    if (group.parent_id && String(group.parent_id) === currentId && !expandedGroupIds.has(String(group.id))) {
                        expandedGroupIds.add(String(group.id));
                        queue.push(String(group.id));
                    }
                });
            }
            (activityDefinitions || []).forEach((activity) => {
                if (activity.group_id && expandedGroupIds.has(String(activity.group_id))) {
                    ids.add(String(activity.id));
                }
            });
        }
        return Array.from(ids);
    }, [activityDefinitions, activityGroups, associatedActivities, associatedActivityGroups]);

    const deadlineIssues = deadlineWarnings(deadline, deadlineContextForGoal(
        { started_at: startedAt || today },
        { parent: deadlineParentGoal || parentGoal, children: [], level: levelConfig },
    ));

    const nextActionOptions = canCompleteViaChildren
        ? [...NEXT_ACTION_OPTIONS_BASE, { value: 'child', label: 'Add child goal' }]
        : NEXT_ACTION_OPTIONS_BASE;

    return (
        <div
            key={step}
            className={`${styles.editContainer} ${styles.createStepPanel}`}
            style={{ '--goal-edit-accent': goalColor }}
        >
            {step === 0 && (
                <>
                    <div className={styles.fieldGroup}>
                        <label className={`${styles.label} ${styles.labelPrimary}`} htmlFor="goal-name">
                            Name <span className={styles.requiredAsterisk} aria-hidden="true">*</span>
                        </label>
                        <Input
                            id="goal-name"
                            autoFocus
                            required
                            value={name}
                            onChange={(e) => setName(e.target.value)}
                            placeholder="What do you want to achieve?"
                            className={errors.name ? styles.inputError : ''}
                        />
                    </div>

                    {validChildTypes.length > 1 && onLevelChange ? (
                        <div className={styles.fieldGroup}>
                            <label className={`${styles.label} ${styles.labelPrimary}`}>
                                Goal level
                            </label>
                            <ViewToggleTabs
                                semantics="radio"
                                ariaLabel="Goal level"
                                value={goalType}
                                onChange={onLevelChange}
                                className={styles.createLevelTabs}
                                items={validChildTypes.map((type) => {
                                    const color = getGoalColor ? getGoalColor(type) : goalColor;
                                    const secondaryColor = getGoalSecondaryColor ? getGoalSecondaryColor(type) : null;
                                    const icon = getGoalIcon ? getGoalIcon(type) : 'circle';
                                    const label = getTypeDisplayName(type).replace(/\s+Goal$/, '');
                                    return {
                                        value: type,
                                        label: (
                                            <span className={styles.createLevelTabLabel}>
                                                <GoalIcon
                                                    shape={icon}
                                                    color={color}
                                                    secondaryColor={secondaryColor}
                                                    size={15}
                                                    className={styles.levelPickerIcon}
                                                />
                                                <span>{label}</span>
                                            </span>
                                        ),
                                    };
                                })}
                            />
                        </div>
                    ) : null}

                    <div className={styles.fieldGroup}>
                        <label className={`${styles.label} ${styles.labelPrimary}`} htmlFor="goal-description">
                            Description
                        </label>
                        <textarea
                            id="goal-description"
                            value={description}
                            onChange={(e) => setDescription(e.target.value)}
                            placeholder="Write your goal's description here."
                            rows={3}
                            className={styles.textarea}
                        />
                    </div>

                    <div className={styles.dateRow}>
                        <div className={styles.fieldGroup}>
                            <label className={`${styles.label} ${styles.labelPrimary}`} htmlFor="goal-started-at">
                                Start date
                            </label>
                            <Input
                                id="goal-started-at"
                                type="date"
                                value={startedAt}
                                onChange={(e) => setStartedAt(e.target.value)}
                                max={deadline || undefined}
                            />
                        </div>
                        {!isExecutionGoalType(goalType) && (
                            <div className={styles.fieldGroup}>
                                <label className={`${styles.label} ${styles.labelPrimary}`} htmlFor="goal-deadline">
                                    Deadline
                                </label>
                                <Input
                                    id="goal-deadline"
                                    type="date"
                                    value={deadline}
                                    onChange={(e) => setDeadline(e.target.value)}
                                    min={startedAt || undefined}
                                    aria-describedby={deadlineIssues.length ? 'goal-deadline-warnings' : undefined}
                                />
                            </div>
                        )}
                    </div>
                    <p className={styles.fieldHint}>Activity before the start date and after the deadline doesn’t count toward completion.</p>
                    {deadlineIssues.length > 0 ? (
                        <ul className={styles.deadlineWarnings} id="goal-deadline-warnings">
                            {deadlineIssues.map((warning) => (
                                <li key={warning.code}>{describeDeadlineWarning(warning, (iso) => formatDueDate(iso, deadline))}</li>
                            ))}
                        </ul>
                    ) : null}
                </>
            )}

            {step === 1 && (
                <Suspense fallback={<LoadingState label="Loading activities…" />}>
                    <ActivityAssociator
                        associatedActivities={associatedActivities}
                        setAssociatedActivities={setAssociatedActivities}
                        associatedActivityGroups={associatedActivityGroups}
                        setAssociatedActivityGroups={setAssociatedActivityGroups}
                        activityDefinitions={activityDefinitions}
                        activityGroups={activityGroups}
                        setActivityGroups={setActivityGroups}
                        rootId={rootId}
                        goalId={null}
                        parentGoalId={parentGoalId}
                        treeData={treeData}
                        goalName={name}
                        isEditing={true}
                        embedded
                        useFooterAssociateAction={false}
                        onRefreshAssociations={refreshAssociations}
                        inheritParentActivities={inheritParentActivities}
                        setInheritParentActivities={setInheritParentActivities}
                        dividerColor={goalColor}
                        goalColor={goalColor}
                        goalTextColor={goalTextColor}
                        alwaysShowDiscovery
                        pickerMinimized={pickerMinimized}
                        onPickerMinimizedChange={onPickerMinimizedChange}
                        onCreateActivity={onCreateActivity}
                        onCopyActivity={onCopyActivity}
                    />
                </Suspense>
            )}

            {step === 2 && (
                <div className={styles.fieldGroup}>
                    <label className={`${styles.label} ${styles.labelPrimary}`}>
                        How does this goal complete?
                    </label>
                    <CompletionConditionEditor
                        completionCondition={completionCondition}
                        onCompletionConditionChange={setCompletionCondition}
                        draft={conditionDraft}
                        onDraftChange={setConditionDraft}
                        activityDefinitions={activityDefinitions}
                        associatedActivityIds={availableActivityIds}
                        onBrowseActivities={() => onStepChange(1)}
                        goalName={name}
                        canCompleteViaChildren={canCompleteViaChildren}
                        errors={conditionErrors}
                        rootId={rootId}
                        goalId={null}
                    />
                </div>
            )}

            {step === 3 && (
                <>
                    {parentGoal ? (
                        <GoalCreateSequenceSection
                            treeData={treeData}
                            parentGoal={parentGoal}
                            goalType={goalType}
                            goalName={name}
                            goalColor={goalColor}
                            goalSecondaryColor={goalSecondaryColor}
                            goalIcon={goalIcon}
                            goalIsSmart={goalIsSmart}
                            draftSequence={draftSequence}
                            onDraftSequenceChange={onDraftSequenceChange}
                            programScope={programScope}
                        />
                    ) : null}

                    {canChainCreate ? (
                        <div className={styles.createNextSection}>
                            <label className={`${styles.label} ${styles.labelPrimary}`}>
                                After creating this goal
                            </label>
                            <ViewToggleTabs
                                semantics="radio"
                                ariaLabel="After creating this goal"
                                value={nextAction}
                                onChange={onNextActionChange}
                                className={styles.createLevelTabs}
                                items={nextActionOptions}
                            />
                            <div className={styles.optionsSectionHint}>
                                {nextAction === 'sibling'
                                    ? 'Creates this goal and immediately starts another sibling under the same parent.'
                                    : nextAction === 'child'
                                        ? 'Creates this goal, focuses it in the tree, and immediately starts a child goal beneath it.'
                                        : 'Creates this goal and returns to the parent goal details.'}
                            </div>
                        </div>
                    ) : null}
                </>
            )}
        </div>
    );
}
