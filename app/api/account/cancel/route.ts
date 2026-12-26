import { go, handler } from "@/lib/http"; import { rpc } from "@/lib/api";
export const POST = handler(async (f) => { await rpc("cancel_order", { p_order: f.order_id, p_reason: f.reason }); return go(`/account/orders/${encodeURIComponent(f.order_id)}`, { ok: "Commande annulée" }); });
