import React, { useEffect, useRef } from 'react';
import { createPortal } from 'react-dom';

import useAnchoredPortalPosition from '../../hooks/useAnchoredPortalPosition';
import styles from './DropdownMenu.module.css';

const FIT_WIDTH = 280;
// Every kind of choice (plain, checkbox, radio), without the ones that can't be chosen.
const CHOICES = 'button:not(:disabled):not([aria-disabled="true"])';
const KEYS = ['ArrowDown', 'ArrowUp', 'Home', 'End'];

/**
 * The one menu. It draws over the page rather than inside its parent, so no pane, card or modal can clip it, and it
 * stays on the screen: under its trigger, or above it when there's no room. It takes focus when it opens and closes on
 * a press outside, Escape or Tab.
 *
 * Anchor it with `anchorRef` (the trigger; `align` picks the edge it lines up with) or `anchorPoint` ({ x, y }, as for
 * a context menu). It fits its content between `minWidth` and 280px unless `width` is given. `unstyled` leaves the
 * panel's look to `className`. The caller closes it when an item is chosen.
 */
export default function DropdownMenu({
    open,
    onClose,
    anchorRef = null,
    anchorPoint = null,
    align = 'right',
    width = null,
    minWidth = 168,
    maxHeight = Infinity,
    gap = 6,
    margin = 8,
    unstyled = false,
    portalTarget = null,
    className = '',
    children,
    ...props
}) {
    const menuRef = useRef(null);
    const atPoint = Boolean(anchorPoint);

    useAnchoredPortalPosition({
        open, anchorRef, anchorPoint, overlayRef: menuRef, align, gap, margin,
        maxWidth: width ?? FIT_WIDTH, fitContent: width === null, minWidth, maxHeight,
    });

    useEffect(() => {
        if (!open) return;
        // A menu opened by pointing at a spot highlights nothing until an arrow key is pressed.
        const target = atPoint ? menuRef.current : menuRef.current?.querySelector(CHOICES);
        (target || menuRef.current)?.focus({ preventScroll: true });
    }, [atPoint, open]);

    useEffect(() => {
        if (!open) return undefined;
        const trigger = () => anchorRef?.current;
        const onPointerDown = (event) => {
            if (!menuRef.current?.contains(event.target) && !trigger()?.contains(event.target)) onClose();
        };
        const onKeyDown = (event) => {
            if (event.key === 'Escape') {
                // Only the menu closes, not the modal under it.
                event.preventDefault();
                event.stopPropagation();
                onClose();
                trigger()?.focus();
            } else if (event.key === 'Tab') {
                // Focus moves on from the trigger, not from the end of the page.
                trigger()?.focus();
                onClose();
            } else if (KEYS.includes(event.key)) {
                const items = Array.from(menuRef.current?.querySelectorAll(CHOICES) || []);
                event.preventDefault();
                event.stopPropagation();
                if (!items.length) return;
                const index = items.indexOf(document.activeElement);
                const next = {
                    ArrowDown: (index + 1) % items.length, ArrowUp: Math.max(index, 0) - 1, Home: 0, End: -1,
                }[event.key];
                items.at(next).focus();
            }
        };
        // Nothing moves a spot along with the page, so scrolling closes a menu opened at one.
        const onScroll = (event) => {
            if (atPoint && !menuRef.current?.contains(event.target)) onClose();
        };
        document.addEventListener('pointerdown', onPointerDown, true);
        document.addEventListener('keydown', onKeyDown, true);
        window.addEventListener('scroll', onScroll, true);
        return () => {
            document.removeEventListener('pointerdown', onPointerDown, true);
            document.removeEventListener('keydown', onKeyDown, true);
            window.removeEventListener('scroll', onScroll, true);
        };
    }, [anchorRef, atPoint, onClose, open]);

    if (!open) return null;

    // React sends a portal's events on to its parent, where a click would also open the card under the menu.
    const keepInside = (event) => event.stopPropagation();
    return createPortal(
        <div
            ref={menuRef}
            className={`${styles.layer} ${unstyled ? '' : styles.menu} ${className}`.trim()}
            role="menu"
            tabIndex={-1}
            data-parity-surface="dropdown"
            onClick={keepInside}
            onContextMenu={keepInside}
            onPointerDown={keepInside}
            {...props}
        >
            {children}
        </div>,
        portalTarget || document.body,
    );
}

export function DropdownMenuItem({
    children,
    className = '',
    danger = false,
    disabled = false,
    type = 'button',
    ...props
}) {
    return (
        <button
            type={type}
            role="menuitem"
            className={`${styles.item} ${danger ? styles.danger : ''} ${className}`.trim()}
            disabled={disabled}
            {...props}
        >
            {children}
        </button>
    );
}
