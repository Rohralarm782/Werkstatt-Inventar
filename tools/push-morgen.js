/* tools/push-morgen.js — Morgenlauf für die Benachrichtigungen (ab 20.2.0).
   Läuft über GitHub Actions (.github/workflows/push-morgen.yml) alle 30 Minuten
   zwischen 7 und 18:30 Uhr (Berlin), angestoßen von cron-job.org über einen
   …/dispatches-Aufruf (ab 20.5.0). Schickt jedem, dessen Uhrzeit (07:00–18:00)
   erreicht ist, höchstens eine Nachricht pro Standort und Tag.

   Damit App und Nachricht nie unterschiedlich rechnen, lädt der Lauf den Code
   der App selbst (js/core.js … js/push.js) in eine abgeschottete Umgebung,
   meldet sich mit einer kurzen Sitzung (15 Minuten, push_sitzung) für die
   jeweilige Person an und lädt über die Data API genau das, was sie in der App
   sieht. Puffer, Werktage, Fehlteile und Bestellliste kommen so aus denselben
   Funktionen wie in der App.

   Ab 21.13.0 außerdem bei jedem Lauf: nicht bestätigte Sportler-Tickets nach
   5 Tagen verfallen lassen (tickets_verfallen) und Sportlern Bescheid geben,
   wenn ihr Ticket erledigt oder verfallen ist (push_fahrer_faellig). Die
   Morgen-Nachricht der Werkstatt nennt „zu bestätigen“.

   Ab 22.2.0 außerdem: gelöschte und abgelaufene Fotos im Foto-Speicher
   entfernen (medien_loeschliste/medien_entfernt; die Lösch-Links signiert
   die Datenbank, der Lauf braucht keine eigenen Speicher-Zugangsdaten).

   Ab 22.15.0 außerdem bei jedem Lauf: Mechaniker bekommen Bescheid, wenn
   ihnen ein Ticket angeboten wird (push_anfrage_faellig), einmal je Anfrage.

   Ab 22.17.0 außerdem bei jedem Lauf: Werkstatt-Manager des Entleihers
   bekommen zwei Tage vor dem Rückgabewunsch einer Leihe Bescheid
   (push_leihe_faellig), Gesamt-Admins bei einer neu angemeldeten Werkstatt
   (push_org_neu_faellig), jeweils einmal.

   Ab 22.5.0 außerdem einmal am Tag: Verbrauch des Neon-Projekts (Rechenzeit,
   Datenübertragung) über die Neon-API holen und in die Datenbank eintragen
   (verbrauch_eintragen). Daraus zeigt die App dem Gesamt-Admin die Auslastung
   und Werkstatt-Managern ab 60 % einen Spendenhinweis.

   Umgebung:
     NEON_DATABASE_URL   Verbindung zur Neon-Datenbank (GitHub-Secret)
     NEON_API_KEY        Neon-API-Schlüssel nur zum Lesen des Verbrauchs (GitHub-Secret, ab 22.5.0;
                         fehlt er, wird der Schritt übersprungen)
     NEON_PROJECT_ID     Neon-Projekt (Standard: crimson-rice-77131931)
     VAPID_PRIVATE_KEY   privater Push-Schlüssel (GitHub-Secret)
     TZ=Europe/Berlin    (setzt der Workflow) — „heute“ wie in der App
   Zum Testen:
     PUSH_TROCKEN=1      nichts senden und nichts als erledigt markieren, nur anzeigen
     PUSH_TEST_NAME=…    sofort an diese Person senden (alle ihre Standorte), unabhängig
                         von Uhrzeit und „heute schon gesendet“; markiert nichts
     PUSH_JETZT="2026-10-09 07:30"   Uhrzeit (Berlin) vorgeben
   Abhängigkeiten (installiert der Workflow): pg, web-push */
"use strict";

const fs = require("fs");
const path = require("path");
const vm = require("vm");

const WURZEL = path.join(__dirname, "..");
const APP_URL = process.env.APP_URL || "https://app.teamschrauber.de/";
// Reihenfolge wie in index.html, ohne lib/zxing.min.js (Scanner/Etiketten) und start.js (Programmstart)
const APP_DATEIEN = ["core", "tickets", "lager", "etiketten", "inventur", "inventar", "verwaltung", "scanner", "aktionen", "konto", "merkmale", "push"]
  .map(n => path.join(WURZEL, "js", n + ".js"));
