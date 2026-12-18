import { createContext, useContext } from 'react';
import { BaseEdge, EdgeLabelRenderer, getSmoothStepPath } from 'reactflow';

import Button from '../atoms/Button';
import { formatShare, showsShareLabel } from './flowTreeTimeStats';

/**
 * Opens and closes the edge details (FlowTree.jsx): { show(edgeId, anchor), hide(edgeId), showLabels }.
 * Labels render outside the edge's SVG group, so they reach FlowTree through context, not React Flow's handlers.
 */
export const FlowTreeEdgeStatsContext = createContext(null);

/** Where a hierarchy step edge leaves the parent's trunk: the first point of its path on the child's row. */
function junctionPoint(path, targetX, targetY) {
    const numbers = (path.match(/-?\d+(?:\.\d+)?/g) || []).map(Number);
    for (let index = 0; index + 1 < numbers.length; index += 2) {
        if (numbers[index + 1] === targetY) return { x: numbers[index], y: targetY };
    }
    return { x: targetX, y: targetY };
}

/**
 * The child's share of its siblings' time beside a point on its edge (the middle of a tree line, the
 * junction with the parent's trunk in the hierarchy). The point and its number open the edge details; the
 * edge itself takes no pointer.
 */
function ShareLabel({ id, timeShare, x, y, placement, color }) {
    const stats = useContext(FlowTreeEdgeStatsContext);
    if (!stats?.showLabels || !showsShareLabel(timeShare)) return null;
    const anchor = (event) => {
        const rect = event.currentTarget.getBoundingClientRect();
        return { x: rect.left + rect.width / 2, y: rect.bottom };
    };
    return (
        <EdgeLabelRenderer>
            <Button
                unstyled
                className={`flowtree-edge-share flowtree-edge-share--${placement} nodrag nopan`}
                style={{ /* one-off: React Flow places edge labels by an inline transform */
                    transform: `translate(-50%, -50%) translate(${x}px, ${y}px)`,
                    // The dot takes its edge's colour (plain, completed or the active branch).
                    ...(color ? { '--flowtree-share-point': color } : {}),
                }}
                aria-label={`Time split for ${timeShare.childName}: ${formatShare(timeShare.share)} of ${timeShare.parentName}'s activity time`}
                onMouseEnter={(event) => stats.show(id, anchor(event))}
                onMouseLeave={() => stats.hide(id)}
                onFocus={(event) => stats.show(id, anchor(event))}
                onBlur={() => stats.hide(id)}
                onClick={(event) => {
                    event.stopPropagation();
                    stats.show(id, anchor(event), { pinned: true });
                }}
            >
                <span className="flowtree-edge-share-point" aria-hidden="true" />
                <span className="flowtree-edge-share-value" aria-hidden="true">{formatShare(timeShare.share)}</span>
            </Button>
        </EdgeLabelRenderer>
    );
}

/** Custom React Flow edges for the goal flow tree. */
function TreeCenterEdge({ id, data, style, className }) {
    const source = data?.sourceCenter;
    const target = data?.targetCenter;
    if (!source || !target) return null;

    return (
        <>
            <BaseEdge
                path={`M ${source.x} ${source.y} L ${target.x} ${target.y}`}
                style={style}
                className={className}
                interactionWidth={0}
            />
            {data?.timeShare && (
                <ShareLabel id={id} timeShare={data.timeShare} placement={target.x < source.x ? 'left' : 'right'}
                    color={style?.stroke} x={(source.x + target.x) / 2} y={(source.y + target.y) / 2} />
            )}
        </>
    );
}

/** Hierarchy view's square connector (React Flow's `step`), its share where it leaves the parent's trunk. */
function HierarchyStepEdge({ id, data, style, className, sourceX, sourceY, targetX, targetY, sourcePosition, targetPosition }) {
    const [path] = getSmoothStepPath({ sourceX, sourceY, targetX, targetY, sourcePosition, targetPosition, borderRadius: 0 });
    const junction = junctionPoint(path, targetX, targetY);
    return (
        <>
            <BaseEdge path={path} style={style} className={className} interactionWidth={0} />
            {data?.timeShare && (
                <ShareLabel id={id} timeShare={data.timeShare} placement="junction" color={style?.stroke}
                    x={junction.x} y={junction.y} />
            )}
        </>
    );
}

/** A sequence arrow between sibling icons, arcing above the row, clear of the labels beside and below them. */
// Distance from a badge's centre to its border along a unit direction.
const badgeEdgeDistance = (box, ux, uy) => Math.min(
    ux ? box.halfWidth / Math.abs(ux) : Infinity,
    uy ? box.halfHeight / Math.abs(uy) : Infinity,
);

/** A straight dashed arrow from one step's number badge to the next's, drawn beneath node text. */
function SequenceEdge({ data, style, className, markerEnd }) {
    const source = data?.sourceBox;
    const target = data?.targetBox;
    if (!source || !target) return null;
    const dx = target.x - source.x;
    const dy = target.y - source.y;
    const length = Math.hypot(dx, dy) || 1;
    const ux = dx / length;
    const uy = dy / length;
    const start = badgeEdgeDistance(source, ux, uy);
    // The arrowhead's tip sits at the path end, so ending on the border makes it touch the badge.
    const end = badgeEdgeDistance(target, ux, uy);
    return (
        <BaseEdge
            path={`M ${source.x + ux * start} ${source.y + uy * start} L ${target.x - ux * end} ${target.y - uy * end}`}
            style={style}
            className={className}
            markerEnd={markerEnd}
        />
    );
}

export const flowTreeEdgeTypes = {
    treeCenter: TreeCenterEdge,
    hierarchyStep: HierarchyStepEdge,
    sequence: SequenceEdge,
};
