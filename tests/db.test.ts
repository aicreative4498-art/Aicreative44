// Tests de la base : droits, isolation, stock, documents, paiements. PostgreSQL réel, aucune simulation du moteur.
import { test, expect, beforeAll, describe } from "bun:test";
import { as, rpc, sql, user, one } from "./lib";
const n = Number; const U: Record<string, string> = {}; const X: any = {};
const fail = async (p: Promise<any>, m: string | RegExp) => { let e: any; try { await p; } catch (x) { e = x; } expect(e?.message ?? "AUCUNE ERREUR").toMatch(m); };
const stock = async (v: string, w: string) => { const r = await one(`select physical, reserved, available from stock where variant_id=$1 and warehouse_id=$2`, [v, w]); return r ? [n(r.physical), n(r.reserved), n(r.available)] : [0, 0, 0]; };
const order = (u: string, items: any[], extra: any = {}) => rpc(u, "place_order", { p: { items, billing_address_id: X.addr[u], delivery_address_id: X.addr[u], delivery_mode: "delivery", payment_method: "transfer", client_key: crypto.randomUUID(), ...extra } }).then((r) => r[0] as string);
const st = async (o: string) => (await one(`select status from orders where id=$1`, [o])).status;
const toReady = async (o: string) => { await rpc(U.sales, "confirm_order", { p_order: o }); await rpc(U.sales, "reserve_order", { p_order: o }); };

beforeAll(async () => {
  U.admin = await user("admin@test.local", { account: "staff", full_name: "Admin" }); await sql`select bootstrap_super_admin('admin@test.local')`;
  X.b1 = (await one(`select id from branches where code='SC1'`)).id; X.sub = (await one(`select id from subsidiaries`)).id;
  X.b2 = (await as(U.admin, `insert into branches (subsidiary_id, code, name) values ($1,'SC2','Succursale 2') returning id`, [X.sub]))[0].id;
  X.w1 = (await one(`select id from warehouses where code='SC1-D1'`)).id; X.w2 = (await one(`select id from warehouses where code='SC1-D2'`)).id;
  X.w3 = (await as(U.admin, `insert into warehouses (branch_id, code, name) values ($1,'SC2-D1','Dépôt B2') returning id`, [X.b2]))[0].id;
  for (const [k, role, b] of [["group", "group_manager", null], ["branch", "branch_manager", X.b1], ["branch2", "branch_manager", X.b2], ["salesm", "sales_manager", X.b1], ["sales", "sales_employee", X.b1], ["sales2", "sales_employee", X.b2], ["wh", "warehouse_manager", X.b1], ["acc", "accountant", X.b1]] as any) {
    U[k] = await user(`${k}@test.local`, { account: "staff", full_name: k }); await rpc(U.admin, "assign_role", { p_email: `${k}@test.local`, p_role: role, p_branch: b }); }
  U.c1 = await user("c1@test.local", { full_name: "Client Un", phone: "+212600000001" });
  U.c2 = await user("c2@test.local", { full_name: "Client Deux", kind: "professional", company_name: "Société Deux", ice: "001234567000089", role: "super_admin" });
  X.addr = {}; X.cust = {};
  for (const k of ["c1", "c2"]) { X.cust[k] = (await one(`select id from customers where user_id=$1`, [U[k]])).id;
    X.addr[U[k]] = (await as(U[k], `insert into customer_addresses (customer_id, recipient, line1, city) values ($1,'Dest','1 rue Test','Casablanca') returning id`, [X.cust[k]]))[0].id; }
  await as(U.admin, `insert into delivery_zones (city, fee, free_from) values ('Casablanca', 50, 5000)`);
  const prod = async (sku: string, unit: string, price: number, min = 0) => { const p = (await as(U.admin, `insert into products (subsidiary_id, slug, name_fr, vat_rate, unit, is_active) values ($1,$2,$3,20,$4::unit_kind,true) returning id`, [X.sub, sku.toLowerCase(), "Produit " + sku, unit]))[0].id;
    return (await as(U.admin, `insert into product_variants (product_id, sku, selling_price, min_stock) values ($1,$2,$3,$4) returning id`, [p, sku, price, min]))[0].id; };
  X.a = await prod("A", "piece", 100, 5); X.m = await prod("M", "m2", 82.5); X.last = await prod("LAST", "piece", 10);
  const s = (await as(U.admin, `insert into suppliers (name, currency) values ('Fournisseur Test','EUR') returning id`))[0].id;
  X.po = await rpc(U.branch, "create_purchase_order", { p: { warehouse_id: X.w1, supplier_id: s, exchange_rate: 10, items: [{ variant_id: X.a, quantity: 100, unit_cost: 6 }, { variant_id: X.m, quantity: 50.5, unit_cost: 4 }, { variant_id: X.last, quantity: 5, unit_cost: 1 }] } });
});

