import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';

import useAnchoredPortalPosition from '../../hooks/useAnchoredPortalPosition';
import useIsMobile from '../../hooks/useIsMobile';
import { isTextEditingElement } from '../../hooks/useModalBackdropDismiss';
import { applyRelativeTimeAdjustment } from '../../utils/dateUtils';
import { TIME_ADJUSTMENT_HINT } from '../../utils/timeExpressions';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import styles from './SessionActivityItem.module.css';

/**
 * A ± button beside a start or stop time that opens a small field for "+10m", "-1h30m", "now" or
 * "now - 30m". `align: 'end'` opens the field toward the left, for a time at a row's right edge.
 * SessionTimerRow's times open the same panel through `toggle`; `renderPanel` puts `exactField` above it.
 */
export default function useRelativeTimeAdjustment({ timezone, validate, onApply, align = 'start' }) {
    const isMobile = useIsMobile();
    const [activeTarget, setActiveTarget] = useState(null);
    const [drafts, setDrafts] = useState({ start: '', stop: '' });
    const [errors, setErrors] = useState({ start: '', stop: '' });
    const [applyingTarget, setApplyingTarget] = useState(null);
    const anchorRefs = useRef({ start: null, stop: null });
    const activeAnchorRef = useRef(null);
    const panelRef = useRef(null);

    useAnchoredPortalPosition({
        open: Boolean(activeTarget),
        anchorRef: activeAnchorRef,
        overlayRef: panelRef,
        align: align === 'end' ? 'right' : 'left',
        gap: 5,
        margin: 8,
        // As .timeAdjustmentPanel: a phone fits a full date and time at its 16px input size.
        maxWidth: isMobile ? 264 : 176,
        estimatedHeight: isMobile ? 122 : 59,
    });

    useEffect(() => {
        if (!activeTarget) return undefined;

        const handlePointerDown = (event) => {
            if (panelRef.current?.contains(event.target) || activeAnchorRef.current?.contains(event.target)) return;
            const activeElement = event.target?.ownerDocument?.activeElement;
            if (
                activeElement
                && panelRef.current?.contains(activeElement)
                && isTextEditingElement(activeElement)
            ) {
                activeElement.blur();
                return;
            }
            setActiveTarget(null);
        };

        document.addEventListener('pointerdown', handlePointerDown);
        return () => document.removeEventListener('pointerdown', handlePointerDown);
    }, [activeTarget]);

    const toggle = (event, target) => {
        event.stopPropagation();
        // Leaving the panel saves a time being typed in it.
        if (panelRef.current?.contains(document.activeElement)) document.activeElement.blur();
        activeAnchorRef.current = event.currentTarget || anchorRefs.current[target] || null;
        setActiveTarget((current) => (current === target ? null : target));
        setErrors((current) => ({ ...current, [target]: '' }));
    };

    const apply = async (event, target, currentValue) => {
        event.stopPropagation();
        try {
            const isoValue = applyRelativeTimeAdjustment(currentValue, drafts[target], timezone);
            const rangeError = validate?.(target, isoValue) || '';
            if (rangeError) {
                setErrors((current) => ({ ...current, [target]: rangeError }));
                return;
            }
            setApplyingTarget(target);
            const saved = await onApply(target, isoValue);
            if (saved?.error) throw saved.error;
            if (saved === false) throw new Error('Unable to save time adjustment');
            setActiveTarget(null);
            setDrafts((current) => ({ ...current, [target]: '' }));
            setErrors((current) => ({ ...current, [target]: '' }));
        } catch (error) {
            setErrors((current) => ({
                ...current,
                [target]: error?.response?.data?.error
                    || error?.message
                    || (typeof error === 'string' ? error : '')
                    || TIME_ADJUSTMENT_HINT,
            }));
        } finally {
            setApplyingTarget(null);
        }
    };

    const renderToggle = (target) => (
        <Button
            unstyled
            type="button"
            className={styles.timeAdjustmentToggle}
            onPointerDown={(event) => event.stopPropagation()}
            onClick={(event) => toggle(event, target)}
            aria-expanded={activeTarget === target}
            aria-label={`Adjust ${target} time`}
            title={`Adjust ${target} time`}
        >
            ±
        </Button>
    );

    const renderPanel = (target, currentValue, exactField = null) => {
        if (activeTarget !== target) return null;
        const panel = (
            <div
                ref={panelRef}
                data-parity-surface="dropdown"
                className={`${styles.timeAdjustmentPanel} ${styles.timeAdjustmentPanelPortal} ${align === 'end' ? styles.timeAdjustmentPanelEnd : ''}`}
                onPointerDown={(event) => event.stopPropagation()}
                onClick={(event) => event.stopPropagation()}
            >
                {exactField}
                <div className={styles.timeAdjustmentControls}>
                    <Input
                        unstyled
                        type="text"
                        inputMode="text"
                        aria-label={`Relative ${target} adjustment`}
                        placeholder="+10m or now"
                        value={drafts[target]}
                        onChange={(event) => {
                            setDrafts((current) => ({ ...current, [target]: event.target.value }));
                            setErrors((current) => ({ ...current, [target]: '' }));
                        }}
                        onKeyDown={(event) => {
                            if (event.key === 'Enter') void apply(event, target, currentValue);
                            if (event.key === 'Escape') {
                                event.stopPropagation();
                                setActiveTarget(null);
                            }
                        }}
                        className={`${styles.timeAdjustmentInput} ${errors[target] ? styles.timerInputError : ''}`}
                    />
                    <Button
                        size="sm"
                        variant="secondary"
                        className={styles.timeAdjustmentApplyButton}
                        onClick={(event) => { void apply(event, target, currentValue); }}
                        disabled={applyingTarget === target}
                    >
                        {applyingTarget === target ? 'Applying…' : 'Apply'}
                    </Button>
                </div>
                {errors[target] && (
                    <div className={styles.timeAdjustmentValidation}>{errors[target]}</div>
                )}
            </div>
        );
        return typeof document !== 'undefined' ? createPortal(panel, document.body) : panel;
    };

    return { activeTarget, toggle, close: () => setActiveTarget(null), renderToggle, renderPanel };
}