const MAX_TICKETS = 4, MAX_BESTELLEN = 3;
const TROCKEN = process.env.PUSH_TROCKEN === "1";
const TEST_NAME = (process.env.PUSH_TEST_NAME || "").trim();

/* ---------- Zeit in Berlin ---------- */
function berlinJetzt(){
  if(process.env.PUSH_JETZT){
    const m = /^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2})/.exec(process.env.PUSH_JETZT);
    if(!m) throw new Error("PUSH_JETZT bitte als JJJJ-MM-TT HH:MM");
    return { tag:m[1], uhr:m[2], ts:m[1] + " " + m[2] + ":00" };
  }
  const t = {};
  new Intl.DateTimeFormat("en-GB", { timeZone:"Europe/Berlin", year:"numeric", month:"2-digit", day:"2-digit", hour:"2-digit", minute:"2-digit", hourCycle:"h23" })
    .formatToParts(new Date()).forEach(p => t[p.type] = p.value);
  const tag = t.year + "-" + t.month + "-" + t.day, uhr = t.hour + ":" + t.minute;
  return { tag, uhr, ts:tag + " " + uhr + ":00" };
}

/* ---------- Die App ohne Browser ---------- */
/** Platzhalter für alles aus dem Browser, was beim Laden angefasst wird (document, Elemente …). */
function attrappe(){
  const f = function(){};
  return new Proxy(f, {
    get(z, k){
      if(k === Symbol.toPrimitive) return () => "";
      if(k === "then") return undefined;      // kein Promise vortäuschen
      if(k === "length") return 0;
      return attrappe();
    },
    set(){ return true; },
    apply(){ return attrappe(); },
    construct(){ return attrappe(); },
    has(){ return true; }
  });
}
function speicher(){
  const m = new Map();
  return { getItem:k => m.has(k) ? m.get(k) : null, setItem:(k, v) => m.set(k, String(v)), removeItem:k => m.delete(k), clear:() => m.clear() };
}
let quellen = null;
function neueApp(){
  if(!quellen) quellen = APP_DATEIEN.map(f => ({ f, code:fs.readFileSync(f, "utf8") }));
  // Wie aus der App: mit Origin der Seite (Neon Auth kann Anfragen ohne Herkunft ablehnen)
  const herkunft = new URL(APP_URL).origin;
  const appFetch = (url, opt) => {
    opt = Object.assign({}, opt || {});
    const h = new Headers(opt.headers || {});
    if(!h.has("Origin")) h.set("Origin", herkunft);
    opt.headers = h;
    return fetch(url, opt);
  };
  const kontext = {
    console, fetch:appFetch, URL, URLSearchParams, Headers, Request, Response, AbortController,
    setTimeout, clearTimeout, setInterval, clearInterval, atob, btoa, crypto:globalThis.crypto,
    TextEncoder, TextDecoder, structuredClone,
    document:attrappe(), history:attrappe(), NodeFilter:attrappe(), MutationObserver:attrappe(),
    localStorage:speicher(), sessionStorage:speicher(),
    navigator:{ userAgent:"push-morgen (node)", maxTouchPoints:0 },
    location:{ search:"", pathname:"/", protocol:"https:", origin:"https://push-morgen.invalid", href:"https://push-morgen.invalid/" },
    addEventListener(){}, removeEventListener(){}, matchMedia:() => ({ matches:false }),
    isSecureContext:true
  };
  kontext.window = kontext; kontext.self = kontext; kontext.globalThis = kontext;
  vm.createContext(kontext);
  quellen.forEach(q => vm.runInContext(q.code, kontext, { filename:q.f }));
  return kontext;
}
/* Wird in der App-Umgebung ausgeführt: dieselben Funktionen wie in der App. */
const AUSWERTUNG = String(function morgenAuswertung(opt){
  const ich = bearbeiter;
  let liste = offeneTickets();
  if(!opt.alle_tickets) liste = liste.filter(t => t.status === "offen" || (t.status === "angenommen" && t.uebernommen_von === ich));
  const dringend = [], bald = [];
  sortiert(liste).forEach(t => {
    if(t.naechstmoeglich){ dringend.push({ t, p:null }); return; }
    const p = puffer(t);
    if(p === null) return;
    if(p <= 0) dringend.push({ t, p });
    else if(p <= 2) bald.push({ t, p });
  });
  const re = kuerzelRegex();
  const ohneKuerzel = s => { if(!re) return s; re.lastIndex = 0; return String(s).replace(re, "$1$2"); };
  const zeile = x => {
    const t = x.t, was = t.rad_id ? radName(t.rad_id) : (tStuecke(t)[0] || "");   // Rad: Bezeichnung statt Nummer (ab 21.11.1)
    let problem = String(t.problem || "").split("\n")[0].trim();
    // Offene Arbeitsschritte mitnennen (ab 21.13.2) — die Beschreibung zeigt
    // oft nur, womit das Ticket angefangen hat
    // Besteht die Beschreibung nur aus den Schritten (ab 1.0.4), nicht doppelt nennen
    const nur = nurSchritte(t), schr = offeneSchritteText(t.id, nur ? 60 : 40), max = schr ? 30 : 40;
    if(nur && schr) problem = "";
    if(problem.length > max) problem = problem.slice(0, max - 1).trim() + "…";
    const wann = x.p === null ? "sofort" : "Puffer " + String(x.p).replace("-", "−") + " T";
    return ohneKuerzel((was ? was + " · " : "") + problem + (!schr ? "" : problem ? " · offen: " + schr : schr)) + " – " + wann;
  };
  const bestellen = opt.bestellen ? bestellBedarf().filter(x => x.rest > 0).map(x => x.a.name) : [];
  // Vom Sportler gemeldet, noch nicht bestätigt (ab 21.13.0) — verfällt sonst
  const zuBestaetigen = (opt.dringend || opt.bald) ? offeneTickets().filter(unbestaetigt).length : 0;
  return {
    ich, standort_id: ICH && ICH.standort_id, rolle: ICH && ICH.rolle, rollen: ICH && ICH.rollen,
    dringend: opt.dringend ? dringend.map(zeile) : [],
    bald: opt.bald ? bald.map(zeile) : [],
    bestellen,
    zuBestaetigen
  };
});

