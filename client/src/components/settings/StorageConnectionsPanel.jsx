import React, { useState } from 'react';

import { useStorageConnections } from '../../hooks/useStorageConnections';
import { STORAGE_PROVIDERS, providerLabel } from '../../utils/storageConnectionCopy';
import Badge from '../atoms/Badge';
import Button from '../atoms/Button';
import StorageProviderIcon from '../atoms/StorageProviderIcon';
import LoadingState from '../common/LoadingState';
import SettingsSection from './SettingsSection';
import styles from './StorageConnectionsPanel.module.css';
import Input from '../atoms/Input';

const STATUS_BADGES = {
    active: ['Connected', 'success'],
    reconnect_required: ['Needs reconnecting', 'warning'],
    disconnected: ['Disconnected', 'neutral'],
    not_connected: ['Not connected', 'neutral'],
    unavailable: ['Unavailable', 'neutral'],
};
const errorText = (error) => error?.response?.data?.error || error?.message || 'Something went wrong. Try again.';
const attachmentsText = (count) => `${count} attachment${count === 1 ? '' : 's'}`;

function formatBytes(bytes) {
    if (!bytes) return null;
    const mib = bytes / (1024 * 1024);
    return mib >= 1024 ? `${(mib / 1024).toFixed(1)} GB` : `${Math.round(mib)} MB`;
}

function ProviderCard({ item, busy, onConnect, onDisconnect }) {
    const [confirming, setConfirming] = useState(false);
    const label = providerLabel(item.provider);
    const copy = STORAGE_PROVIDERS[item.provider] || {};
    const count = item.attachment_count || 0;
    const titleId = `storage-${item.provider}-title`;
    const [statusLabel, statusVariant] = STATUS_BADGES[item.status] || [item.status, 'neutral'];
    const connectedOn = item.connected_at
        ? new Date(item.connected_at).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
        : null;
    const showAccount = item.account_label && ['active', 'reconnect_required'].includes(item.status);

    return (
        <article className={styles.card} aria-labelledby={titleId} data-status={item.status}>
            <header className={styles.cardHeader}>
                <StorageProviderIcon provider={item.provider} size={28} className={styles.providerIcon} />
                <div className={styles.identity}>
                    <div className={styles.titleRow}>
                        <h4 id={titleId}>{label}</h4>
                        <Badge variant={statusVariant} size="sm">{statusLabel}</Badge>
                    </div>
                    {showAccount && <p className={styles.account} title={item.account_label}>{item.account_label}</p>}
                </div>
            </header>

            {item.status === 'unavailable' && (
                <p className={styles.muted}>{label} isn’t available on this deployment yet.</p>
            )}

            {item.status === 'active' && (
                <>
                    <dl className={styles.details}>
                        <div><dt>Uploads to</dt><dd>{copy.uploadFolder}</dd></div>
                        {connectedOn && <div><dt>Since</dt><dd>{connectedOn}</dd></div>}
                        <div><dt>Used by</dt><dd>{attachmentsText(count)}</dd></div>
                    </dl>
                    {confirming ? (
                        <div className={styles.confirm} role="group" aria-label={`Confirm disconnecting ${label}`}>
                            <p>
                                {count > 0 ? `${attachmentsText(count)} will stop displaying until you reconnect. ` : ''}
                                Your files stay in {label}, and Fractal Goals’ access is revoked.
                            </p>
                            <div className={styles.actions}>
                                <Button variant="secondary" size="sm" disabled={busy} onClick={() => setConfirming(false)}>Cancel</Button>
                                <Button variant="danger" size="sm" isLoading={busy} onClick={() => onDisconnect(item.provider)}>Disconnect</Button>
                            </div>
                        </div>
                    ) : (
                        <div className={styles.actions}>
                            <Button variant="secondary" size="sm" disabled={busy} onClick={() => setConfirming(true)}>Disconnect {label}</Button>
                        </div>
                    )}
                </>
            )}

            {item.status === 'reconnect_required' && (
                <p className={styles.warning}>
                    Access to {item.account_label || label} expired or was removed in {label}.
                    {count > 0 ? ` ${attachmentsText(count)} can’t display until you reconnect.` : ''}
                </p>
            )}

            {item.status === 'disconnected' && count > 0 && (
                <p className={styles.muted}>
                    {attachmentsText(count)} from {item.account_label || label} can’t display until you reconnect that account.
                </p>
            )}

            {['not_connected', 'disconnected', 'reconnect_required'].includes(item.status) && (
                <>
                    <p className={styles.muted}>{copy.scope}</p>
                    <div className={styles.actions}>
                        <Button size="sm" disabled={busy} onClick={() => onConnect(item.provider)}>
                            {item.status === 'not_connected' ? `Connect ${label}` : `Reconnect ${label}`}
                        </Button>
                    </div>
                </>
            )}
        </article>
    );
}

