function SvgIcon({
    children,
    size = 16,
    className = '',
    strokeWidth = 2,
    title,
    ...props
}) {
    return (
        <svg
            className={className}
            width={size}
            height={size}
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth={strokeWidth}
            strokeLinecap="round"
            strokeLinejoin="round"
            aria-hidden={title ? undefined : true}
            role={title ? 'img' : undefined}
            focusable="false"
            {...props}
        >
            {title ? <title>{title}</title> : null}
            {children}
        </svg>
    );
}

export function InfoIcon(props) {
    return (
        <SvgIcon {...props}>
            <circle cx="12" cy="12" r="9" />
            <path d="M12 11v5" />
            <path d="M12 7.5h.01" />
        </SvgIcon>
    );
}

export function FilterIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M3 5h18l-7 8.5V19l-4 2v-7.5L3 5Z" />
        </SvgIcon>
    );
}

export function FilterPlusIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M3 5h13l-5 6.5V18l-3 1.5v-8L3 5Z" />
            <path d="M18 13v6" />
            <path d="M15 16h6" />
        </SvgIcon>
    );
}

export function PaperclipIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="m21 11.5-8.6 8.6a5.5 5.5 0 0 1-7.8-7.8l8.6-8.6a3.7 3.7 0 0 1 5.2 5.2l-8.6 8.6a1.8 1.8 0 0 1-2.6-2.6l7.9-7.9" />
        </SvgIcon>
    );
}

export function AlertTriangleIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M10.3 4.4 2.9 17.2A2 2 0 0 0 4.6 20h14.8a2 2 0 0 0 1.7-2.8L13.7 4.4a2 2 0 0 0-3.4 0Z" />
            <path d="M12 9v4" />
            <path d="M12 17h.01" />
        </SvgIcon>
    );
}

export function CalendarIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="4" y="5" width="16" height="15" rx="3" />
            <path d="M8 3.5v3" />
            <path d="M16 3.5v3" />
            <path d="M4 9h16" />
            <path d="M8 13h2" />
            <path d="M14 13h2" />
            <path d="M8 17h2" />
        </SvgIcon>
    );
}

export function ClipboardIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="6" y="4.5" width="12" height="16" rx="2" />
            <path d="M9.5 4h5L15 6.5H9l.5-2.5Z" />
            <path d="M9 11h6" />
            <path d="M9 15h5" />
        </SvgIcon>
    );
}

export function ClockIcon(props) {
    return (
        <SvgIcon {...props}>
            <circle cx="12" cy="12" r="8.5" />
            <path d="M12 7.5V12l3 2" />
        </SvgIcon>
    );
}

export function LightningIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M13 3 5 13.5h6L10 21l8-10.5h-6L13 3Z" />
        </SvgIcon>
    );
}

export function EditPencilIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M4 20h4l11-11a2.8 2.8 0 0 0-4-4L4 16v4Z" />
            <path d="m13.5 6.5 4 4" />
        </SvgIcon>
    );
}

export function FolderIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M3.5 7.5A2.5 2.5 0 0 1 6 5h4l2 2h6a2.5 2.5 0 0 1 2.5 2.5v7A2.5 2.5 0 0 1 18 19H6a2.5 2.5 0 0 1-2.5-2.5v-9Z" />
            <path d="M3.5 9h17" />
        </SvgIcon>
    );
}

export function InboxIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M4 13 6.8 5.5A2.3 2.3 0 0 1 9 4h6a2.3 2.3 0 0 1 2.2 1.5L20 13v4a3 3 0 0 1-3 3H7a3 3 0 0 1-3-3v-4Z" />
            <path d="M4 13h5l1.5 2h3L15 13h5" />
            <path d="M12 4v6" />
            <path d="m9.5 7.5 2.5 2.5 2.5-2.5" />
        </SvgIcon>
    );
}

