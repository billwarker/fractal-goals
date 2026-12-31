import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';

import useIsMobile from '../../../hooks/useIsMobile';
import SessionActivityTimer from '../SessionActivityTimer';

vi.mock('../../../hooks/useIsMobile', () => ({ default: vi.fn() }));

const START = '2026-12-21 19:12:06';

function Timer({ started = false, onUpdate = vi.fn(), plannedSeconds = null, ...props }) {
    const [draft, setDraft] = useState(null);
    const prescription = plannedSeconds ? { schema: 1, duration_seconds: plannedSeconds } : null;
    return (
        <SessionActivityTimer
            exercise={started ? { id: 'a', prescription, time_start: '2026-12-21T19:12:06Z' } : { id: 'a', prescription }}
            timezone="UTC"
            onUpdate={onUpdate}
            localStartTime={draft ?? (started ? START : '')}
            setStartTimeDraft={setDraft}
            localStopTime=""
            setStopTimeDraft={vi.fn()}
            targetDurationInput=""
            setTargetDurationInput={vi.fn()}
            setTargetDurationError={vi.fn()}
            autoCompletedRef={{ current: false }}
            {...props}
        />
    );
}

describe.each([['phone', true, 'Target 30m'], ['desktop', false, '30m']])('the target on a %s', (_, mobile, example) => {
    beforeEach(() => useIsMobile.mockReturnValue(mobile));

    it("suggests the activity's average, or an example without one", () => {
        const { rerender } = render(<Timer averageDuration={{ label: '11m', sampleCount: 3 }} />);
        expect(screen.getByLabelText('Target duration')).toHaveAttribute('placeholder', 'Avg 11m');
        rerender(<Timer averageDuration={null} />);
        expect(screen.getByLabelText('Target duration')).toHaveAttribute('placeholder', example);
    });

    it('shows the planned duration instead, and beside the time once started', () => {
        const { unmount } = render(<Timer plannedSeconds={1800} averageDuration={{ label: '11m', sampleCount: 3 }} />);
        const target = screen.getByLabelText('Target duration');
        expect(target).toHaveAttribute('placeholder', 'Plan 30m');
        // A reference only: it is never filled in as a countdown.
        expect(target).toHaveValue('');
        expect(screen.queryByText('(plan 30m)')).not.toBeInTheDocument();
        unmount();
        render(<Timer started plannedSeconds={1800} />);
        expect(screen.getByText('(plan 30m)')).toBeInTheDocument();
    });
});

describe('typing a time on a phone', () => {
    beforeEach(() => useIsMobile.mockReturnValue(true));

    it('saves a full date and time, and says when it cannot be read', async () => {
        const onUpdate = vi.fn().mockResolvedValue({});
        render(<Timer started onUpdate={onUpdate} />);
        fireEvent.click(screen.getByRole('button', { name: /Edit start time/ }));
        const field = screen.getByLabelText('Activity start time');
        fireEvent.change(field, { target: { value: 'nonsense' } });
        fireEvent.blur(field);
        expect(await screen.findByRole('alert')).toHaveTextContent('Use YYYY-MM-DD HH:MM:SS');
        expect(onUpdate).not.toHaveBeenCalled();
        fireEvent.change(field, { target: { value: '2026-12-21 19:00:00' } });
        fireEvent.blur(field);
        await waitFor(() => expect(onUpdate).toHaveBeenCalledWith('time_start', expect.stringMatching(/^2026-12-21T19:00:00/)));
    });
});
