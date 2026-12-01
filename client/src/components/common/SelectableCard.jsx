import React from 'react';

import styles from './SelectableCard.module.css';
import Button from '../atoms/Button';

function SelectableCard({
    children,
    isSelected = false,
    onClick,
    className = '',
    centered = false,
}) {
    return (
        <Button unstyled
            type="button"
            onClick={onClick}
            className={[
                styles.card,
                isSelected ? styles.selected : '',
                centered ? styles.centered : '',
                className,
            ].filter(Boolean).join(' ')}
        >
            {children}
        </Button>
    );
}

export default SelectableCard;
