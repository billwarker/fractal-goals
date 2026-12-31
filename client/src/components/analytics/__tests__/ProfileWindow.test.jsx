import React from 'react';

import { fireEvent, render as renderBase, screen, waitFor } from '@testing-library/react';

import { QueryClient, QueryClientProvider } from '@tanstack/react-query';

const render = (element) => {
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    return renderBase(element, { wrapper: ({ children }) => <QueryClientProvider client={client}>{children}</QueryClientProvider> });
};

import ProfileWindow from '../ProfileWindow';

const scatterPlot = vi.fn(() => <div>Scatter Plot</div>);

vi.mock('../ScatterPlot', () => ({
    default: (props) => scatterPlot(props),
}));

vi.mock('../GoalCompletionTimeline', () => ({ default: () => <div /> }));
vi.mock('../GoalTimeDistribution', () => ({ default: () => <div /> }));
vi.mock('../StreakTimeline', () => ({ default: () => <div /> }));
vi.mock('react-chartjs-2', () => ({
    Bar: () => <div />,
    Line: () => <div />,
}));
vi.mock('../../../contexts/GoalLevelsContext', () => ({
    useGoalLevels: () => ({
        getGoalColor: () => '#2255DD',
    }),
}));
describe('ProfileWindow', () => {
    beforeAll(() => {
        global.ResizeObserver = class {
            observe() {}
            disconnect() {}
        };
    });

    beforeEach(() => {
        scatterPlot.mockClear();
    });

    it.each([
        { evidenceLoading: true },
        { evidenceLoading: false, hasMoreEvidence: true },
    ])('holds the chart until history is complete: %o', async (loadingState) => {
        const activity = { id: 'activity-1', name: 'Squat' };
        const data = { sessions: [], activities: [activity], activityGroups: [], activityInstances: {}, rootId: null };
        const props = {
            windowState: { selectedCategory: 'activities', selectedVisualization: 'scatterPlot', selectedActivity: activity },
            updateWindowState: vi.fn(),
        };
        const { rerender } = render(<ProfileWindow {...props} data={{ ...data, ...loadingState }} />);
        expect(await screen.findByRole('status')).toHaveTextContent('Loading');
        expect(scatterPlot).not.toHaveBeenCalled();
        rerender(<ProfileWindow {...props} data={{ ...data, hasMoreEvidence: false }} />);
        await waitFor(() => expect(scatterPlot).toHaveBeenCalled());
        await waitFor(() => expect(screen.queryByRole('status')).not.toBeInTheDocument());
    });

    it('offers retry instead of rendering partial history after a continuation fails', () => {
        const loadMoreEvidence = vi.fn();
        render(<ProfileWindow
            data={{ sessions: [], activities: [], activityGroups: [], activityInstances: {}, rootId: null,
                hasMoreEvidence: true, evidenceError: new Error('offline'), loadMoreEvidence }}
            windowState={{ selectedCategory: 'activities', selectedVisualization: 'scatterPlot' }}
            updateWindowState={vi.fn()}
        />);
        expect(screen.getByRole('alert')).toBeInTheDocument();
        expect(scatterPlot).not.toHaveBeenCalled();
        fireEvent.click(screen.getByRole('button', { name: 'Retry', exact: true }));
        expect(loadMoreEvidence).toHaveBeenCalledTimes(1);
    });

    it('renders the selected activity scatter plot view', async () => {
        render(
            <ProfileWindow
                data={{
                    sessions: [],
                    goalAnalytics: { goals: [], summary: {} },
                    activities: [
                        { id: 'activity-1', name: 'Squat', group_id: 'group-1' },
                    ],
                    activityGroups: [
                        { id: 'group-1', name: 'Lower Body', parent_id: null },
                    ],
                    activityInstances: {
                        'activity-1': [{ id: 'instance-1' }],
                    },
                    formatDuration: (seconds) => `${seconds}s`,
                    rootId: null,
                }}
                windowState={{
                    selectedCategory: 'activities',
                    selectedVisualization: 'scatterPlot',
                    selectedActivity: { id: 'activity-1', name: 'Squat', group_id: 'group-1' },
                    selectedMetricX: { id: 'reps', name: 'Reps', unit: 'count' },
                    selectedMetricY: { id: 'weight', name: 'Weight', unit: 'lbs' },
                    selectedMetric: 'weight',
                    selectedMetricY2: null,
                    setsHandling: 'top',
                    selectedSplit: 'all',
                    selectedGoal: null,
                    selectedGoalChart: 'duration',
                }}
                updateWindowState={vi.fn()}
            />
        );

        expect(screen.getByText('Metric Scatter Plot')).toBeInTheDocument();
        // The chart is lazy-loaded.
        expect(await screen.findByText('Scatter Plot')).toBeInTheDocument();
        expect(scatterPlot).toHaveBeenCalledWith(expect.objectContaining({
            selectedActivity: expect.objectContaining({ id: 'activity-1', name: 'Squat' }),
            selectedMetricX: expect.objectContaining({ id: 'reps' }),
            selectedMetricY: expect.objectContaining({ id: 'weight' }),
        }));
    });

    it('uses a single globally scoped activity as the effective activity selection', () => {
        render(
            <ProfileWindow
                data={{
                    sessions: [],
                    goalAnalytics: { goals: [], summary: {} },
                    activities: [
                        { id: 'activity-1', name: 'Squat', group_id: 'group-1' },
                        { id: 'activity-2', name: 'Press', group_id: 'group-1' },
                    ],
                    activityGroups: [
                        { id: 'group-1', name: 'Strength', parent_id: null },
                    ],
                    activityInstances: {
                        'activity-1': [{ id: 'instance-1' }],
                        'activity-2': [{ id: 'instance-2' }],
                    },
                    formatDuration: (seconds) => `${seconds}s`,
                    rootId: null,
                }}
                windowState={{
                    selectedCategory: 'activities',
                    selectedVisualization: 'scatterPlot',
                    selectedActivity: null,
                    selectedGoal: null,
                }}
                globalFilters={{
                    activities: { activityIds: ['activity-1'], groupIds: [] },
                }}
                updateWindowState={vi.fn()}
            />
        );

        expect(scatterPlot).toHaveBeenCalledWith(expect.objectContaining({
            selectedActivity: expect.objectContaining({ id: 'activity-1', name: 'Squat' }),
        }));
    });

    it('does not infer a single activity when the global scope contains multiple activities', () => {
        render(
            <ProfileWindow
                data={{
                    sessions: [],
                    goalAnalytics: { goals: [], summary: {} },
                    activities: [
                        { id: 'activity-1', name: 'Squat', group_id: 'group-1' },
                        { id: 'activity-2', name: 'Press', group_id: 'group-1' },
                    ],
                    activityGroups: [],
                    activityInstances: {},
                    formatDuration: (seconds) => `${seconds}s`,
                    rootId: null,
                }}
                windowState={{
                    selectedCategory: 'activities',
                    selectedVisualization: 'scatterPlot',
                    selectedActivity: null,
                    selectedGoal: null,
                }}
                globalFilters={{
                    activities: { activityIds: ['activity-1', 'activity-2'], groupIds: [] },
                }}
                updateWindowState={vi.fn()}
            />
        );

        expect(screen.getByText('Select an activity in the filters panel')).toBeInTheDocument();
    });

    it('selects visualizations with keyed default state', () => {
        const updateWindowState = vi.fn();

        render(
            <ProfileWindow
                data={{
                    sessions: [],
                    goalAnalytics: { goals: [], summary: {} },
                    activities: [],
                    activityGroups: [],
                    activityInstances: {},
                    formatDuration: (seconds) => `${seconds}s`,
                    rootId: null,
                }}
                windowState={{
                    selectedCategory: 'activities',
                    selectedVisualization: null,
                    selectedActivity: null,
                    selectedGoal: null,
                    visualizationState: { metric: 'duration', limit: 8 },
                    visualizationStateByKey: {
                        'activities:activityFrequency': { metric: 'duration', showGroups: false, limit: 8 },
                    },
                }}
                updateWindowState={updateWindowState}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: /Activity Trends/ }));

        expect(updateWindowState).toHaveBeenCalledWith(expect.objectContaining({
            selectedVisualization: 'activityTrends',
            visualizationState: { grain: 'auto' },
            visualizationStateByKey: expect.objectContaining({
                'activities:activityFrequency': { metric: 'duration', showGroups: false, limit: 8 },
                'activities:activityTrends': { grain: 'auto' },
            }),
        }));
    });

    it('shows visualization-specific SQL for activity totals', () => {
        render(
            <ProfileWindow
                data={{
                    sessions: [],
                    goalAnalytics: { goals: [], summary: {} },
                    activities: [
                        { id: 'activity-1', name: 'Squat', group_id: 'group-1' },
                    ],
                    activityGroups: [
                        { id: 'group-1', name: 'Strength', parent_id: null },
                    ],
                    activityInstances: {
                        'activity-1': [{ id: 'instance-1', completed: true }],
                    },
                    formatDuration: (seconds) => `${seconds}s`,
                    rootId: null,
                }}
                windowState={{
                    selectedCategory: 'activities',
                    selectedVisualization: 'activityFrequency',
                    visualizationState: { metric: 'instances', showGroups: false, limit: 8 },
                    selectedActivity: null,
                    selectedGoal: null,
                }}
                updateWindowState={vi.fn()}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Show chart query' }));

        const sql = screen.getByText((content) => content.includes('FROM activity_instances ai'));
        expect(sql).toHaveTextContent('JOIN activity_definitions ad ON ad.id = ai.activity_definition_id');
        expect(sql).toHaveTextContent('COUNT(ai.id) AS completed_instances');
        expect(sql).toHaveTextContent('GROUP BY ad.name');
        expect(sql).toHaveTextContent('ORDER BY completed_instances DESC, activity_name ASC');
        expect(sql).toHaveTextContent('LIMIT 8');
    });

    it('hides chart SQL affordances when query inspection is disabled', () => {
        render(
            <ProfileWindow
                data={{
                    sessions: [],
                    goalAnalytics: { goals: [], summary: {} },
                    activities: [{ id: 'activity-1', name: 'Squat', group_id: 'group-1' }],
                    activityGroups: [],
                    activityInstances: { 'activity-1': [{ id: 'instance-1', completed: true }] },
                    formatDuration: (seconds) => `${seconds}s`,
                    rootId: null,
                }}
                windowState={{
                    selectedCategory: 'activities',
                    selectedVisualization: 'activityFrequency',
                    visualizationState: { metric: 'instances', showGroups: false, limit: 8 },
                    selectedActivity: null,
                    selectedGoal: null,
                }}
                updateWindowState={vi.fn()}
                showQueryInspector={false}
            />
        );

        expect(screen.queryByRole('button', { name: 'Show chart query' })).not.toBeInTheDocument();
        expect(screen.queryByText('Chart Query')).not.toBeInTheDocument();
    });

    it('renames a chart from its header and drops the name when the chart is replaced', () => {
        const updateWindowState = vi.fn();
        const data = { sessions: [], goalAnalytics: { goals: [], summary: {} }, activities: [], activityGroups: [], activityInstances: {}, rootId: null };
        const windowState = { selectedCategory: 'activities', selectedVisualization: 'activityFrequency', selectedActivity: null, selectedGoal: null };
        const { rerender } = render(<ProfileWindow data={data} windowState={windowState} updateWindowState={updateWindowState} chartNumber={2} />);

        fireEvent.click(screen.getByRole('button', { name: /^Rename / }));
        fireEvent.change(screen.getByRole('textbox', { name: 'Chart name' }), { target: { value: '  Weekly volume  ' } });
        fireEvent.keyDown(screen.getByRole('textbox', { name: 'Chart name' }), { key: 'Enter' });
        expect(updateWindowState).toHaveBeenLastCalledWith({ chartTitle: 'Weekly volume' });

        rerender(<ProfileWindow data={data} windowState={{ ...windowState, chartTitle: 'Weekly volume' }} updateWindowState={updateWindowState} chartNumber={2} />);
        expect(screen.getByText('Weekly volume')).toBeInTheDocument();
        expect(screen.getByText('2')).toBeInTheDocument();

        fireEvent.click(screen.getByRole('button', { name: 'Rename Weekly volume' }));
        fireEvent.keyDown(screen.getByRole('textbox', { name: 'Chart name' }), { key: 'Escape' });
        expect(updateWindowState).toHaveBeenCalledTimes(1);

        fireEvent.click(screen.getByTitle('Go Back'));
        expect(updateWindowState).toHaveBeenLastCalledWith(expect.objectContaining({ selectedVisualization: null, chartTitle: null }));
    });

    it('closes the split menu on a press elsewhere or Esc, but not on one inside it', () => {
        const onSplit = vi.fn();
        render(<ProfileWindow
            data={{ sessions: [], activities: [], activityGroups: [], activityInstances: {}, rootId: null }}
            windowState={{}}
            updateWindowState={vi.fn()}
            canSplit
            onSplit={onSplit}
        />);
        const open = () => fireEvent.click(screen.getByRole('button', { name: 'Split panel', exact: true }));
        const item = () => screen.queryByRole('menuitem', { name: 'Split Vertical' });

        open();
        fireEvent.pointerDown(document.body);
        expect(item()).not.toBeInTheDocument();

        open();
        fireEvent.keyDown(document.activeElement, { key: 'Escape' });
        expect(item()).not.toBeInTheDocument();

        open();
        fireEvent.pointerDown(item());
        fireEvent.click(item());
        expect(onSplit).toHaveBeenCalledWith('vertical');
    });
});
