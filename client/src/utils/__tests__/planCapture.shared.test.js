// @vitest-environment node
import { describe, expect, it } from 'vitest';

import fixture from '../../../../tests/fixtures/plan_capture_cases.json';
import { loggedSessionPlanSections } from '../loggedSessionPlan';
import { copyActivityValues, copyCircuitValues } from '../planCopy';

const keepTag = (tagId) => fixture.active_tags.includes(tagId);
const webDefinition = ({ id, has_sets, metrics, splits }) => ({
    id,
    has_sets,
    has_splits: splits.length > 0,
    metric_definitions: metrics.map((metric) => ({ id: metric })),
    split_definitions: splits.map((split, order) => ({ id: split, order })),
});
const loggedPrescription = (item) => loggedSessionPlanSections({
    attributes: { session_data: { sections: [{ name: 'Main', items: [item] }] } },
})[0].items[0].prescription;

// services/session_plan_capture.py runs the same cases: Copy and Save as Template must agree.
describe('logged work as a plan', () => {
    it.each(fixture.activities)('$name', ({ definition, logged, expected }) => {
        const prescription = loggedPrescription({ type: 'activity', activity: logged });
        expect(copyActivityValues(prescription, webDefinition(definition), keepTag)).toEqual(expected);
    });

    it.each(fixture.circuits)('$name', ({ slots, logged, expected }) => {
        const circuit = {
            slots: slots.map((slot) => ({ id: slot.id, activity_definition_id: slot.definition.id, activity: webDefinition(slot.definition) })),
        };
        expect(copyCircuitValues(loggedPrescription({ type: 'circuit', circuit: logged }), circuit, new Map(), keepTag)).toEqual(expected);
    });
});
