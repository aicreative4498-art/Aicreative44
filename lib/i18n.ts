import { cookies } from "next/headers";
import { cache } from "react";
import { dict } from "./dict";
export type Lang = "fr" | "ar" | "en";
export const lang = cache(async (): Promise<Lang> => { const l = (await cookies()).get("lang")?.value; return l === "ar" || l === "en" ? l : "fr"; });
/** La clé est le texte français. Sans traduction, le français s'affiche. */
export const translate = (l: Lang, s: string) => (l === "fr" ? s : dict[s]?.[l === "ar" ? 0 : 1] || s);
export async function i18n() { const l = await lang(); return { lang: l, t: (s: string) => translate(l, s), pick: (r: any, k: string): string => r?.[`${k}_${l}`] || r?.[`${k}_fr`] || r?.[k] || "" }; }
