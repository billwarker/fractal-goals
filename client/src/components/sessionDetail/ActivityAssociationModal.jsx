import React, { useMemo } from 'react';

import GoalPickerModal from '../goals/GoalPicker';

/**
 * Modal for associating an activity with goals from the goal hierarchy.
 * Thin wrapper over GoalPickerModal enforcing completion-condition unlink guards.
 */
const ActivityAssociationModal = ({
    isOpen,
    onClose,
    onAssociate,
    goals = [],
    initialActivityName = '',
    initialSelectedGoalIds = [],
    modalLayer = 'default',
    stackLevel = 0,
}) => {
    const normalizedInitialIds = useMemo(() => initialSelectedGoalIds.map(String), [initialSelectedGoalIds]);

    const validateSelection = (draftIds) => {
        const draftSet = new Set(draftIds.map(String));
        const blocked = goals.filter(
            (goal) => normalizedInitialIds.includes(String(goal.id))
                && !draftSet.has(String(goal.id))
                && goal.completesOnActivity
        );
        if (!blocked.length) return '';
        return `Change how these goals complete before unlinking: ${blocked.map((goal) => goal.name).join(', ')}`;
    };

    return (
        <GoalPickerModal
            variant="associate"
            isOpen={isOpen}
            onClose={onClose}
            title={`Associate "${initialActivityName}"`}
            goals={goals}
            selectedGoalIds={normalizedInitialIds}
            searchPlaceholder="Search goals..."
            emptyState="No goals available."
            showAncestorControls={false}
            showClear={false}
            requireChange
            validateSelection={validateSelection}
            layer={modalLayer}
            stackLevel={stackLevel}
            confirmLabel={(ids) => (ids.length > 0
                ? `Associate ${ids.length} Goal${ids.length !== 1 ? 's' : ''}`
                : 'Save Associations')}
            onConfirm={onAssociate}
        />
    );
};

export default ActivityAssociationModal;
