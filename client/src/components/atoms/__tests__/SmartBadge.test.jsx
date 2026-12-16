import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';

import SmartBadge from '../SmartBadge';

describe('SmartBadge', () => {
    it('shows each letter\'s help in the shared tooltip, not the browser\'s title', () => {
        const getLetterTooltip = (key, met) => `${key} ${met ? 'met' : 'unmet'}`;
        render(
            <SmartBadge
                status={{ specific: true, measurable: false, achievable: true, reviewed: false, timeBound: true }}
                getLetterTooltip={getLetterTooltip}
            />
        );

        const reviewed = screen.getByText('R');
        expect(reviewed).not.toHaveAttribute('title');

        fireEvent.mouseEnter(reviewed.parentElement);
        expect(screen.getByRole('tooltip')).toHaveTextContent('reviewed unmet');
        expect(reviewed).toHaveAttribute('aria-describedby', screen.getByRole('tooltip').id);
        fireEvent.mouseLeave(reviewed.parentElement);
        expect(screen.queryByRole('tooltip')).not.toBeInTheDocument();

        fireEvent.mouseEnter(screen.getByText('S').parentElement);
        expect(screen.getByRole('tooltip')).toHaveTextContent('specific met');
    });

    it('renders bare letters when no tooltip is given', () => {
        render(<SmartBadge />);

        expect(screen.getByText('S').parentElement.children).toHaveLength(5);
        expect(screen.queryByRole('tooltip')).not.toBeInTheDocument();
    });
});
