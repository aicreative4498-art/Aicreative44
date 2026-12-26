import { go, handler } from "@/lib/http"; import { auth } from "@/lib/api"; import { clearSession } from "@/lib/session";
export const POST = handler(async () => { await auth("logout?scope=local").catch(() => {}); return go("/", { cookies: clearSession() }); });
