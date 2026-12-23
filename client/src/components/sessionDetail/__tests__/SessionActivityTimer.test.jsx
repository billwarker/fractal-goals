import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';

import useIsMobile from '../../../hooks/useIsMobile';
import SessionActivityTimer from '../SessionActivityTimer';

vi.mock('../../../hooks/useIsMobile', () => ({ default: vi.fn() }));

const START = '2026-12-21 19:12:06';

function Timer({ started = false, onUpdate = vi.fn(), ...props }) {
    const [draft, setDraft] = useState(null);
    return (
        <SessionActivityTimer
            exercise={started ? { id: 'a', time_start: '2026-12-21T19:12:06Z' } : { id: 'a' }}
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
