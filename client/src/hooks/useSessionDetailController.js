import { useMemo } from 'react';
import { useAuth } from '../contexts/AuthContext';
import { useActiveSessionActions, useActiveSessionData, useActiveSessionUi } from '../contexts/ActiveSessionContext';
import { buildGoalScopeActivityIds, collectGoalScopeIds } from '../utils/sessionActivityScope';
import { getTemplateColor } from '../utils/sessionRuntime';
import { useActiveSession } from './useSessionQueries';
import { useActivityTagCatalog } from './useActivityTagCatalog';
import { useGoalActivities, useGoalInstanceLinkedActivities } from './useGoalQueries';
import { useSessionTemplates } from './useSessionTemplateQueries';
import useSessionOptionsMutations from './useSessionOptionsMutations';
import { useSessionDetailGoalAssociations } from './useSessionDetailGoalAssociations';
import useSessionDetailNotes from './useSessionDetailNotes';
import useSessionDetailUiState from './useSessionDetailUiState';
import useSequenceAdvanceUndo from './useSequenceAdvanceUndo';
import useSessionSidePaneViewModel from './useSessionSidePaneViewModel';

export function useSessionDetailController({ rootId, sessionId, navigate, isMobile }) {
    // The catalog must be available after an offline reload, before a picker is first opened.
    useActivityTagCatalog(rootId);
    const { user } = useAuth();
    const activeSessionQuery = useActiveSession(user?.id, rootId);
    const {
        session,
        activities,
        activityGroups,
        activityInstances,
        loading,
        autoSaveStatus,
        localSessionData,
        calculateTotalDuration,
        sessionGoalsView,
    } = useActiveSessionData();
    useSequenceAdvanceUndo({ rootId, goalTree: sessionGoalsView?.goal_tree });
    const {
        updateGoal,
        toggleGoalCompletion,
        addActivity,
        deleteSession,
        pauseSession,
        resumeSession,
    } = useActiveSessionActions();
    const { sidePaneMode, setSidePaneMode: setSidePaneModeUi } = useActiveSessionUi();
    const {
        isSavingTemplate,
        isDuplicatingSession,
        createTemplateFromSession,
        isUpdatingTemplate,
        updateTemplateFromSession,
        duplicateSession,
    } = useSessionOptionsMutations(rootId, sessionId);

    const {
        showDeleteConfirm,
        setShowDeleteConfirm,
        showBuilder,
        builderActivity,
        builderInitialGoalIds,
        builderScopeGroups,
        selectedGoal,
        setSelectedGoal,
        selectedActivity: selectedActivityDraft,
        selectedSetIndex,
        showAssociationModal,
        setShowAssociationModal,
        associationContext,
        setAssociationContext,
        isMobilePaneOpen,
        setIsMobilePaneOpen,
        handleActivityFocus,
        handleOpenGoals,
        handleOpenActivityBuilder,
        handleCloseActivityBuilder,
        handleActivityCreated,
        showOptionsModal,
        setShowOptionsModal,
        scopedGoal,
        handleToggleGoalScope,
        clearGoalScope,
    } = useSessionDetailUiState({
        rootId,
        sessionId,
        isMobile,
        addActivity,
        setSidePaneMode: setSidePaneModeUi,
    });

    // Read only while the options are open: nothing else on the page lists templates.
    const templatesQuery = useSessionTemplates(showOptionsModal ? rootId : null);
    const templateOptions = {
        templates: templatesQuery.sessionTemplates.filter((template) => template.is_effectively_active !== false),
        templatesLoading: templatesQuery.isLoading,
        templatesError: templatesQuery.error,
        sessionTemplateId: session?.template_id || null,
        sessionTemplate: localSessionData?.template_name
            ? { name: localSessionData.template_name, template_color: getTemplateColor(session) }
            : null,
        isUpdatingTemplate,
    };

    const selectedActivity = activityInstances.find((instance) => instance.id === selectedActivityDraft?.id) || selectedActivityDraft;

    const {
        data: scopedGoalActivities = [],
        isLoading: isGoalScopeLoading,
        isError: isGoalScopeError,
        refetch: retryGoalScope,
    } = useGoalActivities(rootId, scopedGoal?.id);
    // One-off links widen only the picker; a failed read degrades to the catalog alone.
    const { data: instanceLinkedActivities = [] } = useGoalInstanceLinkedActivities(rootId, scopedGoal?.id);
    const sessionGoalTree = sessionGoalsView?.goal_tree;

    const activityGoalScope = useMemo(() => {
        if (!scopedGoal) return null;
        const { activityIds, instanceLinkedIds } = buildGoalScopeActivityIds({
            catalogActivities: scopedGoalActivities,
            instanceLinkedActivities,
            sessionInstances: activityInstances,
            scopeGoalIds: collectGoalScopeIds(sessionGoalTree, scopedGoal.id),
        });
        return {
            goal: scopedGoal,
            activityIds,
            instanceLinkedIds,
            isLoading: isGoalScopeLoading,
            isError: isGoalScopeError,
            onRetry: retryGoalScope,
            onClear: clearGoalScope,
        };
    }, [
        activityInstances, clearGoalScope, instanceLinkedActivities, isGoalScopeError, isGoalScopeLoading,
        retryGoalScope, scopedGoal, scopedGoalActivities, sessionGoalTree,
    ]);

    const {
        allAvailableGoals,
        handleAssociateActivity,
        handleGoalHierarchyChanged,
        handleGoalAssociationsChanged,
    } = useSessionDetailGoalAssociations({
        rootId,
        sessionId,
        showAssociationModal,
        associationContext,
        setAssociationContext,
    });

    const {
        notes: sessionNotes,
        carriedNotes,
        previousSessionNotes,
        addNote,
        updateNote,
        deleteNote,
        setCarryForward,
        refreshNotes,
    } = useSessionDetailNotes({
        rootId,
        sessionId,
        selectedActivity,
        updateGoal,
    });

    const handleConfirmDelete = async () => {
        await deleteSession();
        navigate(`/${rootId}/sessions`, {
            state: { deletedSessionId: sessionId, deletedAt: Date.now() }
        });
    };

    // The mutations report their own failures; the options stay open to try again.
    const handleCreateTemplate = async (name, includePlan) => {
        const created = await createTemplateFromSession(name, includePlan).catch(() => null);
        if (created) setShowOptionsModal(false);
    };

    const handleUpdateTemplate = async (template, includePlan) => {
        const updated = await updateTemplateFromSession(template, includePlan).catch(() => null);
        if (updated) setShowOptionsModal(false);
    };

    const canDuplicateSession = Boolean(
        (session?.completed ?? session?.attributes?.completed)
        && activeSessionQuery.isSuccess
        && !activeSessionQuery.data
    );

    const handleDuplicateSession = async () => {
        if (!canDuplicateSession) return;
        const duplicatedSession = await duplicateSession();
        setShowOptionsModal(false);
        navigate(`/${rootId}/session/${duplicatedSession.id}`);
        return duplicatedSession;
    };

    const handlePauseResume = async () => {
        if (session?.is_paused) {
            return resumeSession();
        }
        return pauseSession();
    };

    const handleDeleteSessionRequest = () => {
        setShowOptionsModal(false);
        setShowDeleteConfirm(true);
    };

    const sidePaneModel = useSessionSidePaneViewModel({
        selectedActivity,
        selectedSetIndex,
        onNoteAdded: refreshNotes,
        onGoalClick: setSelectedGoal,
        onGoalCreated: handleGoalHierarchyChanged,
        notes: sessionNotes,
        previousSessionNotes,
        addNote,
        updateNote,
        deleteNote,
        carriedNotes,
        setCarryForward,
        onOptions: () => setShowOptionsModal(true),
        mode: sidePaneMode,
        onModeChange: setSidePaneModeUi,
        activityGoalScope,
        onGoalScopeToggle: handleToggleGoalScope,
    });

    return {
        session,
        activities,
        activityGroups,
        activityInstances,
        loading,
        autoSaveStatus,
        sidePaneMode,
        setSidePaneMode: setSidePaneModeUi,
        localSessionData,
        updateGoal,
        toggleGoalCompletion,
        calculateTotalDuration,
        showDeleteConfirm,
        setShowDeleteConfirm,
        showBuilder,
        builderActivity,
        builderInitialGoalIds,
        builderScopeGroups,
        selectedGoal,
        setSelectedGoal,
        selectedActivity,
        selectedSetIndex,
        showAssociationModal,
        setShowAssociationModal,
        associationContext,
        isMobilePaneOpen,
        setIsMobilePaneOpen,
        allAvailableGoals,
        sessionNotes,
        previousSessionNotes,
        // Next-time pins and the notes carried to this session's activity cards.
        notePins: { carried: carriedNotes, setCarryForward },
        sidePaneModel,
        addNote,
        updateNote,
        deleteNote,
        refreshNotes,
        handleActivityFocus,
        handleOpenGoals,
        handleAssociateActivity,
        handleGoalHierarchyChanged,
        handleGoalAssociationsChanged,
        handleOpenActivityBuilder,
        handleCloseActivityBuilder,
        handleActivityCreated,
        handleConfirmDelete,
        showOptionsModal,
        setShowOptionsModal,
        handleCreateTemplate,
        handleUpdateTemplate,
        templateOptions,
        handleDuplicateSession,
        canDuplicateSession,
        handlePauseResume,
        handleDeleteSessionRequest,
        isSavingTemplate,
        isDuplicatingSession,
        activityGoalScope,
    };
}
