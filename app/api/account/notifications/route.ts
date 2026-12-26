import { go, handler, safePath } from "@/lib/http"; import { rpc } from "@/lib/api";
export const POST = handler(async (f) => { await rpc("mark_notifications_read"); return go(safePath(f.back, "/account/notifications")); });
