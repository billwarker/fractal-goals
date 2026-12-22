import { useState } from 'react';

import Button from '../atoms/Button';
import Checkbox from '../atoms/Checkbox';
import Input from '../atoms/Input';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import Select from '../atoms/Select';
import { Text } from '../atoms/Typography';
import ViewToggleTabs from '../common/ViewToggleTabs';

const MOBILE_VIEW_MODE_OPTIONS = [
    {
        value: 'hierarchy',
        label: (
            <span className="flowtree-view-mode-tab-label">
                <MobileHierarchyIcon />
                <span>Hierarchy</span>
            </span>
        ),
    },
    {
        value: 'tree',
        label: (
            <span className="flowtree-view-mode-tab-label">
                <MobileTreeIcon />
                <span>Tree</span>
            </span>
        ),
    },
];

/** The scoped program's name in its own colour, over the goal tree. */
function ProgramScopeBadge({ program, className = '' }) {
    if (!program) return null;
    return (
        <div
            className={`flowtree-program-scope-context ${className}`.trim()}
            style={{ '--flowtree-program-color': program.displayColor }}
            title={`Goal tree scoped to ${program.name}`}
            aria-live="polite"
        >
            {program.name}
        </div>
    );
}

function MobileHierarchyIcon() {
    return (
        <svg className="mobile-goals-view-icon mobile-goals-hierarchy-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M7 3v18" />
            <path d="M7 8h10" />
            <path d="M7 14h9" />
            <path d="M16 14v5" />
            <path d="M16 19h5" />
        </svg>
    );
}

function MobileTreeIcon() {
    return (
        <svg className="mobile-goals-view-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M11 3v6" />
            <path d="M11 9L5 15" />
            <path d="M11 9l5 5" />
            <path d="M16 14l5 5" />
            <path d="M16 14l-5 5" />
        </svg>
    );
}

function GoalsViewToggle({ goalsViewMode, onChange, className = '' }) {
    return (
        <div className={`mobile-goals-view-toolbar ${className}`.trim()} aria-label="Mobile goals view">
            <Button
                unstyled
                type="button"
                className={`mobile-goals-view-toggle ${goalsViewMode === 'hierarchy' ? 'mobile-goals-view-toggle-active' : ''}`}
                aria-label="Hierarchy"
                title="Hierarchy"
                onClick={() => onChange('hierarchy')}
            >
                <MobileHierarchyIcon />
            </Button>
            <Button
                unstyled
                type="button"
                className={`mobile-goals-view-toggle ${goalsViewMode === 'tree' ? 'mobile-goals-view-toggle-active' : ''}`}
                aria-label="Tree"
                title="Tree"
                onClick={() => onChange('tree')}
            >
                <MobileTreeIcon />
            </Button>
        </div>
    );
}

const timeSplitTooltip = "Each line shows its goal's share of the activity time among its siblings. Hover or tap a line for its time and last activity.";

