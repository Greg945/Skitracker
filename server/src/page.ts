/**
 * Seite hinter dem Einladungslink. Die Daten stehen hinter dem „#“ und bleiben im Browser;
 * die Seite reicht sie nur an die App weiter. Keine fremden Inhalte, keine Cookies.
 */
const script = `
const data = location.hash.slice(1);
const ok = /^1\\.[\\w-]{22}\\.[\\w-]{43}\\.[\\w-]{22}$/.test(data);
document.getElementById(ok ? "valid" : "invalid").hidden = false;
if (ok) {
  document.getElementById("open").href = "skitracker://join#" + data;
  document.getElementById("copy").onclick = async (e) => {
    try { await navigator.clipboard.writeText(location.href); e.target.textContent = "Kopiert"; }
    catch { e.target.textContent = "Bitte die Adresse oben kopieren"; }
  };
}`;

const style = `
:root{--ink:#14182e;--blue:#3a5bf0;--violet:#7a5cff;--mint:#b9f5dc;--page:#eef1ff}
*{box-sizing:border-box}
body{margin:0;min-height:100svh;display:grid;place-items:center;padding:24px;background:var(--page);color:var(--ink);
font:600 17px/1.45 -apple-system,system-ui,Roboto,sans-serif}
main{width:100%;max-width:400px;background:#fff;border:3px solid var(--ink);border-radius:28px;padding:28px;box-shadow:6px 6px 0 var(--ink)}
svg{display:block;width:100%;height:auto;margin-bottom:20px}
h1{margin:0 0 8px;font-size:30px;line-height:1.1;font-weight:900;letter-spacing:-.02em}
p{margin:0 0 20px;color:#4a5070}
a,button{display:block;width:100%;min-height:52px;border:3px solid var(--ink);border-radius:16px;font:inherit;font-weight:800;text-align:center;cursor:pointer}
a{padding:12px;background:var(--blue);color:#fff;text-decoration:none;box-shadow:4px 4px 0 var(--ink);margin-bottom:16px}
a:active{transform:translate(3px,3px);box-shadow:1px 1px 0 var(--ink)}
button{background:var(--mint);color:var(--ink)}
small{display:block;margin-top:20px;font-weight:500;font-size:14px;color:#4a5070}
[hidden]{display:none}`;

const html = `<!doctype html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><meta name="referrer" content="no-referrer">
<title>Freundschaftseinladung für Skitracker</title>
<meta property="og:title" content="Freundschaftseinladung für Skitracker">
<meta property="og:description" content="Öffne den Link auf dem Handy, auf dem Skitracker installiert ist.">
<style>${style}</style></head><body><main>
<svg viewBox="0 0 320 120" aria-hidden="true"><path d="M4 116 96 24l34 36 42-50 144 106Z" fill="#7a5cff" stroke="#14182e" stroke-width="4" stroke-linejoin="round"/>
<path d="m172 10-26 31 14 9 14-10 16 12 13-13Z" fill="#fff" stroke="#14182e" stroke-width="4" stroke-linejoin="round"/>
<circle cx="86" cy="84" r="15" fill="#b9f5dc" stroke="#14182e" stroke-width="4"/><circle cx="214" cy="78" r="15" fill="#3a5bf0" stroke="#14182e" stroke-width="4"/></svg>
<section id="valid" hidden><h1>Werdet Freunde</h1>
<p>Danach seht ihr euch gegenseitig live auf der Pistenkarte.</p>
<a id="open" href="#">In Skitracker öffnen</a>
<button id="copy" type="button">Link kopieren</button>
<small>Passiert nichts? Kopiere den Link und füge ihn in der App ein: Profil → Freunde → „Einladung einfügen“. Er gilt 24 Stunden und nur für eine Person.</small></section>
<section id="invalid" hidden><h1>Link unvollständig</h1><p>Lass dir die Einladung noch einmal schicken und öffne den ganzen Link.</p></section>
<noscript><p>Bitte JavaScript einschalten oder den Link in der App einfügen.</p></noscript>
</main><script>${script}</script></body></html>`;

async function hash(text: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return `'sha256-${new Uint8Array(d).toBase64()}'`;
}

export async function invitePage(): Promise<Response> {
  return new Response(html, {
    headers: {
      "content-type": "text/html; charset=utf-8",
      "content-security-policy":
        `default-src 'none'; script-src ${await hash(script)}; style-src ${await hash(style)}; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
      "referrer-policy": "no-referrer",
      "x-content-type-options": "nosniff",
      "cache-control": "public, max-age=300",
    },
  });
}
