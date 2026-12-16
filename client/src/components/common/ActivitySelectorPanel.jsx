import React, { useMemo, useState } from 'react';

import { ActivityPicker } from '../activityPicker';
import Button from '../atoms/Button';
import GoalIcon from '../atoms/GoalIcon';
import { getGoalScopeEmptyState } from '../../utils/sessionActivityScope';
import ViewToggleTabs from './ViewToggleTabs';
import styles from './ActivitySelectorPanel.module.css';


const SELECTOR_VIEWS = [
    { value: 'activities', label: 'Activities' },
    { value: 'circuits', label: 'Activity Circuits' },
];

function getCircuitTypeLabel(circuit) {
    return `Circuit • ${circuit.slots?.length || 0} activit${circuit.slots?.length === 1 ? 'y' : 'ies'}`;
}

function CircuitActivityList({ circuit }) {
    const slots = [...(circuit.slots || [])].sort(
        (first, second) => (first.sort_order || 0) - (second.sort_order || 0)
    );

    if (slots.length === 0) return null;

    return (
        <span
            className={styles.circuitActivityList}
            role="list"
            aria-label={`${circuit.name} activities`}
        >
            {slots.map((slot, index) => {
                const activity = slot.activity || {};
                return (
                    <span
                        key={slot.id || `${slot.activity_definition_id || 'activity'}-${index}`}
                        className={styles.circuitActivityItem}
                        role="listitem"
                    >
                        <span className={styles.circuitActivityName}>
                            {activity.name || slot.activity_name || 'Unavailable activity'}
                        </span>
                        {activity.description && (
                            <span className={styles.circuitActivityDescription}>
                                {activity.description}
                            </span>
                        )}
                    </span>
                );
            })}
        </span>
    );
}

// Inside the row's button, so it stays plain text; the title explains it on hover.
function InstanceLinkChip({ goalName }) {
    return (
        <span
            className={styles.instanceLinkChip}
            title={`Instances of this activity were linked to ${goalName} without linking the definition.`}
        >
            One-off link
        </span>
    );
}

function GoalScopeIndicator({ activityGoalScope }) {
    const scopedGoal = activityGoalScope?.goal;
    if (!scopedGoal) return null;

    return (
        <div className={styles.scopeBanner} role="status">
            <span className={styles.scopeIdentity}>
                <GoalIcon
                    shape={scopedGoal.scopePresentation?.icon || 'circle'}
                    color={scopedGoal.scopePresentation?.color || 'var(--color-brand-primary)'}
                    secondaryColor={scopedGoal.scopePresentation?.secondaryColor || 'var(--color-brand-secondary)'}
                    isSmart={scopedGoal.is_smart}
                    size={16}
                />
                <strong>{scopedGoal.name}</strong>
            </span>
            <span className={styles.scopeActions}>
                {activityGoalScope.isError && (
                    <Button type="button" size="sm" variant="secondary" onClick={activityGoalScope.onRetry}>
                        Retry
                    </Button>
                )}
                <Button
                    type="button"
                    className={styles.scopeClearButton}
                    unstyled
                    onClick={activityGoalScope.onClear}
                >
                    Clear scope
                </Button>
            </span>
        </div>
    );
}

