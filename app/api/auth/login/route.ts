import { clientIp, go, handler, limited, safePath } from "@/lib/http"; import { ApiError, auth, rpc } from "@/lib/api"; import { clearSession, sessionCookies } from "@/lib/session";
export const POST = handler(async (f) => { const mail = (f.email ?? "").trim().toLowerCase(); if ((await limited(`login:${await clientIp()}`, 30, 900)) || (await limited(`login:${mail}`, 8, 900))) throw new ApiError("Trop de tentatives. Réessayez dans quelques minutes.");
  let s; try { s = await auth("token?grant_type=password", { email: mail, password: f.password }); } catch (e) { if (e instanceof ApiError && e.status < 500) throw new ApiError("E-mail ou mot de passe incorrect"); throw e; }
  const u = await rpc("whoami", {}, { token: s.access_token }); if (!u) return go("/login", { error: "Ce compte est désactivé. Contactez-nous.", cookies: clearSession() });
  return go(safePath(f.next || undefined, u.is_staff ? "/admin" : "/account"), { cookies: sessionCookies(s) }); });
