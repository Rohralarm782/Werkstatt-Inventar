/* js/core.js — Grundlagen: Konfiguration, Zustand, Zugang (Neon Auth), Datenbank (rest/rpc),
   Laden, Hilfsfunktionen, Rahmen (render) und Modal.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

/* Versionsnummer (ab 1.0.2): steht weiter in index.html, dort aber nur als
   Datenblock, damit die Sicherheitsregel (Content-Security-Policy) keine
   Inline-Skripte erlauben muss. */
const APP_VERSION = (() => {
  try{ const m = /APP_VERSION = "([^"]+)"/.exec(String(document.getElementById("app-version").textContent)); return m ? m[1] : "?"; }
  catch(e){ return "?"; }
})();

/* Nicht in fremden Seiten einbetten lassen (ab 1.0.2, Schutz vor Klick-Fallen):
   GitHub Pages kann dafür keine Kopfzeile schicken, deshalb hier. Die
   Gestaltung blendet die App dann aus (css/app.css, .eingebettet). */
try{ if(typeof window !== "undefined" && window.top && window.self !== window.top) document.documentElement.classList.add("eingebettet"); }catch(e){
  try{ document.documentElement.classList.add("eingebettet"); }catch(e2){}
}

/* ===============================================================
   Werkstatt RSZ MV — Tickets, Lager, Koffer, Inventar, Verwaltung
   Datenquelle: Neon (Postgres) über Data API, anonymer Schlüssel von Neon Auth.
   Anmeldung mit Name + PIN (Konten in der Datenbank, seit 14.0.0).
   ===============================================================*/

/* Drei Umgebungen unter derselben Webadresse, unterschieden am Pfad:
   - Live  …/       Neon-Projekt „Werkstatt & Lager“, Branch production
   - Test  …/test/  (ab 21.13.4) Neon-Branch „test“ (Kopie der echten Daten)
   - Demo  …/demo/  (ab 1.0.3) derselbe Programmstand wie Live, aber eigenes
     Neon-Projekt „Teamschrauber Demo“, in dem nur Beispieldaten liegen
   Sie teilen sich sonst den Browser-Speicher, deshalb bekommen in Test und
   Demo alle gespeicherten Werte (Anmeldung, Zwischenstand, Offline-Warte-
   schlange …) den Vorsatz „test:“ bzw. „demo:“. So landet nie eine Buchung
   im falschen System, und eine Anmeldung in Live bleibt beim Ansehen der
   Demo erhalten. Push gibt es nur in Live (push.js).
   Neue Adressen auch in der Sicherheitsregel in index.html eintragen. */
const PFAD = typeof location !== "undefined" ? location.pathname || "" : "";
const TEST = /\/test\//.test(PFAD);
const DEMO = !TEST && /\/demo\//.test(PFAD);
const NEON = TEST ? "ep-crimson-night-b1to4q4x.#.c-5" : DEMO ? "ep-red-boat-bhvfxu7e.#.c-10" : "ep-red-sunset-b1rq936o.#.c-5";
const API_URL  = "https://" + NEON.replace("#", "apirest") + ".eu-central-1.aws.neon.tech/neondb/rest/v1";
const AUTH_URL = "https://" + NEON.replace("#", "neonauth") + ".eu-central-1.aws.neon.tech/neondb/auth";
if((TEST || DEMO) && typeof Storage !== "undefined"){
  const P = TEST ? "test:" : "demo:", sp = Storage.prototype;
  const get = sp.getItem, set = sp.setItem, del = sp.removeItem;
  sp.getItem = function(k){ return get.call(this, P + k); };
  sp.setItem = function(k, v){ return set.call(this, P + k, v); };
  sp.removeItem = function(k){ return del.call(this, P + k); };
}
if(DEMO && typeof document !== "undefined") document.title = "Demo · " + document.title;
if(TEST && typeof document !== "undefined"){
  document.title = "TEST · " + document.title;
  document.documentElement.classList.add("testmodus");
  document.addEventListener("DOMContentLoaded", () => {
    document.body.insertAdjacentHTML("afterbegin", '<div class="testband">TESTUMGEBUNG · Kopie der Daten · nichts hier wirkt auf die echte Werkstatt</div>');
  });
}


/* ---------------------------------------------------------------
   Zustand
----------------------------------------------------------------*/
let DB = null;             // frisch geladene Daten
let stand = null;          // Zeitpunkt des letzten erfolgreichen Ladens
let offline = false;       // true = Anzeige zeigt einen alten Stand
// tab: tickets | neu | material | raeder | mehr
let view = { tab:"tickets", ticket:null, filter:"offen", suche:"", mat:"lager", koffer:null, lOrt:"", kOrt:"", ortAus:false, matFilter:"alle", rt:"raeder", rad:null, sitz:null, mehr:null, artikel:null, lFilterAuf:false, rFilterAuf:false, masse:false };   // artikel: Code der offenen Artikel-Seite (ab 21.14.0)   // sitz: Rad-ID, wenn die Sitzposition offen ist (ab 21.8.0)
let neu = null;            // Entwurf neues Ticket
let jwt = null, jwtExp = 0;
let bearbeiter = "";       // Name der aktiven Person (aus der Sitzung, siehe Konten)

const $ = id => document.getElementById(id);
const app = $("app");

/* ---------------------------------------------------------------
   Kleinkram
----------------------------------------------------------------*/
/** Heute, 0 Uhr — bei jedem Aufruf neu, damit eine über Nacht offene App nicht mit gestern rechnet. */
function heute(){ const d = new Date(); d.setHours(0,0,0,0); return d; }
function plusTage(n){ const d = heute(); d.setDate(d.getDate()+n); return d; }
function iso(d){ const m=d.getMonth()+1, t=d.getDate(); return d.getFullYear()+"-"+(m<10?"0":"")+m+"-"+(t<10?"0":"")+t; }
function de(s){ if(!s) return ""; const p=String(s).slice(0,10).split("-"); return p.length===3 ? p[2]+"."+p[1]+"." : String(s); }
function deLang(s){ if(!s) return ""; const p=String(s).slice(0,10).split("-"); return p[2]+"."+p[1]+"."+p[0]; }
function tageBis(s){ if(!s) return null; const d=new Date(String(s).slice(0,10)+"T00:00:00"); return isNaN(d)?null:Math.round((d-heute())/86400000); }
function uhr(d){ return d ? d.toLocaleTimeString("de-DE",{hour:"2-digit",minute:"2-digit"}) : ""; }
function esc(s){ return String(s==null?"":s).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;"); }
function num(v){ const n = Number(v); return isNaN(n) ? 0 : n; }
function zahl(v){ return num(v).toLocaleString("de-DE",{maximumFractionDigits:2}); }
function eur(v){ return num(v).toLocaleString("de-DE",{minimumFractionDigits:2,maximumFractionDigits:2}) + " €"; }
function tnr(id){ return "T-" + String(id).padStart(4,"0"); }

/** Kommender Freitag — heute, wenn heute Freitag ist; am Wochenende der Freitag danach. */
function naechsterFreitag(){ const tag = heute().getDay(); return plusTage(tag <= 5 ? 5 - tag : 6); }

let toastTimer = null;
function toast(msg, fehler){
  if(fehler) nutzMerken({ f: String(msg || "").replace(/[„"“].*?[“"”]/g, "…").replace(/\d+/g, "#").slice(0, 80) });
  $("toast").innerHTML = '<div class="toast'+(fehler?" fehler":"")+'">'+esc(msg)+'</div>';
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { $("toast").innerHTML = ""; }, fehler ? 5000 : 3000);
}
function piep(ok){
  try{
    const ctx = new (window.AudioContext||window.webkitAudioContext)(), o = ctx.createOscillator(), g = ctx.createGain();
    o.frequency.value = ok ? 880 : 220; o.connect(g); g.connect(ctx.destination);
    g.gain.setValueAtTime(.12, ctx.currentTime); o.start();
    g.gain.exponentialRampToValueAtTime(.001, ctx.currentTime+.18); o.stop(ctx.currentTime+.2);
  }catch(e){}
}

/* ---------------------------------------------------------------
   Zugang ohne Anmeldung: Die App holt sich bei Neon Auth einen anonymen
   Schlüssel (gilt eine Stunde) und erneuert ihn selbst.
----------------------------------------------------------------*/
class NetzFehler extends Error {}

function jwtInhalt(t){
  try{
    let b = t.split(".")[1].replace(/-/g,"+").replace(/_/g,"/");
    while(b.length % 4) b += "=";
    return JSON.parse(atob(b));
  }catch(e){ return {}; }
}
async function netz(url, opt){
  try{ return await fetch(url, opt); }
  catch(e){ throw new NetzFehler("Keine Verbindung"); }
}
async function holeJwt(zwingend){
  if(!zwingend && jwt && Date.now()/1000 < jwtExp - 60) return jwt;
  const r = await netz(AUTH_URL + "/token/anonymous");
  if(!r.ok) throw new Error("Datenbank-Zugang nicht erreichbar (HTTP " + r.status + ")");
  const d = await r.json();
  if(!d.token) throw new Error("Datenbank-Zugang: kein Schlüssel erhalten");
  jwt = d.token;
  jwtExp = jwtInhalt(jwt).exp || 0;
  return jwt;
}

