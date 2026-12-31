import React from 'react';
import { render, screen } from '@testing-library/react';

import Badge from '../Badge';
import Button from '../Button';
import CloseButton from '../CloseButton';
import DisclosureButton from '../DisclosureButton';
import DropdownMenu, { DropdownMenuItem } from '../DropdownMenu';
import IconButton from '../IconButton';
import Input from '../Input';
import Radio from '../Radio';
import RemoveButton from '../RemoveButton';
import Select from '../Select';
import Spinner from '../Spinner';
import Tooltip from '../Tooltip';
import LoadingState from '../../common/LoadingState';

describe('standardization atoms', () => {
    it('renders accessible icon-only controls', () => {
        render(
            <>
                <IconButton aria-label="Open menu">⋮</IconButton>
                <CloseButton aria-label="Close dialog" />
                <RemoveButton aria-label="Remove activity" />
            </>
        );

        expect(screen.getByRole('button', { name: 'Open menu' })).toBeInTheDocument();
        expect(screen.getByRole('button', { name: 'Close dialog' })).toBeInTheDocument();
        expect(screen.getByRole('button', { name: 'Remove activity' })).toBeInTheDocument();
    });

    it('renders badges with variant and sizing classes', () => {
        render(<Badge variant="success" size="sm" pill={false}>Ready</Badge>);

        const badge = screen.getByText('Ready');
        expect(badge.className).toContain('success');
        expect(badge.className).toContain('sm');
        expect(badge.className).not.toContain('pill');
    });

    it('uses the shared spinner in loading states', async () => {
        render(
            <>
                <Spinner label="Fetching" />
                <LoadingState label="Loading session data..." />
            </>
        );

        expect(screen.getByRole('status', { name: 'Fetching' })).toBeInTheDocument();
        expect(await screen.findByText('Loading session data...')).toBeInTheDocument();
    });

    it('renders a labeled radio control', () => {
        render(<Radio name="mode" label="Tree layout" value="tree" />);

        expect(screen.getByRole('radio', { name: 'Tree layout' })).toBeInTheDocument();
    });

    it('adds tooltip text and connects it to the trigger', () => {
        render(
            <Tooltip label="Save changes">
                <IconButton aria-label="Save">S</IconButton>
            </Tooltip>
        );

        const trigger = screen.getByRole('button', { name: 'Save' });
        const tooltip = screen.getByRole('tooltip');

        expect(tooltip).toHaveTextContent('Save changes');
        expect(trigger.getAttribute('aria-describedby')).toBe(tooltip.id);
    });

    it('renders disclosure controls with expanded state', () => {
        render(<DisclosureButton expanded={true} aria-label="Hide details" />);

        const trigger = screen.getByRole('button', { name: 'Hide details' });
        expect(trigger).toHaveAttribute('aria-expanded', 'true');
    });

    it('renders shared dropdown menu items with danger affordances', () => {
        render(
            <DropdownMenu open onClose={() => {}} anchorPoint={{ x: 0, y: 0 }} aria-label="Activity options">
                <DropdownMenuItem>Duplicate instance</DropdownMenuItem>
                <DropdownMenuItem danger>Delete from session</DropdownMenuItem>
            </DropdownMenu>
        );

        expect(screen.getByRole('menu', { name: 'Activity options' })).toBeInTheDocument();
        expect(screen.getByRole('menuitem', { name: 'Duplicate instance' })).toBeInTheDocument();
        expect(screen.getByRole('menuitem', { name: 'Delete from session' }).className).toContain('danger');
    });

    it('renders Button xs, link, dangerOutline, and chip variants', () => {
        render(
            <>
                <Button variant="secondary" size="xs">Compact</Button>
                <Button variant="link" size="sm">View plan</Button>
                <Button variant="dangerOutline" size="sm">Remove</Button>
                <Button variant="chip" size="sm" active>Active filter</Button>
                <Button variant="chip" size="sm">Idle filter</Button>
            </>
        );

        expect(screen.getByRole('button', { name: 'Compact' }).className).toContain('xs');
        expect(screen.getByRole('button', { name: 'View plan' }).className).toContain('link');
        expect(screen.getByRole('button', { name: 'Remove' }).className).toContain('dangerOutline');
        const activeChip = screen.getByRole('button', { name: 'Active filter' });
        expect(activeChip.className).toContain('chip');
        expect(activeChip.className).toContain('active');
        expect(activeChip).toHaveAttribute('aria-pressed', 'true');
        expect(screen.getByRole('button', { name: 'Idle filter' })).toHaveAttribute('aria-pressed', 'false');
    });

    it('renders compact and bare Input and Select controls', () => {
        const { container } = render(
            <>
                <Input aria-label="Metric value" size="sm" bare defaultValue="120" />
                <Select aria-label="Sort order" size="sm" bare defaultValue="newest">
                    <option value="newest">Newest</option>
                </Select>
            </>
        );

        const input = screen.getByRole('textbox', { name: 'Metric value' });
        const select = screen.getByRole('combobox', { name: 'Sort order' });
        expect(input.className).toContain('inputSm');
        expect(select.className).toContain('inputSm');
        expect(container.querySelectorAll('[class*="bare"]')).toHaveLength(2);
    });
});
