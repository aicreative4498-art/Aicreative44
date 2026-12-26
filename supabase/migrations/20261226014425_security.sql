-- Droits d'accès : tout est refusé par défaut, puis ouvert table par table.
create function app.branches_with(p text) returns setof uuid language sql stable security definer set search_path = '' as $$
  select distinct b.id from public.user_roles ur
  join public.role_permissions rp on rp.role_code = ur.role_code and rp.permission = p
  join public.users u on u.id = ur.user_id and u.is_active
  join public.branches b on (ur.branch_id is null and ur.subsidiary_id is null) or ur.branch_id = b.id or (ur.branch_id is null and ur.subsidiary_id = b.subsidiary_id)
  where ur.user_id = auth.uid() $$;
create function app.has_perm(p text, b uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.branches_with(p) x where x = b) $$;
create function app.has_any(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code = ur.role_code and rp.permission = p
    join public.users u on u.id = ur.user_id and u.is_active where ur.user_id = auth.uid()) $$;
-- Vrai seulement pour une affectation au niveau du groupe (sans succursale ni filiale).
create function app.has_group(p text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code = ur.role_code and rp.permission = p
    join public.users u on u.id = ur.user_id and u.is_active where ur.user_id = auth.uid() and ur.branch_id is null and ur.subsidiary_id is null) $$;
create function app.subsidiaries_with(p text) returns setof uuid language sql stable security definer set search_path = '' as $$
  select distinct b.subsidiary_id from public.branches b where b.id in (select app.branches_with(p)) $$;
create function app.is_staff() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.user_roles ur join public.roles r on r.code = ur.role_code and r.scope <> 'self'
    join public.users u on u.id = ur.user_id and u.is_active where ur.user_id = auth.uid()) $$;
create function app.my_customer_id() returns uuid language sql stable security definer set search_path = '' as $$
  select c.id from public.customers c join public.users u on u.id = c.user_id where c.user_id = auth.uid() and c.is_active and u.is_active and c.deleted_at is null $$;
create function app.user_name(u uuid) returns text language sql stable security definer set search_path = '' as $$
  select full_name from public.users where id = u and app.is_staff() $$;
create function app.require(p text, b uuid) returns void language plpgsql stable security definer set search_path = '' as $$
begin if not app.has_perm(p, b) then raise exception 'Action non autorisée' using errcode = '42501', detail = p; end if; end $$;

-- ───────── Intégrité ─────────
create function app.touch() returns trigger language plpgsql set search_path = '' as $$ begin new.updated_at := now(); return new; end $$;
create function app.immutable_row() returns trigger language plpgsql set search_path = '' as $$
begin raise exception 'Enregistrement non modifiable' using detail = tg_table_name; end $$;
create function app.protect_invoice() returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then raise exception 'Une pièce émise ne peut pas être supprimée'; end if;
  if (to_jsonb(new) - 'amount_paid' - 'amount_credited') is distinct from (to_jsonb(old) - 'amount_paid' - 'amount_credited') then
    raise exception 'Une pièce émise ne peut pas être modifiée' using detail = old.number; end if;
  return new; end $$;
create function app.audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end; n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
begin
  if tg_op = 'UPDATE' and (o - 'updated_at') = (n - 'updated_at') then return null; end if;
  insert into public.audit_logs (user_id, table_name, row_id, action, old_data, new_data)
  values (auth.uid(), tg_table_name, coalesce(n, o) ->> 'id', lower(tg_op), o, n);
  return null; end $$;
create function app.latin(t text) returns boolean language sql immutable set search_path = '' as $$
  select t is null or t !~ '[^\n\r\t -~ -ÿœŒŸŠŽšžƒ–—‘’“”„•…€™]' $$;
-- Les pièces officielles sont éditées en caractères latins : on contrôle à la saisie, pas à l'impression.
alter table public.customers add constraint customers_latin check (app.latin(full_name) and app.latin(company_name));
alter table public.customer_addresses add constraint addresses_latin check (app.latin(recipient) and app.latin(line1) and app.latin(district) and app.latin(city));
alter table public.products add constraint products_latin check (app.latin(name_fr));

