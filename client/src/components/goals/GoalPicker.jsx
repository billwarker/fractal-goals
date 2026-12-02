import React, { useCallback, useEffect, useMemo, useState } from 'react';

import { useGoalLevels } from '../../contexts/GoalLevelsContext';
import useIsMobile from '../../hooks/useIsMobile';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import GoalHierarchyList from './GoalHierarchyList';
import styles from './GoalPicker.module.css';
import {
    buildChildIdsByParent, collectAncestorIds, collectDescendantIds,
    filterGoalsForSearch, findSelectedAncestor, findSelectedDescendant, normalizeGoal,
} from './goalPickerUtils';

const VARIANT_DEFAULTS = {
    filter: {
        selectionMode: 'multiple',
        showAncestorControls: true,
        highlightSelectionAncestors: false,
        connectorHighlightMode: 'bulk',
        showGoalHighlightHalo: true,
        showClear: true,
    },
    associate: {
        selectionMode: 'multiple',
        showAncestorControls: true,
        highlightSelectionAncestors: true,
        connectorHighlightMode: 'lineage',
        showGoalHighlightHalo: false,
        showClear: true,
    },
    single: {
        selectionMode: 'single',
        showAncestorControls: false,
        highlightSelectionAncestors: false,
        connectorHighlightMode: 'bulk',
        showGoalHighlightHalo: true,
        showClear: true,
    },
};

/**
 * Shared inline goal-hierarchy picker built directly on GoalHierarchyList
 * (matching Session Detail's Details pane hierarchy 1:1).
 */
