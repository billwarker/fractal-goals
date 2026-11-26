import { describe, expect, it } from 'vitest';

import fixture from '../../../../tests/fixtures/outbox_failure_cases.json';
import { classifyFailure, countsTowardGivingUp, isOpSpecificFailure } from '../outboxTransport';

// The iPhone app classifies failures from the same cases (apple/FractalKit/Tests/FractalSyncTests).
const errorFor = ({ response }) => (response === null
    ? Object.assign(new Error('Network Error'), { config: { url: '/r/goals/g', method: 'put' } })
    : Object.assign(new Error(`Request failed with status code ${response.status}`), {
        config: { url: `https://api.test/api${response.url}`, method: response.method },
        response: {
            status: response.status,
            data: { ...(response.code ? { code: response.code } : {}), ...(response.error ? { error: response.error } : {}) },
            headers: {},
        },
    }));

describe('shared outbox failure cases', () => {
    it.each(fixture.cases.map((entry) => [entry.name, entry]))('%s', (_name, entry) => {
        const error = errorFor(entry);
        expect(classifyFailure(error)).toBe(entry.verdict);
        expect(isOpSpecificFailure(error)).toBe(entry.op_specific);
        expect(countsTowardGivingUp(error)).toBe(entry.counts);
    });
});
