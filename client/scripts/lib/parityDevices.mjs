// Shared simulator device geometry for surface recipe runs (web viewport = screen less safe area).
// Set PARITY_DEVICE (or GALLERY_DEVICE, default "iPhone 17 Pro") so surface-recipes.mjs,
// surface-capture.sh and surface-diff.mjs always agree on screen size and safe-area insets.
export const DEVICES = {
    'iPhone 17 Pro': { width: 402, height: 874, safeTop: 62, safeBottom: 34 },
    'iPhone 16e': { width: 390, height: 844, safeTop: 47, safeBottom: 34 },
    'iPhone 12': { width: 390, height: 844, safeTop: 47, safeBottom: 34 },
};

export const DEFAULT_DEVICE = 'iPhone 17 Pro';

export function resolveDevice(name) {
    const selected = name || process.env.PARITY_DEVICE || process.env.GALLERY_DEVICE || DEFAULT_DEVICE;
    const spec = DEVICES[selected];
    if (!spec) {
        throw new Error(`Unknown parity device "${selected}". Known: ${Object.keys(DEVICES).join(', ')}`);
    }
    return {
        name: selected,
        ...spec,
        webHeight: spec.height - spec.safeTop - spec.safeBottom,
    };
}
