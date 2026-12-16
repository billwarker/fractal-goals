import React from 'react';
import { act, render, screen } from '@testing-library/react';

// The keyboard module installs once; each test takes a fresh copy (as useKeyboardAssist's own tests do).
let uninstall = () => {};
async function loadFooter() {
    vi.resetModules();
    window.matchMedia = vi.fn((query) => ({
        matches: query === '(pointer: coarse)',
        media: query,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
    }));
    uninstall = (await import('../../../hooks/useKeyboardAssist')).installKeyboardAssist();
    return (await import('../GoalDetailModalFooter')).default;
}

const detailFooter = {
    showDetailFooter: true,
    handleEditDetails: vi.fn(),
    handleGoalViewNavigation: vi.fn(),
    canAddChildGoal: false,
    completionFooterState: {},
};

describe('the goal modal footer and the on-screen keyboard', () => {
    const originalMatchMedia = window.matchMedia;
    afterEach(() => {
        uninstall();
        window.matchMedia = originalMatchMedia;
    });

    it('steps aside while a field is being typed in, and comes back after', async () => {
        const GoalDetailModalFooter = await loadFooter();
        render(<><input aria-label="Goal name" /><GoalDetailModalFooter {...detailFooter} /></>);
        expect(screen.getByRole('button', { name: 'Edit' })).toBeInTheDocument();
        act(() => screen.getByLabelText('Goal name').focus());
        expect(screen.queryByRole('button', { name: 'Edit' })).not.toBeInTheDocument();
        act(() => screen.getByLabelText('Goal name').blur());
        await act(() => new Promise((resolve) => requestAnimationFrame(resolve)));
        expect(screen.getByRole('button', { name: 'Edit' })).toBeInTheDocument();
    });
});