/* ---------------------------------------------------------------
   Datenbank (Data API, PostgREST)
----------------------------------------------------------------*/
async function rest(pfad, opt){
  opt = opt || {};
  const sitzung = opt.sitzung || aktiveSitzung();
  const baue = tok => ({
    method: opt.method || "GET",
    headers: Object.assign({ "Authorization":"Bearer " + tok, "Content-Type":"application/json", "Accept":"application/json",
                             "X-Sitzung": sitzung ? sitzung.token : "", "X-Standort": GERAET.standort ? String(GERAET.standort) : "" }, opt.headers || {}),
    body: opt.body !== undefined ? JSON.stringify(opt.body) : undefined
  });
  let r = await netz(API_URL + pfad, baue(await holeJwt()));
  if(r.status === 401){ r = await netz(API_URL + pfad, baue(await holeJwt(true))); }
  const text = await r.text();
  let d = null;
  if(text){ try{ d = JSON.parse(text); }catch(e){ d = text; } }
  if(!r.ok){
    let m = d && typeof d === "object" ? (d.message || d.hint || d.details) : null;
    m = m || ("Datenbank: HTTP " + r.status);
    if(/Nicht angemeldet/.test(m) && sitzung){ sitzungEntfernen(sitzung.konto_id); throw new AbgemeldetFehler("Abgemeldet — bitte neu anmelden."); }
    if(/row-level security|permission denied/i.test(m)) m = "Keine Berechtigung für diese Änderung.";
    else if(/Could not find the function/i.test(m))
      m = "Die Datenbank kennt diese Funktion noch nicht (" + (String(pfad).match(/^\/rpc\/([a-z_0-9]+)/) || [, "?"])[1] + ") – Migration in Neon ausführen und danach Data API → „Refresh schema cache“.";
    else if(/duplicate key.*(artikel_pkey|stueck_pkey|rad_pkey)/i.test(m)) m = "Die Nummer ist schon vergeben (vielleicht an einem anderen Standort).";
    throw new Error(m);
  }
  return d;
}
const rpc   = (fn, args, sitzung) => rest("/rpc/" + fn, { method:"POST", body:args || {}, sitzung });
const neuIn = (tab, zeile) => rest("/" + tab, { method:"POST", body:zeile, headers:{ Prefer:"return=minimal" } });
const aendern = (tab, filter, felder) => rest("/" + tab + "?" + filter, { method:"PATCH", body:felder, headers:{ Prefer:"return=minimal" } });
const loeschen = (tab, filter) => rest("/" + tab + "?" + filter, { method:"DELETE", headers:{ Prefer:"return=minimal" } });

/** Radtypen, Tag-Gruppen, Merkmale mit Werten und Zuordnungen, Pflicht und Ausblendungen
    des Standorts (ab 21.0.0) — einzeln geladen, nur noch für die Sportler-Ansicht. */
async function ladeMerkmale(){
  const [radtypen, gruppen, merkmale, werte, ziele, pflicht, aus] = await Promise.all(
    ["/radtyp?order=reihenfolge,name", "/tag_gruppe?order=reihenfolge,name", "/merkmal?order=reihenfolge,name",
     "/merkmal_wert?order=reihenfolge,id", "/merkmal_ziel?order=reihenfolge,id", "/merkmal_pflicht", "/ausblendung"].map(u => rest(u)));
  return { radtypen, gruppen, merkmale, werte, ziele, pflicht, aus };
}
/** Verteilt die Zeilen aus ticket_stueck auf die Tickets (t.stuecke, nach Nummer sortiert). */
function stueckeVerteilen(tickets, zeilen){
  const sort = (a, b) => a.localeCompare(b, "de", { numeric:true });
  tickets.forEach(t => t.stuecke = zeilen.filter(x => x.ticket_id === t.id).map(x => x.nummer).sort(sort));
}
/** Hängt an jedes Ticket die Liste seiner Einzelstücke (t.stuecke). */
async function stueckeAnTickets(tickets){
  if(!tickets.length) return;
  stueckeVerteilen(tickets, await rest("/ticket_stueck?ticket_id=in.(" + tickets.map(t => t.id).join(",") + ")"));
}
const STANDORT_SPALTEN = "id,name,kuerzel,aktiv,rg_empfaenger,rg_absender,rg_kopf,rg_fuss,rg_text,iban,bic,bank,zahlungsziel_tage,rad_vorlage,rad_stellen";
/** Lädt alles neu. Ab 21.2.0 in einer Anfrage (Datenbankfunktion app_daten):
    sie liefert, wer angemeldet ist, und für Werkstatt und Geschäftsstelle alle Daten. */
async function ladeAlles(){
  const antwort = await rpc("app_daten");
  nutzVielleichtSenden();   // Datenbank ist gerade wach (ab 22.0.0)
  const ich = antwort && antwort.ich;
  // Wer ist angemeldet, welche Rolle am Standort? (Sitzung abgelaufen → nächste Person oder Anmeldung)
  if(!ich){
    sitzungEntfernen(aktivKonto);
    if(aktiveSitzung()) return ladeAlles();
    ICH = null;
    throw new AbgemeldetFehler("Abgemeldet — bitte neu anmelden.");
  }
  const sz = aktiveSitzung();
  Object.assign(sz, { name:ich.name, standorte:ich.standorte, pin_laenge:ich.pin_laenge, gesamt_admin:ich.gesamt_admin, sportler_id:ich.sportler_id });
  merkeSitzungen();
  if(!ich.rolle){
    const erst = (ich.standorte || [])[0];
    if(erst && erst.id !== GERAET.standort && GERAET.modus !== "werkstatt"){ GERAET.standort = erst.id; GERAET.standortName = erst.name; merkeGeraet(); return ladeAlles(); }
    ICH = null;
    throw new Error("Für den Standort " + (GERAET.standortName || "") + " hast du keinen Zugang.");
  }
  ICH = ich; bearbeiter = ich.name;
  const hier = (ich.standorte || []).find(x => x.id === GERAET.standort);
  if(hier && hier.name !== GERAET.standortName){ GERAET.standortName = hier.name; merkeGeraet(); }
  rollenKlassen();
  if(ich.rolle === "sportler" || !antwort.daten) return ladeSportler();

  const d = antwort.daten;
  const groesseBestand = {};   // { code: { ort: { groesse|"": menge } } }
  d.bestand_groesse.forEach(z => { const c = groesseBestand[z.code] = groesseBestand[z.code] || {}; (c[z.ort] = c[z.ort] || {})[z.groesse || ""] = num(z.menge); });
  const bestandOrt = {};
  d.bestand_ort.forEach(z => (bestandOrt[z.code] = bestandOrt[z.code] || {})[z.ort] = num(z.menge));
  const kofferAktiv = d.lagerorte.filter(o => o.aktiv && o.art === "koffer").map(o => o.name);
  verlaufCache = {};   // Rad-Verlauf beim nächsten Anzeigen neu holen
  ticketVerlauf = undefined;   // Ticket-Verlauf ebenso
  if(typeof spVerlaufCache !== "undefined") spVerlaufCache = {};   // Sitzpositions-Verlauf ebenso (ab 21.8.0)
  stueckeVerteilen(d.tickets, d.ticket_stueck);
  STANDORT = d.standort[0] || null;
  DB = { bestand:d.bestand, artikel:d.artikel, raeder:d.raeder, sportler:d.sportler, stueck:d.stueck, tickets:d.tickets, positionen:d.positionen,
         termine:d.termine, rechnungen:d.rechnungen, offenePosten:d.offene_posten, zaehlung:d.zaehlung, bestellungen:d.bestellungen,
         koffer:d.koffer.filter(k => kofferAktiv.indexOf(k.ort) >= 0), lagerorte:d.lagerorte, bestandOrt, groesseBestand, ausgeliehen:d.ausgeliehen,
         tags:d.tags, artikelTags:d.artikel_tag, stueckTags:d.stueck_tag, tsDa:true,
         kategorien:d.kategorien, personen:Array.isArray(d.personen) ? d.personen : null,
         sitzpos:Array.isArray(d.sitzpos) ? d.sitzpos : undefined,   // Sitzpositionen, aktueller Stand (ab 21.8.0)
         draussen:Array.isArray(d.draussen) ? d.draussen : [],      // Teile laut Übergabe noch draußen (ab 22.6.0)
         anhaenger:Array.isArray(d.anhaenger) ? d.anhaenger : undefined,   // Defekt-Anhänger (ab 22.8.0)
         mk:{ radtypen:d.radtypen, gruppen:d.gruppen, merkmale:d.merkmale, werte:d.werte, ziele:d.ziele, pflicht:d.pflicht, aus:d.aus } };
  stand = new Date();
  offline = false;
  try{ localStorage.setItem("wSnap", JSON.stringify({ stand:stand.toISOString(), DB, ICH, STANDORT, konto:aktivKonto, standort:GERAET.standort })); }catch(e){}
}

/* ---------------------------------------------------------------
   Nur frische Daten zeigen: während geladen wird, ist die Seite gesperrt.
----------------------------------------------------------------*/
function sperren(an){ app.classList.toggle("laedt", !!an); $("modal").classList.toggle("laedt", !!an); if(an) $("stand").textContent = "lädt…"; }

async function frischLaden(){
  sperren(true);
  try{
    await ladeAlles();
    render();
    sendeWarteschlange();
    if(typeof neuigkeitenPruefen === "function") neuigkeitenPruefen();   // „Was ist neu?“ (ab 21.4.0)
  }catch(e){
    if(e instanceof AbgemeldetFehler){ DB = null; ICH = null; render(); toast(e.message, true); return; }
    if(e instanceof NetzFehler){ offlineAnzeigen(); return; }
    if(!DB){ app.innerHTML = '<div class="fehlerbox">' + esc(e.message) + '</div><button class="btn" data-a="kontoMenue">Konto / Standort</button>'; }
    toast(e.message, true);
  }finally{ sperren(false); zeigeStand(); }
}

/** Jede Änderung: schreiben, danach alles frisch laden — erst dann ist die Anzeige wieder frei.
    Läuft schon eine, wird eine zweite nicht gestartet (Doppeltipp auf „Buchen“ bucht sonst doppelt). */
let aktionLaeuft = false;
async function aktion(fn, meldung){
  if(offline){ toast("Offline — Änderungen sind erst mit Netz möglich.", true); return; }
  if(aktionLaeuft){ toast("Moment — es wird noch gespeichert.", true); return; }
  if(werWahlFertig) return;
  if(!(await werMachtDas())) return;
  aktionLaeuft = true;
  sperren(true);
  let r, geschrieben = false;
  try{
    r = await fn();
    geschrieben = true;
    modalZu();
    await ladeAlles();
    render();
    if(meldung) toast(typeof meldung === "function" ? meldung(r) : meldung);
    return r;
  }catch(e){
    if(e instanceof AbgemeldetFehler){ modalZu(); DB = null; ICH = null; render(); toast(e.message, true); return; }
    if(e instanceof NetzFehler){
      offlineAnzeigen();
      if(geschrieben){
        // Gespeichert ist es, nur das Neuladen ging nicht mehr.
        modalZu();
        toast((meldung ? (typeof meldung === "function" ? meldung(r) : meldung) : "Gespeichert") + " — Anzeige ohne Netz nicht aktualisiert.");
        return r;
      }
      toast("Keine Verbindung — wahrscheinlich nicht gespeichert. Mit Netz prüfen, bevor du es nochmal buchst.", true);
      return;
    }
    toast(e.message, true);
    try{ await ladeAlles(); render(); }catch(x){ if(x instanceof AbgemeldetFehler){ DB = null; render(); } }
  }finally{ aktionLaeuft = false; sperren(false); zeigeStand(); }
}