describe("Droits et isolation", () => {
  test("les métadonnées d'inscription ne donnent aucun rôle", async () => { const w = await rpc(U.c2, "whoami"); expect(w.roles).toEqual(["customer"]); expect(w.is_staff).toBe(false); });
  test("la RLS est active sur toutes les tables publiques", async () => { expect(n((await one(`select count(*) c from pg_class where relnamespace='public'::regnamespace and relkind='r' and not relrowsecurity`)).c)).toBe(0); });
  test("un visiteur ne lit que le catalogue", async () => {
    expect((await as(null, `select sku, price_ttc from catalog where sku='A'`))[0].price_ttc).toBe("120.00");
    for (const t of ["customers", "orders", "invoices", "payments", "stock", "product_costs", "suppliers", "products", "users", "audit_logs", "stock_movements"]) await fail(as(null, `select * from ${t}`), "permission denied");
    await fail(as(null, `select bank_details from subsidiaries`), "permission denied"); });
  test("aucune écriture directe sur stock, factures, paiements, commandes", async () => {
    for (const u of [U.c1, U.wh, U.admin]) { await fail(as(u, `update stock set physical=999`), "permission denied"); await fail(as(u, `insert into payments (amount) values (1)`), "permission denied"); await fail(as(u, `update orders set total=0`), "permission denied"); await fail(as(u, `update invoices set total=0`), "permission denied"); } });
  test("les fonctions internes ne sont pas appelables", async () => {
    for (const f of ["bootstrap_super_admin", "gateway_result", "hit_rate_limit", "send_due_reminders"]) await fail(as(U.admin, `select public.${f}(${f === "bootstrap_super_admin" ? "'x'" : f === "gateway_result" ? "null,true,1,'','{}'" : f === "hit_rate_limit" ? "'x',1,1" : ""})`), "permission denied");
    await fail(as(U.admin, `select app.move_stock(null,1,'receipt',null,null,null,null,null)`), "permission denied"); });
  test("un client ne peut pas changer sa remise ni son rôle", async () => {
    await as(U.c1, `update customers set discount_pct=90`); expect(n((await one(`select discount_pct from customers where id=$1`, [X.cust.c1])).discount_pct)).toBe(0);
    await fail(rpc(U.c1, "assign_role", { p_email: "c1@test.local", p_role: "super_admin" }), "non autorisée"); });
  test("les remises exigent le droit commercial", async () => {
    await fail(as(U.sales, `update customers set discount_pct=50 where id=$1`, [X.cust.c1]), "non autorisée"); await as(U.salesm, `update customers set discount_pct=10 where id=$1`, [X.cust.c2]); expect(n((await one(`select discount_pct from customers where id=$1`, [X.cust.c2])).discount_pct)).toBe(10); });
  test("prix d'achat cachés aux commerciaux et au dépôt", async () => { await sql`insert into product_costs (variant_id, purchase_price) values (${X.a}, 60) on conflict do nothing`; for (const u of [U.sales, U.wh]) expect((await as(u, `select * from product_costs`)).length).toBe(0); expect((await as(U.acc, `select * from product_costs`)).length).toBe(1); });
  test("un directeur du groupe ne peut pas créer de super administrateur", async () => { await fail(rpc(U.group, "assign_role", { p_email: "sales@test.local", p_role: "super_admin" }), "non autorisée"); });
  test("le dernier super administrateur est protégé", async () => { const r = await one(`select id from user_roles where role_code='super_admin'`); await fail(rpc(U.admin, "revoke_role", { p_id: r.id }), "dernier super"); });
  test("nom non latin refusé à la saisie", async () => { await fail(rpc(U.c1, "update_my_profile", { p: { full_name: "محمد" } }), "customers_latin"); });
});

