import React from 'react';
import styles from './HeaderButton.module.css';
import Button from '../atoms/Button';

function HeaderButton({
    children,
    variant = 'secondary',
    className = '',
    type = 'button',
    ...props
}) {
    const variantClass = {
        primary: styles.primary,
        secondary: styles.secondary,
        tertiary: styles.tertiary,
        danger: styles.danger,
    }[variant] ?? styles.secondary;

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

export default HeaderButton;
