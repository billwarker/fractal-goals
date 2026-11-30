#!/usr/bin/env node
// Generates apple/FractalKit/Sources/FractalDesign/ComponentSpecs.swift from tests/fixtures/component_specs.json
// (client/scripts/extract-component-specs.mjs): one typed constant per gallery specimen, e.g.
// `ComponentSpecs.buttonSecondarySm`, for the iPhone primitives to take their sizes and colours from; and
// the web's line icons as `WebIcons`.
// `--check` fails if the Swift file is stale (tier 0: no browser needed).
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const source = 'tests/fixtures/component_specs.json';
const target = 'apple/FractalKit/Sources/FractalDesign/ComponentSpecs.swift';
const { specimens } = JSON.parse(fs.readFileSync(path.join(root, source), 'utf8'));

/** "button.primary.md.disabled" → "buttonPrimaryMdDisabled". */
const constant = (id) => id.split(/[.\-_]/).map((word, index) => (index ? word[0].toUpperCase() + word.slice(1) : word)).join('');
const number = (value) => (value === null || value === undefined ? 'nil' : String(value));
const string = (value) => JSON.stringify(value);
const rgba = (hex) => `0x${hex.slice(1).toUpperCase()}`;
const color = (value) => {
    if (!value) return 'nil';
    if (value.token === 'clear') return '.clear';
    return `SpecColor(token: ${value.token ? string(value.token) : 'nil'}, light: ${rgba(value.light)}, dark: ${rgba(value.dark)})`;
};
const box = (spec, indent) => {
    const [top, right, bottom, left] = spec.padding;
    const pad = `${indent}    `;
    return [
        'SpecBox(',
        `${pad}width: ${number(spec.width)}, height: ${number(spec.height)},${spec.x === undefined ? '' : ` x: ${spec.x}, y: ${spec.y},`}`,
        `${pad}fontFamily: ${string(spec.fontFamily)}, fontSize: ${number(spec.fontSize)}, fontWeight: ${number(spec.fontWeight)},`,
        `${pad}lineHeight: ${number(spec.lineHeight)}, letterSpacing: ${number(spec.letterSpacing)},`,
        `${pad}padding: EdgeInsets(top: ${top}, leading: ${left}, bottom: ${bottom}, trailing: ${right}),`,
        `${pad}borderWidth: ${number(spec.borderWidth)}, radius: ${number(spec.radius)}, minHeight: ${number(spec.minHeight)}, gap: ${number(spec.gap)}, opacity: ${number(spec.opacity)},`,
        `${pad}background: ${color(spec.background)},`,
        `${pad}foreground: ${color(spec.foreground)},`,
        `${pad}border: ${color(spec.border)}${spec.shadow ? ',' : ''}`,
        ...(spec.shadow ? [`${pad}shadow: SpecShadow(color: ${color(spec.shadow.color)}, x: ${spec.shadow.x}, y: ${spec.shadow.y}, blur: ${spec.shadow.blur}, spread: ${spec.shadow.spread})`] : []),
        `${indent})`,
    ].join('\n');
};

const ids = Object.keys(specimens).sort();
const declarations = ids.map((id) => {
    const spec = specimens[id];
    const parts = Object.entries(spec.parts || {});
    const partsText = parts.length
        ? `,\n        parts: [\n${parts.map(([name, part]) => `            ${string(name)}: ${box(part, '            ')}`).join(',\n')},\n        ]`
        : '';
    return [
        `    /// ${spec.component}`,
        `    public static let ${constant(id)} = ComponentSpec(`,
        `        id: ${string(id)}, component: ${string(spec.component)},`,
        `        root: ${box(spec.root, '        ')}${partsText},`,
        `        specHash: ${string(spec.specHash)}`,
        '    )',
    ].join('\n');
});

