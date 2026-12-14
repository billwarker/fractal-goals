import React from 'react';
import { MemoryRouter } from 'react-router-dom';

import { render, screen } from '@testing-library/react';

import ExpandedChartFrame, { PHONE_QUERY } from '../ExpandedChartFrame';

function renderAt(matchesPhone) {
    window.matchMedia = vi.fn((query) => ({
        matches: query === PHONE_QUERY && matchesPhone,
        media: query,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
    }));
    render(
        <MemoryRouter>
            <ExpandedChartFrame ariaLabel="Scale practice progress chart" testId="frame" title="Scale practice" onClose={vi.fn()}>
                <div>chart</div>
            </ExpandedChartFrame>
        </MemoryRouter>,
    );
    return screen.getByTestId('frame');
}

describe('ExpandedChartFrame on phones', () => {
    it('counts a phone held sideways as a phone, so it still covers the screen on its own grid', () => {
        expect(PHONE_QUERY).toContain('(max-width: 768px)');
        expect(PHONE_QUERY).toContain('(max-height: 500px) and (pointer: coarse)');
    });

    it('marks itself as the page grid on a phone, for pageGridSnap', () => {
        expect(renderAt(true)).toHaveAttribute('data-page-grid');
    });

    it('stays in the page on wider screens', () => {
        expect(renderAt(false)).not.toHaveAttribute('data-page-grid');
    });
});
