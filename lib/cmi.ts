import { createHash, timingSafeEqual } from "node:crypto";
// CMI (Centre Monétique Interbancaire), formulaire 3D_PAY_HOSTING, signature « ver3 » (SHA-512).
// À valider sur l'environnement de test CMI avec les identifiants marchands avant toute mise en service.
export const cmiReady = () => Boolean(process.env.CMI_GATEWAY_URL && process.env.CMI_CLIENT_ID && process.env.CMI_STORE_KEY);
const esc = (v: string) => v.replace(/\\/g, "\\\\").replace(/\|/g, "\\|");
export function cmiHash(params: Record<string, string>, key: string) {
  const names = Object.keys(params).filter((k) => !["hash", "encoding"].includes(k.toLowerCase())).sort((a, b) => { const x = a.toLowerCase(), y = b.toLowerCase(); return x < y ? -1 : x > y ? 1 : 0; });
  return createHash("sha512").update(names.map((k) => esc(params[k].trim())).concat(esc(key)).join("|"), "utf8").digest("base64");
}
export function cmiForm(p: { payment_id: string; amount: number; order: string; name: string; email: string }, site: string, lang: string) {
  const f: Record<string, string> = { clientid: process.env.CMI_CLIENT_ID!, amount: p.amount.toFixed(2), currency: "504", oid: p.payment_id, okUrl: `${site}/api/payments/cmi/return?ok=1`, failUrl: `${site}/api/payments/cmi/return?ok=0`, callbackUrl: `${site}/api/payments/cmi/callback`, shopurl: site,
    TranType: "PreAuth", storetype: "3D_PAY_HOSTING", hashAlgorithm: "ver3", rnd: crypto.randomUUID(), lang: lang === "ar" ? "ar" : lang === "en" ? "en" : "fr", BillToName: p.name ?? "", email: p.email ?? "", refreshtime: "5", AutoRedirect: "true", encoding: "UTF-8" };
  f.hash = cmiHash(f, process.env.CMI_STORE_KEY!); return f;
}
export function cmiVerify(params: Record<string, string>) {
  const key = Object.keys(params).find((k) => k.toLowerCase() === "hash"); if (!key || !process.env.CMI_STORE_KEY) return false;
  const a = Buffer.from(params[key]), b = Buffer.from(cmiHash(params, process.env.CMI_STORE_KEY)); return a.length === b.length && timingSafeEqual(a, b);
}