describe("Achats et stock", () => {
  test("réception partielle, coût moyen, journal", async () => {
    const it = await sql`select id, variant_id from purchase_order_items where purchase_order_id=${X.po}`; const q = (v: string, k: number) => ({ item_id: it.find((i: any) => i.variant_id === v).id, quantity: k });
    await fail(rpc(U.wh, "receive_goods", { p_po: X.po, p_lines: [q(X.a, 1)] }), "pas en attente"); await rpc(U.branch, "set_purchase_status", { p_po: X.po, p_status: "sent" });
    await fail(rpc(U.sales, "receive_goods", { p_po: X.po, p_lines: [q(X.a, 1)] }), "non autorisée"); await fail(rpc(U.wh, "receive_goods", { p_po: X.po, p_lines: [q(X.a, 101)] }), "supérieure");
    await rpc(U.wh, "receive_goods", { p_po: X.po, p_lines: [q(X.a, 60), q(X.m, 50.5), q(X.last, 1)] }); expect((await one(`select status from purchase_orders where id=$1`, [X.po])).status).toBe("partially_received");
    expect(await stock(X.a, X.w1)).toEqual([60, 0, 60]); expect(n((await one(`select avg_cost from product_costs where variant_id=$1`, [X.a])).avg_cost)).toBe(60); });
  test("transfert, ajustement et motif obligatoire", async () => {
    await rpc(U.wh, "transfer_stock", { p_variant: X.a, p_from: X.w1, p_to: X.w2, p_quantity: 20 }); expect(await stock(X.a, X.w1)).toEqual([40, 0, 40]); expect(await stock(X.a, X.w2)).toEqual([20, 0, 20]);
    await fail(rpc(U.wh, "adjust_stock", { p_variant: X.a, p_warehouse: X.w1, p_delta: -1, p_reason: " " }), "motif"); await fail(rpc(U.wh, "transfer_stock", { p_variant: X.a, p_from: X.w3, p_to: X.w1, p_quantity: 1 }), "non autorisée"); await fail(rpc(U.wh, "transfer_stock", { p_variant: X.a, p_from: X.w1, p_to: X.w2, p_quantity: 41 }), "insuffisant"); });
  test("le journal des mouvements est immuable, même pour le propriétaire", async () => { await fail(sql.unsafe(`update stock_movements set quantity=1`), "non modifiable"); await fail(sql.unsafe(`delete from stock_movements`), "non modifiable"); await fail(sql.unsafe(`truncate stock_movements`), "non modifiable"); });
  test("inventaire : l'écart est journalisé", async () => { const c = await rpc(U.wh, "open_stock_count", { p_warehouse: X.w2 }); await fail(rpc(U.wh, "open_stock_count", { p_warehouse: X.w2 }), "déjà ouvert"); await rpc(U.wh, "save_stock_count", { p_count: c, p_lines: [{ variant_id: X.a, counted: 18 }], p_post: true }); expect(await stock(X.a, X.w2)).toEqual([18, 0, 18]); });
});