// The web's line icons: atoms/*Icon.jsx and the named icons in atoms/AppIcons.jsx, 24×24 stroked shapes,
// circles and rectangles converted to path data. Icons whose shapes depend on props (InheritanceArrowIcon)
// or that fill (CompletionPauseIcon) are left to their own views.
const ICON_DIR = 'client/src/components/atoms';
const n = (value) => Number(value);
/** One SVG element as path data. */
function pathData(tag, attributes) {
    const a = Object.fromEntries([...attributes.matchAll(/(\w+)="([^"]*)"/g)].map(([, key, value]) => [key, value]));
    if (tag === 'path') return a.d;
    if (tag === 'line') return `M${a.x1} ${a.y1}L${a.x2} ${a.y2}`;
    if (tag === 'polyline') return `M${a.points.trim().replace(/\s+/g, ' ')}`;
    if (tag === 'circle') {
        const [cx, cy, r] = [n(a.cx), n(a.cy), n(a.r)];
        return `M${cx - r} ${cy}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`;
    }
    if (tag === 'rect') {
        const [x, y, w, h, r] = [n(a.x ?? 0), n(a.y ?? 0), n(a.width), n(a.height), n(a.rx ?? 0)];
        return r
            ? `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${-(w - 2 * r)}a${r} ${r} 0 0 1 ${-r} ${-r}v${-(h - 2 * r)}a${r} ${r} 0 0 1 ${r} ${-r}Z`
            : `M${x} ${y}h${w}v${h}h${-w}Z`;
    }
    return null;
}
const shapes = (markup) => [...markup.matchAll(/<(path|line|polyline|circle|rect)\b([^>]*?)\/>/g)].map(([, tag, attributes]) => ({
    d: pathData(tag, attributes),
    width: /strokeWidth="([\d.]+)"/.exec(attributes)?.[1] ? Number(/strokeWidth="([\d.]+)"/.exec(attributes)[1]) : null,
    filled: /fill="(?!none)/.test(attributes),
}));
const lowerFirst = (name) => name[0].toLowerCase() + name.slice(1);
const icons = fs.readdirSync(path.join(root, ICON_DIR)).filter((file) => /^\w+Icon\.jsx$/.test(file)).sort().flatMap((file) => {
    const source = fs.readFileSync(path.join(root, ICON_DIR, file), 'utf8');
    if (!source.includes('viewBox="0 0 24 24"') || /\? \(|isDown/.test(source)) return [];
    const paths = shapes(source);
    if (!paths.length || paths.some((shape) => !shape.d || shape.filled)) return [];
    const stroke = Number(/strokeWidth = ([\d.]+)/.exec(source)?.[1] ?? /strokeWidth="([\d.]+)"/.exec(source)?.[1] ?? 2);
    const size = Number(/size = (\d+)/.exec(source)?.[1] ?? 16);
    return [{ name: lowerFirst(file.replace(/Icon\.jsx$/, '')), web: `atoms/${file.replace('.jsx', '')}`, size, stroke, round: !/strokeLinecap="square"/.test(source), paths }];
});
const appIcons = fs.readFileSync(path.join(root, ICON_DIR, 'AppIcons.jsx'), 'utf8');
for (const [, name, body] of appIcons.matchAll(/export function (\w+)Icon\(props\) \{([\s\S]*?)\n\}/g)) {
    const paths = shapes(body);
    if (!paths.length || paths.some((shape) => !shape.d || shape.filled) || icons.some((icon) => icon.name === lowerFirst(name))) continue;
    const stroke = Number(/strokeWidth=\{([\d.]+)\}/.exec(body)?.[1] ?? 2);
    icons.push({ name: lowerFirst(name), web: `atoms/AppIcons#${name}Icon`, size: 16, stroke, round: true, paths });
}
icons.sort((a, b) => a.name.localeCompare(b.name));
const iconDeclarations = icons.map((icon) => [
    `    /// ${icon.web}`,
    `    public static let ${icon.name} = LineIcon(size: ${icon.size}, strokeWidth: ${icon.stroke}, round: ${icon.round}, paths: [`,
    ...icon.paths.map(({ d, width }) => `        LineIcon.Stroke(${string(d)}${width === null ? '' : `, width: ${width}`}),`),
    '    ])',
].join('\n'));

const text = `// Generated by apple/scripts/generate-component-specs.mjs from ${source}. Don't edit: change the web
// component, run client/scripts/extract-component-specs.mjs, then this script.
// swiftlint:disable all
import SwiftUI

public enum ComponentSpecs {
${declarations.join('\n\n')}

    /// Every specimen by gallery id.
    public static let all: [String: ComponentSpec] = [
${ids.map((id) => `        ${string(id)}: ${constant(id)},`).join('\n')}
    ]
}

/// The web's line icons, path for path.
public enum WebIcons {
${iconDeclarations.join('\n\n')}
}
`;

const file = path.join(root, target);
if (process.argv.includes('--check')) {
    if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) {
        console.error(`${target} is stale: run node apple/scripts/generate-component-specs.mjs`);
        process.exit(1);
    }
    console.log(`ComponentSpecs.swift is current (${ids.length} specimens).`);
} else {
    fs.writeFileSync(file, text);
    console.log(`Wrote ${target}: ${ids.length} specimens.`);
}
