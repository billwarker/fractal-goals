import React, { useState } from 'react';
import useIsMobile from '../../hooks/useIsMobile';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import styles from './SelectActivitiesModal.module.css';

/**
 * Modal for selecting activities to associate with a goal.
 * Similar interface to SelectExistingGoalModal but for activity definitions.
 */
function SelectActivitiesModal({
    isOpen,
    activityDefinitions = [],
    activityGroups = [],
    alreadyAssociatedActivityIds = [],
    onClose,
    onConfirm
}) {
    const [tempSelectedActivities, setTempSelectedActivities] = useState([]);
    const isMobile = useIsMobile();

    if (!isOpen) return null;

    const handleConfirm = () => {
        onConfirm(tempSelectedActivities);
        setTempSelectedActivities([]);
    };

    const handleClose = () => {
        setTempSelectedActivities([]);
        onClose();
    };

    // Group activities by their group
    const groupedActivities = {};
    const ungroupedActivities = [];

    activityDefinitions.forEach(activity => {
        if (activity.group_id) {
            if (!groupedActivities[activity.group_id]) {
                groupedActivities[activity.group_id] = [];
            }
            groupedActivities[activity.group_id].push(activity);
        } else {
            ungroupedActivities.push(activity);
        }
    });

    return (
        <Modal
            isOpen={isOpen}
            onClose={handleClose}
            title="Associate Activities with Goal"
            size="md"
        >
            <ModalBody>
                <div className={styles.inlineBlock1}>
                    <p className={styles.inlineBlock2}>
                        Select activities that this goal requires. Associated activities help track the "Achievable" criterion in SMART goals.
                    </p>

                    {activityDefinitions.length === 0 ? (
                        <div className={styles.inlineBlock3}>
                            <p>No activities found. Create activities in the Manage Activities page.</p>
                        </div>
                    ) : (
                        <div className={`${styles.scrollList} ${isMobile ? styles.scrollListMobile : ''}`}>
                            {/* Grouped activities */}
                            {activityGroups.map(group => {
                                const groupActivities = groupedActivities[group.id] || [];
                                if (groupActivities.length === 0) return null;

                                return (
                                    <div key={group.id}>
                                        <div className={styles.inlineBlock4}>
                                            {group.name}
                                        </div>
                                        <div className={styles.inlineBlock6}>
                                            {groupActivities.map(activity => (
                                                <ActivitySelectionCard
                                                    key={activity.id}
                                                    activity={activity}
                                                    isSelected={tempSelectedActivities.includes(activity.id)}
                                                    isAlreadyAssociated={alreadyAssociatedActivityIds.includes(activity.id)}
                                                    onToggle={() => {
                                                        if (!alreadyAssociatedActivityIds.includes(activity.id)) {
                                                            setTempSelectedActivities(prev =>
                                                                prev.includes(activity.id)
                                                                    ? prev.filter(id => id !== activity.id)
                                                                    : [...prev, activity.id]
                                                            );
                                                        }
                                                    }}
                                                />
                                            ))}
                                        </div>
                                    </div>
                                );
                            })}

                            {/* Ungrouped activities */}
                            {ungroupedActivities.length > 0 && (
                                <div>
                                    <div className={styles.inlineBlock4}>
                                        Ungrouped
                                    </div>
                                    <div className={styles.inlineBlock6}>
                                        {ungroupedActivities.map(activity => (
                                            <ActivitySelectionCard
                                                key={activity.id}
                                                activity={activity}
                                                isSelected={tempSelectedActivities.includes(activity.id)}
                                                isAlreadyAssociated={alreadyAssociatedActivityIds.includes(activity.id)}
                                                onToggle={() => {
                                                    if (!alreadyAssociatedActivityIds.includes(activity.id)) {
                                                        setTempSelectedActivities(prev =>
                                                            prev.includes(activity.id)
                                                                ? prev.filter(id => id !== activity.id)
                                                                : [...prev, activity.id]
                                                        );
                                                    }
                                                }}
                                            />
                                        ))}
                                    </div>
                                </div>
                            )}
                        </div>
                    )}
                </div>
            </ModalBody>

            <ModalFooter>
                <div style={{ display: 'flex', justifyContent: 'flex-end', gap: '12px', flexDirection: isMobile ? 'column-reverse' : 'row', width: '100%' }}>
                    <Button variant="secondary" onClick={handleClose} fullWidth={isMobile}>
                        Cancel
                    </Button>
                    <Button
                        variant="primary"
                        onClick={handleConfirm}
                        disabled={tempSelectedActivities.length === 0}
                        fullWidth={isMobile}
                    >
                        Add Selected ({tempSelectedActivities.length})
                    </Button>
                </div>
            </ModalFooter>
        </Modal>
    );
}

function ActivitySelectionCard({ activity, isSelected, isAlreadyAssociated, onToggle }) {
    const hasMetrics = activity.metrics && activity.metrics.length > 0;

    return (
        <div
            onClick={onToggle}
            className={`${styles.activityCard} ${isSelected ? styles.activityCardSelected : ''} ${isAlreadyAssociated ? styles.activityCardAssociated : ''}`}
            onMouseEnter={(e) => {
                if (!isAlreadyAssociated && !isSelected) {
                    e.currentTarget.style.borderColor = 'var(--color-brand-success)';
                }
            }}
            onMouseLeave={(e) => {
                if (!isAlreadyAssociated && !isSelected) {
                    e.currentTarget.style.borderColor = 'var(--color-border)';
                }
            }}
        >
            <div className={`${styles.checkboxBox} ${isSelected ? styles.checkboxBoxSelected : ''}`}>
                {(isSelected || isAlreadyAssociated) && '✓'}
            </div>

            <div className={styles.inlineBlock5}>
                <div className={`${styles.activityName} ${isSelected || isAlreadyAssociated ? styles.activityNameActive : ''}`}>
                    {activity.name}
                    {isAlreadyAssociated && (
                        <span className={styles.inlineBlock7}>
                            (Already associated)
                        </span>
                    )}
                </div>
                {activity.description && (
                    <div className={styles.inlineBlock8}>
                        {activity.description}
                    </div>
                )}
                {hasMetrics && (
                    <div className={styles.inlineBlock9}>
                        {activity.metrics.map((m, idx) => (
                            <span key={idx} className={styles.inlineBlock10}>
                                {m.name} ({m.unit})
                            </span>
                        ))}
                    </div>
                )}
            </div>
        </div>
    );
}

export default SelectActivitiesModal;
