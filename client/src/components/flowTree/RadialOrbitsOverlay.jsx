import { useMemo } from 'react';

import { useGoalLevels } from '../../contexts/GoalLevelsContext';

const DEFAULT_RING_LABELS = ['Ultimate', 'Long Term', 'Mid Term', 'Short Term', 'Immediate'];
const LABEL_ANGLE = -Math.PI * 0.28;

export default function RadialOrbitsOverlay({ rings = [], viewport }) {
    const { goalLevels } = useGoalLevels();

    const levelLabelsByDepth = useMemo(() => {
        if (!Array.isArray(goalLevels) || goalLevels.length === 0) {
            return DEFAULT_RING_LABELS;
        }
        const sorted = [...goalLevels]
            .filter((level) => level?.name && level.name !== 'Completed')
            .sort((a, b) => (a.rank ?? 99) - (b.rank ?? 99));
        if (sorted.length === 0) return DEFAULT_RING_LABELS;
        return sorted.map((level) => level.name);
    }, [goalLevels]);

    if (!rings.length || !viewport?.zoom) return null;

    const zoom = Math.max(viewport.zoom, 0.08);
    const labelFontSize = Math.min(48, Math.max(9, 10 / zoom));
    const labelOffset = 6 / zoom;
    const cosA = Math.cos(LABEL_ANGLE);
    const sinA = Math.sin(LABEL_ANGLE);

    return (
        <svg
            className="radial-orbits-overlay"
            aria-hidden="true"
            focusable="false"
        >
            <g transform={`translate(${viewport.x} ${viewport.y}) scale(${viewport.zoom})`}>
                {rings.map(({ depth, levelRank, radius }) => {
                    const rank = levelRank ?? depth;
                    const label = levelLabelsByDepth[rank] || DEFAULT_RING_LABELS[rank] || `Level ${rank + 1}`;
                    const labelX = (radius + labelOffset) * cosA;
                    const labelY = (radius + labelOffset) * sinA;
                    return (
                        <g key={depth}>
                            <circle
                                cx={0}
                                cy={0}
                                r={radius}
                                className="radial-orbit-ring"
                                vectorEffect="non-scaling-stroke"
                            />
                            <text
                                x={labelX}
                                y={labelY}
                                className="radial-orbit-label"
                                style={{ fontSize: `${labelFontSize}px` }}
                            >
                                {label}
                            </text>
                        </g>
                    );
                })}
            </g>
        </svg>
    );
}
