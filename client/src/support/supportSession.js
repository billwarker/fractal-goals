// An administrator viewing another account as its owner (server boundary:
// blueprints/support_access.py). Admin starts a session and this module holds it:
// the API layer names it on every request, so the whole app reads as the viewed
// account, and a read-only session refuses writes before they leave the browser.
// It lives in this tab's sessionStorage, never the URL, so navigation can't drop it.
import { useSyncExternalStore } from 'react';
import { isDemoMode } from '../demo/demoMode';

export const SUPPORT_SESSION_HEADER = 'X-Support-Session';
export const SUPPORT_WRITE_BLOCKED_EVENT = 'support:write_blocked';
export const SUPPORT_SESSION_ENDED_EVENT = 'support:session_ended';
const STORAGE_KEY = 'support-session';
// A blocked write usually trips its caller's own error toast too; those are muted this long.
const BLOCKED_TOAST_QUIET_MS = 2000;
const READ_METHODS = new Set(['get', 'head', 'options']);
// POSTs that only read (their input is too large for a query string), as the server
// lists them in SUPPORT_READING_POSTS: a read-only session sends them.
const READING_POSTS = [
    /\/analytics\/query\/run$/,
    /\/activity-tags\/merge-preview$/,
    /\/goals\/[^/]+\/condition\/preview$/,
    /\/sessions\/goal-scope-preview$/,
];
// Writes the app makes by itself, not ones the viewer asked for: refused without a notice.
const AUTOMATIC_WRITES = [/\/dashboards\/[^/]+\/opened$/];
const pathOf = (config) => String(config?.url || '').split('?')[0];

const listeners = new Set();
let lastBlockedAt = 0;

function readStored() {
    try {
        const raw = window.sessionStorage.getItem(STORAGE_KEY);
        return raw ? JSON.parse(raw) : null;
    } catch {
        return null;
    }
}

function writeStored(value) {
    try {
        if (value) window.sessionStorage.setItem(STORAGE_KEY, JSON.stringify(value));
        else window.sessionStorage.removeItem(STORAGE_KEY);
    } catch {
        // Private windows may refuse storage; the session still holds for this page.
    }
}

let session = typeof window === 'undefined' ? null : readStored();

const isExpired = (value, now = Date.now()) => Boolean(value?.expires_at) && Date.parse(value.expires_at) <= now;

/** The open session ({ id, mode, expires_at, root_id, target }), or null. */
export function getSupportSession() {
    return session && !isExpired(session) ? session : null;
}

export function setSupportSession(next) {
    session = next || null;
    writeStored(session);
    listeners.forEach((listener) => listener());
}

export function subscribeSupportSession(listener) {
    listeners.add(listener);
    return () => listeners.delete(listener);
}

export const isSupportReadOnly = () => getSupportSession()?.mode === 'read_only';

export function useSupportSession() {
    return useSyncExternalStore(subscribeSupportSession, getSupportSession, () => null);
}

/** False wherever writes are refused: the live demo, or a read-only support session. */
export function useCanEdit() {
    const current = useSupportSession();
    return !isDemoMode() && current?.mode !== 'read_only';
}

// Routes that are always the admin's own: their account, admin tools, and telemetry
// queued before the session opened (none is recorded while it is open).
const OWN_ACCOUNT_PATHS = ['/api/admin/', '/api/auth/', '/api/telemetry/'];

/** Everything else is the viewed account's. */
export function supportSessionApplies(url, config = null) {
    if (config?._ownAccount) return false;
    const value = String(url || '');
    return value.includes('/api/') && !OWN_ACCOUNT_PATHS.some((path) => value.includes(path));
}

export class SupportReadOnlyError extends Error {
    constructor() {
        super('Admin read-only access does not permit changes');
        this.name = 'SupportReadOnlyError';
        this.isSupportReadOnly = true;
    }
}

export const isSupportReadOnlyError = (error) => Boolean(error?.isSupportReadOnly);

export function shouldBlockSupportRequest(config) {
    if (!isSupportReadOnly() || !supportSessionApplies(config?.url, config)) return false;
    if (READ_METHODS.has(String(config?.method || 'get').toLowerCase())) return false;
    return !READING_POSTS.some((pattern) => pattern.test(pathOf(config)));
}

/** Tells the viewer about a change they tried to make; the app's own background writes pass silently. */
export function reportBlockedSupportWrite(config) {
    if (AUTOMATIC_WRITES.some((pattern) => pattern.test(pathOf(config)))) return;
    lastBlockedAt = Date.now();
    if (typeof window !== 'undefined') {
        window.dispatchEvent(new CustomEvent(SUPPORT_WRITE_BLOCKED_EVENT, {
            detail: { method: config?.method, url: config?.url },
        }));
    }
}

export const isQuietAfterBlockedSupportWrite = (now = Date.now()) => now - lastBlockedAt < BLOCKED_TOAST_QUIET_MS;

/** The server closed the session (ended, expired or no longer an admin): the app leaves it. */
export function reportSupportSessionEnded() {
    if (!session) return;
    if (typeof window !== 'undefined') window.dispatchEvent(new CustomEvent(SUPPORT_SESSION_ENDED_EVENT));
}
