import React from 'react';

import useIsMobile from '../../hooks/useIsMobile';
import useScopedSessionActivityOptions from '../../hooks/useScopedSessionActivityOptions';
import ActivitySelectorPanel from '../common/ActivitySelectorPanel';

export default function SessionSectionActivitySelector({
    activities,
    circuitDefinitions,
    activityGroups,
    activityGoalScope,
    onClose,
    onSelectActivity,
    onSelectCircuit,
    onCreateActivityDefinition,
    onCopyActivityDefinition,
    onCreateCircuitDefinition,
    onCopyCircuitDefinition,
    initialBrowseGroupId,
}) {
    const isMobile = useIsMobile();
    const { scopedActivities, scopedCircuitDefinitions } = useScopedSessionActivityOptions(
        activities, circuitDefinitions, activityGoalScope
    );

    return (
        <ActivitySelectorPanel
            activities={scopedActivities}
            circuits={scopedCircuitDefinitions}
            activityGroups={activityGroups}
            activityGoalScope={activityGoalScope}
            onClose={onClose}
            onSelectActivity={onSelectActivity}
            onSelectCircuit={onSelectCircuit}
            onCreateActivityDefinition={onCreateActivityDefinition}
            onCopyActivityDefinition={onCopyActivityDefinition}
            onCreateCircuitDefinition={onCreateCircuitDefinition}
            onCopyCircuitDefinition={onCopyCircuitDefinition}
            allowCreate
            allowCopy
            showTypeToggle
            selectionMode="single"
            closeOnSelect
            variant={isMobile ? 'modal' : 'panel'}
            allowGroupSelection={false}
            initialBrowseGroupId={initialBrowseGroupId}
        />
    );
}
