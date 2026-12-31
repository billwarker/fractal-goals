import React from 'react';

import { ArchiveIcon, ArchiveRestoreIcon, MergeIcon } from '../atoms/AppIcons';
import IconButton from '../atoms/IconButton';
import Tooltip from '../atoms/Tooltip';
import TrashIcon from '../atoms/TrashIcon';
import ReorderButtons from '../common/ReorderButtons';
import styles from './ManageActivityTagsModal.module.css';

/** One of Manage Activity Tags' icon actions: a small subtle IconButton with its tooltip. */
function TagAction({ tooltip, className = styles.iconActionBtn, children, ...props }) {
    return (
        <Tooltip label={tooltip} portal>
            <IconButton variant="subtle" size="sm" className={className} {...props}>{children}</IconButton>
        </Tooltip>
    );
}

/** A tag group's header actions: move it up or down, or delete it. */
export function TagGroupActions({ label, isFirst, isLast, onMove, onDelete }) {
    return (
        <div className={styles.actions}>
            <ReorderButtons
                labels={[`Move ${label} earlier`, `Move ${label} later`]}
                tooltips={['Move tag group up', 'Move tag group down']}
                buttonClassName={styles.iconActionBtn}
                isFirst={isFirst}
                isLast={isLast}
                onMove={onMove}
            />
            <TagAction tooltip="Delete tag group" aria-label={`Delete tag group ${label}`} className={styles.trashBtn} onClick={onDelete}>
                <TrashIcon size={13} />
            </TagAction>
        </div>
    );
}

/** A tag row's actions: restore or archive it, merge it, move it, or delete it. */
export function TagRowActions({ tag, isFirst, isLast, onRestore, onMerge, onArchive, onMove, onDelete }) {
    return (
        <div className={styles.rowActions}>
            <div className={styles.rowSecondaryActions}>
                {tag.archived ? (
                    <TagAction tooltip="Restore tag" aria-label={`Restore ${tag.name}`} onClick={onRestore}>
                        <ArchiveRestoreIcon size={14} />
                    </TagAction>
                ) : null}
                <TagAction tooltip="Merge into another tag" aria-label={`Merge ${tag.name} into another tag`} onClick={onMerge}>
                    <MergeIcon size={14} />
                </TagAction>
                {!tag.archived ? (
                    <TagAction tooltip="Archive tag" aria-label={`Archive ${tag.name}`} onClick={onArchive}>
                        <ArchiveIcon size={14} />
                    </TagAction>
                ) : null}
            </div>
            <div className={styles.rowOrderActions}>
                <ReorderButtons
                    labels={[`Move ${tag.name} earlier`, `Move ${tag.name} later`]}
                    tooltips={['Move tag up', 'Move tag down']}
                    buttonClassName={styles.iconActionBtn}
                    isFirst={isFirst}
                    isLast={isLast}
                    onMove={onMove}
                />
                <TagAction tooltip="Delete tag" aria-label={`Delete ${tag.name}`} className={styles.trashBtn} onClick={onDelete}>
                    <TrashIcon size={13} />
                </TagAction>
            </div>
        </div>
    );
}
