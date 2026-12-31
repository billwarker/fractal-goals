import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

import {
    branchScopeCases, createRuleCases, sequenceCases, smartDraftCases,
} from '../../../scripts/shared-goal-create-cases.mjs';

const path = (name) => resolve(process.cwd(), '../tests/fixtures', name);
const fixture = (name) => JSON.parse(readFileSync(path(name), 'utf8'));
const plain = (value) => JSON.parse(JSON.stringify(value));

// The iPhone app checks its ports against these files, so a rule changed here must be written out again and
// changed there too. To write them: UPDATE_SHARED_CASES=1 npx vitest run src/utils/__tests__/sharedGoalCreateCases.test.js
describe('shared goal-create cases', () => {
    it.each([
        ['goal_smart_draft_cases.json', () => ({ cases: smartDraftCases() })],
        ['goal_create_sequence_cases.json', () => ({ cases: sequenceCases() })],
        ['branch_activity_scope_cases.json', () => ({ cases: branchScopeCases() })],
        ['goal_create_rule_cases.json', createRuleCases],
    ])('%s is what the web does today', (name, build) => {
        if (process.env.UPDATE_SHARED_CASES) writeFileSync(path(name), `${JSON.stringify(build(), null, 2)}\n`);
        expect(fixture(name)).toEqual(plain(build()));
    });
});
