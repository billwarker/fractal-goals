import React from 'react';
import Button from '../atoms/Button';
import styles from '../GoalDetailModal.module.css';

export const CREATE_FLOW_STEPS = [
    { id: 'details', label: 'Details' },
    { id: 'activities', label: 'Activities' },
    { id: 'completion', label: 'Completion' },
    { id: 'sequence', label: 'Sequence' },
];

/**
 * Compact 4-step progress header for the sequential goal creation flow.
 * Sits in GoalHeader's tab slot so creation feels like a streamlined version of Goal Details.
 */
export default function GoalCreateStepper({
    activeStep,
    onStepSelect,
    stepIndicators = {},
    errorSteps = new Set(),
    goalColor,
    goalTextColor,
}) {
    return (
        <nav
            className={styles.createStepper}
            aria-label="Goal creation steps"
            style={{ '--create-step-accent': goalColor, '--create-step-ink': goalTextColor }} /* one-off: the goal's own colours, chosen at run time */
        >
            {CREATE_FLOW_STEPS.map((step, index) => {
                const isActive = index === activeStep;
                const isVisited = index < activeStep;
                const hasContent = Boolean(stepIndicators[step.id]);
                const hasError = errorSteps.has(index);
                return (
                    <Button
                        unstyled
                        type="button"
                        key={step.id}
                        aria-current={isActive ? 'step' : undefined}
                        aria-label={hasError ? `${step.label}, needs attention` : step.label}
                        className={`${styles.createStepItem} ${isActive ? styles.createStepItemActive : ''} ${isVisited ? styles.createStepItemDone : ''} ${hasError ? styles.createStepItemError : ''}`}
                        onClick={() => onStepSelect(index)}
                    >
                        <span className={styles.createStepDot} aria-hidden="true">
                            {hasError ? '!' : hasContent && !isActive ? '✓' : index + 1}
                        </span>
                        <span className={styles.createStepLabel}>{step.label}</span>
                    </Button>
                );
            })}
        </nav>
    );
}
