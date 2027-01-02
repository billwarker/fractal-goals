import React, { Suspense, useState, useEffect, useMemo, useCallback, useRef } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import useGoalDeepLink from '../hooks/useGoalDeepLink';
import FractalView from '../components/FractalView';
import ErrorBoundary from '../components/ErrorBoundary';
import AlertModal from '../components/modals/AlertModal';
import ConfirmationModal from '../components/ConfirmationModal';
import useGoalCreateHost from '../hooks/useGoalCreateHost';
import FlowTreeOptionsPane from '../components/flowTree/FlowTreeOptionsPane';
import { useGoals } from '../contexts/GoalsContext';
import { useDebug } from '../contexts/DebugContext';
import { useAuth } from '../contexts/AuthContext';
import { applySequenceDraft, buildTreeMaps, getLineagePath, getSequencingScope, getSubtreeGoalIds, injectDraftGoal } from '../components/flowTree/flowTreeTreeUtils';
import { useActivities as useActivitiesQuery, useActivityGroups } from '../hooks/useActivityQueries';
import { useFractalTree } from '../hooks/useGoalQueries';
import { getActiveGoalWindowDaysFromSettings, getInactiveNodeIds } from '../hooks/useFlowTreeMetrics';
import { useFlowTreeEvidence, useFlowtreeSessionMetrics, useGoalTimeStats } from '../hooks/useSessionQueries';
import { findGoalNodeById, getGoalNodeId } from '../utils/goalNodeModel';
import { getGoalSearchMatches, getVisibleGoalSearchCandidates } from '../utils/goalTypeToZoomSearch';
import notify from '../utils/notify';
import { isDemoReadOnlyError } from '../demo/demoMode';
import {
    getQueryCharacter,
    isSearchCharacter,
    renderTypeToZoomQuery,
    shouldIgnoreTypeToZoomKey,
} from '../utils/typeToZoomInput';
import { usePrograms } from '../hooks/useProgramQueries';
import { useAccountFlowTreeView, useFlowTreePreferences } from '../hooks/useFlowTreePreferences';
import { removeLocalStorageValue, writeLocalStorageValue } from '../utils/localPreferences';
import { useTimezone } from '../contexts/TimezoneContext';
import { FEATURE_FLAGS, isFeatureEnabled, useFeatureFlags } from '../hooks/useFeatureFlags';
import useIsMobile, { getIsMobileViewport } from '../hooks/useIsMobile';
import { lazyWithRetry } from '../utils/lazyWithRetry';
import { getISOYMDInTimezone } from '../utils/dateUtils';
import { getActivePrograms } from '../utils/programGoalWindow';
import { buildProgramRenderScopeGoalIds, getProgramMetricScopeGoalIds } from '../utils/programScope';
import { getProgramColor } from '../utils/programViewModel';
import PageSurface from '../components/surface/PageSurface';
import GoalTreeChartLayer from '../components/goalCharts/GoalTreeChartLayer';
import useExpandedGoalChart from '../components/goalCharts/useExpandedGoalChart';
import { usePageSurfaces } from '../hooks/usePageSurfaceQueries';
import {
    getDefaultSurfaceConfig,
    getSurfaceModeConfig,
    getTreePanelId,
    sanitizeSurfaceConfig,
    seedMobileFromDesktop,
    updateSurfaceModeConfig,
} from '../components/surface/surfaceState';
import LoadingState from '../components/common/LoadingState';
import '../App.css';
import './FractalGoals.css';
import '../components/surface/PageSurface.css';
import styles from './FractalGoals.module.css';
const GoalDetailModal = lazyWithRetry(() => import('../components/ConnectedGoalDetailModal'), 'components/ConnectedGoalDetailModal');
const EMPTY_ARRAY = [];
const TYPE_TO_ZOOM_IDLE_MS = 2000;
const TYPE_TO_ZOOM_LOCKED_IDLE_MS = 10000;
const FLOWTREE_SCOPE_TRANSITION_MS = 160;