export function LightbulbIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M9 18h6" />
            <path d="M10 21h4" />
            <path d="M8.5 14.5A6 6 0 1 1 15.5 14c-.9.7-1.5 1.8-1.5 3h-4c0-1-.5-1.9-1.5-2.5Z" />
        </SvgIcon>
    );
}

export function NoteIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M6 3.5h8l4 4V19a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5.5a2 2 0 0 1 2-2Z" />
            <path d="M14 3.5V8h4" />
            <path d="M8 12h8" />
            <path d="M8 16h6" />
        </SvgIcon>
    );
}

export function PinIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="m14.5 4.5 5 5-3 3 1 3-2 2-4-4-5.5 5.5" />
            <path d="m9 6 9 9" />
        </SvgIcon>
    );
}

export function ImageIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="3" y="3" width="18" height="18" rx="2" />
            <circle cx="9" cy="9" r="2" />
            <path d="m21 15-3.1-3.1a2 2 0 0 0-2.8 0L6 21" />
        </SvgIcon>
    );
}

export function MusicIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M9 18V5l12-2v13" />
            <circle cx="6" cy="18" r="3" />
            <circle cx="18" cy="16" r="3" />
        </SvgIcon>
    );
}

export function VideoIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="2" y="6" width="14" height="12" rx="2" />
            <path d="m16 10 6-3.5v11L16 14" />
        </SvgIcon>
    );
}

export function PlayIcon(props) {
    return (
        <SvgIcon {...props} fill="currentColor" strokeWidth={0}>
            <path d="M8 5.5v13l10-6.5-10-6.5Z" />
        </SvgIcon>
    );
}

export function ResetIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M4 4v6h6" />
            <path d="M4.5 10a8 8 0 1 1-.5 4" />
        </SvgIcon>
    );
}

export function SparkleIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M12 3.5 13.8 9 19 10.8 13.8 12.6 12 18l-1.8-5.4L5 10.8 10.2 9 12 3.5Z" />
            <path d="m18.5 3.5.7 2 .8.8-.8.8-.7 2-.7-2-.8-.8.8-.8.7-2Z" />
        </SvgIcon>
    );
}

export function StarIcon(props) {
    return (
        <SvgIcon {...props} fill="currentColor" strokeWidth={0}>
            <path d="m12 3.8 2.4 5 5.5.8-4 3.9.9 5.5-4.8-2.6L7.2 19l.9-5.5-4-3.9 5.5-.8L12 3.8Z" />
        </SvgIcon>
    );
}

export function TargetIcon(props) {
    return (
        <SvgIcon {...props}>
            <circle cx="12" cy="12" r="8.5" />
            <circle cx="12" cy="12" r="4.5" />
            <circle cx="12" cy="12" r="1" fill="currentColor" strokeWidth={0} />
        </SvgIcon>
    );
}

export function ChevronRightIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="m9 6 6 6-6 6" />
        </SvgIcon>
    );
}

export function ChevronDownIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="m6 9 6 6 6-6" />
        </SvgIcon>
    );
}

export function ChevronUpIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="m6 15 6-6 6 6" />
        </SvgIcon>
    );
}

export function CopyIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="9" y="9" width="11" height="11" rx="2" />
            <path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1" />
        </SvgIcon>
    );
}

export function ArchiveIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="3" y="4" width="18" height="4" rx="1" />
            <path d="M5 8v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8" />
            <path d="M10 12h4" />
        </SvgIcon>
    );
}

export function ArchiveRestoreIcon(props) {
    return (
        <SvgIcon {...props}>
            <rect x="3" y="4" width="18" height="4" rx="1" />
            <path d="M5 8v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8" />
            <path d="M12 16v-5" />
            <path d="m9.5 13.5 2.5-2.5 2.5 2.5" />
        </SvgIcon>
    );
}

export function MergeIcon(props) {
    return (
        <SvgIcon {...props}>
            <path d="M6 3l6 7 6-7" />
            <path d="M12 10v11" />
            <path d="m9 18 3 3 3-3" />
        </SvgIcon>
    );
}
