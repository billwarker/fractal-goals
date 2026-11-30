import React from 'react';

import ModalBackdrop from '../atoms/ModalBackdrop';
import BodyPortal from './BodyPortal';
import SheetHandle from './SheetHandle';
import styles from './ResponsiveSidePane.module.css';

/**
 * A page's right-hand side pane: inline on desktop, and on mobile a bottom sheet
 * portalled to the body with a dismissing backdrop. The sheet and backdrop styles
 * are this component's own; `panelClassName` styles the desktop pane (and the
 * sheet's contents), `backdropClassName` only adjusts the backdrop. The sheet
 * entrance classes only animate inside the mobile media query.
 */
export default function ResponsiveSidePane({
    open,
    isMobile,
    onClose,
    panelClassName,
    backdropClassName = '',
    constrainToVisualViewport = true,
    children,
}) {
    if (!open) return null;
    if (!isMobile) return <div className={`${panelClassName} mobile-sheet-enter`}>{children}</div>;
    return (
        <BodyPortal>
            <ModalBackdrop
                className={`${styles.backdrop} ${backdropClassName} mobile-sheet-backdrop-enter`}
                constrainToVisualViewport={constrainToVisualViewport}
                onClose={onClose}
                aria-hidden="true"
            />
            <div className={`${panelClassName} ${styles.sheet} mobile-sheet-enter`} data-parity-surface="sheet">
                <SheetHandle onDismiss={onClose} />
                {children}
            </div>
        </BodyPortal>
    );
}
