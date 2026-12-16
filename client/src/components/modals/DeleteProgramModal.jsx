import React, { useState } from 'react';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import { Text } from '../atoms/Typography';
import { AlertTriangleIcon } from '../atoms/AppIcons';
import { useOwnedNoteCount } from '../../hooks/useOwnedNoteCount';
import { notesPhrase } from '../../utils/noteTypes';
import styles from './DeleteProgramModal.module.css';

const DeleteProgramModal = ({ isOpen, onClose, onConfirm, programName, sessionCount, rootId, programId, requireMatchingText }) => {
    // Its program and date notes go with it (services/note_ownership.py).
    const noteCount = useOwnedNoteCount(rootId, { program_id: programId }, { enabled: Boolean(isOpen && programId) }) || 0;
    const [confirmText, setConfirmText] = useState('');
    const handleClose = () => {
        setConfirmText('');
        onClose();
    };
    const handleConfirm = () => {
        setConfirmText('');
        onConfirm();
    };

    if (!isOpen) return null;

    const isConfirmDisabled = requireMatchingText && confirmText !== requireMatchingText;

    return (
        <Modal
            isOpen={isOpen}
            onClose={handleClose}
            title="Delete Program"
            size="sm"
        >
            <ModalBody>
                <div className={styles.content}>
                    <p className={styles.text}>
                        Are you sure you want to delete <strong>"{programName}"</strong>?
                    </p>
                    {noteCount > 0 ? (
                        <p className={styles.text}>
                            Its <strong>{notesPhrase(noteCount)}</strong>, on the program and its dates, will be deleted too.
                        </p>
                    ) : null}

                    {sessionCount > 0 && (
                        <div className={styles.warningBox}>
                            <AlertTriangleIcon size={18} className={styles.warningIcon} />
                            <div>
                                <div className={styles.warningTitle}>Warning</div>
                                <div className={styles.warningText}>
                                    <strong>{sessionCount}</strong> session{sessionCount !== 1 ? 's' : ''} will lose their association to this program.
                                </div>
                            </div>
                        </div>
                    )}

                    {requireMatchingText && (
                        <div className={styles.confirmationArea}>
                            <p className={styles.confirmationPrompt}>
                                Type <strong>{requireMatchingText}</strong> below to confirm.
                            </p>
                            <Input
                                value={confirmText}
                                onChange={(e) => setConfirmText(e.target.value)}
                                placeholder={`Type "${requireMatchingText}"`}
                                aria-label={`Type "${requireMatchingText}" to confirm`}
                                autoFocus
                                fullWidth
                            />
                        </div>
                    )}
                </div>
            </ModalBody>

            <ModalFooter>
                <Button variant="secondary" onClick={handleClose}>
                    Cancel
                </Button>
                <Button
                    variant="danger"
                    onClick={handleConfirm}
                    disabled={isConfirmDisabled}
                >
                    Delete Program
                </Button>
            </ModalFooter>
        </Modal>
    );
};

export default DeleteProgramModal;