/** Lädt die Daten so, wie die Person sie sieht, und wertet sie aus. */
async function auswerten(e, token){
  const app = neueApp();
  vm.runInContext(
    "GERAET.standort = " + Number(e.standort_id) + "; GERAET.standortName = " + JSON.stringify(e.standort_name) + "; GERAET.modus = 'handy';" +
    "SITZUNGEN = [{ token: " + JSON.stringify(token) + ", bis: new Date(Date.now() + 15 * 60000).toISOString(), konto_id: " + Number(e.konto_id) + " }];" +
    "aktivKonto = " + Number(e.konto_id) + ";" + AUSWERTUNG, app);
  await vm.runInContext("ladeAlles()", app);
  const r = vm.runInContext("morgenAuswertung(" + JSON.stringify({ dringend:e.dringend, bald:e.bald, bestellen:e.bestellen, alle_tickets:e.alle_tickets }) + ")", app);
  if(Number(r.standort_id) !== Number(e.standort_id)) throw new Error("Standort " + e.standort_name + " für " + e.konto_name + " nicht erreichbar");
  return JSON.parse(JSON.stringify(r));
}

/** Nachricht bauen; null = nichts anstehend */
function nachricht(e, r){
  const teile = [];
  if(r.dringend.length) teile.push(r.dringend.length + " dringend");
  if(r.bald.length) teile.push(r.bald.length + " bald");
  if(r.bestellen.length) teile.push(r.bestellen.length + " zu bestellen");
  if(r.zuBestaetigen) teile.push(r.zuBestaetigen + " zu bestätigen");
  if(!teile.length) return null;
  const tickets = r.dringend.concat(r.bald);
  const zeilen = tickets.slice(0, MAX_TICKETS);
  if(tickets.length > MAX_TICKETS) zeilen.push("+ " + (tickets.length - MAX_TICKETS) + " weitere");
  if(r.zuBestaetigen)
    zeilen.push("Zu bestätigen: " + r.zuBestaetigen + (r.zuBestaetigen === 1 ? " Ticket" : " Tickets") + " vom Sportler (verfällt nach 5 Tagen)");
  if(r.bestellen.length)
    zeilen.push("Bestellen: " + r.bestellen.slice(0, MAX_BESTELLEN).join(", ") + (r.bestellen.length > MAX_BESTELLEN ? " …" : ""));
  const ziel = tickets.length || r.zuBestaetigen ? "tickets" : "bestellen";
  return {
    title: (e.mehrere ? e.standort_name + ": " : "") + teile.join(" · "),
    body: zeilen.join("\n"),
    url: APP_URL + "?ziel=" + ziel + (e.mehrere ? "&standort=" + e.standort_id : ""),
    tag: "morgen-" + e.standort_id
  };
}

