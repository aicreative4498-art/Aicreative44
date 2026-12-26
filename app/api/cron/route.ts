import { list, rpc, updateService } from "@/lib/api"; import { mailReady, send, smsReady } from "@/lib/notify"; import { report } from "@/lib/http";
export const maxDuration = 60;
/** Tâche planifiée : rappels d'échéance, puis envoi des messages en attente pour les canaux configurés. */
export async function GET(req: Request) {
  if (!process.env.CRON_SECRET || req.headers.get("authorization") !== `Bearer ${process.env.CRON_SECRET}`) return new Response("Forbidden", { status: 403 });
  const reminders = await rpc<number>("send_due_reminders", {}, { service: true }); const channels = [mailReady() && "email", smsReady() && "sms"].filter(Boolean); let sent = 0, failed = 0;
  if (channels.length) for (const m of await list("notification_outbox", { where: { status: "eq.queued", channel: `in.(${channels.join(",")})` }, order: "id", limit: 50 }, { service: true })) {
    try { await send(m); await updateService("notification_outbox", m.id, { status: "sent", sent_at: new Date().toISOString(), attempts: m.attempts + 1 }); sent++; } catch (e) { failed++; await updateService("notification_outbox", m.id, { status: m.attempts >= 4 ? "failed" : "queued", attempts: m.attempts + 1, last_error: String(e).slice(0, 300) }); await report(e, "outbox"); } }
  return Response.json({ reminders, sent, failed, channels }); }
