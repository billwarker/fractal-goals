import React, { Suspense } from 'react';

import DeleteSessionModal from '../sessions/DeleteSessionModal';
import SessionOptionsModal from './SessionOptionsModal';
import { lazyWithRetry } from '../../utils/lazyWithRetry';

const ActivityBuilder = lazyWithRetry(() => import('../ActivityBuilder'), 'components/ActivityBuilder');
const GoalDetailModal = lazyWithRetry(() => import('../ConnectedGoalDetailModal'), 'components/ConnectedGoalDetailModal');
const ActivityAssociationModal = lazyWithRetry(() => import('./ActivityAssociationModal'), 'components/sessionDetail/ActivityAssociationModal');

function SessionDetailModals({
    rootId,
    sessionId = null,
    activities,
    activityGroups = [],
    showDeleteConfirm,
    onCloseDeleteConfirm,
    onConfirmDelete,
    showBuilder,
    builderActivity,
    builderInitialGoalIds = [],
    builderScopeGroups = null,
    onCloseBuilder,
    onActivityCreated,
    selectedGoal,
    onCloseGoal,
    onUpdateGoal,
    onToggleGoalCompletion,
    onGoalAssociationsChanged,
    showAssociationModal,
    onCloseAssociationModal,
    associationContext,
    allAvailableGoals,
    onAssociateActivity,
    showOptionsModal,
    onCloseOptionsModal,
    sessionName,
    onCreateTemplate,
    onUpdateTemplate,
    templateOptions,
    onDuplicateSession,
    canDuplicateSession,
    onPauseResume,
    onDeleteSessionRequest,
    isPaused,
    isCompleted,
    isSavingTemplate,
    isDuplicatingSession,
}) {
    return (
        <>
            <DeleteSessionModal
                rootId={rootId}
                session={sessionId ? { id: sessionId } : null}
                isOpen={showDeleteConfirm}
                onClose={onCloseDeleteConfirm}
                onConfirm={() => {
                    onCloseDeleteConfirm();
                    onConfirmDelete();
                }}
                confirmText="Delete"
            />

            {showBuilder && (
                <Suspense fallback={null}>
                    <ActivityBuilder
                        isOpen={showBuilder}
                        onClose={onCloseBuilder}
                        editingActivity={builderActivity}
                        initialSelectedGoalIds={builderInitialGoalIds}
                        scopeGroups={builderScopeGroups}
                        rootId={rootId}
                        onSave={onActivityCreated}
                    />
                </Suspense>
            )}

            {!!selectedGoal && (
                <Suspense fallback={null}>
                    <GoalDetailModal
                        isOpen={Boolean(selectedGoal)}
                        onClose={onCloseGoal}
                        goal={selectedGoal}
                        onUpdate={onUpdateGoal}
                        onToggleCompletion={onToggleGoalCompletion}
                        activityDefinitions={activities}
                        activityGroups={activityGroups}
                        rootId={rootId}
                        onAssociationsChanged={onGoalAssociationsChanged}
                    />
                </Suspense>
            )}

            {showAssociationModal && (
                <Suspense fallback={null}>
                    <ActivityAssociationModal
                        key={`${associationContext?.activityDefinition?.id || 'none'}:${(associationContext?.initialSelectedGoalIds || []).join(',')}`}
                        isOpen={showAssociationModal}
                        onClose={onCloseAssociationModal}
                        onAssociate={onAssociateActivity}
                        initialActivityName={associationContext?.activityDefinition?.name}
                        initialSelectedGoalIds={associationContext?.initialSelectedGoalIds || []}
                        goals={allAvailableGoals}
                    />
                </Suspense>
            )}

            <SessionOptionsModal
                isOpen={showOptionsModal}
                onClose={onCloseOptionsModal}
                sessionName={sessionName}
                onCreateTemplate={onCreateTemplate}
                onUpdateTemplate={onUpdateTemplate}
                {...templateOptions}
                onDuplicateSession={onDuplicateSession}
                canDuplicateSession={canDuplicateSession}
                onPauseResume={onPauseResume}
                onDelete={onDeleteSessionRequest}
                isPaused={isPaused}
                isCompleted={isCompleted}
                isSavingTemplate={isSavingTemplate}
                isDuplicatingSession={isDuplicatingSession}
            />
        </>
    );
}

export default SessionDetailModals;
