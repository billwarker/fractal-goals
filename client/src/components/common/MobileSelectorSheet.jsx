import { createPortal } from 'react-dom';

import ModalBackdrop from '../atoms/ModalBackdrop';
import styles from './MobileSelectorSheet.module.css';

/**
 * On a phone, a picker opens as a sheet over the page (or over the modal it opens from) instead of in place:
 * the Session page's and the template builder's activity selectors. Rendered on the body, so a modal's scrolling
 * body can't clip it.
 */
export default function MobileSelectorSheet({ onClose, children }) {
    const sheet = (
        <ModalBackdrop className={styles.backdrop} onClose={onClose} role="presentation">
            <div className={styles.sheet} data-parity-surface="modal" onClick={(event) => event.stopPropagation()}>
                {children}
            </div>
        </ModalBackdrop>
    );
    return typeof document === 'undefined' ? sheet : createPortal(sheet, document.body);
}
