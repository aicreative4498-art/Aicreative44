import { go, handler } from "@/lib/http"; import { ApiError, auth, me, rpc } from "@/lib/api";
/** Crée le compte d'un employé puis lui donne son rôle. Le droit est vérifié avant d'utiliser la clé serveur. */
export const POST = handler(async (f) => { if (!(await me())?.group_permissions.includes("users.manage")) throw new ApiError("Action non autorisée"); const email = f.email.trim().toLowerCase();
  let invited = true; try { await auth("invite", { email, data: { full_name: f.full_name, account: "staff" } }, { service: true }); } catch (e) { if (e instanceof ApiError && e.status === 422) invited = false; else throw e; }
  const [kind, id] = (f.scope || "").split(":"); await rpc("assign_role", { p_email: email, p_role: f.role, p_branch: kind === "b" ? id : null, p_subsidiary: kind === "s" ? id : null }); return go("/admin/users", { ok: invited ? "Invitation envoyée et rôle attribué" : "Rôle attribué au compte existant" }); });
