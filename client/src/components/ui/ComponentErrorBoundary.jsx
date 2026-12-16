import React from 'react';
import { isDynamicImportError, pageReloader } from '../../utils/lazyWithRetry';
import Button from '../atoms/Button';
import styles from './ComponentErrorBoundary.module.css';

class ComponentErrorBoundary extends React.Component {
    constructor(props) {
        super(props);
        this.state = { hasError: false, error: null };
    }

    static getDerivedStateFromError(error) {
        return { hasError: true, error };
    }

    componentDidCatch(error, errorInfo) {
        console.error("ComponentErrorBoundary caught an error:", error, errorInfo);
    }

    render() {
        if (this.state.hasError) {
            const isChunkLoadError = isDynamicImportError(this.state.error);
            // Default generic fallback if none provided
            const Fallback = this.props.fallback;
            if (Fallback) {
                return <Fallback error={this.state.error} resetErrorBoundary={() => this.setState({ hasError: false })} />;
            }

            return (
                <div className={styles.inlineBlock3}>
                    <h4 className={styles.inlineBlock1}>Something went wrong in this component</h4>
                    <pre className={styles.inlineBlock2}>
                        {this.state.error?.toString()}
                    </pre>
                    <Button unstyled
                        onClick={() => {
                            if (isChunkLoadError) {
                                pageReloader.reload();
                                return;
                            }
                            this.setState({ hasError: false });
                        }}
                        className={styles.inlineBlock4}
                    >
                        {isChunkLoadError ? 'Reload Page' : 'Try Again'}
                    </Button>
                </div>
            );
        }

        return this.props.children;
    }
}

export default ComponentErrorBoundary;
