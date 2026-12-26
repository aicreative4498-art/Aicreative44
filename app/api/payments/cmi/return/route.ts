import { go } from "@/lib/http";
// Page de retour du navigateur : purement informative, elle ne valide jamais un paiement.
const back = (req: Request) => (new URL(req.url).searchParams.get("ok") === "1" ? go("/account/payments", { ok: "Paiement transmis à la banque. Son statut s'affiche ci-dessous." }) : go("/account/payments", { error: "Le paiement n'a pas abouti" }));
export const POST = async (r: Request) => back(r); export const GET = async (r: Request) => back(r);
