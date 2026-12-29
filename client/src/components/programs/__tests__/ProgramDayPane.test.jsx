import React from 'react';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';

import ProgramDayPane from '../ProgramDayPane';
import { adaptColorForTheme, parseHex } from '../../../utils/themeColors';

// The rgb() a stored colour renders as in the dark theme.
const themed = (hex, minContrast) => `rgb(${parseHex(adaptColorForTheme(hex, 'dark', minContrast)).map((channel) => Math.round(channel * 255)).join(', ')})`;

// Date notes are covered by ProgramDateNotes.test.jsx; they need a query client.
vi.mock('../ProgramDateNotes', () => ({ default: () => null, ProgramDateNoteComposer: () => null }));

const detail = {
    requirements: {
        requirements_met: false,
        completed_template_ids: [],
        required_template_ids: ['template-1'],
        completion_min_templates: 1,
    },
    occurrences: [{
        occurrence_key: 'day-1:2026-09-02',
        program_day_id: 'day-1',
        block: { id: 'block-1', name: 'Foundation', color: '#c05a24' },
        name: 'Strength day',
        definition_note: 'Keep two reps in reserve.',
        goal_ids: ['goal-1'],
        requirements: {
            requirements_met: false,
            completed_template_ids: [],
            required_template_ids: ['template-1'],
            completion_min_templates: null,
        },
        templates: [{
            id: 'template-1', name: 'Main work', color: '#336699', status: 'pending',
        }],
        credits: [],
    }],
    can_edit_credits: false,
    sessions: [],
};

function renderPane(overrides = {}) {
    const props = {
        rootId: 'root-1',
        date: '2026-09-02',
        today: '2026-09-02',
        summary: { state: 'scheduled_pending' },
        query: { data: { detail } },
        program: { id: 'program-1', name: 'Program' },
        goals: [{ id: 'goal-1', name: 'Build strength', type: 'ShortTermGoal' }],
        getGoalIcon: () => 'circle',
        getGoalColor: () => '#336699',
        onGoalClick: vi.fn(),
        ...overrides,
    };
    render(<MemoryRouter><ProgramDayPane {...props} /></MemoryRouter>);
    return props;
}

