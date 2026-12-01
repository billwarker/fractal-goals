import React, { useMemo, useState } from 'react';
import { useActivities } from '../../contexts/ActivitiesContext';
import { useGoalLevels } from '../../contexts/GoalLevelsContext';
import { useFractalTree } from '../../hooks/useGoalQueries';
import useIsMobile from '../../hooks/useIsMobile';
import notify from '../../utils/notify';
import { sortGroupsTreeOrder, getGroupBreadcrumb } from '../../utils/manageActivities';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import GoalIcon from '../atoms/GoalIcon';
import GoalHierarchySelector from '../goals/GoalHierarchySelector';
import { logError } from '../../utils/logger';
import { isSMART } from '../../utils/smartHelpers';
import Input from '../atoms/Input';
import Select from '../atoms/Select';
import styles from './GroupBuilderModal.module.css';

function flattenGoals(node, goals = [], parentId = null) {
    if (!node) return goals;
    const nodeId = node.id || node.attributes?.id;
    const children = Array.isArray(node.children) ? node.children : [];
    goals.push({
        id: nodeId,
        name: node.name || node.attributes?.name || 'Untitled goal',
        type: node.attributes?.type || node.type,
        parent_id: parentId,
        childrenIds: children.map((child) => child.id || child.attributes?.id).filter(Boolean),
        completed: Boolean(node.completed || node.attributes?.completed),
        isSmart: isSMART(node),
    });
    if (children.length > 0) {
        children.forEach((child) => flattenGoals(child, goals, nodeId));
    }
    return goals;
}

function LinkedGoalList({ goals, unlistedCount }) {
    const { getGoalColor, getGoalSecondaryColor, getGoalIcon } = useGoalLevels();
    return (
        <ul
            aria-label="Linked goals"
            className={styles.inlineBlock10}
        >
            {goals.map((goal) => {
                const level = goal.completed ? 'Completed' : goal.type;
                return (
                    <li
                        key={goal.id}
                        title={goal.completed ? `${goal.name} (complete)` : goal.name}
                        className={styles.inlineBlock11}
                    >
                        <span className={styles.inlineBlock1}>
                            <GoalIcon
                                shape={getGoalIcon(goal.type)}
                                color={getGoalColor(level)}
                                secondaryColor={getGoalSecondaryColor(level)}
                                isSmart={goal.isSmart}
                                size={16}
                            />
                        </span>
                        <span className={styles.inlineBlock2}>
                            {goal.name}
                        </span>
                    </li>
                );
            })}
            {unlistedCount > 0 && (
                <li className={styles.inlineBlock3}>
                    {goals.length > 0 ? '+' : ''}{unlistedCount} {unlistedCount === 1 ? 'goal' : 'goals'}
                </li>
            )}
        </ul>
    );
}

function getGroupDepth(groupId, activityGroups) {
    let depth = 0;
    let currentId = groupId;
    const seen = new Set();
    while (currentId) {
        if (seen.has(currentId)) break;
        seen.add(currentId);
        const group = (activityGroups || []).find((item) => item.id === currentId);
        if (!group || !group.parent_id) break;
        depth++;
        currentId = group.parent_id;
    }
    return depth;
}

function buildInitialGroupFormState(editingGroup) {
    if (!editingGroup) {
        return {
            name: '',
            description: '',
            parentId: '',
            selectedGoalIds: [],
        };
    }

    return {
        name: editingGroup.name || '',
        description: editingGroup.description || '',
        parentId: editingGroup.parent_id || '',
        selectedGoalIds: editingGroup.associated_goal_ids || [],
    };
}

function GroupGoalSelectorModal({
    isOpen,
    onClose,
    goals,
    selectedGoalIds,
    onSave,
    groupName,
    modalLayer,
}) {
    const [draftGoalIds, setDraftGoalIds] = useState(selectedGoalIds);

    if (!isOpen) {
        return null;
    }

    const handleSave = () => {
        onSave(draftGoalIds);
        onClose();
    };
    const linkedGoalCount = draftGoalIds.length;
    const saveLabel = `Save ${linkedGoalCount} Linked ${linkedGoalCount === 1 ? 'Goal' : 'Goals'}`;

    return (
        <Modal
            isOpen={isOpen}
            onClose={onClose}
            title={`Link Goals${groupName ? `: ${groupName}` : ''}`}
            size="lg"
            stackLevel={2}
            layer={modalLayer}
        >
            <ModalBody>
                <GoalHierarchySelector
                    goals={goals}
                    selectedGoalIds={draftGoalIds}
                    onSelectionChange={setDraftGoalIds}
                    selectionMode="multiple"
                    searchPlaceholder="Search goals..."
                    emptyState="No goals found."
                    highlightSelectionAncestors
                    showAncestorControls={false}
                />
            </ModalBody>

            <ModalFooter>
                <div className={styles.inlineBlock4}>
                    <div className={styles.inlineBlock5}>
                        All activities in this group will be linked to these goals.
                    </div>
                    <div className={styles.inlineBlock12}>
                        <Button variant="secondary" onClick={onClose}>
                            Cancel
                        </Button>
                        <Button variant="primary" onClick={handleSave}>
                            {saveLabel}
                        </Button>
                    </div>
                </div>
            </ModalFooter>
        </Modal>
    );
}

