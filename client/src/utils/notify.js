import toast from 'react-hot-toast';
import { isQuietAfterBlockedWrite } from '../demo/demoMode';
import { isQuietAfterBlockedSupportWrite } from '../support/supportSession';

const isQuiet = () => isQuietAfterBlockedWrite() || isQuietAfterBlockedSupportWrite();

const notify = {
    // In the demo or a read-only support session a blocked write has its own toast. The caller's
    // failure toast would only repeat it, and a success toast (from callers that swallow the
    // failure) would be untrue.
    success: (message) => (isQuiet() ? undefined : toast.success(message)),
    warning: (message, options = {}) => toast(message, { icon: '⚠️', duration: 4000, ...options }),
    error: (message) => (isQuiet() ? undefined : toast.error(message)),
    loading: (message) => toast.loading(message),
    dismiss: (toastId) => toast.dismiss(toastId),
    custom: (component) => toast.custom(component)
};

export default notify;
