import { report } from "./lib/http";
export const onRequestError = (e: unknown, req: { path: string }) => report(e, req.path);
