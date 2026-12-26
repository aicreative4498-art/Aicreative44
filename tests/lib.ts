import { SQL } from "bun";
export const DB = process.env.TEST_DB ?? "siouri_test";
export const sql = new SQL({ url: `postgres://postgres@127.0.0.1:5432/${DB}`, max: 12 });
const enc = (v: any) => (v === undefined ? null : v !== null && typeof v === "object" ? JSON.stringify(v) : v);
/** Exécute en tant qu'utilisateur (ou visiteur si uid = null), avec la RLS active, comme PostgREST. */
export async function as<T = any>(uid: string | null | "service", q: string, params: any[] = []): Promise<T[]> {
  return sql.begin(async (tx) => {
    const role = uid === "service" ? "service_role" : uid ? "authenticated" : "anon";
    await tx.unsafe(`select set_config('request.jwt.claims', $1, true)`, [JSON.stringify(uid && uid !== "service" ? { sub: uid, role } : { role })]);
    await tx.unsafe(`set local role ${role}`);
    return (await tx.unsafe(q, params.map(enc))) as T[];
  });
}
/** Appel d'une fonction avec paramètres nommés ; types déduits du catalogue, comme PostgREST. */
export async function rpc(uid: any, fn: string, args: Record<string, any> = {}) {
  const [f] = await sql.unsafe(`select proretset, array(select format_type(t, null) from unnest(coalesce(proallargtypes, proargtypes::oid[])) with ordinality u(t, o) order by o) types, proargnames names from pg_proc where proname = $1 and pronamespace = 'public'::regnamespace`, [fn]);
  if (!f) throw Object.assign(new Error("fonction inconnue " + fn), { code: "PGRST202" });
  const keys = Object.keys(args), names: string[] = f.names ?? [];
  const list = keys.map((k, i) => { const j = names.indexOf(k); if (j < 0) throw new Error(`paramètre inconnu ${fn}.${k}`); return `"${k}" => $${i + 1}::text::${f.types[j]}`; }).join(", ");
  const vals = keys.map((k) => { const v = enc(args[k]); return v === null ? null : String(v); });
  const call = `public."${fn}"(${list})`;
  const rows = await as<any>(uid, f.proretset ? `select coalesce(json_agg(t), '[]')::text r from ${call} t` : `select to_json(${call})::text r`, vals);
  return rows[0].r === null ? null : JSON.parse(rows[0].r);
}
export async function user(email: string, meta: any = {}) { const [u] = await sql`insert into auth.users (email, raw_user_meta_data) values (${email}, ${JSON.stringify(meta)}::text::jsonb) returning id`; return u.id as string; }
export async function one(q: string, p: any[] = []) { return (await sql.unsafe(q, p))[0]; }
