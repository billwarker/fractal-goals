import React, { useRef, useState } from 'react';

import DropdownMenu, { DropdownMenuItem } from '../atoms/DropdownMenu';
import HeaderButton from '../layout/HeaderButton';
import styles from './ManageActivitiesCreateMenu.module.css';


const CREATE_OPTIONS = [
    {
        key: 'activity',
        label: 'Activity',
        description: 'Create a reusable activity definition.',
    },
    {
        key: 'group',
        label: 'Activity Group',
        description: 'Organize activities and circuits.',
    },
    {
        key: 'circuit',
        label: 'Activity Circuit',
        description: 'Repeat an ordered sequence of activities.',
    },
];

export default function ManageActivitiesCreateMenu({
    onCreateActivity,
    onCreateGroup,
    onCreateCircuit,
    triggerClassName = '',
}) {
    const [isOpen, setIsOpen] = useState(false);
    const triggerRef = useRef(null);

    const handlers = {
        activity: onCreateActivity,
        group: onCreateGroup,
        circuit: onCreateCircuit,
    };

    const selectOption = (key) => {
        setIsOpen(false);
        handlers[key]?.();
    };

    const toggleMenu = () => setIsOpen((open) => !open);

    const menu = (
        <DropdownMenu
            open={isOpen}
            onClose={() => setIsOpen(false)}
            anchorRef={triggerRef}
            width={280}
            aria-label="Create"
        >
            {CREATE_OPTIONS.map((option) => (
                <DropdownMenuItem
                    key={option.key}
                    aria-label={option.label}
                    onClick={() => selectOption(option.key)}
                >
                    <span className={styles.optionCopy}>
                        <strong>{option.label}</strong>
                        <span>{option.description}</span>
                    </span>
                </DropdownMenuItem>
            ))}
        </DropdownMenu>
    );

    return (
        <div className={styles.container}>
            <HeaderButton
                ref={triggerRef}
                variant="primary"
                className={triggerClassName}
                onClick={toggleMenu}
                aria-haspopup="menu"
                aria-expanded={isOpen}
            >
                <span aria-hidden="true">+</span>
                Create
                <span className={styles.chevron} aria-hidden="true">▾</span>
            </HeaderButton>
            {menu}
        </div>
    );
}
