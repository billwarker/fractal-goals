import { useState } from 'react';

export default function useGoalIconPickerState({
    goal,
    goalType,
    icon,
    setIcon,
    getGoalIcon,
    isEditing,
    editLocked,
    viewState,
}) {
    const activeContextKey = `${Boolean(isEditing)}:${viewState}`;
    const [pickingContextKey, setPickingContextKey] = useState(null);
    const [iconPickerDraft, setIconPickerDraft] = useState(null);
    const levelDefaultIcon = getGoalIcon(goalType);
    const isIconPickerOpen = pickingContextKey === activeContextKey
        && isEditing
        && !editLocked
        && viewState === 'goal';
    const resolvedGoalIcon = isIconPickerOpen
        ? (iconPickerDraft || levelDefaultIcon)
        : (isEditing ? (icon || levelDefaultIcon) : getGoalIcon(goal || goalType));

    const handleOpenIconPicker = () => {
        if (!isEditing || editLocked || viewState !== 'goal') return;
        if (isIconPickerOpen) {
            setPickingContextKey(null);
            return;
        }
        setIconPickerDraft(icon ?? null);
        setPickingContextKey(activeContextKey);
    };

    const handleCancelIconPicker = () => {
        setPickingContextKey(null);
    };

    const handleApplyIconPicker = () => {
        setIcon(iconPickerDraft ?? null);
        setPickingContextKey(null);
    };

    return {
        iconPickerDraft,
        setIconPickerDraft,
        levelDefaultIcon,
        isIconPickerOpen,
        resolvedGoalIcon,
        handleOpenIconPicker,
        handleCancelIconPicker,
        handleApplyIconPicker,
    };
}
