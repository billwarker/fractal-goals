import React from 'react';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';

import SessionOptionsModal from '../SessionOptionsModal';

// Rendered without app providers: the modal needs none, and AuthProvider's on-mount
// user fetch could otherwise log after the file's worker has torn down.
describe('SessionOptionsModal', () => {
    it('prefills the template name and submits it', async () => {
        const onCreateTemplate = vi.fn().mockResolvedValue({});

        render(
            <SessionOptionsModal
                isOpen
                onClose={vi.fn()}
                sessionName="Morning Workout"
                onCreateTemplate={onCreateTemplate}
                onDuplicateSession={vi.fn()}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Save as Template' }));

        const input = screen.getByLabelText('Template Name');
        expect(input).toHaveValue('Morning Workout');

        fireEvent.change(input, { target: { value: ' Morning Template ' } });
        fireEvent.click(screen.getByRole('button', { name: 'Create Template' }));

        await waitFor(() => {
            expect(onCreateTemplate).toHaveBeenCalledWith('Morning Template', true);
        });
    });

    it('saves only the activities when the plan is unticked', async () => {
        const onCreateTemplate = vi.fn().mockResolvedValue({});
        render(<SessionOptionsModal isOpen onClose={vi.fn()} sessionName="Morning" onCreateTemplate={onCreateTemplate} />);
        fireEvent.click(screen.getByRole('button', { name: 'Save as Template' }));
        fireEvent.click(screen.getByLabelText('Include the plan'));
        fireEvent.click(screen.getByRole('button', { name: 'Create Template' }));
        await waitFor(() => expect(onCreateTemplate).toHaveBeenCalledWith('Morning', false));
    });

    it('names the session’s template from the start, and offers no update without one', () => {
        const props = {
            isOpen: true, onClose: vi.fn(), sessionName: 'Morning', sessionTemplateId: 'b',
            sessionTemplate: { name: 'Push day', template_color: '#4A90E2' },
        };
        const { rerender } = render(<SessionOptionsModal {...props} templatesLoading />);
        expect(screen.getByText('Push day')).toBeInTheDocument();
        expect(screen.getByRole('button', { name: 'Update' })).toBeInTheDocument();
        rerender(<SessionOptionsModal {...props} templates={[{ id: 'b', name: 'Push day 2' }]} />);
        expect(screen.getByText('Push day 2')).toBeInTheDocument();
        rerender(<SessionOptionsModal {...props} templates={[{ id: 'a', name: 'Pull day' }]} />);
        expect(screen.queryByRole('button', { name: 'Update' })).not.toBeInTheDocument();
        rerender(<SessionOptionsModal {...props} sessionTemplateId={null} sessionTemplate={null} />);
        expect(screen.queryByRole('button', { name: 'Update' })).not.toBeInTheDocument();
    });

    it('updates only the session’s own template, once confirmed', () => {
        const onUpdateTemplate = vi.fn();
        const templates = [
            { id: 'a', name: 'Pull day', revision: 1 },
            { id: 'b', name: 'Push day', revision: 4, is_used_in_active_program: true },
        ];
        render(
            <SessionOptionsModal
                isOpen onClose={vi.fn()} sessionName="Morning" onUpdateTemplate={onUpdateTemplate}
                templates={templates} sessionTemplateId="b"
            />
        );
        fireEvent.click(screen.getByRole('button', { name: 'Update' }));
        expect(screen.queryByRole('combobox')).not.toBeInTheDocument();
        expect(onUpdateTemplate).not.toHaveBeenCalled();
        expect(screen.getByText(/activities in “Push day”/)).toBeInTheDocument();
        expect(screen.getByText(/An active program uses this template/)).toBeInTheDocument();
        fireEvent.click(screen.getByRole('button', { name: 'Replace Template' }));
        expect(onUpdateTemplate).toHaveBeenCalledWith(templates[1], true);
    });

    it('says so when the template can’t be loaded', () => {
        render(
            <SessionOptionsModal
                isOpen onClose={vi.fn()} sessionName="Morning" sessionTemplateId="b"
                sessionTemplate={{ name: 'Push day' }} templatesError={new Error('offline')}
            />
        );
        fireEvent.click(screen.getByRole('button', { name: 'Update' }));
        expect(screen.getByText(/couldn’t be loaded/)).toBeInTheDocument();
    });

    it('runs the duplicate action', () => {
        const onDuplicateSession = vi.fn();

        render(
            <SessionOptionsModal
                isOpen
                onClose={vi.fn()}
                sessionName="Morning Workout"
                onCreateTemplate={vi.fn()}
                onDuplicateSession={onDuplicateSession}
                isCompleted
                canDuplicateSession
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Duplicate Session' }));
        expect(onDuplicateSession).toHaveBeenCalledTimes(1);
    });

    it.each([
        { isCompleted: false, isPaused: false, canDuplicateSession: false },
        { isCompleted: false, isPaused: true, canDuplicateSession: false },
        { isCompleted: true, isPaused: false, canDuplicateSession: false },
    ])('hides duplication when unavailable: %j', (state) => {
        render(
            <SessionOptionsModal isOpen onClose={vi.fn()} {...state} />
        );
        expect(screen.queryByText('Duplicate Session')).not.toBeInTheDocument();
        expect(screen.getByRole('button', { name: 'Save as Template' })).toBeEnabled();
        expect(screen.getByRole('button', { name: 'Delete Session' })).toBeEnabled();
    });

    it('runs pause/resume and delete actions from options', () => {
        const onPauseResume = vi.fn();
        const onDelete = vi.fn();

        render(
            <SessionOptionsModal
                isOpen
                onClose={vi.fn()}
                sessionName="Morning Workout"
                onCreateTemplate={vi.fn()}
                onDuplicateSession={vi.fn()}
                onPauseResume={onPauseResume}
                onDelete={onDelete}
                isPaused={false}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Pause Session' }));
        fireEvent.click(screen.getByRole('button', { name: 'Delete Session' }));

        expect(onPauseResume).toHaveBeenCalledTimes(1);
        expect(onDelete).toHaveBeenCalledTimes(1);
    });
});
