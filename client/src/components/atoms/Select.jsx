import React, { forwardRef, useId } from 'react';
import styles from './Input.module.css';

/**
 * Standardized Select Component
 * Reuses Input styles for consistency
 */
const Select = forwardRef(({
    label,
    error,
    fullWidth = false,
    size = 'md',
    bare = false,
    unstyled = false,
    className = '',
    selectClassName = '',
    id,
    children,
    ...props
}, ref) => {
    const generatedId = useId();
    const selectId = id || props.name || generatedId;
    const errorId = error ? `${selectId}-error` : undefined;

    if (unstyled && !label && !error) {
        return (
            <select
                ref={ref}
                id={selectId}
                className={className || selectClassName}
                aria-invalid={false}
                {...props}
            >
                {children}
            </select>
        );
    }

    return (
        <div className={`${styles.container} ${fullWidth ? styles.fullWidth : ''} ${bare ? styles.bare : ''} ${className}`.trim()}>
            {label && (
                <label htmlFor={selectId} className={styles.label}>
                    {label}
                </label>
            )}
            <select
                ref={ref}
                id={selectId}
                className={`${styles.input} ${size === 'sm' ? styles.inputSm : ''} ${error ? styles.hasError : ''} ${selectClassName}`.trim()}
                aria-invalid={!!error}
                aria-describedby={errorId}
                {...props}
            >
                {children}
            </select>
            {error && <span id={errorId} role="alert" className={styles.errorMessage}>{error}</span>}
        </div>
    );
});

Select.displayName = 'Select';

export default Select;
