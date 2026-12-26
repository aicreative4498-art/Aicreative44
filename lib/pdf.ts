import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { PDFDocument, StandardFonts, rgb, type PDFFont, type PDFPage } from "pdf-lib";
import { amountInWords, day, showPhone } from "./format";

const INK = rgb(0.08, 0.09, 0.12), GREY = rgb(0.42, 0.45, 0.5), LINE = rgb(0.85, 0.87, 0.9), BLUE = rgb(0.118, 0.286, 0.537), TINT = rgb(0.955, 0.963, 0.975);
const W = 595.28, H = 841.89, M = 42;
const unit: Record<string, string> = { piece: "pièce", box: "boîte", carton: "carton", bag: "sac", kg: "kg", m2: "m²", ml: "ml", pallet: "palette" };
const nf = (v: any, d = 2) => new Intl.NumberFormat("fr-FR", { minimumFractionDigits: d, maximumFractionDigits: Math.max(d, 3) }).format(Number(v)).replace(/\u202f/g, "\u00a0");
const m2 = (v: any) => new Intl.NumberFormat("fr-FR", { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(Number(v)).replace(/\u202f/g, "\u00a0");
/** Les polices PDF standard couvrent le latin occidental ; le reste (ş, ğ…) est ramené à sa lettre de base. */
const EXTRA = "œŒŸŠŽšžƒ–—‘’“”„•…€™";
const clean = (s: any) => [...String(s ?? "").replace(/[\u202f\u2009]/g, "\u00a0").replace(/[\r\t]/g, " ")].map((c) => { const k = c.charCodeAt(0); if (c === "\n" || (k >= 32 && k <= 126) || (k >= 160 && k <= 255) || EXTRA.includes(c)) return c; const b = c.normalize("NFD")[0]; return b.charCodeAt(0) < 256 ? b : c === "ı" ? "i" : "?"; }).join("");

export type Doc = { title: string; number?: string; date?: string; meta?: [string, any][]; issuer: any; partyLabel?: string; party?: string[]; party2Label?: string; party2?: string[]; columns: { h: string; w: number; right?: boolean }[]; rows: string[][]; totals?: [string, string][]; words?: string; notes?: string[]; sign?: string[]; test?: boolean };

export async function render(d: Doc) {
  const pdf = await PDFDocument.create(); const f = await pdf.embedFont(StandardFonts.Helvetica), b = await pdf.embedFont(StandardFonts.HelveticaBold);
  pdf.setTitle(clean(`${d.title} ${d.number ?? ""}`)); pdf.setAuthor("GROUPE SIOURI"); pdf.setCreator("GROUPE SIOURI");
  const logo = await readFile(join(process.cwd(), "public", "logo.png")).then((x) => pdf.embedPng(x)).catch(() => null);
  let p!: PDFPage, y = 0; const pages: PDFPage[] = [];
  const text = (s: any, x: number, yy: number, o: { size?: number; font?: PDFFont; color?: any; right?: number } = {}) => { const t = clean(s), size = o.size ?? 9, font = o.font ?? f; p.drawText(t, { x: o.right !== undefined ? o.right - font.widthOfTextAtSize(t, size) : x, y: yy, size, font, color: o.color ?? INK }); };
  const wrap = (s: any, width: number, size = 9, font = f) => { const out: string[] = []; for (const para of clean(s).split("\n")) { let cur = ""; for (let w of para.split(" ")) { while (font.widthOfTextAtSize(w, size) > width && w.length > 1) { let k = w.length; while (k > 1 && font.widthOfTextAtSize(w.slice(0, k), size) > width) k--; if (cur) { out.push(cur); cur = ""; } out.push(w.slice(0, k)); w = w.slice(k); } const n = cur ? cur + " " + w : w; if (font.widthOfTextAtSize(n, size) > width) { out.push(cur); cur = w; } else cur = n; } out.push(cur); } return out; };
  const scale = (W - 2 * M) / d.columns.reduce((a, c) => a + c.w, 0);
  const head = () => { p.drawRectangle({ x: M, y: y - 6, width: W - 2 * M, height: 20, color: BLUE }); let x = M; for (const c of d.columns) { const w = c.w * scale; text(c.h, x + 6, y, { size: 8, font: b, color: rgb(1, 1, 1), right: c.right ? x + w - 6 : undefined }); x += w; } y -= 20; };
  const newPage = (full: boolean) => { p = pdf.addPage([W, H]); pages.push(p); y = H - M; if (logo) { const w = full ? 190 : 110; p.drawImage(logo, { x: M, y: y - (w * logo.height) / logo.width, width: w, height: (w * logo.height) / logo.width }); }
    if (full) { text(d.title, 0, y - 16, { size: 17, font: b, color: BLUE, right: W - M }); if (d.number) text(d.number, 0, y - 32, { size: 11, font: b, right: W - M }); if (d.date) text(`Date : ${day(d.date)}`, 0, y - 46, { size: 9, color: GREY, right: W - M }); y -= 74; } else { text(`${d.title} ${d.number ?? ""}`, 0, y - 14, { size: 9, font: b, right: W - M }); y -= 46; } };
  newPage(true);
  const i = d.issuer ?? {}; const block = (label: string, lines: any[], x: number, w: number, top: number) => { let yy = top; text(label, x, yy, { size: 7.5, font: b, color: GREY }); yy -= 13; lines.filter(Boolean).forEach((l, k) => { for (const s of wrap(l, w, 9, k ? f : b)) { text(s, x, yy, { font: k ? f : b }); yy -= 12; } }); return yy; };
  const colW = (W - 2 * M - 24) / (d.party2 ? 3 : 2), top = y;
  const ends = [block("ÉMETTEUR", [i.legal_name ?? i.name, i.legal_name && i.legal_name !== i.name ? i.name : null, i.branch, [i.address, i.city].filter(Boolean).join(", "), i.phone && `Tél. ${showPhone(i.phone)}`, i.email], M, colW, top)];
  if (d.party) ends.push(block(d.partyLabel ?? "CLIENT", d.party, M + colW + 12, colW, top)); if (d.party2) ends.push(block(d.party2Label ?? "LIVRAISON", d.party2, M + 2 * colW + 24, colW, top));
  y = Math.min(...ends) - 8;
  const meta = (d.meta ?? []).filter(([, v]) => v !== null && v !== undefined && v !== ""); if (meta.length) { p.drawRectangle({ x: M, y: y - 24, width: W - 2 * M, height: 32, color: TINT }); const w = (W - 2 * M) / meta.length; meta.forEach(([k, v], n) => { text(k, M + n * w + 8, y - 4, { size: 7.5, color: GREY }); text(v, M + n * w + 8, y - 17, { size: 9, font: b }); }); y -= 44; }
  y -= 8; head();
  for (const r of d.rows) {
    const cells = r.map((c, n) => wrap(c, d.columns[n].w * scale - 12, 8.5)); const h = Math.max(...cells.map((c) => c.length)) * 11 + 7;
    if (y - h < 110) { newPage(false); head(); }
    let x = M; cells.forEach((c, n) => { const w = d.columns[n].w * scale; c.forEach((s, k) => text(s, x + 6, y - 3 - k * 11, { size: 8.5, right: d.columns[n].right ? x + w - 6 : undefined })); x += w; }); y -= h; p.drawLine({ start: { x: M, y: y + 8 }, end: { x: W - M, y: y + 8 }, thickness: 0.5, color: LINE });
  }
  const need = (d.totals?.length ?? 0) * 16 + (d.words ? 34 : 0) + (d.notes?.length ?? 0) * 13 + (d.sign ? 84 : 0) + 20; if (y - need < 78) newPage(false); y -= 12;
  d.totals?.forEach(([k, v], n) => { const last = k.startsWith("Total TTC") || k.startsWith("Reste") || n === d.totals!.length - 1; if (last && k.startsWith("Total TTC")) p.drawRectangle({ x: W - M - 220, y: y - 5, width: 220, height: 17, color: TINT }); text(k, W - M - 212, y, { font: last ? b : f }); text(v, 0, y, { font: last ? b : f, right: W - M - 6 }); y -= 16; });
  if (d.words) { y -= 6; for (const s of wrap(d.words, W - 2 * M, 9)) { text(s, M, y); y -= 12; } }
  if (d.notes?.length) { y -= 6; for (const nn of d.notes) for (const s of wrap(nn, W - 2 * M, 8.5)) { text(s, M, y, { size: 8.5, color: GREY }); y -= 12; } }
  if (d.sign) { y -= 14; const w = (W - 2 * M - 16 * (d.sign.length - 1)) / d.sign.length; d.sign.forEach((s, n) => { const x = M + n * (w + 16); p.drawRectangle({ x, y: y - 56, width: w, height: 64, borderColor: LINE, borderWidth: 0.8 }); text(s, x + 7, y - 5, { size: 8, color: GREY }); }); }
  const legal = [i.legal_name ?? i.name, i.capital && `Capital ${i.capital}`, i.ice && `ICE ${i.ice}`, i.if_number && `IF ${i.if_number}`, i.rc && `RC ${i.rc}`, i.patente && `TP ${i.patente}`, i.cnss && `CNSS ${i.cnss}`].filter(Boolean).join("  ·  ");
  pages.forEach((pg, n) => { p = pg; p.drawLine({ start: { x: M, y: 46 }, end: { x: W - M, y: 46 }, thickness: 0.5, color: LINE }); wrap(legal, W - 2 * M - 60, 7.5).slice(0, 2).forEach((s, k) => text(s, M, 34 - k * 10, { size: 7.5, color: GREY })); text(`${n + 1} / ${pages.length}`, 0, 34, { size: 7.5, color: GREY, right: W - M }); if (d.test) text("DOCUMENT DE TEST — SANS VALEUR", M, 56, { size: 9, font: b, color: rgb(0.8, 0.3, 0.25) }); });
  return pdf.save();
}

const addr = (a: any) => (a ? [a.line1, a.district, [a.postal_code, a.city].filter(Boolean).join(" ")] : []);
const methods: Record<string, string> = { card: "Carte bancaire", transfer: "Virement bancaire", cod: "À la livraison", office: "En magasin", cheque: "Chèque" };
const test = process.env.SIOURI_TEST_MODE === "1";
/** Transforme la pièce renvoyée par la base (déjà filtrée par la RLS) en document prêt à imprimer. */
export async function documentPdf(type: string, r: any): Promise<{ name: string; bytes: Uint8Array }> {
  const priced = [{ h: "Référence", w: 15 }, { h: "Désignation", w: 38 }, { h: "Qté", w: 9, right: true }, { h: "Unité", w: 9 }, { h: "P.U. HT", w: 12, right: true }, { h: "TVA", w: 8, right: true }, { h: "Total HT", w: 13, right: true }];
  const plain = [{ h: "Référence", w: 20 }, { h: "Désignation", w: 50 }, { h: "Quantité", w: 14, right: true }, { h: "Unité", w: 12 }];
  const line = (x: any) => [x.sku ?? "", x.name, nf(x.quantity, 0), unit[x.unit] ?? "", m2(x.unit_price), `${nf(x.vat_rate, 0)} %`, m2(x.line_ht)];
  const vat = (items: any[]): [string, string][] => { const g = new Map<number, number>(); items.forEach((x) => g.set(Number(x.vat_rate), (g.get(Number(x.vat_rate)) ?? 0) + Number(x.line_vat))); return [...g].sort((a, b) => b[0] - a[0]).map(([k, v]) => [`TVA ${nf(k, 0)} %`, m2(v)]); };
  const base = { issuer: r.issuer, number: r.number, date: r.created_at, test }; let d: Doc;
  if (type === "invoice") { const c = r.customer, title = { invoice: "FACTURE", proforma: "FACTURE PROFORMA", credit_note: "AVOIR" }[r.kind as string]!;
    d = { ...base, title, date: r.issued_on, party: [c.company_name ?? c.full_name, c.company_name && c.full_name, ...addr(c.address), c.ice && `ICE ${c.ice}`, c.if_number && `IF ${c.if_number}`, c.rc && `RC ${c.rc}`, c.phone && `Tél. ${showPhone(c.phone)}`], meta: [["Code client", c.code], ["Commande", r.order_number], [r.kind === "proforma" ? "Valable jusqu'au" : "Échéance", r.kind === "credit_note" ? null : day(r.due_on)], ["Règlement", r.kind === "credit_note" ? null : methods[r.payment_method]], ["Facture d'origine", r.original_number]], columns: priced, rows: r.items.map(line),
      totals: [["Total HT", m2(r.subtotal)], ...vat(r.items), ["Total TTC (MAD)", m2(r.total)]], words: r.kind === "proforma" ? undefined : `Arrêté${r.kind === "invoice" ? "e la présente facture" : " le présent avoir"} à la somme de : ${amountInWords(Number(r.total))} TTC.`, notes: [r.reason && `Motif : ${r.reason}`, r.kind === "proforma" && "Ce document n'est pas une facture et ne constate aucun paiement.", r.kind !== "credit_note" && r.issuer.bank_details && `Coordonnées bancaires : ${r.issuer.bank_details}`].filter(Boolean) as string[], sign: ["Cachet et signature"] };
  } else if (type === "order") { const a = r.billing_address, dl = r.delivery_address;
    d = { ...base, title: "BON DE COMMANDE", party: [a.recipient, ...addr(a), a.phone && `Tél. ${showPhone(a.phone)}`], party2Label: "LIVRAISON", party2: dl ? [dl.recipient, ...addr(dl), dl.phone && `Tél. ${showPhone(dl.phone)}`] : ["Retrait sur place"], meta: [["Règlement", methods[r.payment_method]], ["Délai de paiement", r.payment_term_days ? `${r.payment_term_days} jours` : "Comptant"]], columns: priced, rows: r.items.map(line), totals: [["Total HT", m2(r.subtotal)], ...(Number(r.delivery_fee) ? [["Livraison HT", m2(r.delivery_fee)] as [string, string]] : []), ["TVA", m2(r.vat_total)], ["Total TTC (MAD)", m2(r.total)]], notes: [r.delivery_fee_pending && "Frais de livraison à confirmer.", r.notes && `Remarque : ${r.notes}`].filter(Boolean) as string[], sign: ["Le client", "Pour la société"] };
  } else if (type === "exit" || type === "delivery") { const dl = r.delivery_address ?? r.billing_address, bl = type === "delivery"; if (bl && !r.delivery) throw new Error("Bon introuvable");
    d = { ...base, title: bl ? "BON DE LIVRAISON" : "BON DE SORTIE", number: bl ? r.delivery.number : r.number, partyLabel: "DESTINATAIRE", party: [dl.recipient, ...(r.delivery_mode === "pickup" ? ["Retrait sur place"] : addr(dl)), dl.phone && `Tél. ${showPhone(dl.phone)}`], meta: [["Commande", r.order_number], [bl ? "Bon de sortie" : "Bon de livraison", bl ? r.number : r.delivery?.number], ["Reçu par", r.delivery?.received_by], ["Livré le", r.delivery?.delivered_at ? day(r.delivery.delivered_at) : null]], columns: bl && r.delivery.delivered_at ? [...plain.slice(0, 2), { h: "Expédié", w: 12, right: true }, { h: "Livré", w: 12, right: true }, plain[3]] : plain, rows: r.items.map((x: any) => (bl && r.delivery.delivered_at ? [x.sku, x.name, nf(x.quantity, 0), nf(x.delivered_qty, 0), unit[x.unit]] : [x.sku, x.name, nf(x.quantity, 0), unit[x.unit]])), sign: bl ? ["Le transporteur", "Le client (nom, date, signature)"] : ["Le magasinier", "Le transporteur"] };
  } else if (type === "payment") { const a = r.billing_address, back = Boolean(r.refund_of);
    d = { ...base, title: back ? "REÇU DE REMBOURSEMENT" : "REÇU DE PAIEMENT", number: r.receipt_number, date: r.verified_at, party: [a.recipient, ...addr(a)], meta: [["Commande", r.order_number], ["Mode", methods[r.method] ?? r.method], ["Référence", r.reference]], columns: [{ h: "Objet", w: 70 }, { h: "Montant (MAD)", w: 30, right: true }], rows: [[`${back ? "Remboursement" : "Règlement"} de la commande ${r.order_number}`, m2(r.amount)]], totals: [["Total de la commande", m2(r.order_total)], ["Total encaissé à ce jour", m2(r.order_paid)]], words: `La somme de : ${amountInWords(Number(r.amount))}.`, sign: ["Cachet et signature"] };
  } else if (type === "return") { const a = r.billing_address; d = { ...base, title: "BON DE RETOUR", party: [a.recipient, ...addr(a)], meta: [["Commande", r.order_number], ["Motif", String(r.reason).slice(0, 60)]], columns: [...plain, { h: "État", w: 14 }], rows: r.items.map((x: any) => [x.sku, x.name, nf(x.quantity, 0), unit[x.unit], x.is_damaged ? "Endommagé" : "Bon état"]), sign: ["Le client", "Le magasinier"] };
  } else { const s = r.supplier_data; d = { ...base, title: "COMMANDE FOURNISSEUR", partyLabel: "FOURNISSEUR", party: [s.name, s.contact_person, s.address, s.country, s.phone, s.email], party2Label: "LIVRER À", party2: [r.warehouse.name, r.warehouse.address, r.warehouse.city], meta: [["Devise", r.currency], ["Livraison attendue", r.expected_on ? day(r.expected_on) : null], ["Conditions", s.payment_terms]], columns: [{ h: "Référence", w: 18 }, { h: "Désignation", w: 40 }, { h: "Qté", w: 10, right: true }, { h: "Unité", w: 10 }, { h: `P.U. ${r.currency}`, w: 12, right: true }, { h: `Total ${r.currency}`, w: 14, right: true }], rows: r.items.map((x: any) => [x.sku, x.name, nf(x.quantity, 0), unit[x.unit], nf(x.unit_cost), m2(x.quantity * x.unit_cost)]), totals: [[`Total (${r.currency})`, m2(r.total)]], notes: r.notes ? [r.notes] : [], sign: ["Pour la société"] }; }
  return { name: `${d.number ?? d.title}.pdf`, bytes: await render(d) };
}
export function reportPdf(title: string, rows: Record<string, any>[], period: string, issuer: any) {
  const keys = Object.keys(rows[0] ?? { Résultat: "" }); const numeric = (k: string) => rows.length > 0 && rows.every((r) => r[k] === null || typeof r[k] === "number");
  return render({ title: title.toUpperCase(), issuer, meta: [["Période", period], ["Lignes", rows.length]], columns: keys.map((k) => ({ h: k, w: Math.min(34, Math.max(k.length + 2, ...rows.slice(0, 200).map((r) => String(r[k] ?? "").length + 1))), right: numeric(k) })), rows: rows.map((r) => keys.map((k) => (numeric(k) ? nf(r[k] ?? 0, 0) : String(r[k] ?? "")))), test });
}
