import React, { useState } from 'react';
import PropTypes from 'prop-types';

import Button from '../atoms/Button';
import Tooltip from '../atoms/Tooltip';
import DisclosureButton from '../atoms/DisclosureButton';
import EditIcon from '../atoms/EditIcon';
import TrashIcon from '../atoms/TrashIcon';
import DeleteConfirmModal from '../modals/DeleteConfirmModal';
import { formatLiteralDate } from '../../utils/dateUtils';
import LoadingState from '../common/LoadingState';
import BlockHeaderStats from './blocks/BlockHeaderStats';
import ProgramStatusBadge from './ProgramStatusBadge';
import styles from './ProgramBlocksPanel.module.css';

const SHORT_DATE = { year: undefined, month: 'short', day: 'numeric' };
// Finished and future blocks start as a name-and-dates line so the active block stands out.
const COLLAPSED_BY_DEFAULT = new Set(['completed', 'upcoming']);

const CONTROLS = 'button, a, input, [role="button"]';

function BlockSummary({ card, readOnly, onEditBlock, onDeleteBlock }) {
    const titleId = `side-block-${card.id}`;
    const statsId = `side-block-stats-${card.id}`;
    const [expanded, setExpanded] = useState(() => !COLLAPSED_BY_DEFAULT.has(card.status));
    const weekText = card.weekCount
        ? (card.currentWeekIndex
            ? ` · Week ${card.currentWeekIndex} of ${card.weekCount}`
            : ` · ${card.weekCount} ${card.weekCount === 1 ? 'week' : 'weeks'}`)
        : '';
    // Any empty space opens a collapsed card; only the chevron, which is also the keyboard's way in, closes it.
    // A portalled tooltip's clicks bubble here without landing on the card, and selecting text isn't a click on it.
    const openFromCard = (event) => {
        if (!event.currentTarget.contains(event.target) || event.target.closest(CONTROLS)) return;
        if (window.getSelection?.()?.toString()) return;
        setExpanded(true);
    };
    return (
        <li
            className={`${styles.block} ${expanded ? '' : styles.collapsed}`.trim()}
            style={{ '--block-color': card.color }}
            onClick={expanded ? undefined : openFromCard}
        >
            <article aria-labelledby={titleId}>
                <header className={styles.blockHeader}>
                    <h3 id={titleId}>{card.name}</h3>
                    {card.status ? <ProgramStatusBadge status={card.status} /> : null}
                    <span className={styles.blockActions}>
                        <DisclosureButton
                            expanded={expanded}
                            className={styles.disclosure}
                            onClick={() => setExpanded((open) => !open)}
                            aria-controls={statsId}
                            aria-label={`${expanded ? 'Collapse' : 'Expand'} ${card.name}`}
                        />
                        {readOnly ? null : (
                            <>
                                <Tooltip label="Edit block" portal>
                                    <Button unstyled type="button" className={styles.iconButton} onClick={() => onEditBlock(card.block)} aria-label={`Edit ${card.name}`}>
                                        <EditIcon size={13} />
                                    </Button>
                                </Tooltip>
                                <Tooltip label="Delete block" portal>
                                    <Button unstyled type="button" className={`${styles.iconButton} ${styles.iconButtonDanger}`} onClick={() => onDeleteBlock(card.block)} aria-label={`Delete ${card.name}`}>
                                        <TrashIcon size={13} />
                                    </Button>
                                </Tooltip>
                            </>
                        )}
                    </span>
                </header>
                <p className={styles.meta}>
                    {card.startDate ? `${formatLiteralDate(card.startDate, SHORT_DATE)} – ${formatLiteralDate(card.endDate, SHORT_DATE)}` : 'Undated'}
                    {weekText}
                </p>

                <div id={statsId} hidden={!expanded}>
                    <BlockHeaderStats card={card} />
                </div>

            </article>
        </li>
    );
}

/**
 * The calendar side pane's Blocks section: each block's program days by status,
 * consistency, the program goals due in it, and its longest streak, plus edit and delete
 * controls. Completed and upcoming blocks start collapsed to their name and dates. Program days belong to the program and are managed on the Days tab.
 */
export default function ProgramBlocksPanel({
    cards = [], loading = false, error = null, readOnly = false,
    onEditBlock, onDeleteBlock,
}) {
    const [blockToDelete, setBlockToDelete] = useState(null);

    if (error) return <p className={styles.state} role="alert">Block results could not be loaded. Try again shortly.</p>;
    if (loading && !cards.length) return <LoadingState label="Loading blocks…" />;
    if (!cards.length) return <p className={styles.state}>This program has no blocks yet. Use New block below, or select dates on the calendar.</p>;

    return (
        <>
            <ul className={styles.blocks} aria-label="Blocks">
                {cards.map((card) => (
                    <BlockSummary
                        key={card.id}
                        card={card}
                        readOnly={readOnly}
                        onEditBlock={onEditBlock}
                        onDeleteBlock={setBlockToDelete}
                    />
                ))}
            </ul>
            <DeleteConfirmModal
                isOpen={Boolean(blockToDelete)}
                onClose={() => setBlockToDelete(null)}
                onConfirm={() => {
                    onDeleteBlock?.(blockToDelete.id);
                    setBlockToDelete(null);
                }}
                title="Delete Block"
                message={`Are you sure you want to delete "${blockToDelete?.name}"? This action cannot be undone.`}
                requireMatchingText="delete"
            />
        </>
    );
}

ProgramBlocksPanel.propTypes = {
    cards: PropTypes.array,
    loading: PropTypes.bool,
    error: PropTypes.oneOfType([PropTypes.object, PropTypes.bool]),
    readOnly: PropTypes.bool,
    onEditBlock: PropTypes.func,
    onDeleteBlock: PropTypes.func,
};
