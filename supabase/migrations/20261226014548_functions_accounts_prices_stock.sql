-- Règles métier. Chaque fonction publique vérifie elle-même les droits et s'exécute dans une seule transaction.
set check_function_bodies = off; -- les fonctions se référencent entre elles

-- ───────── Outils ─────────
create function app.setting(k text, d numeric) returns numeric language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}')::numeric from public.settings where key = k), d) $$;
create function app.next_number(b uuid, t public.doc_type) returns text language plpgsql security definer set search_path = '' as $$
declare y int := extract(year from now() at time zone 'Africa/Casablanca'); s public.document_sequences; n bigint; bc text;
begin
  select code into strict bc from public.branches where id = b;
  insert into public.document_sequences (branch_id, doc_type, year, prefix, padding)
  select b, t, y, coalesce((select prefix from public.document_sequences where branch_id = b and doc_type = t order by year desc limit 1),
      case t when 'order' then 'BC' when 'proforma' then 'PF' when 'invoice' then 'FA' when 'credit_note' then 'AV' when 'delivery_note' then 'BL' when 'exit_note' then 'BS'
        when 'receipt' then 'RC' when 'return' then 'BR' when 'purchase_order' then 'CF' when 'goods_receipt' then 'RF' when 'transfer' then 'TR' when 'stocktake' then 'INV' end),
    coalesce((select padding from public.document_sequences where branch_id = b and doc_type = t order by year desc limit 1), 5)
  on conflict do nothing;
  -- Le verrou de ligne tient jusqu'à la fin de la transaction : pas de doublon, pas de trou en cas d'échec.
  update public.document_sequences set next_value = next_value + 1 where branch_id = b and doc_type = t and year = y returning * into s;
  n := s.next_value - 1;
  return s.prefix || '-' || bc || '-' || y || '-' || lpad(n::text, greatest(s.padding, length(n::text)), '0');
end $$;
create function app.notify_user(u uuid, k text, r text, l text) returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, kind, ref, link) select u, k, r, l where u is not null $$;
create function app.notify_customer(c uuid, k text, r text, l text) returns void language plpgsql security definer set search_path = '' as $$
declare x record;
begin
  select cu.user_id, cu.email, cu.phone, coalesce(u.locale, 'fr') locale into x from public.customers cu left join public.users u on u.id = cu.user_id where cu.id = c;
  perform app.notify_user(x.user_id, k, r, l);
  if x.email is not null then insert into public.notification_outbox (channel, recipient, kind, ref, locale) values ('email', x.email, k, r, x.locale); end if;
  if x.phone is not null and k in ('order_confirmed','goods_shipped') then insert into public.notification_outbox (channel, recipient, kind, ref, locale) values ('sms', x.phone, k, r, x.locale); end if;
end $$;
create function app.notify_staff(p text, b uuid, k text, r text, l text) returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, kind, ref, link)
  select distinct ur.user_id, k, r, l from public.user_roles ur join public.role_permissions rp on rp.role_code = ur.role_code and rp.permission = p
  join public.users u on u.id = ur.user_id and u.is_active join public.branches br on br.id = b
  where (ur.branch_id is null and ur.subsidiary_id is null) or ur.branch_id = b or (ur.branch_id is null and ur.subsidiary_id = br.subsidiary_id) $$;
create function public.hit_rate_limit(k text, max_hits int, window_seconds int) returns boolean language plpgsql security definer set search_path = '' as $$
declare h int;
begin
  insert into app.rate_limits as r values (k, 1, now()) on conflict (key) do update set
    hits = case when r.window_start < now() - make_interval(secs => window_seconds) then 1 else r.hits + 1 end,
    window_start = case when r.window_start < now() - make_interval(secs => window_seconds) then now() else r.window_start end returning hits into h;
  if random() < 0.01 then delete from app.rate_limits where window_start < now() - interval '1 day'; end if;
  return h <= max_hits; end $$;

