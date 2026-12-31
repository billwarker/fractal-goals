import { API_BASE, axios } from './core';

export const billingApi = {
    getPlan: () => axios.get(`${API_BASE}/billing`),
    startCheckout: (interval) => axios.post(`${API_BASE}/billing/checkout`, { interval }),
    openPortal: () => axios.post(`${API_BASE}/billing/portal`, {}),
};
