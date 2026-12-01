import React, { forwardRef, useId } from 'react';
import styles from './Input.module.css';

/**
 * Standardized Input Component
 */
const Input = forwardRef(({
    label,
    error,
    fullWidth = false,
    size = 'md',
    bare = false,
    unstyled = false,
    className = '',
    inputClassName = '',
    id,
    type = 'text',
    ...props
}, ref) => {
    const generatedId = useId();
    const inputId = id || props.name || generatedId;
    const errorId = error ? `${inputId}-error` : undefined;

    if (unstyled && !label && !error) {
        return (
            <input
                ref={ref}
                id={inputId}
                type={type}
                className={className || inputClassName}
                aria-invalid={false}
                {...props}
            />
        );
    }

    return (
        <div className={`${styles.container} ${fullWidth ? styles.fullWidth : ''} ${bare ? styles.bare : ''} ${className}`.trim()}>
            {label && (
                <label htmlFor={inputId} className={styles.label}>
                    {label}
                </label>
            )}
            <input
                ref={ref}
                id={inputId}
                type={type}
                className={`${styles.input} ${size === 'sm' ? styles.inputSm : ''} ${error ? styles.hasError : ''} ${inputClassName}`.trim()}
                aria-invalid={!!error}
                aria-describedby={errorId}
                {...props}
            />
            {error && <span id={errorId} role="alert" className={styles.errorMessage}>{error}</span>}
        </div>
    );
});

Input.displayName = 'Input';

export default Input;