describe("Commandes", () => {
  test("le serveur ignore les prix du navigateur et applique la remise client", async () => {
    const o = await order(U.c2, [{ variant_id: X.a, quantity: 2, unit_price: 1, discount_pct: 99 }]); const r = await one(`select * from orders where id=$1`, [o]);
    expect([n(r.subtotal), n(r.delivery_fee), n(r.vat_total), n(r.total)]).toEqual([180, 50, 46, 276]); X.o2 = o; });
  test("les lignes gardent l'ordre du panier", async () => { for (const l of [[X.a, X.m, X.last], [X.last, X.m, X.a]]) { const o = await order(U.c1, l.map((v) => ({ variant_id: v, quantity: 1 }))); expect((await sql`select variant_id v from order_items where order_id=${o} order by position`).map((r: any) => r.v)).toEqual(l); await rpc(U.c1, "cancel_order", { p_order: o, p_reason: "test" }); } });
  test("double envoi du formulaire = une seule commande", async () => { const key = crypto.randomUUID(); const p = [{ variant_id: X.a, quantity: 1 }]; const r = await Promise.all([1, 2, 3].map(() => order(U.c1, p, { client_key: key }))); expect(new Set(r).size).toBe(1); await rpc(U.c1, "cancel_order", { p_order: r[0], p_reason: "test" }); });
  test("refus : stock insuffisant, fraction de pièce, quantité négative, adresse d'autrui", async () => {
    await fail(order(U.c1, [{ variant_id: X.a, quantity: 1000 }]), "Stock insuffisant"); await fail(order(U.c1, [{ variant_id: X.a, quantity: 1.5 }]), "Quantité invalide"); await fail(order(U.c1, [{ variant_id: X.a, quantity: -1 }]), "Quantité invalide"); await fail(order(U.c1, [{ variant_id: X.a, quantity: 1 }], { billing_address_id: X.addr[U.c2] }), "facturation manquante"); });
  test("isolation : un client ne voit rien d'un autre", async () => { for (const t of ["orders", "order_items", "order_status_history", "v_orders", "customer_addresses"]) { const rows = await as(U.c1, `select * from ${t}`); expect(JSON.stringify(rows)).not.toContain(X.o2); } expect(await rpc(U.c1, "document", { p_type: "order", p_id: X.o2 })).toBeNull(); await fail(rpc(U.c1, "cancel_order", { p_order: X.o2, p_reason: "x" }), "non autorisée"); await fail(rpc(U.c1, "record_payment", { p_order: X.o2, p_method: "transfer", p_amount: 1 }), "non autorisée"); });
  test("isolation : la succursale 2 ne voit pas la succursale 1", async () => { for (const u of [U.branch2, U.sales2]) for (const t of ["orders", "customers", "v_orders", "stock", "v_movements"]) expect((await as(u, `select * from ${t}`)).length).toBe(0); await fail(rpc(U.sales2, "confirm_order", { p_order: X.o2 }), "non autorisée"); });
  test("dernière unité : deux réservations simultanées, une seule réussit", async () => {
    const [a, b] = [await order(U.c1, [{ variant_id: X.last, quantity: 1 }]), await order(U.c2, [{ variant_id: X.last, quantity: 1 }])]; await rpc(U.sales, "confirm_order", { p_order: a }); await rpc(U.sales, "confirm_order", { p_order: b });
    const r = await Promise.allSettled([rpc(U.sales, "reserve_order", { p_order: a }), rpc(U.salesm, "reserve_order", { p_order: b })]); expect(r.filter((x) => x.status === "fulfilled").length).toBe(1); expect(await stock(X.last, X.w1)).toEqual([1, 1, 0]);
    for (const o of [a, b]) await rpc(U.sales, "cancel_order", { p_order: o, p_reason: "test" }); expect(await stock(X.last, X.w1)).toEqual([1, 0, 1]); });
});

