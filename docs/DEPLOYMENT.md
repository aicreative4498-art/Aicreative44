# Deployment

Open every account in the company's name, with a company e-mail address and a company card.

## 1. Database

**Staging is already done** (26 December 2026). Do not run the migrations on it again.

| Staging project | Value |
| --- | --- |
| Name, region | `siouri-staging`, Paris (eu-west-3), free plan |
| Reference | `qnddnfkvyrgzuqywxohd` |
| NEXT_PUBLIC_SUPABASE_URL | `https://qnddnfkvyrgzuqywxohd.supabase.co` |
| NEXT_PUBLIC_SUPABASE_ANON_KEY | `sb_publishable_lyNdgxsLAXwBh30sgVD3DA_uLiBE96T` (public by design) |
| SUPABASE_SERVICE_ROLE_KEY | Copy it from the Supabase dashboard straight into Vercel. Never send it by message |

1. For production, create `siouri-production` on the Pro plan, in an organization owned by the company.
2. Apply the migrations there: `npx supabase link --project-ref <ref>` then `npx supabase db push`.
3. **Authentication → Sign In**: keep e-mail confirmation on, minimum password length 10, enable leaked-password protection.
4. **Authentication → URL configuration**: site URL = your domain.
5. **Authentication → SMTP**: use the company's sender. Supabase's built-in sender is for tests only.
6. **Authentication → E-mail templates**: replace the link in three templates.

| Template | Link |
| --- | --- |
| Confirm signup | `{{ .SiteURL }}/api/auth/confirm?token_hash={{ .TokenHash }}&type=email` |
| Invite user | `{{ .SiteURL }}/api/auth/confirm?token_hash={{ .TokenHash }}&type=invite` |
| Reset password | `{{ .SiteURL }}/api/auth/confirm?token_hash={{ .TokenHash }}&type=recovery` |

Supabase's security advisor lists the `catalog` views and the business functions as "security definer". This is intended: the views publish only active products, and every function checks the caller's rights itself.

## 2. Application

1. Run the commands in README.md. `npm run build` must succeed before going further.
2. Push the code to a private repository owned by the company and import it in Vercel.
3. Add the variables below, for staging and production separately, then deploy. Redeploy after changing any variable.
4. Add the domain in Vercel. SSL is automatic.

| Variable | Required | Purpose |
| --- | --- | --- |
| NEXT_PUBLIC_SITE_URL | Yes | Public address, with https |
| NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY | Yes | Supabase → Project settings → API |
| SUPABASE_SERVICE_ROLE_KEY | Yes | Same page. Secret: server only |
| CRON_SECRET | Yes | Random, 32 characters or more |
| CMI_GATEWAY_URL, CMI_CLIENT_ID, CMI_STORE_KEY | Card payment | Supplied by CMI |
| RESEND_API_KEY, MAIL_FROM | E-mail | Resend, with a verified domain |
| SMS_WEBHOOK_URL, SMS_WEBHOOK_TOKEN | SMS | Gateway receiving `{to, text}` |
| ERROR_WEBHOOK_URL | Advised | Receives each server error |

The scheduled task (e-mails, reminders) runs once a day because the free Vercel plan allows no more. On Vercel Pro, change it to `*/10 * * * *` in `vercel.json`.

Point an uptime monitor at `/api/health`.

## 3. First administrator

```bash
node --env-file=.env.local scripts/create-admin.mjs "Full name" email@company.ma
```

The person receives an e-mail and chooses the password. The command refuses to run once an administrator exists.

## 4. Company setup, before opening

In the administration: Settings (group contact, delivery prices, rules), Subsidiaries (legal name, ICE, IF, RC, address, RIB), Branches, Warehouses, Users, Categories, Products. Official invoices are blocked until the subsidiary's legal details are complete. Have your accountant confirm the VAT rates, the invoice layout and the numbering **before the first real invoice**.

Enter opening stock as purchase receipts so that costs are recorded.

## 5. Card payment (CMI)

1. Sign the merchant contract with CMI. Ask for test credentials first.
2. Give CMI the callback address: `https://your-domain/api/payments/cmi/callback`.
3. Put the test credentials on **staging**, activate "Carte bancaire" in Settings, and test: accepted card, refused card, abandoned payment.
4. Compare each payment with CMI's merchant screen. Only then add the production credentials.

The form and signature follow CMI's hosted-page format as commonly documented. They have not been run against CMI. Refunds are recorded in the ERP but executed in CMI's merchant screen.

## 6. Staging checks

Repeat one full cycle with two customers: order, payment, delivery, invoice, return. Confirm that customer B gets a 404 on customer A's document link.
