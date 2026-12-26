import { ACCESS, REFRESH } from "./api"; import { cookie } from "./http";
export const sessionCookies = (s: { access_token: string; refresh_token: string; expires_in: number }) => [cookie(ACCESS, s.access_token, s.expires_in), cookie(REFRESH, s.refresh_token, 2592000)];
export const clearSession = () => [cookie(ACCESS, "", 0), cookie(REFRESH, "", 0)];
