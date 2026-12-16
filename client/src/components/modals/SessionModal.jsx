import React, { useState } from 'react';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import { AlertTriangleIcon } from '../atoms/AppIcons';
import Input from '../atoms/Input';
import styles from './SessionModal.module.css';

const SessionModal = ({ isOpen, onClose, onSubmit, shortTermGoals = [] }) => {
    const [selectedShortTermGoals, setSelectedShortTermGoals] = useState([]);
    const [immediateGoals, setImmediateGoals] = useState([{ name: '', description: '' }]);
    const [error, setError] = useState(null);
    const resetDraftState = () => {
        setSelectedShortTermGoals([]);
        setImmediateGoals([{ name: '', description: '' }]);
        setError(null);
    };
    const handleClose = () => {
        resetDraftState();
        onClose();
    };

    if (!isOpen) return null;

    const handleCreate = () => {
        setError(null);

        // Validation
        if (selectedShortTermGoals.length === 0) {
            setError('Please select at least one short-term goal');
            return;
        }

        const validImmediateGoals = immediateGoals.filter(g => g.name.trim() !== '');
        if (validImmediateGoals.length === 0) {
            setError('Please add at least one immediate goal with a name');
            return;
        }

        onSubmit({
            selectedShortTermGoals,
            immediateGoals: validImmediateGoals
        });
        resetDraftState();
    };

    return (
        <Modal
            isOpen={isOpen}
            onClose={handleClose}
            title="Create Session"
            size="md"
        >
            <ModalBody>
                <div>
                    {/* Auto-generated name preview */}
                    <div className="session-name-preview">
                        <strong>Session Name:</strong>
                        <p>Session # - {new Date().toLocaleDateString()}</p>
                        <p className={styles.inlineBlock1}>
                            (Name will be automatically generated with the next database index)
                        </p>
                    </div>

                    {error && (
                        <div className={styles.inlineBlock2}>
                            <AlertTriangleIcon size={14} />
                            <span>{error}</span>
                        </div>
                    )}

                    {/* Select Short-Term Goals */}
                    <div className="form-section">
                        <label><strong>Select Short-Term Goals (Required - at least one):</strong></label>
                        <div className="checkbox-list">
                            {shortTermGoals.length === 0 ? (
                                <p className="no-goals-message">No short-term goals available. Please create short-term goals first.</p>
                            ) : (
                                shortTermGoals.map(goal => (
                                    <label key={goal.id} className="checkbox-label">
                                        <Input unstyled
                                            type="checkbox"
                                            checked={selectedShortTermGoals.includes(goal.id)}
                                            onChange={(e) => {
                                                setError(null);
                                                if (e.target.checked) {
                                                    setSelectedShortTermGoals([...selectedShortTermGoals, goal.id]);
                                                } else {
                                                    setSelectedShortTermGoals(selectedShortTermGoals.filter(id => id !== goal.id));
                                                }
                                            }}
                                        />
                                        <span>{goal.name}</span>
                                    </label>
                                ))
                            )}
                        </div>
                    </div>

                    {/* Add Immediate Goals */}
                    <div className="form-section">
                        <label><strong>Immediate Goals for this Session:</strong></label>
                        {immediateGoals.map((goal, index) => (
                            <div key={index} className="immediate-goal-item">
                                <Input unstyled
                                    type="text"
                                    placeholder="Goal name"
                                    aria-label={`Immediate goal ${index + 1} name`}
                                    value={goal.name}
                                    onChange={(e) => {
                                        setError(null);
                                        const updated = [...immediateGoals];
                                        updated[index].name = e.target.value;
                                        setImmediateGoals(updated);
                                    }}
                                    className="immediate-goal-input"
                                />
                                <textarea
                                    placeholder="Description (optional)"
                                    aria-label={`Immediate goal ${index + 1} description`}
                                    value={goal.description}
                                    onChange={(e) => {
                                        const updated = [...immediateGoals];
                                        updated[index].description = e.target.value;
                                        setImmediateGoals(updated);
                                    }}
                                    className="immediate-goal-textarea"
                                    rows="2"
                                />
                                {immediateGoals.length > 1 && (
                                    <Button unstyled
                                        type="button"
                                        onClick={() => {
                                            setImmediateGoals(immediateGoals.filter((_, i) => i !== index));
                                        }}
                                        className="remove-goal-btn"
                                    >
                                        Remove
                                    </Button>
                                )}
                            </div>
                        ))}
                        <Button unstyled
                            type="button"
                            onClick={() => {
                                setImmediateGoals([...immediateGoals, { name: '', description: '' }]);
                            }}
                            className="add-goal-btn"
                        >
                            + Add Another Immediate Goal
                        </Button>
                    </div>
                </div>
            </ModalBody>

            <ModalFooter>
                <div className={styles.inlineBlock3}>
                    <Button variant="secondary" onClick={handleClose}>
                        Cancel
                    </Button>
                    <Button variant="primary" onClick={handleCreate}>
                        Create Session
                    </Button>
                </div>
            </ModalFooter>
        </Modal>
    );
};

export default SessionModal;
