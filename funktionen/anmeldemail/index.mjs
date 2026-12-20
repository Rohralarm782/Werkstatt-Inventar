// Neon Function „anmeldemail“ (ab 22.20.0)
// Empfängt die Webhooks send.otp und send.magic_link von Neon Auth und
// verschickt die Mail mit deutschem Text über die Resend-API.
// Keine Abhängigkeiten, kein Build-Schritt: diese Datei wird so, wie sie ist,
// als index.mjs in ein ZIP gepackt und hochgeladen.
//
// Umgebungsvariablen:
//   RESEND_API_KEY      (Secret, trägt Hauke selbst ein)
//   MAIL_FROM           (optional, Standard siehe unten)
//   NEON_AUTH_BASE_URL  (setzt Neon automatisch, für die Signaturprüfung)
//
// Antworten: 200 = verschickt (oder Ereignis ignoriert), 401 = Signatur falsch
// (Neon wiederholt nicht), 500 = Versand fehlgeschlagen (Neon versucht es bis
// zu 3-mal innerhalb von 15 Sekunden).

import crypto from "node:crypto";

const ABSENDER_STANDARD = "Teamschrauber Werkstatt <noreply@teamschrauber.de>";
const MAX_ALTER_MS = 5 * 60 * 1000;

// ---------- Signatur prüfen (nach neon.com/docs/auth/guides/webhooks) ----------

let jwksCache = null; // { zeit, keys }

async function schluesselHolen(kid, neuLaden) {
  if (!jwksCache || neuLaden || Date.now() - jwksCache.zeit > 3600 * 1000) {
    const basis = process.env.NEON_AUTH_BASE_URL;
    if (!basis) throw new Error("NEON_AUTH_BASE_URL fehlt");
    const r = await fetch(basis + "/.well-known/jwks.json");
    if (!r.ok) throw new Error("JWKS nicht abrufbar: " + r.status);
    const j = await r.json();
    jwksCache = { zeit: Date.now(), keys: j.keys || [] };
  }
  return jwksCache.keys.find((k) => k.kid === kid) || null;
}

export async function signaturPruefen(rohText, kopf, jetzt = Date.now(), holen = schluesselHolen) {
  const signatur = kopf.get("neon-better-auth-signature");
  const kid = kopf.get("neon-better-auth-signature-kid");
  const zeit = kopf.get("neon-better-auth-timestamp");
  if (!signatur || !kid || !zeit) throw new Error("Neon-Better-Auth-Kopfzeilen fehlen");

  const alter = jetzt - parseInt(zeit, 10);
  if (!Number.isFinite(alter) || alter > MAX_ALTER_MS || alter < -MAX_ALTER_MS) {
    throw new Error("Zeitstempel zu alt oder ungültig");
  }

  let jwk = await holen(kid, false);
  if (!jwk) jwk = await holen(kid, true); // Schlüssel gewechselt
  if (!jwk) throw new Error("Schlüssel " + kid + " unbekannt");
  const oeffentlich = crypto.createPublicKey({ key: jwk, format: "jwk" });

  const teile = signatur.split(".");
  if (teile.length !== 3 || teile[1] !== "") throw new Error("Signatur nicht im Format header..signatur");
  const [kopfB64, , sigB64] = teile;

  const inhaltB64 = Buffer.from(rohText, "utf8").toString("base64url");
  const signiert = Buffer.from(zeit + "." + inhaltB64, "utf8").toString("base64url");
  const eingabe = kopfB64 + "." + signiert;

  const ok = crypto.verify(null, Buffer.from(eingabe), oeffentlich, Buffer.from(sigB64, "base64url"));
  if (!ok) throw new Error("Signatur ungültig");
  return JSON.parse(rohText);
}

// ---------- Texte ----------

