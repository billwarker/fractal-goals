import { axios, setSignedInUserId } from '../../utils/api/core';
import { accountChangedError, sendForUser } from '../engine';
import { classifyFailure } from '../outboxTransport';

const op = { method: 'POST', url: '/root-a/notes', body: { content: 'A note' }, idempotencyKey: 'key-1' };

describe("an account's queued changes after a switch on the same device", () => {
    afterEach(() => {
        vi.restoreAllMocks();
        setSignedInUserId(null);
    });

    it('are held, not sent with the next account’s token', async () => {
        const request = vi.spyOn(axios, 'request').mockResolvedValue({ data: {} });
        setSignedInUserId('user-b');
        await expect(sendForUser('user-a')(op)).rejects.toMatchObject({ response: { status: 401 } });
        expect(request).not.toHaveBeenCalled();
        setSignedInUserId(null);
        await expect(sendForUser('user-a')(op)).rejects.toBeTruthy();
        expect(request).not.toHaveBeenCalled();
    });

    it('wait as a sign-in pause, so they are kept rather than rejected', () => {
        expect(classifyFailure(accountChangedError())).toBe('auth');
    });

    it('go out while their own account is signed in', async () => {
        const request = vi.spyOn(axios, 'request').mockResolvedValue({ data: { id: 'n1' } });
        setSignedInUserId('user-a');
        await expect(sendForUser('user-a')(op)).resolves.toEqual({ data: { id: 'n1' } });
        expect(request).toHaveBeenCalledWith(expect.objectContaining({ method: 'POST', headers: { 'Idempotency-Key': 'key-1' } }));
    });
});
