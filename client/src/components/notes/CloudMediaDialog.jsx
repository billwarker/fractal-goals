import React, { useEffect, useRef, useState } from 'react';
import { flushSync } from 'react-dom';

import { useStorageConnections } from '../../hooks/useStorageConnections';
import { storageApi } from '../../utils/api/storageApi';
import { mediaKind } from '../../utils/cloudUpload';
import { chooseGoogleDriveFile } from '../../utils/googleDrivePicker';
import { providerLabel } from '../../utils/storageConnectionCopy';
import Button from '../atoms/Button';
import Modal from '../atoms/Modal';
import StorageProviderIcon from '../atoms/StorageProviderIcon';
import LoadingState from '../common/LoadingState';
import styles from './CloudMediaDialog.module.css';

const errorText = (error) => error?.response?.data?.error || error?.message || 'The file could not be attached. Try again.';

const needsReconnect = (error) => error?.response?.data?.code === 'storage_reconnect';

/** One storage account: its name, what's wrong with it if anything, and the one thing to do next. */
function ProviderRow({ item, expired, busy, error, onChoose, onConnect, children }) {
    const label = providerLabel(item.provider);
    const usable = item.connected && !expired;
    const lapsed = expired || item.status === 'reconnect_required';
    const connectLabel = item.status === 'not_connected' ? 'Connect' : 'Reconnect';
    return (
        <li className={styles.provider}>
            <div className={styles.providerRow}>
                <StorageProviderIcon provider={item.provider} size={28} className={styles.icon} />
                <div className={styles.identity}>
                    <strong>{label}</strong>
                    {usable && item.account_label ? <span className={styles.account} title={item.account_label}>{item.account_label}</span> : null}
                    {lapsed ? <span className={styles.warning}>Access expired. Reconnect to attach files.</span> : null}
                </div>
                {usable ? (
                    <Button size="sm" isLoading={busy === item.provider} disabled={Boolean(busy)} onClick={onChoose}>Choose file</Button>
                ) : (
                    <Button size="sm" variant={lapsed ? 'primary' : 'secondary'} isLoading={busy === item.provider} disabled={Boolean(busy)}
                        aria-label={`${connectLabel} ${label}`} onClick={onConnect}>
                        {connectLabel}
                    </Button>
                )}
            </div>
            {error ? <p role="alert" className={styles.error}>{error}</p> : null}
            {children}
        </li>
    );
}

/** The app folder's pictures, videos and recordings. */
function DropboxFiles({ listing, busy, onPick, onMore }) {
    const files = listing.files.filter((file) => mediaKind(file.mime_type));
    return (
        <div className={styles.folder}>
            <p className={styles.muted}>
                {files.length ? 'From Apps › Fractal Goals in your Dropbox.' : 'No pictures, videos or audio yet. Add some to Apps › Fractal Goals in your Dropbox.'}
            </p>
            {files.length ? (
                <ul className={styles.files} aria-label="Dropbox files">
                    {files.map((file) => (
                        <li key={file.file_id}>
                            <Button unstyled className={styles.fileButton} disabled={Boolean(busy)} onClick={() => onPick(file)}>{file.name}</Button>
                        </li>
                    ))}
                </ul>
            ) : null}
            {listing.cursor ? <Button variant="secondary" size="sm" disabled={Boolean(busy)} onClick={onMore}>Load more files</Button> : null}
        </div>
    );
}

