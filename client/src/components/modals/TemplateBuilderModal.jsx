import React, { useMemo, useState } from 'react';
import { createPortal } from 'react-dom';
import { useParams } from 'react-router-dom';

import styles from './TemplateBuilderModal.module.css';
import Modal from '../atoms/Modal';
import ModalBody from '../atoms/ModalBody';
import ModalFooter from '../atoms/ModalFooter';
import Button from '../atoms/Button';
import IconButton from '../atoms/IconButton';
import { EditPencilIcon } from '../atoms/AppIcons';
import CloseIcon from '../atoms/CloseIcon';
import TrashIcon from '../atoms/TrashIcon';
import Tooltip from '../atoms/Tooltip';
import Input from '../atoms/Input';
import Select from '../atoms/Select';
import TextArea from '../atoms/TextArea';
import ActivitySelectorPanel from '../common/ActivitySelectorPanel';
import CircuitBuilderModal from '../circuits/CircuitBuilderModal';

import EmptyState from '../common/EmptyState';
import SectionHeader from '../common/SectionHeader';
import SessionTemplateNameBadge from '../common/SessionTemplateNameBadge';
import PlanTagEditor from '../prescriptions/PlanTagEditor';
import TemplateItemPlanEditor from './TemplateItemPlanEditor';
import useTemplateItemPlans from './useTemplateItemPlans';

import { summarizePrescription, withCircuitTags, withPrescriptionTags } from '../../utils/prescriptionModel';
import { prepareCircuitDefinitionCopy, prepareCircuitDefinitionDraft } from '../../utils/circuitDefinition';
import ModalBackdrop from '../atoms/ModalBackdrop';
import MobileSelectorSheet from '../common/MobileSelectorSheet';
import useIsMobile from '../../hooks/useIsMobile';
import {
    buildActivityGroupOptions,
    buildActivityPreview,
    buildInitialTemplate,
    buildTemplateActivityCatalogue,
    createSectionId,
    getTemplateItemKey,
    isTemplateCircuitItem,
} from './templateBuilderItems';
import {
    buildTemplateData,
    totalTemplateMinutes,
    moveSection,
    moveSectionItem,
    removeSection,
    removeSectionItem,
    validateSectionDraft,
    validateTemplate,
} from './templateBuilderState';

/** The section's activity picker: in place on a wide screen, a sheet over the builder on a phone. */
function ActivitySelectorPlacement({ isMobile, onClose, children }) {
    if (isMobile) return <MobileSelectorSheet onClose={onClose}>{children}</MobileSelectorSheet>;
    return <div className={styles.inlineActivitySelector}>{children}</div>;
}