/** Nachricht an einen Sportler: sein Ticket ist erledigt oder verfallen (ab 21.13.0) */
function fahrerNachricht(f){
  let problem = String(f.problem || "").split("\n")[0].trim();
  if(problem.length > 60) problem = problem.slice(0, 59).trim() + "…";
  const nr = "T-" + String(f.ticket_id).padStart(4, "0");
  return f.art === "erledigt"
    ? { title:(f.mehrere ? f.standort_name + ": " : "") + "Fertig: " + (f.objekt || nr), body:problem + " – " + nr + " ist erledigt.",
        url:APP_URL + (f.mehrere ? "?standort=" + f.standort_id : ""), tag:"fertig-" + f.ticket_id }
    : { title:(f.mehrere ? f.standort_name + ": " : "") + "Ticket verfallen: " + (f.objekt || nr),
        body:problem + " – " + nr + " wurde nicht innerhalb von 5 Tagen bestätigt. Bei Bedarf neu melden oder die Werkstatt ansprechen.",
        url:APP_URL + (f.mehrere ? "?standort=" + f.standort_id : ""), tag:"fertig-" + f.ticket_id };
}

/** Nachricht an einen Mechaniker: ihm wurde ein Ticket angeboten (ab 22.15.0) */
function anfrageNachricht(f){
  let problem = String(f.problem || "").split("\n")[0].trim();
  if(problem.length > 60) problem = problem.slice(0, 59).trim() + "…";
  const nr = "T-" + String(f.ticket_id).padStart(4, "0");
  return { title:(f.mehrere ? f.standort_name + ": " : "") + "Ticket für dich: " + (f.objekt || nr),
           body:problem + " – " + (f.von ? f.von + " fragt" : "Anfrage") + ", ob du " + nr + " übernimmst. Bitte annehmen oder ablehnen.",
           url:APP_URL + "?ziel=tickets" + (f.mehrere ? "&standort=" + f.standort_id : ""), tag:"anfrage-" + f.ticket_id };
}

/** Erinnerung an den Entleiher: Rückgabe gewünscht (ab 22.17.0) */
function leiheNachricht(f){
  const heute = berlinJetzt().tag, w = String(f.wunsch || "").slice(0, 10);
  const wann = w < heute ? "war bis " : w === heute ? "heute, " : "bis ";
  const datum = w ? w.slice(8, 10) + "." + w.slice(5, 7) + "." : "";
  return { title:(f.mehrere ? f.standort_name + ": " : "") + "Rückgabe an " + f.partner,
           body:(f.was || "Geliehenes") + " – Rückgabe gewünscht " + wann + datum + " Bitte zurückbringen und in der App „Rückgabe melden“.",
           url:APP_URL + "?ziel=raeder" + (f.mehrere ? "&standort=" + f.standort_id : ""), tag:"leihe-" + f.leihe_id };
}
/** Hinweis an den Gesamt-Admin: neue Werkstatt angemeldet (ab 22.17.0) */
function orgNeuNachricht(f){
  return { title:"Neue Werkstatt: " + f.name, body:f.name + " (" + f.kuerzel + ")" + (f.kontakt_name ? ", angemeldet von " + f.kontakt_name : "") + " – im Probebetrieb.",
           url:APP_URL, tag:"org-" + f.organisation_id };
}

