import React from 'react';
import Button from '../atoms/Button';

export default function AnalyticsEvidenceNotice({ hasMoreEvidence, evidenceError, loadMoreEvidence }) {
    if (!hasMoreEvidence) return null;
    return <div role="status">
        {evidenceError ? 'Some history is still missing.' : 'Loading full session and activity history…'}
        {evidenceError && <Button unstyled type="button" onClick={() => loadMoreEvidence()}>
            Retry loading history
        </Button>}
    </div>;
}
