import { notFound, redirect } from "next/navigation"; import { me } from "./api";
/** Confort d'affichage seulement : la base refuse de toute façon ce que l'utilisateur n'a pas le droit de lire. */
export async function guard(...perms: string[]) { const u = await me(); if (!u) redirect("/login?next=/admin"); if (!u.is_staff) redirect("/account"); if (perms.length && !perms.some((p) => u.permissions.includes(p))) notFound(); return { ...u, can: (p: string) => u.permissions.includes(p) }; }
export const uuid = (s?: string) => (s && /^[0-9a-f-]{36}$/.test(s) ? s : undefined);
