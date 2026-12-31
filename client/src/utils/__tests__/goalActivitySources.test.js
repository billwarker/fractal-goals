// @vitest-environment node
import { describe, expect, it } from 'vitest';

import { inheritedCaption, isDirectLink, oneOffCaption } from '../goalActivitySources';

describe('goalActivitySources', () => {
    it('saves only link rows, never group members or one-offs', () => {
        expect(isDirectLink({ has_direct_link: true, from_linked_group: true })).toBe(true);
        expect(isDirectLink({ has_direct_link: false, has_direct_association: true, from_linked_group: true })).toBe(false);
        expect(isDirectLink({ id: 'picked-definition' })).toBe(true);
        expect(isDirectLink({ has_direct_association: true, from_linked_group: true })).toBe(false);
        expect(isDirectLink({ one_off_only: true })).toBe(false);
    });

    it('names the child and group an inherited activity comes through', () => {
        const viaGroup = { is_inherited: true, inherited_from_children: true, sources: [
            { kind: 'descendant_group', goal_id: 'hspu', goal_name: 'HSPU', group_id: 'push', group_name: 'Push' },
        ] };
        expect(inheritedCaption(viaGroup)).toBe("↑ via HSPU's Push group");
        expect(inheritedCaption({ inherited_from_children: true, sources: [
            { kind: 'descendant', goal_id: 'hspu', goal_name: 'HSPU' },
            { kind: 'descendant_group', goal_id: 'hspu', goal_name: 'HSPU', group_id: 'push', group_name: 'Push' },
        ] })).toBe('↑ inherited from HSPU');
        expect(inheritedCaption({ inherited_from_children: true, sources: [
            { kind: 'descendant', goal_id: 'a', goal_name: 'A' }, { kind: 'descendant', goal_id: 'b', goal_name: 'B' },
        ] })).toBe('↑ inherited from 2 child goals');
        expect(inheritedCaption({ inherited_from_parent: true, sources: [{ kind: 'parent' }] })).toBe('↓ inherited from parent');
        expect(inheritedCaption({ inherited_from_children: true, inherited_source_goal_names: ['Old payload'] })).toBe('↑ inherited from Old payload');
    });

    it('words one-off links on the goal and on its descendants', () => {
        const date = () => 'Dec 12';
        expect(oneOffCaption({ one_off: { instance_count: 3, last_linked_at: '2026-12-12T10:00:00Z' }, sources: [
            { kind: 'one_off', goal_id: 'g' },
        ] }, date)).toBe('one-off · 3 times, last Dec 12');
        expect(oneOffCaption({ one_off: { instance_count: 1 }, sources: [{ kind: 'one_off', goal_id: 'g' }] })).toBe('one-off · 1 time');
        expect(oneOffCaption({ sources: [{ kind: 'one_off_descendant', goal_id: 'c', goal_name: 'HSPU Singles' }] })).toBe('one-off · from HSPU Singles');
        expect(oneOffCaption({ sources: [
            { kind: 'one_off_descendant', goal_id: 'c1', goal_name: 'A' }, { kind: 'one_off_descendant', goal_id: 'c2', goal_name: 'B' },
        ] })).toBe('one-off · from 2 child goals');
    });
});
