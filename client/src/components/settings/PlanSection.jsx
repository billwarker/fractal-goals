import React from 'react';

import { useTimezone } from '../../contexts/TimezoneContext';
import { useBilling } from '../../hooks/useBilling';
import { describePlan } from '../../utils/billingPlan';
import { formatDateValue } from '../../utils/dateUtils';
import PlanPurchase, { ManageBilling } from './PlanPurchase';
import SettingsSection, { SettingsRow } from './SettingsSection';

/** The account's plan and when it renews or ends. `tier` and `status` stand in until billing answers. */
function PlanSection({ tier, status }) {
    const { timezone } = useTimezone();
    const billing = useBilling();
    const { title, description, needsPayment } = describePlan(
        billing.plan ?? { tier, subscription: { status } },
        (date) => formatDateValue(date, 'MMM D, YYYY', timezone),
    );
    return (
        <SettingsSection title="Plan">
            <SettingsRow label={title} description={description}>
                <ManageBilling billing={billing} needsPayment={needsPayment} />
            </SettingsRow>
            <PlanPurchase billing={billing} />
        </SettingsSection>
    );
}

export default PlanSection;
