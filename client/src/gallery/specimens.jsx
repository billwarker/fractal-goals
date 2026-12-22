/**
 * The component gallery's specimens (planning/iphone-component-parity-system-2026-11-30.md §2): every
 * catalogued primitive in each variant, size and state, with fixed sample data. The spec extractor
 * (scripts/extract-component-specs.mjs) measures each one as rendered; the iPhone gallery renders the
 * same ids.
 *
 * `component` is the catalogue id. `parts` names inner elements to measure as well as the root, by
 * selector within the specimen. `target` finds the root in the page instead, for one that renders
 * through a portal.
 */
import React from 'react';

import ActionToast from '../components/atoms/ActionToast';
import AnimatedGoalIcon from '../components/atoms/AnimatedGoalIcon';
import { InfoIcon } from '../components/atoms/AppIcons';
import Badge from '../components/atoms/Badge';
import BrandMark from '../components/atoms/BrandMark';
import CheckIcon from '../components/atoms/CheckIcon';
import ChevronIcon from '../components/atoms/ChevronIcon';
import CompletionCheckIcon from '../components/atoms/CompletionCheckIcon';
import CompletionPauseIcon from '../components/atoms/CompletionPauseIcon';
import CreateNoteIcon from '../components/atoms/CreateNoteIcon';
import DisclosureButton from '../components/atoms/DisclosureButton';
import EditIcon from '../components/atoms/EditIcon';
import ExpandIcon from '../components/atoms/ExpandIcon';
import GoalIcon from '../components/atoms/GoalIcon';
import InheritanceArrowIcon from '../components/atoms/InheritanceArrowIcon';
import LinkIcon from '../components/atoms/LinkIcon';
import Linkify from '../components/atoms/Linkify';
import ModalBody from '../components/atoms/ModalBody';
import ModalFooter from '../components/atoms/ModalFooter';
import PanelFooter from '../components/atoms/PanelFooter';
import PanningText from '../components/atoms/PanningText';
import PlusIcon from '../components/atoms/PlusIcon';
import ProgramName from '../components/atoms/ProgramName';
import StorageProviderIcon from '../components/atoms/StorageProviderIcon';
import TrashIcon from '../components/atoms/TrashIcon';
import Button from '../components/atoms/Button';
import Card from '../components/atoms/Card';
import Checkbox from '../components/atoms/Checkbox';
import CloseButton from '../components/atoms/CloseButton';
import CloseIcon from '../components/atoms/CloseIcon';
import DropdownMenu, { DropdownMenuItem } from '../components/atoms/DropdownMenu';
import Modal from '../components/atoms/Modal';
import { GoalLevelsContext } from '../contexts/GoalLevelsContext';
import { GoalPickerPanel } from '../components/goals/GoalPicker';
import DeleteButton from '../components/atoms/DeleteButton';
import AddItemButton from '../components/atoms/AddItemButton';
import IconButton from '../components/atoms/IconButton';
import Input from '../components/atoms/Input';
import Radio from '../components/atoms/Radio';
import RemoveButton from '../components/atoms/RemoveButton';
import Select from '../components/atoms/Select';
import SmartBadge from '../components/atoms/SmartBadge';
import Spinner from '../components/atoms/Spinner';
import Switch from '../components/atoms/Switch';
import TextArea from '../components/atoms/TextArea';
import { Heading, Text } from '../components/atoms/Typography';
import ActivityTagBadges from '../components/common/ActivityTagBadges';
import CardCornerActionButton from '../components/common/CardCornerActionButton';
import CompletionCheckBadge from '../components/common/CompletionCheckBadge';
import EmptyState from '../components/common/EmptyState';
import FilterPickerField from '../components/common/FilterPickerField';
import GoalNameBadge from '../components/common/GoalNameBadge';
import LoadingState from '../components/common/LoadingState';
import MetaField from '../components/common/MetaField';
import SectionHeader from '../components/common/SectionHeader';
import SelectableCard from '../components/common/SelectableCard';
import SessionTemplateNameBadge from '../components/common/SessionTemplateNameBadge';
import SessionTemplateTypePill from '../components/common/SessionTemplateTypePill';
import SidePaneHeader from '../components/common/SidePaneHeader';
import SidePaneHeaderButton from '../components/common/SidePaneHeaderButton';
import StatusState from '../components/common/StatusState';
import StepContainer from '../components/common/StepContainer';
import TagChipPicker from '../components/common/TagChipPicker';
import ViewToggleTabs from '../components/common/ViewToggleTabs';
import HeaderButton from '../components/layout/HeaderButton';
import { ChartError, ChartLoading } from '../components/analytics/ChartStates';
import ChartTitle from '../components/analytics/ChartTitle';
import ActivitySummaryRail from '../components/common/ActivitySummaryRail';
import CompletionButton from '../components/common/CompletionButton';
import StepHeader from '../components/createSession/StepHeader';
import MarkdownNoteContent from '../components/notes/MarkdownNoteContent';
import ProgramDayStatusMark from '../components/programs/ProgramDayStatusMark';
import SettingsSection, { SettingsRow } from '../components/settings/SettingsSection';
import MobilePageFooter from '../components/layout/MobilePageFooter';
import PageHeader from '../components/layout/PageHeader';
import ResponsiveSidePane from '../components/layout/ResponsiveSidePane';
import SheetHandle from '../components/layout/SheetHandle';

