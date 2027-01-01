import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

import goalIconCatalog from '../../../utils/goalIconCatalog.json';
import GoalIconPickerView from '../GoalIconPickerView';

const mockTheme = { animatedIcons: false };
vi.mock('../../../contexts/ThemeContext', () => ({
    useTheme: () => mockTheme,
}));

vi.mock('../../atoms/AnimatedGoalIcon', () => ({
    default: ({ shape }) => <svg data-testid="animated-goal-icon" data-shape={shape} />,
}));

describe('GoalIconPickerView', () => {
    beforeEach(() => {
        mockTheme.animatedIcons = false;
    });
    it('renders all canonical goal shapes and shows the selected shape quote', () => {
        const onSelectIcon = vi.fn();
        render(
            <GoalIconPickerView
                selectedIcon="impossible-cube"
                levelDefaultIcon="hexagon"
                onSelectIcon={onSelectIcon}
                goalColor="#4f9cf9"
                goalSecondaryColor="#102235"
                goalIsSmart={true}
            />,
        );

        expect(screen.getByRole('radiogroup', { name: 'Goal icon shapes' })).toBeInTheDocument();
        expect(screen.getAllByRole('radio')).toHaveLength(goalIconCatalog.length);

        const cubeInfo = goalIconCatalog.find((item) => item.value === 'impossible-cube');
        expect(screen.getByText(new RegExp(cubeInfo.quote))).toBeInTheDocument();
        expect(screen.getByRole('button', { name: 'Reset to level default' })).toBeInTheDocument();
    });

    it('calls onSelectIcon with shape value or null when selecting the level default', () => {
        const onSelectIcon = vi.fn();
        render(
            <GoalIconPickerView
                selectedIcon={null}
                levelDefaultIcon="hexagon"
                onSelectIcon={onSelectIcon}
                goalColor="#3bc57c"
                goalSecondaryColor="#0f271c"
            />,
        );

        expect(screen.queryByRole('button', { name: 'Reset to level default' })).not.toBeInTheDocument();
        fireEvent.click(screen.getByRole('radio', { name: 'Star' }));
        expect(onSelectIcon).toHaveBeenCalledWith('star');

        fireEvent.click(screen.getByRole('radio', { name: 'Hexagon' }));
        expect(onSelectIcon).toHaveBeenCalledWith(null);
    });

    it('updates the preview quote when hovering another shape', () => {
        render(
            <GoalIconPickerView
                selectedIcon={null}
                levelDefaultIcon="circle"
                onSelectIcon={vi.fn()}
                goalColor="#ef6a6a"
                goalSecondaryColor="#301515"
            />,
        );

        const tribar = goalIconCatalog.find((item) => item.value === 'penrose-tribar');
        fireEvent.mouseEnter(screen.getByRole('radio', { name: 'Penrose Tribar' }));
        expect(screen.getByText(new RegExp(tribar.quote))).toBeInTheDocument();
    });

    it('uses AnimatedGoalIcon only when the goal is SMART and animatedIcons is enabled', () => {
        mockTheme.animatedIcons = true;
        const { rerender } = render(
            <GoalIconPickerView
                selectedIcon={null}
                levelDefaultIcon="circle"
                onSelectIcon={vi.fn()}
                goalColor="#ef6a6a"
                goalSecondaryColor="#301515"
                goalIsSmart={true}
            />,
        );
        expect(screen.getAllByTestId('animated-goal-icon')).toHaveLength(goalIconCatalog.length + 1);

        rerender(
            <GoalIconPickerView
                selectedIcon={null}
                levelDefaultIcon="circle"
                onSelectIcon={vi.fn()}
                goalColor="#ef6a6a"
                goalSecondaryColor="#301515"
                goalIsSmart={false}
            />,
        );
        expect(screen.queryAllByTestId('animated-goal-icon')).toHaveLength(0);

        mockTheme.animatedIcons = false;
        rerender(
            <GoalIconPickerView
                selectedIcon={null}
                levelDefaultIcon="circle"
                onSelectIcon={vi.fn()}
                goalColor="#ef6a6a"
                goalSecondaryColor="#301515"
                goalIsSmart={true}
            />,
        );
        expect(screen.queryAllByTestId('animated-goal-icon')).toHaveLength(0);
    });

    it('hides reset and level-default controls for the root goal', () => {
        const onSelectIcon = vi.fn();
        render(
            <GoalIconPickerView
                selectedIcon="impossible-ring"
                levelDefaultIcon="twelve-point-star"
                onSelectIcon={onSelectIcon}
                goalColor="#4f9cf9"
                goalSecondaryColor="#102235"
                isRootGoal={true}
            />,
        );

        expect(screen.queryByRole('button', { name: 'Reset to level default' })).not.toBeInTheDocument();
        expect(screen.queryByText('Level default')).not.toBeInTheDocument();
        fireEvent.click(screen.getByRole('radio', { name: 'Twelve Point Star' }));
        expect(onSelectIcon).toHaveBeenCalledWith('twelve-point-star');
    });
});
