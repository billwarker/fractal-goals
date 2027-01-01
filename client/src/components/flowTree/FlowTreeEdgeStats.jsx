import { useEffect, useLayoutEffect, useRef } from 'react';

import GoalIcon from '../atoms/GoalIcon';
import BodyPortal from '../layout/BodyPortal';
import { useGoalLevels } from '../../contexts/GoalLevelsContext';
import { edgeStatsLines, formatShare } from './flowTreeTimeStats';

const GUTTER = 8;

function EdgeGoalIcon({ goalInfo, size = 14, className = '' }) {
    const { getGoalIcon, getGoalColor, getGoalSecondaryColor, getCompletionColor } = useGoalLevels();
    if (!goalInfo?.goal) return null;
    const isCompleted = Boolean(goalInfo.completed);
    const shape = getGoalIcon(goalInfo.goal);
    const color = isCompleted ? getCompletionColor() : getGoalColor(goalInfo.goal);
    const secondaryColor = isCompleted
        ? getGoalSecondaryColor('Completed')
        : getGoalSecondaryColor(goalInfo.goal);

    return (
        <span className={className} aria-hidden="true">
            <GoalIcon
                shape={shape}
                color={color}
                secondaryColor={secondaryColor}
                isSmart={Boolean(goalInfo.isSmart)}
                size={size}
            />
        </span>
    );
}

/**
 * An edge's details: the child's activity time, its share of its siblings' and its last activity. Shown at
 * the pointer while hovering an edge or its share label, or pinned by a tap or click until the next tap
 * elsewhere or Escape (FlowTree.jsx). The iPhone shows the same lines in FlowTreeEdgeStatsCard.
 */
export default function FlowTreeEdgeStats({ timeShare, anchor, pinned, onClose }) {
    const ref = useRef(null);

    // Keep the card on screen: under the anchor, flipped above it near the bottom, clamped at the sides.
    // Placed before paint, so it never shows at the corner first.
    useLayoutEffect(() => {
        const card = ref.current;
        if (!card || !anchor) return;
        const { width, height } = card.getBoundingClientRect();
        const left = Math.min(Math.max(GUTTER, anchor.x - width / 2), window.innerWidth - width - GUTTER);
        const below = anchor.y + GUTTER;
        const top = below + height > window.innerHeight - GUTTER ? Math.max(GUTTER, anchor.y - height - GUTTER * 3) : below;
        card.style.left = `${left}px`;
        card.style.top = `${top}px`;
    }, [anchor, timeShare]);

    useEffect(() => {
        if (!pinned) return undefined;
        const onKeyDown = (event) => {
            if (event.key === 'Escape') onClose();
        };
        const onPointerDown = (event) => {
            if (!ref.current?.contains(event.target)) onClose();
        };
        window.addEventListener('keydown', onKeyDown);
        // Next tick, so the tap that pinned the card doesn't close it.
        const timer = window.setTimeout(() => window.addEventListener('pointerdown', onPointerDown), 0);
        return () => {
            window.clearTimeout(timer);
            window.removeEventListener('keydown', onKeyDown);
            window.removeEventListener('pointerdown', onPointerDown);
        };
    }, [onClose, pinned]);

    if (!timeShare || !anchor) return null;
    const lines = edgeStatsLines(timeShare);
    const period = timeShare.windowDays ? `in the last ${timeShare.windowDays} days` : 'all time';

    return (
        <BodyPortal>
            <div
                ref={ref}
                className="flowtree-edge-stats"
                role="tooltip"
                aria-label={`${lines.title} activity time`}
                data-parity-surface="dropdown"
            >
                <div className="flowtree-edge-stats-title">
                    <EdgeGoalIcon goalInfo={timeShare.childGoal} size={14} className="flowtree-edge-stats-title-icon" />
                    <span>{lines.title}</span>
                </div>
                <div>{lines.time}</div>
                <div>
                    {timeShare.parentGoal ? (
                        timeShare.share == null ? (
                            <>
                                No activity under{' '}
                                <EdgeGoalIcon goalInfo={timeShare.parentGoal} size={12} className="flowtree-edge-stats-inline-icon" />
                                {timeShare.parentName} {period}
                            </>
                        ) : (
                            <>
                                {formatShare(timeShare.share)} of{' '}
                                <EdgeGoalIcon goalInfo={timeShare.parentGoal} size={12} className="flowtree-edge-stats-inline-icon" />
                                {timeShare.parentName}&apos;s branch
                            </>
                        )
                    ) : lines.share}
                </div>
                <div className="flowtree-edge-stats-muted">{lines.last}</div>
            </div>
        </BodyPortal>
    );
}
