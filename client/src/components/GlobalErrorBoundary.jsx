import React from 'react';
import Button from './atoms/Button';
import styles from './GlobalErrorBoundary.module.css';

class GlobalErrorBoundary extends React.Component {
    constructor(props) {
        super(props);
        this.state = { hasError: false, error: null, errorInfo: null };
    }

    static getDerivedStateFromError(error) {
        // Update state so the next render will show the fallback UI.
        return { hasError: true, error };
    }

    componentDidCatch(error, errorInfo) {
        // You can also log the error to an error reporting service
        console.error("GlobalErrorBoundary caught an error:", error, errorInfo);
        this.props.onError?.(error, errorInfo);
        this.setState({ errorInfo });
    }

    render() {
        if (this.state.hasError) {
            // You can render any custom fallback UI
            return (
                <div className={styles.inlineBlock3}>
                    <h1 className={styles.inlineBlock1}>Something went wrong.</h1>
                    <p>The application encountered an unexpected error.</p>
                    <div className={styles.inlineBlock2}>
                        {this.state.error?.toString()}
                    </div>
                    <Button unstyled
                        onClick={() => window.location.href = '/'}
                        className={styles.inlineBlock4}
                    >
                        Return to Home
                    </Button>
                </div>
            );
        }

        return this.props.children;
    }
}

export default GlobalErrorBoundary;
