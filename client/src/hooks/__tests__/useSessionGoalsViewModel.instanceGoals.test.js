import { it, expect } from 'vitest';
import { renderHook } from '@testing-library/react';
import { useSessionGoalsViewModel } from '../useSessionGoalsViewModel';

it('highlights one-off instance goals without widening the definition map', () => {
    const instance = { id: 'one', activity_definition_id: 'activity', completed: true, associated_goal_ids: ['child'] };
    const sibling = { ...instance, id: 'sibling', associated_goal_ids: [] };
    const options = {
        sessionGoalsView: {
            goal_tree: { id: 'root', name: 'Root', type: 'UltimateGoal', children: [{ id: 'child', name: 'One-off', type: 'LongTermGoal', children: [] }] },
            manual_goal_ids: [], automatic_goal_ids: ['child'], session_activity_ids: ['activity'], activity_goal_ids_by_activity: {},
        },
        selectedActivity: instance, activityInstances: [instance, sibling], targetAchievements: new Map(), achievedTargetIds: new Set(),
    };
    const { result, rerender } = renderHook((props) => useSessionGoalsViewModel(props), { initialProps: options });
    expect([...result.current.selectedActivityGoalIds]).toEqual(['child']);
    expect(result.current.activityHierarchy.map((goal) => goal.id)).toEqual(['root', 'child']);
    expect([...result.current.completedEvidenceGoalIds]).toContain('child');
    rerender({ ...options, selectedActivity: sibling });
    expect([...result.current.selectedActivityGoalIds]).toEqual([]);
    expect(result.current.activityHierarchy).toEqual([]);
});

it('highlights a selected circuit member\'s goals and counts members as evidence', () => {
    const standalone = { id: 'standalone', activity_definition_id: 'incline', completed: true, associated_goal_ids: [] };
    const member = { id: 'member', activity_definition_id: 'front-lever-holds', completed: true, associated_goal_ids: [] };
    const options = {
        sessionGoalsView: {
            goal_tree: { id: 'root', name: 'Root', type: 'UltimateGoal', children: [
                { id: 'front-lever', name: 'Front Lever', type: 'LongTermGoal', children: [] },
                { id: 'hspu', name: 'HSPU', type: 'LongTermGoal', children: [] },
            ] },
            manual_goal_ids: [],
            automatic_goal_ids: ['front-lever', 'hspu'],
            session_activity_ids: ['incline', 'front-lever-holds'],
            activity_goal_ids_by_activity: { incline: ['hspu'], 'front-lever-holds': ['front-lever'] },
        },
        localSessionData: { sections: [{ items: [
            { type: 'activity', activity_instance_id: 'standalone' },
            { type: 'circuit', circuit_run_id: 'run-1' },
        ] }] },
        circuitRuns: [{ id: 'run-1', slots: [{ activity_instance_id: 'member' }], rounds: [] }],
        selectedActivity: member,
        activityInstances: [standalone, member],
    };
    const { result } = renderHook((props) => useSessionGoalsViewModel(props), { initialProps: options });
    expect([...result.current.selectedActivityGoalIds]).toEqual(['front-lever']);
    expect([...result.current.selectedActivityAncestorIds]).toEqual(['root']);
    expect(result.current.activityHierarchy.map((goal) => goal.id)).toEqual(['root', 'front-lever']);
    expect(result.current.evidenceGoalIds.has('front-lever')).toBe(true);
    expect(result.current.completedEvidenceGoalIds.has('front-lever')).toBe(true);
});