function zeigeStand(){
  const st = GERAET.standortName ? GERAET.standortName + " · " : "";
  $("stand").textContent = st + (offline ? "offline" : (stand && DB ? "Stand " + uhr(stand) : ""));
}

/* ---------------------------------------------------------------
   Offline am Wettkampf: alter Stand nur mit rotem Balken,
   nur neue Tickets möglich — die werden nachgesendet.
----------------------------------------------------------------*/
function warteschlange(){ try{ return JSON.parse(localStorage.getItem("wQueue") || "[]"); }catch(e){ return []; } }
function speichereWarteschlange(q){ localStorage.setItem("wQueue", JSON.stringify(q)); }
/** Tickets, die beim Nachsenden abgelehnt wurden — bleiben auf dem Gerät, bis sie gesendet oder verworfen sind. */
function fehlerListe(){ try{ return JSON.parse(localStorage.getItem("wQueueFehler") || "[]"); }catch(e){ return []; } }
function speichereFehler(f){ localStorage.setItem("wQueueFehler", JSON.stringify(f)); }

/** Eindeutige Kennung je Ticket — die Datenbank legt jede Kennung nur einmal an. */
function neueId(){
  if(window.crypto && crypto.randomUUID) return crypto.randomUUID();
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
  const h = Array.from(b, x => x.toString(16).padStart(2, "0")).join("");
  return h.slice(0,8) + "-" + h.slice(8,12) + "-" + h.slice(12,16) + "-" + h.slice(16,20) + "-" + h.slice(20);
}
/** In die Warteschlange — passt sie mit Fotos nicht mehr in den Gerätespeicher, ohne Fotos. Rückgabe false = Fotos fehlen. */
function inWarteschlange(op){
  const ohne = x => x.p_client_id !== op.p_client_id;
  try{ speichereWarteschlange(warteschlange().filter(ohne).concat([op])); return true; }
  catch(e){
    const kurz = Object.assign({}, op); delete kurz._fotos;
    speichereWarteschlange(warteschlange().filter(ohne).concat([kurz]));
    return !(op._fotos && op._fotos.length);
  }
}

function offlineAnzeigen(){
  let snap = null;
  try{ snap = JSON.parse(localStorage.getItem("wSnap") || "null"); }catch(e){}
  if(!snap || snap.konto !== aktivKonto || snap.standort !== GERAET.standort || !snap.ICH){
    app.innerHTML = '<div class="fehlerbox">Keine Verbindung und kein gespeicherter Stand. Mit Netz einmal öffnen, dann klappt es auch offline.</div>';
    return;
  }
  DB = snap.DB; ICH = snap.ICH; STANDORT = snap.STANDORT || null; bearbeiter = ICH.name; rollenKlassen();
  stand = new Date(snap.stand); offline = true;
  render();
}
let sendetGerade = false;
/** Wartende Tickets nacheinander senden. Läuft nie doppelt; jedes Ticket trägt seine Kennung,
    sodass auch ein Nachsenden nach verlorener Antwort kein zweites Ticket erzeugt. */
async function sendeWarteschlange(){
  if(sendetGerade || offline || !warteschlange().length) return;
  sendetGerade = true;
  let gesendet = 0, abgelehnt = 0;
  try{
    for(;;){
      const q = warteschlange();
      if(!q.length) break;
      const op = q[0];
      if(!op.p_client_id){ op.p_client_id = neueId(); speichereWarteschlange(q); }   // aus 4.0.1 übrig
      try{
        await ticketSenden(op);
        gesendet++;
      }catch(e){
        if(e instanceof NetzFehler) break;            // bleibt stehen, später mit derselben Kennung
        const f = fehlerListe();
        f.push({ op, fehler:e.message, zeit:new Date().toISOString() });
        speichereFehler(f);
        abgelehnt++;
      }
      speichereWarteschlange(warteschlange().filter(x => x.p_client_id !== op.p_client_id));
    }
  }finally{ sendetGerade = false; }
  if(abgelehnt) toast(abgelehnt + " Ticket(s) wurden abgelehnt — siehe roter Balken.", true);
  else if(gesendet) toast(gesendet + " Ticket(s) nachgesendet");
  if(gesendet || abgelehnt){ try{ await ladeAlles(); }catch(e){} render(); zeigeStand(); }
}
function fehlerZeigen(){
  const f = fehlerListe();
  if(!f.length){ modalZu(); return; }
  let h = '<h3>Nicht angelegte Tickets</h3><p class="sub" style="margin-top:-6px">Diese Tickets wurden offline erfasst, beim Nachsenden aber abgelehnt. Sie liegen nur auf diesem Gerät.</p><div class="liste">';
  f.forEach(x => {
    const r = x.op.p_rad ? rad(x.op.p_rad) : null;
    const st = x.op.p_stuecke || (x.op.p_stueck ? [x.op.p_stueck] : []);
    const name = r ? (r.fahrer || r.bezeichnung) : st.length ? stueckeKurz(st) : (x.op.p_rad || "Allgemein");
    h += '<div class="eintrag"><div class="txt"><strong>' + esc(name) + '</strong> · ' + esc(x.op.p_problem) +
         '<br><span class="sub" style="color:var(--sprint)">' + esc(x.fehler) + '</span></div>' +
         '<div class="knoepfe"><button class="btn small" data-a="fehlerNochmal" data-x="' + esc(x.op.p_client_id) + '">nochmal senden</button>' +
         '<button class="btn small" data-a="fehlerVerwerfen" data-x="' + esc(x.op.p_client_id) + '">verwerfen</button></div></div>';
  });
  h += '</div><button class="btn voll" style="margin-top:12px" data-a="modalZu">Schließen</button>';
  modal(h);
}
window.addEventListener("online", () => frischLaden());
window.addEventListener("offline", () => { if(DB){ offline = true; render(); zeigeStand(); } });

/* Beim Zurückkehren zur App frisch laden, wenn der Stand älter als eine Minute ist. */
document.addEventListener("visibilitychange", () => {
  if(document.visibilityState === "hidden") nutzSenden(true);
  if(document.visibilityState !== "visible" || !DB) return;
  if(!stand || Date.now() - stand.getTime() > 60000) frischLaden();
});

/* ---------------------------------------------------------------
   Zugriff auf die Daten
----------------------------------------------------------------*/
/* Planung nach Zeit (ab 21.12.0, ersetzt die Stufen klein/mittel/groß):
   Jedes Ticket bleibt an seinem Tag (soll fertig; nächstmöglich und überfällig = heute),
   am Soll-fertig-Tag selbst kann noch gearbeitet werden. Pro Person und Tag sind
   WERKSTATT_MIN_TAG geplant; ist ein Tag voller, warnt die App WARN_TAGE vorher.
   Die Spalte ticket.aufwand bleibt in der Datenbank, wird aber nicht mehr genutzt. */
const WERKSTATT_MIN_TAG = 240;   // 4 h pro Person und Tag
const OHNE_ZEIT_MIN = 60;        // Ticket ohne Zeitangaben in den Schritten: intern 1 h
const WARN_TAGE = 2;             // Warnung ab 2 Tage vor dem zu vollen Tag
/* Lagerorte kommen ab 15.0.0 aus der Datenbank (Mehr → Lagerorte). „Werkstatt“
   ist an jedem Standort der feste Hauptraum. Räume zusammen sind das Lager
   (daraus kommt „frei“), Koffer/Werkzeugkästen haben eine Packliste. */
const HAUPT = "Werkstatt";
const ORTE_ALT = [{ id:0, name:"Werkstatt", art:"raum", haupt:true, aktiv:true, reihenfolge:0 },
                  { id:0, name:"Koffer Bahn", art:"koffer", haupt:false, aktiv:true, reihenfolge:1 },
                  { id:0, name:"Koffer Straße", art:"koffer", haupt:false, aktiv:true, reihenfolge:2 }];
/** Lagerorte: Hauptraum, weitere Räume, dann Koffer — je in der eingestellten Reihenfolge. alle = auch deaktivierte. */
function lagerorte(alle){
  const l = (DB && Array.isArray(DB.lagerorte)) ? DB.lagerorte : ORTE_ALT;
  const rang = { raum:0, bekleidung:1, koffer:2 };
  return l.filter(o => alle || o.aktiv).slice().sort((a, b) =>
    (b.haupt ? 1 : 0) - (a.haupt ? 1 : 0) || (num(rang[a.art]) - num(rang[b.art])) ||
    num(a.reihenfolge) - num(b.reihenfolge) || a.name.localeCompare(b.name, "de"));
}
function orte(){ return lagerorte().map(o => o.name); }
function raumOrte(){ return lagerorte().filter(o => o.art === "raum").map(o => o.name); }
function kleiderOrte(){ return lagerorte().filter(o => o.art === "bekleidung").map(o => o.name); }
function kofferOrte(){ return lagerorte().filter(o => o.art === "koffer").map(o => o.name); }
function lagerort(name){ return ((DB && Array.isArray(DB.lagerorte)) ? DB.lagerorte : ORTE_ALT).find(o => o.name === name) || null; }
function istKoffer(name){ const o = lagerort(name); return !!o && o.art === "koffer"; }
/** Vorgabe in Formularen: der gerade gefilterte Raum, sonst die Werkstatt. */
function standardOrt(){ return view.lOrt && raumOrte().indexOf(view.lOrt) >= 0 ? view.lOrt : HAUPT; }

