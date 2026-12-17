// @vitest-environment node
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { API_BASE, axios } from '../../utils/api/core';
import toast from 'react-hot-toast';
import notify from '../../utils/notify';
import {
    SUPPORT_SESSION_ENDED_EVENT,
    SUPPORT_SESSION_HEADER,
    SUPPORT_WRITE_BLOCKED_EVENT,
    SupportReadOnlyError,
    getSupportSession,
    setSupportSession,
    shouldBlockSupportRequest,
} from '../supportSession';

vi.mock('react-hot-toast', () => ({ default: { error: vi.fn(() => 'toast'), success: vi.fn() } }));

const inAnHour = () => new Date(Date.now() + 3600_000).toISOString();
const session = (mode) => ({ id: 'support-1', mode, expires_at: inAnHour(), target: { id: 'friend', username: 'friend' } });
const headerOf = (config) => config.headers?.get?.(SUPPORT_SESSION_HEADER) ?? config.headers?.[SUPPORT_SESSION_HEADER];
// Writes may fetch a CSRF token first; look requests up by where they went.
const sentTo = (adapter, path) => adapter.mock.calls.map(([config]) => config).find((config) => config.url.endsWith(path));

describe('admin support sessions in the API layer', () => {
    let adapter;
    let previousAdapter;

    beforeEach(() => {
        previousAdapter = axios.defaults.adapter;
        adapter = vi.fn(async (config) => ({ data: {}, status: 200, statusText: 'OK', headers: {}, config }));
        axios.defaults.adapter = adapter;
        globalThis.window = globalThis.window || { location: { search: '' } };
        window.dispatchEvent = vi.fn();
        globalThis.CustomEvent = globalThis.CustomEvent || class { constructor(type, init) { this.type = type; this.detail = init?.detail; } };
    });

    afterEach(() => {
        setSupportSession(null);
        axios.defaults.adapter = previousAdapter;
    });

    it('names the session on the viewed account’s requests, wherever the page navigates', async () => {
        setSupportSession(session('read_only'));
        await axios.get(`${API_BASE}/root/session-templates`);
        await axios.get(`${API_BASE}/goal-levels`, { params: { root_id: 'root' } });
        expect(adapter.mock.calls.map(([config]) => headerOf(config))).toEqual(['support-1', 'support-1']);
    });

    it('keeps account, auth and admin calls, and the outbox, on the admin’s own account', async () => {
        setSupportSession(session('read_write'));
        await axios.get(`${API_BASE}/auth/me`);
        await axios.get(`${API_BASE}/admin/users`);
        await axios.request({ method: 'post', url: `${API_BASE}/root/goals`, _ownAccount: true });
        for (const path of ['/auth/me', '/admin/users', '/root/goals']) {
            expect(headerOf(sentTo(adapter, path)) ?? null).toBeNull();
        }
    });

    it('refuses read-only writes before they reach the network, and mutes the caller’s toasts', async () => {
        setSupportSession(session('read_only'));
        for (const method of ['post', 'put', 'patch', 'delete']) {
            await expect(axios({ method, url: `${API_BASE}/root/goals` })).rejects.toBeInstanceOf(SupportReadOnlyError);
        }
        expect(adapter).not.toHaveBeenCalled();
        expect(notify.error('Failed to create goal')).toBeUndefined();
        notify.success('Goal updated');
        expect(toast.success).not.toHaveBeenCalled();
    });

    it('lets POSTs that only read through read-only', () => {
        setSupportSession(session('read_only'));
        for (const path of ['/analytics/query/run', '/root/goals/g1/condition/preview', '/root/activity-tags/merge-preview', '/root/sessions/goal-scope-preview']) {
            expect(shouldBlockSupportRequest({ method: 'post', url: `${API_BASE}${path}` })).toBe(false);
        }
    });

    it('refuses the app’s own background writes without telling the viewer', async () => {
        setSupportSession(session('read_only'));
        await expect(axios.post(`${API_BASE}/roots/root/dashboards/d1/opened`)).rejects.toBeInstanceOf(SupportReadOnlyError);
        expect(window.dispatchEvent).not.toHaveBeenCalled();
    });

    it('tells the viewer when they try a change themselves', async () => {
        setSupportSession(session('read_only'));
        await expect(axios.post(`${API_BASE}/root/activities`, {})).rejects.toBeInstanceOf(SupportReadOnlyError);
        expect(window.dispatchEvent).toHaveBeenCalledWith(expect.objectContaining({ type: SUPPORT_WRITE_BLOCKED_EVENT }));
    });

    it('keeps telemetry on the admin’s own account and never blocks it', async () => {
        setSupportSession(session('read_only'));
        await axios.post(`${API_BASE}/telemetry/events`, { events: [] });
        expect(headerOf(sentTo(adapter, '/telemetry/events')) ?? null).toBeNull();
    });

    it('lets read-write sessions write', async () => {
        setSupportSession(session('read_write'));
        await axios.post(`${API_BASE}/root/goals`, {});
        expect(headerOf(sentTo(adapter, '/root/goals'))).toBe('support-1');
    });

    it('treats an expired session as no session', () => {
        setSupportSession({ ...session('read_only'), expires_at: new Date(Date.now() - 1000).toISOString() });
        expect(getSupportSession()).toBeNull();
        expect(shouldBlockSupportRequest({ method: 'post', url: `${API_BASE}/root/goals` })).toBe(false);
    });

    it('leaves the session when the server says it has ended', async () => {
        setSupportSession(session('read_only'));
        adapter.mockImplementationOnce(async (config) => {
            const error = new Error('Forbidden');
            error.config = config;
            error.response = { status: 403, data: { code: 'support_session_ended' }, headers: {}, config };
            throw error;
        });
        await expect(axios.get(`${API_BASE}/root/goals`)).rejects.toBeTruthy();
        expect(window.dispatchEvent).toHaveBeenCalledWith(expect.objectContaining({ type: SUPPORT_SESSION_ENDED_EVENT }));
    });
});