function GroupBuilderModalInner({ onClose, editingGroup, rootId, activityGroups, onSave, modalLayer }) {
    const { createActivityGroup, updateActivityGroup, setActivityGroupGoals } = useActivities();
    const initialState = buildInitialGroupFormState(editingGroup);

    // Use the query hook to get the fractal tree for goal selection
    const { data: currentFractal } = useFractalTree(rootId);
    const isMobile = useIsMobile();

    const [name, setName] = useState(initialState.name);
    const [description, setDescription] = useState(initialState.description);
    const [parentId, setParentId] = useState(initialState.parentId);
    const [selectedGoalIds, setSelectedGoalIds] = useState(initialState.selectedGoalIds);
    const [loading, setLoading] = useState(false);
    const [error, setError] = useState(null);

    // UI State for Goal Selector
    const [showGoalSelector, setShowGoalSelector] = useState(false);

    const allGoals = useMemo(() => flattenGoals(currentFractal), [currentFractal]);
    // Tree order; ids the tree doesn't know (still loading, or out of scope) are only counted.
    const linkedGoals = useMemo(() => {
        const selected = new Set(selectedGoalIds);
        return allGoals.filter((goal) => selected.has(goal.id));
    }, [allGoals, selectedGoalIds]);
    const unlistedGoalCount = selectedGoalIds.length - linkedGoals.length;
    const handleSubmit = async (e) => {
        e.preventDefault();
        if (loading) return;
        setLoading(true);
        setError(null);
        try {
            // Prepare payload
            const data = {
                name,
                description,
                parent_id: parentId || null // Send null if empty string
            };

            const result = editingGroup
                ? await updateActivityGroup(rootId, editingGroup.id, data)
                : await createActivityGroup(rootId, data);
            const group = editingGroup ? { ...editingGroup, ...result } : result;
            if (group?.id && (editingGroup || selectedGoalIds.length > 0)) {
                await saveGoals(group, selectedGoalIds);
            } else {
                finish(group);
            }
        } catch (err) {
            fail(err);
        } finally {
            setLoading(false);
        }
    };

    const finish = (group) => {
        onSave?.(group);
        onClose();
    };

    const fail = (err) => {
        logError("Failed to save group", err);
        const message = err?.response?.data?.error || "Failed to save group";
        setError(message);
        notify.error(message);
    };

    const saveGoals = async (group, goalIds) => {
        const updatedGroup = await setActivityGroupGoals(rootId, group.id, goalIds);
        finish(updatedGroup?.id ? updatedGroup : { ...group, associated_goal_ids: goalIds });
    };

    // Build breadcrumb path using shared utility
    const groupBreadcrumb = (groupId) => getGroupBreadcrumb(groupId, activityGroups || []);

    // Filter available parent groups to avoid cycles, self-selection, and enforce max 3 levels
    const availableParentGroups = useMemo(() => {
        if (!activityGroups) return [];

        let candidates = activityGroups;

        // When editing, exclude the group itself and all its descendants to prevent cycles
        if (editingGroup) {
            const childrenByParent = activityGroups.reduce((acc, group) => {
                const key = group.parent_id || '__root__';
                if (!acc[key]) acc[key] = [];
                acc[key].push(group.id);
                return acc;
            }, {});

            const blocked = new Set([editingGroup.id]);
            const stack = [...(childrenByParent[editingGroup.id] || [])];
            while (stack.length > 0) {
                const current = stack.pop();
                if (!current || blocked.has(current)) continue;
                blocked.add(current);
                const children = childrenByParent[current] || [];
                children.forEach((childId) => stack.push(childId));
            }

            candidates = activityGroups.filter(g => !blocked.has(g.id));
        }

        // Only show groups at depth < 2 (so new child would be at depth <= 2, max 3 levels)
        return sortGroupsTreeOrder(candidates.filter((group) => getGroupDepth(group.id, activityGroups) < 2));
    }, [activityGroups, editingGroup]);

    return (
        <Modal
            isOpen={true}
            onClose={onClose}
            title={editingGroup ? 'Edit Group' : 'Create Group'}
            size="md"
            stackLevel={1}
            layer={modalLayer}
        >
            <form onSubmit={handleSubmit} className={styles.inlineBlock6}>
                <ModalBody>
                    <div className={styles.inlineBlock13}>
                        {error && (
                            <div className={styles.inlineBlock7}>
                                {error}
                            </div>
                        )}

                        {/* Name */}
                        <div>
                            <label htmlFor="activity-group-name" className={styles.inlineBlock14}>Name</label>
                            <Input unstyled
                                id="activity-group-name"
                                type="text"
                                value={name}
                                onChange={e => setName(e.target.value)}
                                className={styles.inlineBlock15}
                                required
                                autoFocus
                            />
                        </div>

                        {/* Description */}
                        <div>
                            <label htmlFor="activity-group-description" className={styles.inlineBlock14}>Description</label>
                            <textarea
                                id="activity-group-description"
                                value={description}
                                onChange={e => setDescription(e.target.value)}
                                style={{ width: '100%', padding: '10px', background: 'var(--color-bg-input)', border: '1px solid var(--color-border)', borderRadius: '4px', color: 'var(--color-text-primary)', minHeight: '60px', fontFamily: 'inherit', boxSizing: 'border-box' }}
                            />
                        </div>

                        {/* Parent Group */}
                        <div>
                            <label htmlFor="activity-group-parent" className={styles.inlineBlock14}>Parent Group (Optional)</label>
                            <Select unstyled
                                id="activity-group-parent"
                                value={parentId}
                                onChange={e => setParentId(e.target.value)}
                                className={styles.inlineBlock15}
                            >
                                <option value="">(No Parent - Root Level)</option>
                                {availableParentGroups.map(group => (
                                    <option key={group.id} value={group.id}>
                                        {groupBreadcrumb(group.id)}
                                    </option>
                                ))}
                            </Select>
                        </div>

                        {/* Linked Goals */}
                        <div>
                            <div className={styles.inlineBlock16}>
                                <label className={styles.inlineBlock8}>Linked Goals</label>
                                <Button unstyled
                                    type="button"
                                    onClick={() => setShowGoalSelector(true)}
                                    className={styles.inlineBlock9}
                                >
                                    {selectedGoalIds.length > 0 ? 'Edit Linked Goals' : 'Link Goals'}
                                </Button>
                            </div>

                            {selectedGoalIds.length === 0 ? (
                                <div className={styles.inlineBlock17}>
                                    No linked goals
                                </div>
                            ) : (
                                <LinkedGoalList goals={linkedGoals} unlistedCount={unlistedGoalCount} />
                            )}

                            <div className={styles.inlineBlock18}>
                                All activities in this group will be linked to these goals.
                            </div>
                        </div>
                    </div>
                </ModalBody>

                <ModalFooter>
                    <div style={{ display: 'flex', gap: '10px', justifyContent: 'flex-end', flexDirection: isMobile ? 'column-reverse' : 'row', width: '100%' }}>
                        <Button variant="secondary" onClick={onClose} fullWidth={isMobile}>
                            Cancel
                        </Button>
                        <Button type="submit" variant="primary" disabled={loading} fullWidth={isMobile}>
                            {loading ? 'Saving...' : 'Save'}
                        </Button>
                    </div>
                </ModalFooter>
            </form>
            <GroupGoalSelectorModal
                key={`${editingGroup?.id || 'new'}:${showGoalSelector ? 'open' : 'closed'}`}
                isOpen={showGoalSelector}
                onClose={() => setShowGoalSelector(false)}
                goals={allGoals}
                selectedGoalIds={selectedGoalIds}
                onSave={setSelectedGoalIds}
                groupName={name.trim()}
                modalLayer={modalLayer}
            />
        </Modal>
    );
}

export default function GroupBuilderModal({
    isOpen,
    onClose,
    editingGroup,
    rootId,
    activityGroups,
    onSave,
    modalLayer = 'default',
}) {
    if (!isOpen) {
        return null;
    }

    const modalKey = editingGroup?.id || 'new-activity-group';
    return (
        <GroupBuilderModalInner
            key={modalKey}
            onClose={onClose}
            editingGroup={editingGroup}
            rootId={rootId}
            activityGroups={activityGroups}
            onSave={onSave}
            modalLayer={modalLayer}
        />
    );
}
