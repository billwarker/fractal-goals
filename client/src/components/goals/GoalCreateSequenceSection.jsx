import React, { useMemo } from 'react';

import { useGoalLevels } from '../../contexts/GoalLevelsContext';
import usePointerReorder from '../../hooks/usePointerReorder';
import {
    findGoalNodeById,
    getGoalNodeChildren,
    getGoalNodeId,
    getGoalNodeType,
    normalizeGoalNode,
} from '../../utils/goalNodeModel';
import { isSMART } from '../../utils/smartHelpers';
import { DRAFT_NEW_GOAL_ID } from '../flowTree/flowTreeTreeUtils';
import Badge from '../atoms/Badge';
import Button from '../atoms/Button';
import Tooltip from '../atoms/Tooltip';
import GoalIcon from '../atoms/GoalIcon';
import styles from '../GoalDetailModal.module.css';

const toId = (value) => (value == null ? null : String(value));
const read = (node, key) => node?.[key] ?? node?.attributes?.[key] ?? null;

export function stepStatus(step, activeId) {
    if (step.completed) return 'Done';
    if (step.id === activeId) return 'Active';
    return 'Waits';
}

function SiblingGoalIcon({ candidate, draftIconProps }) {
    const { getGoalIcon, getGoalColor, getGoalSecondaryColor } = useGoalLevels();
    if (candidate.isDraft) {
        return <GoalIcon {...draftIconProps} size={20} />;
    }
    const node = candidate.node ? normalizeGoalNode(candidate.node) : null;
    const colorKey = candidate.completed ? 'Completed' : node;
    return (
        <GoalIcon
            shape={getGoalIcon(node)}
            color={getGoalColor(colorKey)}
            secondaryColor={getGoalSecondaryColor(colorKey)}
            isSmart={Boolean(node && (node.is_smart || isSMART(candidate.node)))}
            size={20}
        />
    );
}

/**
 * Same-level live siblings under a parent goal, used to draft a sequence while creating a new goal.
 * Matches by canonical goal type (which maps 1:1 to the system level_id assigned on creation,
 * even when the fractal has a customized level override with a different level row ID).
 */
export function createModeSequenceSiblings(treeData, parentGoal, goalType) {
    const parentId = toId(parentGoal?.attributes?.id || parentGoal?.id);
    const parent = (treeData && parentId ? findGoalNodeById(treeData, parentId) : null) || parentGoal;
    return getGoalNodeChildren(parent || {})
        .filter((child) => !read(child, 'deleted_at'))
        .filter((child) => getGoalNodeType(child) === goalType)
        .map((child) => ({
            id: toId(getGoalNodeId(child)),
            name: child.name ?? child.attributes?.name,
            trackId: toId(read(child, 'sequence_track_id')),
            position: read(child, 'sequence_position'),
            completed: Boolean(read(child, 'completed')),
            node: child,
            isDraft: false,
        }));
}

/**
 * The step ids after adding a sibling. The new goal goes last, so the goal under way stays active: siblings
 * join ahead of it until the user moves it. A completed one joins ahead of the first step still to do.
 */
export function addDraftSequenceSibling(steps, candidate) {
    const last = steps.length - 1;
    const firstOpen = steps.findIndex((step) => !step.completed);
    let at = steps.length;
    if (candidate.completed && firstOpen !== -1) at = firstOpen;
    else if (steps[last]?.isDraft) at = last;
    const ids = steps.map((step) => step.id);
    return [...ids.slice(0, at), candidate.id, ...ids.slice(at)];
}

/**
 * Inline Sequence section for GoalEditForm in create mode.
 * Mirrors GoalSequenceSubView: lets the user sequence the new goal with same-level siblings
 * or join an existing sibling sequence before clicking Create.
 */
