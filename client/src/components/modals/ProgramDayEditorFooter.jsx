import React from 'react';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import Tooltip from '../atoms/Tooltip';
import TrashIcon from '../atoms/TrashIcon';
import styles from './ProgramDayModal.module.css';

export default function ProgramDayEditorFooter({ isEdit, onDelete, onClose, onSave, blockedReason, serverError }) {
    return (
        <ModalFooter className={styles.footer}>
            {isEdit ? (
                <Tooltip label="Delete day" portal>
                    <Button
                        type="button"
                        variant="ghost"
                        size="sm"
                        className={styles.deleteIconBtn}
                        onClick={onDelete}
                        aria-label="Delete day"
                    >
                        <TrashIcon size={16} />
                    </Button>
                </Tooltip>
            ) : null}
            <div className={styles.rightActions}>
                {blockedReason ? (
                    <span id="program-day-save-blocked" className={styles.saveBlockedReason}>{blockedReason}</span>
                ) : serverError ? (
                    <span className={styles.saveBlockedReason} role="alert">{serverError}</span>
                ) : null}
                <Button variant="secondary" onClick={onClose}>Cancel</Button>
                <Button variant="primary" onClick={onSave} disabled={Boolean(blockedReason)}
                    aria-describedby={blockedReason ? 'program-day-save-blocked' : undefined}>
                    {isEdit ? 'Save Changes' : 'Create Day'}
                </Button>
            </div>
        </ModalFooter>
    );
}
