import React, { useState } from 'react';
import PropTypes from 'prop-types';

import {
    useFractalMetrics,
    useCreateFractalMetric,
    useUpdateFractalMetric,
    useDeleteFractalMetric,
} from '../../hooks/useActivityQueries';
import { formatError } from '../../utils/mutationNotify';
import notify from '../../utils/notify';
import Button from '../atoms/Button';
import IconButton from '../atoms/IconButton';
import Input from '../atoms/Input';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import TextArea from '../atoms/TextArea';
import TrashIcon from '../atoms/TrashIcon';
import LoadingState from '../common/LoadingState';
import ViewToggleTabs from '../common/ViewToggleTabs';
import DeleteConfirmModal from './DeleteConfirmModal';
import MetricInputSettingsFields, { defaultPrecisionForType } from './MetricInputSettingsFields';
import styles from './ManageMetricsModal.module.css';

const EMPTY_FORM = {
    name: '',
    unit: '',
    is_multiplicative: true,
    is_additive: true,
    input_type: 'number',
    precision: 2,
    default_value: '',
    higher_is_better: null,
    predefined_values: '',
    min_value: '',
    max_value: '',
    description: '',
};

function parsePredefinedValues(str) {
    if (!str || !str.trim()) return null;
    const parts = str.split(',').map((s) => s.trim()).filter(Boolean);
    const nums = parts.map(Number);
    if (nums.some(isNaN)) return null;
    return nums;
}

function numbersEqual(left, right) {
    return Math.abs(Number(left) - Number(right)) < 0.000001;
}

function isIntegerMetricValue(inputType, value) {
    return inputType !== 'integer' || Number.isInteger(Number(value));
}

function validateMetricSettings({ inputType, defaultValue, predefinedValues, minValue, maxValue }) {
    if (minValue != null && maxValue != null && minValue > maxValue) {
        return 'Min value cannot be greater than max value.';
    }

    const valuesToCheck = [
        ['Default value', defaultValue],
        ['Min value', minValue],
        ['Max value', maxValue],
        ...(predefinedValues || []).map((value, index) => [`Predefined value ${index + 1}`, value]),
    ];

    for (const [label, value] of valuesToCheck) {
        if (value == null) continue;
        if (!isIntegerMetricValue(inputType, value)) {
            return `${label} must be a whole number for integer metrics.`;
        }
        if (inputType === 'duration' && Number(value) < 0) {
            return `${label} cannot be negative for duration metrics.`;
        }
    }

    if (defaultValue != null) {
        if (minValue != null && defaultValue < minValue) {
            return 'Default value cannot be less than min value.';
        }
        if (maxValue != null && defaultValue > maxValue) {
            return 'Default value cannot be greater than max value.';
        }
    }

    if (predefinedValues?.length) {
        const uniqueValues = new Set(predefinedValues.map((value) => Number(value).toFixed(6)));
        if (uniqueValues.size !== predefinedValues.length) {
            return 'Predefined values cannot contain duplicates.';
        }

        for (const value of predefinedValues) {
            if (minValue != null && value < minValue) {
                return 'Predefined values cannot be less than min value.';
            }
            if (maxValue != null && value > maxValue) {
                return 'Predefined values cannot be greater than max value.';
            }
        }

        if (defaultValue != null && !predefinedValues.some((value) => numbersEqual(value, defaultValue))) {
            return 'Default value must be one of the predefined values.';
        }
        if (minValue != null && !predefinedValues.some((value) => numbersEqual(value, minValue))) {
            return 'Min value must be included in the predefined values.';
        }
        if (maxValue != null && !predefinedValues.some((value) => numbersEqual(value, maxValue))) {
            return 'Max value must be included in the predefined values.';
        }
    }

    return null;
}

function CopyIcon({ size = 13 }) {
    return (
        <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
            <rect x="9" y="9" width="13" height="13" rx="2" ry="2" />
            <path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1" />
        </svg>
    );
}

function MetricBadge({ label }) {
    return <span className={styles.badge}>{label}</span>;
}

