import React, { useEffect, useState } from 'react';

import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import { Heading, Text } from '../atoms/Typography';
import SessionTemplateNameBadge from '../common/SessionTemplateNameBadge';
import IncludePlanCheckbox from './IncludePlanCheckbox';
import SessionTemplateUpdateForm from './SessionTemplateUpdateForm';
import styles from './SessionOptionsModal.module.css';

function SessionOptionsModal({
    isOpen,
    onClose,
    sessionName,
    onCreateTemplate,
    onUpdateTemplate,
    templates = [],
    templatesLoading = false,
    templatesError = null,
    sessionTemplateId = null,
    sessionTemplate = null,
    onDuplicateSession,
    canDuplicateSession = false,
    onPauseResume,
    onDelete,
    isPaused = false,
    isCompleted = false,
    isSavingTemplate = false,
    isUpdatingTemplate = false,
    isDuplicatingSession = false,
}) {
    const [showTemplateInput, setShowTemplateInput] = useState(false);
    const [templateName, setTemplateName] = useState(sessionName || '');
    const [includePlan, setIncludePlan] = useState(true);
    const [showTemplateUpdate, setShowTemplateUpdate] = useState(false);
    const liveTemplate = templates.find((template) => template.id === sessionTemplateId);
    // The session's own copy of its template's name shows until the list loads, so the card doesn't pop in.
    const currentTemplate = liveTemplate || (templatesLoading || templatesError ? sessionTemplate : null);
    const isBusy = isSavingTemplate || isUpdatingTemplate || isDuplicatingSession;

    /* eslint-disable react-hooks/set-state-in-effect -- Modal visibility defines the lifecycle of its disposable form draft. */
    useEffect(() => {
        if (!isOpen) {
            setShowTemplateInput(false);
            setIncludePlan(true);
            setShowTemplateUpdate(false);
            return;
        }
        setTemplateName(sessionName || '');
    }, [isOpen, sessionName]);
    /* eslint-enable react-hooks/set-state-in-effect */

    const handleTemplateSave = async () => {
        const trimmed = templateName.trim();
        if (!trimmed) return;
        await onCreateTemplate(trimmed, includePlan);
    };

    return (
        <Modal isOpen={isOpen} onClose={onClose} title="Session Options" size="md">
            <ModalBody>
                <div className={styles.content}>
                    <div className={styles.optionCard}>
                        <div className={styles.optionHeader}>
                            <div className={styles.optionCopy}>
                                <Heading level={4} className={styles.optionTitle}>Save as Template</Heading>
                                <Text as="p" size="sm" className={styles.optionDescription}>
                                    Create a reusable template from this session&apos;s current activity structure.
                                </Text>
                            </div>
                            <Button
                                variant="secondary"
                                onClick={() => setShowTemplateInput((current) => !current)}
                                disabled={isBusy}
                            >
                                {showTemplateInput ? 'Hide' : 'Save as Template'}
                            </Button>
                        </div>

                        {showTemplateInput && (
                            <div className={styles.inlineForm}>
                                <Input
                                    label="Template Name"
                                    value={templateName}
                                    onChange={(event) => setTemplateName(event.target.value)}
                                    placeholder="Template name"
                                    fullWidth
                                    autoFocus
                                />
                                <IncludePlanCheckbox checked={includePlan} onChange={setIncludePlan} disabled={isSavingTemplate} />
                                <div className={styles.inlineActions}>
                                    <Button
                                        variant="ghost"
                                        onClick={() => {
                                            setShowTemplateInput(false);
                                            setTemplateName(sessionName || '');
                                        }}
                                        disabled={isSavingTemplate}
                                    >
                                        Cancel
                                    </Button>
                                    <Button
                                        onClick={handleTemplateSave}
                                        isLoading={isSavingTemplate}
                                        disabled={!templateName.trim() || isUpdatingTemplate || isDuplicatingSession}
                                    >
                                        Create Template
                                    </Button>
                                </div>
                            </div>
                        )}
                    </div>

                    {currentTemplate && (
                        <div className={styles.optionCard}>
                            <div className={styles.optionHeader}>
                                <div className={styles.optionCopy}>
                                    <div className={styles.optionTitleRow}>
                                        <Heading level={4} className={styles.optionTitle}>Update</Heading>
                                        <SessionTemplateNameBadge entity={currentTemplate} size="md" wrap />
                                    </div>
                                    <Text as="p" size="sm" className={styles.optionDescription}>
                                        Overwrite the template&apos;s existing activities with this session&apos;s.
                                    </Text>
                                </div>
                                <Button
                                    variant="secondary"
                                    onClick={() => setShowTemplateUpdate((current) => !current)}
                                    disabled={isBusy}
                                >
                                    {showTemplateUpdate ? 'Hide' : 'Update'}
                                </Button>
                            </div>

                            {showTemplateUpdate && (
                                <SessionTemplateUpdateForm
                                    template={liveTemplate}
                                    isLoading={templatesLoading}
                                    isSaving={isUpdatingTemplate}
                                    onUpdate={onUpdateTemplate}
                                    onCancel={() => setShowTemplateUpdate(false)}
                                />
                            )}
                        </div>
                    )}

                    {isCompleted && canDuplicateSession && (
                        <div className={styles.optionCard}>
                            <div className={styles.optionHeader}>
                                <div className={styles.optionCopy}>
                                    <Heading level={4} className={styles.optionTitle}>Duplicate Session</Heading>
                                    <Text as="p" size="sm" className={styles.optionDescription}>
                                        Clone this session into a new active session with the same sections and activities.
                                    </Text>
                                </div>
                                <Button
                                    onClick={onDuplicateSession}
                                    isLoading={isDuplicatingSession}
                                    disabled={isSavingTemplate || isUpdatingTemplate}
                                >
                                    Duplicate Session
                                </Button>
                            </div>
                        </div>
                    )}

                    <div className={styles.optionCard}>
                        <div className={styles.optionHeader}>
                            <div className={styles.optionCopy}>
                                <Heading level={4} className={styles.optionTitle}>
                                    {isPaused ? 'Resume Session' : 'Pause Session'}
                                </Heading>
                                <Text as="p" size="sm" className={styles.optionDescription}>
                                    {isPaused
                                        ? 'Continue tracking time and activity for this session.'
                                        : 'Temporarily stop this session without marking it complete.'}
                                </Text>
                            </div>
                            <Button
                                variant="secondary"
                                onClick={onPauseResume}
                                disabled={isCompleted || isBusy}
                            >
                                {isPaused ? 'Resume Session' : 'Pause Session'}
                            </Button>
                        </div>
                    </div>

                    <div className={`${styles.optionCard} ${styles.dangerCard}`}>
                        <div className={styles.optionHeader}>
                            <div className={styles.optionCopy}>
                                <Heading level={4} className={styles.optionTitle}>Delete Session</Heading>
                                <Text as="p" size="sm" className={styles.optionDescription}>
                                    Permanently remove this session and its tracked activity data.
                                </Text>
                            </div>
                            <Button
                                variant="danger"
                                onClick={onDelete}
                                disabled={isBusy}
                            >
                                Delete Session
                            </Button>
                        </div>
                    </div>
                </div>
            </ModalBody>
        </Modal>
    );
}

export default SessionOptionsModal;
