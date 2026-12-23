// @vitest-environment node
import { unreachable } from '../../scripts/check-unused-modules.mjs';

const app = (files) => unreachable(new Map(Object.entries(files)), ['src/main.jsx']);

describe('unused module check', () => {
    it('follows static, lazy, re-exported and style imports', () => {
        expect(app({
            'src/main.jsx': "import {\n  a,\n} from './a';\nconst B = lazy(() => import('./b'));",
            'src/a/index.js': "export * from './part';",
            'src/a/part.js': "import './part.css';",
            'src/a/part.css': "@import './base.css';",
            'src/a/base.css': '',
            'src/b.jsx': '',
        })).toEqual([]);
    });

    it('reports files only reached from each other or from a comment', () => {
        expect(app({
            'src/main.jsx': "// import './old';\n/* from './old' */",
            'src/old.js': "import './older';",
            'src/older.js': "import './old';",
        })).toEqual(['src/old.js', 'src/older.js']);
    });
});
