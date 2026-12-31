import React, { useState } from 'react';

import Button from '../atoms/Button';
import { Text } from '../atoms/Typography';
import LoadingState from '../common/LoadingState';
import IncludePlanCheckbox from './IncludePlanCheckbox';
import styles from './SessionOptionsModal.module.css';

/**
 * Overwrite the session's template with this session's activities. There is no undo, so it names the
 * template and says what is replaced first. `template` is the live record, or null until it loads.
 */
function SessionTemplateUpdateForm({ template, isLoading, isSaving, onUpdate, onCancel }) {
    const [includePlan, setIncludePlan] = useState(true);

    if (!template) {
        return (
            <div className={styles.inlineForm}>
                {isLoading ? <LoadingState /> : (
                    <Text as="p" size="sm" className={styles.optionDescription}>
                        The template couldn’t be loaded. Check your connection and try again.
                    </Text>
                )}
            </div>
        );
    }

    return (
        <div className={styles.inlineForm} role="group" aria-label="Confirm template update">
            <IncludePlanCheckbox checked={includePlan} onChange={setIncludePlan} disabled={isSaving} />
            <Text as="p" size="sm" className={styles.optionDescription}>
                Replace the sections and activities in “{template.name}”? {includePlan
                    ? 'Its planned values are replaced too.'
                    : 'Activities already in it keep their planned values.'} This can’t be undone.
            </Text>
            {template.is_used_in_active_program && (
                <Text as="p" size="sm" className={styles.optionDescription}>
                    An active program uses this template. Days you’ve already planned stay as they are until you pull the changes.
                </Text>
            )}
            <div className={styles.inlineActions}>
                <Button variant="ghost" onClick={onCancel} disabled={isSaving}>Cancel</Button>
                <Button variant="danger" onClick={() => onUpdate(template, includePlan)} isLoading={isSaving}>
                    Replace Template
                </Button>
            </div>
        </div>
    );
}

export default SessionTemplateUpdateForm;
