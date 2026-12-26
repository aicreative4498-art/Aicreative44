set check_function_bodies = off;
-- ───────── Facturation ─────────
create function app.issuer(b uuid) returns jsonb language sql stable security definer set search_path = '' as $$
  select to_jsonb(s) - 'id' - 'group_id' - 'web_branch_id' - 'created_at' - 'updated_at' - 'is_active' || jsonb_build_object('branch', br.name, 'branch_address', br.address, 'branch_city', br.city, 'branch_phone', br.phone)
  from public.branches br join public.subsidiaries s on s.id = br.subsidiary_id where br.id = b $$;
create function app.invoice_customer(o uuid) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('code', c.code, 'kind', c.kind, 'full_name', c.full_name, 'company_name', c.company_name, 'ice', c.ice, 'if_number', c.if_number, 'rc', c.rc, 'phone', c.phone, 'email', c.email, 'address', x.billing_address)
  from public.orders x join public.customers c on c.id = x.customer_id where x.id = o $$;
create function public.create_invoice(p_order uuid, p_kind text default 'invoice', p_basis text default 'order') returns uuid language plpgsql security definer set search_path = '' as $$
declare o public.orders; iss jsonb; cu jsonb; i uuid; r record; k int := 0; ht numeric := 0; vat numeric := 0; lh numeric; lv numeric; fv numeric := app.setting('delivery_vat', 20); a record; rest numeric; t numeric; firsti boolean;
begin
  select * into o from public.orders where id = p_order for update; perform app.require('invoices.write', o.branch_id);
  if p_kind not in ('invoice','proforma') or p_basis not in ('order','delivered') then raise exception 'Requête invalide'; end if;
  if o.status = 'cancelled' or (p_kind = 'invoice' and o.status = 'pending') then raise exception 'Statut incompatible' using detail = o.status::text; end if;
  iss := app.issuer(o.branch_id); cu := app.invoice_customer(p_order);
  if p_kind = 'invoice' then
    if exists (select 1 from unnest(array['legal_name','ice','if_number','rc','address']) f where coalesce(iss ->> f, '') = '') then raise exception 'Complétez l''identité légale de la filiale (raison sociale, ICE, IF, RC, adresse) avant de facturer'; end if;
    if cu ->> 'kind' = 'professional' and cu ->> 'ice' is null then raise exception 'L''ICE du client professionnel est obligatoire'; end if; end if;
  firsti := p_kind = 'proforma' or not exists (select 1 from public.invoices where order_id = p_order and kind = 'invoice');
  create temp table if not exists _lines (item uuid, sku text, name text, unit public.unit_kind, q numeric, up numeric, vr numeric, lh numeric, lv numeric) on commit drop; truncate _lines;
  for r in select *, case when p_kind = 'proforma' then quantity when p_basis = 'delivered' then delivered_qty - invoiced_qty else quantity - invoiced_qty end q from public.order_items where order_id = p_order order by position loop
    continue when r.q <= 0; lh := case when r.q = r.quantity then r.line_ht else round(r.unit_price * r.q, 2) end; lv := round(lh * r.vat_rate / 100, 2);
    insert into _lines values (r.id, r.sku, r.name, r.unit, r.q, r.unit_price, r.vat_rate, lh, lv); ht := ht + lh; vat := vat + lv; k := k + 1; end loop;
  if k = 0 then raise exception 'Rien à facturer'; end if;
  if firsti and o.delivery_fee > 0 then lv := round(o.delivery_fee * fv / 100, 2); insert into _lines values (null, null, 'Frais de livraison', null, 1, o.delivery_fee, fv, o.delivery_fee, lv); ht := ht + o.delivery_fee; vat := vat + lv; end if;
  insert into public.invoices (kind, number, branch_id, order_id, customer_id, issuer, customer, due_on, subtotal, vat_total, total, created_by)
  values (p_kind::public.invoice_kind, app.next_number(o.branch_id, p_kind::public.doc_type), o.branch_id, p_order, o.customer_id, iss, cu, case when p_kind = 'proforma' then current_date + 30 else current_date + o.payment_term_days end, ht, vat, ht + vat, auth.uid()) returning id into i;
  insert into public.invoice_items (invoice_id, position, order_item_id, sku, name, unit, quantity, unit_price, vat_rate, line_ht, line_vat)
    select i, row_number() over (order by l.item is null, oi.position), l.item, l.sku, l.name, l.unit, l.q, l.up, l.vr, l.lh, l.lv from _lines l left join public.order_items oi on oi.id = l.item;
  if p_kind = 'proforma' then return i; end if;
  update public.order_items oi set invoiced_qty = invoiced_qty + l.q from _lines l where l.item = oi.id;
  -- Les acomptes déjà vérifiés sont imputés sur la facture.
  rest := ht + vat;
  for a in select payment_id, sum(amount) amt from public.payment_allocations where order_id = p_order and invoice_id is null group by 1 having sum(amount) > 0 loop
    exit when rest <= 0; t := least(rest, a.amt);
    insert into public.payment_allocations (payment_id, order_id, invoice_id, amount) values (a.payment_id, p_order, null, -t), (a.payment_id, p_order, i, t); rest := rest - t; end loop;
  perform app.refresh_paid(p_order); perform app.notify_customer(o.customer_id, 'invoice_available', (select number from public.invoices where id = i), '/account/documents/invoices'); return i; end $$;