do $$ declare t text; begin
  for t in select table_name from information_schema.columns where table_schema = 'public' and column_name = 'updated_at'
    and table_name <> 'stock' loop
    execute format('create trigger touch before update on public.%I for each row execute function app.touch()', t); end loop;
  foreach t in array array['groups','subsidiaries','branches','warehouses','users','user_roles','role_permissions','customers','customer_prices','suppliers','products',
    'product_variants','product_costs','orders','invoices','payments','payment_allocations','purchase_orders','goods_receipts','goods_exit_notes','delivery_notes',
    'returns','stock_counts','supplier_invoices','supplier_payments','document_sequences','settings','vat_rates','customer_classes','payment_methods'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function app.audit()', t); end loop;
  foreach t in array array['stock_movements','audit_logs','order_status_history','invoice_items'] loop
    execute format('create trigger no_change before update or delete on public.%I for each row execute function app.immutable_row()', t);
    execute format('create trigger no_truncate before truncate on public.%I execute function app.immutable_row()', t); end loop;
end $$;
create trigger protect before update or delete on public.invoices for each row execute function app.protect_invoice();

-- ───────── Texte de recherche des produits ─────────
create function app.refresh_search(pid uuid) returns void language sql security definer set search_path = '' as $$
  update public.products p set search_text = lower(concat_ws(' ', p.name_fr, p.name_ar, p.name_en, p.supplier_ref,
    (select b.name from public.brands b where b.id = p.brand_id), (select concat_ws(' ', c.name_fr, c.name_ar, c.name_en) from public.categories c where c.id = p.category_id),
    (select string_agg(concat_ws(' ', v.sku, v.barcode, v.name), ' ') from public.product_variants v where v.product_id = p.id))) where p.id = pid $$;
create function app.search_trigger() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'products' then perform app.refresh_search(new.id);
  else perform app.refresh_search(coalesce(new.product_id, old.product_id)); end if; return null; end $$;
create trigger search_ins after insert on public.products for each row execute function app.search_trigger();
create trigger search_upd after update of name_fr, name_ar, name_en, supplier_ref, brand_id, category_id on public.products for each row execute function app.search_trigger();
create trigger search_var after insert or delete or update of sku, barcode, name on public.product_variants for each row execute function app.search_trigger();

-- ───────── RLS ─────────
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t); end loop;
end $$;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges revoke execute on functions from public;
revoke all on all functions in schema app from public;
grant usage on schema app to authenticated, service_role;
grant execute on function app.branches_with(text), app.has_perm(text, uuid), app.has_any(text), app.has_group(text), app.subsidiaries_with(text), app.is_staff(), app.my_customer_id(), app.latin(text), app.user_name(uuid) to authenticated;

-- Référentiels visibles par tous
do $$ declare t text; begin
  foreach t in array array['groups','subsidiaries','branches','categories','brands','vat_rates','payment_methods','delivery_zones'] loop
    execute format('grant select on public.%I to anon, authenticated', t);
    execute format('create policy read_all on public.%I for select using (true)', t); end loop;
end $$;
-- Les coordonnées bancaires ne sont pas publiques : elles figurent sur les factures.
revoke select on public.subsidiaries from anon, authenticated;
grant select (id, group_id, code, name, legal_name, ice, if_number, rc, patente, cnss, capital, address, city, phone, email, web_branch_id, is_active) on public.subsidiaries to anon, authenticated;

-- Référentiels gérés au niveau du groupe
do $$ declare r record; begin
  for r in select * from (values ('categories','products.write'),('brands','products.write'),('vat_rates','settings.manage'),('payment_methods','settings.manage'),
    ('delivery_zones','settings.manage'),('customer_classes','pricing.manage'),('groups','settings.manage'),('settings','settings.manage'),
    ('subsidiaries','branches.manage'),('branches','branches.manage'),('warehouses','branches.manage')) v(t, p) loop
    execute format('grant insert, update on public.%I to authenticated', r.t);
    execute format('create policy ins on public.%I for insert to authenticated with check ((select app.has_group(%L)))', r.t, r.p);
    execute format('create policy upd on public.%I for update to authenticated using ((select app.has_group(%L))) with check ((select app.has_group(%L)))', r.t, r.p, r.p); end loop;
end $$;
grant select on public.settings, public.customer_classes, public.roles, public.permissions, public.role_permissions to authenticated;
create policy read on public.settings for select to authenticated using ((select app.is_staff()));
create policy read on public.customer_classes for select to authenticated using ((select app.is_staff()));
create policy read on public.roles for select to authenticated using ((select app.is_staff()));
create policy read on public.permissions for select to authenticated using ((select app.is_staff()));
create policy read on public.role_permissions for select to authenticated using ((select app.is_staff()));
grant select on public.warehouses to authenticated;
create policy read on public.warehouses for select to authenticated using ((select app.is_staff()));

grant select on public.users, public.user_roles to authenticated;
create policy read on public.users for select to authenticated using (id = (select auth.uid()) or (select app.has_any('users.manage')));
create policy read on public.user_roles for select to authenticated using (user_id = (select auth.uid()) or (select app.has_any('users.manage')));

