import React from 'react';
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';

import GoalDetailModal from '../GoalDetailModal';
import { GOAL_DETAIL_NAVIGATION_EVENT } from '../../utils/navigationEvents';

const {
    mockUseGoalForm,
    mockResetForm,
    mockNotify,
    mockGoalAssociations,
    mockGoalMetrics,
    mockCreateGoalNote,
    mockDeleteGoalCompletionNotes,
} = vi.hoisted(() => ({
    mockUseGoalForm: vi.fn(),
    mockResetForm: vi.fn(),
    mockNotify: {
        success: vi.fn(),
        error: vi.fn(),
    },
    mockGoalAssociations: {
        activities: [],
        groups: [],
    },
    mockGoalMetrics: {
        metrics: null,
    },
    mockCreateGoalNote: vi.fn(() => Promise.resolve()),
    mockDeleteGoalCompletionNotes: vi.fn(() => Promise.resolve()),
}));

vi.mock('@tanstack/react-query', () => ({
    useQuery: () => ({
        data: [],
        isLoading: false,
        error: null,
    }),
    useMutation: () => ({
        mutateAsync: vi.fn(() => Promise.resolve()),
    }),
    useQueryClient: () => ({
        invalidateQueries: vi.fn(),
    }),
}));

vi.mock('../../contexts/GoalLevelsContext', () => ({
    useGoalLevels: () => ({
        getGoalColor: (type) => (type === 'Completed' ? '#10b981' : '#22d3ee'),
        getGoalSecondaryColor: () => '#0f172a',
        getGoalTextColor: (type) => (type === 'Completed' ? '#ffffff' : '#0f172a'),
        getGoalIcon: () => 'circle',
        getLevelByName: () => ({ icon: 'circle' }),
    }),
}));

vi.mock('../../hooks/useGoalForm', () => ({
    useGoalForm: (...args) => mockUseGoalForm(...args),
}));

vi.mock('../../hooks/useGoalQueries', () => ({
    useGoalAssociations: () => mockGoalAssociations,
    useGoalMetrics: () => mockGoalMetrics,
}));

vi.mock('../../hooks/useGoalNotes', () => ({
    useGoalNotes: () => ({
        notes: [],
        isLoading: false,
        error: null,
        createNote: mockCreateGoalNote,
        updateNote: vi.fn(() => Promise.resolve()),
        deleteNote: vi.fn(() => Promise.resolve()),
        deleteGoalCompletionNotes: mockDeleteGoalCompletionNotes,
        pinNote: vi.fn(() => Promise.resolve()),
        unpinNote: vi.fn(() => Promise.resolve()),
    }),
}));

vi.mock('../../utils/api', () => ({
    fractalApi: {
        setGoalAssociationsBatch: vi.fn(() => Promise.resolve()),
        setActivityGoals: vi.fn(() => Promise.resolve()),
    },
}));

vi.mock('../../utils/notify', () => ({
    default: mockNotify,
}));

vi.mock('../goals/goalDetailUtils', async (importOriginal) => ({ ...(await importOriginal()),
    getParentGoalInfo: () => null,
}));

vi.mock('../goals/goalDetailQueryUtils', () => ({
    invalidateGoalAssociationQueries: vi.fn(() => Promise.resolve()),
}));

vi.mock('../goals/GoalCompletionModal', () => ({
    default: ({ accentColor, completionNote, onCompletionNoteChange, attachmentDraft }) => (
        <div>
            <div>completion modal:{accentColor}</div>
            <textarea
                aria-label="Goal Completion Note"
                value={completionNote}
                onChange={(event) => onCompletionNoteChange(event.target.value)}
            />
            {attachmentDraft && (
                <button type="button" onClick={() => attachmentDraft.addAsset({ id: 'evidence', name: 'run.mp4' })}>
                    Add evidence
                </button>
            )}
        </div>
    ),
}));

vi.mock('../../hooks/useStorageConnections', () => ({
    useStorageConnections: () => ({ providers: [], limits: null }),
}));

vi.mock('../goals/GoalUncompletionModal', () => ({
    default: ({ accentColor }) => <div>uncompletion modal:{accentColor}</div>,
}));

vi.mock('../goals/GoalHeader', () => ({
    default: ({ name, onClose, goalStatus, headerTabs }) => (
        <div>
            <div>header:{name}:{goalStatus}</div>
            {headerTabs}
            <button onClick={onClose}>close modal</button>
        </div>
    ),
}));

