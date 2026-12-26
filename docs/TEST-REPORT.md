# Test report — 26 December 2026

## Results

| Test | Result | How |
| --- | --- | --- |
| Database | 41 / 41 | Real PostgreSQL 16, all migrations from an empty database |
| Unit | 7 / 7 | Amounts in words, phone numbers, CMI signature, PDF pagination, translations, secrets |
| Browser | 528 / 528 | Chrome, full business cycle through the interface, test data |
| Bank callback | 4 / 4 | Signed with a test key: forged, valid, repeated |
| Backup and restore | Passed | Orders, invoices, movements and numbering identical after restore |
| Supabase staging | Passed | Structure identical to the tested version (functions, rules, rights compared by checksum); one full order-to-invoice cycle run on PostgreSQL 17 and rolled back |
| Type check | No error | With simplified React and Next.js types |
| Catalogue, 5,000 products | About 0.13 s | Was 0.92 s before optimisation |

**Covered**: isolation between customers and between branches; pages for all seven staff roles; two simultaneous reservations of the last unit; 30 simultaneous document numbers; partial receipt and delivery; refused goods; return, credit note, refund; stocktake; blocked preparation without verified payment; 10 PDF types; Arabic right-to-left; every page at phone width; cross-site form rejection.

**Found and fixed on the way**: confirmation message shown twice, four pages too wide on phones, slow catalogue query, order lines not following the cart order.

## Not tested

The development workspace had no internet access for installing packages, so the pages ran in a local server that imitates Next.js and Supabase (`tests/harness`). These remain to be done, in this order:

1. `npm install`, `npm run typecheck`, `npm run build` with the real Next.js. Small corrections may be needed.
2. Sign-up by e-mail, password reset and file upload through the website on Supabase.
3. CMI payments with CMI's test credentials.
4. Real e-mail and SMS sending.
5. Load with many simultaneous users, and an external security review before opening.

## Running the tests

They need Bun, PostgreSQL 16 and Chrome: `npm run test:db`, `npm run test:unit`, then `tests/harness/run.sh` and `npm run test:e2e`.
