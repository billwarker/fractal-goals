import React from 'react';

import Button from '../atoms/Button';
import Switch from '../atoms/Switch';
import styles from './ActivityAssociator.module.css';

/** Whether every activity under a group reaches the goal only by inheritance (from a child or the parent). */
const holdsOnlyInherited = (group) => (group.activities || []).every((activity) => activity.has_direct_association === false)
    && (group.children || []).every(holdsOnlyInherited);

const ActivityGroupContainer = ({
    group,
    associatedActivityGroups,
    collapsedGroups,
    isNested = false,
    linkedAncestorName = null,
    onToggleCollapse,
    onLinkGroup,
    onUnlinkGroup,
    renderActivityCard,
    readOnly = false,
}) => {
    const children = group.children || [];
    const groupActivities = group.activities || [];
    const isCollapsed = collapsedGroups.has(group.id);
    const isLinked = associatedActivityGroups.some((candidate) => candidate.id === group.id);
    const activityCount = group.totalCount !== undefined ? group.totalCount : groupActivities.length;
    // Shown only because a child or the parent tracks its activities: say so, rather than a bare "Unlinked".
    const inheritedOnly = !isLinked && activityCount > 0 && holdsOnlyInherited(group);

    return (
        <div className={`${styles.groupContainer} ${isNested ? styles.groupContainerNested : ''}`}>
            <div className={styles.groupHeader} onClick={() => onToggleCollapse(group.id)}>
                <div className={styles.groupHeaderLeft}>
                    <Button unstyled className={styles.collapseBtn} tabIndex={-1}>
                        {isCollapsed ? '+' : '−'}
                    </Button>
                    <h4 className={styles.groupName}>{group.name}</h4>
                    <span className={styles.groupCount}>
                        ({activityCount})
                    </span>
                </div>
                <div className={styles.groupHeaderActions}>
                    {(isLinked || (!readOnly && !linkedAncestorName)) && (
                        <label
                            className={styles.groupLinkToggle}
                            onClick={(event) => event.stopPropagation()}
                        >
                            <span className={`${styles.groupBadge} ${isLinked ? '' : styles.groupBadgeOff}`}>
                                {isLinked ? 'Linked' : inheritedOnly ? 'Inherited' : 'Unlinked'}
                            </span>
                            <Switch
                                checked={isLinked}
                                disabled={readOnly}
                                className={styles.groupSwitch}
                                onChange={(checked) => (checked ? onLinkGroup(group) : onUnlinkGroup(group))}
                                aria-label={`Link group "${group.name}" to this goal`}
                                title={readOnly ? undefined : `${isLinked ? 'Unlink' : 'Link'} group "${group.name}"`}
                            />
                        </label>
                    )}
                </div>
            </div>

            {!isCollapsed && (
                <>
                    {children.length > 0 && (
                        <div className={styles.nestedGroupChildren}>
                            {children.map((child) => (
                                <ActivityGroupContainer
                                    key={child.id}
                                    group={child}
                                    associatedActivityGroups={associatedActivityGroups}
                                    collapsedGroups={collapsedGroups}
                                    isNested={true}
                                    linkedAncestorName={isLinked ? group.name : linkedAncestorName}
                                    onToggleCollapse={onToggleCollapse}
                                    onLinkGroup={onLinkGroup}
                                    onUnlinkGroup={onUnlinkGroup}
                                    renderActivityCard={renderActivityCard}
                                    readOnly={readOnly}
                                />
                            ))}
                        </div>
                    )}
                    {groupActivities.length > 0 && (
                        <div className={styles.activityGrid}>
                            {groupActivities.map((activity) => renderActivityCard(activity))}
                        </div>
                    )}
                </>
            )}
        </div>
    );
};

export default ActivityGroupContainer;