function sportlerName(id){ const s = (DB.sportler||[]).find(x => x.id === id); return s ? s.name : ""; }
/** Kurzform für Etiketten (ab 21.5.0): „Max Mustermann“ → „Max M.“; ein Wort bleibt, wie es ist. */
function kurzName(name){
  const w = String(name || "").trim().split(/\s+/).filter(Boolean);
  return w.length < 2 ? (w[0] || "") : w[0] + " " + w[w.length - 1].charAt(0).toUpperCase() + ".";
}
/* Zuordnung eines Einzelstücks (ab 21.11.0): entweder an ein Rad (dann gilt dessen
   Fahrer) oder direkt an einen Sportler (z. B. Laufradtasche) — nie beides. */
/** Sportler-ID, der das Stück gerade gehört: Fahrer des Rads oder der direkt zugeordnete. */
function stueckSportlerId(s){
  if(!s) return null;
  if(s.rad_id){ const r = rad(s.rad_id); return r && r.fahrer_id ? r.fahrer_id : null; }
  return s.sportler_id || null;
}
function stueckSportlerName(s){ const id = stueckSportlerId(s); return id ? sportlerName(id) : ""; }
/** <option>s „Zugeordnet an“: niemand, Räder (mit Fahrer), Sportler ohne Rad. mitRaedern=false beim Anlegen. */
function zuordnungOptionen(s, mitRaedern){
  const radId = s && s.rad_id || null, spId = s && !radId ? s.sportler_id || null : null;
  let h = '<option value="">niemand</option>';
  if(mitRaedern){
    const rr = (DB.raeder||[]).filter(r => r.aktiv || r.id === radId);
    if(rr.length) h += '<optgroup label="Rad (gilt für den Fahrer)">' + rr.map(r => '<option value="rad:' + esc(r.id) + '"' + (r.id === radId ? " selected" : "") + '>' +
      esc(radAnzeige(r)) + '</option>').join("") + '</optgroup>';
  }
  const sp = sportlerListe().filter(x => x.aktiv || x.id === spId);
  if(sp.length) h += '<optgroup label="Sportler (ohne Rad)">' + sp.map(x => '<option value="sp:' + x.id + '"' + (x.id === spId ? " selected" : "") + '>' +
    esc(x.name) + (x.aktiv ? "" : " (ausgeblendet)") + '</option>').join("") + '</optgroup>';
  return h;
}
/* Sportler und Kostenträger (ab 21.3.0 getrennt): beide stehen in DB.sportler,
   Kostenträger mit art = "kostentraeger" (Verein, Verband, Stützpunkt …). */
function istKT(s){ return !!s && s.art === "kostentraeger"; }
function sportlerListe(){ return (DB.sportler||[]).filter(s => !istKT(s)); }
function ktListe(){ return (DB.sportler||[]).filter(istKT); }
/** Kürzel für die Rad-Nummern des Kostenträgers (z. B. DAS), sonst "". */
function ktKuerzel(id){ const s = id ? (DB.sportler||[]).find(x => x.id === Number(id)) : null; return istKT(s) && s.kuerzel ? s.kuerzel : ""; }
/** Wem das Rad gehört, als Text: „Fahrer selbst“, Name des Kostenträgers oder "". */
function eigentuemerText(r){ return r.eigentuemer_fahrer ? "Fahrer selbst" : r.eigentuemer_id ? sportlerName(r.eigentuemer_id) : ""; }
/** <option>s für „wer zahlt“: Kostenträger und Sportler getrennt.
    o.aktiv: nur aktive (plus der gewählte), o.berechnet: Zusatz „(wird berechnet)“. */
function zahlerOptionen(wert, o){
  o = o || {};
  const opt = s => '<option value="' + s.id + '"' + (wert === s.id ? " selected" : "") + '>' + esc(s.name) +
                   (o.berechnet && s.abrechnen ? " (wird berechnet)" : "") + (s.aktiv ? "" : " (ausgeblendet)") + '</option>';
  const f = l => l.filter(s => !o.aktiv || s.aktiv || s.id === wert);
  const kt = f(ktListe()), sp = f(sportlerListe());
  if(!kt.length) return sp.map(opt).join("");
  return '<optgroup label="Kostenträger">' + kt.map(opt).join("") + '</optgroup>' +
         (sp.length ? '<optgroup label="Sportler">' + sp.map(opt).join("") + '</optgroup>' : '');
}
function rad(id){ return (DB.raeder||[]).find(r => r.id === id) || null; }
function artikel(code){ return (DB.artikel||[]).find(a => a.code === code) || null; }
function bestand(code){ return (DB.bestand||[]).find(b => b.code === code) || null; }
function ticket(id){ return (DB.tickets||[]).find(t => t.id === id) || null; }
/** Offene Schritte eines Tickets (noch nicht abgehakt): Material ist reserviert. */
function positionen(tid){ return (DB.positionen||[]).filter(p => p.ticket_id === tid && p.status === "reserviert"); }
/** Alle Schritte eines Tickets — offen und abgehakt. */
function schritte(tid){ return (DB.positionen||[]).filter(p => p.ticket_id === tid && p.status !== "storniert"); }
/* Vom Sportler gemeldete Tickets (ab 21.13.0): erst „zu bestätigen“, nach
   BESTAETIGEN_TAGE ohne Bestätigung verfallen sie (Morgenlauf, tickets_verfallen).
   Werte wie in der Datenbank (ticket_anlegen, tickets_verfallen). */
const BESTAETIGEN_TAGE = 5;
const TICKETS_JE_RAD = 5;               // offene Tickets je Rad insgesamt
const SPORTLER_TICKETS_JE_ZIEL = 3;     // Sportler melden nur, solange weniger offen sind (2 Plätze bleiben der Werkstatt)
const SPORTLER_FRUEHESTENS_TAGE = 2;    // Wunschtermin frühestens übermorgen
/** Noch nicht bestätigt? (ohne Migration 21.13.0 fehlt die Spalte: dann gilt alles als bestätigt) */
function unbestaetigt(t){ return !!t && t.bestaetigt_am === null && (t.status === "offen" || t.status === "angenommen"); }
/** Zeitpunkt, zu dem ein unbestätigtes Ticket verfällt */
function verfaelltAm(t){ return new Date(new Date(t.angelegt).getTime() + BESTAETIGEN_TAGE * 86400000); }
/** „Mi 10.12., 14:30“ */
function verfallText(t){
  const d = verfaelltAm(t);
  return ["So","Mo","Di","Mi","Do","Fr","Sa"][d.getDay()] + " " + de(iso(d)) + ", " + uhr(d);
}
/** Hat das Ticket einen offenen Schritt mit Arbeitszeit? (Bedingung fürs Bestätigen) */
function hatZeitSchritt(tid){
  return positionen(tid).some(p => { const a = p.code ? artikel(p.code) : null; return num(a ? a.dauer_min : p.dauer_min) > 0; });
}
function schrittFertig(p){ return p.status === "gebucht" || p.status === "erledigt"; }
function schrittName(p){ return p.code ? ((artikel(p.code) || {}).name || p.code) : (p.titel || "Schritt"); }
/** Offene Schritte als kurze Liste, z. B. „Spacer, Mäntel tauschen +2“ (ab 21.13.2; Ticketkarte und Morgen-Nachricht). */
function offeneSchritteText(tid, max){
  const n = positionen(tid).map(schrittName);
  let s = "", i = 0;
  for(; i < n.length; i++){
    const neu = s ? s + ", " + n[i] : n[i];
    if(s && neu.length > max) break;
    s = neu.length > max ? neu.slice(0, max - 1).trim() + "…" : neu;
  }
  return i < n.length ? s + " +" + (n.length - i) : s;
}
/** Arbeitsschritte als Beschreibung (ab 1.0.4), wenn im Ticket keine eigene steht: „Kette tauschen, Laufrad zentrieren“ */
function schritteText(liste){ return liste.map(p => schrittName(p).trim()).join(", "); }
/** Besteht die Beschreibung nur aus den Arbeitsschritten? Dann wird sie mitgeführt und nicht doppelt gezeigt. */
function nurSchritte(t){ const l = schritte(t.id); return l.length > 0 && t.problem === schritteText(l); }
function stueckAm(radId){ return (DB.stueck||[]).filter(s => s.rad_id === radId); }
function stueckNr(nr){ return (DB.stueck||[]).find(s => s.nummer === nr) || null; }
/** Interne ID (uid, steht ab 22.12.2 im QR-Code von Rad und Einzelstück) → Rad-ID bzw. Stück-Nummer.
    Alles andere kommt unverändert zurück. */
function codeVonUid(c){
  if(!c || !/^[0-9A-F]{10}$/.test(c) || !DB) return c;
  const r = (DB.raeder||[]).find(x => x.uid === c); if(r) return r.id;
  const s = (DB.stueck||[]).find(x => x.uid === c); if(s) return s.nummer;
  return c;
}
/** Alte Nummer (Etikett von vor „Nummer ändern“) über code_alt auflösen (ab 22.12.2).
    Liefert die heutige Rad-ID bzw. Stück-Nummer oder null. */
