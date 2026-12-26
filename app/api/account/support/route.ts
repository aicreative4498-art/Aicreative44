import { go, handler } from "@/lib/http"; import { rpc } from "@/lib/api";
export const POST = handler(async (f) => { await rpc("create_support_request", { p: { subject: f.subject, message: f.message } }); return go("/account/support", { ok: "Message envoyé. Nous vous répondrons rapidement." }); });