function FractalGoals() {
    const hideCompletedTooltip = 'Hides completed goals from the fractal tree.';
    const hideInactiveTooltip = 'Hides goals with no completed activity evidence in the active window.';
    const [isOptionsPaneMinimized, setIsOptionsPaneMinimized] = useState(true);
    const { rootId } = useParams();
    const navigate = useNavigate();
    const location = useLocation();
    const { user } = useAuth();
    const accountFlowTreeView = useAccountFlowTreeView(rootId);
    const { timezone } = useTimezone();
    const {
        createGoal,
        updateGoal,
        deleteGoal,
        toggleGoalCompletion,
        setActiveRootId
    } = useGoals();
    const {
        data: fractalData,
        isLoading: goalsLoading
    } = useFractalTree(rootId);
    const activeGoalWindowDays = getActiveGoalWindowDaysFromSettings(
        fractalData?.attributes?.progress_settings
    );
    const inactiveBranchTooltip = `Dims branches with no associated completed activity instances in the last ${activeGoalWindowDays} days.`;
    const { data: evidenceData, isLoading: evidenceLoading } = useFlowTreeEvidence(rootId, activeGoalWindowDays);
    const { activities = EMPTY_ARRAY, isLoading: activitiesLoading } = useActivitiesQuery(rootId);
    const { activityGroups = EMPTY_ARRAY, isLoading: activityGroupsLoading } = useActivityGroups(rootId);
    const { debugMode } = useDebug();
    const { flags } = useFeatureFlags();
    const isMobile = useIsMobile();
    // Saved surface layouts are a desktop feature, off until the flag turns them on; phones always draw the default.
    const showSurfaceConfiguration = !isMobile && isFeatureEnabled(flags, FEATURE_FLAGS.goalSurfaceConfiguration);
    const {
        goalsViewMode,
        scopedProgramId,
        setGoalsViewMode,
        setScopedProgramId,
        setViewSettings,
        shouldPreservePreferencesRef: shouldPreserveFlowTreePreferencesRef,
        viewSettings,
    } = useFlowTreePreferences({
        rootId,
        userId: user?.id,
        defaultGoalsViewMode: getIsMobileViewport() ? 'hierarchy' : 'tree',
        ...accountFlowTreeView,
    });
    const { programs = EMPTY_ARRAY, isLoading: programsLoading } = usePrograms(rootId, timezone || 'UTC');
    const loading = goalsLoading || activitiesLoading || activityGroupsLoading || evidenceLoading;
    const [sidebarMode, setSidebarMode] = useState(null);
    const [viewingGoal, setViewingGoal] = useState(null);
    const [externalHoveredGoalId, setExternalHoveredGoalId] = useState(null);
    // Options → Sequence's draft ({ goalId, trackId, stepIds }): the tree shows that goal's siblings
    // instead of its subtree and previews the drafted order until it's saved.
    const [sequenceDraft, setSequenceDraft] = useState(null);
    const sequencingGoalId = sequenceDraft?.goalId ?? null;

    const [alertData, setAlertData] = useState({ isOpen: false, title: '', message: '' });

    const showAlert = useCallback((title, message) => {
        setAlertData({ isOpen: true, title, message });
    }, []);
    const handleGoalNameClick = useCallback((nodeDatum) => {
        setExternalHoveredGoalId(null); setViewingGoal(nodeDatum); setSidebarMode('goal-details');
    }, []);
    const handleChildGoalHover = useCallback((goal) => setExternalHoveredGoalId(goal ? String(getGoalNodeId(goal)) : null), []);
    const createHost = useGoalCreateHost({
        viewingGoal,
        showGoalDetails: handleGoalNameClick,
        onNotAllowed: useCallback(() => showAlert('Notice', 'This goal type cannot have children.'), [showAlert]),
    });
    const { isOpen: showGoalModal, draftGoal, parentId: creatingParentId, start: handleAddChildClick, dismiss: dismissCreate } = createHost;

    // --- Configurable page surface state ---
    const { surfaces, createSurface, updateSurface, setDefaultSurface, deleteSurface } = usePageSurfaces(rootId, 'goals', {
        enabled: showSurfaceConfiguration,
    });
    const [activeSurfaceId, setActiveSurfaceId] = useState(null);
    const [workingConfig, setWorkingConfig] = useState(null);
    const [isConfigureMode, setIsConfigureMode] = useState(false);
    const [selectedPanelId, setSelectedPanelId] = useState(null);
    const [isSurfaceDirty, setIsSurfaceDirty] = useState(false);
    const [surfacePointerCell, setSurfacePointerCell] = useState(null);
    const [configViewportIsMobile, setConfigViewportIsMobile] = useState(isMobile);
    const [surfaceDrafts, setSurfaceDrafts] = useState({ desktop: null, mobile: null });
    const [flowTreeScopeTransitionKey, setFlowTreeScopeTransitionKey] = useState(0);
    const [typeToZoomQuery, setTypeToZoomQuery] = useState('');
    const [isTypeToZoomOpen, setIsTypeToZoomOpen] = useState(false);
    const [isTypeToZoomLocked, setIsTypeToZoomLocked] = useState(false);
    const [duplicateCycleIndex, setDuplicateCycleIndex] = useState(0);
    const [cycleZoomTargetNodeId, setCycleZoomTargetNodeId] = useState(null);
    const typeToZoomIdleTimerRef = useRef(null);
    const flowTreeRef = useRef(null);
    const flowTreeScopeTransitionTimerRef = useRef(null);
    const selectedNodeId = viewingGoal ? (viewingGoal.attributes?.id || viewingGoal.id) : null;
    // Focus the flow tree on the parent goal while creating a child goal under it.
    const effectiveSelectedNodeId = creatingParentId || selectedNodeId;
    const fadeOutTree = useCallback(() => flowTreeRef.current?.startFadeOut?.(), []);
    const expandedChart = useExpandedGoalChart({ isMobile, selectedNodeId, isCreatingGoal: showGoalModal, setSidebarMode, fadeOutTree });
    const evidenceGoalIds = useMemo(() => {
        if (!evidenceData) return null;
        return new Set((evidenceData.goal_ids || []).map((goalId) => String(goalId)));
    }, [evidenceData]);
    const flowtreeMaps = useMemo(() => buildTreeMaps(fractalData), [fractalData]);
    const [deletePreviewGoalId, setDeletePreviewGoalId] = useState(null);
    const deleteWarningGoalIds = useMemo(() => (viewingGoal && !showGoalModal ? getSubtreeGoalIds(flowtreeMaps.childrenById, deletePreviewGoalId) : null), [deletePreviewGoalId, flowtreeMaps.childrenById, showGoalModal, viewingGoal]);
    const effectiveFlowTreeViewSettings = useMemo(() => (deleteWarningGoalIds ? { ...viewSettings, hideCompletedGoals: false, hideInactiveGoals: false, fadeInactiveBranches: false } : viewSettings), [deleteWarningGoalIds, viewSettings]);
    const sequencingScopeIds = useMemo(() => (
        fractalData && !showGoalModal && sequencingGoalId && sequencingGoalId === String(selectedNodeId)
            ? getSequencingScope(fractalData, sequencingGoalId)
            : null
    ), [fractalData, selectedNodeId, sequencingGoalId, showGoalModal]);
    // Only the flow tree previews drafts (create-mode branch or sequence order); goal details keep reading the saved tree.
    const flowTreeData = useMemo(() => {
        if (showGoalModal && draftGoal) {
            const withDraft = injectDraftGoal(fractalData, draftGoal);
            if (draftGoal.sequenceDraft?.stepIds?.length >= 2) {
                return applySequenceDraft(withDraft, draftGoal.sequenceDraft);
            }
            return withDraft;
        }
        return sequencingScopeIds ? applySequenceDraft(fractalData, sequenceDraft) : fractalData;
    }, [draftGoal, fractalData, sequenceDraft, sequencingScopeIds, showGoalModal]);
    const todayInTimezone = useMemo(
        () => getISOYMDInTimezone(new Date(), timezone || 'UTC'),
        [timezone]
    );
    const activePrograms = useMemo(
        () => getActivePrograms(programs, todayInTimezone).map((program, index) => ({
            ...program,
            displayColor: getProgramColor(program, index),
        })),
        [programs, todayInTimezone]
    );
    const scopedProgram = useMemo(
        () => activePrograms.find((program) => String(program.id) === String(scopedProgramId)) || null,
        [activePrograms, scopedProgramId]
    );
    const programScopeGoalIds = useMemo(() => {
        if (!scopedProgram || !fractalData) return null;
        return buildProgramRenderScopeGoalIds(
            fractalData,
            getProgramMetricScopeGoalIds(scopedProgram, fractalData),
        );
    }, [fractalData, scopedProgram]);
    // Goal details mark goals outside the program the page is scoped to.
    const goalDetailProgramScope = useMemo(() => (
        programScopeGoalIds ? { goalIds: programScopeGoalIds, name: scopedProgram?.name || 'this program' } : null
    ), [programScopeGoalIds, scopedProgram]);
    const surfaceGoals = useMemo(
        () => Array.from(flowtreeMaps.nodeById.values()),
        [flowtreeMaps.nodeById]
    );
    const hiddenInactiveGoalIds = useMemo(() => {
        if (!viewSettings.hideInactiveGoals) return null;
        return getInactiveNodeIds(
            flowtreeMaps.nodeById,
            flowtreeMaps.childrenById,
            evidenceGoalIds || new Set()
        );
    }, [evidenceGoalIds, flowtreeMaps, viewSettings.hideInactiveGoals]);
    const visibleGoalIds = useMemo(() => {
        if (!fractalData) return [];
        const allowedIds = programScopeGoalIds;
        const selectedLineageIds = sequencingScopeIds
            || (selectedNodeId ? getLineagePath(fractalData, selectedNodeId) : null);
        const activeLineageIds = new Set();
        if (hiddenInactiveGoalIds && evidenceGoalIds) {
            evidenceGoalIds.forEach((goalId) => {
                let current = goalId;
                while (current) {
                    const node = flowtreeMaps.nodeById.get(current);
                    if (node?.paused || node?.attributes?.paused) break;
                    activeLineageIds.add(current);
                    current = flowtreeMaps.parentById.get(current) || null;
                }
            });
        }
        const visible = [];
        const visited = new Set();
        const walk = (node) => {
            if (!node) return;
            const id = getGoalNodeId(node);
            const key = id == null ? null : String(id);
            if (!key || visited.has(key)) return;
            if (allowedIds && !allowedIds.has(key)) return;
            if (selectedLineageIds && !selectedLineageIds.has(key)) return;
            if (viewSettings.hideCompletedGoals && Boolean(node.attributes?.completed || node.completed)) return;
            if (hiddenInactiveGoalIds?.has(key) && !activeLineageIds.has(key)) return;
            visited.add(key);
            visible.push(key);
            const children = Array.isArray(node.children) ? node.children : [];
            children.forEach(walk);
        };
        walk(fractalData);
        return visible;
    }, [evidenceGoalIds, flowtreeMaps, fractalData, hiddenInactiveGoalIds, programScopeGoalIds,
        selectedNodeId, sequencingScopeIds, viewSettings.hideCompletedGoals]);
    const [hoveredMetricGoalIds, setHoveredMetricGoalIds] = useState(null);
    const [isReplayActive, setIsReplayActive] = useState(false);
    const handleToggleReplay = useCallback(() => {
        setIsReplayActive((prev) => !prev);
    }, []);
    const activeMetricGoalIds = !isReplayActive && hoveredMetricGoalIds && viewSettings.hoverSpotlight !== false
        ? hoveredMetricGoalIds
        : visibleGoalIds;
    const needsReplayTimeline = isReplayActive && (
        viewSettings.showMetricsOverlay
        || viewSettings.showTimeSplit !== false
        || viewSettings.showEffortHeatmap !== false
    );
    const { data: flowtreeMetricsSummary } = useFlowtreeSessionMetrics(
        rootId,
        activeMetricGoalIds,
        {
            enabled: viewSettings.showMetricsOverlay || needsReplayTimeline,
            days: activeGoalWindowDays,
            keepPrevious: true,
            includeTimeline: isReplayActive,
        }
    );
    // The time split on each edge: the evidence window, or all time (planning/inheritance-and-flowtree-time-2026-12.md).
    const { data: goalTimeStats = null } = useGoalTimeStats(
        rootId,
        viewSettings.timeSplitAllTime ? null : activeGoalWindowDays,
        { enabled: viewSettings.showTimeSplit !== false || viewSettings.showEffortHeatmap !== false },
    );
    const typeToZoomCandidates = useMemo(() => (
        getVisibleGoalSearchCandidates(fractalData, {
            selectedNodeId,
            hideCompletedGoals: viewSettings.hideCompletedGoals,
            hiddenInactiveGoalIds,
            allowedGoalIds: programScopeGoalIds,
            focusGoalIds: sequencingScopeIds,
        })
    ), [fractalData, hiddenInactiveGoalIds, programScopeGoalIds, selectedNodeId, sequencingScopeIds,
        viewSettings.hideCompletedGoals]);
    const typeToZoomResults = useMemo(() => (
        getGoalSearchMatches(typeToZoomCandidates, typeToZoomQuery)
    ), [typeToZoomCandidates, typeToZoomQuery]);
    const activeDuplicateGroup = typeToZoomResults.activeDuplicateGroup;
    const activeDuplicateCount = activeDuplicateGroup?.length || 0;
    const visibleMatchCount = typeToZoomResults.matches.length;
    const activeCycleGroup = isTypeToZoomLocked ? typeToZoomResults.matches : activeDuplicateGroup;
    const activeCycleCount = activeCycleGroup?.length || 0;
    const cycleZoomTargetIsCurrent = Boolean(
        cycleZoomTargetNodeId && activeCycleGroup?.some((match) => match.id === cycleZoomTargetNodeId)
    );
    const effectiveZoomTargetNodeId = isTypeToZoomOpen && typeToZoomQuery && !isTypeToZoomLocked && visibleMatchCount === 1
        ? typeToZoomResults.matches[0].id
        : (cycleZoomTargetIsCurrent ? cycleZoomTargetNodeId : null);
    const duplicateCycleDisplay = activeDuplicateCount > 1
        ? `${(duplicateCycleIndex % activeDuplicateCount) + 1}/${activeDuplicateCount}`
        : null;
    const lockedCycleDisplay = isTypeToZoomLocked && activeCycleCount > 0
        ? `${(duplicateCycleIndex % activeCycleCount) + 1}/${activeCycleCount}`
        : null;

    const clearTypeToZoomSearch = useCallback(() => {
        setTypeToZoomQuery('');
        setIsTypeToZoomOpen(false);
        setIsTypeToZoomLocked(false);
        setDuplicateCycleIndex(0);
        setCycleZoomTargetNodeId(null);
    }, []);

    useEffect(() => {
        if (!rootId) {
            navigate('/');
            return;
        }
        setActiveRootId(rootId);
        removeLocalStorageValue('fractal_recent_root_id');
        if (user?.id) {
            writeLocalStorageValue(`fractal_recent_root_id:${user.id}`, rootId);
        }

        return () => setActiveRootId(null);
    }, [rootId, navigate, setActiveRootId, user?.id]);

    useEffect(() => {
        if (programsLoading || !scopedProgramId) return;
        if (!activePrograms.some((program) => String(program.id) === String(scopedProgramId))) {
            setScopedProgramId(null);
        }
    }, [activePrograms, programsLoading, scopedProgramId, setScopedProgramId]);

    const isSidebarOpen = showGoalModal || !!sidebarMode;
    const surfaceViewMode = isSidebarOpen && !isMobile ? 'scoped' : 'overview';

    const applySurfaceTreeView = useCallback((config, mode = surfaceViewMode, mobileOverride = configViewportIsMobile, options = {}) => {
        if (options.respectStoredPreferences !== false && shouldPreserveFlowTreePreferencesRef.current) {
            return;
        }
        const activeConfig = getSurfaceModeConfig(config, mode, { mobile: mobileOverride });
        const treeId = getTreePanelId(activeConfig?.panel_contents);
        const treeView = treeId ? activeConfig.panel_contents[treeId]?.treeView : null;
        if (!treeView) return;
        setViewSettings({
            fadeInactiveBranches: !!treeView.fadeInactiveBranches,
            hideInactiveGoals: !!treeView.hideInactiveGoals,
            hideCompletedGoals: !!treeView.hideCompletedGoals,
            showMetricsOverlay: !!treeView.showMetricsOverlay,
            showTimeSplit: treeView.showTimeSplit !== false,
            timeSplitAllTime: !!treeView.timeSplitAllTime,
        });
        if (treeView.mode === 'tree' || treeView.mode === 'hierarchy') {
            setGoalsViewMode(treeView.mode);
        }
    }, [
        configViewportIsMobile,
        setGoalsViewMode,
        setViewSettings,
        shouldPreserveFlowTreePreferencesRef,
        surfaceViewMode,
    ]);

    // Load the default surface (if any) into the working config when surfaces
    // resolve, and hydrate the tree's view settings from its tree panel. On
    // mobile we load the mobile_config variant (seeding it from desktop if the
    // surface predates mobile support).
    const loadSurfaceConfig = useCallback((surface, mobileOverride = null, options = {}) => {
        const targetIsMobile = mobileOverride ?? isMobile;
        let desktopConfig = null;
        let mobileConfig = null;
        if (surface) {
            desktopConfig = sanitizeSurfaceConfig(surface.desktop_config);
            mobileConfig = sanitizeSurfaceConfig(surface.mobile_config, { mobile: true })
                || seedMobileFromDesktop(surface.desktop_config);
        }
        const effectiveDesktop = desktopConfig || getDefaultSurfaceConfig();
        const effectiveMobile = mobileConfig || getDefaultSurfaceConfig({ mobile: true });
        const effective = targetIsMobile ? effectiveMobile : effectiveDesktop;
        setSurfaceDrafts({ desktop: effectiveDesktop, mobile: effectiveMobile });
        setWorkingConfig(effective);
        setActiveSurfaceId(surface?.id || null);
        setConfigViewportIsMobile(targetIsMobile);
        setIsSurfaceDirty(false);
        applySurfaceTreeView(effective, surfaceViewMode, targetIsMobile, options);
    }, [applySurfaceTreeView, isMobile, surfaceViewMode]);

    useEffect(() => {
        if (showSurfaceConfiguration) return;
        setIsConfigureMode(false);
        setSelectedPanelId(null);
        setSurfacePointerCell(null);
        loadSurfaceConfig(null, configViewportIsMobile);
    }, [configViewportIsMobile, loadSurfaceConfig, showSurfaceConfiguration]);

    useEffect(() => {
        if (!rootId || workingConfig) return;
        const defaultSurface = surfaces.find((s) => s.is_default) || null;
        loadSurfaceConfig(defaultSurface);
    }, [rootId, surfaces, workingConfig, loadSurfaceConfig]);

    useEffect(() => {
        if (!rootId || !workingConfig || configViewportIsMobile === isMobile) return;
        const surface = surfaces.find((s) => s.id === activeSurfaceId)
            || surfaces.find((s) => s.is_default)
            || null;
        const timer = window.setTimeout(() => loadSurfaceConfig(surface, isMobile), 0);
        return () => window.clearTimeout(timer);
    }, [
        activeSurfaceId,
        configViewportIsMobile,
        isMobile,
        loadSurfaceConfig,
        rootId,
        surfaces,
        workingConfig,
    ]);

    useEffect(() => {
        if (!workingConfig) return undefined;
        const timer = window.setTimeout(
            () => applySurfaceTreeView(workingConfig, surfaceViewMode, configViewportIsMobile),
            0
        );
        return () => window.clearTimeout(timer);
    }, [applySurfaceTreeView, configViewportIsMobile, surfaceViewMode, workingConfig]);

    // The effective config injects the live tree view settings into the tree
    // panel so the FlowTree options pane keeps driving the tree directly.
    const effectiveSurfaceConfig = useMemo(() => {
        const base = workingConfig || getDefaultSurfaceConfig({ mobile: configViewportIsMobile });
        const active = getSurfaceModeConfig(base, surfaceViewMode, { mobile: configViewportIsMobile });
        const treeId = getTreePanelId(active.panel_contents);
        if (!treeId) return active;
        const nextActive = {
            ...active,
            panel_contents: {
                ...active.panel_contents,
                [treeId]: {
                    kind: 'tree',
                    treeView: {
                        mode: goalsViewMode,
                        fadeInactiveBranches: viewSettings.fadeInactiveBranches,
                        hideInactiveGoals: viewSettings.hideInactiveGoals,
                        hideCompletedGoals: viewSettings.hideCompletedGoals,
                        showMetricsOverlay: viewSettings.showMetricsOverlay,
                        showTimeSplit: viewSettings.showTimeSplit !== false,
                        timeSplitAllTime: !!viewSettings.timeSplitAllTime,
                    },
                },
            },
        };
        return getSurfaceModeConfig(
            updateSurfaceModeConfig(base, surfaceViewMode, nextActive, { mobile: configViewportIsMobile }),
            surfaceViewMode,
            { mobile: configViewportIsMobile }
        );
    }, [workingConfig, goalsViewMode, viewSettings, configViewportIsMobile, surfaceViewMode]);


    const handleSurfaceConfigChange = useCallback((updater) => {
        setWorkingConfig((prev) => {
            const base = prev || getDefaultSurfaceConfig({ mobile: configViewportIsMobile });
            const active = getSurfaceModeConfig(base, surfaceViewMode, { mobile: configViewportIsMobile });
            const nextActive = typeof updater === 'function' ? updater(active) : updater;
            const next = updateSurfaceModeConfig(base, surfaceViewMode, nextActive, { mobile: configViewportIsMobile });
            setSurfaceDrafts((drafts) => ({
                ...drafts,
                [configViewportIsMobile ? 'mobile' : 'desktop']: next,
            }));
            return next;
        });
        setIsSurfaceDirty(true);
    }, [configViewportIsMobile, surfaceViewMode]);

    const surfaceSharedData = useMemo(() => ({
        rootId,
        goals: surfaceGoals,
        activities,
        activityGroups,
        programs,
        visibleGoalIds,
        activeGoalWindowDays,
        timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
    }), [rootId, surfaceGoals, activities, activityGroups, programs, visibleGoalIds, activeGoalWindowDays]);

    const buildSurfacePayload = useCallback(() => {
        // The working config corresponds to the selected target (desktop vs
        // mobile). Persist it to the matching field while preserving the other
        // draft or falling back to the existing surface.
        const existing = surfaces.find((s) => s.id === activeSurfaceId);
        if (configViewportIsMobile) {
            const desktop = surfaceDrafts.desktop
                || (existing?.desktop_config
                ? (sanitizeSurfaceConfig(existing.desktop_config) || getDefaultSurfaceConfig())
                : getDefaultSurfaceConfig());
            return { desktop_config: desktop, mobile_config: effectiveSurfaceConfig };
        }
        const mobile = surfaceDrafts.mobile
            || (existing?.mobile_config
                ? (sanitizeSurfaceConfig(existing.mobile_config, { mobile: true })
                    || seedMobileFromDesktop(effectiveSurfaceConfig))
                : seedMobileFromDesktop(effectiveSurfaceConfig));
        return { desktop_config: effectiveSurfaceConfig, mobile_config: mobile };
    }, [effectiveSurfaceConfig, surfaces, activeSurfaceId, configViewportIsMobile, surfaceDrafts]);

    const handleSurfaceConfigTargetChange = useCallback((target) => {
        const nextIsMobile = target === 'mobile';
        if (nextIsMobile === configViewportIsMobile) return;
        const currentKey = configViewportIsMobile ? 'mobile' : 'desktop';
        const nextKey = nextIsMobile ? 'mobile' : 'desktop';
        const nextDrafts = {
            ...surfaceDrafts,
            [currentKey]: effectiveSurfaceConfig,
        };
        let nextConfig = nextDrafts[nextKey];
        if (!nextConfig) {
            nextConfig = nextIsMobile
                ? seedMobileFromDesktop(nextDrafts.desktop || effectiveSurfaceConfig)
                : getDefaultSurfaceConfig();
            nextDrafts[nextKey] = nextConfig;
        }
        setSurfaceDrafts(nextDrafts);
        setWorkingConfig(nextConfig);
        setConfigViewportIsMobile(nextIsMobile);
        applySurfaceTreeView(nextConfig);
    }, [applySurfaceTreeView, configViewportIsMobile, effectiveSurfaceConfig, surfaceDrafts]);

    const handleEnterConfigureMode = useCallback(() => {
        setIsConfigureMode(true);
        setSelectedPanelId(null);
        setSurfacePointerCell(null);
    }, []);

    const handleCancelConfigureMode = useCallback(() => {
        const surface = surfaces.find((s) => s.id === activeSurfaceId)
            || surfaces.find((s) => s.is_default)
            || null;
        loadSurfaceConfig(surface, configViewportIsMobile);
        setIsConfigureMode(false);
        setSelectedPanelId(null);
        setSurfacePointerCell(null);
    }, [activeSurfaceId, configViewportIsMobile, loadSurfaceConfig, surfaces]);

    const handleSaveSurface = useCallback(async () => {
        const payload = buildSurfacePayload();
        try {
            if (activeSurfaceId) {
                await updateSurface({ layoutId: activeSurfaceId, ...payload });
            } else {
                const created = await createSurface({ name: 'My Surface', is_default: true, ...payload });
                if (created?.id) setActiveSurfaceId(created.id);
            }
            setIsSurfaceDirty(false);
            setIsConfigureMode(false);
            setSelectedPanelId(null);
            setSurfacePointerCell(null);
            notify.success('Surface saved');
        } catch {
            // usePageSurfaces owns the error toast.
        }
    }, [activeSurfaceId, buildSurfacePayload, updateSurface, createSurface]);

    const handleSaveSurfaceAs = useCallback(async (name) => {
        const trimmed = (name || '').trim();
        if (!trimmed) return;
        const payload = buildSurfacePayload();
        try {
            const created = await createSurface({ name: trimmed, ...payload });
            if (created?.id) {
                setActiveSurfaceId(created.id);
            }
            setIsSurfaceDirty(false);
            setIsConfigureMode(false);
            setSelectedPanelId(null);
            setSurfacePointerCell(null);
            notify.success('Surface saved');
        } catch {
            // usePageSurfaces owns the error toast.
        }
    }, [buildSurfacePayload, createSurface]);

    const handleSetDefaultSurface = useCallback(async () => {
        if (!activeSurfaceId) return;
        await setDefaultSurface(activeSurfaceId);
    }, [activeSurfaceId, setDefaultSurface]);

    const handleDeleteSurface = useCallback(async () => {
        if (!activeSurfaceId) return;
        await deleteSurface(activeSurfaceId);
        loadSurfaceConfig(null, configViewportIsMobile);
        setIsConfigureMode(false);
        setSelectedPanelId(null);
        setSurfacePointerCell(null);
    }, [activeSurfaceId, configViewportIsMobile, deleteSurface, loadSurfaceConfig]);

    const handleGoalsViewModeChange = useCallback((mode) => {
        shouldPreserveFlowTreePreferencesRef.current = true;
        setGoalsViewMode(mode);
        if (isConfigureMode) setIsSurfaceDirty(true);
    }, [isConfigureMode, setGoalsViewMode, shouldPreserveFlowTreePreferencesRef]);

    useEffect(() => {
        if (!isTypeToZoomOpen || !typeToZoomQuery) return undefined;

        if (typeToZoomIdleTimerRef.current) {
            clearTimeout(typeToZoomIdleTimerRef.current);
        }

        const idleDuration = isTypeToZoomLocked ? TYPE_TO_ZOOM_LOCKED_IDLE_MS : TYPE_TO_ZOOM_IDLE_MS;
        typeToZoomIdleTimerRef.current = setTimeout(() => {
            clearTypeToZoomSearch();
        }, idleDuration);

        return () => {
            if (typeToZoomIdleTimerRef.current) {
                clearTimeout(typeToZoomIdleTimerRef.current);
                typeToZoomIdleTimerRef.current = null;
            }
        };
    }, [
        clearTypeToZoomSearch,
        cycleZoomTargetNodeId,
        duplicateCycleIndex,
        isTypeToZoomLocked,
        isTypeToZoomOpen,
        typeToZoomQuery,
    ]);

    useEffect(() => () => {
        if (flowTreeScopeTransitionTimerRef.current) {
            clearTimeout(flowTreeScopeTransitionTimerRef.current);
        }
    }, []);

    useEffect(() => {
        if (!isTypeToZoomOpen) return undefined;

        const handleTypeToZoomKeyDown = (event) => {
            if (event.defaultPrevented) return;
            if (event.metaKey || event.ctrlKey || event.altKey) return;
            if (showGoalModal || alertData.isOpen) return;
            if (shouldIgnoreTypeToZoomKey(event)) return;

            if (event.key === 'Escape') {
                event.preventDefault();
                clearTypeToZoomSearch();
                return;
            }

            if (event.key === 'Backspace') {
                event.preventDefault();
                setTypeToZoomQuery((current) => current.slice(0, -1));
                setIsTypeToZoomOpen((current) => current && typeToZoomQuery.length > 1);
                setIsTypeToZoomLocked(false);
                setDuplicateCycleIndex(0);
                setCycleZoomTargetNodeId(null);
                return;
            }

            if (event.key === 'Enter' && typeToZoomQuery && visibleMatchCount > 0) {
                event.preventDefault();
                setIsTypeToZoomLocked(true);
                setDuplicateCycleIndex(0);
                setCycleZoomTargetNodeId(typeToZoomResults.matches[0].id);
                return;
            }

            if ((event.key === 'ArrowDown' || event.key === 'ArrowUp') && activeCycleCount > 1) {
                event.preventDefault();
                setDuplicateCycleIndex((current) => {
                    const direction = event.key === 'ArrowDown' ? 1 : -1;
                    const nextIndex = (current + direction + activeCycleCount) % activeCycleCount;
                    const nextTarget = activeCycleGroup[nextIndex];
                    if (nextTarget) setCycleZoomTargetNodeId(nextTarget.id);
                    return nextIndex;
                });
                return;
            }

            const queryCharacter = getQueryCharacter(event);
            if (queryCharacter) {
                event.preventDefault();
                setIsTypeToZoomOpen(true);
                setIsTypeToZoomLocked(false);
                setDuplicateCycleIndex(0);
                setCycleZoomTargetNodeId(null);
                setTypeToZoomQuery((current) => `${current}${queryCharacter}`);
            }
        };

        window.addEventListener('keydown', handleTypeToZoomKeyDown, true);
        return () => window.removeEventListener('keydown', handleTypeToZoomKeyDown, true);
    }, [
        activeCycleCount,
        activeCycleGroup,
        alertData.isOpen,
        clearTypeToZoomSearch,
        isTypeToZoomOpen,
        showGoalModal,
        typeToZoomQuery.length,
        typeToZoomQuery,
        typeToZoomResults.matches,
        visibleMatchCount,
    ]);

    useEffect(() => {
        const handleTypeToZoomStartKeyDown = (event) => {
            if (isTypeToZoomOpen || expandedChart.activeChart) return;
            if (event.defaultPrevented) return;
            if (event.metaKey || event.ctrlKey || event.altKey) return;
            if (showGoalModal || alertData.isOpen) return;
            if (shouldIgnoreTypeToZoomKey(event)) return;
            if (!isSearchCharacter(event.key)) return;

            event.preventDefault();
            setIsTypeToZoomOpen(true);
            setIsTypeToZoomLocked(false);
            setDuplicateCycleIndex(0);
            setCycleZoomTargetNodeId(null);
            setTypeToZoomQuery(event.key);
        };

        window.addEventListener('keydown', handleTypeToZoomStartKeyDown, true);
        return () => window.removeEventListener('keydown', handleTypeToZoomStartKeyDown, true);
    }, [alertData.isOpen, expandedChart.activeChart, isTypeToZoomOpen, showGoalModal]);

    useEffect(() => {
        if (!fractalData || !viewingGoal) return;
        const viewingId = getGoalNodeId(viewingGoal);
        const updatedGoal = findGoalNodeById(fractalData, viewingId);

        if (updatedGoal && updatedGoal !== viewingGoal) {
            setViewingGoal(updatedGoal);
        }
    }, [fractalData, viewingGoal]);

    // A write the demo refused already has its toast; an alert on top would only repeat it.
    const showFailure = (title, message, err) => {
        if (isDemoReadOnlyError(err)) return;
        showAlert(title, message + err.message);
    };

    useGoalDeepLink(fractalData, handleGoalNameClick);

    const handleUpdateNode = async (goalIdOrPayload, maybePayload) => {
        try {
            const payload = maybePayload || goalIdOrPayload;
            const nodeId = maybePayload
                ? goalIdOrPayload
                : (viewingGoal.id || viewingGoal.attributes?.id);
            const updated = await updateGoal(rootId, String(nodeId), payload);
            setViewingGoal(updated);
        } catch (err) {
            showFailure('Update Failed', 'Failed to update: ', err);
        }
    };

    const handleToggleCompletion = async (goalId, currentStatus, sequenceOptions = null) => {
        try {
            await toggleGoalCompletion(rootId, goalId, !currentStatus, sequenceOptions);
        } catch (err) {
            showFailure('Update Failed', 'Error updating completion: ', err);
        }
    };

    // The goal modal's Delete option has already confirmed, including any sequence choice.
    const handleDelete = async (goal, options = {}) => {
        if (!goal) return;

        try {
            await deleteGoal(rootId, getGoalNodeId(goal), options);
            setSidebarMode(null);
            setViewingGoal(null);
        } catch {
            // deleteGoal reports the failure; the goal stays open to try again.
        }
    };

    const handleCloseGoalDetails = useCallback(() => {
        dismissCreate(); setExternalHoveredGoalId(null); setSidebarMode(null); setViewingGoal(null);
    }, [dismissCreate]);

    useEffect(() => {
        if (!selectedNodeId || !programScopeGoalIds) return;
        if (!programScopeGoalIds.has(String(selectedNodeId))) {
            handleCloseGoalDetails();
        }
    }, [handleCloseGoalDetails, programScopeGoalIds, selectedNodeId]);

    if (rootId && location.pathname !== `/${rootId}/goals`) {
        return null;
    }

    if (loading || !fractalData) {
        return (
            <LoadingState variant="page" label="Loading your goals…" />
        );
    }

    const shouldShowMobileGoalModal = isMobile && isSidebarOpen;
    // Goal details for the selected goal: the desktop panel and the mobile modal.
    const viewGoalDetailProps = {
        isOpen: true, onClose: handleCloseGoalDetails, goal: viewingGoal, onUpdate: handleUpdateNode,
        onDelete: handleDelete, onAddChild: handleAddChildClick, onToggleCompletion: handleToggleCompletion,
        evidenceGoalIds, activityDefinitions: activities, rootId, treeData: fractalData, programs, activityGroups,
        onGoalSelect: handleGoalNameClick, onGoalHover: handleChildGoalHover, onSequencingChange: setSequenceDraft, onDeletePreviewChange: setDeletePreviewGoalId,
        chartExpansion: expandedChart.chartExpansion, programScope: goalDetailProgramScope,
    };
    const createGoalDetailProps = {
        ...createHost.formProps, onCreate: (goalData) => createGoal(rootId, goalData), treeData: fractalData,
        programScope: goalDetailProgramScope, activityDefinitions: activities, activityGroups, rootId,
        onGoalSelect: (goal) => { dismissCreate(); handleGoalNameClick(goal); },
    };
    const handleToggleViewSetting = (settingKey) => (event) => {
        const nextChecked = event.target.checked;
        const shouldTransitionScope = settingKey === 'hideInactiveGoals' || settingKey === 'hideCompletedGoals';
        shouldPreserveFlowTreePreferencesRef.current = true;
        if (isConfigureMode) setIsSurfaceDirty(true);

        if (!shouldTransitionScope) {
            setViewSettings((prev) => ({
                ...prev,
                [settingKey]: nextChecked
            }));
            return;
        }

        flowTreeRef.current?.startFadeOut?.();
        if (flowTreeScopeTransitionTimerRef.current) {
            clearTimeout(flowTreeScopeTransitionTimerRef.current);
        }
        flowTreeScopeTransitionTimerRef.current = setTimeout(() => {
            setViewSettings((prev) => ({
                ...prev,
                [settingKey]: nextChecked
            }));
            setFlowTreeScopeTransitionKey((prev) => prev + 1);
            flowTreeScopeTransitionTimerRef.current = null;
        }, FLOWTREE_SCOPE_TRANSITION_MS);
    };
    const handleProgramScopeChange = (programId) => {
        const nextProgramId = programId == null ? null : String(programId);
        if (nextProgramId === scopedProgramId) return;

        clearTypeToZoomSearch();
        flowTreeRef.current?.startFadeOut?.();
        if (flowTreeScopeTransitionTimerRef.current) {
            clearTimeout(flowTreeScopeTransitionTimerRef.current);
        }
        flowTreeScopeTransitionTimerRef.current = setTimeout(() => {
            setScopedProgramId(nextProgramId);
            setFlowTreeScopeTransitionKey((prev) => prev + 1);
            flowTreeScopeTransitionTimerRef.current = null;
        }, FLOWTREE_SCOPE_TRANSITION_MS);
    };
    return (
        <div className={`fractal-page-container ${styles.inlineBlock1}`}>
            <div className={`fractal-main-layout ${styles.inlineBlock2}`}>
                <div
                    className={`fractal-view-wrapper ${styles.viewWrapper} ${debugMode ? styles.viewWrapperDebug : ''}`}
                >
                    {/* The tree's controls leave with it while an expanded goal chart replaces it. */}
                    {!expandedChart.activeChart && (
                        <FlowTreeOptionsPane
                            isMobile={isMobile}
                            isMinimized={isOptionsPaneMinimized}
                            onToggleMinimized={() => setIsOptionsPaneMinimized((prev) => !prev)}
                            goalsViewMode={goalsViewMode}
                            onGoalsViewModeChange={handleGoalsViewModeChange}
                            viewSettings={viewSettings}
                            onToggleViewSetting={handleToggleViewSetting}
                            inactiveBranchTooltip={inactiveBranchTooltip}
                            hideInactiveTooltip={hideInactiveTooltip}
                            hideCompletedTooltip={hideCompletedTooltip}
                            activePrograms={activePrograms}
                            scopedProgramId={scopedProgramId}
                            onProgramScopeChange={handleProgramScopeChange}
                            isConfigureMode={showSurfaceConfiguration && isConfigureMode}
                            onToggleConfigureMode={showSurfaceConfiguration ? handleEnterConfigureMode : null}
                            onCancelConfigureMode={handleCancelConfigureMode}
                            surfaces={showSurfaceConfiguration ? surfaces : EMPTY_ARRAY}
                            activeSurfaceId={activeSurfaceId}
                            isSurfaceDirty={isSurfaceDirty}
                            onSelectSurface={showSurfaceConfiguration ? ((id) => loadSurfaceConfig(
                                surfaces.find((s) => s.id === id) || null,
                                configViewportIsMobile,
                                { respectStoredPreferences: false }
                            )) : null}
                            onSaveSurface={handleSaveSurface}
                            onSaveSurfaceAs={handleSaveSurfaceAs}
                            onSetDefaultSurface={handleSetDefaultSurface}
                            onDeleteSurface={handleDeleteSurface}
                            surfacePointerCell={surfacePointerCell}
                            surfaceConfigTarget={configViewportIsMobile ? 'mobile' : 'desktop'}
                            onSurfaceConfigTargetChange={handleSurfaceConfigTargetChange}
                            surfaceViewMode={surfaceViewMode}
                            isReplayActive={isReplayActive}
                            onToggleReplay={handleToggleReplay}
                        />
                    )}
                    {isTypeToZoomOpen && typeToZoomQuery && !expandedChart.activeChart && (
                        <div className="type-to-zoom-palette" role="status" aria-live="polite">
                            <div className="type-to-zoom-label">Find goal</div>
                            <div className="type-to-zoom-query">{renderTypeToZoomQuery(typeToZoomQuery)}</div>
                            <div className="type-to-zoom-meta">
                                {visibleMatchCount === 1
                                    ? '1 match'
                                    : `${visibleMatchCount} matches`}
                                {lockedCycleDisplay && (
                                    <span className="type-to-zoom-duplicate">Locked {lockedCycleDisplay}</span>
                                )}
                                {!lockedCycleDisplay && duplicateCycleDisplay && (
                                    <span className="type-to-zoom-duplicate">Duplicate {duplicateCycleDisplay}</span>
                                )}
                            </div>
                        </div>
                    )}
                    <PageSurface
                        activeConfig={effectiveSurfaceConfig}
                        onConfigChange={handleSurfaceConfigChange}
                        configureMode={showSurfaceConfiguration && isConfigureMode}
                        viewMode={surfaceViewMode}
                        selectedPanelId={selectedPanelId}
                        onSelectedPanelIdChange={setSelectedPanelId}
                        onPointerCellChange={setSurfacePointerCell}
                        sharedWidgetData={surfaceSharedData}
                        renderTree={() => (
                            <GoalTreeChartLayer
                                chart={expandedChart.activeChart}
                                isLeaving={expandedChart.isLeaving}
                                rootId={rootId}
                                goal={viewingGoal}
                                isMobile={isMobile}
                                onClose={expandedChart.collapseChart}
                            >
                            <FractalView
                                ref={flowTreeRef}
                                treeData={flowTreeData}
                                evidenceGoalIds={evidenceGoalIds}
                                metricsSummary={flowtreeMetricsSummary}
                                onMetricsScopeChange={setHoveredMetricGoalIds}
                                timeStats={goalTimeStats}
                                activeGoalWindowDays={activeGoalWindowDays}
                                activities={activities}
                                activityGroups={activityGroups}
                                programs={programs}
                                allowedGoalIds={deleteWarningGoalIds ? null : programScopeGoalIds}
                                focusGoalIds={deleteWarningGoalIds ? null : sequencingScopeIds}
                                deleteWarningGoalIds={deleteWarningGoalIds}
                                scopedProgramName={deleteWarningGoalIds ? null : (scopedProgram?.name || null)}
                                viewSettings={effectiveFlowTreeViewSettings}
                                scopeTransitionKey={flowTreeScopeTransitionKey}
                                onNodeClick={handleGoalNameClick}
                                selectedNodeId={effectiveSelectedNodeId}
                                zoomTargetNodeId={effectiveZoomTargetNodeId}
                                onAddChild={handleAddChildClick}
                                sidebarOpen={isSidebarOpen}
                                layoutMode={goalsViewMode}
                                isReplayActive={isReplayActive}
                                onExitReplay={() => setIsReplayActive(false)}
                                externalHoveredNodeId={externalHoveredGoalId}
                                key={`${rootId}-${goalsViewMode}`}
                            />
                            </GoalTreeChartLayer>
                        )}
                        renderDetail={() => (
                            <div className="surface-detail-window">
                                <div className="surface-detail-window-content">
                                    {showGoalModal ? (
                                        <Suspense fallback={<LoadingState label="Loading goal details…" />}>
                                            <GoalDetailModal
                                                {...createGoalDetailProps}
                                                key={`create-panel-${createHost.formKey}`}
                                                displayMode="panel"
                                            />
                                        </Suspense>
                                    ) : (
                                        <ErrorBoundary>
                                            <GoalDetailModal {...viewGoalDetailProps} displayMode="panel" />
                                        </ErrorBoundary>
                                    )}
                                </div>
                            </div>
                        )}
                    />
                </div>
            </div>

            {shouldShowMobileGoalModal && (
                <Suspense fallback={<LoadingState label="Loading goal details…" />}>
                    {showGoalModal
                        ? <GoalDetailModal {...createGoalDetailProps} key={`create-modal-${createHost.formKey}`} displayMode="modal" />
                        : <GoalDetailModal {...viewGoalDetailProps} displayMode="modal" />}
                </Suspense>
            )}

            <ConfirmationModal layer="top" {...createHost.replacePrompt} />
            <AlertModal
                isOpen={alertData.isOpen}
                onClose={() => setAlertData({ ...alertData, isOpen: false })}
                title={alertData.title}
                message={alertData.message}
            />
        </div>
    );
}

export default FractalGoals;
