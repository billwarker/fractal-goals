import React, { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, Navigate } from 'react-router-dom';
import { ACCOUNT_TIERS, DEFAULT_ACCOUNT_TIER } from '../constants/accountTiers';
import BetaSignupsPanel from '../components/admin/BetaSignupsPanel';
import LiveDemoPanel from '../components/admin/LiveDemoPanel';
import SubscriptionStatus from '../components/admin/SubscriptionStatus';
import TierQuotasPanel from '../components/admin/TierQuotasPanel';
import UsagePanel from '../components/admin/UsagePanel';
import { useAuth } from '../contexts/AuthContext';
import CloseButton from '../components/atoms/CloseButton';
import ModalBackdrop from '../components/atoms/ModalBackdrop';
import { queryKeys } from '../hooks/queryKeys';
import { adminApi } from '../utils/api';
import notify from '../utils/notify';
import { formatError } from '../utils/mutationNotify';
import LoadingState from '../components/common/LoadingState';
import { copyText } from '../platform';
import Button from '../components/atoms/Button';
import Input from '../components/atoms/Input';
import Select from '../components/atoms/Select';
import { useSupportSessionControls } from '../support/SupportBanner';
import styles from './Admin.module.css';

const ADMIN_USERS_KEY = ['admin', 'users'];
const ADMIN_SUMMARY_KEY = ['admin', 'summary'];
const ADMIN_INVITES_KEY = ['admin', 'invite-keys'];
const ADMIN_TIER_QUOTAS_KEY = ['admin', 'tier-quotas'];
const ADMIN_FEATURE_FLAGS_KEY = ['admin', 'feature-flags'];
const QUOTA_PLACEHOLDER = '{"goals": 100, "sessions": 500}';
const formatDate = (value) => value ? new Date(value).toLocaleString() : 'Never';
const formatLockStatus = (user) => user?.locked_until
    ? `Locked until ${formatDate(user.locked_until)}`
    : 'Not locked';
