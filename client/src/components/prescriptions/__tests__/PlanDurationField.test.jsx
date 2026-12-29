import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';

import PlanDurationField from '../PlanDurationField';

function type(value) {
    const field = screen.getByLabelText('Bench planned duration');
    fireEvent.change(field, { target: { value } });
    fireEvent.blur(field);
    return field;
}

describe('PlanDurationField', () => {
    it.each([['30m', 1800], ['1h30m', 5400], ['2:30', 150]])('reads %s', (text, seconds) => {
        const onChange = vi.fn();
        render(<PlanDurationField name="Bench" idPrefix="p" onChange={onChange} />);
        type(text);
        expect(onChange).toHaveBeenCalledWith(seconds);
    });

    it('clears an emptied duration and leaves an unchanged one alone', () => {
        const onChange = vi.fn();
        render(<PlanDurationField name="Bench" idPrefix="p" seconds={1800} onChange={onChange} />);
        expect(type('30m')).toHaveValue('30m');
        expect(onChange).not.toHaveBeenCalled();
        type('');
        expect(onChange).toHaveBeenCalledWith(null);
    });

    it.each(['soon', '25h'])('refuses %s and keeps it to be corrected', (text) => {
        const onChange = vi.fn();
        render(<PlanDurationField name="Bench" idPrefix="p" onChange={onChange} />);
        expect(type(text)).toHaveValue(text);
        expect(screen.getByRole('alert')).toBeInTheDocument();
        expect(onChange).not.toHaveBeenCalled();
    });

    it('shows nothing read-only without a duration', () => {
        const { container } = render(<PlanDurationField name="Bench" idPrefix="p" readOnly />);
        expect(container).toBeEmptyDOMElement();
    });
});
