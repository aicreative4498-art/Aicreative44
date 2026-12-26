import "./globals.css"; import type { ReactNode } from "react"; import { lang } from "@/lib/i18n"; import { siteUrl } from "@/lib/http";
export const metadata = { metadataBase: new URL(siteUrl()), title: { default: "GROUPE SIOURI — Importation et distribution", template: "%s · GROUPE SIOURI" }, description: "Matériaux de construction, céramique, accessoires et électroménager au Maroc." };
export const viewport = { width: "device-width", initialScale: 1, themeColor: "#ffffff" };
export default async function Root({ children }: { children: ReactNode }) { const l = await lang(); return <html lang={l} dir={l === "ar" ? "rtl" : "ltr"}><body>{children}</body></html>; }
