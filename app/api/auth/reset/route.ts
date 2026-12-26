import { go, handler } from "@/lib/http"; import { ApiError, auth } from "@/lib/api";
export const POST = handler(async (f) => { if ((f.password ?? "").length < 10) throw new ApiError("Le mot de passe doit contenir au moins 10 caractères"); await auth("user", { password: f.password }, { method: "PUT" }); return go("/login", { ok: "Mot de passe modifié" }); });
