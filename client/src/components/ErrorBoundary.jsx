import React from 'react';
import Button from './atoms/Button';
import styles from './ErrorBoundary.module.css';

/**
 * Error Boundary Component
 * Catches JavaScript errors in child components and displays a fallback UI
 */
class ErrorBoundary extends React.Component {
    constructor(props) {
        super(props);
        this.state = { hasError: false, error: null, errorInfo: null };
    }

    static getDerivedStateFromError() {
        return { hasError: true };
    }

    componentDidCatch(error, errorInfo) {
        this.setState({
            error: error,
            errorInfo: errorInfo
        });
        console.error('ErrorBoundary caught an error:', error, errorInfo);
    }

    render() {
        if (this.state.hasError) {
            return (
                <div className={styles.inlineBlock6}>
                    <h2 className={styles.inlineBlock1}>Something went wrong</h2>
                    <details className={styles.details}>
                        <summary className={styles.summary}>Error Details</summary>
                        <div className={styles.inlineBlock2}>
                            <div className={styles.inlineBlock3}>
                                {this.state.error && this.state.error.toString()}
                            </div>
                            <div className={styles.inlineBlock4}>
                                {this.state.errorInfo && this.state.errorInfo.componentStack}
                            </div>
                        </div>
                    </details>
                    <Button unstyled
                        onClick={() => window.location.reload()}
                        className={styles.inlineBlock5}
                    >
                        Reload Page
                    </Button>
                </div>
            );
        }

        return this.props.children;
    }
}

export default ErrorBoundary;