export default function ActivitySelectorPanel({
    activities = [],
    circuits = [],
    activityGroups = [],
    onClose,
    onSelectActivity,
    onSelectCircuit,
    onSelectGroup,
    onCreateActivityDefinition,
    onCopyActivityDefinition,
    onCreateCircuitDefinition,
    onCopyCircuitDefinition,
    canCopyActivity,
    allowCreate = false,
    allowCopy = false,
    allowGroupSelection = false,
    closeOnSelect = false,
    selectionMode = 'single',
    showFooter = false,
    confirmLabel = 'Apply',
    variant = 'panel',
    initialBrowseGroupId = null,
    groupSelectionLabel = 'Use Group',
    groupSelectedLabel = 'Selected',
    title = 'Select Activity Group',
    searchPlaceholder = 'Search activities...',
    showTypeToggle = false,
    activityGoalScope = null,
}) {
    const [selectorView, setSelectorView] = useState('activities');
    const [pickedActivityIds, setPickedActivityIds] = useState([]);
    const [pickedCircuitIds, setPickedCircuitIds] = useState([]);
    const selectingCircuits = showTypeToggle && selectorView === 'circuits';
    const isMultiple = selectionMode === 'multiple';
    const useDeferredConfirm = showFooter || isMultiple;
    const circuitOptions = useMemo(() => (circuits || []).map((circuit) => ({
        ...circuit,
        selection_kind: 'circuit',
        type: getCircuitTypeLabel(circuit),
    })), [circuits]);
    const visibleItems = selectingCircuits ? circuitOptions : activities;
    const canCreateCurrentType = selectingCircuits
        ? Boolean(onCreateCircuitDefinition)
        : allowCreate;
    const canCopyCurrentType = selectingCircuits
        ? Boolean(onCopyCircuitDefinition)
        : allowCopy;
    const scopedGoal = activityGoalScope?.goal || null;
    const itemLabelPlural = selectingCircuits ? 'activity circuits' : 'activities';
    const instanceLinkedIds = activityGoalScope?.instanceLinkedIds;
    const renderInstanceLinkDetails = scopedGoal && instanceLinkedIds?.size
        ? (activity) => (instanceLinkedIds.has(String(activity.id))
            ? <InstanceLinkChip goalName={scopedGoal.name} />
            : null)
        : null;

    return (
        <ActivityPicker
            key={selectingCircuits ? 'circuits' : 'activities'}
            activities={visibleItems}
            activityGroups={activityGroups}
            title={showTypeToggle ? '' : title}
            searchPlaceholder={selectingCircuits ? 'Search activity circuits...' : searchPlaceholder}
            itemLabelSingular={selectingCircuits ? 'activity circuit' : 'activity'}
            itemLabelPlural={itemLabelPlural}
            ungroupedLabel={selectingCircuits ? 'Ungrouped Activity Circuits' : 'Ungrouped'}
            emptyState={getGoalScopeEmptyState(activityGoalScope, itemLabelPlural)}
            selectionMode={selectionMode}
            selectedActivityIds={useDeferredConfirm ? (selectingCircuits ? pickedCircuitIds : pickedActivityIds) : undefined}
            extraSelectedCount={useDeferredConfirm ? (selectingCircuits ? pickedActivityIds.length : pickedCircuitIds.length) : 0}
            onClearExtra={useDeferredConfirm ? () => {
                setPickedActivityIds([]);
                setPickedCircuitIds([]);
            } : undefined}
            allowActivitySelection
            allowGroupSelection={!selectingCircuits && (isMultiple || Boolean(onSelectGroup)) && allowGroupSelection}
            allowCreateActivity={canCreateCurrentType}
            allowCopyActivity={canCopyCurrentType}
            createActionLabel={selectingCircuits
                ? '+ Create New Activity Circuit'
                : '+ Create New Activity Definition'}
            copyActionLabel={selectingCircuits
                ? '+ Copy Existing Activity Circuit'
                : '+ Copy Existing Activity Definition'}
            copyModeDescription={selectingCircuits
                ? 'select an existing activity circuit to duplicate into a new one.'
                : 'select an existing activity definition to duplicate into a new one.'}
            closeOnSelect={useDeferredConfirm ? false : closeOnSelect}
            initialBrowseGroupId={selectingCircuits ? null : initialBrowseGroupId}
            groupSelectionLabel={groupSelectionLabel}
            groupSelectedLabel={groupSelectedLabel}
            confirmLabel={confirmLabel}
            showFooter={showFooter}
            variant={variant}
            flatActivityList={Boolean(scopedGoal)}
            onClose={onClose}
            onCancel={onClose}
            onCreateActivity={selectingCircuits ? onCreateCircuitDefinition : onCreateActivityDefinition}
            onCopyActivity={selectingCircuits ? onCopyCircuitDefinition : onCopyActivityDefinition}
            canCopyActivity={canCopyActivity}
            headerLeading={(showTypeToggle || scopedGoal) ? (
                <div className={`${styles.pickerHeaderLeading} ${scopedGoal ? styles.pickerHeaderLeadingScoped : ''}`}>
                    {showTypeToggle && (
                    <ViewToggleTabs
                        className={styles.typeToggle}
                        items={SELECTOR_VIEWS}
                        value={selectorView}
                        onChange={setSelectorView}
                        ariaLabel="Definition type"
                    />
                    )}
                    <GoalScopeIndicator activityGoalScope={activityGoalScope} />
                </div>
            ) : null}
            renderActivityDetails={selectingCircuits
                ? (circuit) => <CircuitActivityList circuit={circuit} />
                : renderInstanceLinkDetails}
            onConfirm={useDeferredConfirm ? ({ activityIds }) => {
                const finalActivityIds = selectingCircuits ? pickedActivityIds : activityIds;
                const finalCircuitIds = selectingCircuits ? activityIds : pickedCircuitIds;
                const activityById = new Map((activities || []).map((item) => [item.id, item]));
                const circuitById = new Map((circuits || []).map((item) => [item.id, item]));
                finalActivityIds.forEach((id) => {
                    const item = activityById.get(id);
                    if (item) onSelectActivity?.(item);
                });
                finalCircuitIds.forEach((id) => {
                    const item = circuitById.get(id);
                    if (item) onSelectCircuit?.(item);
                });
                onClose?.();
            } : undefined}
            onChange={useDeferredConfirm ? ({ activityIds }) => {
                if (selectingCircuits) {
                    setPickedCircuitIds(activityIds);
                    if (!isMultiple && activityIds.length > 0) setPickedActivityIds([]);
                } else {
                    setPickedActivityIds(activityIds);
                    if (!isMultiple && activityIds.length > 0) setPickedCircuitIds([]);
                }
            } : ({ activities: selectedActivities, groups: selectedGroups }) => {
                const group = selectedGroups[0];
                if (!selectingCircuits && group && onSelectGroup) {
                    onSelectGroup(group);
                    onClose?.();
                    return;
                }
                const activity = selectedActivities[0];
                if (!activity) return;
                if (selectingCircuits) {
                    onSelectCircuit?.(activity);
                    return;
                }
                onSelectActivity?.(activity);
            }}
        />
    );
}