async function codeAltSuchen(codes){
  const l = [...new Set((codes || []).filter(c => c && /^[A-Z0-9][A-Z0-9-]{0,39}$/.test(c)))];
  if(!l.length) return null;
  try{
    const z = await rest("/code_alt?select=code,uid&code=in.(" + l.map(c => encodeURIComponent(c)).join(",") + ")");
    for(const c of l){
      const t = (z || []).find(x => x.code === c);
      const n = t && codeVonUid(t.uid);
      if(n && n !== t.uid) return n;
    }
  }catch(e){}
  return null;
}
/** Nummern der Einzelstücke, die direkt am Ticket hängen (ab 12.0.0 beliebig viele). */
function tStuecke(t){ return t.stuecke || (t.stueck_nummer ? [t.stueck_nummer] : []); }
/** Einzelstücke, die zu einem Ticket gehören: die am Rad und die des Tickets selbst. */
function ticketStuecke(t){
  const l = t.rad_id ? stueckAm(t.rad_id) : [];
  tStuecke(t).forEach(nr => { const s = stueckNr(nr); if(s && l.indexOf(s) < 0) l.push(s); });
  return l;
}
/** Mehrere Einzelstücke kurz: „L-209 VR Scheibe · Mavic“ bzw. „3× VR Scheibe · Mavic, L-205 HR Scheibe“. */
function stueckeKurz(nummern){
  if(nummern.length === 1) return stueckText(nummern[0]);
  const gr = {}, reihe = [];
  nummern.forEach(nr => { const s = stueckNr(nr), k = s ? s.typ + (s.marke ? " · " + s.marke : "") : nr;
                          if(!gr[k]){ gr[k] = []; reihe.push(k); } gr[k].push(nr); });
  return reihe.map(k => gr[k].length > 1 ? gr[k].length + "× " + k : stueckText(gr[k][0])).join(", ");
}
function pruefOffen(t){ return ticketStuecke(t).filter(s => s.zustand === "zu prüfen"); }
function stueckText(nr){ const s = stueckNr(nr); return s ? nr + " " + s.typ + (s.marke ? " · " + s.marke : "") : nr; }
/** Allgemeines Ticket: weder Rad noch Einzelstück (z. B. Werkstatt aufräumen, ab 14.3.0). */
function istAllgemein(t){ return !t.rad_id && !t.fahrer_id && !tStuecke(t).length; }
function wer(t){
  if(istAllgemein(t)) return "Allgemein";
  const f = t.fahrer_id ? sportlerName(t.fahrer_id) : "";
  if(f) return f;
  const r = t.rad_id ? rad(t.rad_id) : null;
  if(r) return r.fahrer || r.bezeichnung;
  const st = tStuecke(t);
  return st.length ? stueckeKurz(st) : (t.rad_id || "");
}
/** Zweite Zeile eines Tickets: Rad und ggf. Einzelstück. */
function ticketObjekt(t){
  if(istAllgemein(t)) return "ohne Rad · " + t.arbeitsort;
  const teile = [];
  if(t.rad_id) teile.push(radName(t.rad_id));
  const st = tStuecke(t);
  if(st.length && (t.rad_id || t.fahrer_id)) teile.push(st.length === 1 ? stueckText(st[0]) : st.join(", "));
  if(!t.rad_id && !t.fahrer_id) teile.push(st.length > 1 ? st.join(", ") : "Ausrüstungsteil");
  return teile.join(" · ");
}
/** Offenes Ticket zu einem Einzelstück (nur offene stehen in DB.tickets). */
function stueckTicket(nr){ return (DB.tickets||[]).find(t => tStuecke(t).indexOf(nr) >= 0) || null; }
function radName(id){ const r = rad(id); return r ? r.bezeichnung : id; }
/** Rad für Auswahllisten (ab 21.13.3): „Vorname · Bezeichnung/Typ“, z. B. „Levy · Avenger 01/Bahn“.
    Haben mehrere Fahrer denselben Vornamen, kommt der erste Buchstabe des Nachnamens dazu („Levy W.“).
    Ohne Fahrer: „Avenger 01/Bahn (ohne Fahrer)“. */
function radAnzeige(r){
  if(!r) return "";
  const rad = r.bezeichnung + (r.typ ? "/" + r.typ : "") + (r.leihe && r.leihe.richtung === "geliehen" ? " · " + r.leihe.partner : "");   // geliehen: Kürzel des Eigentümers (ab 22.3.0)
  const fahrer = r.fahrer || (r.leihe && r.leihe.fahrer);
  if(!fahrer) return rad + " (ohne Fahrer)";
  const teile = String(fahrer).trim().split(/\s+/), vn = teile[0];
  const gleich = (DB.raeder||[]).some(x => x.fahrer && x.fahrer !== fahrer && String(x.fahrer).trim().split(/\s+/)[0] === vn);
  return (gleich && teile.length > 1 ? vn + " " + teile[teile.length - 1].charAt(0) + "." : vn) + " · " + rad;
}
/** Zustand eines Einzelstücks zur Anzeige: In der Datenbank heißt „heil“ weiter 'frei' (ab 21.13.3). */
function zustandText(z){ return !z || z === "frei" ? "in Ordnung" : z; }
/** Bestand eines Artikels an einem Ort (aus v_bestand_ort). */
function amOrt(b, ort){ const z = (DB.bestandOrt || {})[b.code]; return z ? num(z[ort]) : 0; }
/** Für offene Tickets mit diesem Arbeitsort reserviert (ohne das Ticket tid). */
function reserviertAm(code, ort, tid){
  let s = 0;
  (DB.positionen||[]).forEach(p => {
    if(p.code !== code || p.status !== "reserviert" || p.ticket_id === tid) return;
    const t = ticket(p.ticket_id);
    if(t && t.arbeitsort === ort) s += num(p.menge);
  });
  return s;
}
/* Bekleidung (ab 16.0.0): Artikel mit Größenliste, Bestand je Größe, Ausleihe an Sportler. */
function groessen(code){ const a = artikel(code); return a && Array.isArray(a.groessen) && a.groessen.length ? a.groessen : null; }
function hatGroessen(code){ return !!groessen(code); }
/* Größen beim Werkstattmaterial (ab 21.4.0): Bestand je Größe, Entnahme und Einpacken je Größe,
   Mindestbestand je Größe. Bekleidung = Artikel mit Größen außerhalb des Werkstattmaterials
   (Ausleihe an Sportler, Material → Bekleidung). */
function istKleidung(code){ return hatGroessen(code) && !istWMat(code); }
/** Mindestbestand einer Größe: eigener Wert (mindest_groesse) oder der allgemeine. */
function mindestGr(a, g){ const m = a && a.mindest_groesse; return m && m[g] != null ? num(m[g]) : num(a && a.mindestbestand); }
/** Ist Migration 21.4.0 gelaufen (Spalte mindest_groesse)? Ohne Artikel: ja annehmen. */
function grDa(){ const l = (DB && DB.artikel) || []; return !l.length || "mindest_groesse" in l[0]; }
/** Bestand je Größe im Lager (alle Räume, ohne Koffer): [[Größe, Menge], …], dazu „ohne Größe“, wenn etwas da ist. */
function grImLager(code){
  const raeume = orte().filter(o => !istKoffer(o));
  return groessenSpalten(code, null).map(g => [g, raeume.reduce((m, o) => m + amOrtGr(code, o, g), 0)]).filter(x => x[0] || x[1] !== 0);
}
/** Bestand einer Größe an einem Ort ("" = ohne Größe). */
function amOrtGr(code, ort, gr){ const z = ((DB.groesseBestand || {})[code] || {})[ort]; return z ? num(z[gr || ""]) : 0; }
/** Spalten für die Größen-Tabelle: Größenliste + Altbestand ohne/mit entfernter Größe an diesem Ort (oder allen Orten). */
function groessenSpalten(code, ort){
  const g = (groessen(code) || []).slice(), c = (DB.groesseBestand || {})[code] || {};
  (ort ? [ort] : Object.keys(c)).forEach(o => Object.keys(c[o] || {}).forEach(k => { if(num(c[o][k]) !== 0 && g.indexOf(k) < 0) g.push(k); }));
  return g;
}
function grName(gr){ return gr ? gr : "ohne Größe"; }
/** Ausgeliehen: Summe je Artikel (und Größe), optional für einen Sportler. */
function verliehen(code, gr, sportlerId){
  return (DB.ausgeliehen || []).filter(z => z.code === code && (gr === undefined || (z.groesse || "") === gr) &&
                                            (sportlerId === undefined || z.sportler_id === sportlerId)).reduce((m, z) => m + num(z.menge), 0);
}
function ausgeliehenVon(sportlerId){ return (DB.ausgeliehen || []).filter(z => z.sportler_id === sportlerId && num(z.menge) > 0); }

/** Orte, an denen der Artikel liegt, in der Reihenfolge der Lagerorte: [[Ort, Menge], …] */
function verteilung(b){
  const z = (DB.bestandOrt || {})[b.code] || {}, bekannt = lagerorte(true).map(o => o.name);
  return bekannt.concat(Object.keys(z).filter(o => bekannt.indexOf(o) < 0)).filter(o => num(z[o]) !== 0).map(o => [o, num(z[o])]);
}

function istLeistung(code){ const a = artikel(code); return !!a && a.art === "Pauschale"; }

/** Was ist für dieses Ticket am Arbeitsort greifbar? Eigene Reservierungen zählen als greifbar.
    Leistungen (Pauschalen) haben keinen Bestand und sind immer greifbar. */
function greifbar(code, ort, tid){
  if(istLeistung(code)) return Infinity;
  const b = bestand(code);
  if(!b) return 0;
  if(istKoffer(ort)) return amOrt(b, ort);
  return amOrt(b, ort) - reserviertAm(code, ort, tid);
}
/** Codes, von denen für dieses Ticket am Arbeitsort nicht genug da ist — unabhängig von der Lieferzeit. */
function fehlend(t){
  const bedarf = {};
  positionen(t.id).forEach(p => { if(p.code) bedarf[p.code] = (bedarf[p.code] || 0) + num(p.menge); });
  return Object.keys(bedarf).filter(c => bedarf[c] > greifbar(c, t.arbeitsort, t.id));
}
/* Lieferzeit wird in Werktagen (Mo–Fr) geführt, Feiertage zählen mit.
   Neue Artikel bekommen LIEFERZEIT_STANDARD vorausgefüllt (ab 20.1.0). */
const LIEFERZEIT_STANDARD = 3;
function werktageText(n){ return n + (n === 1 ? " Werktag" : " Werktage"); }
/** Kalendertage von heute, bis n Werktage (Mo–Fr) vergangen sind. Fr + 3 Werktage = Mi = 5 Tage. */
function werktageInTagen(n, ab){
  n = Math.max(0, Math.round(num(n)));
  const d = ab ? new Date(ab) : heute();
  let tage = 0;
  while(n > 0){
    d.setDate(d.getDate() + 1); tage++;
    const wt = d.getDay();
    if(wt !== 0 && wt !== 6) n--;
  }
  return tage;
}
/* Bestellte Teile im Ticket (ab 22.2.1): Offene Bestellungen aus der Bestellliste decken die
   Fehlmengen der Tickets, älteste Tickets zuerst. Ein gedecktes Teil fehlt weiter (es ist ja noch
   nicht da), muss aber nicht mehr bestellt werden; der Puffer rechnet dann mit der restlichen
   Lieferzeit ab dem Bestelltag statt mit der vollen Lieferzeit ab heute. */
