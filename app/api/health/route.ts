import { list } from "@/lib/api";
export const dynamic = "force-dynamic";
export async function GET() { try { await list("vat_rates", { limit: 1 }); return Response.json({ ok: true }); } catch { return Response.json({ ok: false }, { status: 503 }); } }