vi.mock('../goals/GoalOptionsView', () => ({
    default: () => <div>goal options view</div>,
}));

vi.mock('../goals/GoalCreateFlow', () => ({
    default: ({ name, step }) => (
        <div>
            <div>create-flow:{name}:step-{step}</div>
        </div>
    ),
}));

vi.mock('../goals/GoalViewMode', () => ({
    default: ({ goal, setIsEditing, setViewState }) => (
        <div>
            <div>view:{goal?.name}</div>
            <button onClick={() => setIsEditing(true)}>edit goal</button>
            <button onClick={() => setViewState('goal-options')}>open options</button>
        </div>
    ),
}));

vi.mock('../goalDetail/GoalActivityHeatmap', () => ({
    default: ({ snapshotEntries }) => <section aria-label="Timeline">goal timeline view:{snapshotEntries ? 'snapshot' : 'live'}</section>,
}));

vi.mock('../goalDetail/ActivityAssociator', async () => {
    const ReactModule = await vi.importActual('react');

    function MockActivityAssociator({
        registerAssociateAction,
        registerAssociateCancelAction,
        onAssociationFlowChange,
        registerPickerFooterActions,
        activityGroups,
        associatedActivities,
        readOnly,
    }) {
        const [isDiscoveryActive, setIsDiscoveryActive] = ReactModule.useState(false);

        ReactModule.useEffect(() => {
            if (!registerAssociateAction) return undefined;
            registerAssociateAction(() => setIsDiscoveryActive(true));
            return () => registerAssociateAction(null);
        }, [registerAssociateAction]);

        ReactModule.useEffect(() => {
            if (!registerAssociateCancelAction) return undefined;
            registerAssociateCancelAction(() => setIsDiscoveryActive(false));
            return () => registerAssociateCancelAction(null);
        }, [registerAssociateCancelAction]);

        ReactModule.useEffect(() => {
            onAssociationFlowChange?.(isDiscoveryActive);
        }, [isDiscoveryActive, onAssociationFlowChange]);

        ReactModule.useEffect(() => {
            if (!registerPickerFooterActions) return undefined;
            if (!isDiscoveryActive) {
                registerPickerFooterActions(null);
                return undefined;
            }
            registerPickerFooterActions({
                selectedSummary: '2 activities',
                clearLabel: 'Clear',
                cancelLabel: 'Cancel',
                confirmLabel: 'Add Selected (2 activities)',
                canClear: true,
                canConfirm: true,
                onClear: vi.fn(),
                onCancel: () => setIsDiscoveryActive(false),
                onConfirm: vi.fn(),
            });
            return () => registerPickerFooterActions(null);
        }, [isDiscoveryActive, registerPickerFooterActions]);

        return ReactModule.createElement(
            'div',
            null,
            ReactModule.createElement('div', null, 'goal activities view'),
            ReactModule.createElement('div', null, readOnly ? 'read-only associator' : 'editable associator'),
            ...(associatedActivities || []).map((activity) => (
                ReactModule.createElement('div', { key: activity.id }, activity.name)
            )),
            ReactModule.createElement('div', null, `activity groups:${activityGroups.length}`),
            isDiscoveryActive
                ? ReactModule.createElement(
                    'div',
                    null,
                    ReactModule.createElement('div', null, 'activity association picker'),
                    ReactModule.createElement('button', { type: 'button' }, '+ Create New Activity Definition'),
                    ReactModule.createElement('button', { type: 'button' }, '+ Copy Existing Activity Definition'),
                    ReactModule.createElement('button', { type: 'button' }, '+ Create New Group')
                )
                : null
        );
    }

    return {
        default: MockActivityAssociator,
    };
});

vi.mock('../goals/GoalEditForm', () => ({
    default: ({ name, handleSave, handleCancel }) => (
        <div>
            <div>edit:{name}</div>
            <button onClick={handleSave}>save goal</button>
            <button onClick={handleCancel}>cancel edit</button>
        </div>
    ),
}));

