import React, { useMemo, useState } from 'react';

import notify from '../../utils/notify';
import Button from '../atoms/Button';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import GoalHierarchySelector from '../goals/GoalHierarchySelector';

import styles from './ActivityAssociationModal.module.css';

/**
 * Modal for associating an activity with goals from the goal hierarchy.
 */
const ActivityAssociationModalContent = ({
    onClose,
    onAssociate,
    goals = [],
    initialActivityName = '',
    initialSelectedGoalIds = [],
    modalLayer = 'default',
    stackLevel = 0,
}) => {
    const [selectedGoalIds, setSelectedGoalIds] = useState(initialSelectedGoalIds);
    const initialGoalIds = useMemo(() => new Set(initialSelectedGoalIds), [initialSelectedGoalIds]);
    const selectedGoalIdSet = useMemo(() => new Set(selectedGoalIds), [selectedGoalIds]);

    const hasSelectionChanged = useMemo(() => {
        if (selectedGoalIdSet.size !== initialGoalIds.size) return true;
        for (const goalId of selectedGoalIdSet) {
            if (!initialGoalIds.has(goalId)) return true;
        }
        return false;
    }, [initialGoalIds, selectedGoalIdSet]);

    const blockedGoalRemovals = useMemo(() => {
        const removedGoalIds = [];
        for (const goalId of initialGoalIds) {
            if (!selectedGoalIdSet.has(goalId)) removedGoalIds.push(goalId);
        }

        return goals.filter((goal) => (
            removedGoalIds.includes(goal.id) && goal.completesOnActivity
        ));
    }, [goals, initialGoalIds, selectedGoalIdSet]);

    const canConfirm = hasSelectionChanged && blockedGoalRemovals.length === 0;

    const handleConfirm = async () => {
        if (blockedGoalRemovals.length > 0) {
            const goalNames = blockedGoalRemovals.map((goal) => `"${goal.name}"`).join(', ');
            notify.error(`These goals complete on this activity; change how they complete before unlinking it: ${goalNames}`);
            return;
        }

        if (!hasSelectionChanged) {
            return;
        }

        const saved = await onAssociate(selectedGoalIds);
        if (saved === false) return;
        onClose();
    };

    return (
        <Modal
            isOpen
            onClose={onClose}
            title={`Associate "${initialActivityName}"`}
            size="lg"
            layer={modalLayer}
            stackLevel={stackLevel}
        >
            <ModalBody>
                <GoalHierarchySelector
                    goals={goals}
                    selectedGoalIds={selectedGoalIds}
                    onSelectionChange={setSelectedGoalIds}
                    selectionMode="multiple"
                    searchPlaceholder="Search goals..."
                    emptyState="No goals available."
                    highlightSelectionAncestors
                    showAncestorControls={false}
                />
                {blockedGoalRemovals.length > 0 && (
                    <div className={styles.blockedHint}>
                        Change how these goals complete before unlinking: {blockedGoalRemovals.map((goal) => goal.name).join(', ')}
                    </div>
                )}
            </ModalBody>

            <ModalFooter className={styles.modalFooter}>
                <Button variant="secondary" className={styles.cancelButton} onClick={onClose}>Cancel</Button>
                <Button
                    variant="primary"
                    className={styles.confirmButton}
                    onClick={handleConfirm}
                    disabled={!canConfirm}
                >
                    {selectedGoalIds.length > 0
                        ? `Associate ${selectedGoalIds.length} Goal${selectedGoalIds.length !== 1 ? 's' : ''}`
                        : 'Save Associations'}
                </Button>
            </ModalFooter>
        </Modal>
    );
};

const ActivityAssociationModal = ({ isOpen, initialSelectedGoalIds = [], ...props }) => {
    if (!isOpen) return null;

    return (
        <ActivityAssociationModalContent
            {...props}
            initialSelectedGoalIds={initialSelectedGoalIds.map(String)}
        />
    );
};

export default ActivityAssociationModal;
