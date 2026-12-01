import React from 'react';

import CloseIcon from '../atoms/CloseIcon';
import styles from './CardCornerActionButton.module.css';
import Button from '../atoms/Button';

function CardCornerActionButton({
    label,
    title,
    onClick,
    className = '',
    children = <CloseIcon size={14} />,
}) {
    return (
        <Button unstyled
            type="button"
            className={`${styles.button} ${className}`.trim()}
            onClick={onClick}
            aria-label={label}
            title={title || label}
        >
            <span className={styles.icon}>{children}</span>
        </Button>
    );
}

export default CardCornerActionButton;
