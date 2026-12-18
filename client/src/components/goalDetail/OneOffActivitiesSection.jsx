import React from 'react';

import { oneOffCaption } from '../../utils/goalActivitySources';
import styles from './ActivityAssociator.module.css';

const formatLinkedDate = (iso) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' });

/**
 * Activities logged one-off on the goal or a descendant (Session Detail's goal icon on one instance).
 * Read-only: a one-off link counts as evidence but never joins the goal's reusable activities.
 */
const OneOffActivitiesSection = ({ activities }) => (
    <section className={styles.ungroupedContainer} aria-label="Logged one-off">
        <h4 className={styles.ungroupedTitle}>Logged one-off</h4>
        <div className={styles.activityGrid}>
            {activities.map((activity) => (
                <div key={activity.id} className={`${styles.miniCard} ${styles.miniCardInherited}`} title={activity.name}>
                    <div className={styles.miniCardHeader}>
                        <h4 className={styles.miniCardName}>{activity.name}</h4>
                    </div>
                    <span className={styles.inheritedBadge}>{oneOffCaption(activity, formatLinkedDate)}</span>
                </div>
            ))}
        </div>
    </section>
);

export default OneOffActivitiesSection;
