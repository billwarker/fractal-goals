import React, { createContext, useContext } from 'react';

import EmptyState from '../common/EmptyState';
import LoadingState from '../common/LoadingState';
import styles from './ChartStates.module.css';
import Button from '../atoms/Button';

/**
 * Loading, error and empty states shared by every analytics chart, on the Analytics page, in goal
 * charts and in surface widgets, so they look and read the same everywhere.
 *
 * The Analytics page wraps each panel in a ChartScopeProvider; when filters are set, an empty chart
 * says the filters may be why and offers to clear them. A time chart reports the bucket grain it
 * drew (`useReportShownGrain`), so the sidebar can say when a requested grain was coarsened.
 */
const ChartScopeContext = createContext({ hasActiveFilters: false, onClearFilters: null, onGrainShown: null });

export function ChartScopeProvider({ hasActiveFilters, onClearFilters, onGrainShown = null, children }) {
    const value = React.useMemo(() => ({ hasActiveFilters, onClearFilters, onGrainShown }), [hasActiveFilters, onClearFilters, onGrainShown]);
    return <ChartScopeContext.Provider value={value}>{children}</ChartScopeContext.Provider>;
}

/** Tell the panel which grain this chart drew; cleared when the chart goes away. */
export function useReportShownGrain(grain) {
    const { onGrainShown } = useContext(ChartScopeContext);
    React.useEffect(() => {
        if (!onGrainShown || !grain) return undefined;
        onGrainShown(grain);
        return () => onGrainShown(null);
    }, [grain, onGrainShown]);
}

/** A chart's loading state: the shared spinner, filling the chart's space. */
export function ChartLoading({ label = 'Loading analytics…' }) {
    return <LoadingState label={label} className={styles.loading} />;
}

export function ChartError({ message = 'Analytics could not be loaded.', onRetry = null }) {
    return (
        <div className={styles.message} role="alert">
            <span>{message}</span>
            {onRetry ? <Button unstyled type="button" className={styles.retry} onClick={() => onRetry()}>Retry</Button> : null}
        </div>
    );
}

/** An empty chart: what would appear and, while filters are set, a way to clear them. */
export function ChartEmpty({ title = 'Nothing to show yet', description }) {
    const { hasActiveFilters, onClearFilters } = useContext(ChartScopeContext);
    const filtered = hasActiveFilters && onClearFilters;
    return (
        <EmptyState
            compact
            title={filtered ? 'Nothing matches these filters' : title}
            description={filtered ? `${description} Try a wider time range or fewer filters.` : description}
            actionLabel={filtered ? 'Clear filters' : undefined}
            onAction={filtered ? onClearFilters : undefined}
        />
    );
}
