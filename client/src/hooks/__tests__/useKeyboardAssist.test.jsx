import React from 'react';
import { act, render, screen } from '@testing-library/react';

// The module installs once and keeps whether the keyboard is up, so each test takes a fresh copy.
let uninstall = () => {};
async function loadAssist({ coarse = true } = {}) {
    vi.resetModules();
    window.matchMedia = vi.fn((query) => ({
        matches: coarse && query === '(pointer: coarse)',
        media: query,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
    }));
    const assist = await import('../useKeyboardAssist');
    uninstall = assist.installKeyboardAssist();
    return assist;
}

const nextFrame = () => act(() => new Promise((resolve) => requestAnimationFrame(resolve)));

function tap(element, { moveBy = 0, prevent = false } = {}) {
    const down = new MouseEvent('pointerdown', { bubbles: true, cancelable: true, clientX: 10, clientY: 10 });
    if (prevent) element.addEventListener('pointerdown', (event) => event.preventDefault(), { once: true });
    element.dispatchEvent(down);
    element.dispatchEvent(new MouseEvent('pointerup', { bubbles: true, clientX: 10, clientY: 10 + moveBy }));
}

describe('useKeyboardAssist', () => {
    const originalMatchMedia = window.matchMedia;
    afterEach(() => {
        uninstall();
        window.matchMedia = originalMatchMedia;
        document.body.innerHTML = '';
    });

    it('reports the keyboard up while a text field is focused, and down once nothing editable is', async () => {
        const { useSoftKeyboardVisible } = await loadAssist();
        function Probe() {
            return <span data-testid="state">{useSoftKeyboardVisible() ? 'up' : 'down'}</span>;
        }
        render(<><Probe /><input aria-label="Reps" /><input aria-label="Weight" /><button type="button">Go</button></>);
        expect(screen.getByTestId('state')).toHaveTextContent('down');
        act(() => screen.getByLabelText('Reps').focus());
        expect(screen.getByTestId('state')).toHaveTextContent('up');
        // Moving to the next field keeps it up.
        act(() => screen.getByLabelText('Weight').focus());
        await nextFrame();
        expect(screen.getByTestId('state')).toHaveTextContent('up');
        act(() => screen.getByRole('button', { name: 'Go' }).focus());
        await nextFrame();
        expect(screen.getByTestId('state')).toHaveTextContent('down');
    });

    it('puts the keyboard away on a tap outside the field, but not on a scroll or a key that keeps focus', async () => {
        await loadAssist();
        render(<><input aria-label="Reps" /><div data-testid="page">Page</div></>);
        const field = screen.getByLabelText('Reps');
        const page = screen.getByTestId('page');

        act(() => field.focus());
        tap(page, { moveBy: 40 });
        expect(field).toHaveFocus();
        tap(page, { prevent: true });
        expect(field).toHaveFocus();
        tap(field);
        expect(field).toHaveFocus();
        tap(page);
        expect(field).not.toHaveFocus();
    });

    it('stays out of the way with a mouse and keyboard', async () => {
        await loadAssist({ coarse: false });
        render(<><input aria-label="Reps" /><div data-testid="page">Page</div></>);
        const field = screen.getByLabelText('Reps');
        act(() => field.focus());
        tap(screen.getByTestId('page'));
        expect(field).toHaveFocus();
    });

    it('brings a field sitting low up to 40% of what the keyboard leaves, and leaves one up high alone', async () => {
        const { revealField } = await loadAssist();
        render(<input aria-label="Reps" />);
        const field = screen.getByLabelText('Reps');
        field.focus();
        const scrollBy = vi.fn();
        window.scrollBy = scrollBy;
        Object.defineProperty(window, 'visualViewport', { configurable: true, value: { offsetTop: 0, height: 400 } });

        field.getBoundingClientRect = () => ({ top: 340, height: 20, bottom: 360 });
        revealField(field);
        expect(scrollBy).toHaveBeenCalledWith({ top: 350 - 160, behavior: 'smooth' });

        scrollBy.mockClear();
        field.getBoundingClientRect = () => ({ top: 100, height: 20, bottom: 120 });
        revealField(field);
        expect(scrollBy).not.toHaveBeenCalled();
        delete window.visualViewport;
    });
});
