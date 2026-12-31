import axios from 'axios';
import { apiBase, clientHeaders, usesCookies } from '../../platform';
import { reportUpdateRequired } from '../../platform/updateRequired';
import { isPublicLandingLocation } from '../marketingHost';
import { isNetworkError } from '../networkErrors';
import { publishGoalChangesFromResponse } from '../goalChanges';
import { publishQuotaReachedFromError } from '../quotaReached';
import { DemoReadOnlyError, isDemoMode, reportBlockedDemoWrite, shouldBlockDemoRequest } from '../../demo/demoMode';
import {
    SUPPORT_SESSION_HEADER,
    SupportReadOnlyError,
    getSupportSession,
    reportBlockedSupportWrite,
    reportSupportSessionEnded,
    shouldBlockSupportRequest,
    supportSessionApplies,
} from '../../support/supportSession';

export const API_BASE = apiBase;

// Names this tab in the server's change log, so it can tell its own writes from other devices'.
export const CLIENT_INSTANCE = globalThis.crypto?.randomUUID?.() ?? `tab-${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;

axios.defaults.withCredentials = usesCookies;
Object.assign(axios.defaults.headers.common, clientHeaders);
axios.defaults.timeout = Number(import.meta.env.VITE_API_TIMEOUT_MS || 20000);

let accessToken = null;
let isRefreshing = false;
let csrfFetchPromise = null;
let failedQueue = [];
let hasDispatchedSessionExpired = false;
// The demo's replacement for /auth/refresh: mints a fresh read-only demo token.
let demoReauthenticate = null;

export function setDemoReauthenticate(handler) {
    demoReauthenticate = handler;
}
const CSRF_COOKIE_NAME = 'fractal_csrf_token';
const CSRF_HEADER_NAME = 'X-CSRF-Token';
const MUTATING_METHODS = new Set(['post', 'put', 'patch', 'delete']);

const getHeader = (headers, name) => {
    if (!headers) return undefined;
    if (typeof headers.get === 'function') return headers.get(name);
    return headers[name] || headers[name.toLowerCase()];
};

const setHeader = (config, name, value) => {
    config.headers = config.headers || {};
    if (typeof config.headers.set === 'function') {
        config.headers.set(name, value);
    } else {
        config.headers[name] = value;
    }
};

const getResponseHeader = (headers, name) => getHeader(headers, name);

// Bumped whenever a new access token arrives, so a caller that got a 401 can tell whether
// sign-in has been fixed since it sent (the outbox retries then instead of pausing).
let authGeneration = 0;

export const getAuthGeneration = () => authGeneration;

export const setAccessToken = (token) => {
    accessToken = token || null;
    if (token) {
        authGeneration += 1;
        hasDispatchedSessionExpired = false;
    }
};

export const clearAccessToken = () => {
    accessToken = null;
};

// Who the app is signed in as now (AuthContext), so work queued for one account is never sent
// with another account's token after a switch on the same device.
let signedInUserId = null;

export const setSignedInUserId = (userId) => {
    signedInUserId = userId || null;
};

export const getSignedInUserId = () => signedInUserId;

const processQueue = (error, token = null) => {
    failedQueue.forEach((pending) => {
        if (error) {
            pending.reject(error);
        } else {
            pending.resolve(token);
        }
    });
    failedQueue = [];
};

const readCookie = (name) => {
    if (typeof document === 'undefined' || !document.cookie) return null;
    return document.cookie
        .split(';')
        .map((part) => part.trim())
        .find((part) => part.startsWith(`${name}=`))
        ?.slice(name.length + 1) || null;
};

const needsCsrfHeader = (config) => {
    if (!usesCookies) return false;
    const method = String(config.method || 'get').toLowerCase();
    const url = String(config.url || '');
    if (!MUTATING_METHODS.has(method)) return false;
    if (url.includes('/public/')) return false;
    if (getHeader(config.headers, 'Authorization') || accessToken) return false;
    if (
        url.includes('/auth/login')
        || url.includes('/auth/signup')
        || url.includes('/auth/refresh')
        || url.includes('/auth/password/forgot')
        || url.includes('/auth/password/reset')
    ) return false;
    return true;
};

const ensureCsrfToken = async (config, { force = false } = {}) => {
    let token = readCookie(CSRF_COOKIE_NAME);
    if ((token && !force) || config._skipCsrfFetch) return token;

    if (!csrfFetchPromise) {
        csrfFetchPromise = axios.get(`${API_BASE}/auth/csrf`, { _skipCsrfFetch: true })
            .then((response) => (
                response.data?.csrf_token
                || getResponseHeader(response.headers, CSRF_HEADER_NAME)
                || readCookie(CSRF_COOKIE_NAME)
                || null
            ))
            .finally(() => {
                csrfFetchPromise = null;
            });
    }
    return csrfFetchPromise;
};

const isCsrfAuthFailure = (error) => (
    error?.response?.status === 403
    && /csrf/i.test(String(error.response?.data?.error || ''))
);

const dispatchSessionExpired = (detail = {}) => {
    if (typeof window === 'undefined' || hasDispatchedSessionExpired || isPublicLandingLocation() || isDemoMode()) return;
    hasDispatchedSessionExpired = true;
    window.dispatchEvent(new CustomEvent('auth:session_expired', { detail }));
};

let nativeSession = null;

/** The shell's session (platform/nativeSession.js), or null in a browser. */
export function getNativeSession() {
    if (usesCookies) return Promise.resolve(null);
    nativeSession ??= import('../../platform/nativeSession').then(({ createNativeSession }) => (
        createNativeSession({ post: (url, data) => axios.post(url, data, { _skipAuth: true }), apiBase: API_BASE })
    ));
    return nativeSession;
}

/** A new access token from what keeps this device signed in. */
export async function refreshSession(options = {}) {
    const session = await getNativeSession();
    if (session) return session.refresh();
    return axios.post(`${API_BASE}/auth/refresh`, {}, { _skipCsrfFetch: true, ...options });
}

axios.interceptors.request.use(async (config) => {
    if (shouldBlockDemoRequest(config)) {
        reportBlockedDemoWrite(config);
        throw new DemoReadOnlyError();
    }
    if (shouldBlockSupportRequest(config)) {
        reportBlockedSupportWrite(config);
        throw new SupportReadOnlyError();
    }
    const isPublicRequest = String(config.url || '').includes('/public/');
    if (accessToken && !isPublicRequest && !config._skipAuth && !getHeader(config.headers, 'Authorization')) {
        setHeader(config, 'Authorization', `Bearer ${accessToken}`);
    }
    if (!isPublicRequest && MUTATING_METHODS.has(String(config.method || 'get').toLowerCase())) {
        setHeader(config, 'X-Client-Instance', CLIENT_INSTANCE);
    }
    if (String(config.url || '').includes('/auth/refresh') && !getHeader(config.headers, CSRF_HEADER_NAME)) {
        const csrfToken = readCookie(CSRF_COOKIE_NAME);
        if (csrfToken) {
            setHeader(config, CSRF_HEADER_NAME, decodeURIComponent(csrfToken));
        }
    }
    if (needsCsrfHeader(config) && !getHeader(config.headers, CSRF_HEADER_NAME)) {
        const csrfToken = await ensureCsrfToken(config);
        if (csrfToken) {
            setHeader(config, CSRF_HEADER_NAME, decodeURIComponent(csrfToken));
        }
    }
    const supportSession = getSupportSession();
    if (supportSession && supportSessionApplies(config.url, config)) {
        setHeader(config, SUPPORT_SESSION_HEADER, supportSession.id);
    }
    return config;
});

axios.interceptors.response.use(
    publishGoalChangesFromResponse,
    async (error) => {
        const originalRequest = error.config;

        if (isCsrfAuthFailure(error) && originalRequest && !originalRequest._csrfRetry && needsCsrfHeader(originalRequest)) {
            originalRequest._csrfRetry = true;
            try {
                const csrfToken = await ensureCsrfToken(originalRequest, { force: true });
                if (csrfToken) {
                    setHeader(originalRequest, CSRF_HEADER_NAME, decodeURIComponent(csrfToken));
                    return axios(originalRequest);
                }
            } catch (csrfRefreshError) {
                if (isNetworkError(csrfRefreshError)) return Promise.reject(csrfRefreshError);
                clearAccessToken();
                dispatchSessionExpired({ reason: 'csrf_expired' });
                return Promise.reject(csrfRefreshError);
            }
            clearAccessToken();
            dispatchSessionExpired({ reason: 'csrf_expired' });
        }

        if (error.response?.data?.code === 'client_update_required') reportUpdateRequired();
        if (error.response?.data?.code === 'support_session_ended') reportSupportSessionEnded();
        publishQuotaReachedFromError(error);

        if (isDemoMode()) {
            if (error.response?.status === 401 && originalRequest && !originalRequest._retry && demoReauthenticate) {
                originalRequest._retry = true;
                const token = await demoReauthenticate();
                setHeader(originalRequest, 'Authorization', `Bearer ${token}`);
                return axios(originalRequest);
            }
            return Promise.reject(error);
        }

        if (error.response?.status === 401 && !originalRequest?._retry) {
            if (
                originalRequest?.url?.includes('/auth/refresh') ||
                originalRequest?.url?.includes('/auth/token') ||
                originalRequest?.url?.includes('/auth/login') ||
                originalRequest?.url?.includes('/auth/me') ||
                originalRequest?.url?.includes('/auth/csrf') ||
                originalRequest?.url?.includes('/public/')
            ) {
                return Promise.reject(error);
            }

            if (isRefreshing) {
                return new Promise((resolve, reject) => {
                    failedQueue.push({ resolve, reject });
                }).then((token) => {
                    if (token) {
                        setHeader(originalRequest, 'Authorization', `Bearer ${token}`);
                    }
                    return axios(originalRequest);
                });
            }

            originalRequest._retry = true;
            isRefreshing = true;

            try {
                const response = await refreshSession();

                const { token, user } = response.data;
                hasDispatchedSessionExpired = false;
                setAccessToken(token);
                window.dispatchEvent(new CustomEvent('auth:token_refreshed', { detail: { token, user } }));

                processQueue(null, token);

                // The first attempt carried the expired token; the request interceptor keeps an existing header.
                if (token) setHeader(originalRequest, 'Authorization', `Bearer ${token}`);
                if (!getHeader(originalRequest.headers, CSRF_HEADER_NAME) && needsCsrfHeader(originalRequest)) {
                    const csrfToken = await ensureCsrfToken(originalRequest);
                    if (csrfToken) {
                        setHeader(originalRequest, CSRF_HEADER_NAME, decodeURIComponent(csrfToken));
                    }
                }

                return axios(originalRequest);
            } catch (refreshError) {
                processQueue(refreshError, null);
                if (isNetworkError(refreshError)) {
                    // Keep the refresh cookie and in-memory state; the next request retries.
                    return Promise.reject(refreshError);
                }
                clearAccessToken();
                dispatchSessionExpired({ reason: 'refresh_failed' });
                return Promise.reject(refreshError);
            } finally {
                isRefreshing = false;
            }
        }

        return Promise.reject(error);
    }
);

export function buildQueryString(options = {}, mappings = {}) {
    const params = new URLSearchParams();

    Object.entries(options).forEach(([key, value]) => {
        if (value === undefined || value === null || value === '') {
            return;
        }
        const paramKey = mappings[key] || key;
        if (Array.isArray(value)) {
            value.forEach((item) => {
                if (item === undefined || item === null || item === '') return;
                params.append(paramKey, item);
            });
            return;
        }
        params.append(paramKey, value);
    });

    const queryString = params.toString();
    return queryString ? `?${queryString}` : '';
}

export { axios };