describe("Cycle complet", () => {
  test("préparation bloquée tant que le virement n'est pas vérifié", async () => {
    await toReady(X.o2); expect(await st(X.o2)).toBe("stock_reserved"); await fail(rpc(U.wh, "set_order_status", { p_order: X.o2, p_status: "preparing" }), "Paiement non vérifié");
    const p1 = await rpc(U.c2, "record_payment", { p_order: X.o2, p_method: "transfer", p_amount: 100, p_reference: "VIR1" }); expect((await one(`select status from payments where id=$1`, [p1])).status).toBe("pending"); expect(n((await one(`select amount_paid from orders where id=$1`, [X.o2])).amount_paid)).toBe(0);
    for (const u of [U.c2, U.sales, U.salesm, U.wh]) await fail(rpc(u, "verify_payment", { p_payment: p1, p_accept: true }), "non autorisée");
    await rpc(U.acc, "verify_payment", { p_payment: p1, p_accept: true }); await fail(rpc(U.acc, "verify_payment", { p_payment: p1, p_accept: true }), "déjà été traité"); expect(await st(X.o2)).toBe("stock_reserved");
    await fail(rpc(U.acc, "record_payment", { p_order: X.o2, p_method: "cheque", p_amount: 176.01 }), "dépasse"); const p2 = await rpc(U.acc, "record_payment", { p_order: X.o2, p_method: "cheque", p_amount: 176 }); await rpc(U.acc, "verify_payment", { p_payment: p2, p_accept: true }); expect(await st(X.o2)).toBe("payment_verified"); X.p2 = p2; });
  test("facture bloquée sans identité légale, puis acomptes imputés", async () => {
    await fail(rpc(U.acc, "create_invoice", { p_order: X.o2 }), "identité légale"); await as(U.admin, `update subsidiaries set legal_name='SIOURI CERAM TEST', ice='000000000000001', if_number='1', rc='1', address='Test'`);
    X.i2 = await rpc(U.acc, "create_invoice", { p_order: X.o2 }); const i = await one(`select * from invoices where id=$1`, [X.i2]); expect([n(i.total), n(i.amount_paid)]).toEqual([276, 276]); expect(i.number).toMatch(/^FA-SC1-20\d\d-00001$/); await fail(rpc(U.acc, "create_invoice", { p_order: X.o2 }), "Rien à facturer"); });
  test("facture émise non modifiable ni supprimable", async () => { await fail(sql.unsafe(`update invoices set total=1`), "ne peut pas être modifiée"); await fail(sql.unsafe(`delete from invoice_items`), "non modifiable"); });
  test("sortie, livraison, clôture", async () => {
    await rpc(U.wh, "set_order_status", { p_order: X.o2, p_status: "preparing" }); await fail(rpc(U.wh, "exit_goods", { p_order: X.o2 }), "pas prête"); await rpc(U.wh, "set_order_status", { p_order: X.o2, p_status: "ready" }); const before = (await one(`select sum(physical) s from stock where variant_id=$1`, [X.a])).s;
    const [e] = await rpc(U.wh, "exit_goods", { p_order: X.o2 }); expect(n(before) - n((await one(`select sum(physical) s from stock where variant_id=$1`, [X.a])).s)).toBe(2); await fail(rpc(U.sales, "cancel_order", { p_order: X.o2, p_reason: "x" }), "ne peut plus");
    const d = await one(`select id from delivery_notes where exit_note_id=$1`, [e]); await rpc(U.wh, "confirm_delivery", { p_note: d.id, p_received_by: "M. Test" }); expect(await st(X.o2)).toBe("delivered"); await rpc(U.sales, "set_order_status", { p_order: X.o2, p_status: "completed" }); });
  test("retour, avoir et remboursement remettent les soldes à zéro", async () => {
    const it = await one(`select id from order_items where order_id=$1`, [X.o2]); await fail(rpc(U.wh, "create_return", { p_order: X.o2, p_warehouse: X.w1, p_reason: "Casse", p_lines: [{ order_item_id: it.id, quantity: 3 }] }), "supérieur");
    const [ph] = await stock(X.a, X.w1); const r = await rpc(U.wh, "create_return", { p_order: X.o2, p_warehouse: X.w1, p_reason: "Casse", p_lines: [{ order_item_id: it.id, quantity: 1, is_damaged: true }] }); expect((await stock(X.a, X.w1))[0]).toBe(ph);
    const cn = await rpc(U.acc, "create_credit_note", { p_invoice: X.i2, p_return: r }); expect(n((await one(`select total from invoices where id=$1`, [cn])).total)).toBe(108); await fail(rpc(U.acc, "create_credit_note", { p_invoice: X.i2, p_return: r }), "déjà un avoir");
    await fail(rpc(U.acc, "request_refund", { p_payment: X.p2, p_amount: 177, p_reason: "x" }), "Montant invalide"); const rf = await rpc(U.acc, "request_refund", { p_payment: X.p2, p_amount: 108, p_reason: "Retour" }); await rpc(U.acc, "verify_payment", { p_payment: rf, p_accept: true });
    const i = await one(`select total - amount_credited - amount_paid b from invoices where id=$1`, [X.i2]); expect(n(i.b)).toBe(0); });
  test("livraison partielle en deux fois, marchandise refusée remise en stock", async () => {
    const o = await order(U.c1, [{ variant_id: X.m, quantity: 50.5 }], { payment_method: "cod", delivery_mode: "pickup" }); await toReady(o); await rpc(U.wh, "set_order_status", { p_order: o, p_status: "preparing" }); await rpc(U.wh, "set_order_status", { p_order: o, p_status: "ready" });
    const it = await one(`select id from order_items where order_id=$1`, [o]); await fail(rpc(U.wh, "exit_goods", { p_order: o, p_lines: [{ order_item_id: it.id, quantity: 60 }] }), "supérieure"); const [e] = await rpc(U.wh, "exit_goods", { p_order: o, p_lines: [{ order_item_id: it.id, quantity: 30 }] });
    const d = await one(`select d.id, x.id di from delivery_notes d join dispatch_items x using (exit_note_id) where d.exit_note_id=$1`, [e]); await rpc(U.wh, "confirm_delivery", { p_note: d.id, p_received_by: "A", p_lines: [{ dispatch_item_id: d.di, quantity: 25.5 }] }); expect(await st(o)).toBe("partially_delivered"); expect(await stock(X.m, X.w1)).toEqual([25, 20.5, 4.5]);
    await rpc(U.sales, "reserve_order", { p_order: o }); const es = await rpc(U.wh, "exit_goods", { p_order: o }); for (const x of es) await rpc(U.wh, "confirm_delivery", { p_note: (await one(`select id from delivery_notes where exit_note_id=$1`, [x])).id, p_received_by: "B" }); expect(await st(o)).toBe("delivered"); expect(await stock(X.m, X.w1)).toEqual([0, 0, 0]);
    const i = await rpc(U.acc, "create_invoice", { p_order: o }); const v = await one(`select subtotal, vat_total, total from invoices where id=$1`, [i]); expect([n(v.subtotal), n(v.vat_total), n(v.total)]).toEqual([4166.25, 833.25, 4999.5]); });
  test("annulation après facture : avoir total exigé", async () => { const o = await order(U.c1, [{ variant_id: X.a, quantity: 1 }]); await toReady(o); const i = await rpc(U.acc, "create_invoice", { p_order: o }); await fail(rpc(U.sales, "cancel_order", { p_order: o, p_reason: "x" }), "avoir"); await rpc(U.acc, "create_credit_note", { p_invoice: i, p_reason: "Annulation" }); await rpc(U.sales, "cancel_order", { p_order: o, p_reason: "x" }); expect(await st(o)).toBe("cancelled"); });
  test("ville sans tarif : confirmation bloquée jusqu'à fixation des frais", async () => { const a = (await as(U.c1, `insert into customer_addresses (customer_id, recipient, line1, city) values ($1,'D','2 rue','Tiznit') returning id`, [X.cust.c1]))[0].id; const o = await order(U.c1, [{ variant_id: X.a, quantity: 1 }], { delivery_address_id: a }); await fail(rpc(U.sales, "confirm_order", { p_order: o }), "frais de livraison"); await rpc(U.sales, "set_delivery_fee", { p_order: o, p_fee: 200 }); await rpc(U.sales, "confirm_order", { p_order: o }); expect(n((await one(`select total from orders where id=$1`, [o])).total)).toBe(360); X.o3 = o; });
});

