import React, { Suspense } from 'react';
import { lazyWithRetry } from '../utils/lazyWithRetry';
const GoalDetailModal = lazyWithRetry(() => import('./ConnectedGoalDetailModal'), 'components/ConnectedGoalDetailModal');
import './Sidebar.css';
import LoadingState from './common/LoadingState';
import Button from './atoms/Button';
import styles from './Sidebar.module.css';

/**
 * Sidebar Component
 * 
 * Displays details for the selected goal in the fractal tree.
 * Uses GoalDetailModal in panel mode for a standardized editing experience.
 * 
 * NOTE: Sessions are NO LONGER displayed in the goal tree sidebar.
 * They are managed separately via the /sessions page.
 */
const Sidebar = ({
    selectedNode,
    selectedRootId,
    onClose,
    onUpdate,
    onDelete,
    onAddChild,
    onAddSession,
    onToggleCompletion,
    onGoalSelect,
    // Data props needed for enhanced features
    treeData,
    sessions = [],
    evidenceGoalIds = null,
    activityDefinitions = [],
    activityGroups = [],
    programs = [],
    onMobileCollapse
}) => {

    // Handler for GoalDetailModal - bridges to the Sidebar's onUpdate prop
    const handleGoalUpdate = (goalId, updates) => {
        onUpdate(updates);
    };

    // Default View (No Node Selected)
    if (!selectedNode) {
        return (
            <div className={`inspector-empty-state ${styles.inlineBlock1}`}>
                <h2 className="inspector-title">Inspector</h2>
                <p>Select a Goal in the graph to view details.</p>
                {selectedRootId ? (
                    <Button unstyled
                        className="session-btn w-100 mt-20"
                        onClick={onAddSession}
                    >
                        + Create New Session
                    </Button>
                ) : (
                    <p className="select-hint">Select a Fractal Tree from the main view first.</p>
                )}
            </div>
        );
    }

    // Goal View - Use GoalDetailModal in Panel Mode
    return (
        <Suspense fallback={<LoadingState label="Loading goal details…" />}>
            <GoalDetailModal
                isOpen={true}
                onClose={onClose}
                goal={selectedNode}
                onUpdate={handleGoalUpdate}
                activityDefinitions={activityDefinitions}
                onToggleCompletion={onToggleCompletion}
                onAddChild={onAddChild}
                onDelete={onDelete}
                sessions={sessions}
                evidenceGoalIds={evidenceGoalIds}
                rootId={selectedRootId}
                treeData={treeData}
                displayMode="panel"
                programs={programs}
                activityGroups={activityGroups}
                onGoalSelect={onGoalSelect}
                onMobileCollapse={onMobileCollapse}
            />
        </Suspense>
    );
};

export default Sidebar;
