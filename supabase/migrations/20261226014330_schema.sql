-- GROUPE SIOURI — schéma relationnel.
-- Conventions : montants numeric(14,2) en MAD, prix unitaires HT numeric(14,4), quantités numeric(14,3).
create schema if not exists app;
create schema if not exists extensions;
create extension if not exists pg_trgm with schema extensions;

create type public.unit_kind as enum ('piece','box','carton','bag','kg','m2','ml','pallet');
create type public.customer_kind as enum ('individual','professional');
create type public.order_status as enum ('pending','confirmed','stock_reserved','awaiting_payment','payment_verified',
  'preparing','ready','goods_exited','partially_delivered','delivered','completed','cancelled','returned');
create type public.movement_type as enum ('receipt','sale','return','transfer','adjustment','stocktake','damage');
create type public.invoice_kind as enum ('proforma','invoice','credit_note');
create type public.payment_status as enum ('pending','verified','rejected','failed');
create type public.po_status as enum ('draft','sent','partially_received','received','cancelled');
create type public.doc_type as enum ('order','proforma','invoice','credit_note','delivery_note','exit_note','receipt','return',
  'purchase_order','goods_receipt','transfer','stocktake');

-- ───────── Structure du groupe ─────────
create table public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null, logo_path text, about_fr text, about_ar text, about_en text,
  phone text, email text, address text, city text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table public.subsidiaries (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups, code text not null check (code ~ '^[A-Z0-9]{2,8}$'),
  name text not null, legal_name text, ice text check (ice ~ '^\d{15}$'), if_number text, rc text, patente text, cnss text,
  capital text, address text, city text, phone text, email text, bank_details text, web_branch_id uuid,
  is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique (group_id, code));

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  subsidiary_id uuid not null references public.subsidiaries, code text not null unique check (code ~ '^[A-Z0-9]{2,8}$'),
  name text not null, address text, city text, phone text, email text, is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
alter table public.subsidiaries add foreign key (web_branch_id) references public.branches;

