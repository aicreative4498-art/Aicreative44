set check_function_bodies = off;
-- ───────── Commandes ─────────
create function app.log_status(o uuid, s public.order_status, n text default null) returns void language sql security definer set search_path = '' as $$
  update public.orders set status = s where id = o; insert into public.order_status_history (order_id, status, note, user_id) values (o, s, n, auth.uid()) $$;
create function app.recalc_order(o uuid) returns void language sql security definer set search_path = '' as $$
  update public.orders x set subtotal = i.ht, vat_total = i.vat + round(x.delivery_fee * app.setting('delivery_vat', 20) / 100, 2), total = i.ht + i.vat + x.delivery_fee + round(x.delivery_fee * app.setting('delivery_vat', 20) / 100, 2)
  from (select sum(line_ht) ht, sum(line_vat) vat from public.order_items where order_id = o) i where x.id = o $$;
create function app.build_order(p_customer uuid, p_branch uuid, p_source text, p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare c public.customers; o uuid; num text; r record; k int := 0; pr numeric; bill jsonb; ship jsonb; mode text := coalesce(p ->> 'delivery_mode', 'delivery'); f record; term int; av numeric; su uuid;
begin
  select * into c from public.customers where id = p_customer and is_active and deleted_at is null; if c.id is null then raise exception 'Client introuvable'; end if;
  if not exists (select 1 from public.payment_methods where code = p ->> 'payment_method' and is_active) then raise exception 'Mode de paiement indisponible'; end if;
  select to_jsonb(a) - 'customer_id' - 'is_default' into bill from public.customer_addresses a where a.id = (p ->> 'billing_address_id')::uuid and a.customer_id = c.id;
  if bill is null then raise exception 'Adresse de facturation manquante'; end if;
  if mode = 'delivery' then select to_jsonb(a) - 'customer_id' - 'is_default' into ship from public.customer_addresses a where a.id = (p ->> 'delivery_address_id')::uuid and a.customer_id = c.id;
    if ship is null then raise exception 'Adresse de livraison manquante'; end if; end if;
  select coalesce(c.payment_term_days, cl.payment_term_days, 0) into term from (select 1) z left join public.customer_classes cl on cl.id = c.class_id;
  select subsidiary_id into su from public.branches where id = p_branch and is_active;
  num := app.next_number(p_branch, 'order');
  insert into public.orders (number, branch_id, customer_id, source, payment_method, delivery_mode, billing_address, delivery_address, payment_term_days, notes, client_key, created_by)
  values (num, p_branch, c.id, p_source, p ->> 'payment_method', mode, bill, ship, term, nullif(trim(p ->> 'notes'), ''), p ->> 'client_key', auth.uid()) returning id into o;
  for r in select (e ->> 'variant_id')::uuid vid, sum((e ->> 'quantity')::numeric) qty, max(coalesce(nullif(e ->> 'discount_pct', '')::numeric, 0)) disc from jsonb_array_elements(p -> 'items') with ordinality i(e, n) group by 1 order by min(n) loop
    declare v record; begin
      select pv.*, pr2.name_fr, pr2.unit, pr2.vat_rate, pr2.subsidiary_id into v from public.product_variants pv join public.products pr2 on pr2.id = pv.product_id
        where pv.id = r.vid and pv.is_active and pr2.deleted_at is null and (pr2.is_active or p_source = 'staff');
      if v.id is null or v.subsidiary_id <> su then raise exception 'Produit indisponible'; end if;
      if r.qty is null or r.qty <= 0 or (v.unit in ('piece','box','carton','bag','pallet') and r.qty <> trunc(r.qty)) then raise exception 'Quantité invalide' using detail = v.sku; end if;
      if p_source = 'web' then av := app.web_available(v.id); if av < r.qty then raise exception 'Stock insuffisant' using detail = v.sku; end if; end if;
      if r.disc <> 0 then perform app.require('pricing.manage', p_branch); if r.disc not between 0 and 100 then raise exception 'Remise invalide'; end if; end if;
      pr := round(app.unit_price(v.id, c.id) * (1 - r.disc / 100), 4); k := k + 1;
      insert into public.order_items (order_id, position, variant_id, sku, name, unit, quantity, list_price, unit_price, vat_rate, line_ht, line_vat)
      values (o, k, v.id, v.sku, concat_ws(' — ', v.name_fr, v.name), v.unit, r.qty, v.selling_price, pr, v.vat_rate, round(pr * r.qty, 2), round(round(pr * r.qty, 2) * v.vat_rate / 100, 2)); end; end loop;
  if k = 0 then raise exception 'La commande est vide'; end if;
  if mode = 'delivery' then select * into f from app.delivery_fee(ship ->> 'city', (select sum(line_ht + line_vat) from public.order_items where order_id = o));
    update public.orders set delivery_fee = f.fee, delivery_fee_pending = f.pending where id = o; end if;
  perform app.recalc_order(o); perform app.log_status(o, 'pending');
  perform app.notify_staff('orders.write', p_branch, 'new_order', num, '/admin/orders/' || o); return o; end $$;

-- Commande en ligne. Une commande par filiale, pour que chaque pièce porte la bonne société émettrice.
create function public.place_order(p jsonb) returns uuid[] language plpgsql security definer set search_path = '' as $$
declare c uuid := app.my_customer_id(); ids uuid[]; r record;
begin
  if c is null then raise exception 'Connectez-vous pour commander' using errcode = '42501'; end if;
  if coalesce(p ->> 'client_key', '') = '' then raise exception 'Requête invalide'; end if;
  perform pg_advisory_xact_lock(hashtext(c::text || (p ->> 'client_key')));
  select array_agg(id) into ids from public.orders where customer_id = c and client_key = p ->> 'client_key'; if ids is not null then return ids; end if;
  if exists (select 1 from jsonb_array_elements(p -> 'items') e left join public.product_variants v on v.id = (e ->> 'variant_id')::uuid where v.id is null) then raise exception 'Produit indisponible'; end if;
  for r in select su.web_branch_id b, jsonb_agg(e - 'discount_pct' order by n) items from jsonb_array_elements(p -> 'items') with ordinality i(e, n) join public.product_variants v on v.id = (e ->> 'variant_id')::uuid
    join public.products pr on pr.id = v.product_id join public.subsidiaries su on su.id = pr.subsidiary_id group by 1 loop
    ids := ids || app.build_order(c, r.b, 'web', p || jsonb_build_object('items', r.items)); end loop;
  if ids is null then raise exception 'La commande est vide'; end if; return ids; end $$;
create function public.create_staff_order(p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare b uuid := (p ->> 'branch_id')::uuid; cb uuid;
begin
  perform app.require('orders.write', b); select branch_id into cb from public.customers where id = (p ->> 'customer_id')::uuid; perform app.require('customers.read', cb);
  return app.build_order((p ->> 'customer_id')::uuid, b, 'staff', p - 'client_key'); end $$;

create function app.reserve(o uuid, partial boolean) returns boolean language plpgsql security definer set search_path = '' as $$
declare i record; s record; need numeric; take numeric; b uuid; full_ok boolean := true; any_ok boolean := false;
begin
  select branch_id into b from public.orders where id = o;
  for i in select * from public.order_items where order_id = o order by variant_id loop
    need := i.quantity - i.exited_qty - coalesce((select sum(open_qty) from public.stock_reservations where order_item_id = i.id), 0);
    for s in select st.warehouse_id, st.available from public.stock st join public.warehouses w on w.id = st.warehouse_id and w.branch_id = b and w.is_active
      where st.variant_id = i.variant_id order by st.warehouse_id for update of st loop
      exit when need <= 0; take := least(need, s.available); continue when take <= 0;
      update public.stock set reserved = reserved + take, updated_at = now() where variant_id = i.variant_id and warehouse_id = s.warehouse_id;
      insert into public.stock_reservations (order_item_id, warehouse_id, quantity) values (i.id, s.warehouse_id, take);
      perform app.check_low_stock(i.variant_id, s.warehouse_id, take); need := need - take; any_ok := true; end loop;
    if need > 0 then full_ok := false; if not partial then raise exception 'Stock insuffisant' using detail = i.sku; end if; end if; end loop;
  if not any_ok then raise exception 'Aucun stock disponible à réserver'; end if; return full_ok; end $$;
create function app.release(o uuid) returns void language plpgsql security definer set search_path = '' as $$
declare r record;
begin for r in select sr.id, sr.warehouse_id, sr.open_qty, oi.variant_id from public.stock_reservations sr join public.order_items oi on oi.id = sr.order_item_id where oi.order_id = o and sr.open_qty > 0 order by oi.variant_id, sr.warehouse_id loop
  update public.stock set reserved = reserved - r.open_qty, updated_at = now() where variant_id = r.variant_id and warehouse_id = r.warehouse_id;
  update public.stock_reservations set released = released + r.open_qty where id = r.id; end loop; end $$;
create function public.set_delivery_fee(p_order uuid, p_fee numeric) returns void language plpgsql security definer set search_path = '' as $$
declare o public.orders;
begin select * into o from public.orders where id = p_order for update; perform app.require('orders.write', o.branch_id);
  if o.status <> 'pending' then raise exception 'La commande est déjà confirmée'; end if;
  update public.orders set delivery_fee = p_fee, delivery_fee_pending = false where id = p_order; perform app.recalc_order(p_order); end $$;
create function public.confirm_order(p_order uuid) returns void language plpgsql security definer set search_path = '' as $$
declare o public.orders; lim numeric;
begin
  select * into o from public.orders where id = p_order for update; perform app.require('orders.write', o.branch_id);
  if o.status <> 'pending' then raise exception 'La commande est déjà confirmée'; end if;
  if o.delivery_fee_pending then raise exception 'Fixez d''abord les frais de livraison'; end if;
  select credit_limit into lim from public.customers where id = o.customer_id;
  if lim is not null and o.payment_term_days > 0 and app.customer_exposure(o.customer_id) + o.total > lim then raise exception 'Plafond de crédit du client dépassé'; end if;
  update public.orders set confirmed_at = now() where id = p_order; perform app.log_status(p_order, 'confirmed');
  perform app.notify_customer(o.customer_id, 'order_confirmed', o.number, '/account/orders/' || o.id); end $$;
create function public.reserve_order(p_order uuid, p_partial boolean default false) returns boolean language plpgsql security definer set search_path = '' as $$
declare o public.orders; f boolean;
begin
  select * into o from public.orders where id = p_order for update; perform app.require('orders.write', o.branch_id);
  if o.status not in ('confirmed','stock_reserved','awaiting_payment','payment_verified','preparing','partially_delivered') then raise exception 'Statut incompatible' using detail = o.status::text; end if;
  f := app.reserve(p_order, p_partial);
  if o.status = 'confirmed' then perform app.log_status(p_order, 'stock_reserved', case when not f then 'Réservation partielle' end);
    if app.payment_ok(p_order) and o.total > 0 and (select amount_paid from public.orders where id = p_order) >= o.total then perform app.log_status(p_order, 'payment_verified'); end if; end if;
  return f; end $$;
create function app.payment_ok(o uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select m.pay_after_delivery or x.payment_term_days > 0 or x.amount_paid >= round(x.total * app.setting('min_advance_pct', 100) / 100, 2) from public.orders x join public.payment_methods m on m.code = x.payment_method where x.id = o $$;
create function public.set_order_status(p_order uuid, p_status public.order_status, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare o public.orders;
begin
  select * into o from public.orders where id = p_order for update;
  perform app.require(case when p_status in ('preparing','ready') then 'deliveries.write' else 'orders.write' end, o.branch_id);
  if p_status = 'awaiting_payment' and o.status = 'stock_reserved' then null;
  elsif p_status = 'preparing' and o.status in ('stock_reserved','awaiting_payment','payment_verified') then
    if not app.payment_ok(p_order) then raise exception 'Paiement non vérifié : la préparation est bloquée'; end if;
    perform app.notify_customer(o.customer_id, 'order_preparing', o.number, '/account/orders/' || o.id);
  elsif p_status = 'ready' and o.status = 'preparing' then null;
  elsif p_status = 'completed' and o.status = 'delivered' then
    if exists (select 1 from public.order_items where order_id = p_order and invoiced_qty < quantity) then raise exception 'La commande n''est pas entièrement facturée'; end if;
    if exists (select 1 from public.invoices where order_id = p_order and kind = 'invoice' and total - amount_credited - amount_paid > 0) then raise exception 'La facture n''est pas soldée'; end if;
  else raise exception 'Changement de statut impossible' using detail = o.status || ' → ' || p_status; end if;
  perform app.log_status(p_order, p_status, p_note); end $$;
create function public.cancel_order(p_order uuid, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
declare o public.orders; mine boolean;
begin
  select * into o from public.orders where id = p_order for update; mine := o.customer_id = app.my_customer_id();
  if o.id is null then raise exception 'Commande introuvable'; end if;
  if not (coalesce(mine, false) and o.status = 'pending') then perform app.require('orders.write', o.branch_id); end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'Le motif est obligatoire'; end if;
  if o.status not in ('pending','confirmed','stock_reserved','awaiting_payment','payment_verified','preparing','ready') then raise exception 'Cette commande ne peut plus être annulée'; end if;
  if exists (select 1 from public.invoices where order_id = p_order and kind = 'invoice' and amount_credited < total) then raise exception 'Émettez d''abord un avoir sur la facture'; end if;
  perform app.release(p_order); update public.orders set cancel_reason = p_reason where id = p_order; perform app.log_status(p_order, 'cancelled', p_reason);
  perform app.notify_customer(o.customer_id, 'order_cancelled', o.number, '/account/orders/' || o.id);
  if o.amount_paid > 0 then perform app.notify_staff('payments.verify', o.branch_id, 'refund_due', o.number, '/admin/orders/' || o.id); end if; end $$;

-- ───────── Sortie, livraison, retour ─────────
-- Un bon de sortie et un bon de livraison par dépôt. p_lines : [{order_item_id, quantity}] ou null pour tout ce qui est réservé.
create function public.exit_goods(p_order uuid, p_lines jsonb default null) returns uuid[] language plpgsql security definer set search_path = '' as $$
declare o public.orders; w record; r record; e uuid; en text; out_ids uuid[]; q numeric; rest jsonb := '{}'; l record;
begin
  select * into o from public.orders where id = p_order for update; perform app.require('deliveries.write', o.branch_id);
  if o.status not in ('ready','partially_delivered') then raise exception 'La commande n''est pas prête pour expédition'; end if;
  if p_lines is not null then select jsonb_object_agg(x ->> 'order_item_id', (x ->> 'quantity')::numeric) into rest from jsonb_array_elements(p_lines) x where nullif(x ->> 'quantity', '')::numeric > 0;
    if rest is null then raise exception 'Aucune quantité à sortir'; end if; end if;
  for w in select distinct sr.warehouse_id from public.stock_reservations sr join public.order_items oi on oi.id = sr.order_item_id where oi.order_id = p_order and sr.open_qty > 0 order by 1 loop
    e := null;
    for r in select sr.id, sr.open_qty, oi.id item, oi.variant_id from public.stock_reservations sr join public.order_items oi on oi.id = sr.order_item_id
      where oi.order_id = p_order and sr.warehouse_id = w.warehouse_id and sr.open_qty > 0 order by oi.variant_id, sr.created_at loop
      q := case when p_lines is null then r.open_qty else least(r.open_qty, coalesce((rest ->> r.item::text)::numeric, 0)) end; continue when q <= 0;
      if p_lines is not null then rest := jsonb_set(rest, array[r.item::text], to_jsonb((rest ->> r.item::text)::numeric - q)); end if;
      if e is null then en := app.next_number(o.branch_id, 'exit_note');
        insert into public.goods_exit_notes (number, order_id, branch_id, warehouse_id, created_by) values (en, p_order, o.branch_id, w.warehouse_id, auth.uid()) returning id into e;
        insert into public.delivery_notes (number, order_id, branch_id, exit_note_id, created_by) values (app.next_number(o.branch_id, 'delivery_note'), p_order, o.branch_id, e, auth.uid()); out_ids := out_ids || e; end if;
      update public.stock_reservations set consumed = consumed + q where id = r.id;
      update public.stock set reserved = reserved - q where variant_id = r.variant_id and warehouse_id = w.warehouse_id;
      perform app.move_stock(r.variant_id, q, 'sale', w.warehouse_id, null, 'goods_exit_note', e, en);
      update public.order_items set exited_qty = exited_qty + q where id = r.item;
      insert into public.dispatch_items (exit_note_id, order_item_id, quantity) values (e, r.item, q); end loop; end loop;
  if out_ids is null then raise exception 'Aucune quantité réservée à sortir'; end if;
  if p_lines is not null then for l in select value::numeric v from jsonb_each_text(rest) loop if l.v > 0 then raise exception 'Quantité supérieure au stock réservé'; end if; end loop; end if;
  perform app.log_status(p_order, 'goods_exited'); perform app.notify_customer(o.customer_id, 'goods_shipped', o.number, '/account/orders/' || o.id); return out_ids; end $$;
-- p_lines : [{dispatch_item_id, quantity}] ; null = tout a été livré. La marchandise refusée revient au dépôt d'origine.
create function public.confirm_delivery(p_note uuid, p_received_by text, p_lines jsonb default null) returns void language plpgsql security definer set search_path = '' as $$
declare d public.delivery_notes; g public.goods_exit_notes; o public.orders; r record; q numeric; tot numeric := 0; sent numeric := 0;
begin
  select * into d from public.delivery_notes where id = p_note for update; perform app.require('deliveries.write', d.branch_id);
  if d.status <> 'in_transit' then raise exception 'Ce bon de livraison est déjà clôturé'; end if;
  if coalesce(trim(p_received_by), '') = '' then raise exception 'Indiquez qui a reçu la marchandise'; end if;
  select * into o from public.orders where id = d.order_id for update; select * into g from public.goods_exit_notes where id = d.exit_note_id;
  for r in select di.*, oi.variant_id from public.dispatch_items di join public.order_items oi on oi.id = di.order_item_id where di.exit_note_id = g.id order by oi.variant_id loop
    q := coalesce((select nullif(x ->> 'quantity', '')::numeric from jsonb_array_elements(coalesce(p_lines, '[]')) x where x ->> 'dispatch_item_id' = r.id::text), r.quantity);
    if q < 0 or q > r.quantity then raise exception 'Quantité invalide'; end if;
    update public.dispatch_items set delivered_qty = q where id = r.id;
    update public.order_items set delivered_qty = delivered_qty + q, exited_qty = exited_qty - (r.quantity - q) where id = r.order_item_id;
    if q < r.quantity then perform app.move_stock(r.variant_id, r.quantity - q, 'return', null, g.warehouse_id, 'delivery_note', d.id, d.number, 'Non livré'); end if;
    tot := tot + q; sent := sent + r.quantity; end loop;
  update public.delivery_notes set status = case when tot = 0 then 'refused' when tot < sent then 'partially_delivered' else 'delivered' end, received_by = p_received_by, delivered_at = now() where id = p_note;
  if exists (select 1 from public.delivery_notes where order_id = o.id and status = 'in_transit') then return; end if;
  if exists (select 1 from public.order_items where order_id = o.id and delivered_qty < quantity) then perform app.log_status(o.id, 'partially_delivered');
  else perform app.log_status(o.id, 'delivered'); perform app.notify_customer(o.customer_id, 'order_delivered', o.number, '/account/orders/' || o.id); end if; end $$;
create function public.create_return(p_order uuid, p_warehouse uuid, p_reason text, p_lines jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare o public.orders; r record; i uuid; n text; k int := 0;
begin
  select * into o from public.orders where id = p_order for update; perform app.require('inventory.write', o.branch_id);
  if o.status not in ('partially_delivered','delivered','completed') then raise exception 'Seule une commande livrée peut être retournée'; end if;
  if (select branch_id from public.warehouses where id = p_warehouse) is distinct from o.branch_id then raise exception 'Dépôt de destination invalide'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'Le motif est obligatoire'; end if;
  n := app.next_number(o.branch_id, 'return');
  insert into public.returns (number, order_id, branch_id, warehouse_id, reason, created_by) values (n, p_order, o.branch_id, p_warehouse, p_reason, auth.uid()) returning id into i;
  for r in select oi.*, (x ->> 'quantity')::numeric q, coalesce((x ->> 'is_damaged')::boolean, false) dmg from jsonb_array_elements(p_lines) x join public.order_items oi on oi.id = (x ->> 'order_item_id')::uuid and oi.order_id = p_order
    where nullif(x ->> 'quantity', '')::numeric > 0 order by oi.variant_id loop
    if r.returned_qty + r.q > r.delivered_qty then raise exception 'Retour supérieur à la quantité livrée' using detail = r.sku; end if;
    insert into public.return_items (return_id, order_item_id, quantity, is_damaged) values (i, r.id, r.q, r.dmg);
    update public.order_items set returned_qty = returned_qty + r.q where id = r.id;
    perform app.move_stock(r.variant_id, r.q, 'return', null, p_warehouse, 'return', i, n, p_reason);
    if r.dmg then perform app.move_stock(r.variant_id, r.q, 'damage', p_warehouse, null, 'return', i, n, 'Retour endommagé'); end if; k := k + 1; end loop;
  if k = 0 then raise exception 'Aucune quantité à retourner'; end if;
  if not exists (select 1 from public.order_items where order_id = p_order and returned_qty < quantity) then perform app.log_status(p_order, 'returned'); end if;
  perform app.notify_staff('invoices.write', o.branch_id, 'return_received', n, '/admin/orders/' || p_order); return i; end $$;

revoke all on all functions in schema public from public, anon, authenticated;
revoke all on all functions in schema app from public, anon;
