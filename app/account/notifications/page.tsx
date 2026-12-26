import { list } from "@/lib/api"; import { Notices } from "@/components/shell";
export default async function Page() { return <Notices back="/account/notifications" rows={await list("notifications", { order: "created_at.desc", limit: 50 })} />; }
