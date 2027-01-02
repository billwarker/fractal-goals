import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';

import CreateSessionSubtitle from '../CreateSessionSubtitle';

describe('CreateSessionSubtitle', () => {
    const todayDay = {
        day_id: 'day-1',
        day_name: 'Daily Practice',
        day_number: 1,
        program_name: '2027 Q1',
        program_color: '#eab308',
    };

    it('omits "of" when a selected program day has no block and shows the completed badge', () => {
        render(
            <CreateSessionSubtitle
                selectedProgramDay={todayDay}
                todayProgramView={{ hasProgramDayToday: true, isDayComplete: true, completedCount: 1, minTemplates: 1 }}
                primaryTodayProgramDay={todayDay}
                onJumpToProgramDay={vi.fn()}
            />
        );

        expect(screen.getByText(/Day 1/)).not.toHaveTextContent('Day 1 of');
        expect(screen.getByText('2027 Q1')).toHaveStyle({ color: '#eab308' });
        expect(screen.getByText('Daily Practice')).toBeInTheDocument();
        expect(screen.getByText('(1/1 complete)')).toBeInTheDocument();
        expect(document.querySelector('[data-program-day-status="complete"]')).toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Start today' })).not.toBeInTheDocument();
    });

    it('includes block name and color when the selected program day belongs to a block', () => {
        const blockDay = { ...todayDay, block_name: 'Foundation', block_color: '#d946ef' };
        render(
            <CreateSessionSubtitle
                selectedProgramDay={blockDay}
                todayProgramView={{ hasProgramDayToday: true, isDayComplete: true, completedCount: 1, minTemplates: 1 }}
                primaryTodayProgramDay={blockDay}
                onJumpToProgramDay={vi.fn()}
            />
        );

        expect(screen.getByText('Foundation')).toHaveStyle({ color: '#d946ef' });
        expect(screen.getByText((_, el) => el.className.includes('subtitleRow') && el.textContent.includes('Day 1 of Foundation · 2027 Q1'))).toBeInTheDocument();
    });

    it('shows progress and a Start today action when another source is active', () => {
        const onJump = vi.fn();
        render(
            <CreateSessionSubtitle
                selectedProgramDay={null}
                programContext={{ program_name: 'Strength', program_color: '#22c55e', block_name: 'Base', block_color: '#d946ef' }}
                todayProgramView={{ hasProgramDayToday: true, isDayComplete: false, completedCount: 1, minTemplates: 2 }}
                primaryTodayProgramDay={todayDay}
                onJumpToProgramDay={onJump}
            />
        );

        expect(screen.getByText('Daily Practice')).toBeInTheDocument();
        expect(screen.getByText('(1/2 complete)')).toBeInTheDocument();
        expect(document.querySelector('[data-program-day-status="scheduled"]')).toBeInTheDocument();
        fireEvent.click(screen.getByRole('button', { name: 'Start today' }));
        expect(onJump).toHaveBeenCalledTimes(1);
    });

    it('hides the Start today button when already viewing today’s program day and shows rest days', () => {
        const { rerender } = render(
            <CreateSessionSubtitle
                selectedProgramDay={todayDay}
                todayProgramView={{ hasProgramDayToday: true, isDayComplete: false, completedCount: 0, minTemplates: 1 }}
                primaryTodayProgramDay={todayDay}
                onJumpToProgramDay={vi.fn()}
            />
        );

        expect(screen.getByText('(0/1 complete)')).toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Start today' })).not.toBeInTheDocument();

        rerender(
            <CreateSessionSubtitle
                selectedProgramDay={todayDay}
                todayProgramView={{ hasProgramDayToday: true, isDayRest: true, completedCount: 0, minTemplates: 1 }}
                primaryTodayProgramDay={todayDay}
                onJumpToProgramDay={vi.fn()}
            />
        );

        expect(screen.getByText('(Rest day)')).toBeInTheDocument();
        expect(document.querySelector('[data-program-day-status="rest"]')).toBeInTheDocument();
        expect(screen.queryByRole('button', { name: 'Start today' })).not.toBeInTheDocument();
    });
});