-- ───────── Comptes ─────────
create function app.new_auth_user() returns trigger language plpgsql security definer set search_path = '' as $$
declare m jsonb := coalesce(new.raw_user_meta_data, '{}'); b uuid; k public.customer_kind; n text; c uuid;
begin
  n := coalesce(nullif(trim(m ->> 'full_name'), ''), split_part(new.email, '@', 1));
  insert into public.users (id, full_name, email, phone, locale) values (new.id, n, new.email, m ->> 'phone', case when m ->> 'locale' in ('ar','en') then m ->> 'locale' else 'fr' end);
  -- Aucun rôle interne ne vient des métadonnées, que l'utilisateur contrôle.
  if m ->> 'account' = 'staff' then return new; end if;
  select s.web_branch_id into b from public.subsidiaries s where s.is_active and s.web_branch_id is not null order by s.created_at limit 1;
  k := case when m ->> 'kind' = 'professional' and nullif(trim(m ->> 'company_name'), '') is not null then 'professional' else 'individual' end;
  insert into public.customers (user_id, branch_id, kind, full_name, company_name, ice, if_number, rc, phone, email, contact_person)
  values (new.id, b, k, n, case when k = 'professional' then trim(m ->> 'company_name') end, nullif(m ->> 'ice', ''), nullif(m ->> 'if_number', ''), nullif(m ->> 'rc', ''), nullif(m ->> 'phone', ''), new.email,
    case when k = 'professional' then n end) returning id into c;
  insert into public.user_roles (user_id, role_code) values (new.id, 'customer');
  perform app.notify_customer(c, 'account_created', n, '/account');
  return new; end $$;
create trigger siouri_new_user after insert on auth.users for each row execute function app.new_auth_user();
create function app.sync_auth_email() returns trigger language plpgsql security definer set search_path = '' as $$
begin update public.users set email = new.email where id = new.id; update public.customers set email = new.email where user_id = new.id; return new; end $$;
create trigger siouri_email after update of email on auth.users for each row when (old.email is distinct from new.email) execute function app.sync_auth_email();

create function public.whoami() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', u.id, 'full_name', u.full_name, 'email', u.email, 'locale', u.locale, 'is_staff', app.is_staff(), 'customer_id', app.my_customer_id(),
    'roles', (select coalesce(jsonb_agg(distinct ur.role_code), '[]') from public.user_roles ur where ur.user_id = u.id),
    'permissions', (select coalesce(jsonb_agg(distinct rp.permission), '[]') from public.user_roles ur join public.role_permissions rp using (role_code) where ur.user_id = u.id),
    'group_permissions', (select coalesce(jsonb_agg(distinct rp.permission), '[]') from public.user_roles ur join public.role_permissions rp using (role_code) where ur.user_id = u.id and ur.branch_id is null and ur.subsidiary_id is null),
    'unread', (select count(*) from public.notifications n where n.user_id = u.id and n.read_at is null))
  from public.users u where u.id = auth.uid() and u.is_active $$;
create function public.my_profile() returns jsonb language sql stable security definer set search_path = '' as $$
  select to_jsonb(c) - 'notes' - 'credit_limit' - 'user_id' || jsonb_build_object('class_name', cl.name, 'class_discount', coalesce(cl.discount_pct, 0), 'term_days', coalesce(c.payment_term_days, cl.payment_term_days, 0),
    'balance', app.customer_balance(c.id), 'orders', (select count(*) from public.orders o where o.customer_id = c.id),
    'open_orders', (select count(*) from public.orders o where o.customer_id = c.id and o.status not in ('completed','cancelled','returned','delivered')))
  from public.customers c left join public.customer_classes cl on cl.id = c.class_id where c.id = app.my_customer_id() $$;
