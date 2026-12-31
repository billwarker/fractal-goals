import React from 'react';
import { render, screen, within } from '@testing-library/react';

import SessionSectionGrid, { packIntoStacks } from '../SessionSectionGrid';
import activityCardStyles from '../ActivityCard.module.css';

describe('SessionSectionGrid', () => {
    it('renders activities and compact circuit work in their stored section order', () => {
        const { container } = render(
            <SessionSectionGrid
                sections={[
                    {
                        name: 'Exercises',
                        duration_minutes: 60,
                        items: [
                            {
                                type: 'activity',
                                activity_instance_id: 'instance-1',
                                activity: {
                                    id: 'instance-1',
                                    instance_id: 'instance-1',
                                    activity_id: 'activity-1',
                                    type: 'activity',
                                    name: 'Hollow Hold',
                                    completed: true,
                                    duration_seconds: 30,
                                    sets: [],
                                    metrics: [],
                                },
                            },
                            {
                                type: 'circuit',
                                circuit_run_id: 'circuit-1',
                                circuit: {
                                    id: 'circuit-1',
                                    name: 'Strength Pair',
                                    status: 'completed',
                                    completed_at: '2026-07-21T18:00:00Z',
                                    duration_seconds: 90,
                                    round_count: 1,
                                    slots: [
                                        { id: 'slot-1', activity_name: 'L-Sit Chin Ups' },
                                        { id: 'slot-2', activity_name: 'Dumbbell Bench Press' },
                                    ],
                                    rounds: [
                                        {
                                            id: 'round-1',
                                            round_number: 1,
                                            members: [
                                                {
                                                    id: 'member-1',
                                                    circuit_run_slot_id: 'slot-1',
                                                    metrics: [
                                                        { name: 'Reps', value: 8, unit: 'Count' },
                                                    ],
                                                },
                                                {
                                                    id: 'member-2',
                                                    circuit_run_slot_id: 'slot-2',
                                                    metrics: [
                                                        { name: 'Weight', value: 50, unit: 'Lbs' },
                                                        { name: 'Reps', value: 10, unit: 'Count' },
                                                    ],
                                                },
                                            ],
                                        },
                                    ],
                                },
                            },
                        ],
                    },
                ]}
                activities={[
                    {
                        id: 'activity-1',
                        metric_definitions: [],
                        split_definitions: [],
                    },
                ]}
            />,
        );

        expect(screen.getByText('02:00')).toBeInTheDocument();
        expect(screen.getByLabelText('Completed circuit')).toBeInTheDocument();
        expect(screen.getByText('Circuit')).toBeInTheDocument();
        expect(screen.getByText('1 round')).toBeInTheDocument();
        expect(screen.getByText('Round 1')).toBeInTheDocument();
        expect(screen.getByText('1.1')).toBeInTheDocument();
        expect(screen.getByText('1.2')).toBeInTheDocument();
        expect(screen.getByLabelText('L-Sit Chin Ups metrics')).toHaveTextContent('Reps:8 Count');
        expect(screen.getByLabelText('Dumbbell Bench Press metrics')).toHaveTextContent('Weight:50 Lbs');

        const renderedNames = Array.from(
            container.querySelectorAll('div, h4, span'),
        ).filter((node) => ['Hollow Hold', 'Strength Pair'].includes(node.textContent));
        expect(renderedNames.map((node) => node.textContent)).toEqual([
            'Hollow Hold',
            'Strength Pair',
        ]);

        const circuitCard = screen.getByText('Strength Pair').closest('article');
        expect(circuitCard).toHaveClass(activityCardStyles.activityCard);
        expect(circuitCard).toHaveClass(activityCardStyles.activityCardInstance);
        expect(within(circuitCard).getByText('Dumbbell Bench Press')).toBeInTheDocument();
        expect(screen.getByLabelText('L-Sit Chin Ups metrics').parentElement).toContainElement(
            screen.getByText('L-Sit Chin Ups'),
        );
    });

    it('shows a circuit\'s tags on the circuit and a round\'s on the round, not on members', () => {
        const scope = (id) => ({ id: `scope-${id}`, definition_id: id, name: id });
        render(
            <SessionSectionGrid
                sections={[{ name: 'Exercises', items: [{ type: 'circuit', circuit: {
                    id: 'circuit-1', name: 'Superset', round_count: 1, tags: [scope('strength')],
                    slots: [{ id: 'slot-1', activity_name: 'Push Ups' }],
                    rounds: [{ id: 'round-1', round_number: 1, tags: [scope('heavy')], members: [
                        { id: 'member-1', circuit_run_slot_id: 'slot-1', activity_instance_id: 'instance-1' },
                    ] }],
                } }] }]}
                activities={[]}
                activityInstances={[{ id: 'instance-1', tags: ['strength', 'heavy', 'form'].map((id) => ({ id, name: id })) }]}
            />,
        );
        expect(screen.getByLabelText('Circuit tags')).toHaveTextContent('strength');
        expect(screen.getByLabelText('Round 1 tags')).toHaveTextContent('heavy');
        expect(screen.getByLabelText('Push Ups activity tags').textContent).toBe('form');
        expect(screen.getAllByText('strength')).toHaveLength(1);
        expect(screen.getAllByText('heavy')).toHaveLength(1);
    });

    it('falls back to canonical activity set and instance metrics for circuit members', () => {
        render(
            <SessionSectionGrid
                sections={[
                    {
                        name: 'Exercises',
                        items: [
                            {
                                type: 'circuit',
                                circuit: {
                                    id: 'circuit-1',
                                    name: 'Strength Pair',
                                    round_count: 1,
                                    slots: [
                                        {
                                            id: 'slot-1',
                                            activity_definition_id: 'activity-1',
                                            activity_instance_id: 'instance-1',
                                            activity_name: 'L-Sit Chin Ups',
                                        },
                                        {
                                            id: 'slot-2',
                                            activity_definition_id: 'activity-2',
                                            activity_instance_id: 'instance-2',
                                            activity_name: 'Plank Hold',
                                        },
                                    ],
                                    rounds: [
                                        {
                                            id: 'round-1',
                                            round_number: 1,
                                            members: [
                                                {
                                                    id: 'member-1',
                                                    circuit_run_slot_id: 'slot-1',
                                                    activity_set_id: 'set-1',
                                                    metrics: [],
                                                },
                                                {
                                                    id: 'member-2',
                                                    circuit_run_slot_id: 'slot-2',
                                                    activity_instance_id: 'instance-2',
                                                    metrics: [],
                                                },
                                            ],
                                        },
                                    ],
                                },
                            },
                        ],
                    },
                ]}
                activities={[
                    {
                        id: 'activity-1',
                        metric_definitions: [{ id: 'metric-reps', name: 'Reps', unit: 'Count' }],
                    },
                    {
                        id: 'activity-2',
                        metric_definitions: [{ id: 'metric-time', name: 'Hold Time', unit: 'Seconds' }],
                    },
                ]}
                activityInstances={[
                    {
                        id: 'instance-1',
                        sets: [
                            {
                                id: 'set-1',
                                metrics: [{ metric_id: 'metric-reps', value: 8 }],
                            },
                        ],
                    },
                    {
                        id: 'instance-2',
                        metrics: [{ metric_id: 'metric-time', value: 30 }],
                    },
                ]}
            />,
        );

        expect(screen.getByLabelText('L-Sit Chin Ups metrics')).toHaveTextContent('Reps:8 Count');
        expect(screen.getByLabelText('Plank Hold metrics')).toHaveTextContent('Hold Time:30 Seconds');
    });

    it('keeps legacy activity-only sections working', () => {
        render(
            <SessionSectionGrid
                sections={[
                    {
                        name: 'Warm Up',
                        duration_minutes: 5,
                        activity_ids: ['instance-1'],
                    },
                ]}
                activities={[
                    {
                        id: 'activity-1',
                        metric_definitions: [],
                        split_definitions: [],
                    },
                ]}
                activityInstances={[
                    {
                        id: 'instance-1',
                        activity_definition_id: 'activity-1',
                        name: 'Arm Circles',
                        sets: [],
                        metrics: [],
                    },
                ]}
            />,
        );

        expect(screen.getByText('Arm Circles')).toBeInTheDocument();
        expect(screen.getByText('5 min (planned)')).toBeInTheDocument();
    });

    it('renders hierarchical circuit tags once and active-view progress hints', () => {
        render(
            <SessionSectionGrid
                deltaDisplayMode="percent"
                sections={[{
                    name: 'Work',
                    items: [{
                        type: 'circuit',
                        circuit: {
                            id: 'circuit-1',
                            name: 'Tagged circuit',
                            slots: [{
                                id: 'slot-1',
                                activity_definition_id: 'activity-1',
                                activity_instance_id: 'instance-1',
                                activity_name: 'Press',
                            }],
                            rounds: [{
                                id: 'round-1',
                                round_number: 1,
                                members: [{
                                    id: 'member-1',
                                    circuit_run_slot_id: 'slot-1',
                                    activity_set_id: 'set-1',
                                }],
                            }],
                        },
                    }],
                }]}
                activities={[{
                    id: 'activity-1',
                    metric_definitions: [{ id: 'metric-reps', name: 'Reps', unit: 'Count' }],
                }]}
                activityInstances={[{
                    id: 'instance-1',
                    tags: [{ id: 'tag-parent', name: 'Meet prep' }],
                    sets: [{
                        id: 'set-1',
                        tags: [{ id: 'tag-set', name: 'Heavy' }],
                        metrics: [{ metric_id: 'metric-reps', value: 8 }],
                    }],
                    progress_comparison: {
                        included: true,
                        metric_comparisons: [{
                            metric_id: 'metric-reps',
                            set_comparisons: [{ set_index: 0, previous_value: 6, pct_change: 33, improved: true }],
                        }],
                    },
                }]}
            />,
        );

        expect(screen.getAllByText('Meet prep')).toHaveLength(1);
        expect(screen.getAllByText('Heavy')).toHaveLength(1);
        expect(screen.getByText('(▲33%)')).toBeInTheDocument();
    });
});

describe('packIntoStacks', () => {
    it('stacks consecutive items while the stack stays within the tallest item height', () => {
        const heights = { a: 60, b: 60, c: 60, d: 300 };
        // 60 + 8 + 60 + 8 + 60 = 196 fits under 300; d needs its own stack
        expect(packIntoStacks(['a', 'b', 'c', 'd'], heights, 300).map((s) => s.keys))
            .toEqual([['a', 'b', 'c'], ['d']]);
    });

    it('starts a new stack once the next item would exceed the max height', () => {
        const heights = { a: 100, b: 100, c: 100 };
        // 100 + 8 + 100 = 208 fits under 220; adding c (316) does not
        expect(packIntoStacks(['a', 'b', 'c'], heights, 220).map((s) => s.keys))
            .toEqual([['a', 'b'], ['c']]);
    });

    it('keeps unmeasured items in their own stack', () => {
        expect(packIntoStacks(['a', 'b'], {}, 0).map((s) => s.keys))
            .toEqual([['a'], ['b']]);
    });
});
