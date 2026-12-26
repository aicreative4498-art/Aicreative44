import { cookies } from "next/headers";
import { cache } from "react";

export const SUPABASE_URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const ANON = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
export const ACCESS = "gs-access", REFRESH = "gs-refresh";

export class ApiError extends Error { constructor(message: string, public detail = "", public status = 400) { super(message); } }
type Opt = { service?: boolean; token?: string };

async function call(path: string, init: RequestInit & Opt = {}) {
  const { service, token, ...rest } = init;
  let key = ANON, bearer = token ?? (await cookies()).get(ACCESS)?.value ?? ANON;
  if (service) { key = process.env.SUPABASE_SERVICE_ROLE_KEY ?? ""; bearer = key; if (!key) throw new ApiError("Configuration serveur incomplète", "SUPABASE_SERVICE_ROLE_KEY", 500); }
  const headers = new Headers(rest.headers); headers.set("apikey", key); if (!bearer.startsWith("sb_")) headers.set("Authorization", `Bearer ${bearer}`); // les nouvelles clés Supabase (sb_…) ne passent que par « apikey »
  if (typeof rest.body === "string" && !headers.has("Content-Type")) headers.set("Content-Type", "application/json");
  const res = await fetch(SUPABASE_URL + path, { ...rest, headers, cache: "no-store" });
  if (!res.ok) {
    const e: any = await res.json().catch(() => ({}));
    throw new ApiError(e.message ?? e.msg ?? e.error_description ?? "Service indisponible", e.details ?? e.code ?? "", res.status);
  }
  return res;
}
const body = async (r: Response) => { const t = await r.text(); return t ? JSON.parse(t) : null; };

/** Fonction PostgreSQL. Toutes les opérations sensibles passent par ici ; la base revérifie les droits. */
export const rpc = async <T = any>(fn: string, args: Record<string, unknown> = {}, opt: Opt = {}): Promise<T> => body(await call(`/rest/v1/rpc/${fn}`, { method: "POST", body: JSON.stringify(args), ...opt }));

type Query = { select?: string; where?: Record<string, string | undefined | null | false>; order?: string; limit?: number; offset?: number };
const qs = (q: Query) => {
  const p = new URLSearchParams({ select: q.select ?? "*" });
  for (const [k, v] of Object.entries(q.where ?? {})) if (v) p.append(k, v);
  if (q.order) p.set("order", q.order); if (q.limit) p.set("limit", String(q.limit)); if (q.offset) p.set("offset", String(q.offset));
  return p;
};
export const list = async <T = any>(table: string, q: Query = {}, opt: Opt = {}): Promise<T[]> => body(await call(`/rest/v1/${table}?${qs(q)}`, opt));
export async function page<T = any>(table: string, q: Query, n: number, size = 25): Promise<{ rows: T[]; count: number; n: number; pages: number }> {
  const r = await call(`/rest/v1/${table}?${qs({ ...q, limit: size, offset: (n - 1) * size })}`, { headers: { Prefer: "count=exact" } });
  const count = Number(r.headers.get("content-range")?.split("/")[1] ?? 0);
  return { rows: await body(r), count, n, pages: Math.max(1, Math.ceil(count / size)) };
}
export const first = async <T = any>(table: string, where: Query["where"], select = "*"): Promise<T | null> => (await list<T>(table, { where, select, limit: 1 }))[0] ?? null;
const ret = { Prefer: "return=representation" };
export const insert = async <T = any>(table: string, row: object, select = "*"): Promise<T> => (await body(await call(`/rest/v1/${table}?select=${select}`, { method: "POST", body: JSON.stringify(row), headers: ret })))[0];
export async function update<T = any>(table: string, where: Record<string, string>, row: object, select = "*"): Promise<T> {
  const r = await body(await call(`/rest/v1/${table}?${new URLSearchParams({ ...where, select })}`, { method: "PATCH", body: JSON.stringify(row), headers: ret }));
  // La RLS filtre silencieusement : zéro ligne modifiée signifie que l'utilisateur n'en a pas le droit.
  if (!r.length) throw new ApiError("Action non autorisée", "", 403); return r[0];
}
export async function remove(table: string, where: Record<string, string>) {
  const r = await body(await call(`/rest/v1/${table}?${new URLSearchParams(where)}`, { method: "DELETE", headers: ret })); if (!r.length) throw new ApiError("Action non autorisée", "", 403); return r[0];
}
export const auth = async (path: string, data?: object, opt: Opt & { method?: string } = {}) => body(await call(`/auth/v1/${path}`, { method: opt.method ?? "POST", body: data ? JSON.stringify(data) : undefined, ...opt }));
export const upload = (bucket: string, path: string, data: Uint8Array, type: string) => call(`/storage/v1/object/${bucket}/${path}`, { method: "POST", body: data as unknown as BodyInit, headers: { "Content-Type": type } });
export const download = (bucket: string, path: string) => call(`/storage/v1/object/authenticated/${bucket}/${path}`);
export const deleteFile = (bucket: string, path: string) => call(`/storage/v1/object/${bucket}/${path}`, { method: "DELETE" });
export const imageUrl = (p?: string | null, small = false) => (p ? `${SUPABASE_URL}/storage/v1/object/public/products/${small ? p.replace(/\.webp$/, "-s.webp") : p}` : null);

export type Me = { id: string; full_name: string; email: string; is_staff: boolean; customer_id: string | null; roles: string[]; permissions: string[]; group_permissions: string[]; unread: number };
export const me = cache(async (): Promise<Me | null> => {
  if (!(await cookies()).get(ACCESS)?.value) return null;
  try { return await rpc<Me>("whoami"); } catch (e) { if (e instanceof ApiError && [401, 403].includes(e.status)) return null; throw e; }
});
export const group = cache(async () => (await list("groups", { limit: 1 }))[0]);
/** Valeur recherchée, débarrassée des caractères spéciaux de PostgREST et de LIKE. */
export const like = (s?: string) => { const v = (s ?? "").trim().toLowerCase().replace(/[%*_,()\\"]/g, " ").trim(); return v ? `ilike.*${v}*` : undefined; };
export const updateService = (table: string, id: number | string, row: object) => call(`/rest/v1/${table}?id=eq.${id}`, { method: "PATCH", body: JSON.stringify(row), service: true });