function esc(s) {
  return String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

function minutenBis(ablauf, jetzt) {
  const t = Date.parse(ablauf || "");
  if (!Number.isFinite(t)) return null;
  return Math.max(1, Math.round((t - jetzt) / 60000));
}

function gueltigSatz(min, wort, nurEinmal) {
  const dauer = min == null ? "nur kurze Zeit" : min === 1 ? "1 Minute" : min + " Minuten";
  return "Der " + wort + " gilt " + dauer + (nurEinmal ? " und funktioniert nur einmal." : ".");
}

const ARTEN = {
  "sign-in": {
    betreff: (c) => "Dein Anmeldecode: " + c,
    betreffLink: "Dein Anmeldelink für die Werkstatt-App",
    satz: "dein Code für die Anmeldung in der Werkstatt-App:",
    satzLink: "mit diesem Link meldest du dich in der Werkstatt-App an:",
    knopf: "Jetzt anmelden",
    nurEinmal: true,
    ignorieren: "Nicht angefordert? Dann einfach ignorieren, ohne den Code kommt niemand in dein Konto.",
    ignorierenLink: "Nicht angefordert? Dann einfach ignorieren, ohne den Link kommt niemand in dein Konto.",
  },
  "email-verification": {
    betreff: (c) => "Bestätige deine E-Mail-Adresse: " + c,
    betreffLink: "Bestätige deine E-Mail-Adresse",
    satz: "mit diesem Code bestätigst du deine E-Mail-Adresse in der Werkstatt-App:",
    satzLink: "mit diesem Link bestätigst du deine E-Mail-Adresse in der Werkstatt-App:",
    knopf: "Bestätigen",
    nurEinmal: false,
    ignorieren: "Nicht angefordert? Einfach ignorieren.",
    ignorierenLink: "Nicht angefordert? Einfach ignorieren.",
  },
  "forget-password": {
    betreff: (c) => "Code zum Zurücksetzen deines Passworts: " + c,
    betreffLink: "Neues Passwort für die Werkstatt-App",
    satz: "mit diesem Code legst du ein neues Passwort für die Werkstatt-App fest:",
    satzLink: "mit diesem Link legst du ein neues Passwort für die Werkstatt-App fest:",
    knopf: "Neues Passwort festlegen",
    nurEinmal: false,
    ignorieren: "Nicht angefordert? Einfach ignorieren, dein bisheriges Passwort bleibt gültig.",
    ignorierenLink: "Nicht angefordert? Einfach ignorieren, dein bisheriges Passwort bleibt gültig.",
  },
};

const FUSS = "Diese Mail wurde automatisch verschickt, Antworten kommen nicht an.";

function htmlRahmen(inhalt) {
  return (
    '<!DOCTYPE html><html lang="de"><head><meta charset="utf-8"></head>' +
    '<body style="margin:0;padding:24px;background:#f4f5f7;font-family:Arial,Helvetica,sans-serif;color:#1d2330;">' +
    '<div style="max-width:480px;margin:0 auto;background:#ffffff;border-radius:8px;padding:28px;">' +
    inhalt +
    '<p style="margin:28px 0 0;font-size:12px;color:#7a8191;">' + esc(FUSS) + "</p>" +
    "</div></body></html>"
  );
}

// Baut { betreff, text, html } oder null, wenn das Ereignis keine Mail braucht.
export function mailBauen(ereignis, jetzt = Date.now()) {
  const d = ereignis.event_data || {};
  const name = (ereignis.user && ereignis.user.name ? String(ereignis.user.name).trim() : "");
  const anrede = name ? "Hallo " + name + "," : "Hallo,";

  if (ereignis.event_type === "send.otp") {
    if (d.delivery_preference === "sms" || d.otp_type === "phone-number") return null;
    const a = ARTEN[d.otp_type] || ARTEN["sign-in"];
    const code = String(d.otp_code || "");
    if (!/^[0-9A-Za-z]{4,12}$/.test(code)) throw new Error("Code fehlt oder ungültig");
    const gilt = gueltigSatz(minutenBis(d.expires_at, jetzt), "Code", a.nurEinmal);
    const text = [anrede, a.satz, "", code, "", gilt, a.ignorieren, "", "--", FUSS].join("\n");
    const html = htmlRahmen(
      '<p style="margin:0 0 12px;">' + esc(anrede) + "</p>" +
      '<p style="margin:0 0 16px;">' + esc(a.satz) + "</p>" +
      '<p style="margin:0 0 16px;font-size:32px;font-weight:bold;letter-spacing:6px;">' + esc(code) + "</p>" +
      '<p style="margin:0 0 12px;">' + esc(gilt) + "</p>" +
      '<p style="margin:0;color:#4a5161;">' + esc(a.ignorieren) + "</p>"
    );
    return { betreff: a.betreff(code), text, html };
  }

  if (ereignis.event_type === "send.magic_link") {
    const a = ARTEN[d.link_type] || ARTEN["sign-in"];
    const link = String(d.link_url || "");
    if (!/^https:\/\//.test(link)) throw new Error("Link fehlt oder ist kein https");
    const gilt = gueltigSatz(minutenBis(d.expires_at, jetzt), "Link", a.nurEinmal);
    const text = [anrede, a.satzLink, "", link, "", gilt, a.ignorierenLink, "", "--", FUSS].join("\n");
    const html = htmlRahmen(
      '<p style="margin:0 0 12px;">' + esc(anrede) + "</p>" +
      '<p style="margin:0 0 20px;">' + esc(a.satzLink) + "</p>" +
      '<p style="margin:0 0 20px;"><a href="' + esc(link) + '" style="display:inline-block;background:#1d4ed8;color:#ffffff;text-decoration:none;padding:12px 20px;border-radius:6px;font-weight:bold;">' + esc(a.knopf) + "</a></p>" +
      '<p style="margin:0 0 12px;">' + esc(gilt) + "</p>" +
      '<p style="margin:0;color:#4a5161;">' + esc(a.ignorierenLink) + "</p>"
    );
    return { betreff: a.betreffLink, text, html };
  }

  return null;
}

// ---------- Versand über Resend ----------

async function resendSchicken(an, mail, eventId) {
  const key = process.env.RESEND_API_KEY;
  if (!key) throw new Error("RESEND_API_KEY ist nicht eingetragen");
  const r = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: "Bearer " + key,
      "Content-Type": "application/json",
      // Neon wiederholt mit derselben event_id: Resend verschickt dann nicht doppelt.
      ...(eventId ? { "Idempotency-Key": "neon-" + eventId } : {}),
    },
    body: JSON.stringify({
      from: process.env.MAIL_FROM || ABSENDER_STANDARD,
      to: [an],
      subject: mail.betreff,
      text: mail.text,
      html: mail.html,
    }),
  });
  if (!r.ok) {
    const t = await r.text().catch(() => "");
    throw new Error("Resend " + r.status + ": " + t.slice(0, 300));
  }
}

