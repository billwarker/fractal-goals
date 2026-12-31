import React from 'react';

import Button from '../atoms/Button';
import CloseIcon from '../atoms/CloseIcon';
import InheritanceArrowIcon from '../atoms/InheritanceArrowIcon';
import { inheritedCaption } from '../../utils/goalActivitySources';
import styles from './ActivityAssociator.module.css';

const ActivityMiniCard = ({
    activity,
    isProtectedByGroup,
    onRemove,
    renderMetricIndicators,
    isSelectable = false,
    onSelect,
    readOnly = false,
}) => {
    const hasDirectAssociation = activity.has_direct_association !== false;
    const isInheritedOnly = Boolean(activity.is_inherited) && !hasDirectAssociation;
    const isAlsoInheritedFromChildren = hasDirectAssociation && Boolean(activity.inherited_from_children);
    const isAlsoInheritedFromParent = hasDirectAssociation && Boolean(activity.inherited_from_parent);
    const inheritedSourceNames = activity.inherited_source_goal_names || [];
    const childInheritanceLabel = inheritedSourceNames.length > 1
        ? `↑ Also inherited from ${inheritedSourceNames.length} child goals`
        : inheritedSourceNames[0]
            ? `↑ Also inherited from ${inheritedSourceNames[0]}`
            : '↑ Also inherited from a child goal';
    const parentInheritanceLabel = '↓ Also inherited from parent goal';
    const inheritedDirection = activity.inherited_from_parent ? 'down' : 'up';
    const inheritedDirectionTitle = activity.inherited_from_parent
        ? 'Inherited from parent goal'
        : 'Inherited from child goal';

    const cardClasses = [
        styles.miniCard,
        isInheritedOnly && styles.miniCardInherited,
        isSelectable && styles.miniCardSelectable,
    ].filter(Boolean).join(' ');

    const handleSelect = () => {
        if (!isSelectable) return;
        onSelect?.(activity);
    };

    const handleKeyDown = (event) => {
        if (!isSelectable) return;
        if (event.key === 'Enter' || event.key === ' ') {
            event.preventDefault();
            handleSelect();
        }
    };

    return (
        <div
            className={cardClasses}
            role={isSelectable ? 'button' : undefined}
            tabIndex={isSelectable ? 0 : undefined}
            onClick={handleSelect}
            onKeyDown={handleKeyDown}
            title={
                isInheritedOnly
                    ? `Inherited from ${activity.source_goal_name}`
                    : isAlsoInheritedFromChildren
                        ? `${activity.name} (also inherited from child goal)`
                        : activity.name
            }
        >
            <div className={styles.miniCardHeader}>
                <h4 className={styles.miniCardName}>
                    {isInheritedOnly && (
                        <span className={styles.inheritedIcon} title={inheritedDirectionTitle}>
                            <InheritanceArrowIcon direction={inheritedDirection} size={12} />
                        </span>
                    )}
                    {activity.name}
                </h4>
                {hasDirectAssociation && !isProtectedByGroup && !isSelectable && !readOnly && (
                    <Button
                        unstyled
                        className={styles.removeBtn}
                        onClick={(event) => {
                            event.stopPropagation();
                            onRemove(activity.id);
                        }}
                        title={isAlsoInheritedFromChildren ? 'Remove direct association' : 'Remove association'}
                        aria-label={`Remove ${activity.name}`}
                    >
                        <CloseIcon size={14} />
                    </Button>
                )}
            </div>

            {isProtectedByGroup && (
                <span className={styles.groupLinkedNote}>
                    Included via linked group
                </span>
            )}

            {isAlsoInheritedFromChildren && (
                <span className={styles.childInheritedNote}>
                    {childInheritanceLabel}
                </span>
            )}

            {isAlsoInheritedFromParent && (
                <span className={styles.childInheritedNote}>
                    {parentInheritanceLabel}
                </span>
            )}

            {isInheritedOnly && (
                <span className={styles.inheritedBadge}>
                    {inheritedCaption(activity)}
                </span>
            )}

            {renderMetricIndicators(activity)}
        </div>
    );
};

export default ActivityMiniCard;
