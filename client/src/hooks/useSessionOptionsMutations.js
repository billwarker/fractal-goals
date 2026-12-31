import { useMutation, useQueryClient } from '@tanstack/react-query';

import { isOnline } from '../offline/connectivity';
import { useOutbox } from '../offline/OutboxContext';
import { invalidateSessionLists as invalidateSharedSessionLists } from '../utils/queryInvalidation';
import { fractalApi } from '../utils/api';
import { formatError } from '../utils/mutationNotify';
import notify from '../utils/notify';
import { queryKeys } from './queryKeys';

const DRAIN_WAIT_MS = 30000;

export function useSessionOptionsMutations(rootId, sessionId) {
    const queryClient = useQueryClient();
    const outbox = useOutbox();

    // The server builds the template from its copy of the session, so that copy must be current.
    const sendUnsavedEdits = async () => {
        if (!isOnline()) throw new Error('This needs a connection');
        await outbox?.whenDrained(sessionId, { timeoutMs: DRAIN_WAIT_MS }).catch(() => {
            throw new Error('This session’s latest changes are still syncing. Try again in a moment.');
        });
    };

    const invalidateSessionLists = async () => {
        await invalidateSharedSessionLists(queryClient, rootId, queryKeys);
    };

    const createTemplateMutation = useMutation({
        mutationFn: async ({ name, includePlan }) => {
            await sendUnsavedEdits();
            const response = await fractalApi.createTemplateFromSession(
                rootId, sessionId, { name, include_plan: includePlan },
            );
            return response.data;
        },
        onSuccess: async () => {
            await queryClient.invalidateQueries({ queryKey: queryKeys.sessionTemplates(rootId) });
            notify.success('Template created');
        },
        onError: (error) => {
            notify.error(`Failed to save template: ${formatError(error)}`);
        },
    });

    const updateTemplateMutation = useMutation({
        mutationFn: async ({ template, includePlan }) => {
            await sendUnsavedEdits();
            const response = await fractalApi.overwriteTemplateFromSession(rootId, template.id, {
                session_id: sessionId,
                include_plan: includePlan,
                expected_revision: template.revision,
            });
            return response.data;
        },
        onSuccess: (template) => notify.success(`Updated “${template.name}”`),
        onError: (error) => {
            notify.error(`Failed to update template: ${formatError(error)}`);
        },
        // Also after a failure: a template changed elsewhere is read again before the next try.
        onSettled: () => Promise.all([
            queryClient.invalidateQueries({ queryKey: queryKeys.sessionTemplates(rootId) }),
            // Template edits change which plans report "Template changed".
            queryClient.invalidateQueries({ queryKey: queryKeys.programSessionPlansRoot(rootId) }),
        ]),
    });

    const duplicateSessionMutation = useMutation({
        mutationFn: async () => {
            const response = await fractalApi.duplicateSession(rootId, sessionId);
            return response.data;
        },
        onSuccess: async () => {
            await invalidateSessionLists();
            notify.success('Session duplicated');
        },
        onError: (error) => {
            notify.error(`Failed to duplicate session: ${formatError(error)}`);
        },
    });

    return {
        isSavingTemplate: createTemplateMutation.isPending,
        isUpdatingTemplate: updateTemplateMutation.isPending,
        isDuplicatingSession: duplicateSessionMutation.isPending,
        createTemplateFromSession: (name, includePlan) => createTemplateMutation.mutateAsync({ name, includePlan }),
        updateTemplateFromSession: (template, includePlan) => updateTemplateMutation.mutateAsync({ template, includePlan }),
        duplicateSession: () => duplicateSessionMutation.mutateAsync(),
    };
}

export default useSessionOptionsMutations;
