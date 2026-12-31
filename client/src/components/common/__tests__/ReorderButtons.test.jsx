import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';

import ReorderButtons from '../ReorderButtons';

describe('ReorderButtons', () => {
    it('moves up and down, and stops at the ends', () => {
        const onMove = vi.fn();
        const { rerender } = render(<ReorderButtons labels={['Move A up', 'Move A down']} onMove={onMove} isFirst />);
        expect(screen.getByRole('button', { name: 'Move A up' })).toBeDisabled();
        fireEvent.click(screen.getByRole('button', { name: 'Move A down' }));
        expect(onMove).toHaveBeenLastCalledWith(1);
        rerender(<ReorderButtons labels={['Move A up', 'Move A down']} onMove={onMove} isLast />);
        expect(screen.getByRole('button', { name: 'Move A down' })).toBeDisabled();
        fireEvent.click(screen.getByRole('button', { name: 'Move A up' }));
        expect(onMove).toHaveBeenLastCalledWith(-1);
    });
});
