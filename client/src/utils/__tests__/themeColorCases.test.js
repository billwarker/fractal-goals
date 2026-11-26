import { describe, expect, it } from 'vitest';

import fixture from '../../../../tests/fixtures/theme_color_cases.json';
import { adaptColorForTheme } from '../themeColors';

// The iPhone app adapts colours from the same cases (apple/FractalKit/Tests/FractalDesignTests).
describe('shared theme colour cases', () => {
    it.each(fixture.cases.map((entry) => [`${entry.hex} ${entry.theme} ${entry.min_contrast}`, entry]))('%s', (_name, entry) => {
        expect(adaptColorForTheme(entry.hex, entry.theme, entry.min_contrast)).toBe(entry.expected);
    });
});