/** Offene Bestellungen eines Artikels: Summe und letzter Bestelltag (null, wenn nichts bestellt ist). */
function offeneBestellung(code){
  const o = (DB.bestellungen||[]).filter(b => b.code === code);
  if(!o.length) return null;
  return { menge:o.reduce((m, b) => m + num(b.menge), 0), am:o.map(b => String(b.bestellt_am || "").slice(0, 10)).sort().pop() };
}
/** Wie viel von code fehlt diesem Ticket am Arbeitsort? */
function fehlMenge(t, code){
  const bedarf = positionen(t.id).filter(p => p.code === code).reduce((m, p) => m + num(p.menge), 0);
  return Math.max(0, bedarf - greifbar(code, t.arbeitsort, t.id));
}
/** Fehlende Codes dieses Tickets, die schon durch offene Bestellungen gedeckt sind. */
function bestelltFehlend(t){
  return fehlend(t).filter(c => {
    const o = offeneBestellung(c); if(!o) return false;
    const vorher = (DB.tickets||[]).filter(x => x.id < t.id).reduce((m, x) => m + fehlMenge(x, c), 0);
    return o.menge >= vorher + fehlMenge(t, c) - 1e-9;
  });
}
/** Fehlende Codes, die noch bestellt (oder besorgt) werden müssen. */
function zuBestellen(t){
  const b = bestelltFehlend(t);
  return fehlend(t).filter(c => b.indexOf(c) < 0);
}
/** Voraussichtlicher Liefertag eines bestellten Teils (YYYY-MM-DD): Bestelltag + Lieferzeit in Werktagen. */
function lieferTag(code){
  const o = offeneBestellung(code); if(!o || !o.am) return null;
  const ab = new Date(o.am + "T00:00:00"); if(isNaN(ab)) return null;
  ab.setDate(ab.getDate() + werktageInTagen(num((artikel(code) || {}).lieferzeit_tage), ab));
  return ab.getFullYear() + "-" + String(ab.getMonth() + 1).padStart(2, "0") + "-" + String(ab.getDate()).padStart(2, "0");
}
/** Längste Lieferzeit der noch zu bestellenden Teile in Werktagen (0, wenn nichts fehlt, alles bestellt ist oder keine Lieferzeit eingetragen ist). */
function beschaffungWerktage(t){
  return zuBestellen(t).reduce((max, c) => Math.max(max, num((artikel(c) || {}).lieferzeit_tage)), 0);
}
/** Kalendertage bis die bestellten Teile da sein sollten (0, wenn überfällig oder nichts bestellt). */
function lieferungTage(t){
  return bestelltFehlend(t).reduce((max, c) => Math.max(max, num(tageBis(lieferTag(c)))), 0);
}
/** Beschaffung in Kalendertagen ab heute — damit rechnet der Puffer. */
function beschaffung(t){
  return Math.max(werktageInTagen(beschaffungWerktage(t)), lieferungTage(t));
}
/** Schätzung der noch offenen Schritte (null ohne Zeitangaben). */
function ticketSchaetzung(t){ return typeof schaetzung === "function" ? schaetzung(positionen(t.id)) : null; }
/** Werkstattzeit eines Tickets in Minuten: laut offener Schritte, sonst intern 1 h. */
function werkstattMin(t){
  const s = ticketSchaetzung(t);
  return s ? s.min : OHNE_ZEIT_MIN;
}
/** Wer das Ticket bearbeitet ("" = noch nicht übernommen; die zählen zusammen). */
function ticketPerson(t){ return t.status === "angenommen" && t.uebernommen_von ? t.uebernommen_von : ""; }
/** Der Tag, an dem das Ticket eingeplant ist: soll fertig; nächstmöglich und überfällig heute; ohne Termin null. */
function arbeitsTag(t){
  const h = iso(heute());
  if(t.naechstmoeglich) return h;
  if(!t.soll_fertig) return null;
  const d = String(t.soll_fertig).slice(0, 10);
  return d < h ? h : d;
}
/** Geplante Zeit je Person und Tag: [{ wer, tag, min, tickets }]. */
function tagesLast(){
  const m = {};
  offeneTickets().forEach(t => {
    const tag = arbeitsTag(t); if(!tag) return;
    const wer = ticketPerson(t), k = wer + "|" + tag;
    if(!m[k]) m[k] = { wer, tag, min:0, tickets:[] };
    m[k].min += werkstattMin(t); m[k].tickets.push(t.id);
  });
  return Object.keys(m).map(k => m[k]);
}
/** Zu volle Tage, für die jetzt gewarnt wird (heute bis WARN_TAGE voraus). */
function volleTage(){
  return tagesLast().filter(x => x.min > WERKSTATT_MIN_TAG && tageBis(x.tag) <= WARN_TAGE)
    .sort((a, b) => a.tag < b.tag ? -1 : a.tag > b.tag ? 1 : a.wer < b.wer ? -1 : 1);
}
/** Warnung für dieses Ticket, wenn sein Tag zu voll ist (sonst null). */
function zuVoll(t){ return volleTage().find(x => x.tickets.indexOf(t.id) >= 0) || null; }
/** Text der Warnung (ab 21.12.1): Wochentag statt Datum, eigener Name und Höchstzeit nicht angezeigt. */
function volleTageText(x){
  const n = tageBis(x.tag);
  const tag = n <= 0 ? "Heute" : n === 1 ? "Morgen" : ["Sonntag","Montag","Dienstag","Mittwoch","Donnerstag","Freitag","Samstag"][new Date(x.tag + "T00:00:00").getDay()];
  const wer = x.wer === bearbeiter ? "" : x.wer ? " · " + x.wer : " · noch nicht übernommen";
  return tag + wer + " · ≈ " + dauerText(x.min) + " geplant";
}
/** Puffer: Tage bis soll fertig − Beschaffung. Am Soll-fertig-Tag wird noch gearbeitet (0 = heute machen). */
function puffer(t){
  if(t.naechstmoeglich) return null;
  const bis = tageBis(t.soll_fertig);
  if(bis === null) return null;
  return bis - beschaffung(t);
}
function pufferText(t){
  if(t.naechstmoeglich) return { txt:"sofort", farbe:"var(--sprint)" };
  const p = puffer(t);
  if(p === null) return { txt:"—", farbe:"var(--ink-2)" };
  return { txt:p + " T", farbe: p <= 1 ? "var(--sprint)" : p <= 4 ? "var(--warn)" : "var(--ok)" };
}
/** Reihenfolge der offenen Tickets: „nächstmöglich“ zuerst, dann nach „soll fertig“
    (frühestes zuerst, ohne Termin ans Ende). Bei gleichem Termin der größere
    Arbeitszeit zuerst, dann stehendes Rad
    vor fahrendem, zuletzt das ältere Ticket. */
function sortiert(list){
  const min = t => werkstattMin(t);
  return list.slice().sort((a,b) => {
    if(!!a.naechstmoeglich !== !!b.naechstmoeglich) return a.naechstmoeglich ? -1 : 1;
    if(!a.naechstmoeglich){
      const da = a.soll_fertig || "", db = b.soll_fertig || "";
      if(da !== db){ if(!da) return 1; if(!db) return -1; return da < db ? -1 : 1; }
    }
    const ma = min(a), mb = min(b);
    if(ma !== mb) return mb - ma;
    if(!!a.fahrbereit !== !!b.fahrbereit) return a.fahrbereit ? 1 : -1;
    return a.id - b.id;
  });
}
function offeneTickets(){ return DB.tickets || []; }

/** Warnungen: anstehende Rennen, deren Koffer unvollständig ist. */
function kofferWarnungen(){
  // Je Koffer nur das nächste Rennen (ab 21.14.1); termine kommen nach Datum sortiert
  const out = [], gesehen = {};
  (DB.termine||[]).slice().sort((a, b) => String(a.datum).localeCompare(String(b.datum))).forEach(t => {
    const tage = tageBis(t.datum);
    if(tage === null || tage < 0 || tage > 10 || !t.koffer || gesehen[t.koffer]) return;
    gesehen[t.koffer] = true;
    const fehlt = (DB.koffer||[]).filter(k => k.ort === t.koffer && num(k.fehlt) > 0);
    if(fehlt.length) out.push({ termin:t, tage, fehlt });
  });
  return out;
}

/* ===============================================================
   Rahmen
   ===============================================================*/
/* ---------- Hilfe am Seitenende (ab 22.27.5) ----------
   Erklärungen stehen nicht mehr auf den Seiten. Die Ansichten melden sie beim Zeichnen
   mit hilfe(titel, text) an; gibt es welche, zeigt render() unten den Knopf „Hilfe“.
   Gibt "" zurück, passt also auch mitten in eine HTML-Kette. Fenster (modal) melden
   nichts an: Dort gehört höchstens ein kurzer Satz hin. */
