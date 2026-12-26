import Link from "next/link";
import type { ReactNode } from "react";
import { cookies } from "next/headers";
import { i18n } from "@/lib/i18n";
import { UNIT, tone } from "@/lib/labels";

export const Flash = async () => {
  const raw = (await cookies()).get("flash")?.value; if (!raw) return null; const { t } = await i18n(); let f: any; try { f = JSON.parse(raw); } catch { return null; }
  return <div role="status" className={`mb-5 rounded-md border-s-4 px-4 py-3 text-sm ${f.k === "error" ? "border-brick bg-[#fbefee]" : "border-[#2f7d4f] bg-[#edf6f0]"}`}>{t(String(f.m))}{f.d ? <span className="text-mute"> ({String(f.d)})</span> : null}</div>;
};
const tones: Record<string, string> = { good: "bg-[#e4f2e9] text-[#1f6240]", bad: "bg-[#f9e6e4] text-brick", warn: "bg-[#fdf0df] text-[#87500f]", info: "bg-[#e4ecf7] text-royal" };
export const Badge = ({ s, children }: { s: string; children: ReactNode }) => <span className={`inline-block rounded px-2 py-0.5 text-xs font-medium whitespace-nowrap ${tones[tone(s)]}`}>{children}</span>;
export const Field = ({ label, hint, children, className = "" }: { label: string; hint?: string; children: ReactNode; className?: string }) => <label className={`block text-sm ${className}`}><span className="mb-1.5 block font-medium">{label}</span>{children}{hint ? <span className="mt-1 block text-xs text-mute">{hint}</span> : null}</label>;
export const Input = ({ label, hint, className, ...p }: any) => <Field label={label} hint={hint} className={className}><input className="input" {...p} /></Field>;
export const Select = ({ label, hint, className, children, ...p }: any) => <Field label={label} hint={hint} className={className}><select className="input" {...p}>{children}</select></Field>;
export const Post = ({ to, back, hidden = {}, children, ...p }: { to: string; back?: string; hidden?: Record<string, any>; children?: ReactNode; [k: string]: any }) => <form method="post" action={to} {...p}>{back ? <input type="hidden" name="back" value={back} /> : null}{Object.entries(hidden).map(([k, v]) => <input key={k} type="hidden" name={k} value={v ?? ""} />)}{children}</form>;
export const Head = ({ title, sub, children }: { title: ReactNode; sub?: ReactNode; children?: ReactNode }) => <div className="mb-6 flex flex-wrap items-end justify-between gap-3"><div className="min-w-0"><h1 className="text-2xl sm:text-3xl">{title}</h1>{sub ? <p className="mt-1 text-sm text-mute">{sub}</p> : null}</div>{children ? <div className="flex flex-wrap items-center gap-2">{children}</div> : null}</div>;
export const Panel = ({ title, children, className = "", action }: { title?: ReactNode; children: ReactNode; className?: string; action?: ReactNode }) => <section className={`panel ${className}`}>{title ? <div className="flex items-center justify-between gap-3 border-b border-line px-4 py-3"><h2 className="text-base">{title}</h2>{action}</div> : null}{children}</section>;
export const Empty = ({ children }: { children: ReactNode }) => <p className="px-4 py-10 text-center text-sm text-mute">{children}</p>;
export const Scroll = ({ children }: { children: ReactNode }) => <div className="overflow-x-auto">{children}</div>;
export const unitName = (u: string, t: (s: string) => string) => t(UNIT[u] ?? u);
export async function Pager({ n, pages, path, params }: { n: number; pages: number; path: string; params: Record<string, string | undefined> }) {
  if (pages <= 1) return null; const { t } = await i18n(); const href = (k: number) => `${path}?${new URLSearchParams(Object.entries({ ...params, page: String(k) }).filter(([, v]) => v) as any)}`;
  return <nav className="flex items-center justify-between gap-3 px-1 py-4 text-sm">{n > 1 ? <Link className="btn btn-line btn-sm" href={href(n - 1)}>{t("Précédent")}</Link> : <span />}<span className="text-mute">{t("Page")} {n} / {pages}</span>{n < pages ? <Link className="btn btn-line btn-sm" href={href(n + 1)}>{t("Suivant")}</Link> : <span />}</nav>;
}
export const Logo = ({ src = "/logo.png", className = "h-9" }: { src?: string; className?: string }) => <img src={src} alt="GROUPE SIOURI" className={`w-auto ${className}`} width={617} height={139} />;
export const Langs = async ({ back }: { back: string }) => { const { lang, t } = await i18n(); return <Post to="/api/lang" back={back} className="flex gap-1" aria-label={t("Langue")}>{(["fr", "ar", "en"] as const).map((l) => <button key={l} name="lang" value={l} aria-pressed={l === lang} className={`min-h-9 min-w-9 cursor-pointer rounded px-2 text-xs font-semibold ${l === lang ? "bg-mist text-royal" : "text-mute hover:text-ink"}`}>{l === "ar" ? "ع" : l.toUpperCase()}</button>)}</Post>; };