export default function FlowTreeOptionsPane({
    isMobile,
    isMinimized,
    onToggleMinimized,
    goalsViewMode,
    onGoalsViewModeChange,
    viewSettings,
    onToggleViewSetting,
    inactiveBranchTooltip,
    hideInactiveTooltip,
    hideCompletedTooltip,
    activePrograms = [],
    scopedProgramId = null,
    onProgramScopeChange,
    isConfigureMode = false,
    onToggleConfigureMode,
    onCancelConfigureMode,
    surfaces = [],
    activeSurfaceId = null,
    isSurfaceDirty = false,
    onSelectSurface,
    onSaveSurface,
    onSaveSurfaceAs,
    onSetDefaultSurface,
    onDeleteSurface,
    surfacePointerCell = null,
    surfaceConfigTarget = 'desktop',
    onSurfaceConfigTargetChange,
    surfaceViewMode = 'overview',
}) {
    const [isNamingSurface, setIsNamingSurface] = useState(false);
    const [surfaceNameDraft, setSurfaceNameDraft] = useState('');
    const [isViewSettingsOpen, setIsViewSettingsOpen] = useState(false);

    const handleSaveAsSubmit = (event) => {
        event.preventDefault();
        const name = surfaceNameDraft.trim();
        if (!name) return;
        onSaveSurfaceAs?.(name);
        setSurfaceNameDraft('');
        setIsNamingSurface(false);
    };

    const handleCancelSaveAs = () => {
        setSurfaceNameDraft('');
        setIsNamingSurface(false);
    };
    const scopedProgram = activePrograms.find((program) => String(program.id) === String(scopedProgramId)) || null;
    const currentViewLabel = goalsViewMode === 'hierarchy' ? 'Hierarchy View' : 'Tree View';

    const renderFilterChecks = (checkClassName = 'flowtree-options-check', { includeMetricsOverlay = true } = {}) => (
        <>
            <Checkbox
                className={checkClassName}
                label={<span title={inactiveBranchTooltip}>Fade inactive branches</span>}
                checked={viewSettings.fadeInactiveBranches}
                onChange={onToggleViewSetting('fadeInactiveBranches')}
            />
            <Checkbox
                className={checkClassName}
                label={<span title={hideInactiveTooltip}>Hide inactive goals</span>}
                checked={viewSettings.hideInactiveGoals}
                onChange={onToggleViewSetting('hideInactiveGoals')}
            />
            <Checkbox
                className={checkClassName}
                label={<span title={hideCompletedTooltip}>Hide completed goals</span>}
                checked={viewSettings.hideCompletedGoals}
                onChange={onToggleViewSetting('hideCompletedGoals')}
            />
            {includeMetricsOverlay && (
                <Checkbox
                    className={checkClassName}
                    label="Show metrics overlay"
                    checked={viewSettings.showMetricsOverlay}
                    onChange={onToggleViewSetting('showMetricsOverlay')}
                />
            )}
            <Checkbox
                className={checkClassName}
                label={<span title={timeSplitTooltip}>Show time split</span>}
                checked={viewSettings.showTimeSplit !== false}
                onChange={onToggleViewSetting('showTimeSplit')}
            />
            {viewSettings.showTimeSplit !== false && (
                <Checkbox
                    className={checkClassName}
                    label="Time split over all time"
                    checked={Boolean(viewSettings.timeSplitAllTime)}
                    onChange={onToggleViewSetting('timeSplitAllTime')}
                />
            )}
        </>
    );

    const renderProgramChecks = (checkClassName = 'flowtree-options-check') => activePrograms.map((program) => {
        const isScoped = String(scopedProgramId) === String(program.id);
        return (
            <Checkbox
                key={program.id}
                className={`${checkClassName} flowtree-program-scope-check`}
                containerStyle={{ '--flowtree-program-color': program.displayColor }}
                label={(
                    <span
                        className="flowtree-program-scope-label"
                        style={{ '--flowtree-program-color': program.displayColor }}
                        title={`Only show goals in ${program.name}, including their ancestors and descendants.`}
                    >
                        Scope to {program.name}
                    </span>
                )}
                checked={isScoped}
                onChange={() => onProgramScopeChange?.(isScoped ? null : program.id)}
            />
        );
    });

    const renderSurfaceControls = () => onToggleConfigureMode && (
        <div className="flowtree-options-surface">
            {isConfigureMode && (
                <div className={`flowtree-surface-mode flowtree-surface-mode-${surfaceViewMode}`}>
                    <span>Editing</span>
                    <strong>{surfaceViewMode === 'scoped' ? 'Scoped' : 'Overview'}</strong>
                    <em>{isSurfaceDirty ? 'Unsaved' : 'Saved'}</em>
                </div>
            )}
            {isConfigureMode && (
                <div className="flowtree-cell-tracker" aria-live="polite">
                    {surfacePointerCell ? (
                        <>
                            <span>Cell {surfacePointerCell.x},{surfacePointerCell.y}</span>
                            <span>{surfacePointerCell.columns}x{surfacePointerCell.rows}</span>
                            <span>
                                {Math.round(surfacePointerCell.relativeX * 100)}%,{Math.round(surfacePointerCell.relativeY * 100)}%
                            </span>
                            <span>R{surfacePointerCell.fromRight} B{surfacePointerCell.fromBottom}</span>
                        </>
                    ) : (
                        <span>Hover grid cells</span>
                    )}
                </div>
            )}
            {isConfigureMode && onSurfaceConfigTargetChange && (
                <div className="flowtree-surface-target" aria-label="Surface layout target">
                    <Button
                        unstyled
                        type="button"
                        className={`flowtree-surface-target-btn ${surfaceConfigTarget === 'desktop' ? 'flowtree-surface-target-btn-active' : ''}`}
                        onClick={() => onSurfaceConfigTargetChange('desktop')}
                    >
                        Desktop
                    </Button>
                    <Button
                        unstyled
                        type="button"
                        className={`flowtree-surface-target-btn ${surfaceConfigTarget === 'mobile' ? 'flowtree-surface-target-btn-active' : ''}`}
                        onClick={() => onSurfaceConfigTargetChange('mobile')}
                    >
                        Mobile
                    </Button>
                </div>
            )}
            {!isConfigureMode && (
                <div className="flowtree-options-surface-row">
                    {surfaces.length > 0 && (
                        <Select
                            unstyled
                            className="flowtree-surface-select"
                            value={activeSurfaceId || ''}
                            onChange={(e) => onSelectSurface?.(e.target.value || null)}
                            aria-label="Surface layout"
                        >
                            <option value="">Default</option>
                            {surfaces.map((s) => (
                                <option key={s.id} value={s.id}>
                                    {s.name}{s.is_default ? ' (default)' : ''}
                                </option>
                            ))}
                        </Select>
                    )}
                    <Button
                        unstyled
                        type="button"
                        className="flowtree-surface-btn flowtree-surface-btn-primary"
                        onClick={onToggleConfigureMode}
                    >
                        Configure
                    </Button>
                </div>
            )}
            {isConfigureMode && (
                <div className="flowtree-options-surface-actions flowtree-options-surface-actions-primary">
                    <Button unstyled type="button" className="flowtree-surface-btn flowtree-surface-btn-primary" onClick={onSaveSurface}>
                        Save
                    </Button>
                    <Button unstyled type="button" className="flowtree-surface-btn" onClick={onCancelConfigureMode}>
                        Cancel
                    </Button>
                </div>
            )}
            {isConfigureMode && (
                <div className="flowtree-options-surface-actions">
                    {!isNamingSurface && (
                        <Button unstyled type="button" className="flowtree-surface-btn" onClick={() => setIsNamingSurface(true)}>
                            Save as...
                        </Button>
                    )}
                    {activeSurfaceId && (
                        <Button unstyled type="button" className="flowtree-surface-btn" onClick={onSetDefaultSurface}>
                            Set default
                        </Button>
                    )}
                    {activeSurfaceId && (
                        <Button unstyled type="button" className="flowtree-surface-btn flowtree-surface-btn-danger" onClick={onDeleteSurface}>
                            Delete
                        </Button>
                    )}
                </div>
            )}
            {isConfigureMode && isNamingSurface && (
                <form className="flowtree-surface-save-as" onSubmit={handleSaveAsSubmit}>
                    <Input
                        unstyled
                        className="flowtree-surface-name-input"
                        type="text"
                        value={surfaceNameDraft}
                        onChange={(event) => setSurfaceNameDraft(event.target.value)}
                        placeholder="Surface name"
                        aria-label="Surface name"
                        autoFocus
                    />
                    <div className="flowtree-options-surface-actions flowtree-options-surface-actions-primary">
                        <Button
                            unstyled
                            type="submit"
                            className="flowtree-surface-btn flowtree-surface-btn-primary"
                            disabled={!surfaceNameDraft.trim()}
                        >
                            Save copy
                        </Button>
                        <Button unstyled type="button" className="flowtree-surface-btn" onClick={handleCancelSaveAs}>
                            Cancel
                        </Button>
                    </div>
                </form>
            )}
        </div>
    );

    if (isMobile) {
        return (
            <>
                <div className="flowtree-options-pane flowtree-options-pane-mobile">
                    <ProgramScopeBadge program={scopedProgram} className="flowtree-program-scope-badge" />
                    <Button
                        unstyled
                        type="button"
                        className="flowtree-mobile-view-btn"
                        onClick={() => setIsViewSettingsOpen(true)}
                        aria-haspopup="dialog"
                        aria-expanded={isViewSettingsOpen}
                    >
                        View Settings
                    </Button>
                </div>
                <Modal
                    isOpen={isViewSettingsOpen}
                    onClose={() => setIsViewSettingsOpen(false)}
                    title="View Settings"
                    size="sm"
                >
                    <ModalBody className="flowtree-view-settings-modal-body" noPadding>
                        <div className="flowtree-view-settings-section">
                            <Text as="div" size="xs" color="secondary" weight="medium">View Mode</Text>
                            <ViewToggleTabs
                                items={MOBILE_VIEW_MODE_OPTIONS}
                                value={goalsViewMode}
                                onChange={onGoalsViewModeChange}
                                ariaLabel="View mode"
                                semantics="radio"
                            />
                        </div>
                        <div className="flowtree-view-settings-section flowtree-view-settings-checks">
                            {renderFilterChecks('flowtree-view-settings-check', { includeMetricsOverlay: false })}
                        </div>
                        {activePrograms.length > 0 && (
                            <div className="flowtree-view-settings-section flowtree-view-settings-checks flowtree-view-settings-divider">
                                {renderProgramChecks('flowtree-view-settings-check')}
                            </div>
                        )}
                    </ModalBody>
                </Modal>
            </>
        );
    }

    return (
        <div className={`flowtree-options-pane ${isMinimized ? 'flowtree-options-pane-minimized' : ''}`}>
            <ProgramScopeBadge program={scopedProgram} />
            <div className="flowtree-options-header">
                <div className="flowtree-options-title">
                    {currentViewLabel}
                </div>
                <div className="flowtree-options-header-actions">
                    <GoalsViewToggle
                        goalsViewMode={goalsViewMode}
                        onChange={onGoalsViewModeChange}
                        className="mobile-goals-view-toolbar-integrated"
                    />
                    <Button
                        unstyled
                        type="button"
                        className="flowtree-options-minimize-btn"
                        onClick={onToggleMinimized}
                        aria-label={isMinimized ? 'Expand tree view options' : 'Minimize tree view options'}
                        title={isMinimized ? 'Expand' : 'Minimize'}
                    >
                        {isMinimized ? '+' : '-'}
                    </Button>
                </div>
            </div>
            {!isMinimized && (
                <>
                    {renderFilterChecks()}
                    {renderProgramChecks()}
                    {renderSurfaceControls()}
                </>
            )}
        </div>
    );
}
