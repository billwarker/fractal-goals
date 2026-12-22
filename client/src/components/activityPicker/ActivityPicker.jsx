import React, { useCallback, useEffect, useMemo, useState } from 'react';

import Button from '../atoms/Button';
import Input from '../atoms/Input';
import PanelFooter from '../atoms/PanelFooter';
import ActivityPickerHeader from './ActivityPickerHeader';
import { ActivityPickerActivityRow, ActivityPickerGroupCard } from './ActivityPickerRows';
import {
    ROOT_KEY,
    buildActivityPickerModel,
    formatActivityPickerSelectionSummary,
    getCreateFromSearchState,
    isActivityPickerEmpty,
    resolveActivityPickerBrowseState,
    toSelectionSet,
    toggleActivitySelection,
    toggleGroupSelection,
} from './activityPickerUtils';
import styles from './ActivityPicker.module.css';

const COPY_MODE = 'copy', PICK_MODE = 'pick';
function ActivityPicker({
    activities = [],
    activityGroups = [],
    title = 'Select Activity',
    searchPlaceholder = 'Search activities...',
    itemLabelSingular = 'activity',
    itemLabelPlural = 'activities',
    ungroupedLabel = 'Ungrouped',
    emptyState = null,
    selectionMode = 'multiple',
    selectedActivityIds = [],
    selectedGroupIds = [],
    initialBrowseGroupId = null,
    allowActivitySelection = true,
    allowGroupSelection = false,
    allowCreateActivity = false,
    allowCopyActivity = false,
    allowCreateGroup = false,
    createActionLabel = '+ Create New Activity Definition',
    copyActionLabel = '+ Copy Existing Activity Definition',
    cancelCopyActionLabel = 'Cancel Copy Mode',
    copyModeDescription = 'select an existing activity definition to duplicate into a new one.',
    closeOnSelect = false,
    showHeader = true,
    showFooter = true,
    showSearch = true,
    showCloseButton = true,
    showPrimaryActions = true,
    variant = 'panel',
    confirmLabel = 'Apply',
    cancelLabel = 'Cancel',
    clearLabel = 'Clear',
    groupSelectionLabel = 'Link Group',
    groupSelectedLabel = 'Linked',
    counts = {},
    extraSelectedCount = 0,
    onClearExtra,
    onChange,
    onConfirm,
    onCancel,
    onClose,
    onCreateActivity,
    onCopyActivity,
    canCopyActivity,
    onCreateGroup,
    extraActions = null, headerLeading = null, headerActions = null,
    collapsible = false, minimized = undefined, onMinimizedChange = null,
    renderActivityDetails = null,
    flatActivityList = false,
    registerFooterActions,
}) {
    const [pendingActivityIds, setPendingActivityIds] = useState(() => toSelectionSet(selectedActivityIds));
    const [pendingGroupIds, setPendingGroupIds] = useState(() => toSelectionSet(selectedGroupIds));
    const [activeActivityIds, activeGroupIds] = [pendingActivityIds, pendingGroupIds];
    const [manualBrowseGroupId, setManualBrowseGroupId] = useState(undefined);
    const [searchText, setSearchText] = useState('');
    const [pickerMode, setPickerMode] = useState(PICK_MODE);
    const [uncontrolledMinimized, setUncontrolledMinimized] = useState(false);
    const isMinimized = minimized !== undefined ? Boolean(minimized) : uncontrolledMinimized;
    const handleToggleMinimized = () => {
        if (minimized === undefined) setUncontrolledMinimized(!isMinimized);
        onMinimizedChange?.(!isMinimized);
    };

    const isSingleSelect = selectionMode === 'single';
    const isCopyMode = allowCopyActivity && pickerMode === COPY_MODE;

    const model = useMemo(
        () => buildActivityPickerModel(activities, activityGroups),
        [activities, activityGroups]
    );
    const { browseGroupId, currentGroups, currentActivities, rootUngroupedActivities } = resolveActivityPickerBrowseState(
        model, { flatActivityList, manualBrowseGroupId, initialBrowseGroupId }
    );

    const selectedActivities = useMemo(
        () => model.activities.filter((activity) => activeActivityIds.has(activity.id)),
        [model.activities, activeActivityIds]
    );

    const selectedGroups = useMemo(
        () => model.activityGroups.filter((group) => activeGroupIds.has(group.id)),
        [model.activityGroups, activeGroupIds]
    );

    const publishChange = useCallback((activityIds, groupIds) => {
        onChange?.({
            activityIds: [...activityIds],
            groupIds: [...groupIds],
            activities: model.activities.filter((activity) => activityIds.has(activity.id)),
            groups: model.activityGroups.filter((group) => groupIds.has(group.id)),
        });
    }, [model.activities, model.activityGroups, onChange]);

    const toggleActivity = (activity) => {
        if (!allowActivitySelection || !activity?.id) return;
        if (isCopyMode) {
            onCopyActivity?.(activity);
            return;
        }

        const nextActivityIds = toggleActivitySelection(activeActivityIds, activity.id, isSingleSelect);
        setPendingActivityIds(nextActivityIds);
        publishChange(nextActivityIds, activeGroupIds);

        if (closeOnSelect) {
            onConfirm?.({
                activityIds: [...nextActivityIds],
                groupIds: [...activeGroupIds],
                activities: model.activities.filter((item) => nextActivityIds.has(item.id)),
                groups: selectedGroups,
            });
            onClose?.();
        }
    };

    const toggleGroup = (group) => {
        if (!allowGroupSelection || !group?.id) return;
        const { groupIds: nextGroupIds, activityIds: nextActivityIds } = toggleGroupSelection({
            groupIds: activeGroupIds,
            activityIds: activeActivityIds,
            groupId: group.id,
            getActivityIdsForGroup: model.getActivityIdsForGroup,
        });

        setPendingGroupIds(nextGroupIds); setPendingActivityIds(nextActivityIds);
        publishChange(nextActivityIds, nextGroupIds);
    };

    const handleClear = useCallback(() => {
        const empty = new Set();
        setPendingActivityIds(empty); setPendingGroupIds(empty);
        onClearExtra?.();
        publishChange(empty, empty);
    }, [onClearExtra, publishChange]);

    const handleConfirm = useCallback(() => {
        onConfirm?.({
            activityIds: [...activeActivityIds],
            groupIds: [...activeGroupIds],
            activities: selectedActivities,
            groups: selectedGroups,
        });
    }, [onConfirm, activeActivityIds, activeGroupIds, selectedActivities, selectedGroups]);

    const handleToggleCopyMode = useCallback(() => {
        setPickerMode((mode) => (mode === COPY_MODE ? PICK_MODE : COPY_MODE));
    }, []);

    const handleBack = () => {
        const parentId = model.normalizedGroupMap[browseGroupId]?.normalized_parent_id;
        setManualBrowseGroupId(parentId && parentId !== ROOT_KEY ? parentId : null);
    };

    const query = searchText.trim().toLowerCase();
    const isSearching = query.length > 0;
    const currentGroup = browseGroupId ? model.normalizedGroupMap[browseGroupId] : null;
    const searchResults = useMemo(() => {
        if (!isSearching) return [];
        return model.searchActivities(query);
    }, [isSearching, model, query]);

    const canCreateFromSearch = allowCreateActivity && !isCopyMode && Boolean(onCreateActivity);
    const createFromSearch = useMemo(() => (
        canCreateFromSearch && isSearching
            ? getCreateFromSearchState({ searchText, results: searchResults, allActivities: model.activities })
            : { seedName: '', mode: 'none' }
    ), [canCreateFromSearch, isSearching, model.activities, searchResults, searchText]);

    const handleCreateFromSearch = () => {
        if (createFromSearch.mode === 'none') return;
        onCreateActivity({ name: createFromSearch.seedName });
    };

    const handleCreateActivityClick = () => {
        if (createFromSearch.mode !== 'none') {
            handleCreateFromSearch();
            return;
        }
        onCreateActivity?.();
    };

    const handleSearchKeyDown = (event) => {
        if (event.key !== 'Enter' || event.nativeEvent?.isComposing) return;
        if (createFromSearch.mode === 'empty') {
            event.preventDefault();
            handleCreateFromSearch();
        } else if (searchResults.length === 1) {
            event.preventDefault();
            toggleActivity(searchResults[0]);
        }
    };

    const totalSelected = activeActivityIds.size + activeGroupIds.size + extraSelectedCount;
    const selectedSummary = extraSelectedCount > 0
        ? (totalSelected === 0 ? 'None selected' : `${totalSelected} selected`)
        : formatActivityPickerSelectionSummary(
            activeActivityIds.size, activeGroupIds.size, itemLabelSingular, itemLabelPlural
        );

    useEffect(() => {
        if (!registerFooterActions) {
            return undefined;
        }

        registerFooterActions({
            selectedSummary,
            totalSelected,
            clearLabel,
            cancelLabel,
            confirmLabel: selectionMode === 'multiple'
                ? `${confirmLabel} (${selectedSummary})`
                : confirmLabel,
            canClear: totalSelected > 0,
            canConfirm: totalSelected > 0,
            onClear: handleClear,
            onCancel,
            onConfirm: handleConfirm,
        });

        return () => registerFooterActions(null);
    }, [
        cancelLabel,
        clearLabel,
        confirmLabel,
        handleClear,
        handleConfirm,
        onCancel,
        registerFooterActions,
        selectedSummary,
        selectionMode,
        totalSelected,
    ]);

    const displayTitle = currentGroup ? currentGroup.name : title;
    const subtitle = currentGroup
        ? model.getBreadcrumb(currentGroup.id).slice(0, -1).map((group) => group.name).join(' / ')
        : null;

    const renderActivity = (activity) => {
        if (isCopyMode && canCopyActivity?.(activity) === false) return null;
        const showBreadcrumb = (isSearching || flatActivityList) && activity.group_id;
        return (
            <ActivityPickerActivityRow
                key={activity.id}
                activity={activity}
                isSelected={activeActivityIds.has(activity.id)}
                isCopyMode={isCopyMode}
                isSingleSelect={isSingleSelect}
                breadcrumb={showBreadcrumb ? model.getBreadcrumb(activity.group_id).map((item) => item.name).join(' / ') : ''}
                count={counts.activitiesById?.[activity.id] ?? counts.activityCounts?.[activity.id]}
                details={renderActivityDetails?.(activity)}
                onToggle={toggleActivity}
            />
        );
    };

    const renderGroup = (group) => {
        const count = model.recursiveActivityCounts[group.id] || 0;
        if (count === 0) return null;
        return (
            <ActivityPickerGroupCard
                key={group.id}
                group={group}
                hasChildren={(model.childGroupsByParent[group.id] || []).length > 0}
                count={count}
                selectedCount={model.getActivityIdsForGroup(group.id).filter((activityId) => activeActivityIds.has(activityId)).length}
                isLinked={activeGroupIds.has(group.id)}
                itemLabelSingular={itemLabelSingular}
                itemLabelPlural={itemLabelPlural}
                allowGroupSelection={allowGroupSelection}
                groupSelectedLabel={groupSelectedLabel}
                groupSelectionLabel={groupSelectionLabel}
                onBrowse={setManualBrowseGroupId}
                onToggle={toggleGroup}
            />
        );
    };

    const showEmpty = isActivityPickerEmpty({
        isSearching,
        currentGroups,
        currentActivities,
        rootUngroupedActivities,
        recursiveActivityCounts: model.recursiveActivityCounts,
    });

    return (
        <div className={`${styles.picker} ${variant === 'panel' ? styles.panel : ''}`} data-parity-region="activity-picker">
            <div className={styles.stickyHeader}>
                {showHeader && (
                    <ActivityPickerHeader
                        headerLeading={headerLeading} headerActions={headerActions}
                        displayTitle={displayTitle} subtitle={subtitle}
                        isCopyMode={isCopyMode} copyModeDescription={copyModeDescription}
                        showBackButton={Boolean(browseGroupId)} onBack={handleBack}
                        collapsible={collapsible} isMinimized={isMinimized}
                        onToggleMinimized={handleToggleMinimized}
                        showCloseButton={showCloseButton} onClose={onClose}
                    />
                )}

                {showSearch && (
                    <Input
                        unstyled
                        className={styles.searchInput}
                        value={searchText}
                        onChange={(event) => setSearchText(event.target.value)}
                        onKeyDown={handleSearchKeyDown}
                        placeholder={searchPlaceholder}
                        aria-label={searchPlaceholder}
                    />
                )}
            </div>

            {(!isMinimized || isSearching) && (
            <div className={styles.body}>

                {isSearching ? (
                    <div className={styles.activityList}>
                        {searchResults.length > 0
                            ? searchResults.map(renderActivity)
                            : <div className={styles.emptyState}>No {itemLabelPlural} match "{searchText}"</div>}
                    </div>
                ) : (
                    <>
                        {currentGroups.length > 0 && (
                            <div className={styles.groupGrid}>
                                {currentGroups.map(renderGroup)}
                            </div>
                        )}

                        {currentActivities.length > 0 && (
                            <div className={styles.activityList}>
                                {currentGroups.length > 0 && (
                                    <div className={styles.sectionHeading}>{itemLabelPlural} in this group</div>
                                )}
                                {currentActivities.map(renderActivity)}
                            </div>
                        )}

                        {!browseGroupId && rootUngroupedActivities.length > 0 && (
                            <>
                                <div className={styles.sectionHeading}>{ungroupedLabel}</div>
                                <div className={styles.activityList}>
                                    {rootUngroupedActivities.map(renderActivity)}
                                </div>
                            </>
                        )}

                        {showEmpty && (
                            <div className={styles.emptyState}>
                                {emptyState || `No ${itemLabelPlural} found.`}
                            </div>
                        )}
                    </>
                )}
            </div>
            )}

            {(!isMinimized || isSearching) && showPrimaryActions && (allowCreateActivity || allowCopyActivity || allowCreateGroup || extraActions) && (
                <PanelFooter className={styles.primaryActionsFooter}>
                    <div className={styles.primaryActions}>
                        {allowCreateActivity && (
                            <Button unstyled type="button" className={styles.secondaryAction} onClick={handleCreateActivityClick}>
                                {createFromSearch.mode === 'none'
                                    ? createActionLabel
                                    : `${createActionLabel} "${createFromSearch.seedName}"`}
                            </Button>
                        )}
                        {allowCopyActivity && (
                            <Button
                                unstyled
                                type="button"
                                className={`${styles.secondaryAction} ${isCopyMode ? styles.secondaryActionActive : ''}`}
                                onClick={handleToggleCopyMode}
                            >
                                {isCopyMode ? cancelCopyActionLabel : copyActionLabel}
                            </Button>
                        )}
                        {allowCreateGroup && (
                            <Button unstyled type="button" className={styles.secondaryAction} onClick={() => onCreateGroup?.(createFromSearch.mode !== 'none' ? createFromSearch.seedName : undefined)}>
                                {createFromSearch.mode === 'none' ? '+ Create New Group' : `+ Create New Group "${createFromSearch.seedName}"`}
                            </Button>
                        )}
                        {extraActions}
                    </div>
                </PanelFooter>
            )}

            {(!isMinimized || isSearching) && showFooter && (
                <div className={styles.footer}>
                    <div className={styles.footerSummary}>{selectedSummary}</div>
                    <div className={styles.footerActions}>
                        <Button
                            unstyled
                            type="button"
                            className={styles.clearButton}
                            onClick={handleClear}
                            disabled={totalSelected === 0}
                        >
                            {clearLabel}
                        </Button>
                        {onCancel && (
                            <Button unstyled type="button" className={styles.cancelButton} onClick={onCancel}>
                                {cancelLabel}
                            </Button>
                        )}
                        <Button
                            unstyled
                            type="button"
                            className={styles.confirmButton}
                            onClick={handleConfirm}
                            disabled={totalSelected === 0}
                        >
                            {selectionMode === 'multiple' ? `${confirmLabel} (${totalSelected})` : confirmLabel}
                        </Button>
                    </div>
                </div>
            )}
        </div>
    );
}

export default ActivityPicker;
