import React from 'react';

import Button from '../atoms/Button';
import styles from '../../pages/SessionDetail.module.css';

function SessionDetailMobileDock({
    sidePaneMode,
    onModeSelect,
}) {
    const modes = ['details', 'progress'];

    return (
        <footer className={styles.mobileBottomDock} aria-label="Session detail views">
            {modes.map((modeOption) => (
                <Button
                    unstyled
                    key={modeOption}
                    type="button"
                    className={`${styles.mobileDockTab} ${sidePaneMode === modeOption ? styles.mobileDockTabActive : ''}`}
                    onClick={() => onModeSelect(modeOption)}
                    aria-pressed={sidePaneMode === modeOption}
                >
                    {modeOption.charAt(0).toUpperCase() + modeOption.slice(1)}
                </Button>
            ))}
        </footer>
    );
}

export default SessionDetailMobileDock;
