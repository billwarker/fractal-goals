import { useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useLocation, useNavigate } from 'react-router-dom';

import { billingPlanQuery, useHasBilling } from '../../hooks/useBilling';
import { sellsPlans } from '../../platform';
import { subscribeQuotaReached } from '../../utils/quotaReached';
import { showActionToast } from '../atoms/ActionToast';

/**
 * When a plan's limit refuses a change, offers the paid plan: only if it can be bought and would raise
 * that limit. The change's own error still says what was refused.
 */
export default function QuotaUpgradeOffer() {
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const { pathname, search } = useLocation();
    const offers = useHasBilling() && sellsPlans;

    useEffect(() => {
        if (!offers) return undefined;
        return subscribeQuotaReached(async ({ resource, limit }) => {
            const plan = await queryClient.fetchQuery(billingPlanQuery).catch(() => null);
            if (!plan?.can_subscribe || !(plan.paid_limits[resource] > limit)) return;
            showActionToast({
                id: 'quota-upgrade',
                message: `The Paid plan allows ${plan.paid_limits[resource].toLocaleString()}.`,
                actionLabel: 'See plan',
                onAction: () => {
                    const params = new URLSearchParams(search);
                    params.set('settings', 'account');
                    navigate({ pathname, search: `?${params}` });
                },
            });
        });
    }, [offers, queryClient, navigate, pathname, search]);

    return null;
}
