import { ApiError, me, rpc } from "@/lib/api"; import { documentPdf } from "@/lib/pdf"; import { report } from "@/lib/http";
const SOURCE: Record<string, string> = { invoice: "invoice", order: "order", exit: "exit", delivery: "exit", payment: "payment", return: "return", purchase: "purchase" };
export async function GET(req: Request, { params }: { params: Promise<{ type: string; id: string }> }) {
  const { type, id } = await params; if (!SOURCE[type] || !/^[0-9a-f-]{36}$/.test(id)) return new Response("Introuvable", { status: 404 }); if (!(await me())) return new Response("Connexion requise", { status: 401 });
  try { const d = await rpc("document", { p_type: SOURCE[type], p_id: id }); if (!d) return new Response("Introuvable", { status: 404 }); const { name, bytes } = await documentPdf(type, d);
    return new Response(bytes as unknown as BodyInit, { headers: { "Content-Type": "application/pdf", "Content-Disposition": `${new URL(req.url).searchParams.has("view") ? "inline" : "attachment"}; filename="${name.replace(/[^\w.-]/g, "_")}"`, "Cache-Control": "private, no-store" } }); }
  catch (e) { if (e instanceof ApiError) return new Response("Introuvable", { status: 404 }); await report(e, "pdf"); return new Response("Erreur", { status: 500 }); } }