-- Avoir total (p_return null) ou avoir sur un retour enregistré.
create function public.create_credit_note(p_invoice uuid, p_return uuid default null, p_reason text default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare v public.invoices; rt public.returns; i uuid; ht numeric := 0; vat numeric := 0; r record; k int := 0; q numeric; lh numeric; lv numeric;
begin
  select * into v from public.invoices where id = p_invoice for update; perform app.require('invoices.write', v.branch_id);
  if v.kind <> 'invoice' then raise exception 'Seule une facture peut faire l''objet d''un avoir'; end if;
  i := gen_random_uuid(); create temp table if not exists _cn (pos int, item uuid, sku text, name text, unit public.unit_kind, q numeric, up numeric, vr numeric, lh numeric, lv numeric) on commit drop; truncate _cn;
  if p_return is null then
    if v.amount_credited > 0 then raise exception 'Cette facture a déjà un avoir'; end if;
    if coalesce(trim(p_reason), '') = '' then raise exception 'Le motif est obligatoire'; end if;
    insert into _cn select position, order_item_id, sku, name, unit, quantity, unit_price, vat_rate, line_ht, line_vat from public.invoice_items where invoice_id = p_invoice;
    update public.order_items oi set invoiced_qty = invoiced_qty - c.q from _cn c where c.item = oi.id;
  else
    select * into rt from public.returns where id = p_return for update;
    if rt.order_id <> v.order_id then raise exception 'Ce retour ne concerne pas cette facture'; end if; if rt.credit_note_id is not null then raise exception 'Ce retour a déjà un avoir'; end if;
    for r in select ii.*, sum(ri.quantity) rq from public.return_items ri join public.invoice_items ii on ii.order_item_id = ri.order_item_id and ii.invoice_id = p_invoice where ri.return_id = p_return group by ii.id loop
      q := least(r.rq, r.quantity); lh := case when q = r.quantity then r.line_ht else round(r.unit_price * q, 2) end; lv := round(lh * r.vat_rate / 100, 2); k := k + 1;
      insert into _cn values (k, r.order_item_id, r.sku, r.name, r.unit, q, r.unit_price, r.vat_rate, lh, lv); end loop;
    if k = 0 then raise exception 'Rien à créditer sur cette facture'; end if; end if;
  select sum(c.lh), sum(c.lv) into ht, vat from _cn c;
  if v.amount_credited + ht + vat > v.total then raise exception 'L''avoir dépasse le montant de la facture'; end if;
  insert into public.invoices (id, kind, number, branch_id, order_id, customer_id, original_invoice_id, issuer, customer, subtotal, vat_total, total, reason, created_by)
  values (i, 'credit_note', app.next_number(v.branch_id, 'credit_note'), v.branch_id, v.order_id, v.customer_id, v.id, v.issuer, v.customer, ht, vat, ht + vat, coalesce(p_reason, rt.reason), auth.uid());
  insert into public.invoice_items (invoice_id, position, order_item_id, sku, name, unit, quantity, unit_price, vat_rate, line_ht, line_vat) select i, c.pos, c.item, c.sku, c.name, c.unit, c.q, c.up, c.vr, c.lh, c.lv from _cn c;
  update public.invoices set amount_credited = amount_credited + ht + vat where id = p_invoice; if p_return is not null then update public.returns set credit_note_id = i where id = p_return; end if;
  perform app.notify_customer(v.customer_id, 'credit_note_available', (select number from public.invoices where id = i), '/account/documents/invoices'); return i; end $$;

-- ───────── Paiements ─────────
create function app.refresh_paid(o uuid) returns void language sql security definer set search_path = '' as $$
  update public.orders set amount_paid = coalesce((select sum(amount) from public.payment_allocations where order_id = o), 0) where id = o;
  update public.invoices v set amount_paid = coalesce((select sum(amount) from public.payment_allocations a where a.invoice_id = v.id), 0) where v.order_id = o and v.kind = 'invoice' $$;
create function app.customer_balance(c uuid) returns numeric language sql stable security definer set search_path = '' as $$
  select coalesce(sum(total - amount_credited - amount_paid), 0) from public.invoices where customer_id = c and kind = 'invoice' $$;
create function app.customer_exposure(c uuid) returns numeric language sql stable security definer set search_path = '' as $$
  select app.customer_balance(c) + coalesce((select sum(o.total - o.amount_paid) from public.orders o where o.customer_id = c and o.status not in ('pending','cancelled','completed','returned') and not exists (select 1 from public.invoices i where i.order_id = o.id and i.kind = 'invoice')), 0) $$;
-- Un paiement hors ligne est toujours créé « en attente », y compris par un administrateur.
create function public.record_payment(p_order uuid, p_method text, p_amount numeric, p_reference text default null, p_paid_on date default current_date, p_note text default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare o public.orders; m public.payment_methods; i uuid;
begin
  select * into o from public.orders where id = p_order; select * into m from public.payment_methods where code = p_method and is_active;
  if o.id is null or m.code is null then raise exception 'Requête invalide'; end if;
  if o.customer_id is distinct from app.my_customer_id() then perform app.require('payments.write', o.branch_id); elsif m.pay_after_delivery then raise exception 'Ce règlement est encaissé à la livraison'; end if;
  if m.is_online then raise exception 'Un paiement en ligne ne peut pas être saisi à la main'; end if; if o.status = 'cancelled' then raise exception 'Commande annulée'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Montant invalide'; end if;
  if p_amount > o.total - o.amount_paid - coalesce((select sum(amount) from public.payments where order_id = p_order and status = 'pending' and refund_of is null and method in (select code from public.payment_methods where not is_online)), 0) then raise exception 'Le montant dépasse le reste à payer'; end if;
  insert into public.payments (branch_id, customer_id, order_id, method, amount, reference, paid_on, note, recorded_by) values (o.branch_id, o.customer_id, o.id, p_method, p_amount, nullif(trim(p_reference), ''), coalesce(p_paid_on, current_date), nullif(trim(p_note), ''), auth.uid()) returning id into i;
  perform app.notify_staff('payments.verify', o.branch_id, 'payment_pending', o.number, '/admin/payments?status=pending'); return i; end $$;
create function app.apply_payment(p public.payments) returns void language plpgsql security definer set search_path = '' as $$
declare rest numeric := p.amount; r record; t numeric; o public.orders;
begin
  select * into o from public.orders where id = p.order_id for update;
  if p.refund_of is null then
    for r in select id, total - amount_credited - amount_paid due from public.invoices where order_id = p.order_id and kind = 'invoice' and total - amount_credited - amount_paid > 0 order by issued_on, created_at loop
      exit when rest <= 0; t := least(rest, r.due); insert into public.payment_allocations (payment_id, order_id, invoice_id, amount) values (p.id, p.order_id, r.id, t); rest := rest - t; end loop;
    if rest > 0 then insert into public.payment_allocations (payment_id, order_id, amount) values (p.id, p.order_id, rest); end if;
  else
    -- Rembourse d'abord les acomptes libres, puis les factures créditées.
    for r in select invoice_id, sum(amount) a from public.payment_allocations where payment_id in (select id from public.payments where id = p.refund_of or refund_of = p.refund_of) group by 1 having sum(amount) > 0 order by invoice_id nulls first loop
      exit when rest <= 0; t := least(rest, r.a); insert into public.payment_allocations (payment_id, order_id, invoice_id, amount) values (p.id, p.order_id, r.invoice_id, -t); rest := rest - t; end loop;
    if rest > 0 then raise exception 'Le remboursement dépasse le paiement d''origine'; end if; end if;
  update public.payments set receipt_number = app.next_number(p.branch_id, 'receipt') where id = p.id; perform app.refresh_paid(p.order_id);
  select * into o from public.orders where id = p.order_id;
  if p.refund_of is null and o.status in ('stock_reserved','awaiting_payment') and o.amount_paid >= o.total then perform app.log_status(o.id, 'payment_verified'); end if;
  perform app.notify_customer(p.customer_id, case when p.refund_of is null then 'payment_confirmed' else 'refund_confirmed' end, o.number, '/account/payments'); end $$;
create function public.verify_payment(p_payment uuid, p_accept boolean, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare p public.payments;
begin
  select * into p from public.payments where id = p_payment for update; perform app.require('payments.verify', p.branch_id);
  if p.status <> 'pending' then raise exception 'Ce paiement a déjà été traité'; end if;
  if (select is_online from public.payment_methods where code = p.method) and p.refund_of is null then raise exception 'Un paiement en ligne est confirmé uniquement par la banque'; end if;
  update public.payments set status = case when p_accept then 'verified' else 'rejected' end::public.payment_status, verified_by = auth.uid(), verified_at = now(), note = coalesce(nullif(trim(p_note), ''), note) where id = p_payment returning * into p;
  if p_accept then perform app.apply_payment(p); else perform app.notify_customer(p.customer_id, 'payment_rejected', (select number from public.orders where id = p.order_id), '/account/payments'); end if; end $$;
create function public.request_refund(p_payment uuid, p_amount numeric, p_reason text) returns uuid language plpgsql security definer set search_path = '' as $$
declare p public.payments; i uuid;
begin
  select * into p from public.payments where id = p_payment for update; perform app.require('payments.write', p.branch_id);
  if p.status <> 'verified' or p.refund_of is not null then raise exception 'Seul un paiement vérifié peut être remboursé'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'Le motif est obligatoire'; end if;
  if p_amount <= 0 or p_amount > p.amount - coalesce((select sum(amount) from public.payments where refund_of = p.id and status in ('pending','verified')), 0) then raise exception 'Montant invalide'; end if;
  insert into public.payments (branch_id, customer_id, order_id, refund_of, method, amount, note, recorded_by) values (p.branch_id, p.customer_id, p.order_id, p.id, p.method, p_amount, p_reason, auth.uid()) returning id into i; return i; end $$;
-- Paiement en ligne : création par le client, confirmation réservée au rappel serveur signé par la banque.
create function public.start_online_payment(p_order uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare o public.orders; i uuid; m text;
begin
  select * into o from public.orders where id = p_order and customer_id = app.my_customer_id(); if o.id is null then raise exception 'Commande introuvable'; end if;
  select code into m from public.payment_methods where is_online and is_active order by sort limit 1; if m is null then raise exception 'Le paiement par carte n''est pas encore activé'; end if;
  if o.status = 'cancelled' or o.delivery_fee_pending or o.total <= o.amount_paid then raise exception 'Rien à payer pour cette commande'; end if;
  insert into public.payments (branch_id, customer_id, order_id, method, amount, recorded_by) values (o.branch_id, o.customer_id, o.id, m, o.total - o.amount_paid, auth.uid()) returning id into i;
  return jsonb_build_object('payment_id', i, 'amount', o.total - o.amount_paid, 'order', o.number, 'name', o.billing_address ->> 'recipient', 'email', (select email from public.customers where id = o.customer_id)); end $$;
create function public.gateway_result(p_payment uuid, p_ok boolean, p_amount numeric, p_reference text, p_payload jsonb) returns text language plpgsql security definer set search_path = '' as $$
declare p public.payments;
begin
  select * into p from public.payments where id = p_payment for update;
  if p.id is null or p.refund_of is not null or not (select is_online from public.payment_methods where code = p.method) then return 'unknown'; end if;
  if p.status = 'verified' then return 'already_verified'; end if;
  if p_ok and p_amount is distinct from p.amount then p_ok := false; p_payload := p_payload || '{"siouri_error":"amount_mismatch"}'; end if;
  update public.payments set status = case when p_ok then 'verified' else 'failed' end::public.payment_status, reference = p_reference, gateway_payload = p_payload, verified_at = now() where id = p.id returning * into p;
  if p_ok then perform app.apply_payment(p); return 'verified'; end if;
  perform app.notify_staff('payments.read', p.branch_id, 'online_payment_failed', (select number from public.orders where id = p.order_id), '/admin/payments?status=failed'); return 'failed'; end $$;
create function public.send_due_reminders() returns int language plpgsql security definer set search_path = '' as $$
declare r record; k int := 0;
begin for r in select i.*, c.user_id from public.invoices i join public.customers c on c.id = i.customer_id where i.kind = 'invoice' and i.total - i.amount_credited - i.amount_paid > 0 and i.due_on <= current_date + 3
    and not exists (select 1 from public.notification_outbox n where n.kind = 'payment_due' and n.ref = i.number and n.created_at > now() - interval '7 days')
    and not exists (select 1 from public.notifications n where n.user_id = c.user_id and n.kind = 'payment_due' and n.ref = i.number and n.created_at > now() - interval '7 days') loop
  perform app.notify_customer(r.customer_id, 'payment_due', r.number, '/account/documents/invoices'); k := k + 1; end loop; return k; end $$;

-- ───────── Achats ─────────
create function public.create_purchase_order(p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare b uuid; i uuid; cur text; rate numeric;
begin
  select branch_id into b from public.warehouses where id = (p ->> 'warehouse_id')::uuid and is_active; perform app.require('purchases.write', b);
  select currency into cur from public.suppliers where id = (p ->> 'supplier_id')::uuid and is_active; if cur is null then raise exception 'Fournisseur introuvable'; end if;
  cur := coalesce(nullif(p ->> 'currency', ''), cur); rate := case when cur = 'MAD' then 1 else nullif(p ->> 'exchange_rate', '')::numeric end; if rate is null then raise exception 'Indiquez le taux de change vers le dirham'; end if;
  if jsonb_array_length(coalesce(p -> 'items', '[]')) = 0 then raise exception 'La commande est vide'; end if;
  insert into public.purchase_orders (number, branch_id, warehouse_id, supplier_id, currency, exchange_rate, expected_on, notes, created_by)
  values (app.next_number(b, 'purchase_order'), b, (p ->> 'warehouse_id')::uuid, (p ->> 'supplier_id')::uuid, cur, rate, nullif(p ->> 'expected_on', '')::date, nullif(trim(p ->> 'notes'), ''), auth.uid()) returning id into i;
  insert into public.purchase_order_items (purchase_order_id, variant_id, quantity, unit_cost) select i, (e ->> 'variant_id')::uuid, (e ->> 'quantity')::numeric, (e ->> 'unit_cost')::numeric from jsonb_array_elements(p -> 'items') e;
  update public.purchase_orders set total = (select sum(round(quantity * unit_cost, 2)) from public.purchase_order_items where purchase_order_id = i) where id = i; return i; end $$;
create function public.set_purchase_status(p_po uuid, p_status public.po_status) returns void language plpgsql security definer set search_path = '' as $$
declare po public.purchase_orders;
begin select * into po from public.purchase_orders where id = p_po for update; perform app.require('purchases.write', po.branch_id);
  if not ((p_status = 'sent' and po.status = 'draft') or (p_status = 'cancelled' and po.status in ('draft','sent')) or (p_status = 'received' and po.status = 'partially_received')) then raise exception 'Changement de statut impossible'; end if;
  update public.purchase_orders set status = p_status, sent_at = case when p_status = 'sent' then now() else sent_at end where id = p_po; end $$;
create function public.receive_goods(p_po uuid, p_lines jsonb, p_notes text default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare po public.purchase_orders; g uuid; n text; r record; k int := 0; onhand numeric; mad numeric;
begin
  select * into po from public.purchase_orders where id = p_po for update; perform app.require('inventory.write', po.branch_id);
  if po.status not in ('sent','partially_received') then raise exception 'Cette commande fournisseur n''est pas en attente de réception'; end if;
  n := app.next_number(po.branch_id, 'goods_receipt');
  insert into public.goods_receipts (number, purchase_order_id, branch_id, warehouse_id, notes, created_by) values (n, p_po, po.branch_id, po.warehouse_id, nullif(trim(p_notes), ''), auth.uid()) returning id into g;
  for r in select i.*, (e ->> 'quantity')::numeric q from jsonb_array_elements(p_lines) e join public.purchase_order_items i on i.id = (e ->> 'item_id')::uuid and i.purchase_order_id = p_po where nullif(e ->> 'quantity', '')::numeric > 0 order by i.variant_id loop
    if r.received_qty + r.q > r.quantity then raise exception 'Réception supérieure à la quantité commandée'; end if;
    mad := round(r.unit_cost * po.exchange_rate, 4);
    insert into public.product_costs (variant_id, purchase_price, avg_cost) values (r.variant_id, mad, 0) on conflict do nothing;
    perform 1 from public.product_costs where variant_id = r.variant_id for update;
    select coalesce(sum(physical), 0) into onhand from public.stock where variant_id = r.variant_id;
    update public.product_costs set avg_cost = round((onhand * case when avg_cost = 0 then mad else avg_cost end + r.q * mad) / (onhand + r.q), 4), purchase_price = mad where variant_id = r.variant_id;
    perform app.move_stock(r.variant_id, r.q, 'receipt', null, po.warehouse_id, 'goods_receipt', g, n, null, mad);
    update public.purchase_order_items set received_qty = received_qty + r.q where id = r.id; insert into public.goods_receipt_items (goods_receipt_id, purchase_order_item_id, quantity) values (g, r.id, r.q); k := k + 1; end loop;
  if k = 0 then raise exception 'Aucune quantité reçue'; end if;
  update public.purchase_orders set status = case when exists (select 1 from public.purchase_order_items where purchase_order_id = p_po and received_qty < quantity) then 'partially_received' else 'received' end::public.po_status where id = p_po; return g; end $$;
create function public.record_supplier_invoice(p_po uuid, p_number text, p_amount numeric, p_issued date, p_due date default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare po public.purchase_orders; i uuid;
begin select * into po from public.purchase_orders where id = p_po; perform app.require('supplier_invoices.write', po.branch_id);
  insert into public.supplier_invoices (supplier_id, purchase_order_id, branch_id, number, amount, currency, exchange_rate, issued_on, due_on, created_by) values (po.supplier_id, p_po, po.branch_id, trim(p_number), p_amount, po.currency, po.exchange_rate, p_issued, p_due, auth.uid()) returning id into i; return i; end $$;
create function public.pay_supplier_invoice(p_invoice uuid, p_amount numeric, p_reference text, p_paid_on date default current_date) returns void language plpgsql security definer set search_path = '' as $$
declare v public.supplier_invoices;
begin select * into v from public.supplier_invoices where id = p_invoice for update; perform app.require('supplier_invoices.write', v.branch_id);
  if p_amount <= 0 or p_amount > v.amount - v.amount_paid then raise exception 'Montant invalide'; end if;
  insert into public.supplier_payments (supplier_invoice_id, amount, reference, paid_on, created_by) values (p_invoice, p_amount, p_reference, coalesce(p_paid_on, current_date), auth.uid());
  update public.supplier_invoices set amount_paid = amount_paid + p_amount where id = p_invoice; end $$;

-- ───────── Assistance et paramètres ─────────
create function public.create_support_request(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare b uuid; c public.customers;
begin
  select * into c from public.customers where id = app.my_customer_id(); select coalesce(c.branch_id, (select web_branch_id from public.subsidiaries where is_active and web_branch_id is not null order by created_at limit 1)) into b;
  if length(coalesce(p ->> 'message', '')) not between 5 and 4000 or length(coalesce(p ->> 'subject', '')) not between 2 and 200 then raise exception 'Message invalide'; end if;
  insert into public.support_requests (customer_id, branch_id, name, email, phone, subject, message) values (c.id, b, coalesce(c.full_name, left(p ->> 'name', 200)), coalesce(c.email, left(p ->> 'email', 200)), coalesce(c.phone, left(p ->> 'phone', 40)), p ->> 'subject', p ->> 'message');
  perform app.notify_staff('customers.write', b, 'support_request', left(p ->> 'subject', 80), '/admin/support'); end $$;
create function public.answer_support(p_id uuid, p_reply text) returns void language plpgsql security definer set search_path = '' as $$
declare s public.support_requests;
begin select * into s from public.support_requests where id = p_id; perform app.require('customers.write', s.branch_id); if coalesce(trim(p_reply), '') = '' then raise exception 'Message invalide'; end if;
  update public.support_requests set reply = p_reply, status = 'answered', replied_by = auth.uid() where id = p_id; if s.customer_id is not null then perform app.notify_customer(s.customer_id, 'support_answered', s.subject, '/account/support'); end if; end $$;
create function public.set_sequence(p_branch uuid, p_type public.doc_type, p_prefix text, p_padding int) returns void language plpgsql security definer set search_path = '' as $$
begin perform app.require('settings.manage', p_branch);
  insert into public.document_sequences (branch_id, doc_type, year, prefix, padding) values (p_branch, p_type, extract(year from now() at time zone 'Africa/Casablanca'), upper(p_prefix), p_padding) on conflict (branch_id, doc_type, year) do update set prefix = excluded.prefix, padding = excluded.padding; end $$;
create function public.set_role_permission(p_role text, p_permission text, p_on boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.user_roles ur join public.users u on u.id = ur.user_id and u.is_active where ur.user_id = auth.uid() and ur.role_code = 'super_admin') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  if p_role in ('super_admin','customer') then raise exception 'Ce rôle est protégé'; end if;
  if p_on then insert into public.role_permissions values (p_role, p_permission) on conflict do nothing; else delete from public.role_permissions where role_code = p_role and permission = p_permission; end if; end $$;

revoke all on all functions in schema public from public, anon, authenticated;
revoke all on all functions in schema app from public, anon;
