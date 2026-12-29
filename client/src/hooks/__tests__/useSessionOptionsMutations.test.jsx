import React from 'react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, renderHook } from '@testing-library/react';

import useSessionOptionsMutations from '../useSessionOptionsMutations';

const state = vi.hoisted(() => ({ online: true, whenDrained: vi.fn(), overwrite: vi.fn(), create: vi.fn(), error: vi.fn() }));
vi.mock('../../offline/connectivity', () => ({ isOnline: () => state.online }));
vi.mock('../../offline/OutboxContext', () => ({ useOutbox: () => ({ whenDrained: state.whenDrained }) }));
vi.mock('../../utils/api', () => ({
    fractalApi: { overwriteTemplateFromSession: state.overwrite, createTemplateFromSession: state.create },
}));
vi.mock('../../utils/notify', () => ({ default: { success: vi.fn(), error: state.error } }));

const template = { id: 'template-1', name: 'Push day', revision: 4 };

function setup() {
    const client = new QueryClient();
    const wrapper = ({ children }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
    return renderHook(() => useSessionOptionsMutations('root-1', 'session-1'), { wrapper }).result;
}

describe('templates from a session', () => {
    beforeEach(() => {
        state.online = true;
        state.whenDrained.mockReset().mockResolvedValue();
        state.overwrite.mockReset().mockResolvedValue({ data: template });
        state.create.mockReset().mockResolvedValue({ data: template });
        state.error.mockReset();
    });

    it('sends the session’s waiting edits before it overwrites the template', async () => {
        let drained;
        state.whenDrained.mockReturnValue(new Promise((resolve) => { drained = resolve; }));
        const result = setup();
        let done;
        await act(async () => { done = result.current.updateTemplateFromSession(template, false); });
        expect(state.whenDrained).toHaveBeenCalledWith('session-1', expect.anything());
        expect(state.overwrite).not.toHaveBeenCalled();
        await act(async () => { drained(); await done; });
        expect(state.overwrite).toHaveBeenCalledWith('root-1', 'template-1', {
            session_id: 'session-1', include_plan: false, expected_revision: 4,
        });
    });

    it('saves the plan with a new template', async () => {
        const result = setup();
        await act(async () => { await result.current.createTemplateFromSession('Copy', true); });
        expect(state.create).toHaveBeenCalledWith('root-1', 'session-1', { name: 'Copy', include_plan: true });
    });

    it.each(['offline', 'still syncing'])('sends nothing while %s', async (problem) => {
        if (problem === 'offline') state.online = false;
        else state.whenDrained.mockRejectedValue(new Error('timeout'));
        const result = setup();
        await act(async () => { await result.current.updateTemplateFromSession(template, true).catch(() => {}); });
        expect(state.overwrite).not.toHaveBeenCalled();
        expect(state.error).toHaveBeenCalledTimes(1);
    });
});