create function public.update_my_profile(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare c uuid := app.my_customer_id();
begin
  if c is null then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  update public.customers set full_name = trim(p ->> 'full_name'), phone = nullif(p ->> 'phone', ''), contact_person = nullif(p ->> 'contact_person', ''), tax_info = nullif(p ->> 'tax_info', ''),
    kind = case when nullif(trim(p ->> 'company_name'), '') is null then 'individual' else 'professional' end::public.customer_kind, company_name = nullif(trim(p ->> 'company_name'), ''),
    ice = nullif(p ->> 'ice', ''), if_number = nullif(p ->> 'if_number', ''), rc = nullif(p ->> 'rc', '') where id = c;
  update public.users set full_name = trim(p ->> 'full_name'), phone = nullif(p ->> 'phone', '') where id = auth.uid(); end $$;
create function public.set_my_locale(l text) returns void language sql security definer set search_path = '' as $$ update public.users set locale = l where id = auth.uid() $$;
create function public.mark_notifications_read() returns void language sql security definer set search_path = '' as $$ update public.notifications set read_at = now() where user_id = auth.uid() and read_at is null $$;

create function public.assign_role(p_email text, p_role text, p_branch uuid default null, p_subsidiary uuid default null) returns void language plpgsql security definer set search_path = '' as $$
declare u uuid; s text;
begin
  if not app.has_group('users.manage') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  if p_role = 'super_admin' and not exists (select 1 from public.user_roles where user_id = auth.uid() and role_code = 'super_admin') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  select id into u from public.users where lower(email) = lower(trim(p_email)); if u is null then raise exception 'Aucun compte avec cet e-mail'; end if;
  select scope into s from public.roles where code = p_role;
  if s is null or s = 'self' then raise exception 'Rôle inconnu'; end if;
  if s = 'group' and (p_branch is not null or p_subsidiary is not null) then raise exception 'Ce rôle s''applique à tout le groupe'; end if;
  if s = 'branch' and p_branch is null and p_subsidiary is null then raise exception 'Choisissez une succursale pour ce rôle'; end if;
  insert into public.user_roles (user_id, role_code, branch_id, subsidiary_id, created_by) values (u, p_role, p_branch, p_subsidiary, auth.uid()) on conflict do nothing; end $$;
create function public.revoke_role(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
declare r public.user_roles;
begin
  if not app.has_group('users.manage') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('siouri.roles'));
  select * into r from public.user_roles where id = p_id; if r.id is null then return; end if;
  if r.role_code = 'super_admin' then
    if not exists (select 1 from public.user_roles where user_id = auth.uid() and role_code = 'super_admin') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
    if (select count(*) from public.user_roles x join public.users u on u.id = x.user_id and u.is_active where x.role_code = 'super_admin') <= 1 then raise exception 'Le dernier super administrateur ne peut pas être retiré'; end if; end if;
  delete from public.user_roles where id = p_id; end $$;
create function public.set_user_active(p_user uuid, p_active boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not app.has_group('users.manage') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  if p_user = auth.uid() then raise exception 'Vous ne pouvez pas désactiver votre propre compte'; end if;
  if exists (select 1 from public.user_roles where user_id = p_user and role_code = 'super_admin') and not exists (select 1 from public.user_roles where user_id = auth.uid() and role_code = 'super_admin') then raise exception 'Action non autorisée' using errcode = '42501'; end if;
  update public.users set is_active = p_active where id = p_user; end $$;
-- Rattache un compte en ligne à une fiche client existante (client du magasin qui s'inscrit ensuite sur le site).
create function public.link_customer_account(p_customer uuid, p_email text) returns void language plpgsql security definer set search_path = '' as $$
declare c public.customers; w public.customers;
begin
  select * into c from public.customers where id = p_customer for update; perform app.require('customers.write', c.branch_id);
  if c.user_id is not null then raise exception 'Cette fiche a déjà un compte en ligne'; end if;
  select * into w from public.customers where user_id = (select id from public.users where lower(email) = lower(trim(p_email))) for update;
  if w.id is null then raise exception 'Aucun compte client avec cet e-mail'; end if;
  perform app.require('customers.write', w.branch_id);
  if exists (select 1 from public.orders where customer_id = w.id) then raise exception 'Ce compte a déjà des commandes : fusion impossible'; end if;
  perform set_config('app.linking', '1', true);
  update public.customers set user_id = null, is_active = false, deleted_at = now() where id = w.id;
  update public.customer_addresses set customer_id = c.id, is_default = false where customer_id = w.id;
  update public.customers set user_id = w.user_id, email = w.email where id = c.id;
  perform set_config('app.linking', '', true); end $$;
create function public.bootstrap_super_admin(p_email text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.user_roles where role_code = 'super_admin') then raise exception 'Un super administrateur existe déjà'; end if;
  insert into public.user_roles (user_id, role_code) select id, 'super_admin' from public.users where lower(email) = lower(p_email);
  if not found then raise exception 'Aucun compte avec cet e-mail'; end if; end $$;

-- ───────── Prix ─────────
create function app.unit_price(v uuid, c uuid) returns numeric language sql stable security definer set search_path = '' as $$
  select coalesce((select cp.price from public.customer_prices cp where cp.customer_id = c and cp.variant_id = v),
    least(case when pv.promo_price is not null and coalesce(pv.promo_from, '-infinity') <= now() and coalesce(pv.promo_to, 'infinity') > now() then pv.promo_price else pv.selling_price end,
      round(pv.selling_price * (1 - greatest(coalesce(cu.discount_pct, 0), coalesce(cl.discount_pct, 0)) / 100), 4)))
  from public.product_variants pv left join public.customers cu on cu.id = c left join public.customer_classes cl on cl.id = cu.class_id where pv.id = v $$;
create function app.ttc(ht numeric, vat numeric) returns numeric language sql immutable set search_path = '' as $$ select round(ht * (1 + vat / 100), 2) $$;
create function app.web_available(v uuid) returns numeric language sql stable security definer set search_path = '' as $$
  select coalesce(sum(s.available), 0) from public.product_variants pv join public.products p on p.id = pv.product_id join public.subsidiaries su on su.id = p.subsidiary_id
  join public.warehouses w on w.branch_id = su.web_branch_id and w.is_active join public.stock s on s.warehouse_id = w.id and s.variant_id = pv.id where pv.id = v $$;

create view public.catalog as
  select p.id, p.slug, p.name_fr, p.name_ar, p.name_en, p.description_fr, p.description_ar, p.description_en, p.specs, p.unit, p.vat_rate, p.is_featured, p.created_at, p.search_text,
    p.weight_kg, p.length_cm, p.width_cm, p.height_cm, p.subsidiary_id, su.name subsidiary_name, c.slug category_slug, pc.slug parent_slug, c.name_fr category_fr, c.name_ar category_ar, c.name_en category_en,
    b.name brand_name, b.slug brand_slug, x.price_ttc, x.old_price_ttc, x.old_price_ttc is not null is_promo, x.variants, x.sku, x.variant_id, x.available, x.available > 0 in_stock,
    (select i.path from public.product_images i where i.product_id = p.id order by i.sort, i.created_at limit 1) image_path
  from public.products p join public.subsidiaries su on su.id = p.subsidiary_id and su.is_active
  left join public.categories c on c.id = p.category_id left join public.categories pc on pc.id = c.parent_id left join public.brands b on b.id = p.brand_id
  -- Calcul direct (sans fonction par ligne) : environ 7 fois plus rapide sur un grand catalogue. Même règle que app.unit_price sans client.
  join lateral (select (array_agg(z.ttc order by z.ttc))[1] price_ttc, (array_agg(case when z.full_ttc > z.ttc then z.full_ttc end order by z.ttc))[1] old_price_ttc, count(*)::int variants,
      (array_agg(z.sku order by z.ttc))[1] sku, (array_agg(z.id order by z.ttc))[1] variant_id, sum(z.av) available
    from (select v.id, v.sku, round(v.selling_price * (1 + p.vat_rate / 100), 2) full_ttc,
        round(case when v.promo_price is not null and coalesce(v.promo_from, '-infinity') <= now() and coalesce(v.promo_to, 'infinity') > now() then v.promo_price else v.selling_price end * (1 + p.vat_rate / 100), 2) ttc,
        coalesce((select sum(s.available) from public.stock s join public.warehouses w on w.id = s.warehouse_id and w.is_active and w.branch_id = su.web_branch_id where s.variant_id = v.id), 0) av
      from public.product_variants v where v.product_id = p.id and v.is_active) z) x on x.variants > 0
  where p.is_active and p.deleted_at is null;
grant select on public.catalog to anon, authenticated;
create view public.catalog_images as select i.id, i.product_id, i.path, i.alt, i.sort from public.product_images i join public.products p on p.id = i.product_id where p.is_active and p.deleted_at is null;
revoke all on public.catalog, public.catalog_images from anon, authenticated; grant select on public.catalog, public.catalog_images to anon, authenticated;
create function public.product_offers(p_product uuid) returns table (id uuid, sku text, barcode text, name text, attributes jsonb, unit_ht numeric, unit_ttc numeric, list_ttc numeric, available numeric)
language sql stable security definer set search_path = '' as $$
  select v.id, v.sku, v.barcode, v.name, v.attributes, app.unit_price(v.id, app.my_customer_id()), app.ttc(app.unit_price(v.id, app.my_customer_id()), p.vat_rate), app.ttc(v.selling_price, p.vat_rate), app.web_available(v.id)
  from public.product_variants v join public.products p on p.id = v.product_id where v.product_id = p_product and v.is_active and p.is_active and p.deleted_at is null order by v.selling_price, v.sku $$;

create function app.delivery_fee(p_city text, p_total numeric, out fee numeric, out pending boolean) language plpgsql stable security definer set search_path = '' as $$
declare z public.delivery_zones;
begin
  select * into z from public.delivery_zones where is_active and lower(city) = lower(trim(p_city));
  pending := z.id is null; fee := case when z.id is null or (z.free_from is not null and p_total >= z.free_from) then 0 else z.fee end; end $$;
-- Panier recalculé par le serveur : aucun prix ne vient du navigateur.
create function public.quote_cart(p_items jsonb, p_city text default null) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := app.my_customer_id(); l jsonb; ht numeric; vat numeric; f record; fv numeric := app.setting('delivery_vat', 20);
begin
  if jsonb_array_length(p_items) > 100 then raise exception 'Panier trop volumineux'; end if;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.name, q.sku), '[]'), coalesce(sum(q.line_ht), 0), coalesce(sum(round(q.line_ht * q.vat_rate / 100, 2)), 0) into l, ht, vat from (
    select v.id variant_id, v.sku, p.slug, concat_ws(' — ', p.name_fr, v.name) name, p.name_ar, p.name_en, p.unit, p.vat_rate, i.qty quantity, app.unit_price(v.id, c) unit_ht,
      app.ttc(app.unit_price(v.id, c), p.vat_rate) unit_ttc, round(app.unit_price(v.id, c) * i.qty, 2) line_ht, app.web_available(v.id) available, su.name subsidiary,
      (select im.path from public.product_images im where im.product_id = p.id order by im.sort limit 1) image_path
    from (select (e ->> 'variant_id')::uuid vid, sum((e ->> 'quantity')::numeric) qty from jsonb_array_elements(p_items) e group by 1) i
    join public.product_variants v on v.id = i.vid and v.is_active join public.products p on p.id = v.product_id and p.is_active and p.deleted_at is null join public.subsidiaries su on su.id = p.subsidiary_id
    where i.qty > 0) q;
  select * into f from app.delivery_fee(p_city, ht + vat);
  if p_city is null then f.fee := 0; end if;
  return jsonb_build_object('lines', l, 'subtotal', ht, 'delivery_fee', f.fee, 'delivery_pending', f.pending, 'vat', vat + round(f.fee * fv / 100, 2), 'total', ht + vat + f.fee + round(f.fee * fv / 100, 2)); end $$;

-- ───────── Mouvements de stock : l'unique porte d'entrée ─────────
create function app.move_stock(v uuid, q numeric, t public.movement_type, src uuid, dst uuid, rt text, rid uuid, rn text, n text default null, cost numeric default null) returns void
language plpgsql security definer set search_path = '' as $$
declare before numeric; b uuid; m numeric; sk text;
begin
  if q <= 0 then raise exception 'Quantité invalide'; end if;
  if src is not null then
    select available into before from public.stock where variant_id = v and warehouse_id = src for update;
    if before is null or before < q then raise exception 'Stock insuffisant' using detail = (select sku from public.product_variants where id = v); end if;
    update public.stock set physical = physical - q, updated_at = now() where variant_id = v and warehouse_id = src; end if;
  if dst is not null then insert into public.stock as s (variant_id, warehouse_id, physical) values (v, dst, q)
    on conflict (variant_id, warehouse_id) do update set physical = s.physical + q, updated_at = now(); end if;
  insert into public.stock_movements (variant_id, quantity, type, from_warehouse_id, to_warehouse_id, ref_type, ref_id, ref_number, unit_cost, user_id, notes)
  values (v, q, t, src, dst, rt, rid, rn, coalesce(cost, (select avg_cost from public.product_costs where variant_id = v)), auth.uid(), n);
  if src is not null then perform app.check_low_stock(v, src, q); end if; end $$;
create function app.check_low_stock(v uuid, w uuid, q numeric) returns void language plpgsql security definer set search_path = '' as $$
declare b uuid; m numeric; sk text; a numeric;
begin
  select branch_id into b from public.warehouses where id = w; select min_stock, sku into m, sk from public.product_variants where id = v;
  select coalesce(sum(s.available), 0) into a from public.stock s join public.warehouses x on x.id = s.warehouse_id and x.branch_id = b where s.variant_id = v;
  if m > 0 and a <= m and a + q > m then perform app.notify_staff('inventory.read', b, 'low_stock', sk, '/admin/inventory?low=1'); end if; end $$;

create function public.adjust_stock(p_variant uuid, p_warehouse uuid, p_delta numeric, p_reason text, p_damage boolean default false) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform app.require('inventory.write', (select branch_id from public.warehouses where id = p_warehouse));
  if coalesce(trim(p_reason), '') = '' then raise exception 'Le motif est obligatoire'; end if;
  if p_delta = 0 or (p_damage and p_delta > 0) then raise exception 'Quantité invalide'; end if;
  perform app.move_stock(p_variant, abs(p_delta), case when p_damage then 'damage' else 'adjustment' end::public.movement_type, case when p_delta < 0 then p_warehouse end, case when p_delta > 0 then p_warehouse end, 'adjustment', null, null, p_reason); end $$;
create function public.transfer_stock(p_variant uuid, p_from uuid, p_to uuid, p_quantity numeric, p_note text default null) returns text language plpgsql security definer set search_path = '' as $$
declare b uuid; d uuid; n text;
begin
  select branch_id into b from public.warehouses where id = p_from; select branch_id into d from public.warehouses where id = p_to and is_active;
  perform app.require('inventory.write', b); if d is null or p_from = p_to then raise exception 'Dépôt de destination invalide'; end if;
  -- Verrouillage dans un ordre fixe pour éviter les interblocages entre transferts croisés.
  perform 1 from public.stock where variant_id = p_variant and warehouse_id in (p_from, p_to) order by warehouse_id for update;
  n := app.next_number(b, 'transfer'); perform app.move_stock(p_variant, p_quantity, 'transfer', p_from, p_to, 'transfer', null, n, p_note);
  if d <> b then perform app.notify_staff('inventory.write', d, 'transfer_in', n, '/admin/movements'); end if; return n; end $$;

create function public.open_stock_count(p_warehouse uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare b uuid; i uuid;
begin
  select branch_id into b from public.warehouses where id = p_warehouse; perform app.require('inventory.write', b);
  if exists (select 1 from public.stock_counts where warehouse_id = p_warehouse and status = 'open') then raise exception 'Un inventaire est déjà ouvert pour ce dépôt'; end if;
  insert into public.stock_counts (number, branch_id, warehouse_id, created_by) values (app.next_number(b, 'stocktake'), b, p_warehouse, auth.uid()) returning id into i;
  insert into public.stock_count_items (stock_count_id, variant_id) select i, variant_id from public.stock where warehouse_id = p_warehouse; return i; end $$;
create function public.save_stock_count(p_count uuid, p_lines jsonb, p_post boolean default false) returns void language plpgsql security definer set search_path = '' as $$
declare c public.stock_counts; r record; ph numeric; d numeric; k int := 0;
begin
  select * into c from public.stock_counts where id = p_count for update; perform app.require('inventory.write', c.branch_id);
  if c.status <> 'open' then raise exception 'Cet inventaire est clôturé'; end if;
  insert into public.stock_count_items (stock_count_id, variant_id, counted) select p_count, (e ->> 'variant_id')::uuid, nullif(e ->> 'counted', '')::numeric from jsonb_array_elements(p_lines) e
  on conflict (stock_count_id, variant_id) do update set counted = excluded.counted;
  if not p_post then return; end if;
  for r in select * from public.stock_count_items where stock_count_id = p_count and counted is not null order by variant_id loop
    select physical into ph from public.stock where variant_id = r.variant_id and warehouse_id = c.warehouse_id for update; d := r.counted - coalesce(ph, 0);
    update public.stock_count_items set difference = d where id = r.id;
    if d <> 0 then k := k + 1; perform app.move_stock(r.variant_id, abs(d), 'stocktake', case when d < 0 then c.warehouse_id end, case when d > 0 then c.warehouse_id end, 'stock_count', c.id, c.number); end if; end loop;
  update public.stock_counts set status = 'posted', posted_by = auth.uid(), posted_at = now() where id = p_count;
  if k > 0 then perform app.notify_staff('inventory.read', c.branch_id, 'stock_discrepancy', c.number, '/admin/counts/' || c.id); end if; end $$;
-- Contrôle : le stock physique doit être égal à la somme du journal.
create function public.stock_integrity() returns table (sku text, warehouse text, physical numeric, ledger numeric, reserved numeric, open_reservations numeric) language sql stable security definer set search_path = '' as $$
  select v.sku, w.name, s.physical, l.q, s.reserved, coalesce(r.q, 0) from public.stock s join public.product_variants v on v.id = s.variant_id join public.warehouses w on w.id = s.warehouse_id
  cross join lateral (select coalesce(sum(case when m.to_warehouse_id = w.id then m.quantity else -m.quantity end), 0) q from public.stock_movements m where m.variant_id = v.id and w.id in (m.from_warehouse_id, m.to_warehouse_id)) l
  left join lateral (select sum(x.open_qty) q from public.stock_reservations x join public.order_items oi on oi.id = x.order_item_id where oi.variant_id = v.id and x.warehouse_id = w.id) r on true
  where w.branch_id in (select app.branches_with('inventory.read')) and (s.physical <> l.q or s.reserved <> coalesce(r.q, 0)) $$;

revoke all on all functions in schema public from public, anon, authenticated;
revoke all on all functions in schema app from public, anon;
