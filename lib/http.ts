import { headers } from "next/headers";
import { ApiError, rpc } from "./api";

export const siteUrl = () => (process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000").replace(/\/$/, "");
export const secure = () => siteUrl().startsWith("https:");
export const cookie = (name: string, value: string, maxAge: number, httpOnly = true) => `${name}=${encodeURIComponent(value)}; Path=/; Max-Age=${maxAge}; SameSite=Lax${httpOnly ? "; HttpOnly" : ""}${secure() ? "; Secure" : ""}`;
/** N'accepte que des chemins internes, pour qu'aucun lien piégé ne redirige hors du site. */
export const safePath = (p: unknown, fallback = "/") => (typeof p === "string" && /^\/(?![\/\\])[^\r\n\\]*$/.test(p) ? p : fallback);
export function go(path: string, opts: { ok?: string; error?: string; detail?: string; cookies?: string[] } = {}) {
  const h = new Headers({ Location: path, "Cache-Control": "no-store" });
  if (opts.ok || opts.error) h.append("Set-Cookie", cookie("flash", JSON.stringify({ k: opts.error ? "error" : "ok", m: opts.error ?? opts.ok, d: opts.detail }), 20));
  opts.cookies?.forEach((c) => h.append("Set-Cookie", c));
  return new Response(null, { status: 303, headers: h });
}
/** Protection CSRF : un formulaire doit venir de notre propre domaine. */
export function sameOrigin(req: Request) {
  const o = req.headers.get("origin"), host = req.headers.get("x-forwarded-host") ?? req.headers.get("host");
  if (o && o !== "null") { try { return new URL(o).host === host; } catch { return false; } }
  return req.headers.get("sec-fetch-site") === "same-origin";
}
export const clientIp = async () => ((await headers()).get("x-forwarded-for") ?? "local").split(",")[0].trim();
export const limited = async (key: string, max: number, seconds: number) => !(await rpc<boolean>("hit_rate_limit", { k: key, max_hits: max, window_seconds: seconds }, { service: true }));
export type Form = Record<string, string>;
/** Enveloppe commune : CSRF, lecture du formulaire, erreurs lisibles, retour à la page d'origine. */
export function handler(fn: (f: Form, req: Request, raw: FormData, ctx: any) => Promise<Response>) {
  return async (req: Request, ctx: any) => {
    if (!sameOrigin(req)) return new Response("Forbidden", { status: 403 });
    let back = "/";
    try {
      const raw = await req.formData(); const f: Form = {}; raw.forEach((v, k) => { if (typeof v === "string") f[k] = v; });
      back = safePath(f.back, "/"); return await fn(f, req, raw, ctx);
    } catch (e) { return go(back, describe(e)); }
  };
}
const CONSTRAINTS: [RegExp, string][] = [[/duplicate key/, "Cette valeur existe déjà (référence, code ou nom en double)"], [/_latin/, "Écrivez les noms et adresses en caractères latins : ils figurent sur les pièces officielles"], [/ice/, "L'ICE doit comporter 15 chiffres"], [/postal_code/, "Le code postal doit comporter 5 chiffres"],
  [/promo|check1?"/, "Vérifiez les prix, les dates et les quantités saisis"], [/invalid input syntax|numeric field overflow/, "Une valeur saisie n'a pas le bon format"], [/foreign key/, "Un élément lié est introuvable"], [/null value/, "Un champ obligatoire est vide"], [/permission denied|row-level security/, "Action non autorisée"], [/violates check/, "Une valeur saisie n'est pas acceptée"]];
export function describe(e: unknown): { error: string; detail?: string } {
  if (e instanceof ApiError) {
    const hit = CONSTRAINTS.find(([r]) => /violates|duplicate|denied|invalid input|overflow|row-level/.test(e.message) && r.test(e.message));
    return hit ? { error: hit[1] } : { error: e.message, detail: /^[0-9A-Z]{5}$/.test(e.detail) ? undefined : e.detail };
  }
  void report(e); return { error: "Une erreur est survenue. Réessayez dans un instant." };
}
/** Journalise l'erreur et l'envoie au webhook de surveillance s'il est configuré. */
export async function report(e: unknown, where = "") {
  const text = `${where} ${e instanceof Error ? e.stack ?? e.message : String(e)}`; console.error(text);
  if (process.env.ERROR_WEBHOOK_URL) await fetch(process.env.ERROR_WEBHOOK_URL, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ text: text.slice(0, 3000) }) }).catch(() => {});
}
