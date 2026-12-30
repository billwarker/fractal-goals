# Alerts

| Policy | Fires when |
| --- | --- |
| `billing-needs-attention.yaml` | The first subscriber arrives, money needs a look, or Stripe or its webhook stops working |
| `database-backup-failed.yaml` | The nightly backup job fails after its retries |

An alert reaches nobody without a notification channel, and the project has none yet. Create one, then the policies:

```bash
gcloud beta monitoring channels create --display-name="Operator email" --type=email \
  --channel-labels=email_address=<address>
CHANNEL=$(gcloud beta monitoring channels list --filter='displayName="Operator email"' --format='value(name)')

for policy in billing-needs-attention database-backup-failed; do
  gcloud monitoring policies create --policy-from-file=infra/alerts/$policy.yaml --notification-channels="$CHANNEL"
done

# The landing page's existing policy has never had a channel either:
gcloud monitoring policies update \
  "$(gcloud monitoring policies list --filter='displayName="Landing snapshot publication failed"' --format='value(name)')" \
  --add-notification-channels="$CHANNEL"
```

Prove the billing alert once by posting an unsigned webhook, which logs `billing.webhook_rejected`:
`curl -X POST https://my.fractalgoals.com/api/billing/webhook -d '{}'` must answer 400, and the email follows within
a few minutes. This works only after the Stripe secrets are deployed; before that the webhook answers 503.
