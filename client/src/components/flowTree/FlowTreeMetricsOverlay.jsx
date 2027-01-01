import styles from '../../FlowTree.module.css';

export default function FlowTreeMetricsOverlay({ displayedMetrics, sidebarOpen }) {
    if (!displayedMetrics) return null;

    return (
        <div className={`${styles.metricsOverlay} ${sidebarOpen ? styles.metricsOverlayVertical : ''}`}>
            <div className={styles.metricsRow}>
                <div className={styles.metricsRowTitle}>Goals</div>
                <div className={styles.metricItem} title="Total number of goals visible in this branch">
                    Count: <span className={styles.metricValue}>{displayedMetrics.row1.totalGoals}</span>
                </div>
                <div className={styles.metricItem} title="Number of goals marked as completed">
                    Completed: <span className={styles.metricValue}>{displayedMetrics.row1.completedGoals} ({displayedMetrics.row1.pctCompleted}%)</span>
                </div>
                <div className={styles.metricItem} title="Number of goals that meet SMART criteria">
                    SMART: <span className={styles.metricValue}>{displayedMetrics.row1.smartGoals} ({displayedMetrics.row1.pctSmart}%)</span>
                </div>
            </div>

            <div className={styles.metricsRow}>
                <div className={styles.metricsRowTitle}>Work Evidence</div>
                <div className={styles.metricItem} title="Number of completed sessions linked to this branch">
                    Completed Sessions: <span className={styles.metricValue}>{displayedMetrics.row2.completedSessionsCount}</span>
                </div>
                <div className={styles.metricItem} title="Number of unique activity definitions mapped to this branch">
                    Associated Activities: <span className={styles.metricValue}>{displayedMetrics.row2.associatedActivitiesCount}</span>
                </div>
                <div className={styles.metricItem} title="Number of exact activity instances completed">
                    Completed Activity Instances: <span className={styles.metricValue}>{displayedMetrics.row2.completedInstancesCount}</span>
                </div>
                <div className={styles.metricItem} title="Total time tracked in associated sessions">
                    Completed Session Time: <span className={styles.metricValue}>{displayedMetrics.row2.totalSessionDuration}</span>
                </div>
                <div className={styles.metricItem} title="Total time tracked in exact activity instances">
                    Completed Activity Time: <span className={styles.metricValue}>{displayedMetrics.row2.totalInstanceDuration}</span>
                </div>
            </div>

            <div className={styles.metricsRow}>
                <div className={styles.metricsRowTitle}>Pathways</div>
                <div className={styles.metricItem} title={`Root-to-leaf branches whose lineage has a completed activity instance in the last ${displayedMetrics.windowDays} days`}>
                    Active Branches: <span className={styles.metricValue}>{displayedMetrics.row3.activeBranchesCount}</span>
                </div>
                <div className={styles.metricItem} title={`Root-to-leaf branches without any completed activity instance in the last ${displayedMetrics.windowDays} days`}>
                    Inactive Branches: <span className={styles.metricValue}>{displayedMetrics.row3.inactiveBranchesCount}</span>
                </div>
            </div>

            <div className={styles.metricsRow}>
                <div className={styles.metricsRowTitle}>Momentum ({displayedMetrics.windowDays}D)</div>
                <div className={styles.metricItem} title={`Sessions completed within the last ${displayedMetrics.windowDays} days`}>
                    Sessions: <span className={styles.metricValue}>{displayedMetrics.row4.recentSessionsCount}</span>
                </div>
                <div className={styles.metricItem} title={`Activities completed within the last ${displayedMetrics.windowDays} days`}>
                    Activities: <span className={styles.metricValue}>{displayedMetrics.row4.recentInstancesCount}</span>
                </div>
                <div className={styles.metricItem} title={`Total session time logged in the last ${displayedMetrics.windowDays} days`}>
                    Time Spent: <span className={styles.metricValue}>{displayedMetrics.row4.recentSessionDuration}</span>
                </div>
                <div className={styles.metricItem} title={`Number of goals marked complete in the last ${displayedMetrics.windowDays} days`}>
                    Goals Hit: <span className={styles.metricValue}>{displayedMetrics.row4.recentCompletedGoalsCount}</span>
                </div>
            </div>

            <div className={styles.metricsRow}>
                <div className={styles.metricsRowTitle}>Program Alignment</div>
                <div className={styles.metricItem} title="Visible goals currently covered by an active program">
                    Scheduled Goals: <span className={styles.metricValue}>{displayedMetrics.row5.goalsInActiveProgramCount}</span>
                </div>
                <div className={styles.metricItem} title="Completed sessions that belong to a program day">
                    Program Sessions: <span className={styles.metricValue}>{displayedMetrics.row5.programSessionsCount}</span>
                </div>
                <div className={styles.metricItem} title={`Percentage of recent tracking (${displayedMetrics.windowDays}D) done through active programs`}>
                    Focus Efficiency: <span className={styles.metricValue}>{displayedMetrics.row5.programFocusEfficiency}%</span>
                </div>
            </div>
        </div>
    );
}
