import React from 'react';
import styles from './SidePaneHeaderButton.module.css';
import Button from '../atoms/Button';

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
