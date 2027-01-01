import Button from '../atoms/Button';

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

function MobileRadialIcon() {
    return (
        <svg className="mobile-goals-view-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <circle cx="12" cy="12" r="2.5" />
            <path d="M12 9.5V4" />
            <path d="M12 14.5V20" />
            <path d="M9.5 12H4" />
            <path d="M14.5 12H20" />
            <path d="M10.2 10.2L6.5 6.5" />
            <path d="M13.8 13.8L17.5 17.5" />
            <path d="M13.8 10.2L17.5 6.5" />
            <path d="M10.2 13.8L6.5 17.5" />
        </svg>
    );
}

export const MOBILE_VIEW_MODE_OPTIONS = [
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
    {
        value: 'radial',
        label: (
            <span className="flowtree-view-mode-tab-label">
                <MobileRadialIcon />
                <span>Radial</span>
            </span>
        ),
    },
];

/** The scoped program's name in its own colour, over the goal tree. */
export function ProgramScopeBadge({ program, className = '' }) {
    if (!program) return null;
    return (
        <div
            className={`flowtree-program-scope-context ${className}`.trim()}
            style={{ '--flowtree-program-color': program.displayColor }} /* one-off: dynamic program color custom property */
            title={`Goal tree scoped to ${program.name}`}
            aria-live="polite"
        >
            {program.name}
        </div>
    );
}

export function GoalsViewToggle({ goalsViewMode, onChange, className = '' }) {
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
            <Button
                unstyled
                type="button"
                className={`mobile-goals-view-toggle ${goalsViewMode === 'radial' ? 'mobile-goals-view-toggle-active' : ''}`}
                aria-label="Radial"
                title="Radial"
                onClick={() => onChange('radial')}
            >
                <MobileRadialIcon />
            </Button>
        </div>
    );
}
