import React from 'react';

import Button from '../atoms/Button';
import DropdownMenu from '../atoms/DropdownMenu';
import { listWidgetDefinitions } from './widgetRegistry';

/**
 * Dropdown anchored at a grid cell (in configure mode) for adding a widget at
 * that position.
 */
export default function AddWidgetMenu({ position, onSelect, onClose, onPreviewChange }) {
    const close = () => {
        onPreviewChange?.(null);
        onClose?.();
    };

    return (
        <DropdownMenu
            open
            onClose={close}
            anchorPoint={{ x: position?.x || 0, y: position?.y || 0 }}
            align="left"
            width={220}
            gap={0}
            unstyled
            className="surface-add-widget-menu"
            aria-label="Add widget"
        >
            <div className="surface-add-widget-menu-title">Add widget</div>
            {listWidgetDefinitions().map((def) => (
                <Button unstyled
                    key={def.type}
                    type="button"
                    role="menuitem"
                    className="surface-add-widget-menu-item"
                    onMouseEnter={() => onPreviewChange?.(def.type)}
                    onFocus={() => onPreviewChange?.(def.type)}
                    onMouseLeave={() => onPreviewChange?.(null)}
                    onBlur={() => onPreviewChange?.(null)}
                    onClick={() => onSelect?.(def.type)}
                >
                    <span className="surface-add-widget-menu-item-name">{def.name}</span>
                    <span className="surface-add-widget-menu-item-desc">{def.description}</span>
                </Button>
            ))}
        </DropdownMenu>
    );
}
