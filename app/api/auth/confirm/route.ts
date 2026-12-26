import { go } from "@/lib/http"; import { auth } from "@/lib/api"; import { sessionCookies } from "@/lib/session";
/** Liens des e-mails Supabase : confirmation, invitation, mot de passe oublié (voir docs/DEPLOIEMENT.md). */
export async function GET(req: Request) { const q = new URL(req.url).searchParams, type = q.get("type") ?? "";
  try { const s = await auth("verify", { token_hash: q.get("token_hash"), type }); return go(["recovery", "invite"].includes(type) ? "/reset" : "/account", { cookies: sessionCookies(s) }); } catch { return go("/forgot", { error: "Ce lien a expiré. Demandez-en un nouveau." }); } }
