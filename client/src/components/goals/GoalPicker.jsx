import React, { useEffect, useMemo, useState } from 'react';

import Button from '../atoms/Button';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import { GoalPickerPanel } from './GoalPickerPanel';
import { VARIANT_DEFAULTS } from './goalPickerUtils';
import styles from './GoalPicker.module.css';

export { GoalPickerPanel };

/**
 * Unified goal-picker modal (variants: 'filter' | 'associate' | 'single').
 */
export function GoalPickerModal({
    isOpen,
    variant = 'associate',
    title = 'Select Goals',
    goals = [],
    selectedGoalIds = [],
    selectionMode,
    searchPlaceholder = 'Search goals...',
    emptyState = 'No goals available.',
    highlightSelectionAncestors,
    connectorHighlightMode,
    showGoalHighlightHalo,
    showAncestorControls,
    showClear,
    confirmLabel,
    requireChange = false,
    validateSelection,
    footerHint,
    layer = 'default',
    stackLevel = 0,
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
    const defaults = VARIANT_DEFAULTS[variant] || VARIANT_DEFAULTS.associate;
    const resolvedShowClear = showClear ?? defaults.showClear;
    const [draftGoalIds, setDraftGoalIds] = useState(() => selectedGoalIds.map(String));
    const [isConfirming, setIsConfirming] = useState(false);
    const [confirmError, setConfirmError] = useState('');

    useEffect(() => {
        if (!isOpen) return;
        // eslint-disable-next-line react-hooks/set-state-in-effect -- Opening creates a fresh draft transaction.
        setDraftGoalIds(selectedGoalIds.map(String));
        setConfirmError('');
    }, [isOpen, selectedGoalIds]);

    const hasChanged = useMemo(() => {
        if (!requireChange) return true;
        const initial = new Set(selectedGoalIds.map(String));
        const draft = new Set(draftGoalIds.map(String));
        if (initial.size !== draft.size) return true;
        for (const id of draft) {
            if (!initial.has(id)) return true;
        }
        return false;
    }, [draftGoalIds, requireChange, selectedGoalIds]);

    const validationMessage = useMemo(
        () => (validateSelection ? validateSelection(draftGoalIds) : ''),
        [draftGoalIds, validateSelection]
    );

    const canConfirm = !isConfirming && hasChanged && !validationMessage;

    const resolvedConfirmLabel = typeof confirmLabel === 'function'
        ? confirmLabel(draftGoalIds)
        : (confirmLabel || (variant === 'single' ? 'Select goal' : `Apply (${draftGoalIds.length})`));

    const handleConfirm = () => {
        if (!canConfirm) return;
        setConfirmError('');
        try {
            const result = onConfirm?.(draftGoalIds);
            if (result === false) return;
            if (!result || typeof result.then !== 'function') {
                onClose?.();
                return;
            }
            setIsConfirming(true);
            result.then((saved) => {
                if (saved !== false) onClose?.();
            }).catch((error) => {
                setConfirmError(error?.response?.data?.error || error?.message || 'Could not save selection.');
            }).finally(() => setIsConfirming(false));
        } catch (error) {
            setConfirmError(error?.response?.data?.error || error?.message || 'Could not save selection.');
            setIsConfirming(false);
        }
    };

    return (
        <Modal isOpen={isOpen} onClose={onClose} title={title} size="lg" layer={layer} stackLevel={stackLevel}>
            <ModalBody className={styles.body}>
                <GoalPickerPanel
                    variant={variant}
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
                {(validationMessage || confirmError) && (
                    <div role="alert" className={styles.error}>{validationMessage || confirmError}</div>
                )}
            </ModalBody>
            <ModalFooter className={styles.footer}>
                {footerHint && <div className={styles.footerHint}>{footerHint}</div>}
                {resolvedShowClear && (
                    <Button
                        unstyled
                        type="button"
                        className={styles.secondaryButton}
                        onClick={() => setDraftGoalIds([])}
                        disabled={isConfirming}
                    >
                        Clear
                    </Button>
                )}
                <Button unstyled type="button" className={styles.secondaryButton} onClick={onClose} disabled={isConfirming}>
                    Cancel
                </Button>
                <Button unstyled type="button" className={styles.primaryButton} onClick={handleConfirm} disabled={!canConfirm}>
                    {isConfirming ? 'Applying…' : resolvedConfirmLabel}
                </Button>
            </ModalFooter>
        </Modal>
    );
}

export default GoalPickerModal;
