// The component gallery page (gallery.html): only the Vite dev server serves it, for the spec extractor
// and side-by-side review; production builds only index.html. `?theme=light|dark` picks the theme.
import React, { Component } from 'react';
import { createRoot } from 'react-dom/client';

import '../index.css';
import { ThemeProvider } from '../contexts/ThemeContext';
import { SPECIMENS } from './specimens';

const theme = new URLSearchParams(window.location.search).get('theme') === 'light' ? 'light' : 'dark';
document.documentElement.setAttribute('data-theme', theme);

class Guard extends Component {
    state = { error: null };

    static getDerivedStateFromError(error) {
        return { error };
    }

    render() {
        return this.state.error
            ? <span data-gallery-error={String(this.state.error?.message || this.state.error)} />
            : this.props.children;
    }
}

function Gallery() {
    return (
        // Sideways overflow (a sheet handle's wide touch area) is clipped so the page stays the phone's width.
        <main style={{ padding: 16, display: 'grid', gap: 16, background: 'var(--color-bg-app)', overflowX: 'clip' }}>
            {SPECIMENS.map(({ id, component, parts, target, render }) => (
                <section key={id}>
                    {/* A whole-point height keeps every specimen on whole pixels, so captures line up with the iPhone's. */}
                    <div style={{ font: '11px/16px monospace', height: 16, color: 'var(--color-text-muted)', marginBottom: 4 }}>{id}</div>
                    <div
                        data-gallery-id={id}
                        data-gallery-component={component}
                        data-gallery-parts={parts ? JSON.stringify(parts) : undefined}
                        data-gallery-target={target}
                        style={{ display: 'flow-root' }}
                    >
                        <Guard>{render()}</Guard>
                    </div>
                </section>
            ))}
        </main>
    );
}

// The app's theme context: components that adapt colours for contrast do it here as they do in the app.
createRoot(document.getElementById('root')).render(<ThemeProvider><Gallery /></ThemeProvider>);
