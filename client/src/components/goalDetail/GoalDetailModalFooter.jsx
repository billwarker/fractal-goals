import { useSoftKeyboardVisible } from '../../hooks/useKeyboardAssist';
import Button from '../atoms/Button';
import SidePaneNotePanel from '../common/SidePaneNotePanel';
import styles from '../GoalDetailModal.module.css';

function FooterActions({ children, ...props }) {
    return (
        <div className={styles.completionFooterActions}>
            <div className={styles.completionFooterActionRow} {...props}>{children}</div>
        </div>
    );
}

function GoalDetailModalFooter({
    showGoalNoteComposer,
    handleQuickGoalNote,
    rootId,
    showCreateFooter,
    showIconPickerFooter = false,
    onCancelIconPicker,
    onApplyIconPicker,
    createStep = 0,
    onCreateStepChange,
    createNextAction = 'done',
    isCreating = false,
    createStepHasContent = true,
    showEditFooter,
    handleCancel,
    handleSave,
    displayGoalColor,
    displayTextColor,
    showCompletionConfirmFooter,
    isUncompletionConfirm,
    completionConfirmAccentColor,
    completionConfirmTextColor,
    onCancelCompletionConfirm,
    onConfirmCompletion,
    confirmCompletionBlocked = '',
    onConfirmUncompletion,
    showActivitiesFooter,
    isAssociationFlowActive,
    activityPickerFooterActions,
    handleCancelActivitiesFlow,
    activitiesAssociateAction,
    showOptionsFooter,
    onCancelOptions,
    optionsFooterAction,
    showDetailFooter,
    handleEditDetails,
    handleGoalViewNavigation,
    canAddChildGoal,
    handleAddChildGoal,
    onToggleCompletion,
    handleCompletionFooterClick,
    completionFooterState,
    isCompleted,
    isPaused,
    completedColor,
    completedSecondaryColor,
    displayGoalSecondaryColor,
    completedTextColor,
}) {
    // While the on-screen keyboard is up, the footer steps aside for the field being typed in (as on the
    // iPhone); the note composer is that field, so it stays.
    const keyboardVisible = useSoftKeyboardVisible();
    if (keyboardVisible && !showGoalNoteComposer) return null;
    const footerShellStyle = showCompletionConfirmFooter
        ? {
            '--completion-accent': completionConfirmAccentColor,
            '--completion-text': 'var(--color-text-primary)',
            '--completion-primary-text': completionConfirmTextColor,
        }
        : {
            '--completion-accent': displayGoalColor,
            '--completion-text': 'var(--color-text-primary)',
            '--completion-primary-text': displayTextColor,
        };

    const isLastCreateStep = createStep >= 3;
    const createPrimaryLabel = isCreating ? 'Creating…' : createNextAction === 'sibling'
        ? 'Create & Add Sibling'
        : createNextAction === 'child'
            ? 'Create & Add Child'
            : 'Create';
    const nextStepLabel = createStep === 0
        ? 'Next: Activities →'
        : createStep === 1
            ? (createStepHasContent ? 'Next: Completion →' : 'Skip →')
            : (createStepHasContent ? 'Next: Sequence →' : 'Skip →');

    return showGoalNoteComposer ? (
        <SidePaneNotePanel
            composerOnly
            onSubmit={handleQuickGoalNote}
            placeholder="Add a goal note..."
            rootId={rootId}
            className={styles.modalFooterComposer}
        />
    ) : showCreateFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            <FooterActions data-compact-row>
                <Button
                    unstyled
                    type="button"
                    disabled={isCreating}
                    onClick={createStep === 0 ? handleCancel : () => onCreateStepChange?.(createStep - 1)}
                    className={styles.completionFooterButton}
                >
                    {createStep === 0 ? 'Cancel' : '← Back'}
                </Button>
                {!isLastCreateStep ? (
                    <>
                        <Button
                            unstyled
                            type="button"
                            disabled={isCreating}
                            onClick={() => onCreateStepChange?.(createStep + 1)}
                            className={`${styles.completionFooterButton} ${styles.editFooterSaveButton}`}
                            aria-label={nextStepLabel}
                        >
                            {nextStepLabel === 'Skip →' ? nextStepLabel : (
                                <>
                                    <span className={styles.nextLabelFull}>{nextStepLabel}</span>
                                    <span className={styles.nextLabelCompact}>Next →</span>
                                </>
                            )}
                        </Button>
                        <Button
                            unstyled
                            type="button"
                            disabled={isCreating}
                            onClick={handleSave}
                            className={`${styles.completionFooterButton} ${styles.createFooterSubmitButton}`}
                        >
                            {isCreating ? 'Creating…' : 'Create'}
                        </Button>
                    </>
                ) : (
                    <Button
                        unstyled
                        type="button"
                        disabled={isCreating}
                        onClick={handleSave}
                        className={`${styles.completionFooterButton} ${styles.editFooterSaveButton} ${styles.createFooterSubmitButton}`}
                    >
                        {createPrimaryLabel}
                    </Button>
                )}
            </FooterActions>
        </div>
    ) : showEditFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            <FooterActions>
                <Button
                    unstyled
                    type="button"
                    onClick={handleCancel}
                    className={styles.completionFooterButton}
                >
                    Cancel
                </Button>
                <Button
                    unstyled
                    type="button"
                    onClick={handleSave}
                    className={`${styles.completionFooterButton} ${styles.editFooterSaveButton}`}
                >
                    Save
                </Button>
            </FooterActions>
        </div>
    ) : showCompletionConfirmFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            <FooterActions>
                <Button
                    unstyled
                    type="button"
                    onClick={onCancelCompletionConfirm}
                    className={styles.completionFooterButton}
                >
                    Cancel
                </Button>
                <Button
                    unstyled
                    type="button"
                    disabled={!isUncompletionConfirm && Boolean(confirmCompletionBlocked)}
                    title={!isUncompletionConfirm && confirmCompletionBlocked ? confirmCompletionBlocked : undefined}
                    onClick={isUncompletionConfirm ? onConfirmUncompletion : onConfirmCompletion}
                    className={`${styles.completionFooterButton} ${styles.editFooterSaveButton}`}
                >
                    {isUncompletionConfirm ? 'Mark Incomplete' : 'Complete Goal'}
                </Button>
            </FooterActions>
        </div>
    ) : showActivitiesFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            {isAssociationFlowActive && activityPickerFooterActions ? (
                <FooterActions data-compact-row>
                    <Button
                        unstyled
                        type="button"
                        onClick={activityPickerFooterActions.onCancel}
                        className={styles.completionFooterButton}
                    >
                        {activityPickerFooterActions.cancelLabel}
                    </Button>
                    <Button
                        unstyled
                        type="button"
                        onClick={activityPickerFooterActions.onClear}
                        className={styles.completionFooterButton}
                        disabled={!activityPickerFooterActions.canClear}
                    >
                        {activityPickerFooterActions.clearLabel}
                    </Button>
                    <Button
                        unstyled
                        type="button"
                        onClick={activityPickerFooterActions.onConfirm}
                        className={`${styles.completionFooterButton} ${styles.activitiesFooterConfirmButton}`}
                        disabled={!activityPickerFooterActions.canConfirm}
                    >
                        {activityPickerFooterActions.confirmLabel}
                    </Button>
                </FooterActions>
            ) : (
                <FooterActions>
                    <Button
                        unstyled
                        type="button"
                        onClick={isAssociationFlowActive ? handleCancelActivitiesFlow : activitiesAssociateAction}
                        className={styles.completionFooterButton}
                    >
                        {isAssociationFlowActive ? 'Cancel' : '+ Associate Activities'}
                    </Button>
                </FooterActions>
            )}
        </div>
    ) : showIconPickerFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            <FooterActions>
                <Button
                    unstyled
                    type="button"
                    onClick={onCancelIconPicker}
                    className={styles.completionFooterButton}
                >
                    Cancel
                </Button>
                <Button
                    unstyled
                    type="button"
                    onClick={onApplyIconPicker}
                    className={`${styles.completionFooterButton} ${styles.activitiesFooterConfirmButton}`}
                >
                    Use Shape
                </Button>
            </FooterActions>
        </div>
    ) : showOptionsFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            <FooterActions>
                <Button
                    unstyled
                    type="button"
                    onClick={onCancelOptions}
                    className={styles.completionFooterButton}
                >
                    Cancel
                </Button>
                {optionsFooterAction ? (
                    <Button
                        unstyled
                        type="button"
                        onClick={optionsFooterAction.onClick}
                        disabled={optionsFooterAction.disabled}
                        title={optionsFooterAction.title}
                        className={`${styles.completionFooterButton} ${optionsFooterAction.variant === 'danger' ? styles.footerDangerButton : styles.activitiesFooterConfirmButton}`}
                    >
                        {optionsFooterAction.label}
                    </Button>
                ) : null}
            </FooterActions>
        </div>
    ) : showDetailFooter ? (
        <div className={styles.completionFooter} style={footerShellStyle}>
            <FooterActions role="group" aria-label="Goal actions">
                <Button
                    unstyled
                    type="button"
                    onClick={handleEditDetails}
                    className={styles.completionFooterButton}
                >
                    Edit
                </Button>
                <Button
                    unstyled
                    type="button"
                    onClick={() => handleGoalViewNavigation('goal-options')}
                    className={styles.completionFooterButton}
                >
                    Options
                </Button>
                {canAddChildGoal && (
                    <Button
                        unstyled
                        type="button"
                        onClick={handleAddChildGoal}
                        className={styles.completionFooterButton}
                    >
                        + Add Child Goal
                    </Button>
                )}
                {onToggleCompletion && (
                    <Button
                        unstyled
                        type="button"
                        onClick={handleCompletionFooterClick}
                        disabled={!completionFooterState.canToggleCompletion}
                        className={`${styles.completionFooterButton} ${isCompleted ? styles.completionFooterDone : ''} ${isPaused ? styles.completionFooterPaused : ''}`}
                        style={{
                            '--completion-accent': isCompleted ? completedColor : displayGoalColor,
                            '--completion-secondary': isCompleted ? completedSecondaryColor : displayGoalSecondaryColor,
                            '--completion-text': isCompleted ? completedTextColor : 'var(--color-text-primary)',
                        }}
                    >
                        {completionFooterState.label}
                    </Button>
                )}
            </FooterActions>
        </div>
    ) : null;
}

export default GoalDetailModalFooter;
