import React, { createContext, useCallback, useContext, useState, useEffect, useMemo, useRef } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useLocation, useNavigate } from 'react-router-dom';
import { PRIVACY_VERSION, TERMS_VERSION } from '../content/legal/legalVersions';
import { authApi, clearAccessToken, publicApi, setAccessToken } from '../utils/api';
import { setSignedInUserId } from '../utils/api/core';
import { setDemoReauthenticate } from '../utils/api/core';
import { getLandingPageHref } from '../utils/marketingHost';
import { isNetworkError } from '../utils/networkErrors';
import { subscribeConnectivity } from '../offline/connectivity';
import { clearPersistedQueryCache } from '../offline/queryPersistence';
import { clearUserSnapshot, loadUserSnapshot } from '../offline/userSnapshot';
import { clearQuickSessionDraftsForUser } from '../offline/quickSessionDraft';
import { trackEvent } from '../utils/telemetry';
import notify from '../utils/notify';
import { logError } from '../utils/logger';
import { isPublicLandingLocation } from '../utils/marketingHost';

const AuthContext = createContext();

export function AuthProvider({ children }) {
    const [user, setUser] = useState(null);
    const [loading, setLoading] = useState(true);
    // Opened with no signal from the last user's on-device snapshot; re-verified when online.
    const [offlineBoot, setOfflineBoot] = useState(false);
    const offlineBootAtRef = useRef(null);
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const location = useLocation();
    const authVersionRef = useRef(0);
    const userIdRef = useRef(null);
    const isPublicLanding = isPublicLandingLocation(location.pathname);

    const replaceUser = useCallback((nextUser) => {
        const previousUserId = userIdRef.current;
        const nextUserId = nextUser?.id || null;
        if (previousUserId !== nextUserId) {
            queryClient.clear();
        }
        userIdRef.current = nextUserId;
        setSignedInUserId(nextUserId);
        setUser(nextUser || null);
    }, [queryClient]);

    // Handle events from axios interceptors
    useEffect(() => {
        const handleSessionExpired = () => {
            if (isPublicLanding) return;
            authVersionRef.current += 1;
            clearAccessToken();
            void clearPersistedQueryCache(userIdRef.current);
            void clearUserSnapshot();
            setOfflineBoot(false);
            replaceUser(null);
            setLoading(false);
            notify.error('Your session expired. Please log in again.');
            navigate('/', {
                replace: true,
                state: { openAuthModal: true, authReason: 'session-expired' },
            });
        };
        const handleTokenRefresh = (e) => {
            if (e.detail?.token) {
                setAccessToken(e.detail.token);
            }
            if (e.detail?.user) {
                authVersionRef.current += 1;
                replaceUser(e.detail.user);
            }
        };
        window.addEventListener('auth:session_expired', handleSessionExpired);
        window.addEventListener('auth:token_refreshed', handleTokenRefresh);
        return () => {
            window.removeEventListener('auth:session_expired', handleSessionExpired);
            window.removeEventListener('auth:token_refreshed', handleTokenRefresh);
        };
    }, [isPublicLanding, navigate, replaceUser]);

    // Recorded once back online, so the event is never lost to an offline flush.
    const recordOfflineRecovery = useCallback(() => {
        if (offlineBootAtRef.current) {
            trackEvent('offline_boot', {
                props: { offline_seconds: Math.round((Date.now() - offlineBootAtRef.current) / 1000) },
            });
            offlineBootAtRef.current = null;
        }
        setOfflineBoot(false);
    }, []);

    const fetchCurrentUser = useCallback(async () => {
        const authVersion = authVersionRef.current;
        const isStaleAuthCheck = () => authVersionRef.current !== authVersion;
        const bootFromSnapshot = async (error) => {
            const snapshot = await loadUserSnapshot();
            if (isStaleAuthCheck()) return;
            if (snapshot) {
                replaceUser(snapshot);
                offlineBootAtRef.current = Date.now();
                setOfflineBoot(true);
            } else {
                logError("Failed to fetch current user:", error);
            }
        };

        try {
            const res = await authApi.getMe();
            if (isStaleAuthCheck()) return;
            replaceUser(res.data);
            recordOfflineRecovery();
            await authApi.getCsrf();
        } catch (err) {
            if (isStaleAuthCheck()) return;

            const status = err?.response?.status;
            const networkFailure = isNetworkError(err);

            // Keep token for transient network failures so interceptor retries can recover.
            if (!networkFailure && (status === 401 || status === 403)) {
                try {
                    const refreshResponse = await authApi.refresh();
                    if (isStaleAuthCheck()) return;
                    if (refreshResponse.data?.token) {
                        setAccessToken(refreshResponse.data.token);
                    }
                    if (refreshResponse.data?.user) {
                        replaceUser(refreshResponse.data.user);
                        recordOfflineRecovery();
                        await authApi.getCsrf();
                        return;
                    }
                } catch (refreshError) {
                    if (isStaleAuthCheck()) return;
                    if (isNetworkError(refreshError)) {
                        await bootFromSnapshot(refreshError);
                        return;
                    }
                    clearAccessToken();
                    void clearPersistedQueryCache(userIdRef.current);
                    void clearUserSnapshot();
                    replaceUser(null);
                }
            } else if (networkFailure) {
                await bootFromSnapshot(err);
            } else {
                logError("Failed to fetch current user:", err);
            }
        } finally {
            setLoading(false);
        }
    }, [recordOfflineRecovery, replaceUser]);

    useEffect(() => {
        if (isPublicLanding) {
            setLoading(false);
            return;
        }
        fetchCurrentUser();
    }, [fetchCurrentUser, isPublicLanding]);

    useEffect(() => {
        if (!offlineBoot) return undefined;
        return subscribeConnectivity((online) => {
            if (online) void fetchCurrentUser();
        });
    }, [fetchCurrentUser, offlineBoot]);

    const login = async (usernameOrEmail, password, options = {}) => {
        try {
            const res = await authApi.login({
                username_or_email: usernameOrEmail,
                password: password,
                remember_me: Boolean(options.rememberMe)
            });
            const { token, user: userData } = res.data;
            authVersionRef.current += 1;
            setAccessToken(token);
            replaceUser(userData);
            return res.data;
        } catch (err) {
            logError("Login failed:", err);
            throw err;
        }
    };

    const signup = async (username, email, password, inviteKey, { acceptedTerms = false } = {}) => {
        try {
            const res = await authApi.signup({
                username,
                email,
                password,
                invite_key: inviteKey,
                // What the person ticked, never assumed: the server refuses an account without it.
                // Consent is recorded against the document versions actually
                // shown at signup, read from the markdown rather than a
                // constant, so a copy revision cannot record a stale version.
                accepted_terms: acceptedTerms === true,
                terms_version: TERMS_VERSION,
                privacy_version: PRIVACY_VERSION,
            });
            return res.data;
        } catch (err) {
            logError("Signup failed:", err);
            throw err;
        }
    };

    const endLocalSession = () => {
        authVersionRef.current += 1;
        clearAccessToken();
        void clearPersistedQueryCache(userIdRef.current);
        void clearUserSnapshot();
        void clearQuickSessionDraftsForUser(userIdRef.current);
        setOfflineBoot(false);
        replaceUser(null);
    };

    const logout = async () => {
        try {
            await authApi.logout();
        } finally {
            endLocalSession();
        }
    };

    // Unlike logout, a failed revocation must not look like success: other
    // devices would still be signed in, so the local session is kept and the
    // error propagates to the caller.
    const signOutEverywhere = async () => {
        await authApi.revokeAllSessions();
        endLocalSession();
    };

    const value = {
        user,
        token: null,
        loading,
        login,
        signup,
        logout,
        signOutEverywhere,
        setUser: replaceUser,
        isAuthenticated: !!user,
        isOfflineSession: offlineBoot,
    };

    return (
        <AuthContext.Provider value={value}>
            {children}
        </AuthContext.Provider>
    );
}

