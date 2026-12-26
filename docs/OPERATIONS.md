# Operations

## Recurring costs

Checked December 2026, excluding tax. Confirm on each provider's site before subscribing. Nothing here is free for life: if a subscription lapses, the platform stops.

| Service | Cost | Note |
| --- | --- | --- |
| Supabase Pro | From $25/month | A second project (staging) adds about $10/month. Usage above the quota is billed |
| Vercel Pro | From $20/month | One deploying seat and $20 of usage included; $20 per extra seat. The free plan is for non-commercial use |
| Resend (e-mail) | $0 to $20/month | Free: 3,000 e-mails/month, 100/day. Pro: 50,000/month |
| SMS | Per message | Quote from a Moroccan operator |
| CMI | Set-up fee and commission | Set by contract |
| Domain name | Yearly | Registrar's price |
| Maintenance | To budget | Security updates, monthly checks, corrections |

Minimum to be online: about $45 to $75 per month, plus domain, SMS, CMI commission and maintenance.

## Backups

1. Supabase Pro takes a daily backup, kept 7 days. For finer recovery, add point-in-time recovery (paid option).
2. Keep an independent weekly copy: `DATABASE_URL=… scripts/backup.sh /secure/folder`. Store it encrypted, outside Supabase, and keep 12 months.
3. Database backups do not contain the image files. Copy the `products` and `attachments` buckets monthly.

## Recovery

- **Bad data entered**: correct it with a credit note, return or stock adjustment. The audit log shows who did what.
- **Database lost**: create a new project, apply the migrations, then `TARGET_URL=… scripts/restore.sh file.dump`. The script refuses a database that already contains orders. Then copy the files back and update the variables.
- **Bad release**: in Vercel, promote the previous deployment.

Rehearse a restore every quarter on a spare project.

## Monthly checks

- Stock page: no red discrepancy banner.
- Settings: no growing number of queued messages.
- Users: remove people who have left.
- `npm audit`, then update Next.js and test on staging.

## Ownership

The company holds: code repository, domain, Vercel, Supabase, Resend, CMI, and a printed copy of the recovery codes, with two administrators on each account. No AI service is used by the platform at any time.

## Electronic invoicing

Morocco is introducing electronic invoicing with prior validation by the DGI. In December 2026 the implementing decree and its dates were still awaited, and a PDF sent by e-mail will not satisfy the requirement. The database already holds structured invoices with ICE numbers, but the DGI connection does not exist yet and must be added when the specification is official.