-- Clients
grant select, insert, update on public.customers, public.customer_addresses to authenticated;
-- Un client lit sa fiche via my_profile() : les notes internes ne lui sont jamais exposées.
create policy staff_read on public.customers for select to authenticated using (branch_id in (select app.branches_with('customers.read')));
create policy staff_ins on public.customers for insert to authenticated with check (branch_id in (select app.branches_with('customers.write')) and user_id is null);
create policy staff_upd on public.customers for update to authenticated using (branch_id in (select app.branches_with('customers.write'))) with check (branch_id in (select app.branches_with('customers.write')));
create policy own on public.customer_addresses for all to authenticated using (customer_id = (select app.my_customer_id())) with check (customer_id = (select app.my_customer_id()));
grant delete on public.customer_addresses to authenticated;
create policy staff on public.customer_addresses for all to authenticated using (exists (select 1 from public.customers c where c.id = customer_id and c.branch_id in (select app.branches_with('customers.write'))))
  with check (exists (select 1 from public.customers c where c.id = customer_id and c.branch_id in (select app.branches_with('customers.write'))));
create policy staff_read on public.customer_addresses for select to authenticated using (exists (select 1 from public.customers c where c.id = customer_id and c.branch_id in (select app.branches_with('customers.read'))));
-- Conditions commerciales : droit distinct de la simple modification de la fiche client.
create function app.guard_customer() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return new; end if;
  if tg_op = 'UPDATE' and (new.user_id is distinct from old.user_id) and coalesce(current_setting('app.linking', true), '') <> '1' then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  if (tg_op = 'INSERT' and (new.discount_pct > 0 or new.class_id is not null or new.payment_term_days is not null or new.credit_limit is not null))
    or (tg_op = 'UPDATE' and (new.discount_pct, new.class_id, new.payment_term_days, new.credit_limit) is distinct from (old.discount_pct, old.class_id, old.payment_term_days, old.credit_limit)) then
    perform app.require('pricing.manage', new.branch_id); end if;
  return new; end $$;
create trigger guard before insert or update on public.customers for each row execute function app.guard_customer();
grant select, insert, update, delete on public.customer_prices to authenticated;
create policy own on public.customer_prices for select to authenticated using (customer_id = (select app.my_customer_id()));
create policy staff_read on public.customer_prices for select to authenticated using (exists (select 1 from public.customers c where c.id = customer_id and c.branch_id in (select app.branches_with('customers.read'))));
create policy staff on public.customer_prices for all to authenticated using (exists (select 1 from public.customers c where c.id = customer_id and c.branch_id in (select app.branches_with('pricing.manage'))))
  with check (exists (select 1 from public.customers c where c.id = customer_id and c.branch_id in (select app.branches_with('pricing.manage'))));

-- Produits : lecture directe réservée au personnel, le public passe par la vue catalog.
grant select, insert, update on public.products, public.product_variants to authenticated;
grant select, insert, update, delete on public.product_images to authenticated;
create policy read on public.products for select to authenticated using ((select app.is_staff()));
create policy ins on public.products for insert to authenticated with check (subsidiary_id in (select app.subsidiaries_with('products.write')));
create policy upd on public.products for update to authenticated using (subsidiary_id in (select app.subsidiaries_with('products.write'))) with check (subsidiary_id in (select app.subsidiaries_with('products.write')));
do $$ declare t text; begin foreach t in array array['product_variants','product_images'] loop
  execute format('create policy read on public.%I for select to authenticated using ((select app.is_staff()))', t);
  execute format('create policy w on public.%I for all to authenticated using (exists (select 1 from public.products p where p.id = product_id and p.subsidiary_id in (select app.subsidiaries_with(''products.write'')))) with check (exists (select 1 from public.products p where p.id = product_id and p.subsidiary_id in (select app.subsidiaries_with(''products.write''))))', t); end loop; end $$;
grant select, insert, update on public.product_costs to authenticated;
create policy read on public.product_costs for select to authenticated using ((select app.has_any('costs.read')));
create policy ins on public.product_costs for insert to authenticated with check ((select app.has_any('costs.read')) and (select app.has_any('products.write')) and avg_cost = 0);
create policy upd on public.product_costs for update to authenticated using ((select app.has_any('costs.read')) and (select app.has_any('products.write')));
revoke update on public.product_costs from authenticated; grant update (purchase_price) on public.product_costs to authenticated;

