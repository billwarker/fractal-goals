import React, { useState } from 'react';

import { CopyIcon } from '../atoms/AppIcons';
import IconButton from '../atoms/IconButton';
import Tooltip from '../atoms/Tooltip';
import TrashIcon from '../atoms/TrashIcon';
import CatalogueUsageMetadata from '../activities/CatalogueUsageMetadata';
import DeleteConfirmModal from '../modals/DeleteConfirmModal';
import { useCircuitDefinitionMutations } from '../../hooks/useCircuitQueries';
import { logError } from '../../utils/logger';
import { prepareCircuitDefinitionCopy } from '../../utils/circuitDefinition';
import CircuitBuilderModal from './CircuitBuilderModal';
import CircuitActivityCard from './CircuitActivityCard';
import activityStyles from '../ActivityCard.module.css';
import styles from './CircuitDefinitionCard.module.css';


export default function CircuitDefinitionCard({ circuit, rootId, activities, activityGroups, onError }) {
    const [isEditing, setIsEditing] = useState(false);
    const [isDuplicating, setIsDuplicating] = useState(false);
    const [isConfirmingArchive, setIsConfirmingArchive] = useState(false);
    const { createMutation, updateMutation, archiveMutation } = useCircuitDefinitionMutations(rootId);

    const reportError = (message, error) => {
        logError(message, error);
        onError?.(error?.response?.data?.error || message);
    };

    const handleSave = async (payload) => {
        try {
            if (isDuplicating) {
                await createMutation.mutateAsync(payload);
            } else {
                await updateMutation.mutateAsync({ circuitId: circuit.id, data: payload });
            }
            setIsEditing(false);
            setIsDuplicating(false);
        } catch (error) {
            reportError(isDuplicating ? 'Failed to duplicate activity circuit' : 'Failed to update activity circuit', error);
        }
    };

    const handleDuplicate = () => {
        setIsDuplicating(true);
        setIsEditing(true);
    };

    const handleCloseEditor = () => {
        setIsEditing(false);
        setIsDuplicating(false);
    };

    const editableCircuit = isDuplicating ? prepareCircuitDefinitionCopy(circuit) : circuit;

    const handleArchive = async () => {
        try {
            await archiveMutation.mutateAsync(circuit.id);
            setIsConfirmingArchive(false);
        } catch (error) {
            reportError('Failed to archive activity circuit', error);
        }
    };

    return (
        <>
            <article
                className={`${activityStyles.card} ${styles.clickableCard}`}
                onClick={() => setIsEditing(true)}
            >
                <div>
                    <h3 className={activityStyles.cardName}>{circuit.name}</h3>
                    {circuit.description && <p className={activityStyles.description}>{circuit.description}</p>}
                    <CatalogueUsageMetadata summary={circuit.instantiation_summary} />
                    <div className={styles.definitionMetadata}>
                        <span>{circuit.slots?.length || 0} activit{circuit.slots?.length === 1 ? 'y' : 'ies'}</span>
                    </div>
                </div>
                <div className={styles.typeRow}>
                    <span className={`${activityStyles.indicator} ${styles.circuitIndicator}`}>Circuit</span>
                </div>
                <ol className={styles.slotList} aria-label="Circuit activities">
                    {(circuit.slots || []).map((slot) => (
                        <li key={slot.id}>
                            <CircuitActivityCard compact name={slot.activity?.name || 'Activity'} />
                        </li>
                    ))}
                </ol>
                <div className={activityStyles.actionList} onClick={(event) => event.stopPropagation()}>
                    <Tooltip label="Duplicate circuit" portal>
                        <IconButton
                            size="sm"
                            variant="subtle"
                            aria-label="Duplicate"
                            disabled={createMutation.isPending}
                            onClick={handleDuplicate}
                        >
                            <CopyIcon size={15} />
                        </IconButton>
                    </Tooltip>
                    <Tooltip label="Delete circuit" portal>
                        <IconButton
                            size="sm"
                            variant="subtle"
                            aria-label="Delete"
                            className={activityStyles.deleteAction}
                            onClick={() => setIsConfirmingArchive(true)}
                        >
                            <TrashIcon size={15} />
                        </IconButton>
                    </Tooltip>
                </div>
            </article>

            {isEditing && (
                <CircuitBuilderModal
                    isOpen
                    circuit={editableCircuit}
                    isCopy={isDuplicating}
                    activities={activities}
                    activityGroups={activityGroups}
                    onClose={handleCloseEditor}
                    onSave={handleSave}
                    isSaving={isDuplicating ? createMutation.isPending : updateMutation.isPending}
                />
            )}
            <DeleteConfirmModal
                isOpen={isConfirmingArchive}
                onClose={() => setIsConfirmingArchive(false)}
                onConfirm={handleArchive}
                title="Delete Activity Circuit"
                message={`Delete "${circuit.name}"? Historical runs and existing template references will remain available.`}
                confirmText="Delete Circuit"
            />
        </>
    );
}
