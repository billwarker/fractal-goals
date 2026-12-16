import React, { useEffect, useState } from 'react';

import { FilterPlusIcon } from '../../atoms/AppIcons';
import Button from '../../atoms/Button';
import Input from '../../atoms/Input';
import FilterPickerField from '../../common/FilterPickerField';
import { formatDay } from './FilterConditions';
import CategoryPicker from './CategoryPicker';
import FilterModal from './FilterModal';
import NotesHeatmap from './NotesHeatmap';
import SavedFilters from './SavedFilters';
import styles from './NotesFilters.module.css';

const SEARCH_DELAY_MS = 300;

/** Search box that commits after typing pauses, so each keystroke doesn't refetch. */
function SearchField({ value, onChange, onCreateFilter }) {
    const [draft, setDraft] = useState(value);
    const [committed, setCommitted] = useState(value);
    if (value !== committed) {
        // The URL changed (cleared, back/forward): show it.
        setCommitted(value);
        setDraft(value);
    }
    useEffect(() => {
        if (draft === value) return undefined;
        const timer = setTimeout(() => onChange(draft), SEARCH_DELAY_MS);
        return () => clearTimeout(timer);
    }, [draft, value, onChange]);
    return (
        <div className={styles.search}>
            <Input
                unstyled
                type="search"
                aria-label="Search notes"
                placeholder='Words or "a phrase"'
                value={draft}
                onChange={(event) => setDraft(event.target.value)}
                onKeyDown={(event) => { if (event.key === 'Enter') onChange(draft); }}
            />
            <Button unstyled type="button" className={styles.searchAction} aria-label="Create filter"
                title="Create a saved filter from this search" onClick={() => onCreateFilter(draft)}>
                <FilterPlusIcon size={16} />
            </Button>
        </div>
    );
}

export default function NotesFilterControls({
    rootId, filters, apiFilters, updateFilters, selectedGoalNames = [], selectedActivityNames = [],
    onPickGoal, onPickActivities, saved,
}) {
    const [editing, setEditing] = useState(null); // { filter } to edit, or { searchText } to create.
    return (
        <div className={styles.controls}>
            <section className={styles.section} aria-labelledby="notes-heatmap-title">
                <div className={styles.sectionHeader}>
                    <h4 id="notes-heatmap-title">Notes Heatmap</h4>
                    {filters.day && (
                        <Button unstyled type="button" className={styles.linkButton} onClick={() => updateFilters({ day: null })}>
                            Show all days
                        </Button>
                    )}
                </div>
                {filters.day && <p className={styles.heatmapSummary}>Showing {formatDay(filters.day)}</p>}
                <NotesHeatmap rootId={rootId} apiFilters={apiFilters} selectedDay={filters.day}
                    onSelectDay={(day) => updateFilters({ day })} />
            </section>

            <section className={styles.section} aria-labelledby="notes-search-title">
                <div className={styles.sectionHeader}><h4 id="notes-search-title">Search</h4></div>
                <SearchField value={filters.text} onChange={(text) => updateFilters({ text })}
                    onCreateFilter={(searchText) => setEditing({ searchText })} />
            </section>

            <SavedFilters
                savedFilters={saved.savedFilters}
                activeIds={saved.activeIds}
                onToggle={saved.onToggle}
                onEdit={(filter) => setEditing({ filter })}
                onDelete={saved.onDelete}
            />

            <section className={styles.section} aria-labelledby="notes-category-title">
                <div className={styles.sectionHeader}>
                    <h4 id="notes-category-title">Categories</h4>
                    {filters.categories.length > 0 ? (
                        <Button unstyled type="button" className={styles.linkButton} onClick={() => updateFilters({ categories: [] })}>
                            Clear
                        </Button>
                    ) : <span className={styles.headerNote}>Any</span>}
                </div>
                <CategoryPicker value={filters.categories} labelledBy="notes-category-title"
                    onChange={(categories) => updateFilters({ categories })} />
            </section>

            {/* The same pickers, in the same order and form, as the Sessions filters. */}
            <section className={styles.section}>
                <FilterPickerField
                    title="Activities"
                    chooseLabel="Choose Activities"
                    count={filters.activityIds.length}
                    selectedNames={selectedActivityNames}
                    onChoose={onPickActivities}
                />
            </section>
            <section className={styles.section}>
                <FilterPickerField
                    title="Goals"
                    chooseLabel="Choose Goals"
                    count={filters.goalIds.length}
                    selectedNames={selectedGoalNames}
                    onChoose={onPickGoal}
                />
            </section>

            {editing && (
                <FilterModal
                    filter={editing.filter}
                    searchText={editing.searchText}
                    current={filters}
                    onSubmit={(name, spec) => (editing.filter ? saved.onUpdate(editing.filter, name, spec) : saved.onCreate(name, spec))}
                    onClose={() => setEditing(null)}
                />
            )}
        </div>
    );
}
