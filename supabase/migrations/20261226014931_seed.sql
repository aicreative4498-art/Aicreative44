-- Données de structure uniquement. Aucun client, produit, prix ou chiffre fictif.
insert into public.permissions values ('orders.read','Voir les commandes et bons'),('orders.write','Créer et traiter les commandes'),('deliveries.write','Préparer, sortir et livrer'),('customers.read','Voir les clients'),('customers.write','Gérer les clients'),
  ('pricing.manage','Remises, classes et conditions commerciales'),('products.write','Gérer le catalogue'),('costs.read','Voir les prix d''achat et la valeur du stock'),('suppliers.read','Voir les fournisseurs'),('suppliers.write','Gérer les fournisseurs'),
  ('purchases.read','Voir les achats'),('purchases.write','Commander aux fournisseurs'),('supplier_invoices.write','Factures et règlements fournisseurs'),('inventory.read','Voir le stock'),('inventory.write','Réceptions, transferts, ajustements, inventaires'),
  ('invoices.read','Voir les factures'),('invoices.write','Émettre factures et avoirs'),('payments.read','Voir les paiements'),('payments.write','Saisir un paiement'),('payments.verify','Vérifier un paiement'),('reports.read','Tableau de bord et rapports'),
  ('branches.manage','Filiales, succursales et dépôts'),('users.manage','Utilisateurs et rôles'),('settings.manage','Paramètres'),('audit.read','Journal d''audit');
insert into public.roles values ('super_admin','Super administrateur','group',1),('group_manager','Directeur du groupe','group',2),('branch_manager','Responsable de succursale','branch',3),('sales_manager','Responsable commercial','branch',4),
  ('sales_employee','Commercial','branch',5),('warehouse_manager','Responsable de dépôt','branch',6),('accountant','Comptable','branch',7),('customer','Client','self',8);
insert into public.role_permissions select 'super_admin', code from public.permissions;
insert into public.role_permissions select 'group_manager', code from public.permissions where code not in ('users.manage','settings.manage');
insert into public.role_permissions select 'branch_manager', code from public.permissions where code not in ('users.manage','settings.manage','branches.manage','audit.read');
insert into public.role_permissions select 'sales_manager', unnest(array['orders.read','orders.write','customers.read','customers.write','pricing.manage','inventory.read','invoices.read','invoices.write','payments.read','payments.write','reports.read']);
insert into public.role_permissions select 'sales_employee', unnest(array['orders.read','orders.write','customers.read','customers.write','inventory.read','invoices.read','payments.read','payments.write']);
insert into public.role_permissions select 'warehouse_manager', unnest(array['orders.read','deliveries.write','inventory.read','inventory.write','suppliers.read','purchases.read']);
insert into public.role_permissions select 'accountant', unnest(array['orders.read','customers.read','invoices.read','invoices.write','payments.read','payments.write','payments.verify','suppliers.read','purchases.read','supplier_invoices.write','costs.read','reports.read']);

insert into public.vat_rates values (20, 'Taux normal', true), (10, 'Taux réduit', false), (0, 'Exonéré', false);
insert into public.payment_methods (code, name_fr, name_ar, name_en, is_online, pay_after_delivery, is_active, sort) values
  ('card', 'Carte bancaire', 'بطاقة بنكية', 'Bank card', true, false, false, 1), ('transfer', 'Virement bancaire', 'تحويل بنكي', 'Bank transfer', false, false, true, 2),
  ('cod', 'Paiement à la livraison', 'الدفع عند التسليم', 'Cash on delivery', false, true, true, 3), ('office', 'Paiement en magasin', 'الدفع في المتجر', 'Pay in store', false, false, true, 4), ('cheque', 'Chèque', 'شيك', 'Cheque', false, false, true, 5);
insert into public.settings values ('min_advance_pct', '100', 'Part du total à encaisser avant préparation (hors paiement à la livraison et clients à échéance), en %'), ('delivery_vat', '20', 'TVA appliquée aux frais de livraison, en %');
do $$ declare g uuid; s uuid; b uuid; begin
  insert into public.groups (name, logo_path) values ('GROUPE SIOURI', '/logo.png') returning id into g;
  insert into public.subsidiaries (group_id, code, name) values (g, 'SC', 'SIOURI CERAM') returning id into s;
  insert into public.branches (subsidiary_id, code, name) values (s, 'SC1', 'SIOURI CERAM — Siège') returning id into b;
  update public.subsidiaries set web_branch_id = b where id = s;
  insert into public.warehouses (branch_id, code, name) values (b, 'SC1-D1', 'Dépôt 1'), (b, 'SC1-D2', 'Dépôt 2'); end $$;
insert into public.categories (slug, name_fr, name_ar, name_en, sort) values ('carrelage-ceramique', 'Carrelage et céramique', 'الزليج والسيراميك', 'Tiles and ceramics', 1), ('materiaux-construction', 'Matériaux de construction', 'مواد البناء', 'Building materials', 2),
  ('accessoires', 'Accessoires', 'الإكسسوارات', 'Accessories', 3), ('electromenager', 'Électroménager', 'الأجهزة المنزلية', 'Household appliances', 4);
