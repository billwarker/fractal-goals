import React, { useId, useRef, useState } from 'react';

import { PaperclipIcon } from '../atoms/AppIcons';
import Button from '../atoms/Button';
import DropdownMenu, { DropdownMenuItem } from '../atoms/DropdownMenu';
import { AttachmentFileInput, CloudPicker } from './NoteAttachmentsEditor';
import styles from './AttachMenuButton.module.css';

/**
 * Quick-bar paperclip: one button whose menu offers this device or cloud storage.
 * Pasting or dropping files onto the bar bypasses the menu.
 * `align` is the edge of the button the menu lines up with.
 */
export default function AttachMenuButton({ draft, disabled = false, className = styles.button, align = 'right', onPickerClosed }) {
    const [open, setOpen] = useState(false);
    const [choosing, setChoosing] = useState(false);
    const trigger = useRef(null);
    const fileInput = useRef(null);
    const menuId = useId();

    const blocked = disabled || !draft.canAdd;
    return (
        <span className={styles.attach}>
            <Button
                unstyled
                ref={trigger}
                type="button"
                className={className}
                disabled={blocked}
                aria-label="Attach pictures, video or audio"
                aria-haspopup="menu"
                aria-expanded={open}
                aria-controls={open ? menuId : undefined}
                title={draft.canAdd ? 'Attach pictures, video or audio (you can also paste or drop them)' : 'Up to 8 attachments per note'}
                onClick={() => setOpen((value) => !value)}
            >
                <PaperclipIcon size={20} />
            </Button>
            <DropdownMenu open={open} onClose={() => setOpen(false)} anchorRef={trigger} id={menuId} align={align} aria-label="Attach from">
                <DropdownMenuItem onClick={() => { setOpen(false); fileInput.current?.click(); }}>
                    <span className={styles.item}>
                        <span>From this device</span>
                        {draft.destinationLabel && <span className={styles.detail}>Saved to {draft.destinationLabel}</span>}
                    </span>
                </DropdownMenuItem>
                <DropdownMenuItem onClick={() => { setOpen(false); setChoosing(true); }}>
                    From cloud storage
                </DropdownMenuItem>
            </DropdownMenu>
            <AttachmentFileInput ref={fileInput} draft={draft} />
            {choosing && <CloudPicker draft={draft} onClose={() => { setChoosing(false); onPickerClosed?.(); }} />}
        </span>
    );
}
