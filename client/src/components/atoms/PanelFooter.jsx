import React from 'react';
import styles from './PanelFooter.module.css';

/**
 * Reusable footer atom for panels, pickers, and modal sections.
 * Sits as a non-shrinking flex footer with a crisp top border and opaque surface.
 */
function PanelFooter({
    children,
    variant = 'elevated',
    className = '',
    ...props
}) {
    const variantClass = variant === 'subtle' ? styles.subtle : styles.elevated;
    return (
        <div
            className={`${styles.footer} ${variantClass} ${className}`.trim()}
            {...props}
        >
            {children}
        </div>
    );
}

export default PanelFooter;
