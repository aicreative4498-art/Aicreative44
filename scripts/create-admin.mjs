// Creates the first Super Administrator. Refuses if one already exists. The person chooses their own password from the e-mail.
// Usage: node --env-file=.env.local scripts/create-admin.mjs "Full name" email@company.ma
const [, , name, email] = process.argv; const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!name || !email || !url || !key) { console.error("Usage: node --env-file=.env.local scripts/create-admin.mjs \"Full name\" email"); process.exit(1); }
const post = async (path, body) => { const r = await fetch(url + path, { method: "POST", headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" }, body: JSON.stringify(body) }); const t = await r.text(); if (!r.ok) throw new Error(`${path} → ${r.status} ${t}`); return t; };
try { await post("/auth/v1/invite", { email, data: { full_name: name, account: "staff" } }); } catch (e) { if (!String(e).includes("422")) throw e; console.log("Account already exists, granting the role."); }
await post("/rest/v1/rpc/bootstrap_super_admin", { p_email: email }); console.log(`${email} is now Super Administrator.`);
