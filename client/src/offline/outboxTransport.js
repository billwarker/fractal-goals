/** A UUID, which the server requires of ids a device chooses; `randomUUID` is missing on plain-http pages. */
export function defaultId() {
    if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID();
    const bytes = Array.from({ length: 16 }, () => Math.floor(Math.random() * 256));
    if (typeof crypto !== 'undefined') crypto.getRandomValues?.(new Uint8Array(16)).forEach((byte, index) => { bytes[index] = byte; });
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    const hex = bytes.map((byte) => byte.toString(16).padStart(2, '0')).join('');
    return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

export function defaultLock(callback) {
    if (typeof navigator !== 'undefined' && navigator.locks?.request) {
        return navigator.locks.request('fractal-outbox', callback);
    }
    return callback();
}

/** Sending waits on the network, so it has its own lock: `lock` stays free for saving new changes. */
export function defaultDrainLock(callback, { steal = false } = {}) {
    if (typeof navigator !== 'undefined' && navigator.locks?.request) {
        return navigator.locks.request('fractal-outbox-drain', steal ? { steal: true } : {}, callback);
    }
    return callback();
}

export const isLockStolen = (error) => error?.name === 'AbortError';

const MAX_RETRY_AFTER_MS = 5 * 60 * 1000;

// Answers that say "not right now" and nothing about the change itself.
const TRANSIENT_STATUSES = new Set([408, 429, 502, 503, 504]);

const isInFlightClaim = (error) => error?.response?.status === 409 && error.response.data?.code === 'idempotency_in_flight';

// A failed refresh or CSRF check surfaces as the op's error, but says nothing about the op.
const isAuthFailure = (error) => (
    String(error?.config?.url || '').includes('/auth/')
    || (error?.response?.status === 403 && /csrf/i.test(String(error.response.data?.error || '')))
);

/** A session started here while another was in progress elsewhere: it waits its turn, or for the user. */
export const isWaitingForSession = (error) => error?.response?.status === 409
    && error.response.data?.code === 'active_session_exists'
    && String(error.config?.method).toLowerCase() === 'post' && /\/sessions$/.test(String(error.config?.url || ''));

/** How a failed send should be handled: retry later, pause for auth, or reject. */
export function classifyFailure(error) {
    const status = error?.response?.status;
    if (!error?.response) return 'retry';
    // Waits, however long, for this installed app to be updated.
    if (status === 401 || error.response.data?.code === 'client_update_required') return 'auth';
    if (isWaitingForSession(error)) return 'retry';
    if (TRANSIENT_STATUSES.has(status) || status >= 500 || isInFlightClaim(error)) return 'retry';
    if (isAuthFailure(error)) return 'auth';
    return 'reject';
}

/** A server error that may be caused by this change. Outages, rate limits and open claims never count. */
export function countsTowardGivingUp(error) {
    return error?.response?.status >= 500 && !TRANSIENT_STATUSES.has(error.response.status);
}

/**
 * A failure about this change rather than the connection or the whole server (an outage
 * or rate limit says nothing about it): other sessions' changes may go ahead of it.
 */
export function isOpSpecificFailure(error) {
    return countsTowardGivingUp(error) || isInFlightClaim(error) || isWaitingForSession(error);
}

/** The wait a `Retry-After` header asks for (seconds or a date), within reason; 0 without one. */
export function retryAfterMs(error, now = Date.now()) {
    const headers = error?.response?.headers;
    const raw = typeof headers?.get === 'function' ? headers.get('retry-after') : headers?.['retry-after'];
    if (!raw) return 0;
    const seconds = Number(raw);
    const wait = Number.isNaN(seconds) ? Date.parse(raw) - now : seconds * 1000;
    return wait > 0 ? Math.min(wait, MAX_RETRY_AFTER_MS) : 0;
}

const pickSession = (session) => (session ? { id: session.id, rootId: session.root_id, name: session.name } : null);

export function describeError(error) {
    return {
        status: error?.response?.status ?? null,
        message: error?.response?.data?.error || error?.message || 'Request failed',
        code: error?.response?.data?.code ?? null,
        ...(isWaitingForSession(error) ? { activeSession: pickSession(error.response.data.active_session) } : {}),
    };
}

