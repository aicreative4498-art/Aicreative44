import { cookies } from "next/headers"; import { cookie } from "./http";
export type Line = { variant_id: string; quantity: number; extra?: number };
export const MAX_LINES = 45;
/** Format compact « id:quantité:extra » : le panier tient dans un cookie, les prix n'y figurent jamais. */
export const parse = (v?: string): Line[] => (v ?? "").split("|").map((x) => x.split(":")).filter(([i, q]) => /^[0-9a-f-]{36}$/.test(i) && Number(q) > 0).map(([variant_id, q, e]) => ({ variant_id, quantity: Number(q), extra: e ? Number(e) : undefined })).slice(0, MAX_LINES);
export const store = (name: string, l: Line[]) => cookie(name, l.map((x) => [x.variant_id, x.quantity, x.extra ?? ""].join(":").replace(/:$/, "")).join("|"), l.length ? 2592000 : 0);
export const readCart = async (name = "cart") => parse((await cookies()).get(name)?.value);
export const qty = (v?: string) => { const n = Math.round(Number((v ?? "").replace(",", ".")) * 1000) / 1000; return Number.isFinite(n) && n > 0 && n < 1e7 ? n : 0; };
