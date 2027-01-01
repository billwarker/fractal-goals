import { getGoalNodeId } from '../../utils/goalNodeModel';

const toId = (value) => (value == null ? null : String(value));

// FlowTreeNode draws tree-layout icons at 30px on every viewport, so edges meet at the corner plus 15.
export const TREE_ICON_SIZE = 30;
export const getTreeIconCenter = (node) => ({
    x: node.position.x + (TREE_ICON_SIZE / 2),
    y: node.position.y + (TREE_ICON_SIZE / 2),
});

// Mirrors .sequenceStepNumber in FlowTree.module.css: 16px tall, at least 16px wide, 6px left of the icon.
const SEQUENCE_BADGE_GAP = 6;
const SEQUENCE_BADGE_HEIGHT = 16;
// Tree-layout icons are 30px on every viewport, so the badge centre doesn't depend on isMobile.
export const getSequenceBadgeBox = (node) => {
    const label = String(node.data?.sequencePosition ?? '');
    const width = Math.max(SEQUENCE_BADGE_HEIGHT, 8 + (label.length * 6));
    const isRightSideBadge = node.data?.radialLabelAlign === 'left';
    return {
        x: isRightSideBadge
            ? node.position.x + TREE_ICON_SIZE + SEQUENCE_BADGE_GAP + (width / 2)
            : node.position.x - SEQUENCE_BADGE_GAP - (width / 2),
        y: getTreeIconCenter(node).y,
        halfWidth: width / 2,
        halfHeight: SEQUENCE_BADGE_HEIGHT / 2,
    };
};

/** Dashed arrows between consecutive visible steps of each sequence (not used for layout). */
export const buildSequenceEdges = (orderedChildren, visibleNodeIds) => {
    const byTrack = new Map();
    orderedChildren.forEach((child) => {
        const trackId = toId(child.sequence_track_id ?? child.attributes?.sequence_track_id);
        const childId = toId(getGoalNodeId(child));
        if (trackId && childId && visibleNodeIds.has(childId)) byTrack.set(trackId, [...(byTrack.get(trackId) || []), child]);
    });
    return [...byTrack.values()].flatMap((steps) => steps.slice(1).map((step, index) => {
        const source = toId(getGoalNodeId(steps[index]));
        const target = toId(getGoalNodeId(step));
        return {
            id: `sequence-${source}-${target}`,
            source,
            target,
            type: 'sequence',
            className: 'sequence-edge',
            data: { sequence: true },
        };
    }));
};
