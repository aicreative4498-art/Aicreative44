import Link from "next/link"; import { list } from "@/lib/api"; import { i18n } from "@/lib/i18n"; import { Empty } from "@/components/ui";
export const metadata = { title: "Marques" };
export default async function Brands() { const [{ t }, b] = await Promise.all([i18n(), list("brands", { where: { is_active: "is.true" }, order: "name" })]);
  return <div className="wrap pt-8"><h1 className="mb-8">{t("Marques")}</h1>{b.length ? <ul className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">{b.map((x) => <li key={x.id}><Link href={`/products?brand=${x.slug}`} className="panel grid h-24 place-items-center px-3 text-center font-semibold hover:border-royal">{x.name}</Link></li>)}</ul> : <Empty>{t("Aucune marque publiée pour le moment.")}</Empty>}</div>; }