-- Fournisseurs
grant select, insert, update on public.suppliers to authenticated;
create policy read on public.suppliers for select to authenticated using ((select app.has_any('suppliers.read')));
create policy ins on public.suppliers for insert to authenticated with check ((select app.has_any('suppliers.write')));
create policy upd on public.suppliers for update to authenticated using ((select app.has_any('suppliers.write'))) with check ((select app.has_any('suppliers.write')));
grant select, insert, delete on public.attachments to authenticated;
create policy read on public.attachments for select to authenticated using ((select app.has_any('suppliers.read')));
create policy ins on public.attachments for insert to authenticated with check ((select app.has_any('suppliers.write')) and created_by = (select auth.uid()));
create policy del on public.attachments for delete to authenticated using ((select app.has_any('suppliers.write')));

-- Tables à succursale : lecture par le personnel habilité. Aucune écriture directe : tout passe par les fonctions.
do $$ declare r record; begin
  for r in select * from (values ('orders','orders.read'),('goods_exit_notes','orders.read'),('delivery_notes','orders.read'),('returns','orders.read'),('invoices','invoices.read'),
    ('payments','payments.read'),('purchase_orders','purchases.read'),('goods_receipts','purchases.read'),('supplier_invoices','purchases.read'),('stock_counts','inventory.read'),
    ('support_requests','customers.read'),('document_sequences','settings.manage')) v(t, p) loop
    execute format('grant select on public.%I to authenticated', r.t);
    execute format('create policy staff_read on public.%I for select to authenticated using (branch_id in (select app.branches_with(%L)))', r.t, r.p); end loop;
end $$;
do $$ declare t text; begin foreach t in array array['orders','invoices','payments','support_requests'] loop
  execute format('create policy own on public.%I for select to authenticated using (customer_id = (select app.my_customer_id()))', t); end loop;
  foreach t in array array['goods_exit_notes','delivery_notes','returns'] loop
  execute format('create policy own on public.%I for select to authenticated using (exists (select 1 from public.orders o where o.id = order_id and o.customer_id = (select app.my_customer_id())))', t); end loop; end $$;
-- Tables de lignes : visibles si le parent l'est (la RLS du parent s'applique dans la sous-requête).
do $$ declare r record; begin
  for r in select * from (values ('order_items','orders','order_id'),('order_status_history','orders','order_id'),('stock_reservations','order_items','order_item_id'),
    ('dispatch_items','goods_exit_notes','exit_note_id'),('return_items','returns','return_id'),('invoice_items','invoices','invoice_id'),('payment_allocations','payments','payment_id'),
    ('purchase_order_items','purchase_orders','purchase_order_id'),('goods_receipt_items','goods_receipts','goods_receipt_id'),('supplier_payments','supplier_invoices','supplier_invoice_id'),
    ('stock_count_items','stock_counts','stock_count_id')) v(t, parent, fk) loop
    execute format('grant select on public.%I to authenticated', r.t);
    execute format('create policy via_parent on public.%I for select to authenticated using (exists (select 1 from public.%I p where p.id = %I))', r.t, r.parent, r.fk); end loop;
end $$;
grant select on public.stock, public.stock_movements to authenticated;
create policy read on public.stock for select to authenticated using (exists (select 1 from public.warehouses w where w.id = warehouse_id and w.branch_id in (select app.branches_with('inventory.read'))));
create policy read on public.stock_movements for select to authenticated using (exists (select 1 from public.warehouses w where w.id in (from_warehouse_id, to_warehouse_id) and w.branch_id in (select app.branches_with('inventory.read'))));
grant select on public.notifications to authenticated;
create policy own on public.notifications for select to authenticated using (user_id = (select auth.uid()));
grant select on public.audit_logs, public.notification_outbox to authenticated;
create policy read on public.audit_logs for select to authenticated using ((select app.has_group('audit.read')));
create policy read on public.notification_outbox for select to authenticated using ((select app.has_group('settings.manage')));

-- Fichiers : images publiques, pièces fournisseurs privées.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('products', 'products', true, 5242880, array['image/jpeg','image/png','image/webp']),
  ('attachments', 'attachments', false, 10485760, array['application/pdf','image/jpeg','image/png']) on conflict (id) do nothing;
create policy "siouri images write" on storage.objects for insert to authenticated with check (bucket_id = 'products' and app.has_any('products.write'));
create policy "siouri images read" on storage.objects for select to authenticated using (bucket_id = 'products' and app.has_any('products.write'));
create policy "siouri images delete" on storage.objects for delete to authenticated using (bucket_id = 'products' and app.has_any('products.write'));
create policy "siouri attachments read" on storage.objects for select to authenticated using (bucket_id = 'attachments' and app.has_any('suppliers.read'));
create policy "siouri attachments write" on storage.objects for insert to authenticated with check (bucket_id = 'attachments' and app.has_any('suppliers.write'));