const noop = () => {};
const cross = (left, right) => left.flatMap((a) => right.map((b) => [a, b]));
const FIELD = { label: 'label', field: 'input, select, textarea', error: '[role="alert"]' };
const TABS = [{ value: 'goals', label: 'Goals' }, { value: 'sessions', label: 'Sessions' }, { value: 'notes', label: 'Notes' }];
const TAG_CATALOG = { tags: [{ id: 'tag-a', name: 'Technique', color: '#4f9cf9' }, { id: 'tag-b', name: 'Speed' }], families: [] };
const ICONS = [
    ['info', 'atoms/AppIcons', InfoIcon], ['check', 'atoms/CheckIcon', CheckIcon], ['chevron', 'atoms/ChevronIcon', ChevronIcon],
    ['close', 'atoms/CloseIcon', CloseIcon], ['createNote', 'atoms/CreateNoteIcon', CreateNoteIcon], ['edit', 'atoms/EditIcon', EditIcon],
    ['expand', 'atoms/ExpandIcon', ExpandIcon], ['inheritanceArrow', 'atoms/InheritanceArrowIcon', InheritanceArrowIcon],
    ['link', 'atoms/LinkIcon', LinkIcon], ['plus', 'atoms/PlusIcon', PlusIcon], ['trash', 'atoms/TrashIcon', TrashIcon],
];
const GOAL_SHAPES = ['circle', 'square', 'triangle', 'diamond', 'hexagon', 'star', 'twelve-point-star', 'check'];
const TAGS = [{ id: 'tag-a', name: 'Technique', color: '#4f9cf9' }, { id: 'tag-b', name: 'Speed' }];

