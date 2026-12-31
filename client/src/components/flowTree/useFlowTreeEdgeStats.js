import { useCallback, useMemo, useState } from 'react';

/**
 * The FlowTree's edge details (planning/inheritance-and-flowtree-time-2026-12.md): hovering an edge's share
 * point shows them beneath it; a click or tap pins them until the next tap elsewhere or Escape. Returns the
 * context the share points use, React Flow's pane handler, and what FlowTreeEdgeStats shows.
 */
export default function useFlowTreeEdgeStats(edges) {
    const [edgeStats, setEdgeStats] = useState(null);
    const show = useCallback((edgeId, anchor, { pinned = false } = {}) => {
        setEdgeStats((current) => (current?.pinned && !pinned && current.edgeId !== edgeId ? current : { edgeId, anchor, pinned }));
    }, []);
    const hide = useCallback((edgeId) => {
        setEdgeStats((current) => (current && !current.pinned && current.edgeId === edgeId ? null : current));
    }, []);
    const close = useCallback(() => setEdgeStats(null), []);
    const context = useMemo(() => ({ show, hide, showLabels: true }), [hide, show]);
    return {
        context,
        handlers: { onPaneClick: close },
        card: {
            timeShare: edgeStats ? edges.find((edge) => edge.id === edgeStats.edgeId)?.data?.timeShare : null,
            anchor: edgeStats?.anchor,
            pinned: Boolean(edgeStats?.pinned),
            onClose: close,
        },
    };
}
