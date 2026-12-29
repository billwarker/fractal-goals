import React from 'react';

import Checkbox from '../atoms/Checkbox';
import { Text } from '../atoms/Typography';
import styles from './SessionOptionsModal.module.css';

/** Whether a template saved from a session also holds what the session recorded. */
function IncludePlanCheckbox({ checked, onChange, disabled = false }) {
    return (
        <div className={styles.includePlan}>
            <Checkbox
                label="Include the plan"
                checked={checked}
                onChange={(event) => onChange(event.target.checked)}
                disabled={disabled}
            />
            <Text as="p" size="sm" className={styles.optionDescription}>
                Sets, rounds, durations, logged values and tags
            </Text>
        </div>
    );
}

export default IncludePlanCheckbox;