/* ---------- Ablauf ---------- */
async function main(){
  const jetzt = berlinJetzt();
  // Außerhalb des Fensters die Datenbank gar nicht erst wecken (bis 19:00 als Reserve für verspätete Läufe)
  if(!TEST_NAME && (jetzt.uhr < "07:00" || jetzt.uhr >= "19:00")){
    console.log("Berlin " + jetzt.tag + " " + jetzt.uhr + " — außerhalb 07:00–19:00, nichts zu tun.");
    return 0;
  }
  if(!process.env.NEON_DATABASE_URL) throw new Error("NEON_DATABASE_URL fehlt (GitHub → Settings → Secrets and variables → Actions).");
  const { Client } = require("pg");
  const webpush = require("web-push");
  const pub = (/const PUSH_PUBLIC_KEY = "([A-Za-z0-9_-]+)"/.exec(fs.readFileSync(path.join(WURZEL, "js", "push.js"), "utf8")) || [])[1];
  if(!pub) throw new Error("PUSH_PUBLIC_KEY in js/push.js nicht gefunden");
  if(!TROCKEN){
    if(!process.env.VAPID_PRIVATE_KEY) throw new Error("VAPID_PRIVATE_KEY fehlt (GitHub → Settings → Secrets and variables → Actions).");
    webpush.setVapidDetails(APP_URL, pub, process.env.VAPID_PRIVATE_KEY.trim());
  }

  const db = new Client({ connectionString:process.env.NEON_DATABASE_URL });
  await db.connect();
  let fehler = 0;
  try{
    let liste;
    if(TEST_NAME){
      // Test: alle Standorte dieser Person, egal ob Uhrzeit/Tag passen oder heute schon gesendet wurde
      liste = (await db.query(
        "select e.konto_id, k.name as konto_name, e.standort_id, st.name as standort_name, " +
        "e.dringend and push_darf(e.konto_id, e.standort_id, 'tickets') as dringend, e.bald and push_darf(e.konto_id, e.standort_id, 'tickets') as bald, " +
        "e.bestellen and push_darf(e.konto_id, e.standort_id, 'bestellen') as bestellen, e.alle_tickets, $2::date as tag, " +
        "(select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth)) from push_geraet g where g.konto_id = e.konto_id) as geraete " +
        "from push_einstellung e join konto k on k.id = e.konto_id and k.aktiv join standort st on st.id = e.standort_id and st.aktiv " +
        "where lower(k.name) = lower($1) and push_darf(e.konto_id, e.standort_id, 'tickets')",
        [TEST_NAME, jetzt.tag])).rows.filter(e => e.geraete);
      liste.forEach(e => e.mehrere = liste.filter(x => x.konto_id === e.konto_id).length > 1);
      console.log("Test an " + TEST_NAME + ": " + liste.length + " Standort(e)");
    }else{
      liste = (await db.query("select * from push_faellig($1::timestamp)", [jetzt.ts])).rows;
      console.log("Berlin " + jetzt.tag + " " + jetzt.uhr + " — dran: " + liste.length);
    }

    // Ab 21.13.0: nicht bestätigte Sportler-Tickets verfallen lassen (vor der Morgen-Nachricht,
    // damit sie dort nicht mehr als „zu bestätigen“ auftauchen). Nicht im Test.
    if(!TEST_NAME){
      try{
        const n = (await db.query("select tickets_verfallen($1) as n", [TROCKEN])).rows[0].n;
        if(n) console.log((TROCKEN ? "Würden verfallen: " : "Verfallen (nicht bestätigt): ") + n);
      }catch(x){ fehler++; console.log("✗ Verfall: " + x.message); }
    }

    // Ab 22.2.0: gelöschte bzw. abgelaufene Fotos auch im Foto-Speicher entfernen.
    // Die Datenbank markiert sie und gibt kurzlebige Lösch-Links aus. Nicht im Test.
    if(!TEST_NAME && !TROCKEN){
      try{
        const l = (await db.query("select * from medien_loeschliste(200)")).rows, weg = [];
        for(const m of l){
          let ok = true;
          for(const u of [m.bild, m.vorschau]){
            const r = await fetch(u, { method:"DELETE" });
            if(!r.ok && r.status !== 404){ ok = false; console.log("✗ Foto " + m.id + ": HTTP " + r.status); }
          }
          if(ok) weg.push(m.id);
        }
        if(weg.length) console.log("Fotos entfernt: " + (await db.query("select medien_entfernt($1::bigint[]) as n", [weg])).rows[0].n);
      }catch(x){
        if(/medien_loeschliste.*does not exist/.test(x.message)) console.log("Fotos: Migration 22.2.0 noch nicht ausgeführt");
        else { fehler++; console.log("✗ Fotos aufräumen: " + x.message); }
      }
    }

    // Ab 22.5.0: Verbrauch des Neon-Projekts einmal am Tag eintragen. Nicht im Test.
    if(!TEST_NAME && !TROCKEN && process.env.NEON_API_KEY){
      try{
        if((await db.query("select verbrauch_faellig() as f")).rows[0].f){
          const pid = process.env.NEON_PROJECT_ID || "crimson-rice-77131931";
          const r = await fetch("https://console.neon.tech/api/v2/projects/" + encodeURIComponent(pid),
                                { headers:{ Authorization:"Bearer " + process.env.NEON_API_KEY.trim(), Accept:"application/json" } });
          if(!r.ok) throw new Error("Neon-API HTTP " + r.status);
          const p = (await r.json()).project || {};
          const v = { compute_s:p.compute_time_seconds, active_s:p.active_time_seconds, transfer_bytes:p.data_transfer_bytes,
                      periode_start:p.consumption_period_start, periode_ende:p.consumption_period_end, limit_cu_h:100 };
          await db.query("select verbrauch_eintragen($1::jsonb)", [JSON.stringify(v)]);
          console.log("Verbrauch: " + (Number(v.compute_s || 0) / 3600).toFixed(1) + " CU-h seit " + String(v.periode_start || "?").slice(0, 10));
        }
      }catch(x){
        if(/verbrauch_faellig.*does not exist/.test(x.message)) console.log("Verbrauch: Migration 22.5.0 noch nicht ausgeführt");
        else { fehler++; console.log("✗ Verbrauch: " + x.message); }
      }
    }

    const tokens = {};
    for(const e of liste){
      const wer = e.konto_name + " @ " + e.standort_name;
      try{
        if(!tokens[e.konto_id]) tokens[e.konto_id] = (await db.query("select push_sitzung($1) as t", [e.konto_id])).rows[0].t;
        const r = await auswerten(e, tokens[e.konto_id]);
        let n = nachricht(e, r);
        if(!n && TEST_NAME) n = { title:(e.mehrere ? e.standort_name + ": " : "") + "Test: heute steht nichts an", body:"So kommen die Morgen-Nachrichten an — an Tagen ohne Dringendes kommt sonst keine.", url:APP_URL + "?ziel=tickets", tag:"morgen-" + e.standort_id };
        if(!n) console.log("· " + wer + ": nichts anstehend");
        else{
          console.log("· " + wer + ": " + n.title + (TROCKEN ? "\n    " + n.body.split("\n").join("\n    ") + "\n    → " + n.url : ""));
          if(!TROCKEN){
            for(const g of (e.geraete || [])){
              try{
                await webpush.sendNotification({ endpoint:g.endpoint, keys:{ p256dh:g.p256dh, auth:g.auth } }, JSON.stringify(n), { TTL:6 * 3600, urgency:"normal" });
                await db.query("select push_zugestellt($1, true)", [g.id]);
              }catch(x){
                const weg = x.statusCode === 404 || x.statusCode === 410;
                console.log("    Gerät " + g.id + ": " + (weg ? "abgemeldet, wird entfernt" : "nicht zugestellt (" + (x.statusCode || x.message) + ")"));
                await db.query("select push_zugestellt($1, false, $2)", [g.id, weg]);
              }
            }
          }
        }
        if(!TROCKEN && !TEST_NAME) await db.query("select push_erledigt($1, $2, $3::date)", [e.konto_id, e.standort_id, e.tag]);
      }catch(x){
        fehler++;
        console.log("✗ " + wer + ": " + (x && x.message || x));
      }
    }
    // Ab 21.13.0: Sportlern Bescheid geben (erledigt/verfallen). Nicht im Test.
    if(!TEST_NAME){
      try{
        const fl = (await db.query("select * from push_fahrer_faellig()")).rows;
        if(fl.length) console.log("An Sportler: " + fl.length);
        for(const f of fl){
          const n = fahrerNachricht(f);
          console.log("· " + n.title + (TROCKEN ? "\n    " + n.body : ""));
          if(TROCKEN) continue;
          for(const g of (f.geraete || [])){
            try{
              await webpush.sendNotification({ endpoint:g.endpoint, keys:{ p256dh:g.p256dh, auth:g.auth } }, JSON.stringify(n), { TTL:12 * 3600, urgency:"normal" });
              await db.query("select push_zugestellt($1, true)", [g.id]);
            }catch(x){
              const weg = x.statusCode === 404 || x.statusCode === 410;
              console.log("    Gerät " + g.id + ": " + (weg ? "abgemeldet, wird entfernt" : "nicht zugestellt (" + (x.statusCode || x.message) + ")"));
              await db.query("select push_zugestellt($1, false, $2)", [g.id, weg]);
            }
          }
          // einmal versucht reicht — sonst käme dieselbe Nachricht alle 30 Minuten
          await db.query("select push_fahrer_erledigt($1)", [f.ticket_id]);
        }
      }catch(x){ fehler++; console.log("✗ Nachrichten an Sportler: " + x.message); }
    }
    // Ab 22.15.0: Mechaniker bekommt Bescheid, wenn ihm ein Ticket angeboten wird. Nicht im Test.
    if(!TEST_NAME){
      try{
        const al = (await db.query("select * from push_anfrage_faellig()")).rows;
        if(al.length) console.log("Anfragen an Mechaniker: " + al.length);
        for(const f of al){
          const n = anfrageNachricht(f);
          console.log("· " + n.title + (TROCKEN ? "\n    " + n.body : ""));
          if(TROCKEN) continue;
          for(const g of (f.geraete || [])){
            try{
              await webpush.sendNotification({ endpoint:g.endpoint, keys:{ p256dh:g.p256dh, auth:g.auth } }, JSON.stringify(n), { TTL:12 * 3600, urgency:"normal" });
              await db.query("select push_zugestellt($1, true)", [g.id]);
            }catch(x){
              const weg = x.statusCode === 404 || x.statusCode === 410;
              console.log("    Gerät " + g.id + ": " + (weg ? "abgemeldet, wird entfernt" : "nicht zugestellt (" + (x.statusCode || x.message) + ")"));
              await db.query("select push_zugestellt($1, false, $2)", [g.id, weg]);
            }
          }
          await db.query("select push_anfrage_erledigt($1)", [f.ticket_id]);
        }
      }catch(x){
        // Ältere Datenbank ohne Migration 22.15.0: still überspringen
        if(/push_anfrage_faellig.*does not exist/.test(x.message)) console.log("Anfragen: Migration 22.15.0 noch nicht ausgeführt");
        else { fehler++; console.log("✗ Anfragen an Mechaniker: " + x.message); }
      }
    }
    // Ab 22.17.0: Rückgabe-Erinnerung an den Entleiher und neue Werkstatt an den Gesamt-Admin. Nicht im Test.
    const einmal = async (titel, sql, bau, erledigt, schluessel) => {
      try{
        const liste = (await db.query("select * from " + sql + "()")).rows;
        if(liste.length) console.log(titel + ": " + liste.length);
        const fertig = new Set();
        for(const f of liste){
          const n = bau(f);
          console.log("· " + n.title + (TROCKEN ? "\n    " + n.body : ""));
          if(TROCKEN) continue;
          for(const g of (f.geraete || [])){
            try{
              await webpush.sendNotification({ endpoint:g.endpoint, keys:{ p256dh:g.p256dh, auth:g.auth } }, JSON.stringify(n), { TTL:12 * 3600, urgency:"normal" });
              await db.query("select push_zugestellt($1, true)", [g.id]);
            }catch(x){
              const weg = x.statusCode === 404 || x.statusCode === 410;
              console.log("    Gerät " + g.id + ": " + (weg ? "abgemeldet, wird entfernt" : "nicht zugestellt (" + (x.statusCode || x.message) + ")"));
              await db.query("select push_zugestellt($1, false, $2)", [g.id, weg]);
            }
          }
          fertig.add(f[schluessel]);
        }
        // erst nach allen Empfängern abhaken (eine Leihe kann mehrere Manager haben)
        for(const id of fertig) await db.query("select " + erledigt + "($1)", [id]);
      }catch(x){
        if(new RegExp(sql + ".*does not exist").test(x.message)) console.log(titel + ": Migration 22.17.0 noch nicht ausgeführt");
        else { fehler++; console.log("✗ " + titel + ": " + x.message); }
      }
    };
    if(!TEST_NAME){
      await einmal("Rückgabe-Erinnerungen", "push_leihe_faellig", leiheNachricht, "push_leihe_erledigt", "leihe_id");
      await einmal("Neue Werkstätten an Gesamt-Admin", "push_org_neu_faellig", orgNeuNachricht, "push_org_neu_erledigt", "organisation_id");
    }
  }finally{
    try{ const n = (await db.query("select push_aufraeumen() as n")).rows[0].n; if(n) console.log("Kurz-Sitzungen entfernt: " + n); }catch(x){ console.log("Aufräumen: " + x.message); }
    await db.end();
  }
  return fehler ? 1 : 0;
}

if(require.main === module){
  main().then(code => process.exit(code), e => { console.error("✗ " + (e && e.message || e)); process.exit(1); });
}
module.exports = { main, neueApp, auswerten, nachricht, fahrerNachricht, anfrageNachricht, leiheNachricht, orgNeuNachricht, berlinJetzt };
