import React, { useCallback, useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useNavigate } from 'react-router-dom';
import Button from '../components/atoms/Button';
import { adminApi } from '../utils/api/adminApi';
import notify from '../utils/notify';
import {
    SUPPORT_SESSION_ENDED_EVENT,
    SUPPORT_WRITE_BLOCKED_EVENT,
    getSupportSession,
    setSupportSession,
    useSupportSession,
} from './supportSession';
import styles from './SupportBanner.module.css';

const READ_ONLY_NOTICE = 'Read-only access: changes are not saved';
// One toast id, so a notice replaces the one on screen rather than stacking.
const READ_ONLY_TOAST_ID = 'support-read-only';
const entryNoticeKey = (sessionId) => `support-session-notice:${sessionId}`;

function hasShownEntryNotice(sessionId) {
    try {
        return window.sessionStorage.getItem(entryNoticeKey(sessionId)) === '1';
    } catch {
        return false;
    }
}

function markEntryNoticeShown(sessionId) {
    try {
        window.sessionStorage.setItem(entryNoticeKey(sessionId), '1');
    } catch {
        // Without storage the notice may show again after a reload; nothing else depends on it.
    }
}

/**
 * Enter and leave a support session. Both sides clear the query cache: keys are
 * per fractal, not per viewer, so nothing read as one account may serve the other.
 */
export function useSupportSessionControls() {
    const queryClient = useQueryClient();
    const navigate = useNavigate();

    const enter = useCallback(async ({ userId, rootId, mode }) => {
        const { data } = await adminApi.startSupportSession({ user_id: userId, root_id: rootId, mode });
        queryClient.clear();
        setSupportSession(data);
        navigate(`/${rootId}/goals`);
    }, [navigate, queryClient]);

    const exit = useCallback(async ({ notifyServer = true } = {}) => {
        const current = getSupportSession();
        setSupportSession(null);
        queryClient.clear();
        navigate('/admin');
        if (notifyServer && current) {
            // The session has already left this tab; a failed end only leaves it to expire.
            await adminApi.endSupportSession(current.id).catch(() => {});
        }
    }, [navigate, queryClient]);

    return { enter, exit };
}

export default function SupportBanner() {
    const session = useSupportSession();
    const { exit } = useSupportSessionControls();

    // Said once as a read-only session opens; after that only when the viewer tries a change.
    useEffect(() => {
        if (session?.mode !== 'read_only' || hasShownEntryNotice(session.id)) return;
        markEntryNoticeShown(session.id);
        notify.warning(READ_ONLY_NOTICE, { id: READ_ONLY_TOAST_ID });
    }, [session?.id, session?.mode]);

    useEffect(() => {
        if (!session) return undefined;
        const handleEnded = () => {
            notify.warning('Support session ended');
            void exit({ notifyServer: false });
        };
        const handleBlocked = () => notify.warning(READ_ONLY_NOTICE, { id: READ_ONLY_TOAST_ID });
        window.addEventListener(SUPPORT_SESSION_ENDED_EVENT, handleEnded);
        window.addEventListener(SUPPORT_WRITE_BLOCKED_EVENT, handleBlocked);
        // Leave when the session's lifetime runs out, even on an idle page.
        const remaining = Date.parse(session.expires_at) - Date.now();
        const timer = Number.isFinite(remaining) ? window.setTimeout(handleEnded, Math.max(0, remaining)) : null;
        return () => {
            window.removeEventListener(SUPPORT_SESSION_ENDED_EVENT, handleEnded);
            window.removeEventListener(SUPPORT_WRITE_BLOCKED_EVENT, handleBlocked);
            if (timer) window.clearTimeout(timer);
        };
    }, [exit, session]);

    if (!session) return null;
    const readOnly = session.mode === 'read_only';
    return (
        <div className={`${styles.banner} ${readOnly ? styles.readOnly : styles.readWrite}`} role="status" data-testid="support-banner">
            <span className={styles.label}>
                Viewing <strong>@{session.target?.username || 'account'}</strong>
                {' · '}
                {readOnly ? 'read-only' : 'read-write'}
            </span>
            <Button unstyled className={styles.exit} onClick={() => void exit()}>Exit</Button>
        </div>
    );
}
