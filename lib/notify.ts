import { NOTICE } from "./labels"; import { translate, type Lang } from "./i18n"; import { siteUrl } from "./http";
export const mailReady = () => Boolean(process.env.RESEND_API_KEY && process.env.MAIL_FROM), smsReady = () => Boolean(process.env.SMS_WEBHOOK_URL);
const h = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
/** Envoie un message de la file. Lève une erreur en cas d'échec ; ne simule jamais un envoi. */
export async function send(m: { channel: string; recipient: string; kind: string; ref: string | null; locale: Lang }) {
  const subject = `${translate(m.locale, NOTICE[m.kind] ?? m.kind)}${m.ref ? ` — ${m.ref}` : ""}`, url = `${siteUrl()}/account`; let r: Response;
  if (m.channel === "email") r = await fetch("https://api.resend.com/emails", { method: "POST", headers: { Authorization: `Bearer ${process.env.RESEND_API_KEY}`, "Content-Type": "application/json" }, body: JSON.stringify({ from: process.env.MAIL_FROM, to: [m.recipient], subject, html: `<div dir="${m.locale === "ar" ? "rtl" : "ltr"}" style="font-family:sans-serif;color:#14171f"><p style="font-size:18px;font-weight:600">${h(subject)}</p><p><a href="${url}" style="color:#1e4989">${translate(m.locale, "Mon compte")}</a></p><p style="color:#5b6472">GROUPE SIOURI</p></div>` }) });
  else r = await fetch(process.env.SMS_WEBHOOK_URL!, { method: "POST", headers: { Authorization: `Bearer ${process.env.SMS_WEBHOOK_TOKEN ?? ""}`, "Content-Type": "application/json" }, body: JSON.stringify({ to: m.recipient, text: `GROUPE SIOURI : ${subject}` }) });
  if (!r.ok) throw new Error(`${m.channel} ${r.status} ${(await r.text()).slice(0, 200)}`);
}
