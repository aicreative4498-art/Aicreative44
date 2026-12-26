# Architecture

## Principle

The database owns the rules. Prices, stock, document numbers, payments and permissions are decided by PostgreSQL functions, each running in one transaction and checking the caller's rights itself. The website only displays data and sends requests. A bug or bypass in the interface therefore cannot create stock, change an invoice or show another customer's order.

```
Browser ── HTML forms ──> Next.js (Vercel) ── user's own token ──> Supabase API ──> PostgreSQL
                              │                                                   RLS + functions
                              ├── PDF generation (pdf-lib)
                              ├── CMI card payment (signed callback)
                              └── E-mail / SMS queue (scheduled task)
```

- Pages are rendered on the server and use ordinary forms, so they work on slow phones and ship very little JavaScript.
- Sessions are in `HttpOnly` cookies that page scripts cannot read.
- The service-role key is used in five places only: rate limiting, visitor contact form, staff invitation, CMI callback, scheduled task.

## Structure

Group → subsidiaries → branches → warehouses. Orders, invoices, deliveries, payments and purchases carry a branch; stock carries a warehouse. New subsidiaries, branches and warehouses are added from the administration. An online cart containing products from two subsidiaries becomes two orders, so each document names the right issuing company.

## Database (53 tables)

| Area | Tables |
| --- | --- |
| Group | groups, subsidiaries, branches, warehouses, settings, vat_rates, payment_methods, delivery_zones |
| People | users, roles, permissions, role_permissions, user_roles, customers, customer_classes, customer_prices, customer_addresses, suppliers |
| Catalogue | categories, brands, products, product_variants, product_costs, product_images |
| Stock | stock, stock_movements, stock_reservations, stock_counts, stock_count_items |
| Sales | orders, order_items, order_status_history, goods_exit_notes, delivery_notes, dispatch_items, returns, return_items |
| Finance | invoices (invoice, proforma, credit note), invoice_items, payments, payment_allocations |
| Purchasing | purchase_orders, purchase_order_items, goods_receipts, goods_receipt_items, supplier_invoices, supplier_payments, attachments |
| System | document_sequences, notifications, notification_outbox, support_requests, audit_logs |

### Guarantees enforced by the database

- **Stock** changes only through `app.move_stock`, which writes the ledger line and the balance together. The ledger rejects update, delete and truncate. Physical stock can never go below reserved stock.
- **Overselling**: checked when the order is placed, then stock rows are locked when it is reserved. Two staff members reserving the last unit at once: one succeeds.
- **Document numbers** are taken under a row lock inside the transaction: unique, sequential, no gap if an operation fails.
- **Issued invoices** cannot be edited or deleted; only a credit note corrects them. The company and customer details are frozen on the document.
- **Offline payments** always start as pending, even when an administrator records them. Online payments can only be confirmed by the bank's signed callback, with a matching amount.

## Order lifecycle

pending → confirmed → stock reserved → (awaiting payment → payment verified) → preparing → ready → goods exited → (partially delivered ↔ goods exited) → delivered → completed. Cancellation is possible until goods leave. Preparation is blocked until payment is verified, except for cash on delivery and customers with payment terms.

## Roles

| Role | Scope | Main rights |
| --- | --- | --- |
| Super Administrator | Group | Everything, including rights per role |
| Group Manager | Group | Everything except users and settings |
| Branch Manager | Branch | All operations of the branch |
| Sales Manager | Branch | Customers, orders, discounts, invoices, reports |
| Sales Employee | Branch | Customers, orders, recording payments |
| Warehouse Manager | Branch | Stock, receipts, transfers, goods exit, delivery |
| Accountant | Branch | Invoices, payment verification, supplier invoices, reports |
| Customer | Self | Own account only |

A role can also be given over a whole subsidiary.

## Defaults chosen

| Topic | Default |
| --- | --- |
| Prices | Stored excluding VAT, shown including VAT, entered either way |
| Discounts | The customer pays the lowest of: promotion, class discount, personal discount. A negotiated price replaces all of them |
| Sale, in reports | Confirmed order, not cancelled nor fully returned, on its confirmation date |
| Inventory value | Weighted average cost, updated at each receipt |
| Unknown delivery city | Order accepted, staff must set the fee before confirming |
| Names and addresses | Latin letters required, because documents are issued in French |
| Document languages | French. The interface is in French, Arabic and English |
| Lines per cart or entry | 45 |

## Differences from the brief

- shadcn/ui was replaced by a small set of in-house components in `components/ui.tsx`: fewer dependencies to maintain.
- `delivery_notes` and `goods_exit_notes` share their lines (`dispatch_items`), since they describe the same load.
- Administration: menus, dashboard and statuses are translated; detailed ERP forms are in French.

## Roadmap

| Phase | State |
| --- | --- |
| 1 Architecture | Done |
| 2 Foundation | Done; staging database installed on Supabase; Vercel still to connect |
| 3 Public website | Done |
| 4 Customer portal | Done |
| 5 Administration and ERP | Done |
| 6 Automation | Documents, stock, statuses, reports done. CMI, e-mail and SMS written, inactive until credentials are supplied |
| 7 Testing | Done locally; repeat on staging |
| 8 Production | To do, see DEPLOYMENT.md |

Later candidates: electronic invoicing (DGI) once the decree is published, product import from Excel, barcode scanning, two-factor sign-in for staff.
