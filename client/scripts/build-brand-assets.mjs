// Writes the favicon and app icons from the logo geometry in src/brand/logoGeometry.js.
// The outputs are committed; rerun after changing the logo:  npm run brand:assets
import { mkdirSync, writeFileSync } from 'node:fs';
import { crc32, deflateSync } from 'node:zlib';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Resvg } from '@resvg/resvg-js';
import { BRAND_TILE, brandMarkSquares, brandMarkSvg, brandMarkViewBox } from '../src/brand/logoGeometry.js';

// The app's ruled page (App.css .content-container, dark theme's --color-grid's colour) for the iPhone's home-screen
// icon: stronger and heavier than the page's, so it still reads at home-screen size (about 60pt).
const ICON_GRID = { color: 'rgba(166, 182, 201, 0.24)', cells: 16, weight: 10 };

const publicDir = resolve(dirname(fileURLToPath(import.meta.url)), '../public');
const desktopIcons = resolve(publicDir, '../../desktop/icons');
const iphoneIcons = resolve(publicDir, '../../apple/App/Sources/Assets.xcassets/AppIcon.appiconset');

// Browser tabs: the mark alone on transparency.
export const FAVICON_SVG = brandMarkSvg({ size: 32 });

// Raster outputs. Home-screen and install icons must be opaque squares; the maskable icon
// keeps the mark inside the central 80% that every launcher mask leaves visible.
export const RASTER_ASSETS = [
    { path: 'favicon-16.png', size: 16 },
    { path: 'favicon-32.png', size: 32 },
    { path: 'apple-touch-icon.png', size: 180, svg: { padding: 0.14, background: BRAND_TILE } },
    { path: 'icons/icon-192.png', size: 192, svg: { padding: 0.1, background: BRAND_TILE } },
    { path: 'icons/icon-512.png', size: 512, svg: { padding: 0.1, background: BRAND_TILE } },
    { path: 'icons/icon-maskable-512.png', size: 512, svg: { padding: 0.2, background: BRAND_TILE } },
    // OAuth consent screens (Google: 120×120; Dropbox: 64 and 256), on transparency.
    { path: 'brand/logo-120.png', size: 120, svg: { padding: 0.06 } },
    { path: 'brand/logo-64.png', size: 64, svg: { padding: 0.06 } },
    { path: 'brand/logo-256.png', size: 256, svg: { padding: 0.06 } },
];

// The Mac app's Dock icon (Apple's rounded tile inside a margin) and its menu-bar icon, which macOS
// recolours, so only its shape counts. `npm run icons` in desktop/ then makes the .icns.
const dockMark = brandMarkSvg({ size: 620 }).replace('<svg ', '<svg x="202" y="202" ');
const DESKTOP_ASSETS = [
    { path: 'app-icon.png', size: 1024, svg: [
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">',
        `<rect x="100" y="100" width="824" height="824" rx="185" fill="${BRAND_TILE}"/>${dockMark}</svg>`,
    ].join('') },
    { path: 'menu-bar.png', size: 44, svg: [
        `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${brandMarkViewBox({ strokeWidth: 7, padding: 0.08 })}">`,
        '<g fill="none" stroke="#000" stroke-width="7">',
        ...brandMarkSquares().filter(({ size }) => size === 60)
            .map(({ x, y, size, transform = '' }) => `<rect x="${x}" y="${y}" width="${size}" height="${size}" transform="${transform}"/>`),
        '</g></svg>',
    ].join('') },
];

// The iPhone app's icon: an opaque square, which iOS rounds itself (the App Store refuses transparency). The star
// fills 63% of it, on the app's grid.
const IPHONE_ASSETS = [{ path: 'app-icon.png', size: 1024, svg: { padding: 0.185, background: BRAND_TILE }, grid: ICON_GRID }];

/** The mark's SVG with the app's grid ruled over its background: `cells` squares across, one centred on the star,
 * lines 1/`weight` of a cell wide. */
function withGrid(svg, { padding }, { color, cells, weight }) {
    const [minX, minY, side] = brandMarkViewBox({ padding }).split(' ').map(Number);
    const cell = side / cells;
    const width = cell / weight;
    const lines = [];
    for (let i = 0; i <= cells; i += 1) {
        const at = minX + i * cell;
        lines.push(`<line x1="${at}" y1="${minY}" x2="${at}" y2="${minY + side}"/>`);
        lines.push(`<line x1="${minX}" y1="${minY + i * cell}" x2="${minX + side}" y2="${minY + i * cell}"/>`);
    }
    const grid = `  <g stroke="${color}" stroke-width="${width}">${lines.join('')}</g>`;
    // After the background (the first <rect>), under the mark.
    return svg.replace(/(<rect [^>]*\/>)/, `$1\n${grid}`);
}

function write(path, contents, dir = publicDir) {
    const target = resolve(dir, path);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, contents);
    console.log(`Wrote ${target}`);
}

const render = (svg, size) => new Resvg(svg, { fitTo: { mode: 'width', value: size } }).render();
const renderPng = (svg, size) => render(svg, size).asPng();

/** The image as a PNG with no alpha channel at all, as the App Store requires of app icons. */
function opaquePng(svg, size) {
    const image = render(svg, size);
    const { width, height, pixels } = image;
    const rows = Buffer.alloc((width * 3 + 1) * height);
    for (let y = 0; y < height; y += 1) {
        for (let x = 0; x < width; x += 1) {
            pixels.copy(rows, y * (width * 3 + 1) + 1 + x * 3, (y * width + x) * 4, (y * width + x) * 4 + 3);
        }
    }
    const chunk = (type, data) => {
        const length = Buffer.alloc(4);
        length.writeUInt32BE(data.length);
        const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
        const crc = Buffer.alloc(4);
        crc.writeUInt32BE(crc32(body));
        return Buffer.concat([length, body, crc]);
    };
    const header = Buffer.alloc(13);
    header.writeUInt32BE(width, 0);
    header.writeUInt32BE(height, 4);
    header.set([8, 2, 0, 0, 0], 8); // 8-bit RGB
    return Buffer.concat([
        Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
        chunk('IHDR', header), chunk('IDAT', deflateSync(rows)), chunk('IEND', Buffer.alloc(0)),
    ]);
}

function main() {
    write('favicon.svg', FAVICON_SVG);
    for (const asset of RASTER_ASSETS) {
        const svg = brandMarkSvg({ size: asset.size, ...asset.svg });
        write(asset.path, renderPng(svg, asset.size));
    }
    for (const { path, size, svg } of DESKTOP_ASSETS) write(path, renderPng(svg, size), desktopIcons);
    for (const asset of IPHONE_ASSETS) {
        const mark = brandMarkSvg({ size: asset.size, ...asset.svg });
        const svg = asset.grid ? withGrid(mark, asset.svg, asset.grid) : mark;
        write(asset.path, opaquePng(svg, asset.size), iphoneIcons);
    }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
    main();
}
