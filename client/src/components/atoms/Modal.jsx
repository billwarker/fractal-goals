import React, { useEffect, useId, useRef } from 'react';
import { createPortal } from 'react-dom';
import styles from './Modal.module.css';
import Card from './Card';
import CloseButton from './CloseButton';
import { Heading } from './Typography';
import ModalBackdrop from './ModalBackdrop';
import SheetHandle from '../layout/SheetHandle';
import useIsMobile from '../../hooks/useIsMobile';

const openModalLevels = new Map();

const MODAL_LAYER_DEFINITIONS = {
    default: { baseZIndex: 'var(--z-modal)', priority: 0 },
    top: { baseZIndex: 'var(--z-modal-top)', priority: 10000 },
};

/**
 * Standardized Modal Component
 */
const Modal = ({
    isOpen,
    onClose,
    title,
    children,
    size = 'md', // sm, md, lg, xl
    sheetHandle, // A bottom sheet's drag bar above the header (defaults on for mobile sheets)
    // On phones: 'card' (default) keeps the centred modal; 'sheet' docks to the bottom with a
    // drag handle and 'fullscreen' fills the screen, for callers that opt in.
    mobilePresentation = 'card',
    className = '',
    overlayClassName = '',
    bodyClassName = '',
    showCloseButton = true,
    closeOnEsc = true,
    closeOnBackdrop = true,
    stackLevel = 0,
    layer = 'default',
    portalContainer = null,
}) => {
    const dialogRef = useRef(null);
    const isMobile = useIsMobile();
    const modalId = useId();
    const titleId = `${modalId}-title`;
    const onCloseRef = useRef(onClose);
    const closeOnEscRef = useRef(closeOnEsc);
    const layerDefinition = MODAL_LAYER_DEFINITIONS[layer] || MODAL_LAYER_DEFINITIONS.default;
    const effectiveStackLevel = layerDefinition.priority + stackLevel;
    const overlayStyle = layer !== 'default' || stackLevel > 0
        ? { zIndex: `calc(${layerDefinition.baseZIndex} + ${stackLevel})` }
        : undefined;
    useEffect(() => {
        onCloseRef.current = onClose;
        closeOnEscRef.current = closeOnEsc;
    }, [closeOnEsc, onClose]);

    useEffect(() => {
        const previousFocus = document.activeElement;
        const handleKeyDown = (e) => {
            let topModalId = null;
            let topStackLevel = -Infinity;
            openModalLevels.forEach((level, id) => {
                if (level >= topStackLevel) {
                    topModalId = id;
                    topStackLevel = level;
                }
            });
            if (modalId !== topModalId) return;

            if (e.key === 'Escape' && closeOnEscRef.current) onCloseRef.current();
            if (e.key !== 'Tab' || !dialogRef.current) return;
            const focusable = [...dialogRef.current.querySelectorAll('button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])')];
            if (focusable.length === 0) {
                e.preventDefault();
                dialogRef.current.focus();
                return;
            }
            const first = focusable[0];
            const last = focusable[focusable.length - 1];
            if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
            if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
        };

        if (isOpen) {
            openModalLevels.set(modalId, effectiveStackLevel);
            document.addEventListener('keydown', handleKeyDown);
            const previousOverflow = document.body.style.overflow;
            document.body.style.overflow = 'hidden';
            const focusFrame = window.requestAnimationFrame(() => {
                const firstFocusable = dialogRef.current?.querySelector('button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])');
                (firstFocusable || dialogRef.current)?.focus();
            });

            return () => {
                window.cancelAnimationFrame(focusFrame);
                openModalLevels.delete(modalId);
                document.removeEventListener('keydown', handleKeyDown);
                document.body.style.overflow = previousOverflow;
                previousFocus?.focus?.();
            };
        }

        return () => {
            document.removeEventListener('keydown', handleKeyDown);
        };
    }, [effectiveStackLevel, isOpen, modalId]);

    if (!isOpen) return null;

    const presentation = isMobile ? mobilePresentation : 'card';
    const showSheetHandle = sheetHandle ?? presentation === 'sheet';
    const presentationClass = {
        sheet: `${styles.sheet} mobile-sheet-enter`,
        fullscreen: styles.fullscreen,
    }[presentation] || '';

    const modalContent = (
        <ModalBackdrop
            className={`${styles.overlay} ${presentation !== 'card' ? styles[`${presentation}Overlay`] : ''} ${overlayClassName}`}
            style={overlayStyle}
            closeOnBackdrop={closeOnBackdrop}
            onClose={onClose}
            aria-modal="true"
            role="dialog"
            aria-labelledby={title ? titleId : undefined}
        >
            <div
                ref={dialogRef}
                tabIndex={-1}
                data-parity-surface="modal"
                className={`${styles.container} ${styles[size]} ${presentationClass} ${className}`}
                onClick={e => e.stopPropagation()}
            >
                <Card className={styles.content} padding="none">
                    {showSheetHandle ? <SheetHandle onDismiss={onClose} /> : null}
                    <div className={styles.header}>
                        {title && (
                            <Heading id={titleId} level={3} className={styles.title}>
                                {title}
                            </Heading>
                        )}
                        {showCloseButton && (
                            <CloseButton onClick={onClose} />
                        )}
                    </div>

                    <div className={`${styles.body} ${bodyClassName}`.trim()}>
                        {children}
                    </div>
                </Card>
            </div>
        </ModalBackdrop>
    );

    // Use portal if document.body exists, else render inline (SSR safety)
    if (typeof document !== 'undefined') {
        return createPortal(modalContent, portalContainer || document.body);
    }
    return modalContent;
};

export default Modal;