// ---------- Eingang ----------

export default {
  async fetch(request) {
    if (request.method === "GET") return new Response("anmeldemail bereit", { status: 200 });
    if (request.method !== "POST") return new Response("Nur POST", { status: 405 });

    const roh = await request.text();
    let ereignis;
    try {
      ereignis = await signaturPruefen(roh, request.headers);
    } catch (e) {
      console.error("Abgelehnt:", e.message);
      return new Response("Ungültige Signatur", { status: 401 });
    }

    let mail;
    try {
      mail = mailBauen(ereignis);
    } catch (e) {
      console.error("Ereignis unbrauchbar:", ereignis.event_type, e.message);
      return new Response("Ereignis unbrauchbar", { status: 400 });
    }
    if (!mail) return new Response(null, { status: 200 });

    const an = ereignis.user && ereignis.user.email;
    if (!an) {
      console.error("Keine Empfängeradresse:", ereignis.event_id);
      return new Response("Keine Adresse", { status: 400 });
    }

    try {
      await resendSchicken(an, mail, ereignis.event_id);
    } catch (e) {
      console.error("Versand fehlgeschlagen:", ereignis.event_id, e.message);
      return new Response("Versand fehlgeschlagen", { status: 500 });
    }
    console.log("Verschickt:", ereignis.event_type, (ereignis.event_data || {}).otp_type || (ereignis.event_data || {}).link_type, ereignis.event_id);
    return new Response(null, { status: 200 });
  },
};