export const SPECIMENS = [
    ...cross(['primary', 'secondary', 'success', 'danger', 'ghost'], ['sm', 'md', 'lg']).map(([variant, size]) => ({
        id: `button.${variant}.${size}`, component: 'atoms/Button',
        render: () => <Button variant={variant} size={size}>Save</Button>,
    })),
    { id: 'button.primary.md.disabled', component: 'atoms/Button', render: () => <Button disabled>Save</Button> },
    { id: 'button.secondary.md.fullWidth', component: 'atoms/Button', render: () => <Button variant="secondary" fullWidth>Save</Button> },
    { id: 'button.secondary.xs', component: 'atoms/Button', render: () => <Button variant="secondary" size="xs">Copy</Button> },
    { id: 'button.link.sm', component: 'atoms/Button', render: () => <Button variant="link" size="sm">View plan</Button> },
    { id: 'button.dangerOutline.sm', component: 'atoms/Button', render: () => <Button variant="dangerOutline" size="sm">Remove</Button> },
    { id: 'button.chip.sm', component: 'atoms/Button', render: () => <Button variant="chip" size="sm">Last 90 days</Button> },
    { id: 'button.chip.sm.active', component: 'atoms/Button', render: () => <Button variant="chip" size="sm" active>Last 90 days</Button> },

    ...cross(['neutral', 'info', 'success', 'warning', 'danger', 'accent'], ['sm', 'md']).map(([variant, size]) => ({
        id: `badge.${variant}.${size}`, component: 'atoms/Badge',
        render: () => <Badge variant={variant} size={size}>Label</Badge>,
    })),
    { id: 'badge.neutral.md.square', component: 'atoms/Badge', render: () => <Badge pill={false}>Label</Badge> },

    ...cross(['ghost', 'plain', 'subtle', 'danger'], ['sm', 'md', 'lg']).map(([variant, size]) => ({
        id: `iconButton.${variant}.${size}`, component: 'atoms/IconButton',
        render: () => <IconButton variant={variant} size={size} aria-label="Close"><CloseIcon size={16} /></IconButton>,
    })),
    { id: 'closeButton.md', component: 'atoms/CloseButton', render: () => <CloseButton onClick={noop} /> },
    { id: 'removeButton.sm', component: 'atoms/RemoveButton', render: () => <RemoveButton aria-label="Remove" onClick={noop} /> },
    { id: 'deleteButton', component: 'atoms/DeleteButton', render: () => <DeleteButton onClick={noop} /> },
    { id: 'addItemButton', component: 'atoms/AddItemButton', render: () => <AddItemButton onClick={noop}>+ Add activity</AddItemButton> },
    { id: 'cardCornerAction', component: 'common/CardCornerActionButton', render: () => <CardCornerActionButton label="Remove" onClick={noop} /> },

    { id: 'input.default', component: 'atoms/Input', parts: FIELD, render: () => <Input label="Name" defaultValue="Scales" /> },
    { id: 'input.placeholder', component: 'atoms/Input', parts: FIELD, render: () => <Input label="Name" placeholder="Goal name" /> },
    { id: 'input.error', component: 'atoms/Input', parts: FIELD, render: () => <Input label="Name" defaultValue="" error="A name is required" /> },
    { id: 'input.disabled', component: 'atoms/Input', parts: FIELD, render: () => <Input label="Name" defaultValue="Scales" disabled /> },
    { id: 'input.sm', component: 'atoms/Input', parts: FIELD, render: () => <Input label="Value" size="sm" defaultValue="120" /> },
    { id: 'input.bare', component: 'atoms/Input', parts: FIELD, render: () => <Input aria-label="Search" size="sm" bare placeholder="Search…" /> },
    { id: 'select.default', component: 'atoms/Select', parts: FIELD, render: () => <Select label="Level" defaultValue="a"><option value="a">Short term goal</option></Select> },
    { id: 'select.sm', component: 'atoms/Select', parts: FIELD, render: () => <Select label="Sort" size="sm" bare defaultValue="a"><option value="a">Newest</option></Select> },
    { id: 'textArea.default', component: 'atoms/TextArea', parts: FIELD, render: () => <TextArea label="Notes" defaultValue="Practise slowly." rows={3} /> },

    { id: 'checkbox.checked', component: 'atoms/Checkbox', parts: { box: 'span:first-of-type', label: 'span:last-of-type' }, render: () => <Checkbox label="Completed" checked onChange={noop} /> },
    { id: 'checkbox.unchecked', component: 'atoms/Checkbox', parts: { box: 'span:first-of-type', label: 'span:last-of-type' }, render: () => <Checkbox label="Completed" checked={false} onChange={noop} /> },
    { id: 'checkbox.disabled', component: 'atoms/Checkbox', parts: { box: 'span:first-of-type', label: 'span:last-of-type' }, render: () => <Checkbox label="Completed" checked disabled onChange={noop} /> },
    { id: 'radio.checked', component: 'atoms/Radio', parts: { control: 'input' }, render: () => <Radio name="g-radio" label="Daily" defaultChecked /> },
    { id: 'radio.unchecked', component: 'atoms/Radio', parts: { control: 'input' }, render: () => <Radio name="g-radio-2" label="Weekly" /> },
    { id: 'switch.on', component: 'atoms/Switch', parts: { thumb: 'span' }, render: () => <Switch checked onChange={noop} aria-label="On" /> },
    { id: 'switch.off', component: 'atoms/Switch', parts: { thumb: 'span' }, render: () => <Switch checked={false} onChange={noop} aria-label="Off" /> },
    { id: 'switch.disabled', component: 'atoms/Switch', parts: { thumb: 'span' }, render: () => <Switch checked disabled onChange={noop} aria-label="Disabled" /> },

    ...[1, 2, 3, 4, 5, 6].map((level) => ({
        id: `heading.h${level}`, component: 'atoms/Typography', render: () => <Heading level={level}>Heading</Heading>,
    })),
    ...cross(['2xs', 'xs', 'sm', 'md', 'base', 'lg', 'xl'], ['normal']).map(([size]) => ({
        id: `text.${size}`, component: 'atoms/Typography', render: () => <Text size={size}>Body text</Text>,
    })),
    ...['secondary', 'muted', 'brand', 'success', 'danger'].map((color) => ({
        id: `text.md.${color}`, component: 'atoms/Typography', render: () => <Text color={color}>Body text</Text>,
    })),
    ...['medium', 'semibold', 'bold'].map((weight) => ({
        id: `text.md.${weight}`, component: 'atoms/Typography', render: () => <Text weight={weight}>Body text</Text>,
    })),

    ...['sm', 'md', 'lg'].map((size) => ({ id: `spinner.${size}`, component: 'atoms/Spinner', render: () => <Spinner size={size} /> })),
    ...['sm', 'md', 'lg'].map((padding) => ({
        id: `card.${padding}`, component: 'atoms/Card', render: () => <Card padding={padding}>Card content</Card>,
    })),
    { id: 'smartBadge.all', component: 'atoms/SmartBadge', parts: { letter: ':scope > :first-child' }, render: () => <SmartBadge color="#4f9cf9" /> },
    { id: 'smartBadge.partial', component: 'atoms/SmartBadge', parts: { met: ':scope > :first-child', unmet: ':scope > :nth-child(3)' }, render: () => <SmartBadge color="#4f9cf9" status={{ specific: true, measurable: true, achievable: false, reviewed: false, timeBound: true }} /> },

    ...['secondary', 'primary', 'tertiary', 'danger'].map((variant) => ({
        id: `headerButton.${variant}`, component: 'layout/HeaderButton', render: () => <HeaderButton variant={variant}>Options</HeaderButton>,
    })),
    ...['secondary', 'primary'].map((variant) => ({
        id: `sidePaneHeaderButton.${variant}`, component: 'common/SidePaneHeaderButton', render: () => <SidePaneHeaderButton variant={variant}>Done</SidePaneHeaderButton>,
    })),
    {
        id: 'sidePaneHeader', component: 'common/SidePaneHeader',
        parts: { title: '[class*="title"]', subtitle: '[class*="subtitle"]', actions: '[class*="actions"]' },
        render: () => <SidePaneHeader title="Filters" subtitle="12 sessions" actions={<SidePaneHeaderButton>Done</SidePaneHeaderButton>} />,
    },
    ...['fill', 'header', 'compact'].map((size) => ({
        id: `toggleTabs.${size}`, component: 'common/ViewToggleTabs', parts: { selected: '[aria-selected="true"]', tab: '[aria-selected="false"]' },
        render: () => <ViewToggleTabs items={TABS} value="goals" onChange={noop} ariaLabel="View" size={size} idPrefix={`gallery-${size}`} />,
    })),
    {
        id: 'sectionHeader', component: 'common/SectionHeader', parts: { title: '[class*="title"]', meta: '[class*="meta"]' },
        render: () => <SectionHeader title="Activities" meta="4 items" actions={<HeaderButton>Edit</HeaderButton>} />,
    },
    { id: 'selectableCard.selected', component: 'common/SelectableCard', render: () => <SelectableCard isSelected onClick={noop}>Morning practice</SelectableCard> },
    { id: 'selectableCard.unselected', component: 'common/SelectableCard', render: () => <SelectableCard onClick={noop}>Morning practice</SelectableCard> },
    { id: 'metaField', component: 'common/MetaField', parts: { label: ':scope > :first-child', value: ':scope > :last-child' }, render: () => <MetaField label="Started" value="9:30 AM" /> },
    { id: 'emptyState', component: 'common/EmptyState', parts: { title: 'h3', description: 'p', action: 'button' }, render: () => <EmptyState title="No sessions yet" description="Start one to see it here." actionLabel="Start session" onAction={noop} /> },
    { id: 'emptyState.compact', component: 'common/EmptyState', parts: { title: 'h3' }, render: () => <EmptyState compact title="No notes" /> },
    { id: 'statusState', component: 'common/StatusState', parts: { title: 'h2', description: 'p', action: 'button' }, render: () => <StatusState title="Offline" description="Changes will sync later." actionLabel="Retry" onAction={noop} /> },
    { id: 'stepContainer', component: 'common/StepContainer', render: () => <StepContainer>Step content</StepContainer> },
    ...[['done', { checked: true }], ['inProgress', { checked: false, inProgress: true }], ['paused', { checked: false, paused: true }], ['empty', { checked: false }]].map(([state, props]) => ({
        id: `completionCheck.${state}`, component: 'common/CompletionCheckBadge', render: () => <CompletionCheckBadge {...props} label="Completion" />,
    })),
    ...['sm', 'feed', 'md', 'lg', 'xl'].map((size) => ({
        id: `templateNameBadge.${size}`, component: 'common/SessionTemplateNameBadge', render: () => <SessionTemplateNameBadge name="Morning practice" color="#4f9cf9" size={size} />,
    })),
    { id: 'activityTagBadges', component: 'common/ActivityTagBadges', parts: { tag: ':scope > *' }, render: () => <ActivityTagBadges tags={TAGS} /> },
    ...ICONS.map(([name, component, icon]) => ({ id: `icon.${name}`, component, render: () => React.createElement(icon) })),
    { id: 'icon.completionCheck', component: 'atoms/CompletionCheckIcon', render: () => <CompletionCheckIcon checked /> },
    // Only ever drawn inside CompletionCheckBadge, which gives the inline span its size.
    {
        id: 'icon.completionInProgress', component: 'atoms/CompletionInProgressIcon', target: '[data-gallery-id="icon.completionInProgress"] span[aria-hidden="true"]',
        render: () => <CompletionCheckBadge checked={false} inProgress label="In progress" />,
    },
    { id: 'icon.completionPause', component: 'atoms/CompletionPauseIcon', render: () => <CompletionPauseIcon /> },
    { id: 'icon.storageProvider', component: 'atoms/StorageProviderIcon', render: () => <StorageProviderIcon provider="dropbox" /> },
    { id: 'brandMark', component: 'atoms/BrandMark', render: () => <BrandMark /> },
    ...GOAL_SHAPES.map((shape) => ({
        id: `goalIcon.${shape}`, component: 'atoms/GoalIcon', render: () => <GoalIcon shape={shape} color="#4f9cf9" />,
    })),
    { id: 'goalIcon.smart', component: 'atoms/GoalIcon', render: () => <GoalIcon shape="circle" color="#4f9cf9" isSmart /> },
    { id: 'animatedGoalIcon', component: 'atoms/AnimatedGoalIcon', render: () => <AnimatedGoalIcon shape="circle" color="#4f9cf9" reduced /> },
    { id: 'animatedGoalIcon.illusion', component: 'atoms/goalIcons/IllusionIconBody', render: () => <AnimatedGoalIcon shape="penrose-triangle" color="#4f9cf9" reduced /> },
    ...[false, true].map((expanded) => ({
        id: `disclosureButton.${expanded ? 'expanded' : 'collapsed'}`, component: 'atoms/DisclosureButton',
        render: () => <DisclosureButton expanded={expanded} aria-label="Details" onClick={noop} />,
    })),
    { id: 'linkify', component: 'atoms/Linkify', parts: { link: 'a' }, render: () => <Linkify>See https://fractalgoals.com for more</Linkify> },
    { id: 'panningText', component: 'atoms/PanningText', render: () => <PanningText>Morning practice: scales and arpeggios</PanningText> },
    { id: 'programName', component: 'atoms/ProgramName', render: () => <ProgramName name="Spring program" color="#4f9cf9" /> },
    { id: 'modalBody', component: 'atoms/ModalBody', render: () => <ModalBody>Modal body content</ModalBody> },
    ...['right', 'left', 'between'].map((align) => ({
        id: `modalFooter.${align}`, component: 'atoms/ModalFooter',
        render: () => <ModalFooter align={align}><Button variant="secondary">Cancel</Button><Button>Save</Button></ModalFooter>,
    })),
    ...['elevated', 'subtle'].map((variant) => ({
        id: `panelFooter.${variant}`, component: 'atoms/PanelFooter',
        render: () => <PanelFooter variant={variant}><Button variant="secondary">Add</Button></PanelFooter>,
    })),
    ...['info', 'success', 'error'].map((tone) => ({
        id: `actionToast.${tone}`, component: 'atoms/ActionToast', parts: { message: 'p', action: '[class*="action"]', close: '[aria-label="Dismiss"]' },
        render: () => <ActionToast toastId={`gallery-${tone}`} message="Session saved" actionLabel="Undo" onAction={noop} onDismiss={noop} tone={tone} />,
    })),
    ...['page', 'section', 'inline'].map((variant) => ({
        id: `loadingState.${variant}`, component: 'common/LoadingState', render: () => <LoadingState variant={variant} delayMs={0} />,
    })),
    { id: 'goalNameBadge', component: 'common/GoalNameBadge', parts: { icon: 'svg', name: '[class*="name"]' }, render: () => <GoalNameBadge label="Play a full piece" color="#4f9cf9" shape="circle" /> },
    ...['quick', 'normal'].map((sessionType) => ({
        id: `templateTypePill.${sessionType}`, component: 'common/SessionTemplateTypePill', render: () => <SessionTemplateTypePill sessionType={sessionType} />,
    })),
    {
        id: 'tagChipPicker', component: 'common/TagChipPicker', parts: { selected: '[aria-pressed="true"]', chip: '[aria-pressed="false"]' },
        render: () => <TagChipPicker catalog={TAG_CATALOG} selectedIds={['tag-a']} onChange={noop} />,
    },
    { id: 'filterPickerField', component: 'common/FilterPickerField', parts: { title: 'h4', count: '[class*="header"] > span', choose: '[class*="chooseButton"]' }, render: () => <FilterPickerField title="Activities" chooseLabel="Choose" count={2} selectedNames={['Scales', 'Arpeggios']} onChoose={noop} /> },
    {
        id: 'mobilePageFooter', component: 'layout/MobilePageFooter', target: 'footer[aria-label="Gallery footer"]', parts: { button: 'button' },
        render: () => <MobilePageFooter ariaLabel="Gallery footer" label="Options" expanded={false} onToggle={noop} />,
    },
    {
        id: 'pageHeader', component: 'layout/PageHeader', parts: { title: 'h1', subtitle: 'p', actions: '[class*="headerActions"]' },
        render: () => <PageHeader title="Sessions" subtitle="12 this week" hideTitleOnMobile={false} actions={<HeaderButton>Filter</HeaderButton>} />,
    },
    // Overlays, open: each portals to the page, so `target` finds it by a class of its own.
    ...['card', 'sheet', 'fullscreen'].map((presentation) => ({
        id: `modal.${presentation}`, component: 'atoms/Modal', target: `.gallery-modal-${presentation}`,
        parts: { panel: '[class*="content"]', header: '[class*="header"]', title: 'h3', close: '[aria-label="Close"]', body: '[class*="body"]', footer: '[class*="footerWrapper"]' },
        render: () => (
            <Modal isOpen onClose={noop} title="Edit goal" mobilePresentation={presentation} className={`gallery-modal-${presentation}`}>
                <ModalBody>Modal body content</ModalBody>
                <ModalFooter><Button variant="secondary">Cancel</Button><Button>Save</Button></ModalFooter>
            </Modal>
        ),
    })),
    {
        id: 'modalBackdrop', component: 'atoms/ModalBackdrop', target: '[role="dialog"]:has(.gallery-modal-card)',
        render: () => null,
    },
    {
        id: 'dropdownMenu', component: 'atoms/DropdownMenu', target: '[data-gallery-id="dropdownMenu"] [role="menu"]', parts: { item: '[role="menuitem"]', danger: '[role="menuitem"]:last-child' },
        render: () => (
            <div style={{ position: 'relative', height: 140 }}>
                <DropdownMenu align="left" aria-label="Options">
                    <DropdownMenuItem>Edit</DropdownMenuItem>
                    <DropdownMenuItem>Duplicate</DropdownMenuItem>
                    <DropdownMenuItem danger>Delete</DropdownMenuItem>
                </DropdownMenu>
            </div>
        ),
    },
    {
        id: 'responsiveSidePane', component: 'layout/ResponsiveSidePane', target: '.gallery-side-pane',
        render: () => <ResponsiveSidePane open isMobile onClose={noop} panelClassName="gallery-side-pane"><div style={{ padding: 16 }}>Filters</div></ResponsiveSidePane>,
    },
    // Composites (step F): shared pieces built from the primitives.
    ...cross(['complete', 'missed', 'rest', 'scheduled'], ['sm', 'md']).map(([status, size]) => ({
        id: `programDayStatusMark.${status}.${size}`, component: 'programs/ProgramDayStatusMark',
        render: () => <ProgramDayStatusMark status={status} size={size} decorative />,
    })),
    {
        id: 'settingsSection', component: 'settings/SettingsSection',
        parts: { title: 'h3', description: 'header p', row: '[class*="row"]', label: '[class*="label"]', help: '[class*="help"]' },
        render: () => (
            <SettingsSection title="Regional" description="Dates and times follow this timezone.">
                <SettingsRow label="Use this device's timezone" description="Dates follow America/Toronto." controlId="gallery-tz">
                    <Switch id="gallery-tz" checked onChange={noop} />
                </SettingsRow>
            </SettingsSection>
        ),
    },
    {
        id: 'stepHeader', component: 'createSession/StepHeader', parts: { title: 'h2', number: '[class*="stepNumber"]', subtitle: 'p' },
        render: () => <StepHeader stepNumber={1} title="Choose a template" subtitle="Start from a plan, or log a quick session." />,
    },
    { id: 'chartLoading', component: 'analytics/ChartStates', render: () => <ChartLoading /> },
    { id: 'chartError', component: 'analytics/ChartStates', parts: { action: 'button' }, render: () => <ChartError onRetry={noop} /> },
    { id: 'chartTitle', component: 'analytics/ChartTitle', parts: { number: ':scope > :first-child' }, render: () => <ChartTitle number={1} name="Session trends" /> },
    ...[false, true].map((completed) => ({
        id: `completionButton.${completed ? 'done' : 'pending'}`, component: 'common/CompletionButton',
        render: () => <CompletionButton completed={completed} onClick={noop} entityName="Goal" />,
    })),
    {
        // As the sessions list's activity cards show it.
        id: 'activitySummaryRail.compact', component: 'common/ActivitySummaryRail', parts: { label: 'dt', value: 'dd' },
        render: () => <ActivitySummaryRail compact metrics={[{ key: 'sets', label: 'Sets', value: '3' }, { key: 'best', label: 'Best', value: '170 bpm' }]} />,
    },
    {
        id: 'activitySummaryRail', component: 'common/ActivitySummaryRail', parts: { metric: 'dl > div', label: 'dt', value: 'dd' },
        render: () => <ActivitySummaryRail metrics={[{ key: 'sets', label: 'Sets', value: '3' }, { key: 'best', label: 'Best', value: '170 bpm' }, { key: 'time', label: 'Time', value: '12m', muted: true }]} />,
    },
    {
        id: 'markdownNote', component: 'notes/MarkdownNoteContent', parts: { heading: 'h3', paragraph: 'p', list: 'ul', strong: 'strong' },
        render: () => <MarkdownNoteContent content={'### Warm-up\nPlay **slowly** at first.\n\n- Scales\n- Arpeggios'} />,
    },
    { id: 'sheetHandle', component: 'layout/SheetHandle', parts: { bar: ':scope > *' }, render: () => <SheetHandle onDismiss={noop} /> },
    ...['filter', 'associate', 'single'].map((variant) => ({
        id: `goalPicker.${variant}`,
        component: 'goals/GoalPicker',
        parts: { search: 'input[type="text"]', hideCompleted: 'input[type="checkbox"]' },
        render: () => (
            <GoalLevelsContext.Provider
                value={{
                    getGoalColor: (type) => (type === 'Completed' ? '#3bc57c' : type === 'UltimateGoal' ? '#4f9cf9' : '#8b6fff'),
                    getGoalSecondaryColor: (type) => (type === 'Completed' ? '#0f271c' : '#181329'),
                    getGoalIcon: (type) => (type === 'UltimateGoal' ? 'twelvePointStar' : 'triangle'),
                    getScopedCharacteristics: () => null,
                }}
            >
                <GoalPickerPanel
                    variant={variant}
                    goals={[
                        { id: 'g-root', name: 'Play jazz guitar', type: 'UltimateGoal', parent_id: null },
                        { id: 'g-child', name: 'Learn Blue Bossa', type: 'ShortTermGoal', parent_id: 'g-root' },
                    ]}
                    selectedGoalIds={['g-child']}
                    onSelectionChange={noop}
                />
            </GoalLevelsContext.Provider>
        ),
    })),
];
