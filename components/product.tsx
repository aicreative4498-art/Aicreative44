import Link from "next/link";
import { imageUrl } from "@/lib/api"; import { i18n } from "@/lib/i18n"; import { money } from "@/lib/format"; import { unitName } from "./ui";
export async function ProductGrid({ items }: { items: any[] }) {
  const { t, lang, pick } = await i18n();
  return <ul className="grid grid-cols-2 gap-x-4 gap-y-8 md:grid-cols-3 lg:grid-cols-4">{items.map((p) => <li key={p.id}><Link href={`/products/${p.slug}`} className="group block">
    <div className="relative aspect-square overflow-hidden rounded-md bg-mist">{p.image_path ? <img src={imageUrl(p.image_path, true)!} alt="" loading="lazy" className="size-full object-cover transition-transform duration-300 group-hover:scale-[1.03]" /> : <span className="grid size-full place-items-center text-xs text-mute">{t("Photo à venir")}</span>}{p.is_promo ? <span dir="ltr" className="absolute start-2 top-2 rounded bg-brick px-2 py-0.5 text-xs font-semibold text-white">−{Math.round((1 - p.price_ttc / p.old_price_ttc) * 100)} %</span> : null}</div>
    <p className="mt-3 text-xs text-mute">{p.brand_name ?? pick(p, "category")}</p><h3 className="mt-0.5 line-clamp-2 text-sm leading-snug font-medium group-hover:text-royal">{pick(p, "name")}</h3>
    <p className="mt-1.5 text-sm"><strong className="font-semibold tabular-nums">{p.variants > 1 ? <span className="font-normal text-mute">{t("Dès")} </span> : null}{money(p.price_ttc, lang)}</strong> <span className="text-xs text-mute">/ {unitName(p.unit, t)}</span>{p.is_promo ? <s className="ms-2 text-xs text-mute tabular-nums">{money(p.old_price_ttc, lang)}</s> : null}</p>
    <p className={`mt-1 text-xs ${p.in_stock ? "text-[#1f6240]" : "text-mute"}`}>{p.in_stock ? t("En stock") : t("Rupture de stock")}</p></Link></li>)}</ul>;
}