export default function StorageConnectionsPanel() {
    const {
        providers, limits, isLoading, isError, refetch, connect, disconnect, isDisconnecting, lastResult, clearLastResult,
        uploadDestination, setUploadDestination, isSavingDestination,
    } = useStorageConnections();
    const connected = providers.filter((item) => item.connected);
    const [error, setError] = useState('');
    const [notice, setNotice] = useState('');
    const status = lastResult || (notice ? { ok: true, message: notice } : null);

    const reset = () => { setError(''); setNotice(''); clearLastResult(); };
    const handleConnect = (provider) => {
        reset();
        connect(provider).catch((failure) => setError(errorText(failure)));
    };
    const handleDisconnect = async (provider) => {
        reset();
        try {
            await disconnect(provider);
            setNotice(`${providerLabel(provider)} disconnected.`);
        } catch (failure) {
            setError(errorText(failure));
        }
    };

    const handleDestination = async (provider) => {
        reset();
        try {
            await setUploadDestination(provider);
            setNotice(`New uploads will be saved to ${providerLabel(provider)}.`);
        } catch (failure) {
            setError(errorText(failure));
        }
    };

    return (
        <div className={styles.panel}>
            <SettingsSection
                title="Cloud storage"
                description="Attach pictures, video and audio to notes from your own cloud storage. Originals stay in your account; Fractal Goals keeps only a reference to each file."
            >
                {status && <p className={status.ok ? styles.success : styles.error} role={status.ok ? 'status' : 'alert'}>{status.message}</p>}
                {error && <p className={styles.error} role="alert">{error}</p>}

                <div className={styles.section}>
                    {isLoading && <LoadingState variant="inline" label="Loading storage accounts…" />}
                    {isError && (
                        <p className={styles.error} role="alert">
                            Storage accounts couldn’t load. <Button size="sm" variant="secondary" onClick={() => refetch()}>Retry</Button>
                        </p>
                    )}
                    {!isLoading && !isError && (
                        <div className={styles.cards}>
                            {providers.map((item) => (
                                <ProviderCard key={item.provider} item={item} busy={isDisconnecting}
                                    onConnect={handleConnect} onDisconnect={handleDisconnect} />
                            ))}
                        </div>
                    )}
                    {!isLoading && !isError && providers.length > 0 && providers.every((item) => item.status === 'unavailable') && (
                        <p className={styles.muted}>You can still paste shared links to pictures and video into any note.</p>
                    )}
                </div>
            </SettingsSection>

            {connected.length > 1 && (
                <SettingsSection
                    title="Save new uploads to"
                    description="Files you paste, drop or upload from this device go to this account."
                >
                    <div className={styles.destinations} role="radiogroup" aria-label="Save new uploads to">
                        {connected.map((item) => (
                            <label key={item.provider} className={styles.destination}>
                                <Input unstyled type="radio" name="storage-upload-destination" value={item.provider}
                                    checked={uploadDestination === item.provider} disabled={isSavingDestination}
                                    onChange={() => handleDestination(item.provider)} />
                                <StorageProviderIcon provider={item.provider} size={20} />
                                <span>
                                    <strong>{providerLabel(item.provider)}</strong>
                                    <span className={styles.muted}>{item.account_label}</span>
                                </span>
                            </label>
                        ))}
                    </div>
                </SettingsSection>
            )}

            <SettingsSection title="Limits">
                <ul className={styles.limits}>
                    {limits?.max_file_bytes && <li>Up to {formatBytes(limits.max_file_bytes)} per file</li>}
                    {limits?.max_attachments && <li>Up to {limits.max_attachments} attachments per note</li>}
                    <li>JPEG, PNG, WebP and GIF pictures; MP4 and WebM video; MP3, M4A, WAV, FLAC and OGG audio</li>
                    <li>Attachments need an internet connection; note text still works offline</li>
                </ul>
                <p className={styles.muted}>
                    Disconnecting or deleting a note never deletes files from your storage.{' '}
                    <a href="/privacy" target="_blank" rel="noopener noreferrer">Privacy Policy</a>
                </p>
            </SettingsSection>
        </div>
    );
}
