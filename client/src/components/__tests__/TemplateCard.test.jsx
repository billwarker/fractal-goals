import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';

import TemplateCard from '../TemplateCard';

const baseTemplate = {
    id: 'template-1',
    name: 'Solo Programming - Legs',
    is_archived: false,
    is_used_in_active_program: true,
    template_data: {
        sections: [{ id: 'sec-1', name: 'Exercises', items: [{ type: 'activity', id: 'act-1' }] }],
    },
};

describe('TemplateCard', () => {
    it('renders icon action buttons with hover tooltips and triggers callbacks without opening edit', () => {
        const onEdit = vi.fn();
        const onDuplicate = vi.fn();
        const onArchiveToggle = vi.fn();
        const onDelete = vi.fn();

        render(
            <TemplateCard
                template={baseTemplate}
                onEdit={onEdit}
                onDuplicate={onDuplicate}
                onArchiveToggle={onArchiveToggle}
                onDelete={onDelete}
            />
        );

        const duplicateBtn = screen.getByRole('button', { name: 'Duplicate' });
        const archiveBtn = screen.getByRole('button', { name: 'Archive' });
        const deleteBtn = screen.getByRole('button', { name: 'Delete' });

        fireEvent.mouseEnter(duplicateBtn.parentElement);
        expect(screen.getByRole('tooltip')).toHaveTextContent('Duplicate template');
        fireEvent.mouseLeave(duplicateBtn.parentElement);

        fireEvent.mouseEnter(archiveBtn.parentElement);
        expect(screen.getByRole('tooltip')).toHaveTextContent('Archive template');
        fireEvent.mouseLeave(archiveBtn.parentElement);

        fireEvent.mouseEnter(deleteBtn.parentElement);
        expect(screen.getByRole('tooltip')).toHaveTextContent('Delete template');
        fireEvent.mouseLeave(deleteBtn.parentElement);

        fireEvent.click(duplicateBtn);
        fireEvent.click(archiveBtn);
        fireEvent.click(deleteBtn);

        expect(onDuplicate).toHaveBeenCalledWith(baseTemplate);
        expect(onArchiveToggle).toHaveBeenCalledWith(baseTemplate);
        expect(onDelete).toHaveBeenCalledWith(baseTemplate);
        expect(onEdit).not.toHaveBeenCalled();
    });

    it('shows Reactivate icon button and tooltip when template is archived', () => {
        render(
            <TemplateCard
                template={{ ...baseTemplate, is_archived: true }}
                onEdit={vi.fn()}
                onDuplicate={vi.fn()}
                onArchiveToggle={vi.fn()}
                onDelete={vi.fn()}
            />
        );

        const reactivateBtn = screen.getByRole('button', { name: 'Reactivate' });
        fireEvent.mouseEnter(reactivateBtn.parentElement);
        expect(screen.getByRole('tooltip')).toHaveTextContent('Reactivate template');
    });
});