// The live demo's visitor: a read-only guest on the published examples (src/demo/).
export const DEMO_USER = Object.freeze({
    id: 'demo',
    username: 'Guest',
    isDemo: true,
    is_admin: false,
    preferences: {},
});

async function mintDemoSession() {
    const response = await publicApi.createDemoSession();
    setAccessToken(response.data.token);
    return response.data;
}

const mintDemoToken = async () => (await mintDemoSession()).token;

export function DemoAuthProvider({ children }) {
    const [state, setState] = useState({ loading: true, error: null });
    const [appearance, setAppearance] = useState({});
    // The guest sees each example coloured as its owner set it up (completed goals included).
    const rootId = useLocation().pathname.split('/')[1] || null;
    const rootPreferences = appearance[rootId];
    const user = useMemo(
        () => (rootPreferences ? { ...DEMO_USER, preferences: rootPreferences } : DEMO_USER),
        [rootPreferences],
    );

    useEffect(() => {
        let cancelled = false;
        setDemoReauthenticate(mintDemoToken);
        mintDemoSession().then(
            (session) => {
                if (cancelled) return;
                setAppearance(session.appearance || {});
                setState({ loading: false, error: null });
            },
            (error) => !cancelled && setState({ loading: false, error }),
        );
        return () => {
            cancelled = true;
            setDemoReauthenticate(null);
            clearAccessToken();
        };
    }, []);

    const leaveDemo = useCallback(async () => {
        clearAccessToken();
        window.location.assign(getLandingPageHref());
    }, []);
    const refuse = useCallback(async () => {
        throw new Error('Not available in the demo');
    }, []);

    const value = {
        user: state.loading || state.error ? null : user,
        token: null,
        loading: state.loading,
        demoError: state.error,
        login: refuse,
        signup: refuse,
        logout: leaveDemo,
        signOutEverywhere: leaveDemo,
        setUser: () => {},
        isAuthenticated: !state.loading && !state.error,
        isOfflineSession: false,
        isDemo: true,
    };

    return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export const useAuth = () => {
    const context = useContext(AuthContext);
    if (!context) {
        throw new Error('useAuth must be used within an AuthProvider');
    }
    return context;
};

/** For providers that work signed out too (e.g. the theme); null outside an AuthProvider. */
export const useOptionalAuth = () => useContext(AuthContext);