function ManageMetricsModal({ isOpen, onClose, rootId }) {
    const { fractalMetrics = [], isLoading } = useFractalMetrics(rootId);
    const createMutation = useCreateFractalMetric(rootId);
    const updateMutation = useUpdateFractalMetric(rootId);
    const deleteMutation = useDeleteFractalMetric(rootId);

    const [editingId, setEditingId] = useState(null);
    const [copyingFrom, setCopyingFrom] = useState(null); // name of metric being copied
    const [mobileTab, setMobileTab] = useState('list');
    const [form, setForm] = useState(EMPTY_FORM);
    const [metricToDelete, setMetricToDelete] = useState(null);
    const [validationMessage, setValidationMessage] = useState('');

    const handleClose = () => {
        setEditingId(null);
        setCopyingFrom(null);
        setMobileTab('list');
        setMetricToDelete(null);
        setForm(EMPTY_FORM);
        setValidationMessage('');
        onClose();
    };

    const handleSelectMetric = (metric) => {
        setEditingId(metric.id);
        setCopyingFrom(null);
        setMobileTab('editor');
        setValidationMessage('');
        setForm({
            name: metric.name || '',
            unit: metric.unit || '',
            is_multiplicative: metric.is_multiplicative ?? true,
            is_additive: metric.is_additive ?? true,
            input_type: metric.input_type || 'number',
            precision: metric.input_type === 'integer'
                ? 0
                : (metric.precision ?? defaultPrecisionForType(metric.input_type)),
            default_value: metric.default_value != null ? String(metric.default_value) : '',
            higher_is_better: metric.higher_is_better ?? null,
            predefined_values: metric.predefined_values ? metric.predefined_values.join(', ') : '',
            min_value: metric.min_value != null ? String(metric.min_value) : '',
            max_value: metric.max_value != null ? String(metric.max_value) : '',
            description: metric.description || '',
        });
    };

    const handleCopy = (metric) => {
        setEditingId(null);
        setCopyingFrom(metric.name);
        setMobileTab('editor');
        setValidationMessage('');
        setForm({
            name: metric.name || '',
            unit: metric.unit || '',
            is_multiplicative: metric.is_multiplicative ?? true,
            is_additive: metric.is_additive ?? true,
            input_type: metric.input_type || 'number',
            precision: metric.input_type === 'integer'
                ? 0
                : (metric.precision ?? defaultPrecisionForType(metric.input_type)),
            default_value: metric.default_value != null ? String(metric.default_value) : '',
            higher_is_better: metric.higher_is_better ?? null,
            predefined_values: metric.predefined_values ? metric.predefined_values.join(', ') : '',
            min_value: metric.min_value != null ? String(metric.min_value) : '',
            max_value: metric.max_value != null ? String(metric.max_value) : '',
            description: metric.description || '',
        });
    };

    const handleCancelEdit = () => {
        setEditingId(null);
        setCopyingFrom(null);
        setMobileTab('list');
        setForm(EMPTY_FORM);
        setValidationMessage('');
    };

    const setField = (field, value) => {
        setValidationMessage('');
        setForm((prev) => ({ ...prev, [field]: value }));
    };

    const setInputType = (inputType) => {
        setValidationMessage('');
        setForm((prev) => ({
            ...prev,
            input_type: inputType,
            precision: inputType === prev.input_type ? prev.precision : defaultPrecisionForType(inputType),
        }));
    };

    const handleSubmit = async () => {
        setValidationMessage('');
        const predefined = parsePredefinedValues(form.predefined_values);
        if (form.predefined_values.trim() && predefined === null) {
            const message = 'Predefined values must be comma-separated numbers.';
            setValidationMessage(message);
            notify.error(message);
            return;
        }

        const defaultValue = form.default_value !== '' ? Number(form.default_value) : null;
        const minValue = form.min_value !== '' ? Number(form.min_value) : null;
        const maxValue = form.max_value !== '' ? Number(form.max_value) : null;
        const settingsError = validateMetricSettings({
            inputType: form.input_type,
            defaultValue,
            predefinedValues: predefined,
            minValue,
            maxValue,
        });
        if (settingsError) {
            setValidationMessage(settingsError);
            notify.error(settingsError);
            return;
        }

        const payload = {
            name: form.name.trim(),
            unit: form.unit.trim(),
            is_multiplicative: form.is_multiplicative,
            is_additive: form.is_additive,
            input_type: form.input_type,
            precision: form.precision,
            default_value: defaultValue,
            higher_is_better: form.higher_is_better,
            predefined_values: predefined,
            min_value: minValue,
            max_value: maxValue,
            description: form.description.trim() || null,
        };

        try {
            if (editingId) {
                await updateMutation.mutateAsync({ metricId: editingId, ...payload });
                notify.success(`"${payload.name}" updated`);
            } else if (copyingFrom) {
                await createMutation.mutateAsync(payload);
                notify.success(`"${payload.name}" created (copied from "${copyingFrom}")`);
            } else {
                await createMutation.mutateAsync(payload);
                notify.success(`"${payload.name}" created`);
            }
            setCopyingFrom(null);
            setValidationMessage('');
            handleClose();
        } catch (error) {
            const message = `Failed to save metric: ${formatError(error)}`;
            setValidationMessage(message);
            notify.error(message);
        }
    };

    const handleDelete = async () => {
        if (!metricToDelete) return;
        try {
            await deleteMutation.mutateAsync(metricToDelete.id);
            notify.success(`"${metricToDelete.name}" deleted`);
            setMetricToDelete(null);
            if (editingId === metricToDelete.id) handleCancelEdit();
        } catch (error) {
            notify.error(`Failed to delete metric: ${formatError(error)}`);
        }
    };

    if (!isOpen) return null;

    const isSaving = createMutation.isPending || updateMutation.isPending;
    const canSubmit = form.name.trim() && form.unit.trim() && !isSaving;

    return (
        <>
            <Modal isOpen={isOpen} onClose={handleClose} title="Manage Metrics" size="xl" bodyClassName={styles.modalBody}>
                <ModalBody noPadding className={styles.modalBodyInner}>
                    <div className={styles.mobileTabs}>
                        <ViewToggleTabs
                            size="fill"
                            value={mobileTab}
                            onChange={setMobileTab}
                            items={[
                                { value: 'list', label: 'Metrics' },
                                { value: 'editor', label: 'Metric Builder' },
                            ]}
                        />
                    </div>
                    <div className={styles.content}>
                        <div className={`${styles.listSection} ${mobileTab === 'list' ? '' : styles.mobileHidden}`}>
                            <div className={styles.listSectionInner}>
                                <div className={styles.sectionHeading}>Metrics</div>
                                {isLoading ? (
                                    <LoadingState label="Loading metrics…" />
                                ) : fractalMetrics.length === 0 ? (
                                    <div className={styles.emptyState}>No metrics yet. Create one to get started.</div>
                                ) : (
                                    <ul className={styles.metricList}>
                                        {fractalMetrics.map((m) => (
                                            <li
                                                key={m.id}
                                                className={`${styles.metricRow} ${editingId === m.id ? styles.metricRowSelected : ''}`}
                                                onClick={() => handleSelectMetric(m)}
                                            >
                                                <div className={styles.metricTop}>
                                                    <div className={styles.metricNameRow}>
                                                        <span className={styles.metricName}>{m.name}</span>
                                                        <div className={styles.badges}>
                                                            {m.is_multiplicative && <MetricBadge label="×" />}
                                                            {m.is_additive && <MetricBadge label="+" />}
                                                            {m.input_type && m.input_type !== 'number' && m.input_type !== 'integer' && <MetricBadge label={m.input_type} />}
                                                        </div>
                                                    </div>
                                                    <div className={styles.metricActions}>
                                                        <IconButton
                                                            variant="subtle"
                                                            size="sm"
                                                            className={styles.rowActionButton}
                                                            aria-label="Copy"
                                                            title="Copy metric"
                                                            onClick={(e) => { e.stopPropagation(); handleCopy(m); }}
                                                        >
                                                            <CopyIcon size={13} />
                                                        </IconButton>
                                                        <IconButton
                                                            variant="subtle"
                                                            size="sm"
                                                            className={`${styles.rowActionButton} ${styles.deleteActionButton}`}
                                                            aria-label="Delete"
                                                            title="Delete metric"
                                                            onClick={(e) => { e.stopPropagation(); setMetricToDelete(m); }}
                                                        >
                                                            <TrashIcon size={13} />
                                                        </IconButton>
                                                    </div>
                                                </div>
                                                <div className={styles.metricBottom}>
                                                    <span className={styles.metricUnit}>{m.unit}</span>
                                                    {m.activity_count > 0 && (
                                                        <span className={styles.usageCount}>
                                                            {m.activity_count} {m.activity_count === 1 ? 'activity' : 'activities'}
                                                        </span>
                                                    )}
                                                </div>
                                            </li>
                                        ))}
                                    </ul>
                                )}
                            </div>
                        </div>

                        <div className={`${styles.formSection} ${mobileTab === 'editor' ? '' : styles.mobileHidden}`}>
                            <div className={styles.formScrollable}>
                                <div className={styles.sectionHeading}>
                                    {editingId ? 'Edit Metric' : copyingFrom ? <>Create Metric <span className={styles.copySource}>(Copy of {copyingFrom})</span></> : 'Create Metric'}
                                </div>

                                <div className={styles.formRow}>
                                    <Input
                                        label="Name *"
                                        value={form.name}
                                        onChange={(e) => setField('name', e.target.value)}
                                        placeholder="Reps, Weight, Distance..."
                                        fullWidth
                                    />
                                    <Input
                                        label="Unit *"
                                        value={form.unit}
                                        onChange={(e) => setField('unit', e.target.value)}
                                        placeholder="reps, lbs, km..."
                                        fullWidth
                                    />
                                </div>

                                <MetricInputSettingsFields
                                    form={form}
                                    setField={setField}
                                    setInputType={setInputType}
                                />

                                <div className={styles.toggleRow}>
                                    <label className={styles.toggleLabel}>
                                        <Input unstyled
                                            type="checkbox"
                                            checked={form.is_multiplicative}
                                            onChange={(e) => setField('is_multiplicative', e.target.checked)}
                                        />
                                        <span>Multiplicative</span>
                                        <span className={styles.hint}>Can be multiplied with other multiplicative metrics (e.g. Reps × Weight = Volume)</span>
                                    </label>
                                    <label className={styles.toggleLabel}>
                                        <Input unstyled
                                            type="checkbox"
                                            checked={form.is_additive}
                                            onChange={(e) => setField('is_additive', e.target.checked)}
                                        />
                                        <span>Additive</span>
                                        <span className={styles.hint}>Values sum across sets/sessions (e.g. total reps). Uncheck for metrics like 1RM.</span>
                                    </label>
                                </div>

                                <div className={styles.fieldGroup}>
                                    <label className={styles.fieldLabel}>Trend direction</label>
                                    <div className={styles.radioRow}>
                                        {[
                                            { value: null, label: 'Neutral' },
                                            { value: true, label: 'Higher is better' },
                                            { value: false, label: 'Lower is better' },
                                        ].map((opt) => (
                                            <label key={String(opt.value)} className={styles.radioLabel}>
                                                <Input unstyled
                                                    type="radio"
                                                    name="higher_is_better"
                                                    checked={form.higher_is_better === opt.value}
                                                    onChange={() => setField('higher_is_better', opt.value)}
                                                />
                                                {opt.label}
                                            </label>
                                        ))}
                                    </div>
                                </div>

                                <Input
                                    label="Default value"
                                    type="number"
                                    value={form.default_value}
                                    onChange={(e) => setField('default_value', e.target.value)}
                                    placeholder="Pre-fill session input"
                                    fullWidth
                                />

                                <Input
                                    label="Predefined values"
                                    value={form.predefined_values}
                                    onChange={(e) => setField('predefined_values', e.target.value)}
                                    placeholder="5, 8, 10, 12, 15"
                                    fullWidth
                                />
                                <div className={styles.inputHint}>Comma-separated numbers. When set, session inputs only allow these values.</div>

                                <div className={styles.formRow}>
                                    <Input
                                        label="Min value"
                                        type="number"
                                        value={form.min_value}
                                        onChange={(e) => setField('min_value', e.target.value)}
                                        placeholder="Optional"
                                        fullWidth
                                    />
                                    <Input
                                        label="Max value"
                                        type="number"
                                        value={form.max_value}
                                        onChange={(e) => setField('max_value', e.target.value)}
                                        placeholder="Optional"
                                        fullWidth
                                    />
                                </div>

                                <TextArea
                                    label="Description"
                                    value={form.description}
                                    onChange={(e) => setField('description', e.target.value)}
                                    placeholder="Optional notes shown as a tooltip in the activity builder"
                                    fullWidth
                                />
                            </div>

                            <div className={styles.formFooter}>
                                {validationMessage && (
                                    <div className={styles.validationMessage} role="alert">
                                        {validationMessage}
                                    </div>
                                )}
                                {editingId ? (
                                    <Button variant="secondary" onClick={handleCancelEdit}>
                                        Cancel Edit
                                    </Button>
                                ) : copyingFrom ? (
                                    <Button variant="secondary" onClick={handleCancelEdit}>
                                        Cancel Copy
                                    </Button>
                                ) : null}
                                <Button variant="secondary" onClick={handleClose}>
                                    Close
                                </Button>
                                <Button variant="success" onClick={handleSubmit} disabled={!canSubmit}>
                                    {editingId ? 'Save Changes' : 'Create Metric'}
                                </Button>
                            </div>
                        </div>
                    </div>
                </ModalBody>
            </Modal>

            <DeleteConfirmModal
                isOpen={Boolean(metricToDelete)}
                onClose={() => setMetricToDelete(null)}
                onConfirm={handleDelete}
                title="Delete Metric"
                message={
                    metricToDelete?.activity_count > 0
                        ? `"${metricToDelete?.name}" is used by ${metricToDelete?.activity_count} ${metricToDelete?.activity_count === 1 ? 'activity' : 'activities'}. Deleting it will remove it from those activities. This cannot be undone.`
                        : `Are you sure you want to delete "${metricToDelete?.name}"?`
                }
                confirmText="Delete Metric"
            />
        </>
    );
}

ManageMetricsModal.propTypes = {
    isOpen: PropTypes.bool.isRequired,
    onClose: PropTypes.func.isRequired,
    rootId: PropTypes.string.isRequired,
};

export default ManageMetricsModal;
