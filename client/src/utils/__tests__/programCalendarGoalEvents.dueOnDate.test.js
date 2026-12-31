// @vitest-environment node
import { describe, expect, it } from 'vitest';

import { goalsBadgedOnDate } from '../programCalendarGoalEvents';

describe('goalsBadgedOnDate', () => {
    const event = (start, extendedProps) => ({ start, extendedProps });
    const goal = { id: 'due', name: 'Tuck Planche', type: 'ImmediateGoal' };
    const icon = { shape: 'triangle' };

    it.each([
        ['due', {}],
        ['completed', { goalCompleted: true }],
        ['reviews', { goalCompleted: false, isReview: true }],
    ])('puts a goal under "%s" by its badge, as the goal record rather than the event props', (group, props) => {
        const groups = goalsBadgedOnDate([event('2026-09-02', { type: 'goal', goalId: 'due', goalIcon: icon, ...props })], '2026-09-02', [goal]);
        expect(groups).toEqual({ due: [], completed: [], reviews: [], [group]: [{ goal, icon }] });
    });

    it('leaves out other dates, other events and unknown goals', () => {
        expect(goalsBadgedOnDate([
            event('2026-09-03', { type: 'goal', goalId: 'due' }),
            event('2026-09-02', { type: 'session' }),
            event('2026-09-02', { type: 'goal', goalId: 'missing' }),
        ], '2026-09-02', [goal])).toEqual({ due: [], completed: [], reviews: [] });
    });
});