create table public.warehouses (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid not null references public.branches, code text not null unique, name text not null,
  address text, city text, is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

-- ───────── Utilisateurs et droits ─────────
create table public.users (
  id uuid primary key references auth.users on delete cascade,
  full_name text not null default '', email text, phone text, locale text not null default 'fr' check (locale in ('fr','ar','en')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table public.permissions (code text primary key, description text not null);
create table public.roles (code text primary key, name text not null, scope text not null check (scope in ('group','branch','self')), sort int not null);
create table public.role_permissions (role_code text references public.roles, permission text references public.permissions, primary key (role_code, permission));
create table public.user_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users on delete cascade, role_code text not null references public.roles,
  subsidiary_id uuid references public.subsidiaries, branch_id uuid references public.branches,
  created_by uuid, created_at timestamptz not null default now(),
  unique nulls not distinct (user_id, role_code, subsidiary_id, branch_id));

-- ───────── Clients ─────────
create table public.customer_classes (
  id uuid primary key default gen_random_uuid(), name text not null unique,
  discount_pct numeric(5,2) not null default 0 check (discount_pct between 0 and 100),
  payment_term_days int not null default 0 check (payment_term_days between 0 and 365),
  created_at timestamptz not null default now());
create table public.customers (
  id uuid primary key default gen_random_uuid(),
  code bigint generated always as identity (start 1001) unique,
  user_id uuid unique references public.users on delete set null, branch_id uuid not null references public.branches,
  kind public.customer_kind not null default 'individual', full_name text not null, company_name text,
  ice text check (ice ~ '^\d{15}$'), if_number text, rc text, tax_info text, contact_person text, phone text, email text,
  class_id uuid references public.customer_classes,
  discount_pct numeric(5,2) not null default 0 check (discount_pct between 0 and 100),
  payment_term_days int check (payment_term_days between 0 and 365),
  credit_limit numeric(14,2) check (credit_limit >= 0), notes text,
  is_active boolean not null default true, deleted_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (kind = 'individual' or company_name is not null));
create index on public.customers (branch_id); create index on public.customers (class_id);
create table public.customer_addresses (
  id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.customers on delete cascade,
  label text not null default 'Principale', recipient text not null, phone text, line1 text not null, district text,
  city text not null, region text, postal_code text check (postal_code ~ '^\d{5}$'), is_default boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index on public.customer_addresses (customer_id);

-- ───────── Fournisseurs ─────────
create table public.suppliers (
  id uuid primary key default gen_random_uuid(), name text not null, country text, contact_person text, email text, phone text,
  address text, tax_info text, payment_terms text, currency text not null default 'MAD' check (currency in ('MAD','EUR','USD','CNY','TRY')),
  reference text, notes text, is_active boolean not null default true, deleted_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());

-- ───────── Catalogue ─────────
create table public.brands (id uuid primary key default gen_random_uuid(), name text not null unique, slug text not null unique, logo_path text,
  is_active boolean not null default true, created_at timestamptz not null default now());
create table public.categories (
  id uuid primary key default gen_random_uuid(), parent_id uuid references public.categories, slug text not null unique,
  name_fr text not null, name_ar text, name_en text, image_path text, sort int not null default 0, is_active boolean not null default true,
  created_at timestamptz not null default now(), check (parent_id is distinct from id));
create index on public.categories (parent_id);
create table public.vat_rates (rate numeric(5,2) primary key check (rate between 0 and 100), label text not null, is_default boolean not null default false);
create unique index on public.vat_rates (is_default) where is_default;
create table public.products (
  id uuid primary key default gen_random_uuid(),
  subsidiary_id uuid not null references public.subsidiaries, branch_id uuid references public.branches,
  category_id uuid references public.categories, brand_id uuid references public.brands, supplier_id uuid references public.suppliers, supplier_ref text,
  slug text not null unique, name_fr text not null, name_ar text, name_en text, description_fr text, description_ar text, description_en text,
  specs jsonb not null default '{}', vat_rate numeric(5,2) not null references public.vat_rates, unit public.unit_kind not null default 'piece',
  weight_kg numeric(12,3), length_cm numeric(10,2), width_cm numeric(10,2), height_cm numeric(10,2),
  is_active boolean not null default false, is_featured boolean not null default false, search_text text not null default '', deleted_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index on public.products (category_id); create index on public.products (brand_id); create index on public.products (subsidiary_id);
create index products_search on public.products using gin (search_text extensions.gin_trgm_ops);
create table public.product_variants (
  id uuid primary key default gen_random_uuid(), product_id uuid not null references public.products on delete cascade,
  sku text not null unique, barcode text unique, name text, attributes jsonb not null default '{}',
  selling_price numeric(14,4) not null check (selling_price >= 0), promo_price numeric(14,4) check (promo_price >= 0),
  promo_from timestamptz, promo_to timestamptz, min_stock numeric(14,3) not null default 0 check (min_stock >= 0),
  is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (promo_price is null or promo_price < selling_price), check (promo_to is null or promo_from is null or promo_to > promo_from));
create index on public.product_variants (product_id);
-- Prix d'achat dans une table séparée : jamais lisible par le public.
create table public.product_costs (variant_id uuid primary key references public.product_variants on delete cascade,
  purchase_price numeric(14,4) check (purchase_price >= 0), avg_cost numeric(14,4) not null default 0, updated_at timestamptz not null default now());
create table public.product_images (id uuid primary key default gen_random_uuid(), product_id uuid not null references public.products on delete cascade,
  path text not null, alt text, sort int not null default 0, created_at timestamptz not null default now());
create index on public.product_images (product_id, sort);
create table public.customer_prices (customer_id uuid references public.customers on delete cascade, variant_id uuid references public.product_variants on delete cascade,
  price numeric(14,4) not null check (price >= 0), created_at timestamptz not null default now(), primary key (customer_id, variant_id));

-- ───────── Stock ─────────
create table public.stock (
  variant_id uuid references public.product_variants, warehouse_id uuid references public.warehouses,
  physical numeric(14,3) not null default 0 check (physical >= 0), reserved numeric(14,3) not null default 0 check (reserved >= 0),
  available numeric(14,3) generated always as (physical - reserved) stored, updated_at timestamptz not null default now(),
  primary key (variant_id, warehouse_id), check (reserved <= physical));
create index on public.stock (warehouse_id);
create table public.stock_movements (
  id bigint generated always as identity primary key, variant_id uuid not null references public.product_variants, quantity numeric(14,3) not null check (quantity > 0),
  type public.movement_type not null, from_warehouse_id uuid references public.warehouses, to_warehouse_id uuid references public.warehouses,
  ref_type text, ref_id uuid, ref_number text, unit_cost numeric(14,4), user_id uuid, notes text, created_at timestamptz not null default now(),
  check (from_warehouse_id is not null or to_warehouse_id is not null), check (from_warehouse_id is distinct from to_warehouse_id));
create index on public.stock_movements (variant_id, created_at desc); create index on public.stock_movements (created_at desc);
create index on public.stock_movements (from_warehouse_id); create index on public.stock_movements (to_warehouse_id);

-- ───────── Ventes ─────────
create table public.payment_methods (code text primary key, name_fr text not null, name_ar text, name_en text, is_online boolean not null default false,
  pay_after_delivery boolean not null default false, instructions text, is_active boolean not null default true, sort int not null default 0);
create table public.delivery_zones (id uuid primary key default gen_random_uuid(), city text not null unique, fee numeric(14,2) not null check (fee >= 0),
  free_from numeric(14,2), is_active boolean not null default true);
create table public.orders (
  id uuid primary key default gen_random_uuid(), number text not null unique, branch_id uuid not null references public.branches,
  customer_id uuid not null references public.customers, status public.order_status not null default 'pending',
  source text not null check (source in ('web','staff')), payment_method text not null references public.payment_methods,
  delivery_mode text not null check (delivery_mode in ('delivery','pickup')), billing_address jsonb not null, delivery_address jsonb,
  subtotal numeric(14,2) not null default 0, delivery_fee numeric(14,2) not null default 0 check (delivery_fee >= 0), delivery_fee_pending boolean not null default false,
  vat_total numeric(14,2) not null default 0, total numeric(14,2) not null default 0, amount_paid numeric(14,2) not null default 0,
  payment_term_days int not null default 0, notes text, client_key text, cancel_reason text, created_by uuid,
  confirmed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (customer_id, client_key, branch_id));
create index on public.orders (customer_id, created_at desc); create index on public.orders (branch_id, created_at desc); create index on public.orders (status);
create table public.order_items (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders on delete cascade, position int not null,
  variant_id uuid not null references public.product_variants, sku text not null, name text not null, unit public.unit_kind not null,
  quantity numeric(14,3) not null check (quantity > 0), list_price numeric(14,4) not null, unit_price numeric(14,4) not null check (unit_price >= 0),
  vat_rate numeric(5,2) not null, line_ht numeric(14,2) not null, line_vat numeric(14,2) not null,
  exited_qty numeric(14,3) not null default 0, delivered_qty numeric(14,3) not null default 0, returned_qty numeric(14,3) not null default 0,
  invoiced_qty numeric(14,3) not null default 0,
  check (exited_qty between 0 and quantity), check (delivered_qty between 0 and exited_qty), check (returned_qty between 0 and delivered_qty), check (invoiced_qty between 0 and quantity));
create index on public.order_items (order_id); create index on public.order_items (variant_id);
create table public.order_status_history (id bigint generated always as identity primary key, order_id uuid not null references public.orders on delete cascade,
  status public.order_status not null, note text, user_id uuid, created_at timestamptz not null default now());
create index on public.order_status_history (order_id);
create table public.stock_reservations (
  id uuid primary key default gen_random_uuid(), order_item_id uuid not null references public.order_items on delete cascade,
  warehouse_id uuid not null references public.warehouses, quantity numeric(14,3) not null check (quantity > 0),
  consumed numeric(14,3) not null default 0, released numeric(14,3) not null default 0,
  open_qty numeric(14,3) generated always as (quantity - consumed - released) stored, created_at timestamptz not null default now(),
  check (consumed >= 0 and released >= 0 and consumed + released <= quantity));
create index on public.stock_reservations (order_item_id); create index on public.stock_reservations (warehouse_id);

create table public.goods_exit_notes (id uuid primary key default gen_random_uuid(), number text not null unique, order_id uuid not null references public.orders,
  branch_id uuid not null references public.branches, warehouse_id uuid not null references public.warehouses, created_by uuid, created_at timestamptz not null default now());
create index on public.goods_exit_notes (order_id);
create table public.delivery_notes (id uuid primary key default gen_random_uuid(), number text not null unique, order_id uuid not null references public.orders,
  branch_id uuid not null references public.branches, exit_note_id uuid not null unique references public.goods_exit_notes,
  status text not null default 'in_transit' check (status in ('in_transit','delivered','partially_delivered','refused')),
  received_by text, delivered_at timestamptz, created_by uuid, created_at timestamptz not null default now());
create index on public.delivery_notes (order_id);
-- Lignes communes au bon de sortie et au bon de livraison (même chargement physique).
create table public.dispatch_items (id uuid primary key default gen_random_uuid(), exit_note_id uuid not null references public.goods_exit_notes on delete cascade,
  order_item_id uuid not null references public.order_items, quantity numeric(14,3) not null check (quantity > 0),
  delivered_qty numeric(14,3) check (delivered_qty between 0 and quantity));
create index on public.dispatch_items (exit_note_id); create index on public.dispatch_items (order_item_id);

create table public.returns (id uuid primary key default gen_random_uuid(), number text not null unique, order_id uuid not null references public.orders,
  branch_id uuid not null references public.branches, warehouse_id uuid not null references public.warehouses, reason text not null,
  credit_note_id uuid, created_by uuid, created_at timestamptz not null default now());
create index on public.returns (order_id);
create table public.return_items (id uuid primary key default gen_random_uuid(), return_id uuid not null references public.returns on delete cascade,
  order_item_id uuid not null references public.order_items, quantity numeric(14,3) not null check (quantity > 0), is_damaged boolean not null default false);
create index on public.return_items (return_id);

-- ───────── Facturation et paiements ─────────
create table public.invoices (
  id uuid primary key default gen_random_uuid(), kind public.invoice_kind not null, number text not null unique, branch_id uuid not null references public.branches,
  order_id uuid not null references public.orders, customer_id uuid not null references public.customers, original_invoice_id uuid references public.invoices,
  issuer jsonb not null, customer jsonb not null, issued_on date not null default current_date, due_on date,
  subtotal numeric(14,2) not null, vat_total numeric(14,2) not null, total numeric(14,2) not null check (total >= 0),
  amount_paid numeric(14,2) not null default 0, amount_credited numeric(14,2) not null default 0, reason text,
  created_by uuid, created_at timestamptz not null default now(),
  check (amount_credited between 0 and total), check ((kind = 'credit_note') = (original_invoice_id is not null)));
create index on public.invoices (customer_id, issued_on desc); create index on public.invoices (order_id); create index on public.invoices (branch_id, issued_on desc);
alter table public.returns add foreign key (credit_note_id) references public.invoices;
create table public.invoice_items (id uuid primary key default gen_random_uuid(), invoice_id uuid not null references public.invoices on delete cascade, position int not null,
  order_item_id uuid references public.order_items, sku text, name text not null, unit public.unit_kind, quantity numeric(14,3) not null, unit_price numeric(14,4) not null,
  vat_rate numeric(5,2) not null, line_ht numeric(14,2) not null, line_vat numeric(14,2) not null);
create index on public.invoice_items (invoice_id);
create table public.payments (
  id uuid primary key default gen_random_uuid(), receipt_number text unique, branch_id uuid not null references public.branches,
  customer_id uuid not null references public.customers, order_id uuid not null references public.orders, refund_of uuid references public.payments,
  method text not null references public.payment_methods, amount numeric(14,2) not null check (amount > 0), status public.payment_status not null default 'pending',
  reference text, paid_on date not null default current_date, note text, gateway_payload jsonb, recorded_by uuid, verified_by uuid, verified_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index on public.payments (order_id); create index on public.payments (customer_id); create index on public.payments (branch_id, created_at desc); create index on public.payments (status);
create table public.payment_allocations (id uuid primary key default gen_random_uuid(), payment_id uuid not null references public.payments,
  order_id uuid not null references public.orders, invoice_id uuid references public.invoices, amount numeric(14,2) not null check (amount <> 0),
  created_at timestamptz not null default now());
create index on public.payment_allocations (payment_id); create index on public.payment_allocations (order_id); create index on public.payment_allocations (invoice_id);

-- ───────── Achats ─────────
create table public.purchase_orders (
  id uuid primary key default gen_random_uuid(), number text not null unique, branch_id uuid not null references public.branches, warehouse_id uuid not null references public.warehouses,
  supplier_id uuid not null references public.suppliers, status public.po_status not null default 'draft', currency text not null check (currency in ('MAD','EUR','USD','CNY','TRY')),
  exchange_rate numeric(14,6) not null default 1 check (exchange_rate > 0), expected_on date, total numeric(14,2) not null default 0, notes text,
  created_by uuid, sent_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check (currency <> 'MAD' or exchange_rate = 1));
create index on public.purchase_orders (supplier_id); create index on public.purchase_orders (branch_id, created_at desc);
create table public.purchase_order_items (id uuid primary key default gen_random_uuid(), purchase_order_id uuid not null references public.purchase_orders on delete cascade,
  variant_id uuid not null references public.product_variants, quantity numeric(14,3) not null check (quantity > 0), unit_cost numeric(14,4) not null check (unit_cost >= 0),
  received_qty numeric(14,3) not null default 0, check (received_qty between 0 and quantity));
create index on public.purchase_order_items (purchase_order_id); create index on public.purchase_order_items (variant_id);
create table public.goods_receipts (id uuid primary key default gen_random_uuid(), number text not null unique, purchase_order_id uuid not null references public.purchase_orders,
  branch_id uuid not null references public.branches, warehouse_id uuid not null references public.warehouses, notes text, created_by uuid, created_at timestamptz not null default now());
create index on public.goods_receipts (purchase_order_id);
create table public.goods_receipt_items (id uuid primary key default gen_random_uuid(), goods_receipt_id uuid not null references public.goods_receipts on delete cascade,
  purchase_order_item_id uuid not null references public.purchase_order_items, quantity numeric(14,3) not null check (quantity > 0));
create index on public.goods_receipt_items (goods_receipt_id);
create table public.supplier_invoices (id uuid primary key default gen_random_uuid(), supplier_id uuid not null references public.suppliers, purchase_order_id uuid references public.purchase_orders,
  branch_id uuid not null references public.branches, number text not null, amount numeric(14,2) not null check (amount > 0), currency text not null, exchange_rate numeric(14,6) not null default 1,
  issued_on date not null, due_on date, amount_paid numeric(14,2) not null default 0, file_path text, created_by uuid, created_at timestamptz not null default now(),
  unique (supplier_id, number), check (amount_paid between 0 and amount));
create table public.supplier_payments (id uuid primary key default gen_random_uuid(), supplier_invoice_id uuid not null references public.supplier_invoices, amount numeric(14,2) not null check (amount > 0),
  paid_on date not null default current_date, reference text, created_by uuid, created_at timestamptz not null default now());

create table public.stock_counts (id uuid primary key default gen_random_uuid(), number text not null unique, branch_id uuid not null references public.branches,
  warehouse_id uuid not null references public.warehouses, status text not null default 'open' check (status in ('open','posted','cancelled')),
  created_by uuid, posted_by uuid, posted_at timestamptz, created_at timestamptz not null default now());
create unique index one_open_count on public.stock_counts (warehouse_id) where status = 'open';
create table public.stock_count_items (id uuid primary key default gen_random_uuid(), stock_count_id uuid not null references public.stock_counts on delete cascade,
  variant_id uuid not null references public.product_variants, counted numeric(14,3) check (counted >= 0), difference numeric(14,3), unique (stock_count_id, variant_id));

-- ───────── Transversal ─────────
create table public.attachments (id uuid primary key default gen_random_uuid(), entity text not null check (entity in ('supplier','purchase_order')), entity_id uuid not null,
  name text not null, path text not null, created_by uuid default auth.uid(), created_at timestamptz not null default now());
create table public.document_sequences (branch_id uuid references public.branches, doc_type public.doc_type, year int, prefix text not null check (prefix ~ '^[A-Z0-9]{1,6}$'),
  padding int not null default 5 check (padding between 3 and 10), next_value bigint not null default 1 check (next_value >= 1), primary key (branch_id, doc_type, year));
create table public.notifications (id bigint generated always as identity primary key, user_id uuid not null references public.users on delete cascade,
  kind text not null, ref text, link text, read_at timestamptz, created_at timestamptz not null default now());
create index on public.notifications (user_id, created_at desc);
create table public.notification_outbox (id bigint generated always as identity primary key, channel text not null check (channel in ('email','sms')), recipient text not null,
  kind text not null, ref text, locale text not null default 'fr', status text not null default 'queued' check (status in ('queued','sent','failed')),
  attempts int not null default 0, last_error text, created_at timestamptz not null default now(), sent_at timestamptz);
create index on public.notification_outbox (status, created_at);
create table public.support_requests (id uuid primary key default gen_random_uuid(), customer_id uuid references public.customers, branch_id uuid not null references public.branches,
  name text not null, email text, phone text, subject text not null, message text not null, status text not null default 'open' check (status in ('open','answered','closed')),
  reply text, replied_by uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table public.settings (key text primary key, value jsonb not null, description text not null, updated_at timestamptz not null default now());
create table public.audit_logs (id bigint generated always as identity primary key, user_id uuid, table_name text not null, row_id text, action text not null,
  old_data jsonb, new_data jsonb, created_at timestamptz not null default now());
create index on public.audit_logs (created_at desc); create index on public.audit_logs (table_name, row_id);
create table app.rate_limits (key text primary key, hits int not null, window_start timestamptz not null);