const formatBytes = (bytes) => {
    if (bytes === null || bytes === undefined) return 'unlimited';
    const units = ['B', 'KB', 'MB', 'GB'];
    let value = Number(bytes) || 0;
    let index = 0;
    while (value >= 1024 && index < units.length - 1) {
        value /= 1024;
        index += 1;
    }
    return `${value.toFixed(index === 0 ? 0 : 1)} ${units[index]}`;
};
const getAccountStatusLabel = (user) => (user?.is_active ? 'Active' : 'Suspended');
const getUserActionSuccessMessage = (action, data = {}) => {
    if (action === 'status') {
        return data.is_active
            ? 'User account reactivated. They can log in again.'
            : 'User account suspended. They cannot log in.';
    }
    if (action === 'unlock') return 'Login lock cleared';
    if (action === 'forcePasswordChange') {
        return data.force_password_change
            ? 'User must change their password at next sign-in'
            : 'Password change requirement cleared';
    }
    if (action === 'temporaryPassword') return 'Temporary password generated';
    if (action === 'tier') return 'User tier updated';
    if (action === 'quota') return 'User quota updated';
    if (action === 'role') return 'User role updated';
    if (action === 'softDelete') return 'User soft deleted';
    if (action === 'hardDelete') return 'User hard deleted';
    return 'User action completed';
};
const formatQuotaJson = (value) => JSON.stringify(value || {}, null, 2);
const getTierDefaultQuotas = (user, tier) => {
    const defaults = user?.tier_default_limits || {};
    const tierDefaults = defaults[tier] ?? defaults[DEFAULT_ACCOUNT_TIER] ?? {};
    return tierDefaults || {};
};
function UsageBar({ label, used, limit }) {
    const unlimited = limit === null || limit === undefined;
    const percent = unlimited ? 100 : Math.min(100, Math.round((used / Math.max(limit, 1)) * 100));
    return (
        <div className={styles.usageCard}>
            <div className={styles.usageHeader}>
                <span>{label}</span>
                <span>{used} / {unlimited ? 'unlimited' : limit}</span>
            </div>
            <div className={styles.barTrack}>
                <div className={styles.barFill} style={{ width: `${percent}%` }} />
            </div>
        </div>
    );
}
function StorageEditor({ user }) {
    const queryClient = useQueryClient();
    const [draftMb, setDraftMb] = useState(() => String(Math.round((user.storage_limit_bytes ?? 0) / 1048576)));
    const mutation = useMutation({
        mutationFn: () => adminApi.updateUser(user.id, {
            storage_limit_bytes: Math.max(0, Number(draftMb || 0)) * 1048576,
        }),
        onSuccess: () => {
            queryClient.invalidateQueries({ queryKey: ADMIN_USERS_KEY });
            queryClient.invalidateQueries({ queryKey: ADMIN_SUMMARY_KEY });
            notify.success('Storage limit updated');
        },
        onError: (error) => notify.error(`Failed to update storage: ${formatError(error)}`),
    });
    return (
        <div className={styles.storageEditor}>
            <Input unstyled
                value={draftMb}
                onChange={(event) => setDraftMb(event.target.value)}
                type="number"
                min="0"
                aria-label={`Storage limit for ${user.username}`}
            />
            <span>MB</span>
            <Button unstyled onClick={() => mutation.mutate()} disabled={mutation.isPending}>Save</Button>
        </div>
    );
}
function FeatureFlagsPanel() {
    const queryClient = useQueryClient();
    const featureFlagsQuery = useQuery({
        queryKey: ADMIN_FEATURE_FLAGS_KEY,
        queryFn: async () => (await adminApi.getFeatureFlags()).data,
    });
    const mutation = useMutation({
        mutationFn: ({ key, enabled }) => adminApi.updateFeatureFlags({ flags: { [key]: enabled } }),
        onSuccess: (res) => {
            queryClient.setQueryData(ADMIN_FEATURE_FLAGS_KEY, res.data);
            queryClient.setQueryData(queryKeys.featureFlags(), res.data.flags || {});
            notify.success('Feature flag updated');
        },
        onError: (error) => notify.error(`Failed to update feature flag: ${formatError(error)}`),
    });
    if (featureFlagsQuery.isLoading) {
        return <LoadingState label="Loading feature flags…" />;
    }
    if (featureFlagsQuery.isError) {
        return <div className={styles.status}>Failed to load feature flags.</div>;
    }
    const definitions = featureFlagsQuery.data?.definitions || [];
    return (
        <section className={styles.section}>
            <div className={styles.featureFlagsHeader}>
                <h2>Feature Flags</h2>
                <p>Control access to experimental or high-complexity app surfaces.</p>
            </div>
            <div className={styles.featureFlagList}>
                {definitions.map((flag) => (
                    <div className={styles.featureFlagItem} key={flag.key}>
                        <div>
                            <strong>{flag.label}</strong>
                            <span>{flag.description}</span>
                        </div>
                        <label className={styles.featureFlagSwitch}>
                            <Input unstyled
                                type="checkbox"
                                aria-label={flag.label}
                                checked={Boolean(flag.enabled)}
                                disabled={mutation.isPending}
                                onChange={(event) => mutation.mutate({
                                    key: flag.key,
                                    enabled: event.target.checked,
                                })}
                            />
                            <span>{flag.enabled ? 'On' : 'Off'}</span>
                        </label>
                    </div>
                ))}
            </div>
        </section>
    );
}
function UserActionsModal({ user, isOpen, onClose, onAction, isPending, generatedPassword }) {
    const [activeTab, setActiveTab] = useState('account');
    const [tierDraft, setTierDraft] = useState(user?.membership_tier || DEFAULT_ACCOUNT_TIER);
    const [roleDraft, setRoleDraft] = useState(user?.role || 'user');
    const [storageDraftMb, setStorageDraftMb] = useState('0');
    const [quotaDraft, setQuotaDraft] = useState('{}');
    const [softConfirm, setSoftConfirm] = useState('');
    const [hardConfirm, setHardConfirm] = useState('');
    React.useEffect(() => {
        if (!user) return;
        setTierDraft(user.membership_tier || DEFAULT_ACCOUNT_TIER);
        setRoleDraft(user.role || 'user');
        setStorageDraftMb(String(Math.round((user.storage_limit_bytes ?? 0) / 1048576)));
        setQuotaDraft(formatQuotaJson(user.limits || user.quota_overrides || {}));
        setSoftConfirm('');
        setHardConfirm('');
    }, [user]);
    React.useEffect(() => {
        if (isOpen && user?.id) setActiveTab('account');
    }, [isOpen, user?.id]);
    React.useEffect(() => {
        if (!isOpen) return undefined;
        const previousOverflow = document.body.style.overflow;
        document.body.style.overflow = 'hidden';
        const handleEsc = (event) => {
            if (event.key === 'Escape') onClose();
        };
        document.addEventListener('keydown', handleEsc);
        return () => {
            document.body.style.overflow = previousOverflow;
            document.removeEventListener('keydown', handleEsc);
        };
    }, [isOpen, onClose]);
    if (!user || !isOpen) return null;
    const submitQuota = () => {
        try {
            const parsed = quotaDraft.trim() ? JSON.parse(quotaDraft) : {};
            onAction('quota', {
                quota_overrides: parsed,
                storage_limit_bytes: Math.max(0, Number(storageDraftMb || 0)) * 1048576,
            });
        } catch {
            notify.error('Quota overrides must be valid JSON');
        }
    };
    const resetQuotaToTierDefaults = () => {
        setQuotaDraft(formatQuotaJson(getTierDefaultQuotas(user, tierDraft)));
        onAction('quota', {
            quota_overrides: {},
            storage_limit_bytes: Math.max(0, Number(storageDraftMb || 0)) * 1048576,
        });
    };
    const tabs = [
        ['account', 'Account'],
        ['quota', 'Quota'],
        ['access', 'Access'],
        ['password', 'Password'],
        ['destructive', 'Destructive'],
    ];
    return (
        <ModalBackdrop className={styles.actionsOverlay} onClose={onClose} aria-modal="true" role="dialog">
            <div className={styles.actionsShell} onClick={(event) => event.stopPropagation()}>
                <div className={styles.actionsHeader}>
                    <h2>Actions for {user.username}</h2>
                    <CloseButton onClick={onClose} className={styles.actionsCloseButton} aria-label="Close user actions" />
                </div>
                <div className={styles.actionsBody}>
                    <aside className={styles.actionsSidebar}>
                        <div className={styles.actionsTabMenu}>
                            {tabs.map(([key, label]) => (
                                <Button unstyled
                                    key={key}
                                    className={`${styles.actionsTab} ${activeTab === key ? styles.actionsTabActive : ''}`}
                                    onClick={() => setActiveTab(key)}
                                >
                                    {label}
                                </Button>
                            ))}
                        </div>
                        <div className={styles.actionsUserSummary}>
                            <strong>{user.email}</strong>
                            <span>{getAccountStatusLabel(user)} · {user.membership_tier}</span>
                        </div>
                    </aside>
                    <div className={styles.actionsContentArea}>
                        {activeTab === 'account' && (
                            <section className={styles.actionsTabContent}>
                                <h3 className={styles.actionsSectionTitle}>Account</h3>
                                <div className={styles.actionsFormStack}>
                                    <div className={styles.actionsControlRow}>
                                        <label>
                                            <span>Tier</span>
                                            <Select unstyled value={tierDraft} onChange={(event) => setTierDraft(event.target.value)}>
                                                {ACCOUNT_TIERS.map((tier) => (
                                                    <option key={tier} value={tier}>{tier}</option>
                                                ))}
                                            </Select>
                                        </label>
                                        <Button unstyled
                                            onClick={() => onAction('tier', { membership_tier: tierDraft })}
                                            disabled={isPending}
                                        >
                                            Upgrade Tier
                                        </Button>
                                    </div>
                                    <div className={styles.actionsControlRow}>
                                        <label>
                                            <span>Role</span>
                                            <Select unstyled value={roleDraft} onChange={(event) => setRoleDraft(event.target.value)}>
                                                <option value="user">user</option>
                                                <option value="admin">admin</option>
                                            </Select>
                                        </label>
                                        <Button unstyled
                                            onClick={() => onAction('role', { role: roleDraft })}
                                            disabled={isPending}
                                        >
                                            Update Role
                                        </Button>
                                    </div>
                                    <SubscriptionStatus subscription={user.subscription} />
                                </div>
                            </section>
                        )}
                        {activeTab === 'quota' && (
                            <section className={styles.actionsTabContent}>
                                <h3 className={styles.actionsSectionTitle}>Quota</h3>
                                <p className={styles.actionsDescription}>Update storage and resource overrides for this user.</p>
                                <div className={styles.actionsFormStack}>
                                    <label className={styles.actionsField}>
                                        <span>Storage MB</span>
                                        <Input unstyled
                                            type="number"
                                            min="0"
                                            value={storageDraftMb}
                                            onChange={(event) => setStorageDraftMb(event.target.value)}
                                        />
                                    </label>
                                    <label className={styles.actionsField}>
                                        <span>Quota overrides JSON</span>
                                        <textarea
                                            value={quotaDraft}
                                            onChange={(event) => setQuotaDraft(event.target.value)}
                                            placeholder={QUOTA_PLACEHOLDER}
                                            rows={8}
                                        />
                                    </label>
                                    <Button unstyled className={styles.actionsPrimaryButton} onClick={submitQuota} disabled={isPending}>
                                        Upgrade Quotas
                                    </Button>
                                    <Button unstyled onClick={resetQuotaToTierDefaults} disabled={isPending}>
                                        Reset to Tier Defaults
                                    </Button>
                                </div>
                            </section>
                        )}
                        {activeTab === 'access' && (
                            <section className={styles.actionsTabContent}>
                                <h3 className={styles.actionsSectionTitle}>Access</h3>
                                <div className={styles.accountStatusPanel}>
                                    <div className={styles.accessStatusRow}>
                                        <span>Account status</span>
                                        <strong
                                            className={`${styles.accountStatusBadge} ${
                                                user.is_active ? styles.accountStatusActive : styles.accountStatusSuspended
                                            }`}
                                        >
                                            {getAccountStatusLabel(user)}
                                        </strong>
                                        <p>
                                            {user.is_active
                                                ? 'Admin access state: this account is allowed to sign in.'
                                                : 'Admin access state: this account is suspended and cannot sign in.'}
                                        </p>
                                    </div>
                                    <div className={styles.accessStatusRow}>
                                        <span>Login lock</span>
                                        <strong
                                            className={`${styles.accountStatusBadge} ${
                                                user.locked_until ? styles.accountStatusLocked : styles.accountStatusNeutral
                                            }`}
                                        >
                                            {formatLockStatus(user)}
                                        </strong>
                                        <p>
                                            Security lockout from failed password attempts. Failed logins: {user.failed_login_count || 0}
                                        </p>
                                    </div>
                                </div>
                                <div className={styles.actionsButtonStack}>
                                    <Button unstyled
                                        onClick={() => onAction('status', { is_active: !user.is_active })}
                                        disabled={isPending}
                                    >
                                        {user.is_active ? 'Suspend Account' : 'Reactivate Account'}
                                    </Button>
                                    <Button unstyled onClick={() => onAction('unlock')} disabled={isPending}>Clear Login Lock</Button>
                                    <Button unstyled
                                        onClick={() => onAction('forcePasswordChange', { force_password_change: !user.force_password_change })}
                                        disabled={isPending}
                                    >
                                        {user.force_password_change ? 'Clear Password Change' : 'Force Password Change'}
                                    </Button>
                                </div>
                            </section>
                        )}
                        {activeTab === 'password' && (
                            <section className={styles.actionsTabContent}>
                                <h3 className={styles.actionsSectionTitle}>Password</h3>
                                <p className={styles.actionsDescription}>Generate a temporary password and mark the account for password-change follow-up.</p>
                                <div className={styles.actionsButtonStack}>
                                    <Button unstyled onClick={() => onAction('temporaryPassword')} disabled={isPending}>
                                        Generate Temporary Password
                                    </Button>
                                </div>
                                {generatedPassword && (
                                    <div className={styles.generatedKey}>
                                        <span>Temporary password: {generatedPassword}</span>
                                        <Button unstyled onClick={() => { copyText(generatedPassword).catch(() => {}); }}>Copy</Button>
                                    </div>
                                )}
                            </section>
                        )}
                        {activeTab === 'destructive' && (
                            <section className={`${styles.actionsTabContent} ${styles.actionsDangerContent}`}>
                                <h3 className={styles.actionsSectionTitle}>Destructive</h3>
                                <p className={styles.actionsDescription}>Soft delete disables and anonymizes. Hard delete removes the user and owned records.</p>
                                <div className={styles.actionsFormStack}>
                                    <div className={styles.actionsControlRow}>
                                        <label>
                                            <span>Type soft delete</span>
                                            <Input unstyled
                                                value={softConfirm}
                                                onChange={(event) => setSoftConfirm(event.target.value)}
                                                placeholder="soft delete"
                                            />
                                        </label>
                                        <Button unstyled
                                            className={styles.dangerButton}
                                            onClick={() => onAction('softDelete')}
                                            disabled={isPending || softConfirm !== 'soft delete'}
                                        >
                                            Soft Delete User
                                        </Button>
                                    </div>
                                    <div className={styles.actionsControlRow}>
                                        <label>
                                            <span>Type hard delete {user.username}</span>
                                            <Input unstyled
                                                value={hardConfirm}
                                                onChange={(event) => setHardConfirm(event.target.value)}
                                                placeholder={`hard delete ${user.username}`}
                                            />
                                        </label>
                                        <Button unstyled
                                            className={styles.dangerButton}
                                            onClick={() => onAction('hardDelete')}
                                            disabled={isPending || hardConfirm !== `hard delete ${user.username}`}
                                        >
                                            Hard Delete User
                                        </Button>
                                    </div>
                                </div>
                            </section>
                        )}
                    </div>
                </div>
            </div>
        </ModalBackdrop>
    );
}
function UserRow({ user, onActions }) {
    const [expanded, setExpanded] = useState(false);
    const resources = user.resources || Object.keys(user.usage || {});
    const labels = user.labels || {};
    const storage = user.storage || {};
    const storageLimit = storage.limit_bytes ?? user.storage_limit_bytes;
    const storagePercent = storageLimit ? Math.min(100, Math.round((storage.used_bytes / storageLimit) * 100)) : 100;
    const { enter: enterSupportSession } = useSupportSessionControls();
    const openFractal = (rootId, mode) => {
        enterSupportSession({ userId: user.id, rootId, mode }).catch((error) => {
            notify.error(`Could not open the account: ${formatError(error)}`);
        });
    };
    return (
        <>
            <tr>
                <td>
                    <Button unstyled className={styles.expandButton} onClick={() => setExpanded((value) => !value)}>
                        {expanded ? '-' : '+'}
                    </Button>
                </td>
                <td>
                    <strong>{user.username}</strong>
                    <div className={styles.muted}>{user.email}</div>
                </td>
                <td>{user.role}</td>
                <td>{getAccountStatusLabel(user)}</td>
                <td>{formatDate(user.created_at)}</td>
                <td>{formatDate(user.last_login_at)}</td>
                <td>{user.membership_tier}</td>
                <td>{user.fractals?.length || 0}</td>
                <td>
                    <div>{formatBytes(storage.used_bytes)} / {formatBytes(storageLimit)}</div>
                </td>
                <td>
                    <Button unstyled onClick={() => onActions(user)}>Actions</Button>
                </td>
            </tr>
            {expanded && (
                <tr>
                    <td />
                    <td colSpan="9">
                        <div className={styles.expandedPanel}>
                            <div className={styles.quotaGrid}>
                                {resources.map((resource) => (
                                    <UsageBar
                                        key={resource}
                                        label={labels[resource] || resource.replace(/_/g, ' ')}
                                        used={user.usage?.[resource] ?? 0}
                                        limit={user.limits?.[resource]}
                                    />
                                ))}
                                <div className={styles.usageCard}>
                                    <div className={styles.usageHeader}>
                                        <span>Storage</span>
                                        <span>{formatBytes(storage.used_bytes)} / {formatBytes(storageLimit)}</span>
                                    </div>
                                    <div className={styles.barTrack}>
                                        <div className={styles.barFill} style={{ width: `${storagePercent}%` }} />
                                    </div>
                                    <StorageEditor user={user} />
                                </div>
                            </div>
                            <table className={styles.subTable}>
                                <thead>
                                    <tr>
                                        <th>Fractal</th>
                                        <th>Created</th>
                                        <th>Goals</th>
                                        <th>Sessions</th>
                                        <th>Status</th>
                                        <th>Access</th>
                                    </tr>
                                </thead>
                                <tbody>
                                    {(user.fractals || []).map((fractal) => (
                                        <tr key={fractal.id}>
                                            <td>{fractal.name}</td>
                                            <td>{formatDate(fractal.created_at)}</td>
                                            <td>{fractal.goal_count}</td>
                                            <td>{fractal.session_count}</td>
                                            <td>{fractal.completed ? 'Complete' : 'Active'}</td>
                                            <td className={styles.rowActions}>
                                                <Button unstyled onClick={() => openFractal(fractal.id, 'read_only')}>Read</Button>
                                                <Button unstyled onClick={() => openFractal(fractal.id, 'read_write')}>Write</Button>
                                            </td>
                                        </tr>
                                    ))}
                                </tbody>
                            </table>
                        </div>
                    </td>
                </tr>
            )}
        </>
    );
}
function Admin() {
    const { user, loading } = useAuth();
    const [tab, setTab] = useState('overview');
    const [search, setSearch] = useState('');
    const [newKey, setNewKey] = useState(null);
    const [inviteLabel, setInviteLabel] = useState('');
    const [inviteEmail, setInviteEmail] = useState('');
    const [createdPassword, setCreatedPassword] = useState(null);
    const [selectedUser, setSelectedUser] = useState(null);
    const [generatedUserPassword, setGeneratedUserPassword] = useState(null);
    const [userDraft, setUserDraft] = useState({
        username: '',
        email: '',
        storage_limit_mb: '',
    });
    const queryClient = useQueryClient();
    const summaryQuery = useQuery({
        queryKey: ADMIN_SUMMARY_KEY,
        queryFn: async () => (await adminApi.getSummary()).data,
        enabled: Boolean(user?.is_admin),
    });
    const usersQuery = useQuery({
        queryKey: [...ADMIN_USERS_KEY, search],
        queryFn: async () => (await adminApi.getUsers({ search })).data,
        enabled: Boolean(user?.is_admin),
    });
    const invitesQuery = useQuery({
        queryKey: ADMIN_INVITES_KEY,
        queryFn: async () => (await adminApi.getInviteKeys()).data,
        enabled: Boolean(user?.is_admin),
    });
    const tierQuotasQuery = useQuery({
        queryKey: ADMIN_TIER_QUOTAS_KEY,
        queryFn: async () => (await adminApi.getTierQuotas()).data,
        enabled: Boolean(user?.is_admin),
    });
    const createInviteMutation = useMutation({
        mutationFn: () => {
            const payload = {};
            if (inviteEmail.trim()) payload.email = inviteEmail.trim();
            if (inviteLabel.trim()) payload.label = inviteLabel.trim();
            return adminApi.createInviteKey(payload);
        },
        onSuccess: (res) => {
            setNewKey(res.data.key);
            setInviteLabel('');
            setInviteEmail('');
            queryClient.invalidateQueries({ queryKey: ADMIN_INVITES_KEY });
            queryClient.invalidateQueries({ queryKey: ADMIN_SUMMARY_KEY });
        },
        onError: (error) => notify.error(`Failed to create invite key: ${formatError(error)}`),
    });
    const revokeInviteMutation = useMutation({
        mutationFn: (inviteId) => adminApi.revokeInviteKey(inviteId),
        onSuccess: () => {
            queryClient.invalidateQueries({ queryKey: ADMIN_INVITES_KEY });
            queryClient.invalidateQueries({ queryKey: ADMIN_SUMMARY_KEY });
        },
        onError: (error) => notify.error(`Failed to revoke invite key: ${formatError(error)}`),
    });
    const createUserMutation = useMutation({
        mutationFn: () => {
            const payload = {
                username: userDraft.username,
                email: userDraft.email,
            };
            if (userDraft.storage_limit_mb !== '') {
                payload.storage_limit_bytes = Math.max(0, Number(userDraft.storage_limit_mb || 0)) * 1048576;
            }
            return adminApi.createUser(payload);
        },
        onSuccess: (res) => {
            setCreatedPassword(res.data.temporary_password);
            setUserDraft({ username: '', email: '', storage_limit_mb: '' });
            queryClient.invalidateQueries({ queryKey: ADMIN_USERS_KEY });
            queryClient.invalidateQueries({ queryKey: ADMIN_SUMMARY_KEY });
            notify.success('User created');
        },
        onError: (error) => notify.error(`Failed to create user: ${formatError(error)}`),
    });
    const adminActionMutation = useMutation({
        mutationFn: ({ action, targetUserId, data }) => {
            if (action === 'softDelete') return adminApi.softDeleteUser(targetUserId);
            if (action === 'hardDelete') return adminApi.hardDeleteUser(targetUserId);
            if (action === 'temporaryPassword') return adminApi.generateTemporaryPassword(targetUserId);
            if (action === 'tier') return adminApi.updateUserTier(targetUserId, data);
            if (action === 'quota') return adminApi.updateUserQuota(targetUserId, data);
            if (action === 'status') return adminApi.updateUserStatus(targetUserId, data);
            if (action === 'unlock') return adminApi.unlockUser(targetUserId);
            if (action === 'forcePasswordChange') return adminApi.forcePasswordChange(targetUserId, data);
            if (action === 'role') return adminApi.updateUserRole(targetUserId, data);
            throw new Error(`Unknown admin action: ${action}`);
        },
        onSuccess: (res, variables) => {
            if (variables.action === 'temporaryPassword') {
                setGeneratedUserPassword(res.data.temporary_password);
            } else {
                setGeneratedUserPassword(null);
            }
            if (variables.action === 'softDelete' || variables.action === 'hardDelete') {
                setSelectedUser(null);
            } else if (res?.data?.id) {
                setSelectedUser(res.data);
            }
            queryClient.invalidateQueries({ queryKey: ADMIN_USERS_KEY });
            queryClient.invalidateQueries({ queryKey: ADMIN_SUMMARY_KEY });
            notify.success(getUserActionSuccessMessage(variables.action, variables.data));
        },
        onError: (error) => notify.error(`Failed to update user: ${formatError(error)}`),
    });
    const runUserAction = (action, data) => {
        if (!selectedUser) return;
        adminActionMutation.mutate({ action, targetUserId: selectedUser.id, data });
    };
    const summaryCards = useMemo(() => {
        const summary = summaryQuery.data;
        // Until the summary arrives (or if it fails) a total is unknown, not zero.
        const placeholder = summaryQuery.isError ? 'unavailable' : '–';
        const value = (raw, format = (number) => number) => (summary ? format(raw ?? 0) : placeholder);
        return [
            ['Users', value(summary?.total_users)],
            ['Active Users', value(summary?.active_users)],
            ['Fractals', value(summary?.total_fractals)],
            ['Sessions', value(summary?.total_sessions)],
            ['DB Storage', value(summary?.storage_bytes, formatBytes)],
            ['Invite Keys', value(summary?.invite_keys?.available)],
        ];
    }, [summaryQuery.data, summaryQuery.isError]);
    if (loading) return <LoadingState variant="page" label="Loading admin overview…" />;
    if (!user?.is_admin) return <Navigate to="/" replace />;
    return (
        <div className={styles.container}>
            <header className={styles.header}>
                <div>
                    <h1>Admin</h1>
                    <p>Users, tester onboarding, quotas, and storage controls.</p>
                </div>
                <Link to="/" className={styles.homeLink}>Home</Link>
            </header>
            <div className={styles.tabs} role="tablist" aria-label="Admin sections">
                {['overview', 'users', 'beta signups', 'tier quotas', 'feature flags', 'live demo', 'invite keys'].map((item) => (
                    <Button unstyled
                        key={item}
                        type="button"
                        role="tab"
                        aria-selected={tab === item}
                        className={tab === item ? styles.activeTab : ''}
                        onClick={() => setTab(item)}
                    >
                        {item}
                    </Button>
                ))}
            </div>
            {tab === 'overview' && (
                <UsagePanel enabled={Boolean(user?.is_admin) && tab === 'overview'} accountCards={summaryCards} />
            )}
            {tab === 'users' && (
                <section className={styles.section}>
                    <Input unstyled
                        className={styles.search}
                        placeholder="Search users"
                        value={search}
                        onChange={(event) => setSearch(event.target.value)}
                    />
                    <div className={styles.userCreator}>
                        <Input unstyled
                            placeholder="Username"
                            value={userDraft.username}
                            onChange={(event) => setUserDraft((draft) => ({ ...draft, username: event.target.value }))}
                        />
                        <Input unstyled
                            placeholder="Email"
                            type="email"
                            value={userDraft.email}
                            onChange={(event) => setUserDraft((draft) => ({ ...draft, email: event.target.value }))}
                        />
                        <Input unstyled
                            aria-label="New user storage limit"
                            placeholder="Tier default"
                            type="number"
                            min="0"
                            value={userDraft.storage_limit_mb}
                            onChange={(event) => setUserDraft((draft) => ({ ...draft, storage_limit_mb: event.target.value }))}
                        />
                        <span>MB</span>
                        <Button unstyled
                            onClick={() => createUserMutation.mutate()}
                            disabled={createUserMutation.isPending || !userDraft.username || !userDraft.email}
                        >
                            Add User
                        </Button>
                    </div>
                    {createdPassword && (
                        <div className={styles.generatedKey}>
                            <span>Temporary password: {createdPassword}</span>
                            <Button unstyled onClick={() => { copyText(createdPassword).catch(() => {}); }}>Copy</Button>
                        </div>
                    )}
                    <table className={styles.table}>
                        <thead>
                            <tr>
                                <th />
                                <th>User</th>
                                <th>Role</th>
                                <th>Status</th>
                                <th>Created</th>
                                <th>Last Login</th>
                                <th>Tier</th>
                                <th>Fractals</th>
                                <th>Storage</th>
                                <th>Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {(usersQuery.data?.users || []).map((item) => (
                                <UserRow
                                    key={item.id}
                                    user={item}
                                    onActions={(targetUser) => {
                                        setSelectedUser(targetUser);
                                        setGeneratedUserPassword(null);
                                    }}
                                />
                            ))}
                        </tbody>
                    </table>
                </section>
            )}
            {tab === 'beta signups' && (
                <BetaSignupsPanel enabled={Boolean(user?.is_admin) && tab === 'beta signups'} />
            )}
            {tab === 'tier quotas' && (
                <TierQuotasPanel tierQuotasQuery={tierQuotasQuery} />
            )}
            {tab === 'feature flags' && (
                <FeatureFlagsPanel />
            )}
            {tab === 'live demo' && (
                <LiveDemoPanel />
            )}
            {tab === 'invite keys' && (
                <section className={styles.section}>
                    <div className={styles.inviteCreator}>
                        <Input unstyled
                            placeholder="Email (optional)"
                            value={inviteEmail}
                            onChange={(event) => setInviteEmail(event.target.value)}
                        />
                        <Input unstyled
                            placeholder="Label"
                            value={inviteLabel}
                            onChange={(event) => setInviteLabel(event.target.value)}
                        />
                        <Button unstyled
                            onClick={() => createInviteMutation.mutate()}
                            disabled={createInviteMutation.isPending}
                        >
                            Generate
                        </Button>
                    </div>
                    {newKey && (
                        <div className={styles.generatedKey}>
                            <span>{newKey}</span>
                            <Button unstyled onClick={() => { copyText(newKey).catch(() => {}); }}>Copy</Button>
                        </div>
                    )}
                    <table className={styles.table}>
                        <thead>
                            <tr>
                                <th>Label</th>
                                <th>Email</th>
                                <th>Status</th>
                                <th>Created</th>
                                <th>Used</th>
                                <th />
                            </tr>
                        </thead>
                        <tbody>
                            {(invitesQuery.data || []).map((invite) => (
                                <tr key={invite.id}>
                                    <td>{invite.label || 'Tester invite'}</td>
                                    <td>{invite.assigned_email || 'Any email'}</td>
                                    <td>{invite.status}</td>
                                    <td>{formatDate(invite.created_at)}</td>
                                    <td>{formatDate(invite.used_at)}</td>
                                    <td>
                                        {invite.status === 'available' && (
                                            <Button unstyled onClick={() => revokeInviteMutation.mutate(invite.id)}>Revoke</Button>
                                        )}
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                </section>
            )}
            <UserActionsModal
                user={selectedUser}
                isOpen={Boolean(selectedUser)}
                onClose={() => {
                    setSelectedUser(null);
                    setGeneratedUserPassword(null);
                }}
                onAction={runUserAction}
                isPending={adminActionMutation.isPending}
                generatedPassword={generatedUserPassword}
            />
        </div>
    );
}
export default Admin;