export default function GoalCreateSequenceSection({
    treeData,
    parentGoal,
    goalType,
    goalName,
    goalColor,
    goalSecondaryColor,
    goalIcon,
    goalIsSmart,
    draftSequence,
    onDraftSequenceChange,
    programScope = null,
}) {
    const siblings = useMemo(
        () => createModeSequenceSiblings(treeData, parentGoal, goalType),
        [goalType, parentGoal, treeData],
    );
    const draftCandidate = useMemo(() => ({
        id: DRAFT_NEW_GOAL_ID,
        name: goalName?.trim() || 'New Goal',
        trackId: draftSequence?.trackId ?? null,
        position: null,
        completed: false,
        node: null,
        isDraft: true,
    }), [draftSequence?.trackId, goalName]);

    const byId = useMemo(() => {
        const map = new Map(siblings.map((sibling) => [sibling.id, sibling]));
        map.set(DRAFT_NEW_GOAL_ID, draftCandidate);
        return map;
    }, [draftCandidate, siblings]);

    const joinedTrackId = draftSequence?.trackId ?? null;
    const stepIds = draftSequence?.stepIds?.length ? draftSequence.stepIds : [DRAFT_NEW_GOAL_ID];
    const steps = stepIds.map((id) => byId.get(id) || { id, name: 'Goal', completed: false, isDraft: id === DRAFT_NEW_GOAL_ID });
    const activeId = steps.find((step) => !step.completed)?.id;

    const otherTracks = useMemo(() => {
        const tracks = new Map();
        siblings.forEach((candidate) => {
            if (!candidate.trackId || candidate.trackId === joinedTrackId) return;
            tracks.set(candidate.trackId, [...(tracks.get(candidate.trackId) || []), candidate]);
        });
        return [...tracks.entries()].map(([id, members]) => ({
            id,
            members: [...members].sort((a, b) => (a.position || 0) - (b.position || 0)),
        }));
    }, [joinedTrackId, siblings]);

    const unsequenced = siblings.filter(
        (candidate) => !candidate.trackId && !steps.some((step) => step.id === candidate.id),
    );
    const isOutOfScope = (candidate) => !candidate.isDraft && Boolean(programScope?.goalIds) && !programScope.goalIds.has(candidate.id);
    const outOfScopeCount = siblings.filter((candidate) => isOutOfScope(candidate)).length;

    const updateStepIds = (nextStepIds, nextTrackId = joinedTrackId) => {
        if (nextStepIds.length < 2) {
            onDraftSequenceChange(null);
            return;
        }
        onDraftSequenceChange({ trackId: nextTrackId, stepIds: nextStepIds });
    };

    const addSibling = (candidate) => {
        updateStepIds(addDraftSequenceSibling(steps, candidate), joinedTrackId);
    };

    const joinTrack = (track) => {
        onDraftSequenceChange({
            trackId: track.id,
            stepIds: [...track.members.map((member) => member.id), DRAFT_NEW_GOAL_ID],
        });
    };

    const reorder = (from, to) => {
        const next = [...steps];
        const [moved] = next.splice(from, 1);
        next.splice(to, 0, moved);
        updateStepIds(next.map((step) => step.id), joinedTrackId);
    };

    const move = (index, offset) => reorder(index, index + offset);
    const { listRef, getHandleProps, getItemProps } = usePointerReorder({
        onMove: reorder,
        disabled: steps.length < 2,
    });

    const draftIconProps = {
        shape: goalIcon || 'circle',
        color: goalColor,
        secondaryColor: goalSecondaryColor,
        isSmart: Boolean(goalIsSmart),
    };

    return (
        <div className={styles.fieldGroup} style={{ '--goal-detail-accent': goalColor }} /* one-off: the goal's own colour, chosen at run time */>
            <div className={styles.createSectionHeader}>
                <span className={`${styles.label} ${styles.labelPrimary}`}>Sequence</span>
                {joinedTrackId ? (
                    <Button
                        unstyled
                        type="button"
                        onClick={() => onDraftSequenceChange(null)}
                        className={styles.createAssociateButton}
                    >
                        Leave sequence
                    </Button>
                ) : null}
            </div>
            <div className={styles.optionsSectionHint}>
                Each goal begins when the one before it completes. Later goals wait, paused, until then.
            </div>

            {siblings.length === 0 ? (
                <div className={styles.optionsEmptyState}>No sibling goals at this level to sequence with.</div>
            ) : (
                <div className={styles.createSequenceBody}>
                    <ol ref={listRef} className={styles.sequenceSteps} aria-label="Sequence order">
                        {steps.map((step, index) => (
                            <li
                                key={step.id}
                                className={styles.sequenceStep}
                                data-current={step.isDraft ? 'true' : undefined}
                                data-completed={step.completed ? 'true' : undefined}
                                {...getItemProps(index)}
                            >
                                <span
                                    className={styles.sequenceDragHandle}
                                    aria-hidden="true"
                                    title="Drag to reorder"
                                    {...getHandleProps(index)}
                                >
                                    ⠿
                                </span>
                                <span className={styles.sequenceStepNumber}>{index + 1}</span>
                                <SiblingGoalIcon candidate={step} draftIconProps={draftIconProps} />
                                <span className={styles.sequenceStepName}>
                                    {step.name}
                                    {isOutOfScope(step) ? (
                                        <Badge size="sm" className={styles.inlineBlock3} title={`Not in ${programScope.name}`}>
                                            Outside program
                                        </Badge>
                                    ) : null}
                                </span>
                                <span className={styles.sequenceStepStatus}>{stepStatus(step, activeId)}</span>
                                <span className={styles.sequenceStepActions}>
                                    <Tooltip label="Move step up" portal>
                                        <Button
                                            unstyled
                                            type="button"
                                            aria-label={`Move ${step.name} earlier`}
                                            disabled={index === 0}
                                            onClick={() => move(index, -1)}
                                        >
                                            ↑
                                        </Button>
                                    </Tooltip>
                                    <Tooltip label="Move step down" portal>
                                        <Button
                                            unstyled
                                            type="button"
                                            aria-label={`Move ${step.name} later`}
                                            disabled={index === steps.length - 1}
                                            onClick={() => move(index, 1)}
                                        >
                                            ↓
                                        </Button>
                                    </Tooltip>
                                    <Button
                                        unstyled
                                        type="button"
                                        aria-label={`Remove ${step.name} from the sequence`}
                                        disabled={step.isDraft}
                                        onClick={() => updateStepIds(steps.filter((item) => item.id !== step.id).map((item) => item.id), joinedTrackId)}
                                    >
                                        ×
                                    </Button>
                                </span>
                            </li>
                        ))}
                    </ol>

                    {unsequenced.length > 0 ? (
                        <div className={styles.sequenceAdd}>
                            <div className={styles.optionsSectionHint}>Add a sibling at the same level:</div>
                            {outOfScopeCount > 0 ? (
                                <div className={styles.sequenceScopeNote} role="note">
                                    {outOfScopeCount} {outOfScopeCount === 1 ? 'sibling is' : 'siblings are'} outside {programScope.name},
                                    so the tree doesn&apos;t show {outOfScopeCount === 1 ? 'it' : 'them'}.
                                </div>
                            ) : null}
                            {unsequenced.map((candidate) => (
                                <Button
                                    unstyled
                                    type="button"
                                    key={candidate.id}
                                    className={styles.sequenceAddCard}
                                    data-completed={candidate.completed ? 'true' : undefined}
                                    aria-label={`Add ${candidate.name}${candidate.completed ? ' (completed)' : ''}`}
                                    onClick={() => addSibling(candidate)}
                                >
                                    <SiblingGoalIcon candidate={candidate} draftIconProps={draftIconProps} />
                                    <span className={styles.sequenceStepName}>
                                        {candidate.name}
                                        {isOutOfScope(candidate) ? (
                                            <Badge size="sm" className={styles.inlineBlock3} title={`Not in ${programScope.name}`}>
                                                Outside program
                                            </Badge>
                                        ) : null}
                                    </span>
                                    <span className={styles.sequenceStepStatus}>
                                        {candidate.completed ? '+ Add (done)' : '+ Add'}
                                    </span>
                                </Button>
                            ))}
                        </div>
                    ) : null}

                    {!joinedTrackId && otherTracks.map((track) => {
                        const trackActiveId = track.members.find((member) => !member.completed)?.id;
                        return (
                            <div key={track.id} className={styles.sequenceJoinGroup}>
                                <div className={styles.createSectionHeader}>
                                    <span className={styles.optionsSectionHint}>
                                        Existing sequence ({track.members.length} {track.members.length === 1 ? 'goal' : 'goals'}):
                                    </span>
                                    <Button
                                        unstyled
                                        type="button"
                                        className={styles.createAssociateButton}
                                        onClick={() => joinTrack(track)}
                                    >
                                        + Join sequence
                                    </Button>
                                </div>
                                <ol className={styles.sequenceSteps} aria-label="Existing sequence steps">
                                    {track.members.map((member, index) => (
                                        <li
                                            key={member.id}
                                            className={styles.sequencePreviewStep}
                                            data-completed={member.completed ? 'true' : undefined}
                                        >
                                            <span className={styles.sequenceStepNumber}>{index + 1}</span>
                                            <SiblingGoalIcon candidate={member} draftIconProps={draftIconProps} />
                                            <span className={styles.sequenceStepName}>
                                                {member.name}
                                                {isOutOfScope(member) ? (
                                                    <Badge size="sm" className={styles.inlineBlock3} title={`Not in ${programScope.name}`}>
                                                        Outside program
                                                    </Badge>
                                                ) : null}
                                            </span>
                                            <span className={styles.sequenceStepStatus}>{stepStatus(member, trackActiveId)}</span>
                                        </li>
                                    ))}
                                </ol>
                            </div>
                        );
                    })}
                </div>
            )}
        </div>
    );
}