function TemplateBuilderModalContent({
    onClose,
    onSave,
    editingTemplate,
    activities,
    activityGroups = [],
    initialTemplate,
    stackLevel = 0,
    onCreateCircuitDefinition,
}) {
    const [currentTemplate, setCurrentTemplate] = useState(initialTemplate);
    const [showSectionModal, setShowSectionModal] = useState(false);
    const [showActivityModal, setShowActivityModal] = useState(false);
    const [selectedSectionIndex, setSelectedSectionIndex] = useState(null);
    const [editingSectionIndex, setEditingSectionIndex] = useState(null);
    const [newSection, setNewSection] = useState({
        name: '',
        duration_minutes: '10',
        activities: [],
        default_activity_group_id: '',
    });
    const [alertModal, setAlertModal] = useState({ show: false, title: '', message: '' });
    const [circuitBuilder, setCircuitBuilder] = useState(null);
    const [circuitError, setCircuitError] = useState('');
    const [isSavingCircuit, setIsSavingCircuit] = useState(false);

    const isExistingTemplate = Boolean(editingTemplate?.id);
    // Sections pick activities and circuits through the picker's type toggle, so circuits
    // are not buried in the activity list's "Ungrouped" bucket.
    const sectionActivityDefinitions = useMemo(
        () => activities.filter((item) => !isTemplateCircuitItem(item)),
        [activities],
    );
    const sectionCircuits = useMemo(
        () => activities.filter(isTemplateCircuitItem),
        [activities],
    );
    const sectionCircuitById = useMemo(
        () => new Map(sectionCircuits.map((circuit) => [circuit.id, circuit])),
        [sectionCircuits],
    );
    const circuitByDefinitionId = useMemo(
        () => new Map(sectionCircuits.map((circuit) => [circuit.circuit_definition_id, circuit])),
        [sectionCircuits],
    );
    const { openPlanKeys, togglePlan, updatePrescription } = useTemplateItemPlans(setCurrentTemplate);
    const activityDefinitionById = useMemo(
        () => new Map(sectionActivityDefinitions.map((definition) => [definition.id, definition])),
        [sectionActivityDefinitions],
    );
    const totalDuration = totalTemplateMinutes(currentTemplate.sections);
    const activityGroupOptions = useMemo(
        () => buildActivityGroupOptions(activityGroups),
        [activityGroups]
    );
    const activityGroupLabelById = useMemo(
        () => new Map(activityGroupOptions.map((group) => [group.id, group.label])),
        [activityGroupOptions]
    );

    const resetSectionEditor = () => {
        setEditingSectionIndex(null);
        setNewSection({ name: '', duration_minutes: '10', activities: [], default_activity_group_id: '' });
        setShowSectionModal(false);
    };

    const isMobile = useIsMobile();
    const { rootId } = useParams();
    const resetActivityPicker = () => {
        setShowActivityModal(false);
        setSelectedSectionIndex(null);
    };

    const closeAlertModal = () => setAlertModal((previous) => ({ ...previous, show: false }));

    const handleAddSection = () => {
        const { error, duration } = validateSectionDraft(newSection);
        if (error) {
            setAlertModal({ show: true, title: 'Validation Error', message: error });
            return;
        }

        setCurrentTemplate((previous) => ({
            ...previous,
            sections: [
                ...previous.sections,
                {
                    ...newSection,
                    id: createSectionId(),
                    duration_minutes: duration,
                    default_activity_group_id: newSection.default_activity_group_id || null,
                },
            ],
        }));
        resetSectionEditor();
    };

    const handleEditSection = (index) => {
        const section = currentTemplate.sections[index];
        if (!section) {
            setAlertModal({ show: true, title: 'Validation Error', message: 'Unable to edit this section.' });
            return;
        }

        setNewSection({
            name: section.name || '',
            duration_minutes: String(section.duration_minutes || 10),
            activities: section.activities || [],
            default_activity_group_id: section.default_activity_group_id || '',
        });
        setEditingSectionIndex(index);
        setShowSectionModal(true);
    };

    const handleUpdateSection = () => {
        const { error, duration } = validateSectionDraft(newSection);
        if (error || editingSectionIndex === null) {
            setAlertModal({ show: true, title: 'Validation Error', message: error || 'Unable to edit this section.' });
            return;
        }

        setCurrentTemplate((previous) => {
            const updatedSections = [...previous.sections];
            updatedSections[editingSectionIndex] = {
                ...updatedSections[editingSectionIndex],
                name: newSection.name,
                duration_minutes: duration,
                default_activity_group_id: newSection.default_activity_group_id || null,
            };
            return {
                ...previous,
                sections: updatedSections,
            };
        });
        resetSectionEditor();
    };

    const handleOpenAddSection = () => {
        setNewSection({ name: '', duration_minutes: '10', activities: [], default_activity_group_id: '' });
        setEditingSectionIndex(null);
        setShowSectionModal(true);
    };

    const handleAddActivity = (activity) => {
        addItemToSection(selectedSectionIndex, buildActivityPreview(activity));
        resetActivityPicker();
    };

    const addItemToSection = (sectionIndex, item) => {
        setCurrentTemplate((previous) => {
            const updatedSections = [...previous.sections];
            const targetSection = updatedSections[sectionIndex];
            if (!targetSection) {
                return previous;
            }

            updatedSections[sectionIndex] = {
                ...targetSection,
                activities: [
                    ...(targetSection.activities || []),
                    // A client-assigned key keeps plan editors attached through reorders; the server keeps it.
                    { ...item, item_key: item.item_key || createSectionId() },
                ],
            };

            return {
                ...previous,
                sections: updatedSections,
            };
        });
    };

    const openCircuitBuilder = (mode, circuit = null) => {
        setCircuitError('');
        setCircuitBuilder({ mode, circuit, sectionIndex: selectedSectionIndex });
        resetActivityPicker();
    };

    const closeCircuitBuilder = () => {
        setCircuitBuilder(null);
        setCircuitError('');
    };

    // Creates the reusable circuit definition, then adds it to the section the picker was opened from.
    const saveCircuitDefinition = async (payload) => {
        if (!circuitBuilder) return;
        setCircuitError('');
        setIsSavingCircuit(true);
        try {
            const createdCircuit = await onCreateCircuitDefinition(payload);
            if (!createdCircuit?.id) {
                throw new Error('The circuit was created without a usable definition ID.');
            }
            const [circuitItem] = buildTemplateActivityCatalogue([], [createdCircuit]);
            addItemToSection(circuitBuilder.sectionIndex, buildActivityPreview(circuitItem));
            setCircuitBuilder(null);
        } catch (error) {
            setCircuitError(error?.response?.data?.error || error.message || 'Unable to create circuit');
        } finally {
            setIsSavingCircuit(false);
        }
    };

    const handleRemoveSection = (index) => setCurrentTemplate((previous) => removeSection(previous, index));
    const handleRemoveActivity = (sectionIndex, activityIndex) => setCurrentTemplate(
        (previous) => removeSectionItem(previous, sectionIndex, activityIndex),
    );
    const handleMoveSection = (index, direction) => setCurrentTemplate(
        (previous) => moveSection(previous, index, direction),
    );
    const handleMoveActivity = (sectionIndex, activityIndex, direction) => setCurrentTemplate(
        (previous) => moveSectionItem(previous, sectionIndex, activityIndex, direction),
    );

    const handleSave = () => {
        const error = validateTemplate(currentTemplate);
        if (error) {
            setAlertModal({ show: true, title: 'Validation Error', message: error });
            return;
        }
        onSave({
            name: currentTemplate.name,
            description: currentTemplate.description,
            template_data: buildTemplateData(currentTemplate, { totalDuration }),
        }, editingTemplate?.id);
    };

    const handleClose = () => {
        resetSectionEditor();
        resetActivityPicker();
        onClose();
    };

    return (
        <>
            <Modal
                isOpen={true}
                onClose={handleClose}
                title={isExistingTemplate ? 'Edit Template' : 'Create Template'}
                size="xl"
                className={styles.builderModal}
                bodyClassName={styles.builderBody}
                stackLevel={stackLevel}
            >
                <ModalBody className={styles.builderScrollBody}>
                    <div className={styles.contentArea}>
                        <div className={styles.formGroup}>
                            <Input
                                label="Template Name"
                                value={currentTemplate.name}
                                onChange={(event) => setCurrentTemplate((previous) => ({ ...previous, name: event.target.value }))}
                                placeholder="e.g., Morning Guitar Practice"
                                fullWidth
                            />
                        </div>

                        <div className={styles.formGroup}>
                            <TextArea
                                label="Description"
                                value={currentTemplate.description}
                                onChange={(event) => setCurrentTemplate((previous) => ({ ...previous, description: event.target.value }))}
                                placeholder="Describe this practice template..."
                                fullWidth
                            />
                        </div>

                        <div className={styles.sessionMetaGrid}>

                            <div className={styles.formGroup}>
                                <label htmlFor="template-builder-color" className={styles.label}>Template Color</label>
                                <div className={styles.colorRow}>
                                    <input
                                        id="template-builder-color"
                                        type="color"
                                        value={currentTemplate.templateColor}
                                        onChange={(event) => setCurrentTemplate((previous) => ({
                                            ...previous,
                                            templateColor: event.target.value,
                                        }))}
                                        className={styles.colorInput}
                                    />
                                    <span className={styles.colorValue}>{currentTemplate.templateColor}</span>
                                </div>
                            </div>
                        </div>

                        <div className={styles.previewRow}>
                            <span className={styles.label}>Preview</span>
                            <div className={styles.previewStack}>
                                <SessionTemplateNameBadge
                                    name={currentTemplate.name || 'Template Name'}
                                    color={currentTemplate.templateColor}
                                    size="md"
                                />
                            </div>
                        </div>

                            <div>
                                <div className={styles.actionBar}>
                                    <span className={styles.durationText}>
                                        Total Duration: <strong className={styles.durationValue}>{totalDuration} minutes</strong>
                                    </span>
                                    <Button
                                        variant="primary"
                                        size="sm"
                                        onClick={handleOpenAddSection}
                                    >
                                        + Add Section
                                    </Button>
                                </div>

                                <div>
                                    <h3 className={styles.sectionListTitle}>Sections</h3>
                                    {currentTemplate.sections.length === 0 ? (
                                        <EmptyState
                                            className={styles.emptyState}
                                            description='No sections yet. Click "Add Section" to start building your template.'
                                        />
                                    ) : (
                                        <div className={styles.sectionsContainer}>
                                            {currentTemplate.sections.map((section, sectionIndex) => (
                                                <div key={sectionIndex} className={styles.sectionCard}>
                                                    <SectionHeader
                                                        className={styles.sectionHeader}
                                                        contentClassName={styles.sectionInfo}
                                                        title={(
                                                            <strong className={styles.sectionName}>{section.name}</strong>
                                                        )}
                                                        actions={(
                                                            <div className={styles.sectionControls}>
                                                                <Tooltip label="Edit section" portal>
                                                                    <IconButton
                                                                        size="sm"
                                                                        variant="subtle"
                                                                        className={styles.sectionActionButton}
                                                                        onClick={() => handleEditSection(sectionIndex)}
                                                                        aria-label={`Edit section ${section.name}`}
                                                                    >
                                                                        <EditPencilIcon size={13} />
                                                                    </IconButton>
                                                                </Tooltip>
                                                                <Tooltip label="Move section up" portal>
                                                                    <IconButton
                                                                        size="sm"
                                                                        variant="subtle"
                                                                        className={styles.sectionActionButton}
                                                                        onClick={() => handleMoveSection(sectionIndex, 'up')}
                                                                        disabled={sectionIndex === 0}
                                                                        aria-label={`Move section ${section.name} up`}
                                                                    >
                                                                        ↑
                                                                    </IconButton>
                                                                </Tooltip>
                                                                <Tooltip label="Move section down" portal>
                                                                    <IconButton
                                                                        size="sm"
                                                                        variant="subtle"
                                                                        className={styles.sectionActionButton}
                                                                        onClick={() => handleMoveSection(sectionIndex, 'down')}
                                                                        disabled={sectionIndex === currentTemplate.sections.length - 1}
                                                                        aria-label={`Move section ${section.name} down`}
                                                                    >
                                                                        ↓
                                                                    </IconButton>
                                                                </Tooltip>
                                                                <Tooltip label="Delete section" portal>
                                                                    <IconButton
                                                                        size="sm"
                                                                        variant="subtle"
                                                                        className={`${styles.sectionActionButton} ${styles.sectionActionDanger}`}
                                                                        onClick={() => handleRemoveSection(sectionIndex)}
                                                                        aria-label="Remove section"
                                                                    >
                                                                        <TrashIcon size={13} />
                                                                    </IconButton>
                                                                </Tooltip>
                                                            </div>
                                                        )}
                                                    />

                                                    <div className={styles.sectionMetaStack}>
                                                        <div className={styles.sectionSubheadingRow}>
                                                            <span className={styles.sectionDurationLabel}>
                                                                {section.duration_minutes} min
                                                            </span>
                                                            <p className={styles.sectionMeta}>
                                                                {section.activities?.length || 0} item{(section.activities?.length || 0) !== 1 ? 's' : ''}
                                                            </p>
                                                        </div>
                                                        {section.default_activity_group_id && (
                                                            <p className={styles.sectionMeta}>
                                                                Opens in {activityGroupLabelById.get(section.default_activity_group_id) || 'selected group'}
                                                            </p>
                                                        )}
                                                    </div>

                                                    <div className={styles.activitiesList}>
                                                        {(section.activities || []).map((activity, activityIndex) => {
                                                            const planKey = activity.item_key || `${sectionIndex}:${activityIndex}`;
                                                            const planCircuit = isTemplateCircuitItem(activity)
                                                                ? circuitByDefinitionId.get(activity.circuit_definition_id)
                                                                : null;
                                                            const planDefinition = planCircuit ? null : activityDefinitionById.get(activity.activity_id);
                                                            const canPlan = Boolean(planCircuit || planDefinition);
                                                            const isPlanOpen = openPlanKeys.has(planKey);
                                                            return (
                                                            <React.Fragment key={getTemplateItemKey(activity, activityIndex)}>
                                                            <div className={styles.activityItem}>
                                                                <div className={styles.activityInfo}>
                                                                    <div className={styles.activityName}>{activity.name}</div>
                                                                    <div className={styles.activityType}>
                                                                        {isTemplateCircuitItem(activity) ? 'Circuit' : 'Activity'}
                                                                    </div>
                                                                </div>
                                                                <div className={styles.activityActions}>
                                                                    <PlanTagEditor
                                                                        rootId={canPlan ? rootId : null}
                                                                        definition={planDefinition}
                                                                        scopeId={planCircuit?.id}
                                                                        tagIds={activity.prescription?.tags || []}
                                                                        editable={isPlanOpen}
                                                                        scopeLabel={planCircuit ? 'Circuit tags' : null}
                                                                        onChangeTags={(tagIds) => updatePrescription(
                                                                            sectionIndex,
                                                                            activityIndex,
                                                                            (planCircuit ? withCircuitTags : withPrescriptionTags)(
                                                                                activity.prescription,
                                                                                tagIds,
                                                                            ),
                                                                        )}
                                                                    />
                                                                </div>
                                                                <div className={styles.activityTrailingControls}>
                                                                    {canPlan && (
                                                                        <Button
                                                                            size="sm"
                                                                            variant="secondary"
                                                                            className={styles.planToggle}
                                                                            onClick={() => togglePlan(planKey)}
                                                                            aria-expanded={isPlanOpen}
                                                                            title="Planned values and notes"
                                                                        >
                                                                            {summarizePrescription(activity.prescription) || 'Plan'}
                                                                        </Button>
                                                                    )}
                                                                    <div className={styles.miniMoveGroup}>
                                                                        <Tooltip label="Move activity up" portal>
                                                                            <Button unstyled
                                                                                type="button"
                                                                                className={styles.miniMoveBtn}
                                                                                onClick={(event) => {
                                                                                    event.stopPropagation();
                                                                                    handleMoveActivity(sectionIndex, activityIndex, 'up');
                                                                                }}
                                                                                disabled={activityIndex === 0}
                                                                                aria-label={`Move ${activity.name} up`}
                                                                            >
                                                                                ↑
                                                                            </Button>
                                                                        </Tooltip>
                                                                        <Tooltip label="Move activity down" portal>
                                                                            <Button unstyled
                                                                                type="button"
                                                                                className={styles.miniMoveBtn}
                                                                                onClick={(event) => {
                                                                                    event.stopPropagation();
                                                                                    handleMoveActivity(sectionIndex, activityIndex, 'down');
                                                                                }}
                                                                                disabled={activityIndex === (section.activities || []).length - 1}
                                                                                aria-label={`Move ${activity.name} down`}
                                                                            >
                                                                                ↓
                                                                            </Button>
                                                                        </Tooltip>
                                                                    </div>
                                                                    <Button unstyled
                                                                        type="button"
                                                                        onClick={() => handleRemoveActivity(sectionIndex, activityIndex)}
                                                                        className={styles.removeActivityButton}
                                                                        aria-label="Remove activity"
                                                                    >
                                                                        <CloseIcon size={12} />
                                                                    </Button>
                                                                </div>
                                                            </div>
                                                            {canPlan && isPlanOpen && (
                                                                <div className={styles.planEditor}>
                                                                    <TemplateItemPlanEditor
                                                                        item={activity}
                                                                        definition={planDefinition}
                                                                        circuit={planCircuit}
                                                                        activityById={activityDefinitionById}
                                                                        idPrefix={`template-plan-${planKey}`}
                                                                        onChange={(prescription) => updatePrescription(sectionIndex, activityIndex, prescription)}
                                                                    />
                                                                </div>
                                                            )}
                                                            </React.Fragment>
                                                            );
                                                        })}
                                                        {!(showActivityModal && selectedSectionIndex === sectionIndex) && (
                                                            <Button unstyled
                                                                type="button"
                                                                onClick={() => {
                                                                    setSelectedSectionIndex(sectionIndex);
                                                                    setShowActivityModal(true);
                                                                }}
                                                                className={styles.addActivityPrompt}
                                                            >
                                                                + Add Activity
                                                            </Button>
                                                        )}

                                                        {showActivityModal && selectedSectionIndex === sectionIndex && (
                                                            <ActivitySelectorPlacement isMobile={isMobile} onClose={resetActivityPicker}>
                                                                <ActivitySelectorPanel
                                                                    activities={sectionActivityDefinitions}
                                                                    circuits={sectionCircuits}
                                                                    showTypeToggle={true}
                                                                    activityGroups={activityGroups}
                                                                    onClose={resetActivityPicker}
                                                                    onSelectActivity={handleAddActivity}
                                                                    onSelectCircuit={(circuit) => handleAddActivity(
                                                                        sectionCircuitById.get(circuit.id) || circuit,
                                                                    )}
                                                                    onCreateCircuitDefinition={onCreateCircuitDefinition
                                                                        ? (seed) => openCircuitBuilder('create', prepareCircuitDefinitionDraft(seed))
                                                                        : undefined}
                                                                    onCopyCircuitDefinition={onCreateCircuitDefinition
                                                                        ? (circuit) => openCircuitBuilder(
                                                                            'copy',
                                                                            prepareCircuitDefinitionCopy(circuit),
                                                                        )
                                                                        : undefined}
                                                                    selectionMode="multiple"
                                                                    showFooter={true}
                                                                    variant={isMobile ? 'modal' : 'panel'}
                                                                    allowGroupSelection={true}
                                                                    groupSelectionLabel="Select all"
                                                                    groupSelectedLabel="All selected"
                                                                    closeOnSelect={true}
                                                                    initialBrowseGroupId={section.default_activity_group_id || null}
                                                                />
                                                            </ActivitySelectorPlacement>
                                                        )}
                                                    </div>
                                                </div>
                                            ))}
                                        </div>
                                    )}
                                </div>
                            </div>
                    </div>
                </ModalBody>

                <ModalFooter className={styles.builderFooter}>
                    <Button variant="secondary" onClick={handleClose}>
                        Cancel
                    </Button>
                    <Button variant="success" onClick={handleSave}>
                        {isExistingTemplate ? 'Update Template' : 'Save Template'}
                    </Button>
                </ModalFooter>
            </Modal>

            {circuitBuilder && (
                <CircuitBuilderModal
                    isOpen
                    circuit={circuitBuilder.circuit}
                    isCopy={circuitBuilder.mode === 'copy'}
                    activities={sectionActivityDefinitions}
                    activityGroups={activityGroups}
                    onClose={closeCircuitBuilder}
                    onSave={saveCircuitDefinition}
                    errorMessage={circuitError}
                    isSaving={isSavingCircuit}
                    stackLevel={stackLevel + 1}
                />
            )}

            {/* Secondary dialogs portal to <body> like the builder itself; rendered inline they
                inherit a host page's stacking context (e.g. .page-reveal's transform) and sit
                hidden beneath the builder. */}
            {showSectionModal && createPortal(
                <ModalBackdrop
                    className={styles.secondaryModalOverlay}
                    onClose={resetSectionEditor}
                >
                    <div
                        className={styles.secondaryModalContent}
                        onClick={(event) => event.stopPropagation()}
                    >
                        <h2 className={styles.secondaryHeader}>
                            {editingSectionIndex !== null ? 'Edit Section' : 'Add Section'}
                        </h2>

                        <div className={styles.formGroup}>
                            <Input
                                label="Section Name"
                                value={newSection.name}
                                onChange={(event) => setNewSection({ ...newSection, name: event.target.value })}
                                placeholder="e.g., Warm-up"
                                fullWidth
                            />
                        </div>

                        <div className={styles.formGroup}>
                            <Input
                                type="number"
                                label="Duration (minutes)"
                                min="1"
                                value={newSection.duration_minutes}
                                onChange={(event) => setNewSection({ ...newSection, duration_minutes: event.target.value })}
                                fullWidth
                            />
                        </div>

                        <div className={styles.formGroup}>
                            <Select
                                label="Default Activity Group"
                                value={newSection.default_activity_group_id}
                                onChange={(event) => setNewSection({ ...newSection, default_activity_group_id: event.target.value })}
                                fullWidth
                            >
                                <option value="">No default group</option>
                                {activityGroupOptions.map((group) => (
                                    <option key={group.id} value={group.id}>
                                        {group.label}
                                    </option>
                                ))}
                            </Select>
                        </div>

                        <div className={styles.secondaryActions}>
                            <Button variant="secondary" onClick={resetSectionEditor}>
                                Cancel
                            </Button>
                            <Button
                                variant="success"
                                onClick={editingSectionIndex !== null ? handleUpdateSection : handleAddSection}
                            >
                                {editingSectionIndex !== null ? 'Update Section' : 'Add Section'}
                            </Button>
                        </div>
                    </div>
                </ModalBackdrop>,
                document.body,
            )}

            {alertModal.show && createPortal(
                <ModalBackdrop
                    className={`${styles.secondaryModalOverlay} ${styles.alertBackdrop}`}
                    onClose={closeAlertModal}
                >
                    <div
                        className={`${styles.secondaryModalContent} ${styles.inlineBlock1}`}
                       
                        onClick={(event) => event.stopPropagation()}
                    >
                        <h2 className={`${styles.alertTitle} ${alertModal.title === 'Error' ? styles.alertError : ''}`}>
                            {alertModal.title}
                        </h2>
                        <p className={styles.alertMessage}>
                            {alertModal.message}
                        </p>
                        <Button unstyled
                            type="button"
                            onClick={() => setAlertModal((previous) => ({ ...previous, show: false }))}
                            className={styles.alertButton}
                        >
                            OK
                        </Button>
                    </div>
                </ModalBackdrop>,
                document.body,
            )}
        </>
    );
}

function TemplateBuilderModal(props) {
    const { isOpen, editingTemplate, activities = [] } = props;
    if (!isOpen) {
        return null;
    }

    const modalKey = editingTemplate?.id ? `editing-${editingTemplate.id}` : 'new-template';

    return (
        <TemplateBuilderModalContent
            key={modalKey}
            {...props}
            initialTemplate={buildInitialTemplate(editingTemplate, activities)}
        />
    );
}

export default TemplateBuilderModal;
