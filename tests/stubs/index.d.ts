// Types minimaux pour vérifier le code hors ligne. Avec npm install, « npm run typecheck » utilise les vrais types.
declare namespace JSX { type Element = any; interface ElementChildrenAttribute { children: {} } interface IntrinsicElements { [k: string]: any } interface IntrinsicAttributes { key?: any } type ElementType = any }
declare module "react" { export type ReactNode = any; export function cache<T>(f: T): T; const R: any; export default R; }
declare module "react/jsx-runtime" { export const jsx: any, jsxs: any, Fragment: any; export { JSX }; }
declare module "next/link" { const L: (p: { href: string; children?: any; [k: string]: any }) => any; export default L; }
declare module "next/navigation" { export function redirect(p: string): never; export function notFound(): never; }
declare module "next/headers" { export function cookies(): Promise<{ get(n: string): { value: string } | undefined }>; export function headers(): Promise<Headers>; }
declare module "next/server" { export type NextRequest = Request & { cookies: any; nextUrl: any }; export class NextResponse extends Response { cookies: any; static next(o?: any): NextResponse; static redirect(u: any): NextResponse; } }
declare module "*.css" {}