export function GoalPickerPanel({
    variant = 'filter',
    goals = [],
    selectedGoalIds = [],
    onSelectionChange,
    selectionMode,
    searchable = true,
    searchPlaceholder = 'Search goals...',
    emptyState = 'No goals available.',
    showSelectionInheritanceMeta = false,
    highlightSelectionAncestors,
    connectorHighlightMode,
    showGoalHighlightHalo,
    showAncestorControls,
    compactLayout = false,
    lockedGoalIds = [],
    lockedGoalLabel = 'Included by session activities',
    lockedGoalMarker = '*',
    lockedGoalLegend = `${lockedGoalLabel} and cannot be removed.`,
    selectionDisabled = false,
    getGoalDisabledReason,
    getGoalSelectionMeta,
    initialHideCompletedGoals = false,
    lockHideCompletedGoals = false,
    showHideCompletedControl = true,
    scopeGoalIds = [],
    scopeLabel = '',
    scopeControlLabel = '',
    initialScopeEnabled = false,
}) {
    const defaults = VARIANT_DEFAULTS[variant] || VARIANT_DEFAULTS.associate;
    const resolvedSelectionMode = selectionMode ?? defaults.selectionMode;
    const resolvedHighlightAncestors = highlightSelectionAncestors ?? defaults.highlightSelectionAncestors;
    const resolvedConnectorMode = connectorHighlightMode ?? (resolvedHighlightAncestors ? 'lineage' : defaults.connectorHighlightMode);
    const resolvedShowHalo = showGoalHighlightHalo ?? defaults.showGoalHighlightHalo;
    const resolvedShowAncestorControls = showAncestorControls ?? defaults.showAncestorControls;

    const {
        getGoalColor,
        getGoalSecondaryColor,
        getGoalIcon,
        getScopedCharacteristics,
    } = useGoalLevels();
    const isMobile = useIsMobile();
    const [searchTerm, setSearchTerm] = useState('');
    const [hideCompletedGoals, setHideCompletedGoals] = useState(initialHideCompletedGoals);
    const [scopeEnabled, setScopeEnabled] = useState(initialScopeEnabled);
    const [bulkConnectorGoalIds, setBulkConnectorGoalIds] = useState(() => new Set());

    const normalizedGoals = useMemo(
        () => goals.map(normalizeGoal).filter((goal) => goal?.id),
        [goals]
    );
    const selectedIdSet = useMemo(
        () => new Set(selectedGoalIds.map((goalId) => String(goalId))),
        [selectedGoalIds]
    );
    const lockedIdSet = useMemo(
        () => new Set(lockedGoalIds.map((goalId) => String(goalId))),
        [lockedGoalIds]
    );
    const scopeIdSet = useMemo(
        () => new Set(scopeGoalIds.map((goalId) => String(goalId))),
        [scopeGoalIds]
    );
    const effectiveSelectedIdSet = useMemo(
        () => new Set([...selectedIdSet, ...lockedIdSet]),
        [lockedIdSet, selectedIdSet]
    );
    const childIdsByParent = useMemo(
        () => buildChildIdsByParent(normalizedGoals),
        [normalizedGoals]
    );
    const goalById = useMemo(
        () => new Map(normalizedGoals.map((goal) => [goal.id, goal])),
        [normalizedGoals]
    );
    const visibleGoals = useMemo(
        () => {
            let filteredGoals = hideCompletedGoals
                ? normalizedGoals.filter((goal) => !goal.completed)
                : normalizedGoals;
            if (scopeEnabled && scopeIdSet.size > 0) {
                filteredGoals = filteredGoals.filter((goal) => scopeIdSet.has(String(goal.id)));
            }
            return filterGoalsForSearch(filteredGoals, searchTerm);
        },
        [hideCompletedGoals, normalizedGoals, scopeEnabled, scopeIdSet, searchTerm]
    );
    const selectedAncestorIdSet = useMemo(() => {
        if (!resolvedHighlightAncestors) return new Set();
        const ancestorIds = new Set();
        effectiveSelectedIdSet.forEach((goalId) => {
            const goal = goalById.get(goalId);
            collectAncestorIds(goal, goalById).forEach((ancestorId) => {
                ancestorIds.add(String(ancestorId));
            });
        });
        return ancestorIds;
    }, [goalById, resolvedHighlightAncestors, effectiveSelectedIdSet]);

    const isSingleSelect = resolvedSelectionMode === 'single';

    const emitSelection = useCallback((nextIds) => {
        onSelectionChange?.(Array.from(new Set(nextIds)).filter(Boolean));
    }, [onSelectionChange]);

    const toggleGoal = useCallback((goalId) => {
        if (selectionDisabled || lockedIdSet.has(goalId) || getGoalDisabledReason?.(goalById.get(goalId))) return;
        const isCurrentlySelected = selectedIdSet.has(goalId);
        if (isCurrentlySelected) {
            setBulkConnectorGoalIds((current) => {
                const next = new Set(current);
                next.delete(goalId);
                return next;
            });
        }
        if (isSingleSelect) {
            emitSelection(isCurrentlySelected ? [] : [goalId]);
            return;
        }
        const next = new Set(selectedIdSet);
        if (isCurrentlySelected) next.delete(goalId);
        else next.add(goalId);
        emitSelection(Array.from(next));
    }, [emitSelection, getGoalDisabledReason, goalById, isSingleSelect, lockedIdSet, selectedIdSet, selectionDisabled]);

    const toggleRelatedGoals = useCallback((sourceId, relatedIds) => {
        if (selectionDisabled || !relatedIds.length) return;
        const editableRelatedIds = relatedIds.filter(
            (relatedId) => !lockedIdSet.has(String(relatedId)) && !getGoalDisabledReason?.(goalById.get(String(relatedId)))
        );
        if (!editableRelatedIds.length) return;
        const allSelected = editableRelatedIds.every((relatedId) => selectedIdSet.has(String(relatedId)));
        const next = new Set(selectedIdSet);
        editableRelatedIds.forEach((relatedId) => {
            if (allSelected) next.delete(relatedId);
            else next.add(relatedId);
        });
        setBulkConnectorGoalIds((current) => {
            const nextConnectorIds = new Set(current);
            [sourceId, ...relatedIds].forEach((relatedId) => {
                const normalizedId = String(relatedId);
                if (allSelected) nextConnectorIds.delete(normalizedId);
                else nextConnectorIds.add(normalizedId);
            });
            return nextConnectorIds;
        });
        emitSelection(Array.from(next));
    }, [emitSelection, getGoalDisabledReason, goalById, lockedIdSet, selectedIdSet, selectionDisabled]);

    const getGoalLeftSlot = useCallback((goal) => {
        const goalId = String(goal.id);
        const isLocked = lockedIdSet.has(goalId);
        const disabledReason = getGoalDisabledReason?.(goal);
        const isSelected = effectiveSelectedIdSet.has(goalId);
        const descendantIds = collectDescendantIds(goalId, childIdsByParent);
        const ancestorIds = collectAncestorIds(goal, goalById);
        const hasDescendants = descendantIds.length > 0;
        const hasAncestors = ancestorIds.length > 0;
        const areDescendantsSelected = hasDescendants
            && descendantIds.every((descendantId) => effectiveSelectedIdSet.has(String(descendantId)));
        const areAncestorsSelected = hasAncestors
            && ancestorIds.every((ancestorId) => effectiveSelectedIdSet.has(String(ancestorId)));

        return (
            <div className={styles.controlRow} onClick={(event) => event.stopPropagation()}>
                <label className={styles.controlLabel} title={disabledReason || 'Select this goal'}>
                    <Input
                        unstyled
                        type={isSingleSelect ? 'radio' : 'checkbox'}
                        name={isSingleSelect ? 'goal-hierarchy-single-select' : undefined}
                        checked={isSelected}
                        disabled={selectionDisabled || isLocked || Boolean(disabledReason)}
                        onChange={() => toggleGoal(goalId)}
                        aria-label={isLocked ? `${goal.name}, ${lockedGoalLabel}` : `Select ${goal.name}`}
                    />
                    <span aria-hidden="true">{isSelected ? '✓' : ''}</span>
                </label>
                {!isSingleSelect && (
                    <>
                        {resolvedShowAncestorControls && (
                            <label
                                className={`${styles.arrowControlLabel} ${!hasAncestors ? styles.arrowControlDisabled : ''}`}
                                title={hasAncestors ? 'Select all ancestors' : 'No ancestors to select'}
                            >
                                <Input
                                    unstyled
                                    type="checkbox"
                                    checked={areAncestorsSelected}
                                    disabled={selectionDisabled || !hasAncestors}
                                    onChange={() => toggleRelatedGoals(goalId, ancestorIds)}
                                    aria-label={`Select all ancestors of ${goal.name}`}
                                />
                                <span aria-hidden="true">↑</span>
                            </label>
                        )}
                        <label
                            className={`${styles.arrowControlLabel} ${!hasDescendants ? styles.arrowControlDisabled : ''}`}
                            title={hasDescendants ? 'Select all descendants' : 'No descendants to select'}
                        >
                            <Input
                                unstyled
                                type="checkbox"
                                checked={areDescendantsSelected}
                                disabled={selectionDisabled || !hasDescendants}
                                onChange={() => toggleRelatedGoals(goalId, descendantIds)}
                                aria-label={`Select all descendants of ${goal.name}`}
                            />
                            <span aria-hidden="true">↓</span>
                        </label>
                    </>
                )}
            </div>
        );
    }, [
        childIdsByParent,
        getGoalDisabledReason,
        effectiveSelectedIdSet,
        goalById,
        isSingleSelect,
        lockedGoalLabel,
        lockedIdSet,
        resolvedShowAncestorControls,
        selectionDisabled,
        toggleGoal,
        toggleRelatedGoals,
    ]);

    const getGoalBranchHighlightState = useCallback((goal) => {
        if (effectiveSelectedIdSet.has(String(goal.id))) return 'target';
        if (resolvedHighlightAncestors && selectedAncestorIdSet.has(String(goal.id))) return 'ancestor';
        return null;
    }, [effectiveSelectedIdSet, resolvedHighlightAncestors, selectedAncestorIdSet]);

    const getGoalConnectorHighlightState = useCallback((goal) => {
        if (resolvedConnectorMode === 'bulk') return bulkConnectorGoalIds.has(String(goal.id));
        return Boolean(getGoalBranchHighlightState(goal));
    }, [bulkConnectorGoalIds, resolvedConnectorMode, getGoalBranchHighlightState]);

    const getGoalConnectorEdgeHighlightState = useCallback((parentGoal, childGoal) => {
        const parentId = String(parentGoal.id);
        const childId = String(childGoal.id);
        if (resolvedConnectorMode === 'bulk') {
            return bulkConnectorGoalIds.has(parentId) && bulkConnectorGoalIds.has(childId);
        }
        if (resolvedConnectorMode === 'lineage') {
            return effectiveSelectedIdSet.has(childId) || selectedAncestorIdSet.has(childId);
        }
        return effectiveSelectedIdSet.has(parentId) && effectiveSelectedIdSet.has(childId);
    }, [bulkConnectorGoalIds, resolvedConnectorMode, effectiveSelectedIdSet, selectedAncestorIdSet]);

    const getGoalMetaLabel = useCallback((goal) => {
        if (lockedIdSet.has(String(goal.id))) {
            return (
                <span className={styles.lockedGoalMarker} aria-label={lockedGoalLabel} title={lockedGoalLabel}>
                    {lockedGoalMarker}
                </span>
            );
        }
        if (getGoalSelectionMeta) return getGoalSelectionMeta(goal);
        if (!showSelectionInheritanceMeta || selectedIdSet.has(String(goal.id))) return null;

        const selectedDescendant = findSelectedDescendant(goal.id, goalById, childIdsByParent, selectedIdSet);
        if (selectedDescendant) return `Inherited via child goal: ${selectedDescendant.name}`;
        const selectedAncestor = findSelectedAncestor(goal, goalById, selectedIdSet);
        if (selectedAncestor) return `Inherited via parent goal: ${selectedAncestor.name}`;
        return null;
    }, [
        childIdsByParent,
        goalById,
        getGoalSelectionMeta,
        lockedGoalLabel,
        lockedGoalMarker,
        lockedIdSet,
        selectedIdSet,
        showSelectionInheritanceMeta,
    ]);

    return (
        <div
            className={`${styles.selector} ${isSingleSelect ? styles.singleSelect : styles.multiSelect} ${!isSingleSelect && !resolvedShowAncestorControls ? styles.noAncestorControls : ''} ${compactLayout ? styles.compactLayout : ''}`}
            aria-disabled={selectionDisabled ? 'true' : undefined}
        >
            {searchable && (
                <div className={styles.searchRow}>
                    <Input
                        unstyled
                        type="text"
                        value={searchTerm}
                        placeholder={searchPlaceholder}
                        aria-label={searchPlaceholder}
                        onChange={(event) => setSearchTerm(event.target.value)}
                        className={styles.searchInput}
                        autoFocus={!isMobile}
                    />
                </div>
            )}

            {(showHideCompletedControl || scopeLabel) && (
                <div className={styles.optionsRow}>
                    {scopeLabel && (
                        <label className={styles.filterControl}>
                            <Input
                                unstyled
                                type="checkbox"
                                checked={scopeEnabled}
                                onChange={(event) => setScopeEnabled(event.target.checked)}
                                aria-label={scopeControlLabel || `Scope to ${scopeLabel}`}
                            />
                            <span aria-hidden="true">{scopeEnabled ? '✓' : ''}</span>
                            <span>{scopeControlLabel || `Scope to ${scopeLabel}`}</span>
                        </label>
                    )}
                    {showHideCompletedControl && (
                        <label className={styles.hideCompletedControl}>
                            <Input
                                unstyled
                                type="checkbox"
                                checked={hideCompletedGoals}
                                disabled={lockHideCompletedGoals}
                                onChange={(event) => setHideCompletedGoals(event.target.checked)}
                                aria-label={lockHideCompletedGoals ? 'Completed goals are hidden' : 'Hide completed goals'}
                            />
                            <span aria-hidden="true">{hideCompletedGoals ? '✓' : ''}</span>
                            <span>Hide completed goals</span>
                        </label>
                    )}
                </div>
            )}

            {lockedIdSet.size > 0 && lockedGoalLegend && (
                <p className={styles.lockedGoalLegend}>
                    <span aria-hidden="true">{lockedGoalMarker}</span>
                    <span>{lockedGoalLegend}</span>
                </p>
            )}

            <div className={styles.treeFrame}>
                <GoalHierarchyList
                    nodes={visibleGoals}
                    variant="session"
                    density={isMobile && !compactLayout ? 'comfortable' : 'default'}
                    onGoalClick={(goal) => toggleGoal(String(goal.id))}
                    isGoalSelectable={(goal) => !selectionDisabled && !lockedIdSet.has(String(goal.id)) && !getGoalDisabledReason?.(goal)}
                    getGoalLeftSlot={getGoalLeftSlot}
                    getGoalMetaLabel={getGoalMetaLabel}
                    getGoalBranchHighlightState={getGoalBranchHighlightState}
                    getGoalConnectorHighlightState={getGoalConnectorHighlightState}
                    getGoalConnectorEdgeHighlightState={getGoalConnectorEdgeHighlightState}
                    connectorHighlightMode={resolvedConnectorMode}
                    showGoalHighlightHalo={resolvedShowHalo}
                    getGoalColor={getGoalColor}
                    getGoalSecondaryColor={getGoalSecondaryColor}
                    getGoalIcon={getGoalIcon}
                    completedColor={getGoalColor('Completed')}
                    completedSecondaryColor={getGoalSecondaryColor('Completed')}
                    getScopedCharacteristics={getScopedCharacteristics || (() => null)}
                    emptyState={searchTerm.trim() ? 'No goals match this search.' : emptyState}
                />
            </div>
        </div>
    );
}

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
