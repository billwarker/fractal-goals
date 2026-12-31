import { useEffect, useLayoutEffect, useRef } from 'react';

import BodyPortal from '../layout/BodyPortal';
import { edgeStatsLines } from './flowTreeTimeStats';

const GUTTER = 8;

/**
 * An edge's details: the child's activity time, its share of its siblings' and its last activity. Shown at
 * the pointer while hovering an edge or its share label, or pinned by a tap or click until the next tap
 * elsewhere or Escape (FlowTree.jsx). The iPhone shows the same lines in FlowTreeEdgeStatsCard.
 */
export default function FlowTreeEdgeStats({ timeShare, anchor, pinned, onClose }) {
    const ref = useRef(null);

    // Keep the card on screen: under the anchor, flipped above it near the bottom, clamped at the sides.
    // Placed before paint, so it never shows at the corner first.
    useLayoutEffect(() => {
        const card = ref.current;
        if (!card || !anchor) return;
        const { width, height } = card.getBoundingClientRect();
        const left = Math.min(Math.max(GUTTER, anchor.x - width / 2), window.innerWidth - width - GUTTER);
        const below = anchor.y + GUTTER;
        const top = below + height > window.innerHeight - GUTTER ? Math.max(GUTTER, anchor.y - height - GUTTER * 3) : below;
        card.style.left = `${left}px`;
        card.style.top = `${top}px`;
    }, [anchor, timeShare]);

    useEffect(() => {
        if (!pinned) return undefined;
        const onKeyDown = (event) => {
            if (event.key === 'Escape') onClose();
        };
        const onPointerDown = (event) => {
            if (!ref.current?.contains(event.target)) onClose();
        };
        window.addEventListener('keydown', onKeyDown);
        // Next tick, so the tap that pinned the card doesn't close it.
        const timer = window.setTimeout(() => window.addEventListener('pointerdown', onPointerDown), 0);
        return () => {
            window.clearTimeout(timer);
            window.removeEventListener('keydown', onKeyDown);
            window.removeEventListener('pointerdown', onPointerDown);
        };
    }, [onClose, pinned]);

    if (!timeShare || !anchor) return null;
    const lines = edgeStatsLines(timeShare);
    return (
        <BodyPortal>
            <div
                ref={ref}
                className="flowtree-edge-stats"
                role="tooltip"
                aria-label={`${lines.title} activity time`}
                data-parity-surface="dropdown"
            >
                <div className="flowtree-edge-stats-title">{lines.title}</div>
                <div>{lines.time}</div>
                <div>{lines.share}</div>
                <div className="flowtree-edge-stats-muted">{lines.last}</div>
            </div>
        </BodyPortal>
    );
}
