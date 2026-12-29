import { fireEvent, render, screen } from '@testing-library/react';
import { useRef, useState } from 'react';

import DropdownMenu, { DropdownMenuItem } from '../DropdownMenu';

function Host({ onHostClick, children, ...props }) {
    const [open, setOpen] = useState(false);
    const trigger = useRef(null);
    return (
        <div data-testid="pane" style={{ overflow: 'hidden' }} onClick={onHostClick}>
            <button ref={trigger} type="button" onClick={(event) => { event.stopPropagation(); setOpen(!open); }}>Options</button>
            <DropdownMenu open={open} onClose={() => setOpen(false)} anchorRef={trigger} aria-label="Options" {...props}>
                {children || <>
                    <DropdownMenuItem disabled>Locked</DropdownMenuItem>
                    <DropdownMenuItem>Edit</DropdownMenuItem>
                    <DropdownMenuItem>Delete</DropdownMenuItem>
                </>}
            </DropdownMenu>
        </div>
    );
}

const openMenu = (props) => {
    render(<Host {...props} />);
    fireEvent.click(screen.getByRole('button', { name: 'Options' }));
    return screen.getByRole('menu');
};
const item = (name) => screen.getByRole('menuitem', { name });

describe('DropdownMenu', () => {
    afterEach(() => vi.restoreAllMocks());

    it('draws outside the pane it belongs to, so the pane cannot clip it', () => {
        expect(screen.queryByRole('menu')).toBeNull();
        const menu = openMenu();
        expect(screen.getByTestId('pane')).not.toContainElement(menu);
        expect(menu.style.position).toBe('fixed');
    });

    it('stays on the screen when its trigger is at an edge', () => {
        vi.spyOn(HTMLElement.prototype, 'offsetHeight', 'get').mockReturnValue(120);
        vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function measure() {
            const top = window.innerHeight - 30;
            return this.tagName === 'BUTTON'
                ? { left: 0, right: 20, width: 20, top, bottom: top + 20 }
                : { left: 0, right: 200, width: 200, top: 0, bottom: 120 };
        });
        const menu = openMenu();
        expect(menu.style.left).toBe('8px');
        expect(parseFloat(menu.style.top) + 120).toBeLessThanOrEqual(window.innerHeight - 30);
    });

    it('focuses the first choice, and the arrow keys go round the ones that can be chosen', () => {
        openMenu();
        expect(item('Edit')).toHaveFocus();
        fireEvent.keyDown(document.activeElement, { key: 'ArrowUp' });
        expect(item('Delete')).toHaveFocus();
        fireEvent.keyDown(document.activeElement, { key: 'ArrowDown' });
        expect(item('Edit')).toHaveFocus();
    });

    it('jumps to the ends with Home and End, past choices that only say they are unavailable', () => {
        openMenu({ children: [
            <DropdownMenuItem key="a" aria-disabled="true">Not yet</DropdownMenuItem>,
            <DropdownMenuItem key="b">First</DropdownMenuItem>,
            <DropdownMenuItem key="c" role="menuitemradio" aria-checked="false">Middle</DropdownMenuItem>,
            <DropdownMenuItem key="d">Last</DropdownMenuItem>,
        ] });
        expect(item('First')).toHaveFocus();
        fireEvent.keyDown(document.activeElement, { key: 'End' });
        expect(item('Last')).toHaveFocus();
        fireEvent.keyDown(document.activeElement, { key: 'ArrowUp' });
        expect(screen.getByRole('menuitemradio', { name: 'Middle' })).toHaveFocus();
        fireEvent.keyDown(document.activeElement, { key: 'Home' });
        expect(item('First')).toHaveFocus();
    });

    it('takes the arrow keys calmly with nothing to choose', () => {
        const menu = openMenu({ children: <DropdownMenuItem disabled>Locked</DropdownMenuItem> });
        for (const key of ['ArrowDown', 'ArrowUp', 'Home', 'End']) fireEvent.keyDown(menu, { key });
        expect(menu).toHaveFocus();
    });

    it('closes alone on Escape and returns focus to its trigger', () => {
        const modalKeys = vi.fn();
        document.addEventListener('keydown', modalKeys);
        openMenu();
        fireEvent.keyDown(document.activeElement, { key: 'Escape' });
        document.removeEventListener('keydown', modalKeys);
        expect(screen.queryByRole('menu')).toBeNull();
        expect(modalKeys).not.toHaveBeenCalled();
        expect(screen.getByRole('button', { name: 'Options' })).toHaveFocus();
    });

    it('closes on a press outside, not inside, and keeps its clicks from the card under it', () => {
        const onHostClick = vi.fn();
        openMenu({ onHostClick });
        fireEvent.pointerDown(item('Edit'));
        fireEvent.click(item('Edit'));
        expect(onHostClick).not.toHaveBeenCalled();
        expect(screen.getByRole('menu')).toBeInTheDocument();
        fireEvent.pointerDown(document.body);
        expect(screen.queryByRole('menu')).toBeNull();
    });

    it('opened at a spot, highlights nothing and closes when the page scrolls', () => {
        const menu = openMenu({ anchorRef: null, anchorPoint: { x: 40, y: 50 }, align: 'left', gap: 0 });
        expect(menu.style.left).toBe('40px');
        expect(menu.style.top).toBe('50px');
        expect(menu).toHaveFocus();
        fireEvent.scroll(menu);
        expect(screen.getByRole('menu')).toBeInTheDocument();
        fireEvent.scroll(document);
        expect(screen.queryByRole('menu')).toBeNull();
    });
});
