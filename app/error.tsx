"use client";
export default function ErrorPage({ reset }: { reset: () => void }) { return <main className="wrap grid min-h-[60dvh] place-content-center justify-items-center gap-4 text-center"><h1>Service momentanément indisponible</h1><p className="text-mute">L&apos;erreur a été enregistrée. Réessayez dans un instant.</p><button className="btn" onClick={reset}>Réessayer</button></main>; }