let hilfeListe = null, hilfeSeite = [];
function hilfe(titel, text){
  if(hilfeListe && !hilfeListe.some(x => x[0] === titel)) hilfeListe.push([titel, text]);
  return "";
}
function mitHilfe(ansicht){
  hilfeListe = [];
  try{
    const html = ansicht();
    hilfeSeite = hilfeListe;
    return html + (hilfeSeite.length ? '<div class="hilfezeile"><button class="btn small" data-a="hilfe"><span aria-hidden="true">?</span> Hilfe</button></div>' : '');
  } finally { hilfeListe = null; }
}
function hilfeZeigen(){
  modal('<h3>Hilfe</h3><div class="hilfe">' + hilfeSeite.map(x => '<p><strong>' + esc(x[0]) + '</strong><br>' + esc(x[1]) + '</p>').join("") + '</div>' +
        '<div class="row"><span class="sp"></span><button class="btn primary" data-a="modalZu">Schließen</button></div>');
}
function render(){
  const navY = window.scrollY;   // Scrollstand der bisherigen Ansicht (für „Zurück“, ab 21.13.1)
  $("ver").textContent = APP_VERSION;
  if((anm && !anm.imModal) || !aktiveSitzung() || !GERAET.standort){ navLeeren(); anmeldungZeigen(); return; }
  if(!DB) return;
  const sp = rolle() === "sportler";
  $("tabs").hidden = sp;
  $("wer").hidden = false; $("scanBtn").hidden = sp;
  glockeAnzeigen();   // ab 22.1.0
  $("wer").textContent = werText();
  if(sp){ renderBanner(); app.innerHTML = mitHilfe(sportlerView); zeigeStand(); navMerken(navY); return; }
  if(view.tab === "neu" && !darf("arbeiten")) view.tab = "tickets";
  const reiter = view.tab === "neu" ? "tickets" : view.tab;   // "Neu" gehört zu Tickets
  document.querySelectorAll(".tab").forEach(b => b.setAttribute("aria-selected", String(b.dataset.tab === reiter)));
  renderBanner();
  const v = view.tab;
  app.innerHTML = mitHilfe(() =>
    v === "neu"      ? neuView() :
    v === "material" ? materialView() :
    v === "raeder"   ? raederView() :
    v === "mehr"     ? mehrView() :
    (view.ticket ? detailView(view.ticket) : boardView()));
  zeigeStand();
  navMerken(navY);
}
function renderBanner(){
  let h = "";
  // Gelbe Hinweise nur auf der Ticketliste und bei Sportlern (ab 22.27.5), Wichtiges (rot, Demo) überall
  const start = rolle() === "sportler" || (view.tab === "tickets" && !view.ticket);
  if(offline){
    const q = warteschlange().length;
    h += '<div class="banner rot">Offline — Stand von ' + (stand ? stand.toLocaleString("de-DE",{day:"2-digit",month:"2-digit",hour:"2-digit",minute:"2-digit"}) : "?") +
         '. Die Anzeige kann veraltet sein. Neue Tickets werden gespeichert und nachgesendet' + (q ? ' (' + q + ' wartend)' : '') + '.</div>';
  }
  const abgelehnt = fehlerListe().length;
  if(abgelehnt){
    h += '<div class="banner rot">' + abgelehnt + ' offline erfasste(s) Ticket(s) konnten nicht angelegt werden. ' +
         '<button class="btn small" data-a="fehlerZeigen" style="margin-left:6px">ansehen</button></div>';
  }
  // Rennen bald, Koffer unvollständig: eine kurze Zeile (ab 21.14.0), Einzelheiten im Koffer
  if(start) kofferWarnungen().forEach(w => {
    h += '<div class="banner gelb kurz"><span><strong>' + esc(w.termin.name) + '</strong> ' +
         (w.tage === 0 ? 'heute' : w.tage === 1 ? 'morgen' : 'in ' + w.tage + ' Tagen') +
         ' · ' + esc(w.termin.koffer) + ': ' + w.fehlt.length + (w.fehlt.length === 1 ? ' fehlt' : ' fehlen') + '</span>' +
         '<button class="btn small" data-a="kofferAuf" data-x="' + esc(w.termin.koffer) + '">öffnen</button></div>';
  });
  // Probebetrieb / nur lesen (ab 22.4.0)
  const meinSt = ICH && (ICH.standorte || []).find(x => x.id === GERAET.standort);
  if(meinSt && meinSt.nur_lesen){
    h += '<div class="banner rot">' + (meinSt.org_status === "gesperrt" ? 'Diese Werkstatt ist gesperrt' : 'Diese Werkstatt ist noch nicht freigegeben') +
         ' – ihr könnt alles ansehen, aber nichts ändern. Fragen an den Betreiber: siehe <button class="btn small link" data-a="datenschutz" style="padding:0">Impressum</button>.</div>';
  } else if(meinSt && meinSt.probe_bis && darf("manager")){
    const tage = Math.ceil((new Date(meinSt.probe_bis) - Date.now()) / 864e5);
    if(start && tage <= 7) h += '<div class="banner gelb kurz"><span>Probebetrieb noch ' + Math.max(tage, 0) + (tage === 1 ? ' Tag' : ' Tage') + '. Der Betreiber gibt eure Werkstatt in der Zeit frei.</span></div>';
  }
  // Demo-Werkstatt (ab 22.9.0): Hinweis statt Spenden- und E-Mail-Erinnerung
  if(ICH && ICH.demo){
    h += '<div class="banner gelb kurz"><span><strong>Demo</strong> · Beispieldaten zum Ausprobieren, nachts zurückgesetzt. ' +
         '<button class="btn small link" data-a="demoEigene" style="padding:0">Eigene Werkstatt anmelden</button></span>' +
         '<button class="btn small" data-a="demoVerlassen">Verlassen</button></div>';
    $("banner").innerHTML = h;
    return;
  }
  if(!start){ $("banner").innerHTML = h; return; }
  // Datensicherung fällig (ab 22.22.0, js/sicherung.js): nur Werkstatt-Manager
  h += sicherungBanner();
  // Spendenhinweis (ab 22.5.0): Monats-Rechenzeit ab 60 %, nur Werkstatt-Manager, „später“ = 30 Tage Ruhe
  if(ICH && ICH.spenden_hinweis && darf("manager") && !ICH.gesamt_admin && Number(localStorage.getItem("wSpendeSpaeter") || 0) < Date.now()){
    h += '<div class="banner gelb kurz"><span>Die App läuft auf einem kostenlosen Tarif, der diesen Monat knapp wird. Hilft sie euch? Eine kleine Spende hält sie am Laufen.</span>' +
         '<span><button class="btn small" data-a="geheMehr" data-x="spenden">mehr</button> <button class="btn small link" data-a="spendeSpaeter">später</button></span></div>';
  }
  if(ICH && ICH.orgs_eilig && darf("admin")){
    h += '<div class="banner gelb kurz"><span>' + ICH.orgs_eilig + (ICH.orgs_eilig === 1 ? ' neue Werkstatt wartet' : ' neue Werkstätten warten') + ' auf Freigabe.</span>' +
         '<button class="btn small" data-a="geheMehr" data-x="werkstaetten">ansehen</button></div>';
  }
  // E-Mail fehlt noch (ab 22.0.0): Erinnerung, „später“ blendet sie 7 Tage aus
  if(ICH && ICH.konto_id && !ICH.email && "email" in ICH && Number(localStorage.getItem("wMailSpaeter") || 0) < Date.now()){
    h += '<div class="banner gelb kurz"><span>Bitte E-Mail hinterlegen – damit meldest du dich künftig an.</span>' +
         '<span><button class="btn small" data-a="mailHinterlegen">jetzt</button> <button class="btn small link" data-a="mailSpaeter">später</button></span></div>';
  }
  $("banner").innerHTML = h;
}

/* ---------------------------------------------------------------
   Standort-Kürzel ausblenden (ab 19.1.0): Alle Nummern tragen intern das
   Kürzel des Standorts (HGW-HSG-TR-BR-0042, SN-B-101). Angezeigt und auf
   Etiketten als Text gedruckt wird die Nummer ohne das eigene Kürzel
   (HSG-TR-BR-0042, B-101). Im QR-Code, in data-x, in Eingabefeldern, im
   Export und in der Datenbank bleibt die volle Nummer, damit die Zuordnung
   zum Standort fest bleibt. Umgesetzt als ein Durchgang über die Textknoten
   (start.js beobachtet die Seite), damit keine Anzeige vergessen wird.
----------------------------------------------------------------*/
let kuerzelMuster = null, kuerzelMusterFuer = "";
function kuerzelRegex(){
  const k = typeof kuerzel === "function" ? kuerzel() : "";
  if(!/^[A-Z]{2,3}$/.test(k)) return null;
  if(k !== kuerzelMusterFuer){
    // nur ganze Nummern: Kürzel-, dann Teile aus A–Z/0–9, letzte endet auf einer Ziffer
    kuerzelMuster = new RegExp("(^|[^A-Za-z0-9-])" + k + "-((?:[A-Z0-9]+-)*[A-Z0-9]*[0-9])(?![A-Za-z0-9-])", "g");
    kuerzelMusterFuer = k;
  }
  return kuerzelMuster;
}
const KUERZEL_NICHT_IN = { TEXTAREA:1, SCRIPT:1, STYLE:1, INPUT:1 };
/** Entfernt das eigene Kürzel aus den Textknoten unter root (nur Anzeige). */
function kuerzelAusblenden(root){
  const re = kuerzelRegex(); if(!re || !root) return;
  const pruefe = t => {
    const el = t.parentNode;
    if(!el || KUERZEL_NICHT_IN[el.nodeName] || (el.closest && el.closest("[contenteditable],textarea"))) return;
    re.lastIndex = 0;
    if(!re.test(t.nodeValue)) return;
    t.nodeValue = t.nodeValue.replace(re, "$1$2");
  };
  if(root.nodeType === 3){ pruefe(root); return; }
  if(root.nodeType !== 1 || KUERZEL_NICHT_IN[root.nodeName]) return;
  const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  let n; while((n = w.nextNode())) pruefe(n);
}

/* ---------------------------------------------------------------
   Modal
----------------------------------------------------------------*/
function modal(html){ $("modal").innerHTML = '<div class="overlay" data-a="modalHintergrund"><div class="sheet">' + html + '</div></div>'; }
/** Sicherheitsabfrage für Löschen und Nummer ändern (ab 22.27.3): eigenes Fenster,
    der Knopf wird erst nach SICHER_SEKUNDEN aktiv. html ist fertiges HTML (vorher esc()),
    ok läuft beim Bestätigen. */
const SICHER_SEKUNDEN = 3;
let sicherOkFn = null;
function sicherFrage(titel, html, knopf, ok, rot){
  sicherOkFn = ok;
  modal('<h3>' + esc(titel) + '</h3>' + html +
    '<div class="row wrapr" style="gap:8px;margin-top:16px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
    '<button class="btn ' + (rot ? "rot" : "primary") + ' warte" id="sicherKnopf" data-a="sicherOk" disabled><span></span></button></div>');
  const k = $("sicherKnopf"), t = k.firstElementChild;
  let rest = SICHER_SEKUNDEN;
  const tick = () => {
    if(!k.isConnected) return;                       // Fenster zu oder ersetzt
    if(rest > 0){ t.textContent = knopf + " in " + rest + " s"; rest--; setTimeout(tick, 1000); return; }
    k.disabled = false; k.classList.remove("warte"); t.textContent = knopf;
  };
  tick();
}
function modalZu(){ scanStopp(); nfcStopp(); $("modal").innerHTML = ""; }

