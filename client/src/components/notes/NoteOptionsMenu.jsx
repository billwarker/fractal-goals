import React, { useId, useRef, useState } from 'react';

import Button from '../atoms/Button';
import DropdownMenu from '../atoms/DropdownMenu';
import styles from './NoteCard.module.css';

/**
 * Note "···" menu. DropdownMenu draws it over the page, so the card keeps its `content-visibility`/paint containment
 * while it is open. Toggling that containment on the card during a click crashed Chrome's renderer.
 */
export default function NoteOptionsMenu({ items, label = 'Note options', className = styles.optionsWrapper }) {
    const [open, setOpen] = useState(false);
    const trigger = useRef(null);
    const menuId = useId();

    return (
        <div className={className}>
            <Button
                unstyled
                ref={trigger}
                type="button"
                className={styles.optionsBtn}
                onClick={(event) => { event.stopPropagation(); setOpen((value) => !value); }}
                title="Options"
                aria-label={label}
                aria-haspopup="menu"
                aria-expanded={open}
                aria-controls={open ? menuId : undefined}
            >
                ···
            </Button>
            <DropdownMenu open={open} onClose={() => setOpen(false)} anchorRef={trigger} minWidth={160} gap={4} unstyled
                id={menuId} className={styles.optionsMenu} aria-label={label}>
                {items.map((item) => (
                    <Button
                        unstyled
                        key={item.label}
                        type="button"
                        role="menuitem"
                        disabled={item.disabled}
                        className={`${styles.optionsMenuItem} ${item.danger ? styles.optionsMenuItemDanger : ''}`}
                        onClick={(event) => { setOpen(false); item.onSelect(event); }}
                    >
                        {item.label}
                    </Button>
                ))}
            </DropdownMenu>
        </div>
    );
}