describe('GoalDetailModal smoke coverage', () => {
    beforeEach(() => {
        vi.clearAllMocks();
        mockUseGoalForm.mockReturnValue({
            name: 'Deep Work',
            setName: vi.fn(),
            description: 'Focus on leverage work',
            setDescription: vi.fn(),
            deadline: '2026-04-01',
            setDeadline: vi.fn(),
            trackActivities: true,
            setTrackActivities: vi.fn(),
            startedAt: '',
            setStartedAt: vi.fn(),
            completionCondition: 'manual',
            setCompletionCondition: vi.fn(),
            conditionDraft: null,
            setConditionDraft: vi.fn(),
            resetForm: mockResetForm,
        startingValues: { name: 'Before', description: 'Focus on leverage work' },
        values: { name: 'Deep Work', description: 'Focus on leverage work' },
            errors: {},
            validateForm: vi.fn(() => true),
        });
        mockGoalMetrics.metrics = null;
    });

    it('renders view mode and forwards close requests', () => {
        const onClose = vi.fn();

        render(
            <GoalDetailModal
                isOpen={true}
                onClose={onClose}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={[]}
            />
        );

        expect(screen.getByText('view:Deep Work')).toBeInTheDocument();

        fireEvent.click(screen.getByText('close modal'));
        expect(onClose).toHaveBeenCalled();
    });

    it('keeps the shared header visible when switching to options view', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', parent_id: 'parent-1' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [
                        {
                            id: 'parent-1',
                            name: 'Parent',
                            attributes: { id: 'parent-1', type: 'MidTermGoal', level_id: 'level-mid' },
                            children: [],
                        },
                    ],
                }}
            />
        );

        expect(screen.getByText('header:Deep Work:active')).toBeInTheDocument();

        fireEvent.click(screen.getByText('open options'));

        await waitFor(() => {
            expect(screen.getByText('header:Deep Work:active')).toBeInTheDocument();
            expect(screen.getByText('goal options view')).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Cancel' }).closest('[style]')).toHaveStyle({
                '--completion-accent': '#22d3ee',
            });
        }, { timeout: 5000 });

        fireEvent.click(screen.getByRole('button', { name: 'Cancel' }));

        await waitFor(() => {
            expect(screen.getByText('view:Deep Work')).toBeInTheDocument();
            expect(screen.queryByText('goal options view')).not.toBeInTheDocument();
        }, { timeout: 5000 });
    });

    it('keeps the shared header visible and actions in the footer when confirming completion', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    completed: false,
                    attributes: {
                        id: 'goal-1',
                        type: 'ShortTermGoal',
                        completed: false,
                        allow_manual_completion: true,
                    },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Mark Complete' }));

        await waitFor(() => {
            expect(screen.getByText('header:Deep Work:active')).toBeInTheDocument();
            expect(screen.getByText('completion modal:#22d3ee')).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Cancel' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Complete Goal' }).closest('[style]')).toHaveStyle({
                '--completion-accent': '#22d3ee',
            });
        }, { timeout: 5000 });
    });

    it('saves attached evidence with the completion note, labelling it when there is no text', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{ id: 'goal-1', name: 'Deep Work', completed: false,
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', completed: false, allow_manual_completion: true } }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn(() => Promise.resolve())}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{ id: 'root-1', name: 'Root', attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' }, children: [] }}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Mark Complete' }));
        fireEvent.click(await screen.findByRole('button', { name: 'Add evidence' }));
        fireEvent.click(screen.getByRole('button', { name: 'Complete Goal' }));

        await waitFor(() => {
            expect(mockCreateGoalNote).toHaveBeenCalledWith(expect.objectContaining({
                content: 'Completion evidence',
                note_kind: 'goal_completion',
                attachments: [{ asset_id: 'evidence', alt_text: '' }],
            }));
        });
    });

    it('creates a special goal completion note before completing the goal', async () => {
        const onToggleCompletion = vi.fn(() => Promise.resolve());
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    completed: false,
                    attributes: {
                        id: 'goal-1',
                        type: 'ShortTermGoal',
                        completed: false,
                        allow_manual_completion: true,
                    },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={onToggleCompletion}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Mark Complete' }));
        fireEvent.change(await screen.findByLabelText('Goal Completion Note'), {
            target: { value: 'This milestone finally clicked.' },
        });
        fireEvent.click(screen.getByRole('button', { name: 'Complete Goal' }));

        await waitFor(() => {
            expect(mockCreateGoalNote).toHaveBeenCalledWith({
                content: 'This milestone finally clicked.',
                context_type: 'goal',
                context_id: 'goal-1',
                goal_id: 'goal-1',
                note_kind: 'goal_completion',
            });
            expect(onToggleCompletion).toHaveBeenCalledWith('goal-1', false, null);
        });
    });

    it('keeps the shared header visible and actions in the footer when confirming uncompletion', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    completed: true,
                    completed_at: '2026-05-03T18:03:00Z',
                    attributes: {
                        id: 'goal-1',
                        type: 'ShortTermGoal',
                        completed: true,
                        completed_at: '2026-05-03T18:03:00Z',
                        allow_manual_completion: true,
                    },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Mark Incomplete' }));

        await waitFor(() => {
            expect(screen.getByText('header:Deep Work:active')).toBeInTheDocument();
            expect(screen.getByText('uncompletion modal:#10b981')).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Cancel' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Mark Incomplete' }).closest('[style]')).toHaveStyle({
                '--completion-accent': '#10b981',
            });
        }, { timeout: 5000 });
    });

    it('removes goal completion notes before marking the goal incomplete', async () => {
        const onToggleCompletion = vi.fn(() => Promise.resolve());
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    completed: true,
                    completed_at: '2026-05-03T18:03:00Z',
                    attributes: {
                        id: 'goal-1',
                        type: 'ShortTermGoal',
                        completed: true,
                        completed_at: '2026-05-03T18:03:00Z',
                        allow_manual_completion: true,
                    },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={onToggleCompletion}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Mark Incomplete' }));
        fireEvent.click(await screen.findByRole('button', { name: 'Mark Incomplete' }));

        await waitFor(() => {
            expect(mockDeleteGoalCompletionNotes).toHaveBeenCalled();
            expect(onToggleCompletion).toHaveBeenCalledWith('goal-1', true, null);
        });
    });

    it('shows the timeline heatmap in its own Timeline tab instead of Details', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', parent_id: 'parent-1' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        await waitFor(() => {
            expect(screen.getByText('header:Deep Work:active')).toBeInTheDocument();
        }, { timeout: 5000 });
        expect(screen.getByText('view:Deep Work')).toBeInTheDocument();
        expect(screen.queryByRole('region', { name: 'Timeline' })).not.toBeInTheDocument();
        expect(screen.getByRole('button', { name: 'Edit', exact: true })).toBeInTheDocument();

        fireEvent.click(screen.getByRole('tab', { name: 'Timeline' }));

        expect(await screen.findByText('goal timeline view:live', {}, { timeout: 5000 })).toBeInTheDocument();
        expect(screen.queryByText('view:Deep Work')).not.toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Edit', exact: true })).not.toBeInTheDocument();
    });

    it('shows activities as a tab and moves associate action into the footer', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', parent_id: 'parent-1' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                activityDefinitions={[
                    {
                        id: 'activity-1',
                        name: 'Performance',
                        has_metrics: true,
                        metric_definitions: [{ id: 'metric-1', name: 'Quality', unit: 'rating' }],
                    },
                ]}
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('tab', { name: 'Activities' }));

        await waitFor(() => {
            expect(screen.getByText('goal activities view')).toBeInTheDocument();
            expect(screen.getByRole('button', { name: '+ Associate Activities' })).toBeInTheDocument();
        }, { timeout: 5000 });
    });

    it('passes provided activity groups into the activities view', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', parent_id: 'parent-1' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                activityDefinitions={[]}
                activityGroups={[{ id: 'group-1', name: 'Technique', parent_id: null }]}
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('tab', { name: 'Activities' }));

        await waitFor(() => {
            expect(screen.getByText('activity groups:1')).toBeInTheDocument();
        }, { timeout: 5000 });
    });

    it('keeps the Activities footer visible and turns Associate into Cancel during association flow', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', parent_id: 'parent-1' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        fireEvent.click(screen.getByRole('tab', { name: 'Activities' }));

        await waitFor(() => {
            expect(screen.getByRole('button', { name: '+ Associate Activities' })).toBeInTheDocument();
        }, { timeout: 5000 });

        fireEvent.click(screen.getByRole('button', { name: '+ Associate Activities' }));

        await waitFor(() => {
            expect(screen.getByText('activity association picker')).toBeInTheDocument();
            expect(screen.getByRole('button', { name: '+ Create New Activity Definition' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: '+ Copy Existing Activity Definition' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: '+ Create New Group' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Clear' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Cancel' })).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Add Selected (2 activities)' })).toBeInTheDocument();
            expect(screen.queryByRole('button', { name: '+ Associate Activities' })).not.toBeInTheDocument();
        }, { timeout: 5000 });

        fireEvent.click(screen.getByRole('button', { name: 'Cancel' }));

        await waitFor(() => {
            expect(screen.queryByText('activity association picker')).not.toBeInTheDocument();
            expect(screen.getByRole('button', { name: '+ Associate Activities' })).toBeEnabled();
        }, { timeout: 5000 });
    });

    it('cancels edit state when navigating from edit details to another tab', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal', parent_id: 'parent-1' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                mode="edit"
                treeData={{
                    id: 'root-1',
                    name: 'Root',
                    attributes: { id: 'root-1', type: 'UltimateGoal', level_id: 'level-root' },
                    children: [],
                }}
            />
        );

        expect(screen.getByText('edit:Deep Work')).toBeInTheDocument();

        fireEvent.click(screen.getByRole('tab', { name: 'Activities' }));

        await waitFor(() => {
            expect(mockResetForm).toHaveBeenCalled();
            expect(screen.getByText('goal activities view')).toBeInTheDocument();
            expect(screen.queryByRole('button', { name: 'Save' })).not.toBeInTheDocument();
            expect(screen.queryByRole('button', { name: 'Cancel' })).not.toBeInTheDocument();
        }, { timeout: 5000 });
    });

    it('awaits update saves before returning to view mode and shows a success toast', async () => {
        const onUpdate = vi.fn().mockResolvedValue({
            id: 'goal-1',
            name: 'Deep Work',
            attributes: {
                id: 'goal-1',
                type: 'ShortTermGoal',
                description: 'Focus on leverage work',
            },
        });

        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal' },
                }}
                onUpdate={onUpdate}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                mode="edit"
                treeData={[]}
            />
        );

        fireEvent.click(screen.getByText('save goal'));

        await waitFor(() => {
            // Only what changed, with what it held when the edit began.
            expect(onUpdate).toHaveBeenCalledWith('goal-1', { name: 'Deep Work', _base: { name: 'Before' } });
            expect(mockNotify.success).toHaveBeenCalledWith('Goal updated');
            expect(screen.getByText('view:Deep Work')).toBeInTheDocument();
        }, { timeout: 5000 });
    });

    it('closes when app navigation begins', () => {
        const onClose = vi.fn();

        render(
            <GoalDetailModal
                isOpen={true}
                onClose={onClose}
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: { id: 'goal-1', type: 'ShortTermGoal' },
                }}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={[]}
            />
        );

        act(() => {
            window.dispatchEvent(new CustomEvent(GOAL_DETAIL_NAVIGATION_EVENT));
        });

        expect(onClose).toHaveBeenCalled();
    });

    it('in read-only mode shows all tabs, renders snapshot activities, and hides edit affordances', async () => {
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                readOnly
                goal={{
                    id: 'goal-1',
                    name: 'Deep Work',
                    attributes: {
                        id: 'goal-1',
                        type: 'ShortTermGoal',
                        associated_activities: [
                            {
                                id: 'activity-snap-1',
                                name: 'Sight reading drill',
                                metric_definitions: [{ id: 'm1', name: 'Bars', unit: 'count' }],
                            },
                        ],
                        timeline_events: [],
                        notes: [],
                    },
                }}
                rootId="root-1"
                treeData={[]}
                activityGroups={[{ id: 'group-1', name: 'Reading', parent_id: null }]}
            />
        );

        expect(screen.getByRole('tab', { name: 'Details' })).toBeInTheDocument();
        expect(screen.getByRole('tab', { name: 'Timeline' })).toBeInTheDocument();
        expect(screen.getByRole('tab', { name: 'Activities' })).toBeInTheDocument();
        expect(screen.getByRole('tab', { name: 'Notes' })).toBeInTheDocument();

        // No edit / options / completion footer affordances.
        expect(screen.queryByRole('button', { name: 'Edit' })).not.toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Options' })).not.toBeInTheDocument();

        // The Activities tab renders the snapshot activities read-only (no remove control).
        fireEvent.click(screen.getByRole('tab', { name: 'Activities' }));
        await waitFor(() => {
            expect(screen.getByText('goal activities view')).toBeInTheDocument();
            expect(screen.getByText('read-only associator')).toBeInTheDocument();
            expect(screen.getByText('Sight reading drill')).toBeInTheDocument();
            expect(screen.getByText('activity groups:1')).toBeInTheDocument();
            expect(screen.queryByText('+ Associate Activities')).not.toBeInTheDocument();
        }, { timeout: 5000 });
    });

    it('renders create mode and submits through onCreate', async () => {
        const onCreate = vi.fn().mockResolvedValue({ id: 'goal-2', name: 'Deep Work' });

        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={null}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={[]}
                mode="create"
                onCreate={onCreate}
                parentGoal={{
                    id: 'parent-1',
                    attributes: { id: 'parent-1', type: 'ShortTermGoal' },
                }}
            />
        );

        expect(screen.getByText('create-flow:Deep Work:step-0')).toBeInTheDocument();

        fireEvent.click(screen.getByRole('button', { name: 'Create' }));

        await waitFor(() => {
            expect(onCreate).toHaveBeenCalledWith(expect.objectContaining({
                name: 'Deep Work',
                description: 'Focus on leverage work',
                deadline: '2026-04-01',
                parent_id: 'parent-1',
                completion_condition: 'manual',
            }));
        });
        expect(onCreate.mock.calls[0][0]).not.toHaveProperty('relevance_statement');
        expect(onCreate.mock.calls[0][0]).not.toHaveProperty('condition');
        expect(onCreate.mock.calls[0][0]).not.toHaveProperty('started_at');

        expect(mockNotify.success).toHaveBeenCalled();
    });

    const thresholdActivity = {
        id: 'activity-1',
        name: 'Performance',
        has_metrics: true,
        metric_definitions: [{ id: 'metric-1', name: 'Quality', unit: 'rating' }],
    };

    function renderCreateWithCondition(conditionDraft, onCreate) {
        mockUseGoalForm.mockReturnValue({
            ...mockUseGoalForm(),
            startedAt: '2026-03-01',
            completionCondition: 'activity_threshold',
            conditionDraft,
        });
        render(
            <GoalDetailModal
                isOpen={true}
                onClose={vi.fn()}
                goal={null}
                onUpdate={vi.fn()}
                onToggleCompletion={vi.fn()}
                onDelete={vi.fn()}
                rootId="root-1"
                treeData={[]}
                mode="create"
                onCreate={onCreate}
                activityDefinitions={[thresholdActivity]}
                parentGoal={{ id: 'parent-1', attributes: { id: 'parent-1', type: 'ShortTermGoal' } }}
            />
        );
    }

    it('submits an activity threshold condition and start date through onCreate', async () => {
        const onCreate = vi.fn().mockResolvedValue({ id: 'goal-2', name: 'Deep Work' });
        renderCreateWithCondition({
            activity_definition_id: 'activity-1',
            kind: 'single_session',
            measure: 'sets',
            min_sets: '3',
            required_count: '3',
            metric_definition_id: '',
            operator: '>=',
            target_value: '',
            rules: [{ metric_definition_id: 'metric-1', operator: '>=', value: '8.5' }],
        }, onCreate);

        fireEvent.click(screen.getByRole('button', { name: 'Create' }));

        await waitFor(() => {
            expect(onCreate).toHaveBeenCalledWith(expect.objectContaining({
                completion_condition: 'activity_threshold',
                started_at: '2026-03-01',
                condition: {
                    activity_definition_id: 'activity-1',
                    kind: 'single_session',
                    measure: 'sets',
                    min_sets: 3,
                    rules: [{ metric_definition_id: 'metric-1', operator: '>=', value: 8.5 }],
                },
            }));
        });
    });

    it('blocks saving an invalid activity threshold condition', async () => {
        const onCreate = vi.fn();
        renderCreateWithCondition({
            activity_definition_id: 'activity-1',
            kind: 'single_session',
            measure: 'sets',
            min_sets: '1',
            required_count: '3',
            metric_definition_id: '',
            operator: '>=',
            target_value: '',
            rules: [],
        }, onCreate);

        fireEvent.click(screen.getByRole('button', { name: 'Create' }));

        await waitFor(() => expect(mockNotify.error).toHaveBeenCalledWith('Please fix the errors before saving.'));
        expect(onCreate).not.toHaveBeenCalled();
    });
});
