// A write the plan's limits refused. The server codes those errors `quota_reached`
// (services/quota_service.py); every request, the outbox's included, goes through axios, so one
// response hook announces them all and one component offers the way past them.

const QUOTA_REACHED_EVENT = 'fractal:quota-reached';

export function publishQuotaReachedFromError(error) {
    const body = error?.response?.data;
    // Some routes nest the service's error under `error`.
    const refusal = [body, body?.error].find((value) => value?.code === 'quota_reached');
    if (!refusal || typeof window === 'undefined') return;
    window.dispatchEvent(new CustomEvent(QUOTA_REACHED_EVENT, {
        detail: { resource: refusal.resource, limit: refusal.limit },
    }));
}

/** Calls `handler({ resource, limit })` for each refusal; returns the unsubscribe. */
export function subscribeQuotaReached(handler) {
    const listener = (event) => handler(event.detail);
    window.addEventListener(QUOTA_REACHED_EVENT, listener);
    return () => window.removeEventListener(QUOTA_REACHED_EVENT, listener);
}
