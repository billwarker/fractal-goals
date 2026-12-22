import React from 'react';
import { createPortal } from 'react-dom';

import Button from '../atoms/Button';
import Input from '../atoms/Input';
import ModalBackdrop from '../atoms/ModalBackdrop';
import Select from '../atoms/Select';
import styles from './ActivityAssociator.module.css';

const InlineGroupCreator = ({
    eligibleParentGroups,
    groupBreadcrumb,
    isCreatingGroup,
    newGroupName,
    newGroupParentId,
    onCancel,
    onCreate,
    onGroupNameChange,
    onParentChange,
}) => {
    const modalContent = (
        <ModalBackdrop className={styles.groupCreatorModalOverlay} onClose={onCancel}>
            <div className={styles.groupCreatorModalContent} onClick={(event) => event.stopPropagation()}>
                <h5 className={styles.groupCreatorTitle}>New Activity Group</h5>
                <div className={styles.groupCreatorFields}>
                    <Input
                        unstyled
                        type="text"
                        value={newGroupName}
                        onChange={(event) => onGroupNameChange(event.target.value)}
                        placeholder="Group name..."
                        aria-label="Group name"
                        className={styles.groupCreatorInput}
                        autoFocus
                        onKeyDown={(event) => {
                            if (event.key === 'Enter') onCreate();
                            if (event.key === 'Escape') {
                                    // Handled here, so the form around it stays open.
                                    event.preventDefault();
                                    onCancel();
                                }
                        }}
                    />
                    <Select
                        unstyled
                        value={newGroupParentId}
                        onChange={(event) => onParentChange(event.target.value)}
                        aria-label="Parent group"
                        className={styles.groupCreatorSelect}
                    >
                        <option value="">(Root level)</option>
                        {eligibleParentGroups.map((group) => (
                            <option key={group.id} value={group.id}>
                                {groupBreadcrumb(group.id)}
                            </option>
                        ))}
                    </Select>
                </div>
                <div className={styles.groupCreatorActions}>
                    <Button
                        unstyled
                        onClick={onCreate}
                        disabled={isCreatingGroup || !newGroupName.trim()}
                        className={styles.groupCreatorSaveBtn}
                    >
                        {isCreatingGroup ? 'Creating...' : 'Create Group'}
                    </Button>
                    <Button unstyled onClick={onCancel} className={styles.groupCreatorCancelBtn}>
                        Cancel
                    </Button>
                </div>
            </div>
        </ModalBackdrop>
    );

    return createPortal(modalContent, document.body);
};

export default InlineGroupCreator;
