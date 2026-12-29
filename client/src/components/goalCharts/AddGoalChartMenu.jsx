import React, { useRef, useState } from 'react';

import Button from '../atoms/Button';
import DropdownMenu, { DropdownMenuItem } from '../atoms/DropdownMenu';
import { useAnalyticsViews } from '../../hooks/useDashboardQueries';
import { useGoalChartMutations, viewAttachProblem } from '../../hooks/useGoalCharts';
import LoadingState from '../common/LoadingState';
import { viewChartKey } from './goalChartItems';
import styles from './GoalCharts.module.css';

/**
 * "Add chart": the fractal's saved views not yet on this goal. Views that can't show on a goal
 * (query views, empty views) are listed disabled with the reason.
 */
export default function AddGoalChartMenu({ rootId, goalId, attachedIds, onAdded, label = 'Add chart', portalTarget = null }) {
    const [isOpen, setIsOpen] = useState(false);
    const triggerRef = useRef(null);
    const { analyticsViewItems, isLoading } = useAnalyticsViews(isOpen ? rootId : null);
    const { attach, isSaving } = useGoalChartMutations(rootId, goalId);
    const candidates = analyticsViewItems.filter((view) => !attachedIds.has(view.id));

    const add = async (view) => {
        setIsOpen(false);
        if (await attach(view.id)) onAdded?.(viewChartKey(view.id));
    };

    const menu = (
        <DropdownMenu open={isOpen} onClose={() => setIsOpen(false)} anchorRef={triggerRef} width={280}
            portalTarget={portalTarget} aria-label="Saved views">
            {isLoading ? <LoadingState variant="inline" label="Loading saved views…" /> : null}
            {!isLoading && candidates.length === 0 ? (
                <p className={styles.menuNote}>No saved views to add. Save a view in Analytics first.</p>
            ) : null}
            {candidates.map((view) => {
                const problem = viewAttachProblem(view);
                return (
                    <DropdownMenuItem key={view.id} disabled={Boolean(problem) || isSaving} onClick={() => add(view)}>
                        <span className={styles.menuItemCopy}>
                            <strong>{view.name}</strong>
                            {problem ? <span>{problem}</span> : null}
                        </span>
                    </DropdownMenuItem>
                );
            })}
        </DropdownMenu>
    );

    return (
        <div className={styles.menuAnchor}>
            <Button ref={triggerRef} variant="ghost" size="sm"
                onClick={() => setIsOpen((open) => !open)}
                aria-haspopup="menu"
                aria-expanded={isOpen}
            >
                + {label}
            </Button>
            {menu}
        </div>
    );
}
