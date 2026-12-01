import React, { useEffect, useState } from 'react';

import Button from '../atoms/Button';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import GoalHierarchySelector from './GoalHierarchySelector';
import styles from './GoalHierarchySelectionModal.module.css';

function GoalHierarchySelectionModal({
    isOpen,
    title = 'Select Goals',
    goals = [],
    selectedGoalIds = [],
    selectionMode = 'multiple',
    searchPlaceholder = 'Search goals...',
    emptyState = 'No goals available.',
    highlightSelectionAncestors = false,
    connectorHighlightMode,
    showGoalHighlightHalo = false,
    showAncestorControls = true,
    confirmLabel,
    onClose,
    onConfirm,
    getGoalDisabledReason,
    getGoalSelectionMeta,
    lockedGoalIds = [],
    lockedGoalLabel,
    lockedGoalLegend,
    initialHideCompletedGoals = false,
    scopeGoalIds = [],
    scopeLabel = '',
    scopeControlLabel = '',
    initialScopeEnabled = false,
}) {
    const [draftGoalIds, setDraftGoalIds] = useState(selectedGoalIds);
    const [isConfirming, setIsConfirming] = useState(false);
    const [confirmError, setConfirmError] = useState('');

    useEffect(() => {
        if (!isOpen) return;
        // eslint-disable-next-line react-hooks/set-state-in-effect -- Opening creates a fresh draft transaction.
        setDraftGoalIds(selectedGoalIds);
        setConfirmError('');
    }, [isOpen, selectedGoalIds]);

    const handleConfirm = () => {
        setConfirmError('');
        try {
            const result = onConfirm?.(draftGoalIds);
            if (!result || typeof result.then !== 'function') {
                onClose?.();
                return;
            }
            setIsConfirming(true);
            result.then(() => onClose?.()).catch((error) => {
                setConfirmError(error?.response?.data?.error || error?.message || 'Could not update session scope.');
            }).finally(() => setIsConfirming(false));
        } catch (error) {
            setConfirmError(error?.response?.data?.error || error?.message || 'Could not update session scope.');
            setIsConfirming(false);
        }
    };

    return (
        <Modal isOpen={isOpen} onClose={onClose} title={title} size="lg">
            <ModalBody className={styles.body}>
                <GoalHierarchySelector
                    goals={goals}
                    selectedGoalIds={draftGoalIds}
                    onSelectionChange={setDraftGoalIds}
                    selectionMode={selectionMode}
                    searchPlaceholder={searchPlaceholder}
                    emptyState={emptyState}
                    highlightSelectionAncestors={highlightSelectionAncestors}
                    connectorHighlightMode={connectorHighlightMode}
                    showGoalHighlightHalo={showGoalHighlightHalo}
                    showAncestorControls={showAncestorControls}
                    getGoalDisabledReason={getGoalDisabledReason}
                    getGoalSelectionMeta={getGoalSelectionMeta}
                    selectionDisabled={isConfirming}
                    lockedGoalIds={lockedGoalIds}
                    lockedGoalLabel={lockedGoalLabel}
                    lockedGoalLegend={lockedGoalLegend}
                    initialHideCompletedGoals={initialHideCompletedGoals}
                    scopeGoalIds={scopeGoalIds}
                    scopeLabel={scopeLabel}
                    scopeControlLabel={scopeControlLabel}
                    initialScopeEnabled={initialScopeEnabled}
                />
                {confirmError && <div role="alert" className={styles.error}>{confirmError}</div>}
            </ModalBody>
            <ModalFooter className={styles.footer}>
                <Button
                    unstyled
                    type="button"
                    className={styles.secondaryButton}
                    onClick={() => setDraftGoalIds([])}
                    disabled={isConfirming}
                >
                    Clear
                </Button>
                <Button unstyled type="button" className={styles.secondaryButton} onClick={onClose} disabled={isConfirming}>
                    Cancel
                </Button>
                <Button unstyled type="button" className={styles.primaryButton} onClick={handleConfirm} disabled={isConfirming}>
                    {isConfirming ? 'Applying…' : (confirmLabel || `Apply (${draftGoalIds.length})`)}
                </Button>
            </ModalFooter>
        </Modal>
    );
}

export default GoalHierarchySelectionModal;
