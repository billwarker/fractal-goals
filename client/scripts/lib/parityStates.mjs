// The states a web component can be in, read from its source: the extractor behind scripts/parity-states.mjs
// (which explains the kinds) and the catalogue's `states` (scripts/catalog-components.mjs).
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const ID_LENGTH = 72;

/** Line number of `index` in `text`. */
const lineOf = (text, index) => text.slice(0, index).split('\n').length;
/** Whitespace folded, so an id doesn't change with formatting. */
const fold = (text) => text.replace(/\s+/g, ' ').trim();
const clip = (text) => (text.length > ID_LENGTH ? `${text.slice(0, ID_LENGTH - 1)}…` : text);

/** From an opening `{` at `start`, the text up to its matching `}`; null if unbalanced. */
function braced(text, start) {
    let depth = 0;
    for (let index = start; index < text.length; index += 1) {
        if (text[index] === '{') depth += 1;
        else if (text[index] === '}') {
            depth -= 1;
            if (depth === 0) return text.slice(start + 1, index);
        }
    }
    return null;
}

/** JSX expression containers whose value is an element shown on a condition. */
function shown(source) {
    const states = [];
    // A `{` that opens a JSX expression: after `>` or a newline and indentation inside markup.
    for (const match of source.matchAll(/(?:>|\n)\s*\{/g)) {
        const open = match.index + match[0].length - 1;
        const body = braced(source, open);
        if (!body || body.startsWith('/*')) continue;
        // `cond && <…>` / `cond && (<…>)`, or `cond ? <…> : …` / `cond ? (<…>) : …`.
        const and = body.match(/^([^]*?)\s*&&\s*\(?\s*</);
        const ternary = body.match(/^([^?]*?)\s*\?\s*\(?\s*</) || body.match(/^([^?]*?)\s*\?\s*null\s*:/);
        const condition = and?.[1] ?? ternary?.[1];
        // Lists (`items.map(…)`) aren't states; a condition that is itself markup isn't one either.
        if (!condition || /[<>]\s*\w/.test(condition.replace(/[<>]=?\s*\d/g, '')) || /\.map\(/.test(condition)) continue;
        states.push({ kind: 'shows', what: fold(condition), line: lineOf(source, open) });
    }
    return states;
}

/** Classes switched by a condition. */
function classes(source) {
    const states = [];
    const patterns = [
        /([\w.?!()[\]'"= ]+?)\s*&&\s*styles\.(\w+)/g,
        /([\w.?!()[\]'"= ]+?)\s*\?\s*styles\.(\w+)/g,
        /\[styles\.(\w+)\]\s*:\s*([^,}\n]+)/g,
    ];
    for (const [index, pattern] of patterns.entries()) {
        for (const match of source.matchAll(pattern)) {
            const [name, condition] = index === 2 ? [match[1], match[2]] : [match[2], match[1]];
            states.push({ kind: 'class', what: `${name} when ${fold(condition)}`, line: lineOf(source, match.index) });
        }
    }
    return states;
}

/** State attributes bound to a value. */
function attributes(source) {
    const states = [];
    for (const match of source.matchAll(/\b((?:aria-(?:selected|expanded|pressed|current|checked|invalid|busy|disabled))|data-(?:state|active|selected|open|status|mode)[\w-]*)=\{([^}]+)\}/g)) {
        states.push({ kind: 'attr', what: `${match[1]}=${fold(match[2])}`, line: lineOf(source, match.index) });
    }
    return states;
}

/** Messages that announce themselves. */
function messages(source) {
    const states = [];
    for (const match of source.matchAll(/role="(alert|status)"|aria-live="(\w+)"/g)) {
        states.push({ kind: 'message', what: match[1] ? `role=${match[1]}` : `aria-live=${match[2]}`, line: lineOf(source, match.index) });
    }
    return states;
}

const STATE_SELECTOR = /:(?:hover|focus|focus-within|focus-visible|active|disabled|checked|invalid|placeholder-shown|empty)\b|\[(?:aria|data)-[\w-]+/;
// What a text field is called in the web's CSS: there, focus shows on a tap too.
const TEXT_FIELD = /\b(?:input|textarea|select)\b|\.\w*(?:[Ii]nput|[Ff]ield|[Ss]elect|[Tt]extarea|[Ss]earch)\w*/;
/** A selector without its `:not(…)` parts: `:not(:disabled)` is the resting look, not a state. */
const positive = (selector) => selector.replace(/:not\((?:[^()]|\([^()]*\))*\)/g, '');

/** Whether a state can't happen on a phone: it needs a pointer hovering, or a keyboard's focus ring. */
function touchless(selector) {
    if (/:hover\b/.test(selector)) return true;
    const rest = positive(selector).replace(/:focus-visible\b/g, '');
    return /:focus-visible\b/.test(selector) && !STATE_SELECTOR.test(rest) && !TEXT_FIELD.test(selector);
}

/** Rules in the component's own CSS that apply only in a state, and its animations. */
function styleStates(file, source) {
    const states = [];
    for (const [, spec] of source.matchAll(/import\s+\w+\s+from\s+['"](\.[^'"]+\.css)['"]/g)) {
        const cssFile = resolve(dirname(file), spec);
        if (!existsSync(cssFile)) continue;
        const css = readFileSync(cssFile, 'utf8').replace(/\/\*[^]*?\*\//g, (comment) => comment.replace(/[^\n]/g, ' '));
        const where = relative(root, cssFile);
        for (const match of css.matchAll(/([^{}@;]+)\{/g)) {
            const selectors = fold(match[1]).split(',').map((selector) => selector.trim()).filter((selector) => STATE_SELECTOR.test(positive(selector)));
            for (const selector of selectors) {
                states.push({ kind: 'css', what: selector, line: lineOf(css, match.index), file: where, ...(touchless(selector) ? { decision: 'n/a-touch' } : {}) });
            }
        }
        for (const match of css.matchAll(/@keyframes\s+([\w-]+)/g)) {
            states.push({ kind: 'motion', what: `@keyframes ${match[1]}`, line: lineOf(css, match.index), file: where });
        }
    }
    return states;
}

/** Every state of the component in `file`, each with a stable id, de-duplicated. */
export function statesOf(file, source = readFileSync(file, 'utf8')) {
    const where = relative(root, file);
    const all = [...shown(source), ...classes(source), ...attributes(source), ...messages(source), ...styleStates(file, source)];
    const seen = new Map();
    const states = [];
    for (const state of all) {
        const base = `${state.kind}:${clip(state.what)}`;
        const count = (seen.get(base) || 0) + 1;
        seen.set(base, count);
        // The same condition twice (two elements on one flag) is still two things to see.
        const id = count === 1 ? base : `${base} (${count})`;
        states.push({ id, kind: state.kind, source: `${state.file ?? where}:${state.line}`, ...(state.decision ? { decision: state.decision } : {}) });
    }
    return states;
}
