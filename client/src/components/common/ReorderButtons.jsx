import IconButton from '../atoms/IconButton';
import Tooltip from '../atoms/Tooltip';
import styles from './ReorderButtons.module.css';

/**
 * The up and down buttons that move an item in a list: ↑ and ↓ side by side, the same everywhere.
 * `onMove(-1)` moves it up and `onMove(1)` down. `labels` are the two accessible names and `tooltips`
 * their hover text. `buttonClassName` matches the size of neighbouring icon buttons in a dense row.
 */
export default function ReorderButtons({
    labels,
    tooltips = ['Move up', 'Move down'],
    isFirst = false,
    isLast = false,
    disabled = false,
    onMove,
    buttonClassName = '',
}) {
    return [-1, 1].map((direction, index) => (
        <Tooltip key={direction} label={tooltips[index]} portal>
            <IconButton
                variant="subtle"
                size="sm"
                className={buttonClassName || styles.button}
                aria-label={labels[index]}
                disabled={disabled || (direction < 0 ? isFirst : isLast)}
                onClick={() => onMove(direction)}
            >
                {direction < 0 ? '↑' : '↓'}
            </IconButton>
        </Tooltip>
    ));
}
