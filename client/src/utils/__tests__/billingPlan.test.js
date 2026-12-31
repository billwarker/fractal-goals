// @vitest-environment node
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { describePlan, formatPrice, yearlySaving } from '../billingPlan';

const { cases } = JSON.parse(readFileSync(resolve(process.cwd(), '../tests/fixtures/billing_plan_cases.json'), 'utf8'));

describe('billing plan', () => {
    it.each(cases)('reads as shared with the iPhone: $name', ({ plan, expected }) => {
        expect(describePlan(plan, (date) => date)).toEqual(expected);
    });

    it('names the currency and leaves out empty cents', () => {
        expect(formatPrice({ amount: 500, currency: 'usd' })).toBe('US$5');
        expect(formatPrice({ amount: 499, currency: 'usd' })).toBe('US$4.99');
        expect(formatPrice({ amount: 700, currency: 'eur' })).toBe('7 EUR');
    });

    it('works out what a year saves', () => {
        expect(yearlySaving([{ interval: 'month', amount: 500 }, { interval: 'year', amount: 4800 }])).toBe(20);
        expect(yearlySaving([{ interval: 'month', amount: 500 }, { interval: 'year', amount: 6500 }])).toBe(0);
        expect(yearlySaving([{ interval: 'month', amount: 500 }])).toBe(0);
    });
});
