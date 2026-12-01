/**
 * SessionNotesSidebar - Timeline of all notes
 * 
 * Displays a continuous timeline of notes from all sessions.
 * - Shows all notes sorted by date
 * - Highlights notes from the selected session
 * - Auto-scrolls to notes when a session is selected
 * - Selects session when a note is clicked
 */

import React, { useMemo } from 'react';
import { formatDateInTimezone } from '../../utils/dateUtils';
import { useTimezone } from '../../contexts/TimezoneContext';
import Button from '../atoms/Button';
import MarkdownNoteContent from '../notes/MarkdownNoteContent';
import './SessionNotesSidebar.css';

function SessionNotesSidebar({
    selectedNoteId,
    sessions = [],
    activities = [],
    onSelectSession,
    onSelectNote,
    onToggleCollapse,
    isMobile = false
}) {
    const { timezone } = useTimezone();

    const allNotes = useMemo(() => {
        const notes = [];

        sessions.forEach(session => {
            if (session.notes && session.notes.length > 0) {
                session.notes.forEach(note => {
                    notes.push({
                        ...note,
                        // Fallback to session ID if missing (shouldn't be)
                        session_id: note.session_id || session.id
                    });
                });
            }
        });

        // Sort descending (newest first)
        notes.sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
        return notes;
    }, [sessions]);

    // Format helpers
    const formatNoteTime = (dateString) => {
        if (!dateString) return '';
        return formatDateInTimezone(dateString, timezone, {
            month: 'short',
            day: 'numeric',
            hour: 'numeric',
            minute: '2-digit',
            hour12: true
        });
    };

    const getActivityName = (activityDefinitionId) => {
        if (!activityDefinitionId) return null;
        const activity = activities.find(a => a.id === activityDefinitionId);
        return activity?.name || 'Activity';
    };

    const getNoteContext = (note) => {
        if (note.context_type === 'session') {
            return { type: 'session', label: 'Session Note', className: 'context-session' };
        } else if (note.context_type === 'activity_instance' || note.context_type === 'set') {
            const activityName = getActivityName(note.activity_definition_id);
            return {
                type: 'activity',
                activityName: activityName || 'Activity',
                setIndex: note.set_index,
                className: 'context-activity'
            };
        }
        return { type: 'other', label: 'Note', className: '' };
    };

    const handleNoteClick = (e, note) => {
        e.stopPropagation();
        if (onSelectNote) onSelectNote(note.id);
        if (note.session_id && onSelectSession) {
            onSelectSession(note.session_id);
        }
    };

    return (
        <div className="session-notes-sidebar">
            <div className="sidebar-header">
                <div>
                    <h3 className="sidebar-title">Notes</h3>
                    <div className="sidebar-subtitle">
                        {allNotes.length} notes total
                    </div>
                </div>
                {onToggleCollapse && (
                    <Button
                        unstyled
                        type="button"
                        className="sidebar-collapse-button"
                        onClick={onToggleCollapse}
                        aria-label="Collapse notes panel"
                    >
                        {isMobile ? 'Hide' : 'Collapse'}
                    </Button>
                )}
            </div>

            <div className="sidebar-content">
                {allNotes.length === 0 ? (
                    <div className="sidebar-empty">
                        No notes found in any session.
                    </div>
                ) : (
                    <div className="notes-timeline">
                        {allNotes.map((note) => {
                            const context = getNoteContext(note);
                            const isSelected = note.id === selectedNoteId;

                            return (
                                <div
                                    key={note.id}
                                    className={`note-item ${isSelected ? 'selected' : ''}`}
                                    onClick={(e) => handleNoteClick(e, note)}
                                    style={{
                                        cursor: 'pointer',
                                        transition: 'all 0.2s',
                                        padding: '16px' // Explicit padding adjustment
                                    }}
                                >
                                    {context.type === 'activity' ? (
                                        <>
                                            <div style={{ marginBottom: '4px' }}>
                                                <span className={`note-context ${context.className}`} style={{ display: 'inline-block' }}>
                                                    {context.activityName}
                                                </span>
                                            </div>
                                            <div className="note-timestamp" style={{ display: 'flex', alignItems: 'center' }}>
                                                {context.setIndex !== null && context.setIndex !== undefined && (
                                                    <>
                                                        <span className="note-item-set-badge" style={{ fontSize: '10px' }}>Set {context.setIndex + 1}</span>
                                                        <span style={{ margin: '0 6px', color: '#666' }}>-</span>
                                                    </>
                                                )}
                                                {formatNoteTime(note.created_at)}
                                            </div>
                                        </>
                                    ) : (
                                        <>
                                            <div className={`note-context ${context.className}`}>
                                                {context.label}
                                            </div>
                                            <div className="note-timestamp">
                                                {formatNoteTime(note.created_at)}
                                            </div>
                                        </>
                                    )}
                                    <MarkdownNoteContent content={note.content} className="note-content" />
                                </div>
                            );
                        })}
                    </div>
                )}
            </div>
        </div>
    );
}

export default SessionNotesSidebar;
