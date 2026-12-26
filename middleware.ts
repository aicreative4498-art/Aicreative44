import { NextResponse, type NextRequest } from "next/server";
const URL_ = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "", KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const expired = (t?: string) => { try { return JSON.parse(atob(t!.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))).exp * 1000 < Date.now() + 30_000; } catch { return true; } };

/** Renouvelle la session et renvoie les visiteurs vers la connexion. Les droits réels sont vérifiés par la base. */
export async function middleware(req: NextRequest) {
  const res = await session(req);
  // Le message de confirmation ne s'affiche qu'une fois.
  if (req.cookies.get("flash") && req.method === "GET" && !res.headers.get("location")) res.cookies.delete("flash");
  return res;
}
async function session(req: NextRequest) {
  const access = req.cookies.get("gs-access")?.value, refresh = req.cookies.get("gs-refresh")?.value;
  const path = req.nextUrl.pathname, priv = /^\/(account|admin|checkout|reset)(\/|$)/.test(path);
  if (access && !expired(access)) return NextResponse.next();
  if (refresh) {
    const r = await fetch(`${URL_}/auth/v1/token?grant_type=refresh_token`, { method: "POST", headers: { apikey: KEY, "Content-Type": "application/json" }, body: JSON.stringify({ refresh_token: refresh }) }).catch(() => null);
    if (r?.ok) {
      const s = await r.json(); req.cookies.set("gs-access", s.access_token); req.cookies.set("gs-refresh", s.refresh_token);
      const res = NextResponse.next({ request: { headers: req.headers } }); const o = { httpOnly: true, sameSite: "lax" as const, path: "/", secure: req.nextUrl.protocol === "https:" };
      res.cookies.set("gs-access", s.access_token, { ...o, maxAge: s.expires_in }); res.cookies.set("gs-refresh", s.refresh_token, { ...o, maxAge: 2592000 }); return res;
    }
  }
  if (priv) { const u = req.nextUrl.clone(); u.pathname = "/login"; u.search = `?next=${encodeURIComponent(path + req.nextUrl.search)}`; const res = NextResponse.redirect(u); if (refresh) res.cookies.delete("gs-refresh"); return res; }
  if (access) { req.cookies.delete("gs-access"); const res = NextResponse.next({ request: { headers: req.headers } }); res.cookies.delete("gs-access"); return res; }
  return NextResponse.next();
}
export const config = { matcher: ["/((?!_next/|fonts/|logo.png|icon.png|api/payments/cmi/callback|api/cron|api/health).*)"] };
