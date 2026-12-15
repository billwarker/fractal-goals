import { useSyncExternalStore } from 'react';

// The on-screen keyboard, app-wide on touch screens (the iPhone app's KeyboardAssist): whether it's up
// (Session Detail hides its dock while it is), a tap outside the field being edited putting it away,
// and the field brought up to just above the middle of what the keyboard leaves visible when it would
// otherwise sit low.

// Where a field lands, as a share of the visible height from its top, and how low it may sit before
// it's moved: a field already in the upper part stays where the user scrolled it.
const REVEAL_TARGET = 0.4;
const REVEAL_LOWEST = 0.55;
// How long the keyboard takes to come up when the viewport doesn't say (no visualViewport resize).
const REVEAL_FALLBACK_MS = 350;
// A finger that moves further than this between down and up was scrolling, not tapping.
const TAP_SLOP = 10;

const TEXT_INPUT_TYPES = new Set([
    'text', 'search', 'email', 'tel', 'url', 'password', 'number', 'date', 'datetime-local', 'time', 'month', 'week',
]);

/** Whether `element` brings up the on-screen keyboard when focused. */
export function isEditable(element) {
    if (!element || element.disabled || element.readOnly) return false;
    if (element.isContentEditable) return true;
    const tag = element.tagName;
    if (tag === 'TEXTAREA') return true;
    if (tag === 'INPUT') return TEXT_INPUT_TYPES.has((element.getAttribute('type') || 'text').toLowerCase());
    return false;
}

let visible = false;
const listeners = new Set();

function setVisible(next) {
    if (next === visible) return;
    visible = next;
    listeners.forEach((listener) => listener());
}

function subscribe(listener) {
    listeners.add(listener);
    return () => listeners.delete(listener);
}

/** Whether the on-screen keyboard is up (always false with a mouse and keyboard). */
export function useSoftKeyboardVisible() {
    return useSyncExternalStore(subscribe, () => visible, () => false);
}

function scrollParent(element) {
    for (let node = element.parentElement; node && node !== document.body; node = node.parentElement) {
        const { overflowY } = window.getComputedStyle(node);
        if ((overflowY === 'auto' || overflowY === 'scroll') && node.scrollHeight > node.clientHeight) return node;
    }
    return null;
}

/** The focused field moved to REVEAL_TARGET of what's visible when it sits below REVEAL_LOWEST of it. */
export function revealField(field) {
    if (!field?.isConnected || document.activeElement !== field) return;
    const viewport = window.visualViewport;
    const viewTop = viewport?.offsetTop ?? 0;
    const viewHeight = viewport?.height ?? window.innerHeight;
    const container = scrollParent(field);
    const bounds = container?.getBoundingClientRect();
    const top = Math.max(bounds ? bounds.top - viewTop : 0, 0);
    const bottom = Math.min(bounds ? bounds.bottom - viewTop : viewHeight, viewHeight);
    const height = bottom - top;
    const rect = field.getBoundingClientRect();
    const middle = rect.top + (rect.height / 2) - viewTop;
    if (height <= 0 || middle <= top + (height * REVEAL_LOWEST)) return;
    const delta = middle - (top + (height * REVEAL_TARGET));
    if (Math.abs(delta) <= 1) return;
    (container || window).scrollBy({ top: delta, behavior: 'smooth' });
}

let installed = false;

/** Once, at startup. Does nothing with a mouse and keyboard. Returns what takes it away again. */
export function installKeyboardAssist() {
    if (installed || typeof window === 'undefined' || !window.matchMedia?.('(pointer: coarse)').matches) return () => {};
    installed = true;
    const listening = new AbortController();
    const { signal } = listening;

    document.addEventListener('focusin', (event) => {
        if (!isEditable(event.target)) return;
        const field = event.target;
        const wasVisible = visible;
        setVisible(true);
        // Once the keyboard is up (or straight away when moving between fields with it up).
        if (wasVisible) {
            requestAnimationFrame(() => revealField(field));
            return;
        }
        const viewport = window.visualViewport;
        let timer = null;
        const reveal = () => {
            viewport?.removeEventListener('resize', reveal);
            window.clearTimeout(timer);
            revealField(field);
        };
        viewport?.addEventListener('resize', reveal);
        timer = window.setTimeout(reveal, REVEAL_FALLBACK_MS);
    }, { signal });

    document.addEventListener('focusout', () => {
        // Focus moving to the next field arrives straight after; only a blur with nothing next lowers it.
        requestAnimationFrame(() => setVisible(isEditable(document.activeElement)));
    }, { signal });

    // A tap anywhere but a text field ends editing. The tap still reaches what it landed on, so a button
    // pressed while typing works first time; a drag is a scroll and leaves the field be.
    let down = null;
    document.addEventListener('pointerdown', (event) => {
        // Keys that keep the field's focus (MathKeyBar) cancel the press.
        const target = event.target.closest?.('input, textarea, select, label, [contenteditable]');
        down = event.defaultPrevented || target
            ? null
            : { x: event.clientX, y: event.clientY };
    }, { signal });
    document.addEventListener('pointercancel', () => { down = null; }, { signal });
    document.addEventListener('pointerup', (event) => {
        const start = down;
        down = null;
        if (!start || Math.hypot(event.clientX - start.x, event.clientY - start.y) > TAP_SLOP) return;
        const active = document.activeElement;
        if (isEditable(active)) active.blur();
    }, { signal });

    return () => {
        listening.abort();
        installed = false;
        setVisible(false);
    };
}
