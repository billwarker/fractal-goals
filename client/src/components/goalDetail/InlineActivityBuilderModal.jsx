import React, { useMemo, useState } from 'react';
import { createPortal } from 'react-dom';

import { useActivities } from '../../contexts/ActivitiesContext';
import { useGoalLevels } from '../../contexts/GoalLevelsContext';
import { useFractalTree } from '../../hooks/useGoalQueries';
import Button from '../atoms/Button';
import ModalBackdrop from '../atoms/ModalBackdrop';
import ActivityBuilderForm from '../activityBuilder/ActivityBuilderForm';
import { flattenGoals } from '../activityBuilder/activityBuilderUtils';
import styles from '../GoalDetailModal.module.css';

function InlineActivityBuilderModal({ rootId, goalId = null, activityGroups = [], activityTemplate = null, onSuccess, onCancel }) {
    const { createActivity, updateActivity } = useActivities();
    const { getGoalColor, getGoalIcon } = useGoalLevels();
    const { data: currentFractal } = useFractalTree(rootId);
    const [draftName, setDraftName] = useState(activityTemplate?.name || '');

    const allGoals = useMemo(() => flattenGoals(currentFractal, null), [currentFractal]);

    const modalContent = (
        <ModalBackdrop className={styles.topLayerModalOverlay} onClose={onCancel}>
            <div className={styles.topLayerModalContent} onClick={(event) => event.stopPropagation()}>
                <div className={styles.activityBuilderHeader}>
                    <Button unstyled onClick={onCancel} className={styles.backButton} aria-label="Back">←</Button>
                    <h3 className={styles.inlineActivityTitle}>
                        {draftName.trim()
                            ? `${activityTemplate ? 'Copy Activity' : 'Create New Activity'}: ${draftName.trim()}`
                            : (activityTemplate ? 'Copy Activity' : 'Create New Activity')}
                    </h3>
                </div>
                <ActivityBuilderForm
                    key={activityTemplate?._builderKey || 'inline-create'}
                    allGoals={allGoals}
                    editingActivity={activityTemplate}
                    rootId={rootId}
                    activityGroups={activityGroups}
                    createActivity={createActivity}
                    updateActivity={updateActivity}
                    onSave={onSuccess}
                    onClose={onCancel}
                    getGoalColor={getGoalColor}
                    getGoalIcon={getGoalIcon}
                    onNameChange={setDraftName}
                    initialSelectedGoalIds={goalId ? [goalId] : []}
                    nestedModalLayer="top"
                />
            </div>
        </ModalBackdrop>
    );

    return createPortal(modalContent, document.body);
}

export default InlineActivityBuilderModal;
