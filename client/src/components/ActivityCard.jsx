import React from 'react';
import Linkify from './atoms/Linkify';
import IconButton from './atoms/IconButton';
import TrashIcon from './atoms/TrashIcon';
import CatalogueUsageMetadata from './activities/CatalogueUsageMetadata';
import styles from './ActivityCard.module.css';
import Button from './atoms/Button';

/**
 * Activity Card Component - Display activity as a tile
 * Supports drag-and-drop to move between groups
 */
function ActivityCard({
    activity,
    instantiationSummary,
    onEdit,
    onDuplicate,
    onDelete,
    isCreating,
    onDragStart,
    isDragging,
    readOnly = false,
}) {
    const multiplicativeMetricCount = (activity.metric_definitions || [])
        .filter((metric) => metric.is_multiplicative !== false)
        .length;

    const handleDragStart = (e) => {
        if (readOnly) return;
        e.dataTransfer.setData('activityId', activity.id);
        e.dataTransfer.effectAllowed = 'move';
        if (onDragStart) onDragStart(activity.id);
    };

    return (
        <div
            className={`${styles.card} ${readOnly ? '' : styles.clickableCard} ${isDragging ? styles.dragging : ''}`}
            onClick={readOnly ? undefined : () => onEdit(activity)}
            draggable={!readOnly}
            onDragStart={readOnly ? undefined : handleDragStart}
            style={readOnly ? undefined : { cursor: 'grab' }}
        >
            {/* Header */}
            <div>
                <h3 className={styles.cardName}>
                    {activity.name}
                </h3>
                {activity.description && (
                    <p className={styles.description}>
                        <Linkify>{activity.description}</Linkify>
                    </p>
                )}
                <CatalogueUsageMetadata summary={instantiationSummary} />
            </div>

            {/* Indicators */}
            <div className={styles.indicatorList}>
                {activity.has_sets && (
                    <span className={`${styles.indicator} ${styles.indicatorSets}`}>
                        Sets
                    </span>
                )}
                {activity.has_splits && (
                    <span className={`${styles.indicator} ${styles.indicatorSplits}`}>
                        Splits
                    </span>
                )}
                {(!activity.metric_definitions || activity.metric_definitions.length === 0) && (
                    <span className={`${styles.indicator} ${styles.indicatorNone}`}>
                        No Metrics
                    </span>
                )}
                {multiplicativeMetricCount > 1 && (
                    <span className={`${styles.indicator} ${styles.indicatorMulti}`}>
                        Yield
                    </span>
                )}
                {activity.metric_definitions?.map(m => (
                    <span
                        key={m.id}
                        className={`${styles.indicator} ${styles.indicatorMetric}`}
                    >
                        {m.name} ({m.unit})
                    </span>
                ))}
            </div>

            {/* Action Buttons */}
            {!readOnly && (
                <div className={styles.actionList} onClick={(e) => e.stopPropagation()}>
                    <Button unstyled
                        onClick={(e) => {
                            e.stopPropagation();
                            onDuplicate(activity);
                        }}
                        disabled={isCreating}
                        className={styles.ghostAction}
                        title="Copy this activity"
                    >
                        Duplicate
                    </Button>
                    <IconButton
                        variant="subtle"
                        size="sm"
                        className={styles.deleteAction}
                        aria-label="Delete"
                        title="Delete activity"
                        onClick={(e) => {
                            e.stopPropagation();
                            onDelete(activity);
                        }}
                    >
                        <TrashIcon size={14} />
                    </IconButton>
                </div>
            )}
        </div>
    );
}

export default ActivityCard;
