import React from 'react';
import Button from '../atoms/Button';
import styles from './SidePaneHeaderButton.module.css';

function SidePaneHeaderButton({
    children,
    variant = 'secondary',
    className = '',
    type = 'button',
    ...props
}) {
    const variantClass = variant === 'reset' ? styles.reset : styles.secondary;

    return (
        <Button unstyled
            type={type}
            className={`${styles.button} ${variantClass} ${className}`.trim()}
            {...props}
        >
            {children}
        </Button>
    );
}

export default SidePaneHeaderButton;
