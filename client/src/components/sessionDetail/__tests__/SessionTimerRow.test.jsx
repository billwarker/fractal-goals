import { fireEvent, render, screen, waitFor } from '@testing-library/react';

import SessionTimerRow, { timerRowTime } from '../SessionTimerRow';
import useRelativeTimeAdjustment from '../useRelativeTimeAdjustment';

const START = '2026-12-21 19:12:06';
const STOP = '2026-12-22 00:03:20';

describe('timerRowTime', () => {
    it('names the day only when it is not the reference day', () => {
        expect(timerRowTime(START, '2026-12-21')).toEqual({ day: '', minutes: '19:12', seconds: ':06' });
        expect(timerRowTime(STOP, '2026-12-21')).toEqual({ day: 'Dec 22', minutes: '00:03', seconds: ':20' });
        expect(timerRowTime('')).toEqual({ day: '', minutes: '--:--', seconds: '' });
    });
});

describe('SessionTimerRow', () => {
    const handlers = () => ({ onStart: vi.fn(), onReset: vi.fn(), onComplete: vi.fn(), onToggleTime: vi.fn() });

    it('offers the target, Start and instant completion before it starts', () => {
        const on = handlers();
        render(<SessionTimerRow state="idle" idleField={<input aria-label="Target duration" />} {...on} />);
        expect(screen.getByLabelText('Target duration')).toBeInTheDocument();
        fireEvent.click(screen.getByTitle('Start timer'));
        fireEvent.click(screen.getByRole('button', { name: 'Complete activity' }));
        expect(on.onStart).toHaveBeenCalledTimes(1);
        expect(on.onComplete).toHaveBeenCalledTimes(1);
        expect(screen.queryByTitle('Reset timer')).not.toBeInTheDocument();
    });

    it('shows the start and live duration while running', () => {
        const on = handlers();
        render(<SessionTimerRow state="running" startTime={START} duration="02:14" editable={{ start: true, stop: true }} {...on} />);
        expect(screen.getByText('02:14')).toBeInTheDocument();
        expect(screen.queryByRole('button', { name: /Edit stop time/ })).not.toBeInTheDocument();
        fireEvent.click(screen.getByRole('button', { name: /Edit start time/ }));
        expect(on.onToggleTime).toHaveBeenCalledWith(expect.anything(), 'start');
        fireEvent.click(screen.getByRole('button', { name: 'Reset timer' }));
        expect(on.onReset).toHaveBeenCalledTimes(1);
    });

    it('shows both times and its status once done, and no Complete', () => {
        render(<SessionTimerRow state="done" startTime={START} stopTime={STOP} duration="04:51:14" editable={{ start: true, stop: true }} {...handlers()} />);
        expect(screen.getByRole('status')).toHaveTextContent('Completed');
        expect(screen.getByRole('button', { name: `Edit stop time, ${STOP}` })).toHaveTextContent('Dec 22');
        expect(screen.queryByRole('button', { name: 'Complete activity' })).not.toBeInTheDocument();
    });

    it('shows a missing time as a gap that can be set', () => {
        render(<SessionTimerRow state="done" editable={{ start: true, stop: true }} {...handlers()} />);
        expect(screen.getByRole('button', { name: 'Edit stop time, not set' })).toHaveTextContent('--:--');
    });

    it('leaves times as text when they cannot be edited, and says when it is paused', () => {
        const { rerender } = render(<SessionTimerRow state="running" startTime={START} {...handlers()} />);
        expect(screen.queryByRole('button', { name: /Edit start time/ })).not.toBeInTheDocument();
        rerender(<SessionTimerRow state="paused" startTime={START} {...handlers()} />);
        expect(screen.getByText('Paused')).toBeInTheDocument();
    });
});

function PanelHarness({ onApply }) {
    const adjustment = useRelativeTimeAdjustment({ timezone: 'UTC', onApply });
    return (
        <SessionTimerRow state="running" startTime={START} editable={{ start: true }} openTarget={adjustment.activeTarget} onToggleTime={adjustment.toggle}>
            {adjustment.renderPanel('start', START, <input aria-label="Activity start time" defaultValue={START} />)}
        </SessionTimerRow>
    );
}

describe('the panel a time opens', () => {
    const time = () => screen.getByRole('button', { name: /Edit start time/ });
    const field = () => screen.queryByLabelText('Relative start adjustment');

    it('closes on a tap outside it, or on the time again', () => {
        render(<PanelHarness onApply={vi.fn()} />);
        fireEvent.click(time());
        expect(screen.getByLabelText('Activity start time')).toHaveValue(START);
        fireEvent.pointerDown(document.body);
        expect(field()).not.toBeInTheDocument();
        fireEvent.click(time());
        expect(field()).toBeInTheDocument();
        fireEvent.click(time());
        expect(field()).not.toBeInTheDocument();
    });

    it('closes once an adjustment saves, and stays open to say why one did not', async () => {
        const onApply = vi.fn().mockResolvedValueOnce({ error: 'Overlaps another circuit' }).mockResolvedValue({});
        render(<PanelHarness onApply={onApply} />);
        fireEvent.click(time());
        fireEvent.change(field(), { target: { value: '+10m' } });
        fireEvent.click(screen.getByRole('button', { name: 'Apply' }));
        expect(await screen.findByText('Overlaps another circuit')).toBeInTheDocument();
        fireEvent.click(screen.getByRole('button', { name: 'Apply' }));
        await waitFor(() => expect(field()).not.toBeInTheDocument());
        expect(onApply).toHaveBeenLastCalledWith('start', '2026-12-21T19:22:06.000Z');
    });
});
