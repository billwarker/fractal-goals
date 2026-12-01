import React, { useState } from 'react';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import { Text } from '../atoms/Typography';
import { AlertTriangleIcon } from '../atoms/AppIcons';
import styles from './DeleteConfirmModal.module.css';

const DeleteConfirmModal = ({
    isOpen,
    onClose,
    onConfirm,
    title,
    message,
    requireMatchingText,
    confirmText = 'Delete',
    overlayClassName = '',
    modalLayer = 'default',
    stackLevel = 0,
}) => {
    const [matchingText, setMatchingText] = useState('');
    const handleClose = () => {
        setMatchingText('');
        onClose();
    };
    const handleConfirm = () => {
        setMatchingText('');
        onConfirm();
    };

    const isConfirmDisabled = requireMatchingText && matchingText !== requireMatchingText;

    return (
        <Modal
            isOpen={isOpen}
            onClose={handleClose}
            title={title || "Confirm Delete"}
            size="sm"
            showCloseButton={true}
            overlayClassName={overlayClassName}
            layer={modalLayer}
            stackLevel={stackLevel}
        >
            <ModalBody>
                <div className={styles.inlineBlock3}>
                    <Text className={`mb-4 ${styles.inlineBlock4}`}>
                        {message ? message : "Are you sure you want to delete this item?"}
                    </Text>

                    {requireMatchingText && (
                        <div className={styles.inlineBlock1}>
                            <Text size="xs" weight="bold" className={styles.inlineBlock2}>
                                Type "{requireMatchingText}" to confirm
                            </Text>
                            <Input
                                type="text"
                                value={matchingText}
                                onChange={(e) => setMatchingText(e.target.value)}
                                placeholder={`Type "${requireMatchingText}"`}
                                aria-label={`Type "${requireMatchingText}" to confirm`}
                                autoFocus
                            />
                        </div>
                    )}

                    <div className={styles.inlineBlock5}>
                        <AlertTriangleIcon size={14} />
                        <span>This action cannot be undone.</span>
                    </div>
                </div>
            </ModalBody>

            <ModalFooter>
                <Button variant="secondary" onClick={handleClose}>
                    Cancel
                </Button>
                <Button variant="danger" onClick={handleConfirm} disabled={isConfirmDisabled}>
                    {confirmText}
                </Button>
            </ModalFooter>
        </Modal>
    );
};

export default DeleteConfirmModal;
