// Every surface the visual sweep captures. A surface is a route, optionally followed by an
// `open` step that brings up a modal or sheet. Data comes from the read-only showcase seed
// (scripts/browser_showcase_seed.py), so screenshots stay comparable between runs.
//
// Add a surface whenever a page, modal or sheet is added, naming its catalogue ids in `components`
// (apple/components.catalog.json): the cross-platform gate (apple/scripts/check-components.mjs --since)
// fails on a new overlay or screen no surface names. `npm run sweep -- --grep <id>` re-captures one surface.

import { DEMO_SHOWCASE, SHOWCASE_ROOT_ID, demoId } from '../demoIds.js';

export const ROOT = SHOWCASE_ROOT_ID;
const r = (path) => `/${ROOT}${path}`;

const clickText = (text) => async (page) => {
    await page.getByText(text, { exact: true }).first().click();
};

export const SURFACES = [
    // Logged out
    { id: 'landing', path: '/landing-preview', auth: false },
    { id: 'landing-waitlist', path: '/landing-preview', auth: false, open: clickText('or join the waitlist') },
    // The live demo: the real app, read-only, with the guide (src/demo/).
    { id: 'demo-goals', path: `/demo/${DEMO_SHOWCASE}/goals?tour=1`, auth: false },
    { id: 'demo-session', path: `/demo/${DEMO_SHOWCASE}/session/${demoId(ROOT, 'sweep-session-0')}`, auth: false },
    { id: 'demo-signup', path: `/demo/${DEMO_SHOWCASE}/goals`, auth: false, open: clickText('Sign up to build your own') },
    { id: 'auth-login', path: '/', auth: false, open: clickText('LOG IN') },

    // Pages
    { id: 'selection', path: '/' },
    { id: 'goals', path: r('/goals') },
    { id: 'goal-detail', path: `${r('/goals')}?goal=sweep-goal-ii-v-i` },
    { id: 'goal-detail-completed', path: `${r('/goals')}?goal=sweep-goal-technique` },
    { id: 'sessions', path: r('/sessions') },
    {
        id: 'quick-session-modal',
        path: `${r('/sessions')}?quickSessionId=sweep-quick-session`,
        ready: (page) => page.getByRole('dialog', { name: /^Quick session:/ }).waitFor(),
    },
    { id: 'session-detail', path: r('/session/sweep-session-0') },
    {
        id: 'session-options-update-template',
        path: r('/session/sweep-session-0'),
        open: async (page) => {
            // The options button is on show on a desktop; a phone opens the details sheet first.
            const options = page.getByRole('button', { name: 'Options', exact: true });
            const details = page.getByRole('button', { name: 'Details', exact: true }).first();
            await options.or(details).first().waitFor();
            if (!(await options.isVisible())) await details.click();
            await options.click();
            await page.getByRole('button', { name: 'Update', exact: true }).click();
            await page.getByRole('button', { name: 'Replace Template' }).waitFor();
        },
        components: [
            'sessionDetail/SessionOptionsModal', 'sessionDetail/SessionTemplateUpdateForm', 'sessionDetail/IncludePlanCheckbox',
        ],
    },
    { id: 'create-session', path: r('/create-session') },
    { id: 'create-session-quick', path: `${r('/create-session')}?source=quick` },
    {
        id: 'create-session-quick-selector',
        path: `${r('/create-session')}?source=quick`,
        open: clickText('+ Add activity'),
    },
    { id: 'programs', path: r('/programs') },
    { id: 'program-calendar', path: r('/programs/sweep-program') },
    { id: 'analytics', path: r('/analytics') },
    { id: 'notes', path: r('/notes') },
    { id: 'logs', path: r('/logs') },
    { id: 'manage-activities', path: r('/manage-activities') },
    { id: 'manage-templates', path: r('/manage-session-templates') },
    {
        id: 'template-builder',
        path: r('/manage-session-templates'),
        open: async (page) => {
            await page.getByText('Daily practice', { exact: true }).first().click();
            await page.getByRole('dialog').getByRole('button', { name: /^Move .* down$/ }).first().waitFor();
        },
        components: ['common/ReorderButtons', 'prescriptions/PlanDurationField'],
    },
    {
        // The FlowTree's edge details, pinned by tapping a share label (planning/inheritance-and-flowtree-time-2026-12.md).
        id: 'flowtree-edge-stats',
        path: r('/goals'),
        open: async (page) => {
            await page.getByRole('button', { name: /^Time split for Learn Blue Bossa/ }).first().click();
        },
        components: ['flowTree/FlowTreeEdgeStats'],
    },
    {
        id: 'flowtree-replay-bar',
        path: r('/goals'),
        open: async (page) => {
            const viewSettings = page.getByRole('button', { name: 'View Settings' });
            if (await viewSettings.isVisible()) {
                await viewSettings.click();
            } else {
                const expand = page.getByRole('button', { name: 'Expand tree view options' });
                if (await expand.isVisible()) await expand.click();
            }
            await page.getByLabel('Replay growth').click();
        },
        components: ['flowTree/FlowTreeReplayBar'],
    },

    {
        // The create form's last step: the new goal's place in a sequence, and what comes next.
        id: 'goal-create-sequence',
        path: `${r('/goals')}?goal=sweep-goal-ii-v-i`,
        open: async (page) => {
            await page.getByRole('button', { name: '+ Add Child Goal', exact: true }).first().click();
            await page.getByRole('button', { name: 'Sequence', exact: true }).click();
        },
        components: ['goals/GoalCreateSequenceSection', 'goals/GoalCreateStepper'],
    },

    // Settings tabs
    ...['general', 'styling', 'account', 'ai-connections', 'storage'].map((tab) => ({
        id: `settings-${tab}`,
        path: `${r('/goals')}?settings=${tab}`,
        ready: (page) => page.getByRole('dialog', { name: 'Settings' }).waitFor(),
    })),
];

export const VIEWPORTS = {
    'phone-sm': { viewport: { width: 360, height: 740 }, isMobile: true, hasTouch: true, deviceScaleFactor: 2 },
    phone: { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, deviceScaleFactor: 2 },
    tablet: { viewport: { width: 768, height: 1024 }, isMobile: true, hasTouch: true, deviceScaleFactor: 1 },
    desktop: { viewport: { width: 1440, height: 900 }, isMobile: false, hasTouch: false, deviceScaleFactor: 1 },
};

export const THEMES = ['light', 'dark'];

export const RESULTS_DIR = 'sweep-results';
export const AUTH_STATE = `${RESULTS_DIR}/.auth.json`;
