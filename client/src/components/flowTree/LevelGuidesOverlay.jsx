import { useMemo, useState } from 'react';

import { useGoalLevels } from '../../contexts/GoalLevelsContext';

const DEFAULT_LEVEL_LABELS = ['Ultimate', 'Long Term', 'Mid Term', 'Short Term', 'Immediate'];
const RADIAL_LABEL_ANGLE = -Math.PI * 0.28;

export default function LevelGuidesOverlay({ guides = null, viewport }) {
    const { goalLevels } = useGoalLevels();
    const [hoveredDepth, setHoveredDepth] = useState(null);

    const levelLabelsByRank = useMemo(() => {
        if (!Array.isArray(goalLevels) || goalLevels.length === 0) {
            return DEFAULT_LEVEL_LABELS;
        }
        const sorted = [...goalLevels]
            .filter((level) => level?.name && level.name !== 'Completed')
            .sort((a, b) => (a.rank ?? 99) - (b.rank ?? 99));
        if (sorted.length === 0) return DEFAULT_LEVEL_LABELS;
        return sorted.map((level) => level.name);
    }, [goalLevels]);

    if (!guides || !viewport?.zoom) return null;

    const zoom = Math.max(viewport.zoom, 0.08);
    const labelFontSize = Math.min(48, Math.max(9, 10 / zoom));
    const labelOffset = 6 / zoom;
    const getLabel = (rank) => levelLabelsByRank[rank] || DEFAULT_LEVEL_LABELS[rank] || `Level ${rank + 1}`;
    const transform = `translate(${viewport.x} ${viewport.y}) scale(${viewport.zoom})`;

    if (guides.kind === 'radial') {
        const rings = guides.rings || [];
        if (!rings.length) return null;
        const cosA = Math.cos(RADIAL_LABEL_ANGLE);
        const sinA = Math.sin(RADIAL_LABEL_ANGLE);

        return (
            <>
                <svg className="level-guides-overlay" aria-hidden="true" focusable="false">
                    <g transform={transform}>
                        {rings.map(({ depth, radius }) => (
                            <circle
                                key={depth}
                                cx={0}
                                cy={0}
                                r={radius}
                                className={`level-guide-line ${hoveredDepth === depth ? 'level-guide-line-highlighted' : ''}`}
                                vectorEffect="non-scaling-stroke"
                            />
                        ))}
                    </g>
                </svg>
                <svg className="level-guides-labels-overlay" aria-hidden="true" focusable="false">
                    <g transform={transform}>
                        {rings.map(({ depth, levelRank, radius }) => {
                            const rank = levelRank ?? depth;
                            const labelX = (radius + labelOffset) * cosA;
                            const labelY = (radius + labelOffset) * sinA;
                            return (
                                <text
                                    key={depth}
                                    x={labelX}
                                    y={labelY}
                                    className={`level-guide-label ${hoveredDepth === depth ? 'level-guide-label-highlighted' : ''}`}
                                    style={{ fontSize: `${labelFontSize}px` }}
                                    onMouseEnter={() => setHoveredDepth(depth)}
                                    onMouseLeave={() => setHoveredDepth(null)}
                                >
                                    {getLabel(rank)}
                                </text>
                            );
                        })}
                    </g>
                </svg>
            </>
        );
    }

    if (guides.kind === 'horizontal') {
        const lines = guides.lines || [];
        if (!lines.length) return null;
        const padX = Math.max(120, 80 / zoom);
        const x1 = (guides.minX ?? 0) - padX;
        const x2 = (guides.maxX ?? 0) + padX;

        return (
            <>
                <svg className="level-guides-overlay" aria-hidden="true" focusable="false">
                    <g transform={transform}>
                        {lines.map(({ depth, position }) => (
                            <line
                                key={depth}
                                x1={x1}
                                y1={position}
                                x2={x2}
                                y2={position}
                                className={`level-guide-line ${hoveredDepth === depth ? 'level-guide-line-highlighted' : ''}`}
                                vectorEffect="non-scaling-stroke"
                            />
                        ))}
                    </g>
                </svg>
                <svg className="level-guides-labels-overlay" aria-hidden="true" focusable="false">
                    <g transform={transform}>
                        {lines.map(({ depth, levelRank, position }) => {
                            const rank = levelRank ?? depth;
                            return (
                                <text
                                    key={depth}
                                    x={x1}
                                    y={position - labelOffset}
                                    className={`level-guide-label ${hoveredDepth === depth ? 'level-guide-label-highlighted' : ''}`}
                                    style={{ fontSize: `${labelFontSize}px` }}
                                    onMouseEnter={() => setHoveredDepth(depth)}
                                    onMouseLeave={() => setHoveredDepth(null)}
                                >
                                    {getLabel(rank)}
                                </text>
                            );
                        })}
                    </g>
                </svg>
            </>
        );
    }

    if (guides.kind === 'vertical') {
        const lines = guides.lines || [];
        if (!lines.length) return null;
        const padTop = Math.max(24, 18 / zoom);
        const padBottom = Math.max(40, 28 / zoom);
        const y1 = (guides.minY ?? 0) - padTop;
        const y2 = (guides.maxY ?? 0) + padBottom;

        return (
            <>
                <svg className="level-guides-overlay" aria-hidden="true" focusable="false">
                    <g transform={transform}>
                        {lines.map(({ depth, position }) => (
                            <line
                                key={depth}
                                x1={position}
                                y1={y1}
                                x2={position}
                                y2={y2}
                                className={`level-guide-line ${hoveredDepth === depth ? 'level-guide-line-highlighted' : ''}`}
                                vectorEffect="non-scaling-stroke"
                            />
                        ))}
                    </g>
                </svg>
                <svg className="level-guides-labels-overlay" aria-hidden="true" focusable="false">
                    <g transform={transform}>
                        {lines.map(({ depth, levelRank, position }) => {
                            const rank = levelRank ?? depth;
                            const labelY = y1 - labelOffset;
                            return (
                                <text
                                    key={depth}
                                    x={position}
                                    y={labelY}
                                    transform={`rotate(-36 ${position} ${labelY})`}
                                    className={`level-guide-label ${hoveredDepth === depth ? 'level-guide-label-highlighted' : ''}`}
                                    style={{ fontSize: `${labelFontSize}px` }}
                                    onMouseEnter={() => setHoveredDepth(depth)}
                                    onMouseLeave={() => setHoveredDepth(null)}
                                >
                                    {getLabel(rank)}
                                </text>
                            );
                        })}
                    </g>
                </svg>
            </>
        );
    }

    return null;
}
