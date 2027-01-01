import { useMemo } from 'react';

import Button from '../atoms/Button';
import CloseButton from '../atoms/CloseButton';
import Input from '../atoms/Input';
import Tooltip from '../atoms/Tooltip';
import { replayTimeToProgress } from './flowTreeReplay';
import styles from './FlowTreeReplayBar.module.css';

const SPEEDS = [1, 2, 4];

function formatReplayDate(ms) {
    if (!ms || !Number.isFinite(ms)) return '—';
    return new Date(ms).toLocaleDateString(undefined, {
        month: 'short',
        day: 'numeric',
        year: 'numeric',
    });
}

export default function FlowTreeReplayBar({
    timeline,
    progress,
    currentTime,
    isPlaying,
    speed,
    pacingMode,
    visibleCount,
    totalCount,
    completedCount,
    onTogglePlay,
    onRestart,
    onScrub,
    onCycleSpeed,
    onTogglePacingMode,
    onClose,
}) {
    const ticks = useMemo(() => {
        if (!timeline?.events?.length) return [];
        // Deduplicate ticks that sit within 0.4% of each other so dense bursts stay crisp.
        const placed = [];
        let lastCreatedPct = -1;
        let lastCompletedPct = -1;
        timeline.events.forEach((event, index) => {
            const pct = pacingMode === 'events' && timeline.events.length >= 2
                ? index / (timeline.events.length - 1)
                : replayTimeToProgress(timeline, event.time, 'calendar');
            if (event.kind === 'completed') {
                if (pct - lastCompletedPct >= 0.004) {
                    lastCompletedPct = pct;
                    placed.push({ key: `${event.nodeId}-c-${index}`, pct: pct * 100, kind: 'completed' });
                }
            } else if (pct - lastCreatedPct >= 0.006) {
                lastCreatedPct = pct;
                placed.push({ key: `${event.nodeId}-n-${index}`, pct: pct * 100, kind: 'created' });
            }
        });
        return placed;
    }, [pacingMode, timeline]);

    const speedIndex = SPEEDS.indexOf(speed);
    const nextSpeed = SPEEDS[(speedIndex + 1) % SPEEDS.length];
    const playTooltip = isPlaying ? 'Pause' : (progress >= 0.999 ? 'Replay from start' : 'Play');
    const pacingTooltip = pacingMode === 'calendar'
        ? 'Calendar time: steady days per second (click for Events)'
        : 'Event step: even pace per milestone, skipping quiet gaps (click for Calendar)';

    return (
        <div className={styles.replayBar} role="region" aria-label="Fractal growth replay">
            <div className={styles.topRow}>
                <div className={styles.transportGroup}>
                    <Tooltip label={playTooltip} portal>
                        <Button
                            variant="primary"
                            size="xs"
                            className={styles.iconBtn}
                            onClick={onTogglePlay}
                            aria-label={isPlaying ? 'Pause replay' : 'Play replay'}
                        >
                            {isPlaying ? '❚❚' : '▶'}
                        </Button>
                    </Tooltip>
                    <Tooltip label="Restart from beginning" portal>
                        <Button
                            variant="secondary"
                            size="xs"
                            className={styles.iconBtn}
                            onClick={onRestart}
                            aria-label="Restart replay"
                        >
                            ↺
                        </Button>
                    </Tooltip>
                </div>

                <div className={styles.readoutGroup}>
                    <span className={styles.dateLabel}>{formatReplayDate(currentTime)}</span>
                    <span className={styles.metaDivider}>·</span>
                    <span className={styles.countsLabel}>
                        {visibleCount}/{totalCount} goals · {completedCount} completed
                    </span>
                </div>

                <div className={styles.controlsGroup}>
                    <Tooltip label={`Playback speed (click for ${nextSpeed}x)`} portal>
                        <Button
                            variant="secondary"
                            size="xs"
                            className={styles.modeBtn}
                            onClick={onCycleSpeed}
                            aria-label={`Playback speed ${speed}x`}
                        >
                            {speed}x
                        </Button>
                    </Tooltip>
                    <Tooltip label={pacingTooltip} portal>
                        <Button
                            variant="secondary"
                            size="xs"
                            className={styles.modeBtn}
                            onClick={onTogglePacingMode}
                        >
                            {pacingMode === 'calendar' ? 'Calendar' : 'Events'}
                        </Button>
                    </Tooltip>
                    <Tooltip label="Exit replay (Esc)" portal>
                        <CloseButton
                            size={15}
                            buttonSize="sm"
                            onClick={onClose}
                            aria-label="Exit replay"
                        />
                    </Tooltip>
                </div>
            </div>

            <div className={styles.scrubberWrap}>
                <div className={styles.ticksTrack} aria-hidden="true">
                    {ticks.map((tick) => (
                        <span
                            key={tick.key}
                            className={`${styles.tick} ${tick.kind === 'completed' ? styles.tickCompleted : styles.tickCreated}`}
                            style={{ left: `${tick.pct}%` }} /* one-off: dynamic tick percent */
                        />
                    ))}
                </div>
                <Input
                    unstyled
                    type="range"
                    min={0}
                    max={1000}
                    step={1}
                    value={Math.round(progress * 1000)}
                    onChange={(event) => onScrub(Number(event.target.value) / 1000)}
                    className={styles.slider}
                    aria-label="Replay timeline"
                />
            </div>
        </div>
    );
}
