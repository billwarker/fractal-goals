import React, { forwardRef, useId } from 'react';
import styles from './Input.module.css';

/**
 * Standardized TextArea Component
 * Reuses Input styles for consistency
 */
const TextArea = forwardRef(({
    label,
    error,
    fullWidth = false,
    className = '',
    id,
    rows = 4,
    ...props
}, ref) => {
    const generatedId = useId();
    const inputId = id || props.name || generatedId;
    const errorId = error ? `${inputId}-error` : undefined;

    return (
        <div className={`${styles.container} ${fullWidth ? styles.fullWidth : ''} ${className}`}>
            {label && (
                <label htmlFor={inputId} className={styles.label}>
                    {label}
                </label>
            )}
            <textarea
                ref={ref}
                id={inputId}
                rows={rows}
                className={`${styles.input} ${styles.textarea} ${error ? styles.hasError : ''}`}
                aria-invalid={!!error}
                aria-describedby={errorId}
                {...props}
            />
            {error && <span id={errorId} role="alert" className={styles.errorMessage}>{error}</span>}
        </div>
    );
});

TextArea.displayName = 'TextArea';

export default TextArea;
