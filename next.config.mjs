const supabase = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const cmi = process.env.CMI_GATEWAY_URL ? new URL(process.env.CMI_GATEWAY_URL).origin : "";
const csp = ["default-src 'self'", `img-src 'self' data: ${supabase}`, "script-src 'self' 'unsafe-inline'" + (process.env.NODE_ENV === "development" ? " 'unsafe-eval'" : ""), "style-src 'self' 'unsafe-inline'", "font-src 'self'", "connect-src 'self'", "frame-ancestors 'none'", "base-uri 'self'", `form-action 'self' ${cmi}`].join("; ");
export default {
  poweredByHeader: false,
  outputFileTracingIncludes: { "/api/**": ["./public/logo.png"] },
  async headers() {
    return [{ source: "/:path*", headers: [{ key: "Content-Security-Policy", value: csp }, { key: "X-Content-Type-Options", value: "nosniff" }, { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
      { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" }, { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" }] }];
  },
};