describe("Paiement en ligne", () => {
  test("désactivé par défaut", async () => { await fail(rpc(U.c1, "start_online_payment", { p_order: X.o3 }), "pas encore activé"); });
  test("confirmé seulement par la banque, montant contrôlé, rappel répété sans effet", async () => {
    await as(U.admin, `update payment_methods set is_active=true where code='card'`); const s = await rpc(U.c1, "start_online_payment", { p_order: X.o3 }); await fail(rpc(U.acc, "verify_payment", { p_payment: s.payment_id, p_accept: true }), "uniquement par la banque");
    expect(await rpc("service", "gateway_result", { p_payment: s.payment_id, p_ok: true, p_amount: 1, p_reference: "X", p_payload: {} })).toBe("failed"); const s2 = await rpc(U.c1, "start_online_payment", { p_order: X.o3 });
    expect(await rpc("service", "gateway_result", { p_payment: s2.payment_id, p_ok: true, p_amount: 360, p_reference: "X", p_payload: {} })).toBe("verified"); expect(await rpc("service", "gateway_result", { p_payment: s2.payment_id, p_ok: true, p_amount: 360, p_reference: "X", p_payload: {} })).toBe("already_verified"); expect(n((await one(`select amount_paid from orders where id=$1`, [X.o3])).amount_paid)).toBe(360); });
});

