import type { Lang } from "./i18n";
const loc = { fr: "fr-FR", ar: "ar-MA-u-nu-latn", en: "en-GB" };
export const money = (v: unknown, lang: Lang = "fr", cur = "MAD") => `${new Intl.NumberFormat(loc[lang], { minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(Number(v ?? 0))} ${cur === "MAD" ? (lang === "ar" ? "د.م." : "DH") : cur}`;
export const num = (v: unknown, lang: Lang = "fr") => new Intl.NumberFormat(loc[lang], { maximumFractionDigits: 3 }).format(Number(v ?? 0));
export const day = (v: string | null | undefined, lang: Lang = "fr") => (v ? new Intl.DateTimeFormat(loc[lang], { dateStyle: "medium", timeZone: v.length > 10 ? "Africa/Casablanca" : "UTC" }).format(new Date(v)) : "—");
export const dateTime = (v: string | null | undefined, lang: Lang = "fr") => (v ? new Intl.DateTimeFormat(loc[lang], { dateStyle: "short", timeStyle: "short", timeZone: "Africa/Casablanca" }).format(new Date(v)) : "—");
export const today = () => new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Casablanca" }).format(new Date());
/** 0612345678, +212 6…, 00212… → +212612345678. Renvoie null si le numéro marocain est invalide ; un autre indicatif est conservé. */
export function phone(v?: string | null) {
  const s = (v ?? "").replace(/[\s.\-()]/g, "").replace(/^00/, "+"); if (!s) return "";
  const m = s.match(/^(?:\+212|212|0)0?([5-8]\d{8})$/); if (m) return "+212" + m[1];
  return /^\+(?!212)\d{8,15}$/.test(s) ? s : null;
}
export const showPhone = (v?: string | null) => (v ?? "").replace(/^\+212(\d)(\d\d)(\d\d)(\d\d)(\d\d)$/, "+212 $1 $2 $3 $4 $5");
export const slugify = (s: string) => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/œ/g, "oe").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 80);

const U = ["zéro", "un", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze", "douze", "treize", "quatorze", "quinze", "seize", "dix-sept", "dix-huit", "dix-neuf"], T = ["", "", "vingt", "trente", "quarante", "cinquante", "soixante", "soixante", "quatre-vingt", "quatre-vingt"];
const below100 = (n: number): string => { if (n < 20) return U[n]; const t = Math.floor(n / 10), base = t === 7 || t === 9 ? t * 10 - 10 : t * 10, u = n - base; if (u === 0) return T[t] + (t === 8 ? "s" : ""); return T[t] + ((u === 1 || u === 11) && t < 8 ? " et " : "-") + U[u]; };
const below1000 = (n: number, last = true): string => { const h = Math.floor(n / 100), r = n % 100; const tail = r ? below100(r) : ""; const p = h ? (h > 1 ? U[h] + " cent" + (!r && last ? "s" : "") : "cent") : ""; return [p, !last && tail === "quatre-vingts" ? "quatre-vingt" : tail].filter(Boolean).join(" "); };
export function inWords(n: number): string {
  if (n === 0) return "zéro"; const out: string[] = [];
  for (const [v, w] of [[1e9, "milliard"], [1e6, "million"]] as const) { const q = Math.floor(n / v); if (q) { out.push(`${below1000(q)} ${w}${q > 1 ? "s" : ""}`); n %= v; } }
  const k = Math.floor(n / 1000); if (k) out.push(k === 1 ? "mille" : below1000(k, false) + " mille"); if (n % 1000) out.push(below1000(n % 1000)); return out.join(" ");
}
export function amountInWords(v: number) { const c = Math.round(v * 100), d = Math.floor(c / 100), r = c % 100; const s = inWords(d); return `${s}${/(million|milliard)s?$/.test(s) ? " de" : ""} dirham${d > 1 ? "s" : ""}${r ? ` et ${inWords(r)} centime${r > 1 ? "s" : ""}` : ""}`; }
