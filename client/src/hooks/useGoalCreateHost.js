import { useCallback, useRef, useState } from 'react';

import { getChildType } from '../utils/goalHelpers';
import { getGoalNodeId } from '../utils/goalNodeModel';

/**
 * A page's create form: which parent it is under, how it starts, and where closing it leads.
 * On phones the form replaces the parent's details, so cancelling brings those back.
 */
export default function useGoalCreateHost({ viewingGoal, showGoalDetails, onNotAllowed }) {
    const [isOpen, setIsOpen] = useState(false);
    const [parent, setParent] = useState(null);
    // Live draft for the flow tree's semi-transparent preview under the parent.
    const [draftGoal, setDraftGoal] = useState(null);
    // A new key resets the form: for each new form, and for "Create & Add Sibling / Child".
    const [formKey, setFormKey] = useState(0);
    const [initialChildType, setInitialChildType] = useState(null);
    // A form started elsewhere in the tree while this one has changes waits for the user's answer.
    const [pendingParent, setPendingParent] = useState(null);
    const returnToRef = useRef(null);
    const isDirtyRef = useRef(false);

    const open = useCallback((nextParent, returnTo, childType = null) => {
        returnToRef.current = returnTo;
        isDirtyRef.current = false;
        setParent(nextParent);
        setInitialChildType(childType);
        setFormKey((previous) => previous + 1);
        setIsOpen(true);
    }, []);

    const start = useCallback((nextParent) => {
        if (!getChildType(nextParent.attributes?.type || nextParent.type)) {
            onNotAllowed();
            return;
        }
        if (isOpen && isDirtyRef.current) {
            setPendingParent(nextParent);
            return;
        }
        // Started from this goal's own details: go back to them on cancel.
        const fromDetails = viewingGoal && String(getGoalNodeId(viewingGoal)) === String(getGoalNodeId(nextParent));
        open(nextParent, fromDetails ? viewingGoal : null);
    }, [isOpen, onNotAllowed, open, viewingGoal]);

    const dismiss = useCallback(() => {
        isDirtyRef.current = false;
        setDraftGoal(null);
        setInitialChildType(null);
        setIsOpen(false);
    }, []);

    const cancel = useCallback(() => {
        const returnTo = returnToRef.current;
        dismiss();
        if (returnTo) showGoalDetails(returnTo);
    }, [dismiss, showGoalDetails]);

    const complete = useCallback((nextAction, newGoal, createdType) => {
        setDraftGoal(null);
        if (nextAction === 'sibling') {
            open(parent, returnToRef.current, createdType || null);
        } else if (nextAction === 'child' && newGoal) {
            open(newGoal, newGoal);
        } else {
            dismiss();
            if (parent) showGoalDetails(parent);
        }
    }, [dismiss, open, parent, showGoalDetails]);

    return {
        isOpen,
        parent,
        parentId: isOpen && parent ? getGoalNodeId(parent) : null,
        draftGoal,
        formKey,
        start,
        dismiss,
        cancel,
        formProps: {
            isOpen: true,
            mode: 'create',
            parentGoal: parent,
            initialChildType,
            onCreateComplete: complete,
            onDraftGoalChange: setDraftGoal,
            onDirtyChange: useCallback((isDirty) => { isDirtyRef.current = isDirty; }, []),
            onClose: cancel,
        },
        replacePrompt: {
            isOpen: Boolean(pendingParent),
            title: 'Discard this goal?',
            message: 'You’re still creating another goal. Starting here loses what you’ve entered.',
            confirmText: 'Discard and start here',
            cancelText: 'Keep editing',
            onClose: () => setPendingParent(null),
            onConfirm: () => open(pendingParent, null),
        },
    };
}