describe("Numérotation, rapports, contrôle final", () => {
  test("30 numéros demandés en parallèle : uniques et sans trou", async () => { const r = await Promise.all(Array.from({ length: 30 }, () => sql.unsafe(`select app.next_number($1,'transfer') x`, [X.b2]))); const s = r.map((x) => n(x[0].x.split("-").pop())).sort((a, b) => a - b); expect(s).toEqual(Array.from({ length: 30 }, (_, i) => i + 1)); });
  test("tableau de bord égal à la somme des commandes", async () => { const d = new Date().toISOString().slice(0, 10); const r = await rpc(U.admin, "dashboard", { p_from: d, p_to: d }); const t = await one(`select sum(total) s from orders where status not in ('pending','cancelled','returned')`); expect(r.sales).toBe(n(t.s)); expect(r.trend.reduce((a: number, x: any) => a + x.v, 0)).toBe(r.sales); expect(r.by_branch[0].v).toBe(r.sales);
    const y = await rpc(U.admin, "dashboard", { p_from: `${n(d.slice(0, 4)) - 1}-01-15`, p_to: d }); expect(y.trend.reduce((a: number, x: any) => a + x.v, 0)).toBe(r.sales); await fail(rpc(U.c1, "dashboard", { p_from: d, p_to: d }), "non autorisée"); });
  test("tous les rapports répondent, coûts masqués sans droit", async () => { const d = new Date().toISOString().slice(0, 10); for (const k of ["sales", "products", "inventory", "customers", "suppliers", "payments", "branches"]) expect((await rpc(U.admin, "report", { p_kind: k, p_from: d, p_to: d })).length).toBeGreaterThan(0); expect(Object.keys((await rpc(U.salesm, "report", { p_kind: "inventory", p_from: d, p_to: d }))[0])).not.toContain("Valeur"); });
  test("recherche globale limitée aux droits", async () => { expect((await rpc(U.admin, "search_all", { q: "société" })).some((x: any) => x.kind === "customer")).toBe(true); expect((await rpc(U.branch2, "search_all", { q: "société" })).length).toBe(0); });
  test("prix et stock du catalogue identiques à ceux du panier", async () => { await as(U.admin, `update product_variants set promo_price=80 where sku='A'`); for (const c of await as(null, `select variant_id, price_ttc, available from catalog`)) { const q = await rpc(null, "quote_cart", { p_items: [{ variant_id: c.variant_id, quantity: 1 }] }); expect([q.lines[0].unit_ttc, q.lines[0].available]).toEqual([n(c.price_ttc), n(c.available)]); } });
  test("toutes les vues répondent pour l'administrateur", async () => { for (const v of await sql`select viewname from pg_views where schemaname='public'`) await as(U.admin, `select * from ${v.viewname} limit 3`); });
  test("compte client désactivé : accès coupé immédiatement", async () => { await rpc(U.admin, "set_user_active", { p_user: U.c1, p_active: false }); expect((await as(U.c1, `select * from orders`)).length).toBe(0); expect(await rpc(U.c1, "whoami")).toBeNull(); });
  test("stock physique = journal, réservé = réservations ouvertes", async () => { expect(await rpc(U.admin, "stock_integrity")).toEqual([]); });
  test("journal d'audit alimenté et réservé au groupe", async () => { expect((await as(U.admin, `select * from audit_logs where table_name='payments'`)).length).toBeGreaterThan(3); expect((await as(U.branch, `select * from audit_logs`)).length).toBe(0); });
});