describe('ProgramDayPane', () => {
    it('lists the activities a day asks for, and logs the missing ones in a quick session', () => {
        const [occurrence] = detail.occurrences;
        renderPane({ query: { data: { detail: {
            ...detail,
            occurrences: [{
                ...occurrence,
                requirements: { ...occurrence.requirements, item_count: 3, completed_item_count: 1 },
                activities: [
                    { id: 'c1', activity_definition_id: 'lever', activity_name: 'Front Lever', is_required: true,
                        tags: [{ id: 't', name: 'Clean' }], status: 'completed' },
                    { id: 'c2', activity_definition_id: 'hspu', activity_name: 'Handstand Push Ups', is_required: false,
                        tags: [], status: 'pending' },
                ],
            }],
        } } } });

        const list = screen.getByRole('list', { name: 'Activities for Strength day' });
        expect(within(list).getByText('Front Lever').closest('li')).toHaveTextContent('✓Front LeverCleanDone');
        expect(within(list).getByText('Handstand Push Ups').closest('li')).toHaveTextContent('Optional');
        expect(screen.getByText('1 of 3 sessions and activities completed.')).toBeInTheDocument();
        expect(screen.getByRole('link', { name: 'Log in a quick session' }))
            .toHaveAttribute('href', '/root-1/create-session?source=quick&activities=hspu');
    });

    it('opens a blue status dropdown beside the name and offers all manual actions', async () => {
        const onSetDayStatus = vi.fn().mockResolvedValue(false);
        renderPane({
            query: { data: { detail: {
                ...detail,
                scheduled: true,
                status_source: 'manual',
                manual_status: 'rest',
            } } },
            onSetDayStatus,
        });

        const dayCard = screen.getByRole('heading', { name: 'Strength day' }).closest('section');
        const trigger = within(dayCard).getByRole('button', { name: /Change status for Strength day/ });
        expect(trigger.parentElement.className).toContain('dayStatusMenuRoot');
        expect(trigger).toHaveAttribute('aria-expanded', 'false');
        fireEvent.click(trigger);
        expect(trigger).toHaveAttribute('aria-expanded', 'true');
        expect(screen.getByText('Manual rest')).toBeInTheDocument();
        expect(screen.getAllByRole('group', { name: 'Day status options' })).toHaveLength(1);
        fireEvent.click(screen.getByRole('button', { name: 'Mark complete' }));
        fireEvent.click(screen.getByRole('button', { name: 'Mark rest' }));
        fireEvent.click(screen.getByRole('button', { name: 'Use automatic status' }));
        await waitFor(() => expect(onSetDayStatus.mock.calls.map(([status]) => status)).toEqual(['complete', 'rest', 'automatic']));
    });

    it('renders one date-level status control when definitions overlap', () => {
        renderPane({
            query: { data: { detail: {
                ...detail,
                scheduled: true,
                occurrences: [detail.occurrences[0], {
                    ...detail.occurrences[0],
                    occurrence_key: 'day-2:2026-09-02',
                    name: 'Second definition',
                }],
            } } },
        });

        expect(screen.getAllByRole('button', { name: /Change status for/ })).toHaveLength(1);
        fireEvent.click(screen.getByRole('button', { name: /Change status for Strength day/ }));
        expect(screen.getByText('This status applies to every scheduled definition on this date.')).toBeInTheDocument();
        expect(screen.getByRole('heading', { name: 'Second definition' }).closest('section')).not.toHaveTextContent('Day status');
    });

    it('closes the dropdown on Escape and returns focus to its blue-circle trigger', async () => {
        const onSetDayStatus = vi.fn().mockResolvedValue(true);
        renderPane({
            query: { data: { detail: { ...detail, scheduled: true } } },
            onSetDayStatus,
        });
        const trigger = screen.getByRole('button', { name: /Change status for Strength day/ });
        fireEvent.click(trigger);
        fireEvent.keyDown(document, { key: 'Escape' });
        expect(trigger).toHaveAttribute('aria-expanded', 'false');
        expect(trigger).toHaveFocus();

        fireEvent.click(trigger);
        fireEvent.click(screen.getByRole('button', { name: 'Mark rest' }));
        await waitFor(() => expect(trigger).toHaveAttribute('aria-expanded', 'false'));
        expect(onSetDayStatus).toHaveBeenCalledWith('rest');
        expect(trigger).toHaveFocus();
    });

    it('keeps future completion unavailable inside the day card', () => {
        renderPane({
            date: '2026-09-03',
            query: { data: { detail: { ...detail, scheduled: true } } },
        });

        fireEvent.click(screen.getByRole('button', { name: /Change status for Strength day/ }));
        expect(screen.getByRole('button', { name: 'Mark complete' })).toBeDisabled();
        expect(screen.getByRole('button', { name: 'Mark rest' })).toBeEnabled();
    });

    it('does not label a manually rested day as missed when its templates are incomplete', () => {
        renderPane({
            today: '2026-09-03',
            query: { data: { detail: {
                ...detail,
                scheduled: true,
                status_source: 'manual',
                manual_status: 'rest',
            } } },
        });

        expect(screen.getByRole('button', { name: /Manual rest/ })).toBeInTheDocument();
        expect(screen.getByRole('button', { name: /Manual rest/ })).not.toHaveTextContent('✗');
        expect(screen.queryByRole('img', { name: 'Strength day: missed' })).not.toBeInTheDocument();
    });

    it('renders a single exact start action for an incomplete current-day occurrence', () => {
        const props = renderPane();

        expect(screen.queryByRole('img', { name: /Strength day/ })).not.toBeInTheDocument();
        expect(screen.getByRole('link', { name: 'Start Main work' })).toHaveAttribute(
            'href',
            '/root-1/create-session?program_id=program-1&program_day_id=day-1&date=2026-09-02&template_id=template-1',
        );
        const startLink = screen.getByRole('link', { name: 'Start Main work' });
        expect(within(startLink).getByText('Start')).toBeInTheDocument();
        expect(within(startLink).getByTitle('Main work').className).toContain('sizeSm');
        // Template colours are made readable for the theme (dark here): text 5.5:1 (it sits on its own tint), border 3:1.
        expect(screen.getByTitle('Main work')).toHaveStyle({
            borderColor: themed('#336699'),
            color: themed('#336699', 5.5),
        });
        expect(screen.getByText('Foundation')).toHaveStyle({ color: 'rgb(192, 90, 36)' });
        expect(screen.queryByText('Noisy activity detail')).not.toBeInTheDocument();
        fireEvent.click(screen.getByRole('button', { name: 'Build strength' }));
        expect(props.onGoalClick).toHaveBeenCalledWith(props.goals[0]);
        expect(screen.queryByRole('button', { name: 'Edit definition' })).not.toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Remove from this date' })).not.toBeInTheDocument();
        expect(screen.queryByText('Attach a goal…')).not.toBeInTheDocument();
        expect(screen.getByText(/1 needed to meet this day/)).toBeInTheDocument();
    });

    it('uses the Sessions completion check treatment instead of a text status badge', () => {
        const completedSession = {
            id: 'session-1',
            name: 'Main work session',
            template_id: 'template-1',
            session_start: '2026-09-02T14:00:00Z',
            session_end: '2026-09-02T14:20:00Z',
            total_duration_seconds: 1200,
            completed: true,
            is_paused: false,
            template: { id: 'template-1', name: 'Main work', color: '#0dbdc9' },
            activity_summaries: [{
                id: 'activity-1', name: 'Noisy activity detail', duration_seconds: 300, completed: true,
            }],
        };
        const completedDetail = {
            ...detail,
            scheduled: true,
            state: 'scheduled_met',
            occurrences: [{
                ...detail.occurrences[0],
                requirements: {
                    ...detail.occurrences[0].requirements,
                    requirements_met: true,
                    completed_template_ids: ['template-1'],
                },
                templates: [{ ...detail.occurrences[0].templates[0], status: 'completed' }],
                credits: [{ session_id: 'session-1', template_id: 'template-1', source: 'linked' }],
            }],
            sessions: [{ ...completedSession, relation: 'credited', credit: { source: 'linked', template_id: 'template-1' } }],
        };
        renderPane({ query: { data: { detail: completedDetail } } });

        expect(screen.getByRole('button', { name: /Change status for Strength day/ })).toHaveTextContent('✓');
        expect(screen.queryByRole('img', { name: 'Strength day: requirements met' })).not.toBeInTheDocument();
        expect(screen.getByLabelText('Main work session: completed')).toBeInTheDocument();
        const sessionLink = screen.getByRole('link', { name: /Main work.*completed/i });
        expect(sessionLink).toHaveAttribute('href', '/root-1/session/session-1');
        const timing = sessionLink.parentElement.nextElementSibling;
        expect(timing).toHaveTextContent('Start 2:00 PM');
        expect(timing).toHaveTextContent('End 2:20 PM');
        expect(timing).toHaveTextContent('20 minutes');
        expect(within(sessionLink).getByTitle('Main work')).toHaveStyle({ color: 'rgb(13, 189, 201)' });
        expect(screen.getAllByTitle('Main work')).toHaveLength(1);
        expect(screen.queryByRole('link', { name: /Start Main work/ })).not.toBeInTheDocument();
        expect(screen.queryByText('Noisy activity detail')).not.toBeInTheDocument();
        expect(screen.queryByText('completed')).not.toBeInTheDocument();
    });

    it('shows an x only after an incomplete program day has closed', () => {
        renderPane({
            today: '2026-09-03',
            query: { data: { detail: { ...detail, scheduled: true, state: 'scheduled_missed' } } },
        });

        expect(screen.getByRole('button', { name: /Change status for Strength day/ })).toHaveTextContent('✗');
        expect(screen.queryByRole('img', { name: 'Strength day: missed' })).not.toBeInTheDocument();
        expect(screen.queryByRole('link', { name: /Start Main work/ })).not.toBeInTheDocument();
    });

    it('continues an active template instead of offering a duplicate session', () => {
        const activeSession = {
            id: 'session-active', name: 'Main work session', template_id: 'template-1', completed: false,
        };
        const activeDetail = {
            ...detail,
            occurrences: [{
                ...detail.occurrences[0],
                templates: [{ ...detail.occurrences[0].templates[0], status: 'in_progress' }],
                credits: [{ session_id: 'session-active', template_id: 'template-1', source: 'template_match' }],
            }],
            sessions: [{ ...activeSession, relation: 'credited', credit: { source: 'template_match' } }],
        };
        renderPane({ query: { data: { detail: activeDetail } } });

        expect(screen.getByRole('link', { name: 'Continue Main work' })).toHaveAttribute(
            'href', '/root-1/session/session-active',
        );
        expect(within(screen.getByRole('link', { name: 'Continue Main work' })).getByText('Continue')).toBeInTheDocument();
        expect(screen.queryByRole('link', { name: 'Start Main work' })).not.toBeInTheDocument();
    });

    it('uses each outstanding template color while keeping actions aligned', () => {
        const multiTemplateDetail = {
            ...detail,
            occurrences: [{
                ...detail.occurrences[0],
                templates: [
                    detail.occurrences[0].templates[0],
                    { id: 'template-2', name: 'Review', color: '#0dbdc9', status: 'pending' },
                ],
            }],
        };
        renderPane({ query: { data: { detail: multiTemplateDetail } } });

        expect(screen.getByRole('link', { name: 'Start Main work' }).className).toContain('startAction');
        expect(screen.getByRole('link', { name: 'Start Review' }).className).toContain('startAction');
        expect(screen.getByTitle('Main work')).toHaveStyle({ color: themed('#336699', 5.5) });
        expect(screen.getByTitle('Review')).toHaveStyle({ color: themed('#0dbdc9', 5.5) });
    });

    it('offers every program day and a new day on an empty date, whichever block it is in', () => {
        const onScheduleDay = vi.fn();
        const onCreateDay = vi.fn();
        const later = { id: 'later', name: 'Later', day_number: 2 };
        const reusable = { id: 'reusable-1', name: 'Reusable', day_number: 1 };
        renderPane({
            query: { data: { detail: { occurrences: [], sessions: [] } } },
            program: { id: 'program-1', name: 'Program', days: [later, reusable] },
            onScheduleDay,
            onCreateDay,
        });

        expect(screen.getAllByRole('button', { name: /^Schedule / }).map((button) => button.textContent))
            .toEqual(['Schedule Reusable', 'Schedule Later']);
        fireEvent.click(screen.getByRole('button', { name: 'Schedule Reusable' }));
        fireEvent.click(screen.getByRole('button', { name: 'New program day' }));
        expect(onScheduleDay).toHaveBeenCalledWith('2026-09-02', reusable);
        expect(onCreateDay).toHaveBeenCalledWith('2026-09-02');
    });

    it('names the block and tracked week of a program day, and nothing outside every block', () => {
        const withWeek = { ...detail, occurrences: [{ ...detail.occurrences[0], block: { ...detail.occurrences[0].block, week_index: 2 } }] };
        const { unmount } = render(<MemoryRouter><ProgramDayPane rootId="root-1" date="2026-09-02" today="2026-09-02" query={{ data: { detail: withWeek } }} program={{ id: 'program-1' }} /></MemoryRouter>);
        expect(screen.getByText('Foundation · Week 2')).toBeInTheDocument();
        unmount();

        renderPane({ query: { data: { detail: { ...detail, occurrences: [{ ...detail.occurrences[0], block: null }] } } } });
        expect(screen.getByRole('heading', { name: 'Strength day' })).toBeInTheDocument();
        expect(screen.queryByText('Foundation')).not.toBeInTheDocument();
    });

    it('offers no planning actions on a date that already has its program day', () => {
        renderPane({
            program: { id: 'program-1', name: 'Program', days: [{ id: 'reusable-1', name: 'Reusable' }] },
        });

        expect(screen.queryByRole('heading', { name: 'Plan this day' })).not.toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Schedule Reusable' })).not.toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'New program day' })).not.toBeInTheDocument();
    });

    describe('goal cards for the date', () => {
        const goal = { id: 'goal-9', name: 'Tuck Planche', type: 'ImmediateGoal', deadline: '2026-09-02' };
        const row = { goal, icon: { shape: 'circle', color: '#3399cc', secondaryColor: '#111111', isSmart: false } };
        const dayGoals = (groups) => ({ due: [], completed: [], reviews: [], ...groups });
        const card = (kind) => screen.queryByRole('region', { name: `${kind} on this date` });

        it('leaves the date to the pane header and opens the goal', () => {
            const onGoalClick = vi.fn();
            renderPane({ dayGoals: dayGoals({ due: [row] }), onGoalClick });
            const due = card('Goals due');
            expect(within(due).queryByText('Wed, Sep 2, 2026')).not.toBeInTheDocument();
            fireEvent.click(within(due).getByRole('button', { name: /Tuck Planche/ }));
            expect(onGoalClick).toHaveBeenCalledWith(goal);
        });

        it('sits beneath the program day card', () => {
            renderPane({ dayGoals: dayGoals({ due: [row] }) });
            const headings = screen.getAllByRole('heading', { level: 3 });
            expect(card('Goals due')).toContainElement(headings.at(-1));
            expect(headings.length).toBeGreaterThan(1);
        });

        it('heads completed goals "Goals completed", never "Goals due"', () => {
            renderPane({ dayGoals: dayGoals({ completed: [row] }) });
            expect(within(card('Goals completed')).getByRole('heading', { name: 'Goals completed' })).toBeInTheDocument();
            expect(card('Goals due')).not.toBeInTheDocument();
        });

        it('offers Review once the review day has come', () => {
            const onReviewGoal = vi.fn();
            const onGoalClick = vi.fn();
            renderPane({ dayGoals: dayGoals({ reviews: [row] }), onReviewGoal, onGoalClick });
            fireEvent.click(within(card('Goal reviews')).getByRole('button', { name: 'Review Tuck Planche' }));
            expect(onReviewGoal).toHaveBeenCalledWith(goal);
            expect(onGoalClick).not.toHaveBeenCalled();
        });

        it('only says when, before the review day', () => {
            const onGoalClick = vi.fn();
            renderPane({ dayGoals: dayGoals({ reviews: [row] }), today: '2026-09-01', onReviewGoal: vi.fn(), onGoalClick });
            const reviews = card('Goal reviews');
            expect(within(reviews).getByText('Review on Sep 2')).toBeInTheDocument();
            expect(within(reviews).queryByRole('button', { name: 'Review Tuck Planche' })).not.toBeInTheDocument();
            fireEvent.click(within(reviews).getByRole('button', { name: /Tuck Planche/ }));
            expect(onGoalClick).toHaveBeenCalledWith(goal);
        });

        it('still shows on a date with no program schedule', () => {
            renderPane({ dayGoals: dayGoals({ due: [row] }), query: { data: { detail: null } } });
            expect(card('Goals due')).toBeInTheDocument();
            expect(screen.getByText(/No program schedule/)).toBeInTheDocument();
        });

        it('stays out of the way with no goals', () => {
            renderPane();
            ['Goals due', 'Goals completed', 'Goal reviews'].forEach((kind) => expect(card(kind)).not.toBeInTheDocument());
        });
    });
});