/** Choose an existing file from connected cloud storage. Device uploads go through useAttachmentDraft. */
export default function CloudMediaDialog({ rootId, onAdd, onClose }) {
    const { providers, refetch, connect: openConsent, isLoading, isError, lastResult, clearLastResult } = useStorageConnections();
    const [failure, setFailure] = useState(null); // { provider, message }
    // Accounts whose access turned out to be gone while still listed as connected; reconnecting one clears it.
    const [expired, setExpired] = useState(() => new Set());
    const reconnected = lastResult?.ok ? lastResult.provider : null;
    const [busy, setBusy] = useState(null); // The provider being waited on.
    const [picking, setPicking] = useState(false);
    const [dropbox, setDropbox] = useState(null);
    const pickerController = useRef(null);
    const operation = useRef(0);
    const mounted = useRef(true);
    useEffect(() => {
        mounted.current = true;
        return () => { mounted.current = false; pickerController.current?.abort(); };
    }, []);

    async function run(provider, action) {
        const generation = ++operation.current;
        const current = () => mounted.current && generation === operation.current;
        if (reconnected) setExpired((held) => new Set([...held].filter((item) => item !== reconnected)));
        setFailure(null); clearLastResult?.(); setBusy(provider);
        try { await action(); } catch (error) {
            if (!current()) return;
            if (needsReconnect(error)) {
                setExpired((held) => new Set(held).add(provider));
                if (provider === 'dropbox') setDropbox(null);
            } else {
                setFailure({ provider, message: errorText(error) });
            }
        } finally { if (current()) setBusy(null); }
    }

    // The consent window opens synchronously inside the click; `run` only awaits its URL.
    const connect = (provider) => { void run(provider, () => openConsent(provider)); };

    async function attach(provider, file) {
        const result = await storageApi.importFile(rootId, provider, file.id || file.file_id, file.resourceKey);
        onAdd({ ...result.data, asset_id: result.data.id, alt_text: '' });
    }

    function selectDrive() {
        void run('google_drive', async () => {
            const credentials = (await storageApi.picker()).data;
            pickerController.current = new AbortController();
            flushSync(() => setPicking(true));
            try {
                const file = await chooseGoogleDriveFile(credentials, pickerController.current.signal);
                if (file && mounted.current) await attach('google_drive', file);
            } finally { if (mounted.current) setPicking(false); }
        });
    }

    const listDropbox = (cursor = null) => run('dropbox', async () => {
        const result = (await storageApi.dropboxFiles(cursor)).data;
        setDropbox((previous) => ({ files: [...(cursor ? previous?.files || [] : []), ...result.files], cursor: result.cursor }));
    });

    const available = providers.filter((item) => item.configured);
    // A failed action, or a sign-in window that ended without connecting.
    const problem = failure || (lastResult && !lastResult.ok ? lastResult : null);

    return (
        // Always opened from something else (a note composer, the goal modal's footer), so it sits on top.
        <Modal isOpen={!picking} title="Choose from cloud storage" onClose={onClose} size="md" layer="top">
            <div className={styles.body}>
                {isLoading ? <LoadingState label="Loading storage…" /> : null}
                {isError ? (
                    <div role="alert" className={styles.failed}>
                        <span>Storage could not load.</span>
                        <Button size="sm" variant="secondary" onClick={() => refetch()}>Retry</Button>
                    </div>
                ) : null}
                {!isLoading && !isError && !available.length ? (
                    <p className={styles.muted}>Cloud storage isn&apos;t available yet. You can still paste shared links into your note.</p>
                ) : null}
                {available.length ? <>
                    <p className={styles.muted}>Files stay in your cloud storage and keep their sharing settings.</p>
                    <ul className={styles.providers}>
                        {available.map((item) => (
                            <ProviderRow
                                key={item.provider}
                                item={item}
                                busy={busy}
                                expired={expired.has(item.provider) && reconnected !== item.provider}
                                error={problem?.provider === item.provider ? problem.message : ''}
                                onChoose={() => (item.provider === 'google_drive' ? selectDrive() : void listDropbox())}
                                onConnect={() => connect(item.provider)}
                            >
                                {item.provider === 'dropbox' && dropbox ? (
                                    <DropboxFiles
                                        listing={dropbox}
                                        busy={busy}
                                        onPick={(file) => { void run('dropbox', () => attach('dropbox', file)); }}
                                        onMore={() => { void listDropbox(dropbox.cursor); }}
                                    />
                                ) : null}
                            </ProviderRow>
                        ))}
                    </ul>
                    {/* A new tab keeps this note draft intact. */}
                    <a className={styles.manage} href="/?settings=storage" target="_blank" rel="noopener noreferrer">Manage cloud storage</a>
                </> : null}
            </div>
        </Modal>
    );
}