/* ---------------------------------------------------------------
   Zurück-Taste / Zurück-Wischen (ab 21.13.1)
   Die App ist eine einzige Seite. Ohne eigenen Verlauf schließt „Zurück“
   auf dem Handy sofort die ganze App. Deshalb merkt sich render() jede
   Ansicht (Reiter, offenes Ticket, Rad, Koffer, Unterseite unter „Mehr“ …)
   in einem eigenen Stapel. Solange man angemeldet ist, liegt genau ein
   zusätzlicher Eintrag im Browser-Verlauf. „Zurück“ verbraucht ihn, dann:
   1. offenes Fenster schließen (Kamera aus),
   2. im nicht gespeicherten „Neues Ticket“ erst nachfragen,
   3. vorige Ansicht wiederherstellen (samt Scrollstand), sonst zur
      Ticketübersicht,
   4. auf der Ticketübersicht ohne Vorgeschichte: Hinweis „Zum Schließen
      noch einmal zurück“. Nur in den nächsten 3 Sekunden fehlt der
      Zusatzeintrag, dann schließt das nächste „Zurück“ die App. Eine App
      darf sich nicht selbst schließen, daher diese Form der Bestätigung.
   Geht man in der App selbst zurück (z. B. „← Alle Tickets“), wird der
   Stapel bis dorthin gekürzt, damit „Zurück“ nicht wieder vorwärts springt.
   Das Formular „Neues Ticket“ wird nicht als Ziel gemerkt (nach dem
   Speichern wäre es leer).
   Chrome überspringt Verlaufseinträge, die ohne Antippen entstanden sind.
   Deshalb wird der Eintrag zusätzlich bei jeder Berührung geprüft.
----------------------------------------------------------------*/
const NAV_FELDER = ["tab","ticket","mat","koffer","artikel","rt","rad","sitz","masse","mehr","ukKat","vgMk"];
const NAV_MAX = 30;
const NAV_SCHLIESSEN_MS = 3000;
let navStapel = [];        // frühere Ansichten: { z, k, y }
let navJetzt = null;       // aktuelle Ansicht: { z, k } — null = nicht angemeldet / noch nichts gezeichnet
let navSchutzDa = false;   // liegt unser Zusatzeintrag im Browser-Verlauf?
let navIgnorieren = false; // das nächste popstate stammt von uns selbst (Eintrag entfernt)
let navWiederher = false;  // render() läuft wegen „Zurück“ — nichts neu merken
let navSchliessen = 0;     // bis zu diesem Zeitpunkt schließt „Zurück“ die App
let navPruefTimer = null, navSchliessTimer = null;

function navZustand(){ const z = {}; NAV_FELDER.forEach(f => z[f] = view[f] === undefined ? null : view[f]); return z; }
function modalOffen(){ const m = $("modal"); return !!(m && m.firstElementChild); }
function navNoetig(){ return Date.now() >= navSchliessen && (!!navJetzt || modalOffen()); }
function navStart(){ return view.tab === "tickets" && !view.ticket; }

/** Hat das Formular „Neues Ticket“ Eingaben, die beim Zurückgehen verloren gingen? */
function neuHatInhalt(){
  if(view.tab !== "neu" || typeof neu === "undefined" || !neu) return false;
  return !!(String(neu.problem || "").trim() || String(neu.anlass || "").trim() || neu.rad ||
            (neu.stuecke || []).length || (neu.pos || []).length || (neu.fotos || []).length ||
            neu.soll_fertig || neu.zuweisen);
}

function navLeeren(){ navStapel = []; navJetzt = null; navPruefen(); }

/** Nach jedem render(): Ansichtswechsel erkennen und die alte Ansicht merken. */
function navMerken(altY){
  const z = navZustand(), k = JSON.stringify(z);
  if(navJetzt && navJetzt.k !== k && !navWiederher){
    const i = navStapel.findIndex(e => e.k === k);
    if(i >= 0) navStapel.length = i;                 // in der App zu einer früheren Ansicht zurück
    else if(navJetzt.z.tab !== "neu"){
      navStapel.push({ z: navJetzt.z, k: navJetzt.k, y: altY || 0 });
      if(navStapel.length > NAV_MAX) navStapel.shift();
    }
  }
  if(!navJetzt || navJetzt.k !== k) nutzMerken({});
  navJetzt = { z, k };
  navPruefen();
}

/** Zusatzeintrag im Verlauf anlegen, wenn nötig; überflüssigen etwas später entfernen. */
function navPruefen(){
  if(navNoetig()){
    if(!navSchutzDa && !navIgnorieren){
      try{ history.pushState({ werkstatt:1 }, ""); navSchutzDa = true; }catch(e){}
    }
    return;
  }
  // Entfernen erst nach dem aktuellen Ablauf: oft folgt gleich die nächste Ansicht
  clearTimeout(navPruefTimer);
  navPruefTimer = setTimeout(() => {
    if(navSchutzDa && !navNoetig()){ navSchutzDa = false; navIgnorieren = true; try{ history.back(); }catch(e){ navIgnorieren = false; } }
  }, 0);
}

/** Einen Schritt zurück: vorige Ansicht, sonst Ticketübersicht, sonst Schließen anbieten. */
function navSchritt(){
  const e = navStapel.pop();
  if(e){
    NAV_FELDER.forEach(f => view[f] = e.z[f]);
    if(e.z.sitz && typeof sp !== "undefined" && sp && sp.rad !== e.z.sitz) sp = null;
  } else if(!navStart() && rolle() !== "sportler"){
    view.tab = "tickets"; view.ticket = null;
  } else {
    navSchliessen = Date.now() + NAV_SCHLIESSEN_MS;
    toast("Zum Schließen der App noch einmal zurück");
    clearTimeout(navSchliessTimer);
    navSchliessTimer = setTimeout(() => { navSchliessen = 0; navPruefen(); }, NAV_SCHLIESSEN_MS);
    return;
  }
  view.suche = massZurueck();   // nach „Vorbau 80“ zurück zum Ergebnis (ab 22.24.0)
  navWiederher = true;
  try{ render(); } finally { navWiederher = false; }
  window.scrollTo(0, (e && e.y) || 0);
}

function navVerwerfenFragen(){
  modal('<h3>Ticket verwerfen?</h3><p>Das neue Ticket ist noch nicht gespeichert. Deine Eingaben gehen verloren.</p>' +
        '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Weiter bearbeiten</button><span class="sp"></span>' +
        '<button class="btn rot" data-a="navVerwerfen">Verwerfen</button></div>');
}
/** Aus dem Fenster „Ticket verwerfen?“ (Aktion, siehe aktionen.js). */
function navVerwerfen(){ $("modal").innerHTML = ""; neu = null; navSchritt(); navPruefen(); }

window.addEventListener("popstate", () => {
  navSchutzDa = false;
  if(navIgnorieren){ navIgnorieren = false; navPruefen(); return; }
  if(!navJetzt && !modalOffen()) return;            // nicht angemeldet: normales Verhalten
  if(modalOffen()){
    if(typeof anm !== "undefined" && anm && anm.imModal && A.anmAbbrechen) A.anmAbbrechen();
    else modalZu();
  } else if(neuHatInhalt()){
    navVerwerfenFragen();
  } else {
    navSchritt();
  }
  navPruefen();
});

/* Fenster öffnen/schließen (modal(), Neuigkeiten, Anmeldung im Fenster …)
   ändert #modal — dann den Zusatzeintrag prüfen. */
if($("modal")) new MutationObserver(navPruefen).observe($("modal"), { childList:true });
/* Bei jeder Berührung prüfen: so entsteht der Eintrag mit Nutzeraktion
   und wird von Chrome nicht übersprungen. */
document.addEventListener("pointerdown", () => { if(Date.now() >= navSchliessen) navPruefen(); }, true);

/* ---------------------------------------------------------------
   Nutzungsauswertung (ab 22.0.0): welche Ansichten und Knöpfe benutzt
   werden und welche Fehler auftreten — ohne Eingaben, ohne IDs von
   Artikeln, Rädern oder Sportlern. Gesammelt wird auf dem Gerät und
   höchstens alle 5 Minuten oder beim Verlassen geschickt (nutzung_melden);
   die Datenbank wird dafür nie extra geweckt. Die Kennung der Person
   bildet die Datenbank pseudonym. Kein Hinweis in „Was ist neu?“.
----------------------------------------------------------------*/
let nutzPuffer = [], nutzLetzt = Date.now();
const nutzSitzung = Math.random().toString(36).slice(2, 12);
function nutzAnsicht(){
  if(typeof view !== "object" || !view) return "";
  let n = view.tab || "";
  if(n === "mehr" && view.mehr) n += "/" + view.mehr;
  else if(n === "material" && view.mat) n += "/" + view.mat + (view.artikel ? "/artikel" : "");
  if(typeof anm === "object" && anm) n = "anmelden/" + (anm.schritt || "");
  return n.slice(0, 40);
}
function nutzMerken(e){
  try{
    if(typeof aktiveSitzung !== "function" || !aktiveSitzung() || nutzPuffer.length >= 300) return;
    nutzPuffer.push(Object.assign({ t:new Date().toISOString(), s:nutzSitzung, v:nutzAnsicht(), q:!!(view && view.suche) }, e));
  }catch(x){}
}
function nutzSenden(beimVerlassen){
  const s = typeof aktiveSitzung === "function" ? aktiveSitzung() : null;
  if(!nutzPuffer.length || offline || !s || !jwt) return;
  const p = nutzPuffer; nutzPuffer = []; nutzLetzt = Date.now();
  const body = { p_ereignisse:p, p_version:typeof APP_VERSION === "string" ? APP_VERSION : null };
  if(beimVerlassen){
    // keepalive: die Anfrage läuft weiter, auch wenn die Seite geschlossen wird
    try{ fetch(API_URL + "/rpc/nutzung_melden", { method:"POST", keepalive:true, body:JSON.stringify(body),
      headers:{ "Authorization":"Bearer " + jwt, "Content-Type":"application/json", "X-Sitzung":s.token, "X-Standort":GERAET.standort ? String(GERAET.standort) : "" } }).catch(() => {}); }catch(e){}
  } else rpc("nutzung_melden", body).catch(() => {});
}
// Nur mitschicken, wenn ohnehin gerade Daten geladen werden (Neon nicht extra wecken)
function nutzVielleichtSenden(){ if(Date.now() - nutzLetzt >= 5 * 60e3) nutzSenden(false); }
