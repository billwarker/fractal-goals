// @vitest-environment node
import { describe, expect, it } from 'vitest';

import fixture from '../../../../tests/fixtures/circuit_summary_tags_cases.json';
import { circuitSummaryTags } from '../circuitSummaryTags';

const ids = (tags) => tags.map((tag) => tag.id);

describe('circuitSummaryTags', () => {
    it.each(fixture.cases.map((entry) => [entry.name, entry]))('%s', (_name, entry) => {
        const result = circuitSummaryTags(entry.circuit, new Map(entry.instances.map((row) => [row.id, row])));
        expect({
            circuit: ids(result.circuit),
            rounds: result.rounds.map((round) => ({
                tags: ids(round.tags),
                members: round.members.map((member) => ({ activity: ids(member.activity), set: ids(member.set) })),
            })),
        }).toEqual(entry.expected);
    });
});
