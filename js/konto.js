/* js/konto.js — Konten, Sitzungen, Standort, Rollen in der Oberfläche, Anmeldung,
   Konten-/Standortverwaltung, Briefkopf, Ansicht für Sportler.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

/* ---------------------------------------------------------------
   Konten, Sitzungen, Standort (seit 14.0.0)
   Das Gerät merkt sich seinen Standort und den Modus:
   - „handy“: eine Person, bleibt angemeldet (90 Tage oder 12 Stunden)
   - „werkstatt“: mehrere Personen gleichzeitig eingetragen, alle werden
     um 23 Uhr ausgetragen. Gebucht wird mit der aktiven Person; sind
     mehrere eingetragen, fragt die App „Wer macht das?“.
   Jede Anfrage trägt den Sitzungsschlüssel (X-Sitzung) und den
   Standort (X-Standort); was erlaubt ist, entscheidet die Datenbank.
----------------------------------------------------------------*/
class AbgemeldetFehler extends Error {}

function lies(k, d){ try{ const v = JSON.parse(localStorage.getItem(k) || "null"); return v == null ? d : v; }catch(e){ return d; } }
const GERAET = Object.assign({ standort:null, standortName:"", modus:"handy" }, lies("wGeraet", {}));
let SITZUNGEN = lies("wSitzungen", []);   // [{ token, bis, konto_id, name, pin_laenge, gesamt_admin, sportler_id, standorte:[{id,name,rolle,rollen}] }]
let aktivKonto = lies("wAktiv", null);
let ICH = null;          // Antwort von ich() für die aktive Person (rolle = Hauptrolle, rollen = alle am Standort)
let STANDORT = null;     // Name, Briefkopf und Bank des Standorts (ohne Logos)
let anm = null;          // Anmeldung in Arbeit (siehe anmeldungHtml)

function merkeGeraet(){ try{ localStorage.setItem("wGeraet", JSON.stringify(GERAET)); }catch(e){} }
function sitzungen(){ const jetzt = Date.now(); SITZUNGEN = SITZUNGEN.filter(s => s && s.token && new Date(s.bis).getTime() > jetzt); return SITZUNGEN; }
function merkeSitzungen(){
  sitzungen();
  if(!SITZUNGEN.some(s => s.konto_id === aktivKonto)) aktivKonto = SITZUNGEN.length ? SITZUNGEN[0].konto_id : null;
  try{ localStorage.setItem("wSitzungen", JSON.stringify(SITZUNGEN)); localStorage.setItem("wAktiv", JSON.stringify(aktivKonto)); }catch(e){}
}
function aktiveSitzung(){ const l = sitzungen(); return l.find(s => s.konto_id === aktivKonto) || l[0] || null; }
function sitzungFuer(kontoId){ return sitzungen().find(s => s.konto_id === kontoId) || null; }
function sitzungEntfernen(kontoId){ SITZUNGEN = SITZUNGEN.filter(s => s.konto_id !== kontoId); merkeSitzungen(); }
/** Hauptrolle am Standort (die stärkste): manager | trainer | geschaeftsstelle | sportler */
function rolle(){ return ICH ? ICH.rolle : null; }
/** Alle Rollen am Standort (ab 18.0.0 mehrere möglich, z. B. Trainer + Sportler) */
function rollen(){ return ICH ? (ICH.rollen || (ICH.rolle ? [ICH.rolle] : [])) : []; }
const ROLLEN_TEXT = { admin:"Gesamt-Admin", manager:"Werkstatt-Manager", trainer:"Trainer/Mechaniker", geschaeftsstelle:"Geschäftsstelle", sportler:"Sportler" };
const ROLLEN_REIHE = ["admin", "manager", "trainer", "geschaeftsstelle", "sportler"];
/** „Trainer/Mechaniker + Sportler“ — x: Objekt mit rollen (Liste) oder rolle */
function rollenText(x){
  const l = x ? (x.rollen || (x.rolle ? [x.rolle] : [])) : [];
  return l.slice().sort((a, b) => ROLLEN_REIHE.indexOf(a) - ROLLEN_REIHE.indexOf(b)).map(r => ROLLEN_TEXT[r] || r).join(" + ");
}
function standortVon(s, st){ return ((s && s.standorte) || []).find(y => y.id === st) || null; }
function rolleAm(s, st){ const x = standortVon(s, st); return x ? x.rolle : ""; }
/** arbeiten: buchen, Tickets, Stammdaten, neue Kategorien/Tags · manager: löschen, umbenennen, Preise, Konten · rechnen: Rechnungen, Briefkopf.
    Mehrere Rollen: es zählt, was eine davon darf. */
function darf(was){
  const r = rollen(), hat = l => l.some(x => r.indexOf(x) >= 0);
  if(was === "arbeiten") return hat(["admin", "manager", "trainer"]);
  if(was === "manager")  return hat(["admin", "manager"]);
  if(was === "rechnen")  return hat(["admin", "manager", "geschaeftsstelle"]);
  if(was === "admin")    return !!(ICH && ICH.gesamt_admin);   // Gesamt-Admin: Standorte verwalten, nicht in fremde Daten
  return false;
}
/** Eingetragene Personen am Werkstatt-Laptop (ohne reine Sportler) */
function werkstattPersonen(){ return GERAET.modus === "werkstatt" ? sitzungen().filter(s => rolleAm(s, GERAET.standort) !== "sportler") : []; }

/* Bekannte Geräte (ab 22.13.0): Der Gesamt-Admin braucht auf einem neuen Gerät
   zusätzlich zum Passwort den E-Mail-Code. Nach der Anmeldung schickt die
   Datenbank einen Geräteschlüssel (geraet_token); die App merkt ihn sich je
   Konto und schickt bei jeder Anmeldung alle mit (durch Komma getrennt). */
function vertrautMerken(r){
  if(!r || !r.geraet_token || !r.konto) return;
  const v = lies("wVertraut", {}); v[r.konto.konto_id] = r.geraet_token;
  try{ localStorage.setItem("wVertraut", JSON.stringify(v)); }catch(e){}
}
function vertrautListe(){ return Object.values(lies("wVertraut", {})).filter(t => /^[0-9a-f]{20,100}$/.test(t)).slice(0, 20).join(",") || null; }
/** h•••@gmx.de */
function mailVerdeckt(m){ const p = String(m || "").split("@"); return p.length === 2 ? p[0].slice(0, 1) + "•••@" + p[1] : ""; }

/** Antwort von anmelden / einladung_einloesen übernehmen */
function sitzungUebernehmen(r){
  vertrautMerken(r);
  const s = Object.assign({ token:r.token, bis:r.gueltig_bis }, r.konto);
  if(GERAET.modus !== "werkstatt") SITZUNGEN = [];
  SITZUNGEN = SITZUNGEN.filter(x => x.konto_id !== s.konto_id).concat([s]);
  aktivKonto = s.konto_id;
  merkeSitzungen();
  if(!(s.standorte || []).some(x => x.id === GERAET.standort) && (s.standorte || []).length){
    GERAET.standort = s.standorte[0].id; GERAET.standortName = s.standorte[0].name; merkeGeraet();
  }
}

/* ---------- Rollen in der Oberfläche ----------
   Die Datenbank prüft jede Änderung selbst. Die App blendet nur aus,
   was die Rolle nicht darf, damit niemand ins Leere tippt. */
const IMMER_OK = ["hilfe","anmZweitOk","anmZweitSchicken","kontEntsperren","glockeTeam","demoStart","demoVerlassen","demoEigene","spendeSpaeter","orgStatus","regStart","regMailOk","regCodeOk","regZurueck","impressum","partnerVerbinden","leihLinkAnnehmen","linkWeg","linkZurueck","linkMailOk","linkCodeOk","glockeSportler","anmMail","anmMailOk","anmMailCodeOk","mailHinterlegen","mailZurueck","mailSchicken","mailCodeOk","mailSpaeter","anmWahl","anmName","anmNameOk","anmCode","anmCodeOk","anmCodePinOk","anmUmstiegOk","anmOk","anmZurueck","anmStandort","anmGeraet","anmAbbrechen",
  "kontoMenue","kontoAktiv","kontoAustragen","kontoAlleAus","personEintragen","standortWechseln","standortWahl","pinAendern","pinAendernOk","abmelden",
  "geraetEinstellen","geraetModus","werWahl","werWahlAbbrechen","codeKopieren","codeTeilen",
  "kontNeu","kontNeuOk","kontBearbeiten","kontSpeichern","kontCode","kontAktiv","sportlerZugang","standortNeu","standortNeuOk","standortHin",
  "stManagerNeu","stManagerNeuOk","stManagerCode","stManagerAktiv",
  "briefkopfSpeichern","logoWeg","spProblem","spProblemOk","spFotosOk","spTicket","spZurueck","pushEin","pushAus","modalZu","modalHintergrund","neuigkeiten","neuGelesen","neuAlle","neuSchliessen","umstiegStart","umstiegWeg","navVerwerfen","datenschutz"];
const LESEN_OK = ["tourSpaeter","tourMiniWeiter","tourStopp","tourSchritt","tourPasst","tourAus","tourEin","partnerAuf","protFilter","protMehr","tab","filter","verlaufArt","verlaufMehr","verlaufNeu","verlaufTicket","verlaufRad","mat","matFilter","kofferAuf","kofferZu","rt","radAuf","radZu","spAuf","spZu","spModus",
  "geheMehr","mehrZu","teilZeigen","teilZuRad","oeffnen","zurueck","scan","drucken","artikelMenue","export","rechnungZeigen","rechnungDrucken","postenZeigen","fotoZeigen","mZeigen","mZurueck","uebZeigen","uebVergleich","stueckMedien",
  "bestellZu","bestellKopieren","bestellWarenkorb","bestellWarenkorbOk","buchungenArtikel","serieEtiketten","stueckEtikett","artikelEtikett","radEtikett","radEtikettenAlle","etDrucken","etSammeln","etZurueck","etBilder","etTeilen","sortWahl",
  "vorlagenVerwalten","vorlageForm","vorlageSpeichern","vorlageLoeschen","vorlageTest","dlEntfernen","dlLeeren","dlDrucken","dlAlle","dlKeine","dlAuswahl","zurDruckliste",
  "zeigAus","katFilter","ukFilter","gtFilter","gtOffen","katKlapp","katAlle","serieAuf","ukKatAuf","ukKatZu","fehlerZeigen","fehlerVerwerfen","invFilter",
  "artikelZu","lFilterAuf","lFilterWeg","rFilterAuf","rFilterWeg","radGrKlapp","radFilterTyp","radFilterOrt","etArt","etArtAendern","massWahl","massArtikel"];
const RECHNEN_NUR = ["rechnungErstellen","rechnungStatus","rStorno","rStornoOk"];
const MANAGER_NUR = ["leihAnnehmen","eigentumAnbieten","eigentumAnbietenOk","eigentumZurueck","eigentumAnnehmen","eigentumAblehnen","leihAnnehmenOk","leihAblehnen","rueckgabeMelden","rueckgabeBestaetigen","fwJa","fwNein","partnerBeenden","ktPartner","ktPartnerOk","sportlerLink","gruppenLink","terminWeg","fotoLoeschen","ukHoch","ukUmbenennen","ukNameSpeichern","ukLoeschen","katUmbenennen","katNameSpeichern",
  "stueckLoeschen","serieLoeschen","artikelLoeschen","radNrSpeichern","invIntervallSpeichern","ktKuerzel","ktKuerzelOk","anhAnlegen","anhAktiv","kontNeuLink","sicherungStart","sicherungSpaeter","sicherungLaden","sicherungTeilen","sicherungEinstellen"];
const LESEN_C_OK = ["suche","uzTag","etVorlage","etMitCode","logoDatei","lOrtWahl"];
function aktionErlaubt(a){
  if(IMMER_OK.indexOf(a) >= 0) return true;
  const r = rolle();
  if(r === "geschaeftsstelle") return LESEN_OK.indexOf(a) >= 0 || RECHNEN_NUR.indexOf(a) >= 0;
  if(r === "sportler") return LESEN_OK.indexOf(a) >= 0;
  if(RECHNEN_NUR.indexOf(a) >= 0 && !darf("rechnen")) return false;
  if(MANAGER_NUR.indexOf(a) >= 0 && !darf("manager")) return false;
  return true;
}
function eingabeErlaubt(c){ return darf("arbeiten") || LESEN_C_OK.indexOf(c) >= 0; }
(function rollenCss(){
  const nicht = l => l.map(a => ':not([data-a="' + a + '"])').join("");
  const st = document.createElement("style");
  st.textContent =
    'body.nur-lesen [data-a]' + nicht(IMMER_OK.concat(LESEN_OK, RECHNEN_NUR)) + '{display:none!important}' +
    'body.nur-lesen [data-a="tab"][data-x="neu"]{display:none!important}' +
    'body.nur-lesen [data-c]' + LESEN_C_OK.map(c => ':not([data-c="' + c + '"])').join("") + '{pointer-events:none;opacity:.55}' +
    MANAGER_NUR.map(a => 'body.kein-manager [data-a="' + a + '"]').join(",") + '{display:none!important}' +
    RECHNEN_NUR.map(a => 'body.kein-rechnen [data-a="' + a + '"]').join(",") + '{display:none!important}';
  document.head.appendChild(st);
})();
function rollenKlassen(){
  const b = document.body.classList;
  b.toggle("nur-lesen", rolle() === "geschaeftsstelle");
  b.toggle("kein-manager", !darf("manager"));
  b.toggle("kein-rechnen", !darf("rechnen"));
}

/* ---------- „Wer macht das?“ am Werkstatt-Laptop ---------- */
let werWahlFertig = null;
function werMachtDas(){
  const l = werkstattPersonen();
  if(l.length < 2 || rolle() === "sportler") return Promise.resolve(true);
  return new Promise(ok => {
    werWahlFertig = ok;
    let el = $("werWahl"); if(!el){ el = document.createElement("div"); el.id = "werWahl"; document.body.appendChild(el); }
    let h = '<div class="overlay" style="z-index:58"><div class="sheet"><h3>Wer macht das?</h3><div style="display:grid;gap:8px">';
    l.forEach(s => h += '<button class="btn' + (s.konto_id === aktivKonto ? " primary" : "") + '" style="justify-content:flex-start" data-a="werWahl" data-x="' + s.konto_id + '">' +
                       esc(s.name) + ' <span class="sub" style="color:inherit;opacity:.75">· ' + esc(rollenText(standortVon(s, GERAET.standort))) + '</span></button>');
    h += '</div><button class="btn voll" style="margin-top:12px" data-a="werWahlAbbrechen">Abbrechen</button></div></div>';
    el.innerHTML = h;
  });
}
function werWahlSchliessen(wert){ const el = $("werWahl"); if(el) el.innerHTML = ""; const f = werWahlFertig; werWahlFertig = null; if(f) f(wert); }

/* ---------- Anmeldung ----------
   anm.schritt: standort | wer | pin | name | code | codepin
   anm.imModal: true = „Person eintragen“ am Werkstatt-Laptop */
function anmStart(imModal){ anm = { schritt: GERAET.standort ? "wer" : "standort", imModal:!!imModal, pin:"", bleiben:true }; anmeldungZeigen(); }
async function anmLaden(){
  if(!anm || anm.laedt) return;
  try{
    if(anm.schritt === "standort" && !anm.standorte){
      anm.laedt = true; anm.standorte = await rpc("standorte_liste");
      if(anm.standorte.length === 1 && !anm.wechseln){ GERAET.standort = anm.standorte[0].id; GERAET.standortName = anm.standorte[0].name; merkeGeraet(); anm.schritt = "wer"; }
    }
    if(anm.schritt === "link" && !anm.linkInfo){ anm.laedt = true; anm.linkInfo = await rpc("link_pruefen", { p_token:anm.token }); }
    if(anm.schritt === "wer" && !anm.liste){ anm.laedt = true; anm.liste = await rpc("anmelde_liste", { p_standort:GERAET.standort }); }
    if(anm) anm.fehler = "";
  }catch(e){ if(anm){ anm.fehler = e instanceof NetzFehler ? "Keine Verbindung — bitte mit Netz noch einmal versuchen." : e.message; anm.laedtFehler = true; } }
  finally{ if(anm){ anm.laedt = false; } }
  if(anm) anmeldungZeigen();   // inzwischen angemeldet: nicht darüberlegen (ab 22.28.3)
}
/* ---------- Passwort statt PIN (ab 22.10.0; ab 22.12.0 nur noch Passwortfeld) ----------
   Neu gesetzt werden nur noch Passwörter (die Datenbank prüft in pin_fehler,
   gespeichert wird wie bisher bcrypt in pin_hash). Alte PINs tippt man ins
   selbe Passwortfeld: Stimmt sie, entspricht aber nicht den Regeln,
   antwortet anmelden mit umstieg; die App fragt dann im Schritt „umstieg“
   nach einem neuen Passwort und meldet mit anmelden_umstieg an. */
function geheimRegel(n){
  return 'Mindestens ' + (n >= 6 ? 8 : 6) + ' Zeichen, nicht nur Ziffern und nicht nur Buchstaben (z. B. mit einer Zahl oder einem Sonderzeichen).';
}
/** Passwortfeld mit Auge zum Ein- und Ausblenden (ab 1.0.1) */
const SVG_AUGE = '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/><path class="strich" d="M4 4l16 16"/></svg>';
function geheimFeld(id, auto, platzhalter){
  return '<div class="pwfeld"><input type="password" id="' + id + '" autocomplete="' + auto + '" autocapitalize="off" autocorrect="off" spellcheck="false"' + (platzhalter ? ' placeholder="' + platzhalter + '"' : '') + '>' +
    '<button type="button" class="pwauge" aria-label="Passwort anzeigen" title="Passwort anzeigen" aria-pressed="false">' + SVG_AUGE + '</button></div>';
}
/** Zwei Felder: neues Passwort + wiederholen */
function geheimFelder(id1, id2){
  return '<div class="grid2"><div class="feld"><span class="lbl">Neues Passwort</span>' + geheimFeld(id1, "new-password") + '</div>' +
    '<div class="feld"><span class="lbl">Wiederholen</span>' + geheimFeld(id2, "new-password") + '</div></div>';
}
// Beim Antippen des Auges bleibt der Cursor im Feld und die Handytastatur offen
document.addEventListener("mousedown", ev => { if(ev.target.closest && ev.target.closest(".pwauge")) ev.preventDefault(); });
document.addEventListener("click", ev => {
  const b = ev.target.closest && ev.target.closest(".pwauge"); if(!b) return;
  const zeigen = b.getAttribute("aria-pressed") !== "true", text = zeigen ? "Passwort verbergen" : "Passwort anzeigen";
  // Neues Passwort und Wiederholung schalten gemeinsam um
  (b.closest(".grid2") || b.parentNode).querySelectorAll(".pwauge").forEach(k => {
    const f = k.parentNode.querySelector("input"), von = f.selectionStart, bis = f.selectionEnd;
    f.type = zeigen ? "text" : "password";
    if(f === document.activeElement) try{ f.setSelectionRange(von, bis); }catch(e){}
    k.setAttribute("aria-pressed", String(zeigen)); k.setAttribute("aria-label", text); k.title = text;
  });
});
function anmeldungHtml(){
  const a = anm, st = esc(GERAET.standortName || "");
  let h = '';
  if(a.fehler) h += '<div class="fehlerbox" style="margin-top:0">' + esc(a.fehler) + '</div>';
  if(a.schritt === "standort"){
    h += '<div class="card"><span class="lbl">Standort dieses Geräts</span>';
    if(!a.standorte){ h += a.laedtFehler ? '<button class="btn voll" data-a="anmZurueck">Nochmal versuchen</button>' : '<div class="sub">Lädt…</div>'; }
    else h += '<div style="display:grid;gap:8px">' + a.standorte.map(s => '<button class="btn umbruch" data-a="anmStandort" data-x="' + s.id + '">' + esc(s.name) + '</button>').join("") + '</div>';
    h += '</div><div class="card"><span class="lbl">E-Mail hinterlegt?</span><button class="btn voll" data-a="anmMail">Mit E-Mail-Code anmelden</button>' +
         '<p class="sub" style="margin:8px 0 0">Der Standort wird dann automatisch gewählt.</p></div>';
    h += '<div class="card"><span class="lbl">Neu hier?</span><button class="btn voll" data-a="anmCode">Einladungscode eingeben</button>' +
         '<p class="sub" style="margin:8px 0 0">Mit dem Code wird der Standort automatisch gewählt.</p>';
    return h + '</div>' + (a.imModal || a.wechseln ? '<button class="btn voll" data-a="anmAbbrechen">Abbrechen</button>' : regLink());
  }
  if(a.schritt === "wer"){
    h += '<div class="card"><span class="lbl">Wer meldet sich an?</span>';
    if(!a.liste){ h += a.laedtFehler ? '<button class="btn voll" data-a="anmZurueck">Nochmal versuchen</button>' : '<div class="sub">Lädt…</div>'; }
    else {
      h += '<div class="kacheln">';
      a.liste.forEach(k => h += '<button class="btn kachel" data-a="anmWahl" data-x="' + k.id + '"><span>' + esc(k.name) + '</span><span class="sub">' + esc(rollenText(k)) + '</span></button>');
      h += '<button class="btn kachel" data-a="anmName"><span>Name eingeben</span><span class="sub">Sportler und andere</span></button>' +
           '<button class="btn kachel" data-a="anmMail"><span>E-Mail</span><span class="sub">Code per Mail, Passwort vergessen</span></button>' +
           '<button class="btn kachel" data-a="anmCode"><span>Code</span><span class="sub">Einladung</span></button></div>';
    }
    h += '</div><p class="sub" style="text-align:center">Standort ' + st + ' · ' + (GERAET.modus === "werkstatt" ? "Werkstatt-Laptop" : "persönliches Gerät") +
         ' · <button class="btn small link" data-a="anmGeraet">Gerät einstellen</button></p>';
    if(a.imModal) h += '<button class="btn voll" data-a="anmAbbrechen">Abbrechen</button>';
    else h += regLink();
    return h;
  }
  if(a.schritt === "name"){
    return h + '<div class="card"><span class="lbl">Dein Name</span><div class="feld"><input type="text" id="anmNameFeld" autocomplete="username" value="' + esc(a.name || "") + '" placeholder="so wie in der Einladung"></div>' +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="anmZurueck">Zurück</button><span class="sp"></span><button class="btn primary" data-a="anmNameOk">Weiter</button></div></div>';
  }
  if(a.schritt === "pin"){
    h += '<div class="card"><div class="sub" style="text-align:center">Passwort für <strong style="color:var(--ink)">' + esc(a.name) + '</strong></div>' +
         '<div class="feld" style="margin-top:10px">' + geheimFeld("anmPw", "current-password", "Passwort (oder bisherige PIN)") + '</div>' +
         '<button class="btn primary voll" data-a="anmOk"' + (a.sendet ? ' disabled' : '') + '>Anmelden</button>';
    if(GERAET.modus !== "werkstatt") h += '<label class="row" style="gap:8px;justify-content:center;margin-top:10px;font-size:14px"><input type="checkbox" id="anmBleiben"' + (a.bleiben ? " checked" : "") + ' style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>';
    else h += '<p class="sub" style="margin:10px 0 0">Werkstatt-Laptop: um 23 Uhr wirst du automatisch ausgetragen.</p>';
    return h + '</div><button class="btn voll" data-a="anmZurueck">Zurück</button>';
  }
  // Umstieg auf ein Passwort (ab 22.12.0): alte PIN war richtig
  if(a.schritt === "umstieg"){
    h += '<div class="card"><h3 style="margin:0 0 6px">Neues Passwort festlegen</h3>' +
         '<p class="sub" style="margin-top:0">Hallo ' + esc(a.name) + ', die Werkstatt-App nutzt jetzt Passwörter statt PINs. Deine PIN war richtig – bitte leg jetzt dein Passwort fest. ' +
         geheimRegel(a.pinLaenge || 4) + '</p>' + geheimFelder("anmPin1", "anmPin2");
    if(GERAET.modus !== "werkstatt") h += '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmBleiben"' + (a.bleiben ? " checked" : "") + ' style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>';
    return h + '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="anmZurueck">Zurück</button><span class="sp"></span><button class="btn primary" data-a="anmUmstiegOk"' + (a.sendet ? ' disabled' : '') + '>Speichern und anmelden</button></div></div>';
  }
  // Gesamt-Admin auf neuem Gerät (ab 22.13.0): Passwort war richtig, jetzt der E-Mail-Code
  if(a.schritt === "zweit"){
    h += '<div class="card"><h3 style="margin:0 0 6px">Neues Gerät – zweiter Schritt</h3>' +
         '<p class="sub" style="margin-top:0">Das Passwort stimmt. Weil du dich als Gesamt-Admin auf einem neuen Gerät anmeldest, ' +
         (a.codeGeschickt ? 'haben wir dir einen Code an <strong style="color:var(--ink)">' + esc(mailVerdeckt(a.mail)) + '</strong> geschickt. Schau auch im Spam-Ordner nach.' : 'schicken wir dir gleich einen Code per E-Mail …') + '</p>' +
         '<div class="feld"><input type="text" id="anmZweitCode" inputmode="numeric" autocomplete="one-time-code" maxlength="8" placeholder="123456" style="font-size:22px;letter-spacing:.2em"></div>';
    if(GERAET.modus !== "werkstatt") h += '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmBleiben"' + (a.bleiben ? " checked" : "") + ' style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>';
    return h + '<p class="sub">Danach kennt die App dieses Gerät, und das Passwort reicht wieder.</p>' +
      '<div class="row wrapr" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="anmZurueck">Zurück</button><button class="btn small link" data-a="anmZweitSchicken"' + (a.sendet ? ' disabled' : '') + '>Code neu schicken</button><span class="sp"></span>' +
      '<button class="btn primary" data-a="anmZweitOk"' + (a.sendet ? ' disabled' : '') + '>Anmelden</button></div></div>';
  }
  if(a.schritt === "code"){
    return h + '<div class="card"><span class="lbl">Einladungscode</span><div class="feld"><input type="text" id="anmCodeFeld" autocomplete="off" autocapitalize="characters" value="' + esc(a.code || "") + '" placeholder="XXXX-XXXX" style="font-size:22px;letter-spacing:.12em;text-transform:uppercase"></div>' +
      '<p class="sub" style="margin-top:0">Den Code bekommst du vom Werkstatt-Manager.</p>' +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="anmZurueck">Zurück</button><span class="sp"></span><button class="btn primary" data-a="anmCodeOk">Weiter</button></div></div>';
  }
  if(a.schritt === "codepin"){
    const n = a.codeInfo.pin_laenge;
    return h + '<div class="card"><h3 style="margin:0 0 6px">Hallo ' + esc(a.codeInfo.name) + '</h3><p class="sub" style="margin-top:0">Wähle dein Passwort. ' + geheimRegel(n) + '</p>' +
      geheimFelder("anmPin1", "anmPin2") +
      (GERAET.modus !== "werkstatt" ? '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmBleiben" checked style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>' : '') +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="anmZurueck">Zurück</button><span class="sp"></span><button class="btn primary" data-a="anmCodePinOk">Speichern</button></div></div>';
  }
  // Einladungs-Link (ab 22.1.0): persönlich (für einen Sportler) oder Gruppe (Sportler tragen sich selbst ein)
  if(a.schritt === "link" || a.schritt === "linkcode"){
    const L = a.linkInfo;
    if(!L) return h + (a.laedtFehler ? '<button class="btn voll" data-a="anmZurueck">Nochmal versuchen</button>' : '<div class="leer">Lädt…</div>');
    if(!L.ok) return h + '<div class="card"><p style="margin-top:0">' + esc(L.fehler) + '</p><p class="sub">Frag in deiner Werkstatt nach einem neuen Link.</p>' +
      '<button class="btn voll" data-a="linkWeg">Zur Anmeldung</button></div>';
    const wo = esc(L.organisation) + (L.standort && L.standort !== L.organisation ? ' · ' + esc(L.standort) : '');
    // Leih-Link (ab 22.16.0): Räder einer anderen Werkstatt annehmen
    if(L.art === "leih") return h + leihLinkKarte(L, wo);
    h += '<div class="card"><h3 style="margin:0 0 6px">' + (L.art === "persoenlich" ? 'Hallo ' + esc(L.name) + '!' : L.art === "team" ? 'Einladung ins Team' : 'Willkommen!') + '</h3>' +
         '<p class="sub" style="margin-top:0">' + wo +
         (L.art === "team" ? ' lädt dich als <strong style="color:var(--ink)">' + esc(ROLLEN_TEXT[L.rolle] || L.rolle) + '</strong> in die Werkstatt-App ein. Gibt es deine E-Mail dort schon, bekommt dein Konto die Rolle dazu.</p>'
          : ' lädt dich in die Werkstatt-App ein. Dort siehst du deine Räder und Material, meldest Probleme und siehst deine Rechnungen.</p>');
    // Werkstatt-Manager einer anderen Organisation: als Partner verbinden (ab 22.3.0)
    if(a.schritt === "link" && L.art === "gruppe" && sitzungen().length)
      h += '<div class="card" style="background:#F6F4F0"><strong>Du bist Werkstatt-Manager einer anderen Werkstatt?</strong>' +
           '<p class="sub" style="margin:4px 0 8px">Dann verbinde deine Werkstatt mit ' + esc(L.organisation) + ' als Partner. Danach könnt ihr euch Räder leihen.</p>' +
           '<button class="btn voll" data-a="partnerVerbinden">Als Partner verbinden</button></div>';
    if(a.schritt === "link"){
      if(L.art === "gruppe" || L.art === "team") h += feld("Dein Vor- und Nachname", "lkName", a.name || "", "text", ' autocomplete="name"');
      h += feld("Deine E-Mail-Adresse", "lkMail", a.mail || "", "email", ' autocomplete="email" inputmode="email"') +
           '<p class="sub" style="margin-top:-4px">Wir schicken dir einen Code.</p>' +
           '<div class="row" style="gap:8px"><button class="btn" data-a="linkWeg">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="linkMailOk"' + (a.sendet ? ' disabled' : '') + '>Code schicken</button></div>';
    } else {
      h += '<p class="sub">Code an <strong style="color:var(--ink)">' + esc(a.mail) + '</strong> geschickt. Schau auch im Spam-Ordner nach.</p>' +
           feld("Code aus der E-Mail", "lkCode", "", "text", ' inputmode="numeric" autocomplete="one-time-code" maxlength="8"') +
           (GERAET.modus !== "werkstatt" ? '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmBleiben" checked style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>' : '') +
           '<div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="linkZurueck">Zurück</button><button class="btn small link" data-a="linkMailOk">Code neu schicken</button><span class="sp"></span>' +
           '<button class="btn primary" data-a="linkCodeOk"' + (a.sendet ? ' disabled' : '') + '>Fertig</button></div>';
    }
    return h + '</div>';
  }
  // Neue Werkstatt anmelden (ab 22.4.0)
  if(a.schritt === "reg"){
    const r = a.reg || {};
    return h + '<div class="card"><p class="sub" style="margin-top:0">Sofort nutzbar. Nach 30 Tagen ist eine Freigabe durch den Betreiber nötig.</p>' +
      feld("Name der Werkstatt bzw. des Vereins", "regOrg", r.org || "", "text", ' maxlength="80" autocomplete="organization"') +
      feld("Kürzel (2–4 Zeichen)", "regKz", r.kz || "", "text", ' maxlength="4" autocapitalize="characters" style="text-transform:uppercase" placeholder="z. B. RSV"') +
      '<p class="sub" style="margin-top:-4px">Steht nur an verliehenen Rädern.</p>' +
      feld("Dein Vor- und Nachname (Kontaktperson)", "regName", r.name || "", "text", ' maxlength="60" autocomplete="name"') +
      feld("Deine E-Mail-Adresse", "regMail", a.mail || "", "email", ' autocomplete="email" inputmode="email"') +
      '<p class="sub" style="margin-top:-4px">Damit meldest du dich künftig an. Wir schicken dir gleich einen Code. Mit dem Anmelden gelten ' +
      '<button class="btn small link" data-a="datenschutz" style="padding:0">Datenschutz</button> und <button class="btn small link" data-a="impressum" style="padding:0">Impressum</button>.</p>' +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="anmZurueck">Zurück</button><span class="sp"></span><button class="btn primary" data-a="regMailOk"' + (a.sendet ? ' disabled' : '') + '>Code schicken</button></div></div>';
  }
  if(a.schritt === "regcode"){
    return h + '<div class="card"><p class="sub" style="margin-top:0">Code an <strong style="color:var(--ink)">' + esc(a.mail) + '</strong> geschickt. Schau auch im Spam-Ordner nach.</p>' +
      feld("Code aus der E-Mail", "regCode", "", "text", ' inputmode="numeric" autocomplete="one-time-code" maxlength="8"') +
      (GERAET.modus !== "werkstatt" ? '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmBleiben" checked style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>' : '') +
      '<div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="regZurueck">Zurück</button><button class="btn small link" data-a="regMailOk">Code neu schicken</button><span class="sp"></span>' +
      '<button class="btn primary" data-a="regCodeOk"' + (a.sendet ? ' disabled' : '') + '>Werkstatt anlegen</button></div></div>';
  }
  // Anmelden per E-Mail-Code (ab 22.0.0)
  if(a.schritt === "mail"){
    return h + '<div class="card"><span class="lbl">Deine E-Mail-Adresse</span><div class="feld"><input type="email" id="anmMailFeld" autocomplete="email" inputmode="email" value="' + esc(a.mail || "") + '" placeholder="name@beispiel.de"></div>' +
      '<p class="sub" style="margin-top:0">Wir schicken dir einen Code. Das klappt nur, wenn die E-Mail an deinem Konto hinterlegt ist.</p>' +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="anmZurueck">Zurück</button><span class="sp"></span><button class="btn primary" data-a="anmMailOk"' + (a.sendet ? ' disabled' : '') + '>Code schicken</button></div></div>';
  }
  if(a.schritt === "mailcode"){
    return h + '<div class="card"><span class="lbl">Code aus der E-Mail</span><p class="sub" style="margin-top:0">Gerade an <strong style="color:var(--ink)">' + esc(a.mail) + '</strong> geschickt. Schau auch im Spam-Ordner nach.</p>' +
      '<div class="feld"><input type="text" id="anmMailCode" inputmode="numeric" autocomplete="one-time-code" maxlength="8" placeholder="123456" style="font-size:22px;letter-spacing:.2em"></div>' +
      '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmNeuPin"' + (a.neuPin ? " checked" : "") + ' data-zeigt="anmNeuPinBox" style="width:20px;height:20px"> Passwort vergessen – neues festlegen</label>' +
      '<div id="anmNeuPinBox"' + (a.neuPin ? "" : " hidden") + '>' + geheimFelder("anmPin1", "anmPin2") +
      '<p class="sub" style="margin-top:-4px">' + geheimRegel(4) + ' Für Werkstatt-Manager und Geschäftsstelle mindestens 8 Zeichen.</p></div>' +
      (GERAET.modus !== "werkstatt" ? '<label class="row" style="gap:8px;font-size:14px;margin-bottom:10px"><input type="checkbox" id="anmBleiben" checked style="width:20px;height:20px"> Auf diesem Gerät angemeldet bleiben</label>' : '') +
      '<div class="row wrapr" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="anmZurueck">Zurück</button><button class="btn small link" data-a="anmMailOk">Code neu schicken</button><span class="sp"></span>' +
      '<button class="btn primary" data-a="anmMailCodeOk"' + (a.sendet ? ' disabled' : '') + '>Anmelden</button></div></div>';
  }
  return h;
}
/** Kleiner Link unter der Anmeldung (ab 22.4.0) */
function regLink(){
  // Demo (ab 22.9.0, seit 1.0.3 unter …/demo/): nicht am Werkstatt-Laptop, dort sind andere eingetragen
  const demo = GERAET.modus === "werkstatt" ? '' :
    '<div class="card" style="text-align:center"><span class="lbl">Nur mal umschauen?</span>' +
    '<button class="btn voll" data-a="demoStart">Demo-Werkstatt ansehen</button>' +
    '<p class="sub" style="margin:8px 0 0">Ohne Anmeldung, mit Beispieldaten.</p></div>';
  return demo + '<p class="sub" style="text-align:center;margin-top:14px"><button class="btn small link" data-a="regStart">Neue Werkstatt anmelden</button></p>';
}

/* ---------- Demo-Werkstatt (ab 22.9.0, seit 1.0.3 unter …/demo/) ----------
   Unter …/demo/ gibt es keine Anmeldeseite: Wer dort keine Sitzung hat,
   bekommt sofort eine als Werkstatt-Manager der Demo, ohne Passwort.
   Eigene Datenbank und eigener Browser-Speicher (js/core.js). Der Knopf auf
   der Anmeldeseite und alte Links …#demo führen aus Live und Test dorthin. */
const DEMO_ADRESSE = DEMO ? "./" : TEST ? "../demo/" : "demo/";
const STARTSEITE = "https://teamschrauber.de/";
function demoAusUrl(){ return !DEMO && /[#&]demo\b/.test(location.hash || ""); }
let demoZuletzt = 0;   // letzter Versuch, damit ein Fehler nicht endlos neu öffnet
async function demoStarten(){
  if(anm && anm.sendet) return;
  demoZuletzt = Date.now();
  anm = { schritt:"demo", imModal:false, sendet:true, fehler:"" };
  demoSeite();
  try{
    const x = await rpc("demo_anmelden", { p_geraet:"handy" });
    if(!x || !x.ok) throw new Error((x && x.fehler) || "Die Demo ist gerade nicht verfügbar.");
    GERAET.standort = x.standort_id; GERAET.standortName = x.standort; merkeGeraet();
    anmFertig(x);
  }catch(e){ anm = { schritt:"demo", imModal:false, sendet:false, fehler:fehlerText(e) }; demoSeite(); }
}
/** Demo verlassen: Sitzung und Zwischenstand weg, auch ohne Netz */
async function demoEnde(){
  try{ for(const s of sitzungen().slice()) await austragen(s.konto_id); }catch(e){}
  try{ localStorage.removeItem("wSnap"); }catch(e){}
}
/** Link …#neu (ab 1.0.3, z. B. aus der Demo): „Neue Werkstatt anmelden“ öffnen, wenn niemand angemeldet ist */
function neuAusLink(){
  if(DEMO || !/^#neu$/.test(location.hash || "")) return false;
  try{ history.replaceState(null, "", location.pathname + location.search); }catch(e){}
  if(aktiveSitzung()) return false;
  anm = { schritt:"reg", imModal:false, pin:"", bleiben:true, fehler:"", sendet:false, reg:{} };
  return true;
}
/** Statt der Anmeldeseite unter …/demo/ */
function demoSeite(){
  $("tabs").hidden = true; $("scanBtn").hidden = true; $("glocke").hidden = true; $("wer").hidden = true; $("banner").innerHTML = "";
  if(!(anm && anm.sendet) && !(anm && anm.fehler) && Date.now() - demoZuletzt > 15000){ demoStarten(); return; }
  app.innerHTML = anm && anm.sendet ? '<div class="leer">Demo-Werkstatt wird geöffnet…</div>' :
    (anm && anm.fehler ? '<div class="fehlerbox">' + esc(anm.fehler) + '</div>' : '') +
    '<div class="card" style="text-align:center"><button class="btn primary voll" data-a="demoStart">Demo öffnen</button>' +
    '<p style="margin:12px 0 0"><button class="btn small link" data-a="demoVerlassen">Zur Startseite</button></p></div>';
  zeigeStand();
}
/** Geräte, auf denen die Demo bis 1.0.2 in der Testumgebung offen war: Standort wie vorher */
function demoStandortZurueck(){
  const v = GERAET.vorDemo; if(!v) return;
  if(sitzungen().some(s => (s.standorte || []).some(x => x.demo))) return;   // noch jemand in der Demo eingetragen
  GERAET.standort = v.standort || null; GERAET.standortName = v.name || ""; delete GERAET.vorDemo; merkeGeraet();
}

/* ---------- E-Mail-Code über Neon Auth (ab 22.0.0) ----------
   Neon Auth schickt den Code und prüft ihn. Die Anmeldung dort liefert einen
   Sitzungs-Schlüssel; den gibt die App an die eigene Datenbank weiter
   (anmelden_email / email_bestaetigen), die ihn prüft und sofort verbraucht.
   Keine Cookies: Antwort wird nur gelesen, nicht gespeichert. */
async function authPost(pfad, body){
  const r = await netz(AUTH_URL + pfad, { method:"POST", headers:{ "Content-Type":"application/json" }, body:JSON.stringify(body), credentials:"omit" });
  let d = null; try{ d = await r.json(); }catch(e){}
  if(!r.ok){
    const c = String((d && (d.code || d.message)) || "");
    if(r.status === 429 || /TOO_MANY/i.test(c)) throw new Error("Zu viele Versuche – bitte ein paar Minuten warten und einen neuen Code anfordern.");
    if(/OTP|INVALID|EXPIRED/i.test(c)) throw new Error("Der Code stimmt nicht oder ist abgelaufen.");
    if(/EMAIL/i.test(c)) throw new Error("Bitte eine gültige E-Mail-Adresse eingeben.");
    throw new Error("E-Mail-Dienst: " + ((d && d.message) || "HTTP " + r.status));
  }
  return d;
}
function mailGueltig(m){ return /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(m); }
async function mailCodeSchicken(mail){ await authPost("/email-otp/send-verification-otp", { email:mail, type:"sign-in" }); }
async function mailCodeEinloesen(mail, code){
  const d = await authPost("/sign-in/email-otp", { email:mail, otp:code });
  const t = d && (d.token || (d.session && d.session.token));
  if(!t) throw new Error("Anmeldung beim E-Mail-Dienst fehlgeschlagen.");
  return t;
}
function fehlerText(e){ return e instanceof NetzFehler ? "Keine Verbindung." : e.message; }

/* E-Mail hinterlegen / ändern, wenn schon angemeldet */
let mailDlg = null;
function mailDialog(){
  const d = mailDlg; if(!d) return;
  const aktuell = ICH && ICH.email;
  let h = '<h3>' + (aktuell ? "E-Mail ändern" : "E-Mail hinterlegen") + '</h3>';
  if(d.fehler) h += '<div class="fehlerbox" style="margin-top:0">' + esc(d.fehler) + '</div>';
  if(d.schritt === "mail"){
    h += '<p class="sub" style="margin-top:0">Zum Anmelden und falls du dein Passwort vergisst. Keine Werbung.</p>' +
         feld("E-Mail", "mailNeu", d.mail || aktuell || "", "email", ' autocomplete="email" inputmode="email"') +
         '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="mailSchicken"' + (d.sendet ? ' disabled' : '') + '>Code schicken</button></div>';
  } else {
    h += '<p class="sub" style="margin-top:0">Code an <strong style="color:var(--ink)">' + esc(d.mail) + '</strong> geschickt. Schau auch im Spam-Ordner nach.</p>' +
         feld("Code aus der E-Mail", "mailCode", "", "text", ' inputmode="numeric" autocomplete="one-time-code" maxlength="8"') +
         '<div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="mailZurueck">Zurück</button><button class="btn small link" data-a="mailSchicken">neu schicken</button><span class="sp"></span>' +
         '<button class="btn primary" data-a="mailCodeOk"' + (d.sendet ? ' disabled' : '') + '>Bestätigen</button></div>';
  }
  modal(h);
  const f = $("mailCode") || $("mailNeu"); if(f) setTimeout(() => f.focus(), 30);
}
function anmeldungZeigen(){
  if(DEMO && !(anm && anm.imModal)){ demoSeite(); return; }   // ab 1.0.3
  // Demo-Sitzung abgelaufen (ab 22.9.0): Gerät wieder auf seinen eigenen Standort
  if(GERAET.vorDemo && !(anm && anm.imModal)){
    const vorher = GERAET.standort; demoStandortZurueck();
    if(anm && GERAET.standort !== vorher && anm.schritt === "wer"){ anm.schritt = GERAET.standort ? "wer" : "standort"; anm.liste = null; }
  }
  if(!anm) anm = { schritt: GERAET.standort ? "wer" : "standort", imModal:false, pin:"", bleiben:true };
  const titel = anm.schritt === "standort" ? "Standort wählen" : anm.schritt === "code" || anm.schritt === "codepin" ? "Einladung" : anm.schritt === "mail" || anm.schritt === "mailcode" ? "Anmelden mit E-Mail" : anm.schritt === "link" || anm.schritt === "linkcode" ? "Einladung" : anm.schritt === "reg" || anm.schritt === "regcode" ? "Neue Werkstatt anmelden" : "Anmelden";
  if(anm.imModal){
    modal('<h3>' + (anm.schritt === "wer" ? "Person eintragen" : titel) + '</h3>' + anmeldungHtml());
  } else {
    $("tabs").hidden = true; $("scanBtn").hidden = true; $("glocke").hidden = true; $("banner").innerHTML = "";
    $("wer").hidden = !aktiveSitzung(); if(aktiveSitzung()) $("wer").textContent = werText();
    app.innerHTML = '<h2 class="sec" style="margin-top:4px">' + titel + '</h2>' + anmeldungHtml();
    zeigeStand();
  }
  const f = $("anmNameFeld") || $("anmCodeFeld") || $("anmMailFeld") || $("anmMailCode") || $("lkName") || $("lkMail") || $("lkCode") || $("regOrg") || $("regCode") || $("anmPw") || $("anmPin1"); if(f) setTimeout(() => f.focus(), 30);
  if((anm.schritt === "standort" && !anm.standorte) || (anm.schritt === "wer" && !anm.liste) || (anm.schritt === "link" && !anm.linkInfo)) if(!anm.laedtFehler) anmLaden();
}
function anmFertig(r){
  sitzungUebernehmen(r);
  const imModal = anm && anm.imModal;
  anm = null;
  if(imModal) modalZu();
  try{ if(location.hash) history.replaceState(null, "", location.pathname + location.search); }catch(e){}
  toast("Angemeldet: " + r.konto.name);
  DB = null; ICH = null;
  app.innerHTML = '<div class="leer">Lädt…</div>';
  frischLaden().then(() => { if(DB){ radAusLink(); teilAusLink(); anhAusLink(); } });
}
async function anmPinSenden(){
  const a = anm; if(!a || a.sendet) return;
  const b = $("anmBleiben"); if(b) a.bleiben = b.checked;
  const geheim = ($("anmPw") || {}).value || "";
  if(!geheim){ a.fehler = "Bitte das Passwort eingeben."; anmeldungZeigen(); return; }
  a.sendet = true;
  try{
    const r = await rpc("anmelden", { p_standort:GERAET.standort, p_pin:geheim, p_konto:a.konto || null, p_name:a.konto ? null : a.name,
                                      p_geraet:GERAET.modus, p_bleiben:a.bleiben, p_geraet_token:vertrautListe() });
    a.sendet = false;
    if(r && r.zweiter_schritt){ zweitStarten(a, r, geheim); return; }
    // Alte PIN richtig, aber kein gültiges Passwort mehr → neues festlegen (ab 22.12.0)
    if(r && r.umstieg){ Object.assign(a, { schritt:"umstieg", altPin:geheim, pinLaenge:r.pin_laenge, name:r.name || a.name, fehler:"" }); anmeldungZeigen(); return; }
    if(!r || !r.ok){ a.fehler = (r && r.fehler) || "Anmeldung fehlgeschlagen."; anmeldungZeigen(); return; }
    anmFertig(r);
  }catch(e){ a.sendet = false; a.pin = ""; a.fehler = e instanceof NetzFehler ? "Keine Verbindung." : e.message; anmeldungZeigen(); }
}
/** Zweiter Schritt für den Gesamt-Admin auf neuem Gerät (ab 22.13.0): Code an die hinterlegte E-Mail */
function zweitStarten(a, r, geheim){
  Object.assign(a, { schritt:"zweit", passwort:geheim, mail:r.mail, name:r.name || a.name, fehler:"", codeGeschickt:false, altPin:"" });
  anmeldungZeigen();
  zweitSchicken();
}
async function zweitSchicken(){
  const a = anm; if(!a || a.schritt !== "zweit" || a.sendet) return;
  a.sendet = true; anmeldungZeigen();
  try{ await mailCodeSchicken(a.mail); a.codeGeschickt = true; a.fehler = ""; toast("Code geschickt"); }
  catch(e){ a.fehler = fehlerText(e); }
  a.sendet = false;
  if(anm === a) anmeldungZeigen();
}
/** Einladungs-Link …#link=… (ab 22.1.0) */
function linkAusUrl(){
  const m = /[#&]link=([A-Za-z0-9_-]{10,40})/.exec(location.hash || "");
  if(!m) return false;
  anm = { schritt:"link", token:m[1], imModal:false, pin:"", bleiben:true };
  return true;
}
/** Link anzeigen zum Kopieren/Teilen (Gruppen-Link, persönlicher Link) */
function linkZeigen(titel, link, text, extra){
  modal('<h3>' + titel + '</h3>' +
    '<div class="card" style="text-align:center"><div style="width:180px;height:180px;margin:4px auto 10px">' + qrSvg(link, {}) + '</div>' +
    '<div class="sub" style="word-break:break-all;font-size:12px">' + esc(link) + '</div></div>' +
    '<p class="sub">' + text + '</p>' +
    '<div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="codeKopieren" data-x="' + esc(link) + '">Link kopieren</button>' +
    (navigator.share ? '<button class="btn" data-a="codeTeilen" data-x="' + esc(link) + '">Teilen</button>' : '') + (extra || '') +
    '<span class="sp"></span><button class="btn primary" data-a="modalZu">Fertig</button></div>');
}
function linkUrl(token){ return appUrl() + "#link=" + token; }

/* ---------- Glocke (ab 22.1.0): reine Infos fürs Team, Entscheidungen stehen oben in der Liste ---------- */
let glockeListe = [], glockeStand = 0;
function glockeGesehen(){ return localStorage.getItem("wGlockeGesehen") || ""; }
function glockeAnzeigen(){
  const g = $("glocke"); if(!g) return;
  const team = darf("arbeiten") || rolle() === "geschaeftsstelle";
  g.hidden = !team || offline;
  if(!team) return;
  if(Date.now() - glockeStand > 10 * 60e3){ glockeStand = Date.now(); rpc("glocke").then(r => { glockeListe = Array.isArray(r) ? r : []; glockeAnzeigen(); }).catch(() => {}); }
  const neu = glockeListe.filter(x => String(x.zeit) > glockeGesehen()).length, p = g.querySelector(".punkt");
  p.hidden = !neu; p.textContent = neu > 9 ? "9+" : String(neu || "");
  g.setAttribute("aria-label", neu ? neu + " neue Hinweise" : "Hinweise");
}
function glockeKurz(t){ t = String(t || "").split("\n")[0].trim(); return t.length > 50 ? t.slice(0, 49).trim() + "…" : t; }
function glockeZeigen(){
  const gesehen = glockeGesehen();
  let h = '<h3>Hinweise</h3>';
  if(!glockeListe.length) h += '<p class="sub">Gerade nichts Neues.</p>';
  else {
    h += '<div class="liste">';
    glockeListe.forEach(x => {
      const wann = new Date(x.zeit).toLocaleString("de-DE", { day:"2-digit", month:"2-digit", hour:"2-digit", minute:"2-digit" });
      // ab 22.3.0 auch Partner und Leihen
      const was = x.art === "gesperrt" ? "nach 5 falschen Passwörtern gesperrt" + (x.bis ? " bis " + uhr(new Date(x.bis)) + " Uhr" : "")
                : x.art === "anfrage" ? "fragt, ob du " + (x.objekt ? x.objekt + " (" + tnr(x.ticket) + ")" : tnr(x.ticket)) + " übernimmst: " + glockeKurz(x.problem)
                : x.art === "anfrage_abgelehnt" ? "hat " + (x.objekt ? x.objekt + " (" + tnr(x.ticket) + ")" : tnr(x.ticket)) + " abgelehnt, das Ticket ist wieder offen"
                : x.art === "partner" ? "ist jetzt Partner-Werkstatt"
                : x.art === "leihe_angenommen" ? "hat " + (x.anzahl === 1 ? "das Rad" : x.anzahl + " Räder") + " angenommen"
                : x.art === "leihe_zurueck" ? "hat die Rückgabe bestätigt"
                : x.art === "leihe_bald" ? (x.richtung === "verliehen" ? "soll das Rad bis " : "erwartet das Rad zurück bis ") + deLang(x.datum) + (x.richtung === "verliehen" ? " zurückgeben" : "")
                : x.link === "gruppe" ? (x.neu ? "hat sich über den Gruppen-Link neu eingetragen" : "hat sich über den Gruppen-Link eingetragen") : "hat den Zugang eingerichtet";
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(x.name) + '</strong>' + (String(x.zeit) > gesehen ? ' <span class="chip warn">neu</span>' : '') +
           '<br><span class="sub">' + esc(was) + ' · ' + wann + '</span></div>' +
           (x.art === "anfrage" || x.art === "anfrage_abgelehnt" ? '<div class="knoepfe"><button class="btn small" data-a="glockeTicket" data-x="' + x.ticket + '">ansehen</button></div>' : '') +
           (x.art === "gesperrt" ? '<div class="knoepfe"><button class="btn small" data-a="glockeTeam">Team</button></div>' : '') +
           (x.art === "beitritt" && x.neu && darf("manager") ? '<div class="knoepfe"><button class="btn small" data-a="glockeSportler" data-x="' + x.sportler_id + '">ansehen</button></div>' : '') + '</div>';
    });
    h += '</div>';
  }
  modal(h + '<div class="row" style="margin-top:12px"><span class="sp"></span><button class="btn" data-a="modalZu">Schließen</button></div>');
  if(glockeListe.length){ try{ localStorage.setItem("wGlockeGesehen", String(glockeListe[0].zeit)); }catch(e){} glockeAnzeigen(); }
}

/** Aufruf über den Einladungslink …#einladung=XXXX-XXXX */
function einladungAusLink(){
  const m = /einladung=([A-Za-z0-9-]+)/.exec(location.hash || "");
  if(!m) return false;
  anm = { schritt:"code", code:m[1].toUpperCase(), imModal:false, pin:"", bleiben:true };
  return true;
}
document.addEventListener("keydown", ev => {
  if(ev.key !== "Enter" || !anm || !ev.target) return;
  if(ev.target.id === "anmNameFeld"){ ev.preventDefault(); A.anmNameOk(); }
  if(ev.target.id === "anmPw"){ ev.preventDefault(); A.anmOk(); }
  if(ev.target.id === "anmCodeFeld"){ ev.preventDefault(); A.anmCodeOk(); }
  if(ev.target.id === "anmPin2" && anm.schritt === "codepin"){ ev.preventDefault(); A.anmCodePinOk(); }
  if(ev.target.id === "anmPin2" && anm.schritt === "umstieg"){ ev.preventDefault(); A.anmUmstiegOk(); }
  if(ev.target.id === "anmMailFeld"){ ev.preventDefault(); A.anmMailOk(); }
  if(ev.target.id === "regMail"){ ev.preventDefault(); A.regMailOk(); }
  if(ev.target.id === "regCode"){ ev.preventDefault(); A.regCodeOk(); }
  if(ev.target.id === "lkMail"){ ev.preventDefault(); A.linkMailOk(); }
  if(ev.target.id === "lkCode"){ ev.preventDefault(); A.linkCodeOk(); }
  if(ev.target.id === "anmMailCode" || (ev.target.id === "anmPin2" && anm.schritt === "mailcode")){ ev.preventDefault(); A.anmMailCodeOk(); }
});

/* ---------- Kopfzeile: wer ist angemeldet ---------- */
function werText(){
  const s = aktiveSitzung(); if(!s) return "Anmelden";
  const n = werkstattPersonen().length;
  return s.name + (GERAET.modus === "werkstatt" && n > 1 ? " · " + n : "") + " ▾";
}
function kontoMenue(){
  const s = aktiveSitzung();
  if(!s){ anmStart(false); return; }
  let h = '<h3>' + esc(s.name) + '</h3><p class="sub" style="margin-top:-6px">' + esc(rollenText(standortVon(s, GERAET.standort))) + ' · ' + esc(GERAET.standortName || "") + '</p>';
  if(GERAET.modus === "werkstatt"){
    h += '<div class="card" style="padding-top:4px;padding-bottom:4px"><span class="lbl" style="margin-top:8px">Gerade in der Werkstatt</span><div class="liste">';
    sitzungen().forEach(x => {
      const aktiv = x.konto_id === aktivKonto;
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(x.name) + '</strong>' + (aktiv ? ' <span class="chip ok">aktiv</span>' : '') +
           '<br><span class="sub">' + esc(rollenText(standortVon(x, GERAET.standort))) + '</span></div><div class="knoepfe">' +
           (aktiv ? '' : '<button class="btn small" data-a="kontoAktiv" data-x="' + x.konto_id + '">wechseln</button>') +
           '<button class="btn small" data-a="kontoAustragen" data-x="' + x.konto_id + '">austragen</button></div></div>';
    });
    h += '</div><button class="btn voll" style="margin:8px 0" data-a="personEintragen">+ Person eintragen</button></div>' +
         '<p class="sub">Alle werden um 23 Uhr automatisch ausgetragen.</p>';
  }
  h += '<div style="display:grid;gap:8px">';
  if(GERAET.modus !== "werkstatt" && ((s.standorte || []).length > 1)) h += '<button class="btn" data-a="standortWechseln">Standort wechseln</button>';
  h += '<button class="btn" data-a="pinAendern">Passwort ändern</button>';
  h += '<button class="btn" data-a="mailHinterlegen">' + (ICH && ICH.email ? 'E-Mail ändern <span class="sub">· ' + esc(ICH.email) + '</span>' : 'E-Mail hinterlegen') + '</button>';
  h += GERAET.modus === "werkstatt" ? '<button class="btn" data-a="kontoAlleAus">Alle austragen</button>' : '<button class="btn" data-a="abmelden">Abmelden</button>';
  h += '<button class="btn" data-a="geraetEinstellen">Gerät einstellen</button><button class="btn" data-a="modalZu">Schließen</button></div>';
  modal(h);
}
async function austragen(kontoId){
  const s = sitzungFuer(kontoId);
  if(s){ try{ await rest("/rpc/abmelden", { method:"POST", body:{}, sitzung:s }); }catch(e){} }
  sitzungEntfernen(kontoId);
}
function geraetDialog(){
  modal('<h3>Gerät einstellen</h3><div class="liste">' +
    '<label class="eintrag" style="cursor:pointer"><input type="radio" name="gm" value="handy"' + (GERAET.modus !== "werkstatt" ? " checked" : "") + ' style="width:20px;height:20px"><div class="txt"><strong>Persönliches Gerät</strong><br><span class="sub">Eine Person, bleibt angemeldet.</span></div></label>' +
    '<label class="eintrag" style="cursor:pointer"><input type="radio" name="gm" value="werkstatt"' + (GERAET.modus === "werkstatt" ? " checked" : "") + ' style="width:20px;height:20px"><div class="txt"><strong>Werkstatt-Laptop</strong><br><span class="sub">Für mehrere Personen. Um 23 Uhr werden alle ausgetragen.</span></div></label>' +
    '</div><div class="trenn"><span class="lbl">Standort</span><div class="row" style="gap:8px"><span>' + esc(GERAET.standortName || "—") + '</span><span class="sp"></span><button class="btn small" data-a="anmStandort" data-x="wechseln">ändern</button></div>' +
    '<p class="sub">Geht nur, wenn niemand eingetragen ist.</p></div>' +
    '<div class="row wrapr" style="gap:8px;margin-top:10px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="geraetModus">Speichern</button></div>');
}

/* ---------- Konten verwalten (Mehr → Konten) ---------- */
let kontenCache;   // undefined | "laedt" | "fehler" | [...]
async function ladeKonten(){
  if(kontenCache === "laedt") return;
  kontenCache = "laedt";
  try{ kontenCache = await rpc("konten_liste"); }catch(e){ kontenCache = "fehler"; toast(e.message, true); }
  render();
}
function kontoStatus(k){
  if(!k.aktiv) return '<span class="chip grau">deaktiviert</span>';
  if(k.gesperrt) return '<span class="chip alarm">gesperrt' + (k.gesperrt_bis ? ' bis ' + esc(uhr(new Date(k.gesperrt_bis))) : '') + '</span>';
  if(!k.pin_gesetzt) return k.einladung_bis ? '<span class="chip warn">Einladung offen bis ' + de(k.einladung_bis) + '</span>' : '<span class="chip warn">ohne Passwort</span>';
  return '<span class="chip ok">aktiv</span>';
}
function kontenVerw(){
  if(kontenCache === undefined){ ladeKonten(); return '<div class="leer">Lädt…</div>'; }
  if(kontenCache === "laedt") return '<div class="leer">Lädt…</div>';
  if(kontenCache === "fehler") return '<div class="leer">Konnte nicht geladen werden. <button class="btn small" data-a="geheMehr" data-x="konten">nochmal</button></div>';
  let h = '<button class="btn primary" data-a="kontNeu" style="margin-bottom:10px">+ Neues Konto</button><div class="card liste">';
  kontenCache.forEach(k => {
    h += '<div class="eintrag"><div class="txt"><strong>' + esc(k.name) + '</strong> <span class="sub">· ' + esc(rollenText(k)) + '</span><br>' + kontoStatus(k) +
         (k.zuletzt ? ' <span class="sub">zuletzt ' + de(k.zuletzt) + '</span>' : '') +
         (k.email ? '<br><span class="sub">' + esc(k.email) + (k.email_bestaetigt ? '' : ' · noch nicht bestätigt') + '</span>' : '') + '</div>' +
         '<div class="knoepfe">' + (k.gesperrt && k.rolle !== "admin" ? '<button class="btn small" data-a="kontEntsperren" data-x="' + k.id + '">Entsperren</button>' : '') +
         (k.rolle === "admin" ? '' : '<button class="btn small" data-a="kontBearbeiten" data-x="' + k.id + '">bearbeiten</button>') + '</div></div>';
  });
  h += '</div>';
  hilfe("Neue Person", "Bekommt einen Einladungscode (7 Tage gültig, einmal) und wählt damit ihr Passwort.");
  hilfe("Passwort vergessen?", "Unter „bearbeiten“ einen neuen Code erzeugen. Das alte Passwort gilt dann nicht mehr.");
  hilfe("Gesperrt?", "Nach zu vielen falschen Passwörtern „Entsperren“ antippen. Das Passwort bleibt.");
  hilfe("Sportler", "Zugänge gibt es auch auf der Seite Sportler.");
  if(darf("admin")) hilfe("Andere Standorte", "Werkstatt-Manager lädst du unter Mehr → Standorte ein.");
  return h;
}
/* Rollen als Häkchen (ab 18.0.0 mehrere je Konto). Werkstatt-Manager nur für den
   Gesamt-Admin. Beim Häkchen „Sportler“ erscheint die Sportler-Auswahl, solange
   das Konto noch mit keinem Sportler verknüpft ist (spFest = verknüpfter Name). */
const ROLLEN_ERKL = { manager:"alles, auch Konten, Preise, Löschen", trainer:"buchen, Tickets, Material und Stammdaten anlegen",
  geschaeftsstelle:"alles ansehen, Rechnungen, Briefkopf", sportler:"eigene Räder, Tickets, Rechnungen" };
function rollenAuswahl(pre, gewaehlt, spFest){
  const l = (darf("admin") ? ["manager"] : []).concat(["trainer", "geschaeftsstelle", "sportler"]);
  const sp = sportlerListe().filter(s => s.aktiv && s.abrechnen && !(Array.isArray(kontenCache) && kontenCache.some(k => k.sportler_id === s.id && k.aktiv)));
  const spBox = pre + 'SpBox';
  let h = '<div class="feld"><span class="lbl">Rollen (auch mehrere)</span><div class="liste">';
  l.forEach(r => {
    h += '<label class="eintrag" style="cursor:pointer"><input type="checkbox" data-rolle="' + pre + '" value="' + r + '"' + (gewaehlt.indexOf(r) >= 0 ? " checked" : "") +
         (r === "sportler" && !spFest ? ' data-zeigt="' + spBox + '"' : '') + ' style="width:20px;height:20px">' +
         '<div class="txt"><strong>' + esc(ROLLEN_TEXT[r]) + '</strong>' + (r === "sportler" && spFest ? ' <span class="sub">· ' + esc(spFest) + '</span>' : '') +
         '<br><span class="sub">' + esc(ROLLEN_ERKL[r]) + '</span></div></label>';
  });
  h += '</div></div>';
  if(!spFest) h += '<div class="feld" id="' + spBox + '"' + (gewaehlt.indexOf("sportler") >= 0 ? "" : " hidden") + '><span class="lbl">Welcher Sportler?</span><select id="' + pre + 'Sportler"><option value="">— wählen —</option>' +
                   sp.map(s => '<option value="' + s.id + '">' + esc(s.name) + '</option>').join("") + '</select></div>';
  return h;
}
function rollenGewaehlt(pre){ return Array.from(document.querySelectorAll('[data-rolle="' + pre + '"]')).filter(c => c.checked).map(c => c.value); }
function pinLaengeFuer(l){ return l.indexOf("manager") >= 0 || l.indexOf("geschaeftsstelle") >= 0 ? 6 : 4; }
function codeZeigen(r){
  const link = appUrl() + "#einladung=" + r.code;
  modal('<h3>Einladung für ' + esc(r.name) + '</h3>' +
    '<div class="card" style="text-align:center"><div class="codegross">' + esc(r.code) + '</div>' +
    '<div style="width:160px;height:160px;margin:10px auto">' + qrSvg(link, {}) + '</div>' +
    '<p class="sub" style="margin:0">Gilt bis ' + esc(new Date(r.gueltig_bis).toLocaleString("de-DE", { day:"2-digit", month:"2-digit", hour:"2-digit", minute:"2-digit" })) + ' Uhr, nur einmal.</p></div>' +
    '<p class="sub">Link öffnen oder in der App „Code“ wählen. Der Code erscheint nur jetzt.</p>' +
    '<div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="codeKopieren" data-x="' + esc(link) + '">Link kopieren</button>' +
    (navigator.share ? '<button class="btn" data-a="codeTeilen" data-x="' + esc(link) + '">Teilen</button>' : '') +
    '<span class="sp"></span><button class="btn primary" data-a="modalZu">Fertig</button></div>');
}
async function kontoRpc(fn, args, nachher){
  if(offline){ toast("Offline — erst wieder mit Netz.", true); return; }
  sperren(true);
  try{ const r = await rpc(fn, args); kontenCache = undefined; if(nachher) nachher(r); else { modalZu(); render(); } return r; }
  catch(e){ toast(e.message, true); }
  finally{ sperren(false); }
}

/* ---------- Standorte (Gesamt-Admin) ---------- */
let standorteCache;   // undefined | "laedt" | "fehler" | [...]
async function ladeStandorte(){
  if(standorteCache === "laedt") return;
  standorteCache = "laedt";
  try{ standorteCache = await rpc("standorte_verwaltung"); }catch(e){ standorteCache = "fehler"; toast(e.message, true); }
  render();
}
/** Gesamt-Admin: alle Standorte mit ihren Werkstatt-Managern — ohne Zugriff auf deren Daten. */
function standorteVerw(){
  if(standorteCache === undefined){ ladeStandorte(); return '<div class="leer">Lädt…</div>'; }
  if(standorteCache === "laedt") return '<div class="leer">Lädt…</div>';
  if(standorteCache === "fehler") return '<div class="leer">Konnte nicht geladen werden. <button class="btn small" data-a="geheMehr" data-x="standorte">nochmal</button></div>';
  let h = '<button class="btn primary" data-a="standortNeu" style="margin-bottom:10px">+ Neuer Standort</button>';
  standorteCache.forEach(st => {
    h += '<div class="card"><div class="row" style="gap:8px"><span class="big" style="flex:1;min-width:0;overflow-wrap:anywhere">' + esc(st.name) + '</span><span class="chip grau">' + esc(st.kuerzel) + '</span>' +
         (st.id === GERAET.standort ? '<span class="chip ok">hier</span>' : st.meine_rolle ? '<button class="btn small" data-a="standortHin" data-x="' + st.id + '">wechseln</button>' : '') + '</div>' +
         '<span class="lbl" style="margin-top:10px">Werkstatt-Manager</span><div class="liste">';
    if(!st.manager.length) h += '<div class="sub">noch keiner</div>';
    st.manager.forEach(k => {
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(k.name) + '</strong><br>' + kontoStatus(k) + (k.zuletzt ? ' <span class="sub">zuletzt ' + de(k.zuletzt) + '</span>' : '') + '</div><div class="knoepfe">' +
           (k.gesperrt ? '<button class="btn small" data-a="kontEntsperren" data-x="' + k.id + '">Entsperren</button>' : '') +
           '<button class="btn small" data-a="stManagerCode" data-x="' + k.id + '">' + (k.pin_gesetzt ? "Passwort zurücksetzen" : "neuer Code") + '</button>' +
           '<button class="btn small" data-a="stManagerAktiv" data-x="' + k.id + '">' + (k.aktiv ? "deaktivieren" : "aktivieren") + '</button></div></div>';
    });
    h += '</div><button class="btn small" style="margin-top:8px" data-a="stManagerNeu" data-x="' + st.id + '">+ Manager einladen</button></div>';
  });
  hilfe("Getrennte Daten", "Du siehst hier nur Name, Kürzel und Werkstatt-Manager. In die Daten eines Standorts kommst du nur mit einer eigenen Rolle dort.");
  hilfe("Kürzel", "Jeder Code beginnt mit dem Kürzel des Standorts (SN-B-101). So landet kein Etikett im falschen Lager.");
  return h;
}
/* ---------- Werkstätten (Gesamt-Admin, ab 22.4.0) ----------
   Alle Organisationen mit Status. Neue Werkstätten melden sich selbst an
   (Probebetrieb). Nach 30 Tagen ohne Freigabe nur lesen; gelöscht wird nichts. */
let orgsCache;   // undefined | "laedt" | "fehler" | [...]
async function ladeOrgs(){
  if(orgsCache === "laedt") return;
  orgsCache = "laedt";
  try{ orgsCache = await rpc("orgs_verwaltung"); }catch(e){ orgsCache = "fehler"; toast(e.message, true); }
  render();
}
const ORG_STATUS = { probe:"Probebetrieb", aktiv:"freigegeben", gesperrt:"gesperrt" };
function orgsVerw(){
  if(orgsCache === undefined){ ladeOrgs(); return '<div class="leer">Lädt…</div>'; }
  if(orgsCache === "laedt") return '<div class="leer">Lädt…</div>';
  if(orgsCache === "fehler") return '<div class="leer">Konnte nicht geladen werden. <button class="btn small" data-a="geheMehr" data-x="werkstaetten">nochmal</button></div>';
  hilfe("Neue Werkstätten", "Melden sich auf der Anmeldeseite selbst an und haben 30 Tage vollen Zugriff. Ohne Freigabe können sie danach nur noch lesen. Gelöscht wird nichts.");
  hilfe("Was du siehst", "Nur Eckdaten, nicht die Daten der Werkstätten.");
  let h = '';
  orgsCache.forEach(o => {
    const tage = Math.floor((Date.now() - new Date(o.angelegt)) / 864e5);
    const chip = o.status === "aktiv" ? '<span class="chip ok">freigegeben</span>' : o.status === "gesperrt" ? '<span class="chip alarm">gesperrt</span>' :
                 o.nur_lesen ? '<span class="chip alarm">nur lesen</span>' : '<span class="chip warn">Probe · Tag ' + (tage + 1) + '/30</span>';
    h += '<div class="card"><div class="row" style="gap:8px"><span class="big" style="flex:1">' + esc(o.name) + '</span><span class="chip grau">' + esc(o.kuerzel) + '</span>' + chip + '</div>' +
         '<p class="sub" style="margin:6px 0 0">' + esc([o.kontakt_name, o.kontakt_mail].filter(Boolean).join(" · ") || "kein Kontakt eingetragen") + '</p>' +
         '<p class="sub" style="margin:2px 0 0">' + esc((o.standorte || []).join(", ")) + ' · ' + o.konten + ' Konten · ' + o.raeder + ' Räder · ' + o.tickets_30 + ' Tickets in 30 Tagen' +
         ' · angemeldet ' + de(o.angelegt) + (o.zuletzt ? ' · zuletzt aktiv ' + de(o.zuletzt) : '') + '</p><div class="row wrapr" style="gap:8px;margin-top:8px">' +
         (o.status !== "aktiv" ? '<button class="btn small primary" data-a="orgStatus" data-x="' + o.id + '|aktiv">Freigeben</button>' : '') +
         (o.status !== "gesperrt" ? '<button class="btn small" data-a="orgStatus" data-x="' + o.id + '|gesperrt">Sperren (nur lesen)</button>' : '') +
         (o.status === "gesperrt" ? '<button class="btn small" data-a="orgStatus" data-x="' + o.id + '|probe">Neuer Probebetrieb (30 Tage)</button>' : '') +
         (o.kontakt_mail ? '<a class="btn small" href="mailto:' + esc(o.kontakt_mail) + '">E-Mail</a>' : '') + '</div></div>';
  });
  return h;
}
function stManager(id){ for(const st of (Array.isArray(standorteCache) ? standorteCache : [])){ const k = st.manager.find(x => x.id === id); if(k) return k; } return null; }
function standortSetzen(id, name){
  GERAET.standort = id; GERAET.standortName = name || ""; merkeGeraet();
  DB = null; ICH = null; kontenCache = undefined; standorteCache = undefined; view.mehr = null; view.tab = "tickets"; view.ticket = null;
  try{ localStorage.removeItem("wSnap"); }catch(e){}
  modalZu(); app.innerHTML = '<div class="leer">Lädt…</div>';
  frischLaden();
}

/* ---------- Briefkopf & Bank (Mehr → Briefkopf) ---------- */
const BRIEFKOPF_FELDER = [
  ["rg_empfaenger", "Zahlungsempfänger / Kontoinhaber", "text", "Steht im Zahlungskasten, im GiroCode und unter dem Gruß."],
  ["iban", "IBAN", "text", ""], ["bic", "BIC", "text", ""], ["bank", "Bank", "text", ""],
  ["zahlungsziel_tage", "Zahlungsziel (Tage)", "number", ""],
  ["rg_absender", "Absenderzeile über der Anschrift", "text", "Eine Zeile, klein über dem Empfänger."],
  ["rg_kopf", "Kontaktblock rechts oben", "area", "Eine Angabe je Zeile; die erste Zeile wird fett."],
  ["rg_text", "Einleitungssatz", "area", ""],
  ["rg_fuss", "Fußzeile", "area", "Spalten durch eine Leerzeile trennen; die erste Zeile jeder Spalte wird fett."]
];
function briefkopfVerw(){
  const S = STANDORT || {};
  let h = '<div class="card">';
  if(darf("manager")) h += feld("Name des Standorts", "bk_name", S.name);
  BRIEFKOPF_FELDER.forEach(([k, l, t, hinweis]) => {
    h += t === "area" ? '<div class="feld"><span class="lbl">' + l + '</span><textarea id="bk_' + k + '" rows="' + (k === "rg_fuss" ? 9 : 4) + '">' + esc(S[k] || "") + '</textarea>' + (hinweis ? '<span class="sub">' + hinweis + '</span>' : '') + '</div>'
                      : feld(l, "bk_" + k, S[k], t, t === "number" ? ' min="0" max="90" step="1"' : '') + (hinweis ? '<p class="sub" style="margin:-8px 0 12px">' + hinweis + '</p>' : '');
  });
  h += '<button class="btn primary" data-a="briefkopfSpeichern">Speichern</button></div>';
  h += '<div class="card"><span class="lbl">Logos</span>' +
       hilfe("Logos", "Eines steht oben mittig auf der Rechnung, eines klein in der Fußzeile (z. B. Bank). Das Bild wird auf dem Gerät verkleinert.") +
       '<div class="grid2"><div class="feld"><span class="lbl">Logo oben</span><input type="file" accept="image/*" data-c="logoDatei" data-x="logo"><button class="btn small link" data-a="logoWeg" data-x="logo">entfernen</button></div>' +
       '<div class="feld"><span class="lbl">Logo Fußzeile</span><input type="file" accept="image/*" data-c="logoDatei" data-x="fuss_logo"><button class="btn small link" data-a="logoWeg" data-x="fuss_logo">entfernen</button></div></div>' +
       hilfe("Vorschau", "Unter Mehr → Rechnungen eine Rechnung drucken.") + '</div>';
  return h;
}
let logoCache = {};
async function standortLogos(){
  const id = GERAET.standort;
  if(!logoCache[id]){
    const r = await rest("/standort?id=eq." + id + "&select=logo,fuss_logo");
    logoCache[id] = r[0] || {};
  }
  return logoCache[id];
}

/* ---------- Ansicht für Sportler ---------- */
async function ladeSportler(){
  const [raeder, tickets, rechnungen, sportler, stueck, artikel, standort] = await Promise.all([
    rest("/v_rad?order=id"), rest("/ticket?order=id.desc&limit=50"), rest("/rechnung?order=id.desc&limit=50"),
    rest("/sportler"), rest("/stueck?order=nummer"), rest("/artikel?order=code"), rest("/standort?select=" + STANDORT_SPALTEN)
  ]);
  const ids = tickets.map(t => t.id).join(",");
  const [ausgeliehen, mk, positionen, , sitzpos] = await Promise.all([
    rest("/v_ausgeliehen?order=seit.desc"), ladeMerkmale(),
    tickets.length ? rest("/ticket_position?ticket_id=in.(" + ids + ")&status=neq.storniert&order=id") : [], stueckeAnTickets(tickets),
    rest("/v_sitzposition?order=id").catch(e => { if(e instanceof NetzFehler || e instanceof AbgemeldetFehler) throw e; return undefined; })   // Sitzposition (ab 21.8.0; ohne Migration: keine)
  ]);
  // Anzahl Fotos der offenen Tickets (für „Fotos ergänzen“, höchstens FOTOS_PRO_TICKET)
  const offeneIds = tickets.filter(t => t.status === "offen" || t.status === "angenommen").map(t => t.id);
  const fotoIds = offeneIds.length ? await rest("/foto?ticket_id=in.(" + offeneIds.join(",") + ")&select=ticket_id") : [];
  const fotoAnzahl = {};
  fotoIds.forEach(x => fotoAnzahl[x.ticket_id] = (fotoAnzahl[x.ticket_id] || 0) + 1);
  STANDORT = standort[0] || null;
  DB = { bestand:[], artikel, raeder, sportler, stueck, tickets, positionen, koffer:[], termine:[], rechnungen, offenePosten:[], zaehlung:[], bestellungen:[],
         tags:null, artikelTags:[], stueckTags:[], tsDa:true, kategorien:null, fotoAnzahl, ausgeliehen, mk, sitzpos };
  stand = new Date();
  offline = false;
}
function sportlerView(){
  const offen = t => t.status === "offen" || t.status === "angenommen";
  let h = '<h2 class="sec" style="margin-top:4px">Meine Räder</h2>';
  if(!(DB.raeder||[]).length) h += '<div class="leer">Dir ist noch kein Rad zugeordnet. Sag deinem Trainer Bescheid.</div>';
  (DB.raeder||[]).forEach(r => {
    const t = spOffeneTickets(r.id);
    const steht = t.some(x => !x.fahrbereit);
    h += '<div class="card"><div class="row" style="gap:8px;align-items:flex-start"><div style="flex:1;min-width:0"><span class="big">' + esc(r.bezeichnung || r.id) + '</span>' +
         '<div class="sub">' + esc([r.id, r.typ, r.marke, r.groesse ? "Gr. " + r.groesse : "", mkText(r, zielRad(r.typ))].filter(Boolean).join(" · ")) + '</div></div>' +
         (t.length ? '<span class="chip ' + (steht ? "alarm" : "warn") + '">' + (steht ? "steht · " : "") + (t.length === 1 ? '1 Ticket offen' : t.length + ' Tickets offen') + '</span>'
                   : '<span class="chip ok">alles ok</span>') + '</div>';
    // ab 21.13.0 mehrere offene Tickets je Rad (Sportler melden, solange weniger als SPORTLER_TICKETS_JE_ZIEL offen sind)
    if(t.length) h += '<div class="liste" style="margin-top:8px">' + t.map(spTicketZeile).join("") + '</div>';
    h += t.length < SPORTLER_TICKETS_JE_ZIEL
      ? '<button class="btn voll' + (t.length ? '' : ' rot') + '" style="margin-top:10px" data-a="spProblem" data-x="' + esc(r.id) + '">' + (t.length ? 'Weiteres Problem melden' : 'Problem melden') + '</button>'
      : '<p class="sub" style="margin:8px 0 0">' + t.length + ' Tickets sind offen — weitere bitte direkt mit der Werkstatt besprechen.</p>';
    h += spSportlerKarte(r) + mVorschau("rad", r.id) + '</div>';   // Fotos des Rads (ab 22.2.0)
  });
  // Zugeordnetes Material (ab 21.5.0; ab 21.11.0 auch Teile an den eigenen Rädern), z. B. Laufräder in der Laufradtasche
  const ich = ICH && ICH.sportler_id, fest = ich ? (DB.stueck || []).filter(x => stueckSportlerId(x) === ich && x.ort !== "ausgemustert") : [];
  if(fest.length){
    h += '<h2 class="sec">Meine Ausrüstung</h2><div class="card liste">';
    fest.forEach(x => {
      const n = spOffeneTickets("stueck:" + x.nummer).length;
      const st = n ? '<span class="chip warn">' + (n === 1 ? 'Ticket offen' : n + ' Tickets offen') + '</span>' : x.zustand === "defekt" ? '<span class="chip alarm">defekt</span>' : x.zustand === "zu prüfen" ? '<span class="chip warn">wird geprüft</span>' : '<span class="chip ok">ok</span>';
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(x.typ) + (x.marke ? ' · ' + esc(x.marke) : '') + '</strong><br><span class="sub">' +
           esc([anzeigeNummer(x.nummer), x.detail, x.rad_id ? "am Rad " + ((rad(x.rad_id) || {}).bezeichnung || x.rad_id) : x.ort].filter(Boolean).join(" · ")) + '</span></div>' + st +
           (n < SPORTLER_TICKETS_JE_ZIEL ? '<button class="btn small' + (n ? '' : ' rot') + '" data-a="spProblem" data-x="stueck:' + esc(x.nummer) + '">Problem melden</button>' : '') + '</div>';
    });
    h += '</div>';
  }
  h += spPushKarte();
  const leih = (DB.ausgeliehen || []).filter(z => num(z.menge) > 0);
  if(leih.length){
    h += '<h2 class="sec">Ausgeliehene Bekleidung</h2><div class="card liste">';
    leih.forEach(z => h += '<div class="eintrag"><div class="txt"><strong>' + esc((artikel(z.code) || {}).name || z.code) + '</strong> ' + esc(grName(z.groesse)) +
                           '<br><span class="sub">' + zahl(z.menge) + ' Stück' + (z.seit ? ' · seit ' + de(z.seit) : '') + '</span></div></div>');
    h += '</div><p class="sub">Leihgabe — bitte zurückgeben, wenn du sie nicht mehr brauchst.</p>';
  }
  const tl = (DB.tickets||[]).slice().sort((a, b) => (offen(b) - offen(a)) || (b.id - a.id));
  h += '<h2 class="sec">Meine Tickets</h2>';
  if(!tl.length) h += '<div class="leer">Noch keine Tickets.</div>';
  else h += '<div class="card liste">' + tl.map(spTicketZeile).join("") + '</div>';
  h += '<h2 class="sec">Meine Rechnungen</h2>';
  if(!(DB.rechnungen||[]).length) h += '<div class="leer">Keine Rechnungen.</div>';
  else {
    h += '<div class="card liste">';
    DB.rechnungen.forEach(r => {
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(r.nummer) + '</strong><br><span class="sub">' + deLang(r.datum) + ' · ' + eur(r.summe) + '</span></div>' +
           (r.status === "bezahlt" ? '<span class="chip ok">bezahlt</span>' : r.status === "storniert" ? '<span class="chip grau">storniert</span>' : '<span class="chip warn">offen</span>') +
           '<button class="btn small" data-a="rechnungZeigen" data-x="' + r.id + '">anzeigen</button></div>';
    });
    h += '</div>';
  }
  return h;
}
/** Offene Tickets für ein Rad (id) oder ein eigenes Teil ("stueck:NR"), älteste zuerst. */
function spOffeneTickets(ziel){
  const nr = String(ziel).indexOf("stueck:") === 0 ? String(ziel).slice(7) : null;
  return (DB.tickets||[]).filter(x => (x.status === "offen" || x.status === "angenommen") && (nr ? tStuecke(x).indexOf(nr) >= 0 : x.rad_id === ziel))
    .sort((a, b) => a.id - b.id);
}
/** Stand eines Tickets aus Sicht des Sportlers (ab 21.13.0): [Text, Chip-Klasse] */
function spStatus(t){
  if(t.status === "erledigt") return ["erledigt", "ok"];
  if(t.status === "storniert") return t.verfallen ? ["verfallen", "grau"] : (t.bestaetigt_am === null && t.storniert_von && t.storniert_von === bearbeiter) ? ["zurückgezogen", "grau"] : ["storniert", "grau"];
  if(unbestaetigt(t)) return ["wartet auf Bestätigung", "warn"];
  if(t.status === "angenommen") return ["in Arbeit", "warn"];
  return ["bestätigt", "blau"];
}
function spTicketZeile(t){
  const p = positionen(t.id), alle = schritte(t.id), fertig = alle.filter(schrittFertig).length, st = spStatus(t);
  const offen = t.status === "offen" || t.status === "angenommen";
  return '<div class="eintrag"><div class="txt"><strong>' + esc(t.problem) + '</strong><br><span class="sub">' + tnr(t.id) + ' · ' + esc(ticketObjekt(t)) +
         ' · ' + de(t.angelegt) + (offen && t.soll_fertig ? ' · bis ' + de(t.soll_fertig) : '') + (offen && alle.length && !unbestaetigt(t) ? ' · ' + fertig + '/' + alle.length + ' Schritte' : '') +
         (t.status === "erledigt" && t.erledigt_am ? ' · erledigt ' + de(t.erledigt_am) : '') + '</span></div>' +
         '<span class="chip ' + st[1] + '">' + st[0] + '</span><button class="btn small" data-a="spTicket" data-x="' + t.id + '">ansehen</button></div>';
}
/** Ein Ticket ansehen: unbestätigt → Fotos ergänzen oder zurückziehen; bestätigt → was geplant ist (ab 21.13.0). */
function spTicketForm(id){
  const t = (DB.tickets||[]).find(x => x.id === id); if(!t){ toast("Ticket nicht gefunden.", true); return; }
  const st = spStatus(t), zuBest = unbestaetigt(t);
  let h = '<h3>' + tnr(t.id) + ' <span class="chip ' + st[1] + '">' + st[0] + '</span></h3><p class="sub" style="margin-top:-6px">' + esc(ticketObjekt(t)) + '</p>' +
          '<div class="card"><strong>' + esc(t.problem) + '</strong><br><span class="sub">gemeldet ' + de(t.angelegt) + (t.soll_fertig ? ' · gebraucht bis ' + de(t.soll_fertig) : '') +
          (t.rad_id && !t.fahrbereit ? ' · steht' : '') + '</span></div>';
  if(zuBest){
    const n = (DB.fotoAnzahl || {})[t.id] || 0, frei = Math.max(FOTOS_PRO_TICKET - n, 0);
    h += '<p class="sub">Ohne Bestätigung der Werkstatt verfällt es <strong>' + esc(verfallText(t)) + '</strong>. Bis zur Bestätigung kannst du Fotos ergänzen oder es zurückziehen.</p>';
    if(frei) h += '<div class="feld"><span class="lbl">Fotos ergänzen (' + n + '/' + FOTOS_PRO_TICKET + ')</span><input type="file" id="spFotos" accept="image/*" multiple></div>';
    h += '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Schließen</button><button class="btn small" data-a="spZurueck" data-x="' + t.id + '">Zurückziehen</button><span class="sp"></span>' +
         (frei ? '<button class="btn primary" data-a="spFotosOk" data-x="' + t.id + '">Fotos senden</button>' : '') + '</div>';
  } else {
    const alle = schritte(t.id);
    if(alle.length){
      // Preise nur, wenn du selbst zahlst und berechnet wirst
      const ich = (DB.sportler || []).find(s => s.id === (ICH && ICH.sportler_id));
      const mitPreis = !!ich && ich.abrechnen && t.kostentraeger_id === ich.id;
      let summe = 0;
      h += '<span class="lbl">' + (t.status === "erledigt" ? 'Gemacht' : 'Geplant') + '</span><div class="liste" style="margin-bottom:8px">';
      alle.forEach(p => {
        const a = p.code ? artikel(p.code) : null, betrag = a ? num(a.preis) * num(p.menge || 1) : 0;
        summe += betrag;
        h += '<div class="eintrag"><div class="txt">' + (a && a.art !== "Pauschale" ? zahl(p.menge) + '× ' : '') + esc(schrittName(p)) +
             (schrittFertig(p) ? ' <span class="sub">· erledigt</span>' : '') + '</div>' + (mitPreis && betrag ? '<span class="sub">' + eur(betrag) + '</span>' : '') + '</div>';
      });
      h += '</div>';
      if(mitPreis && summe) h += '<p class="sub" style="margin:0 0 8px">Voraussichtlich ca. <strong>' + eur(summe) + '</strong> — abgerechnet wird, was tatsächlich verbaut wird.</p>';
    }
    if(t.status === "offen" || t.status === "angenommen")
      h += '<p class="sub">Das Ticket ist fest eingeplant. Änderungen oder Ergänzungen bitte direkt mit der Werkstatt besprechen.</p>';
    h += '<div class="row"><span class="sp"></span><button class="btn" data-a="modalZu">Schließen</button></div>';
  }
  modal(h);
}
/** Problem melden als Sportler: für ein eigenes Rad (radId) oder ab 21.6.0 für eigenes Material ("stueck:NR"). */
function spProblemForm(radId){
  const nr = String(radId).indexOf("stueck:") === 0 ? String(radId).slice(7) : null;
  const s = nr ? stueckNr(nr) : null;
  if(nr && !s){ toast("Das Teil gehört nicht zu dir.", true); return; }
  const r = nr ? { id:anzeigeNummer(s.nummer), bezeichnung:s.typ + (s.marke ? " · " + s.marke : "") } : rad(radId);
  if(!r){ toast("Das Rad gehört nicht zu dir.", true); return; }
  // Ab 21.13.0 nur, solange weniger als SPORTLER_TICKETS_JE_ZIEL Tickets offen sind (der Rest bleibt der Werkstatt)
  if(spOffeneTickets(radId).length >= SPORTLER_TICKETS_JE_ZIEL){
    toast("Es sind schon " + SPORTLER_TICKETS_JE_ZIEL + " Tickets offen — weitere bitte direkt mit der Werkstatt besprechen.", true); return;
  }
  const frueh = iso(plusTage(SPORTLER_FRUEHESTENS_TAGE));
  modal('<h3>Problem melden</h3><p class="sub" style="margin-top:-6px">' + esc(r.bezeichnung || r.id) + ' · ' + esc(r.id) + '</p>' +
    '<div class="feld"><span class="lbl">Was ist los?</span><textarea id="spText" placeholder="' + (nr ? 'z. B. Speiche lose, Lager läuft rau' : 'z. B. Kette springt im großen Gang') + '"></textarea></div>' +
    '<div class="feld"><span class="lbl">' + (nr ? 'Kannst du es noch benutzen?' : 'Kannst du noch fahren?') + '</span><select id="spFahr"><option value="ja">' + (nr ? 'Ja, geht noch' : 'Ja, fahrbereit') + '</option><option value="nein">' + (nr ? 'Nein — nicht benutzbar' : 'Nein — das Rad steht') + '</option></select></div>' +
    '<div class="feld"><span class="lbl">Bis wann brauchst du es?</span><input type="date" id="spDatum" min="' + frueh + '">' +
    '<span class="sub">Frühestens übermorgen (' + de(frueh) + '). Dringendes direkt klären.</span></div>' +
    '<div class="feld"><span class="lbl">Fotos (optional)</span><input type="file" id="spFotos" accept="image/*" multiple></div>' +
    '<p class="sub">Nach der Bestätigung lässt sich nichts mehr ergänzen.</p>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn rot" data-a="spProblemOk" data-x="' + esc(radId) + '">Melden</button></div>');
}
/** Benachrichtigung „Ticket fertig“ für Sportler (ab 21.13.0) */
function spPushKarte(){
  if(pushCacheFuer !== pushSchluessel() && pushCache !== "laedt") pushCache = undefined;
  if(pushCache === undefined){ setTimeout(ladePush, 0); return ''; }
  const d = pushDaten();
  if(!d || !d.darf_fertig) return '';
  const hier = d.geraete.find(g => g.endpoint === pushHier), hindernis = pushHindernis();
  let h = '<h2 class="sec">Benachrichtigung</h2><div class="card"><div class="row"><span class="sp"><strong>Wenn ein Ticket fertig ist</strong><br>' +
          '<span class="sub">Nachricht aufs Handy, zwischen 7 und 19 Uhr.</span></span>' +
          '<span class="chip ' + (hier ? 'ok">an' : 'grau">aus') + '</span></div>';
  if(hier) h += '<button class="btn small" style="margin-top:8px" data-a="pushAus">Auf diesem Gerät ausschalten</button>';
  else if(hindernis) h += '<p class="sub" style="margin:8px 0 0">' + esc(hindernis) + '</p>';
  else h += '<button class="btn primary voll" style="margin-top:8px" data-a="pushEin">Auf diesem Gerät einschalten</button>' +
            '<p class="sub" style="margin:6px 0 0">Danach bitte „Erlauben“ antippen.</p>';
  return h + '</div>';
}

/* ---------- Aktionen ---------- */
Object.assign(A, {
  anmStandort: x => {
    if(x === "wechseln"){
      if(sitzungen().length){ toast("Erst alle abmelden — oder „Standort wechseln“ im Menü oben rechts.", true); return; }
      modalZu(); anm = { schritt:"standort", wechseln:true, imModal:false, pin:"", bleiben:true }; anmeldungZeigen(); return;
    }
    const s = (anm && anm.standorte || []).find(y => y.id === Number(x)); if(!s) return;
    GERAET.standort = s.id; GERAET.standortName = s.name; merkeGeraet();
    anm = { schritt:"wer", imModal:anm.imModal, pin:"", bleiben:true }; anmeldungZeigen();
  },
  anmWahl: x => { const k = (anm.liste||[]).find(y => y.id === Number(x)); if(!k) return; Object.assign(anm, { schritt:"pin", konto:k.id, name:k.name, pin:"", fehler:"" }); anmeldungZeigen(); },
  anmName: () => { Object.assign(anm, { schritt:"name", konto:null, pin:"", fehler:"" }); anmeldungZeigen(); },
  anmNameOk: () => { const n = wert("anmNameFeld"); if(!n){ toast("Name fehlt.", true); return; } Object.assign(anm, { schritt:"pin", konto:null, name:n, pin:"", fehler:"" }); anmeldungZeigen(); },
  anmCode: () => { Object.assign(anm, { schritt:"code", fehler:"" }); anmeldungZeigen(); },
  anmCodeOk: async () => {
    const c = wert("anmCodeFeld"); if(!c){ toast("Code fehlt.", true); return; }
    anm.code = c.toUpperCase();
    try{
      const r = await rpc("einladung_pruefen", { p_code:anm.code });
      if(!r.ok){ anm.fehler = r.fehler; anmeldungZeigen(); return; }
      Object.assign(anm, { schritt:"codepin", codeInfo:r, fehler:"" }); anmeldungZeigen();
    }catch(e){ anm.fehler = e instanceof NetzFehler ? "Keine Verbindung." : e.message; anmeldungZeigen(); }
  },
  anmCodePinOk: async () => {
    const p1 = wert("anmPin1"), p2 = wert("anmPin2"), b = $("anmBleiben");
    if(!p1){ anm.fehler = "Bitte ein Passwort eingeben."; anmeldungZeigen(); return; }
    if(p1 !== p2){ anm.fehler = "Die beiden Eingaben sind nicht gleich."; anmeldungZeigen(); return; }
    if(anm.sendet) return; anm.sendet = true;
    try{
      const r = await rpc("einladung_einloesen", { p_code:anm.code, p_pin:p1, p_geraet:GERAET.modus, p_bleiben:b ? b.checked : true });
      anm.sendet = false;
      if(!r.ok){ anm.fehler = r.fehler; anmeldungZeigen(); return; }
      anmFertig(r);
    }catch(e){ anm.sendet = false; anm.fehler = e instanceof NetzFehler ? "Keine Verbindung." : e.message; anmeldungZeigen(); }
  },
  anmUmstiegOk: async () => {
    const a = anm; if(!a || a.schritt !== "umstieg" || a.sendet) return;
    const p1 = wert("anmPin1"), p2 = wert("anmPin2"), b = $("anmBleiben"); if(b) a.bleiben = b.checked;
    if(!p1){ a.fehler = "Bitte ein Passwort eingeben."; anmeldungZeigen(); return; }
    if(p1 !== p2){ a.fehler = "Die beiden Eingaben sind nicht gleich."; anmeldungZeigen(); return; }
    a.sendet = true;
    try{
      const r = await rpc("anmelden_umstieg", { p_standort:GERAET.standort, p_pin:a.altPin, p_neu:p1, p_konto:a.konto || null,
                                                p_name:a.konto ? null : a.name, p_geraet:GERAET.modus, p_bleiben:a.bleiben, p_geraet_token:vertrautListe() });
      a.sendet = false;
      if(r && r.zweiter_schritt){ zweitStarten(a, r, a.altPin); return; }
      if(!r || !r.ok){
        a.fehler = (r && r.fehler) || "Anmeldung fehlgeschlagen.";
        if(!(r && r.umstieg)) Object.assign(a, { schritt:"pin", altPin:"" });   // z. B. inzwischen gesperrt
        anmeldungZeigen(); return;
      }
      a.altPin = ""; toast("Passwort gespeichert");
      anmFertig(r);
    }catch(e){ a.sendet = false; a.fehler = e instanceof NetzFehler ? "Keine Verbindung." : e.message; anmeldungZeigen(); }
  },
  anmOk: () => anmPinSenden(),
  anmZweitSchicken: () => zweitSchicken(),
  anmZweitOk: async () => {
    const a = anm; if(!a || a.schritt !== "zweit" || a.sendet) return;
    const c = wert("anmZweitCode").replace(/\s+/g, ""), b = $("anmBleiben"); if(b) a.bleiben = b.checked;
    if(!/^[0-9]{4,8}$/.test(c)){ a.fehler = "Bitte den Code aus der E-Mail eingeben."; anmeldungZeigen(); return; }
    a.sendet = true; anmeldungZeigen();
    try{
      const t = await mailCodeEinloesen(a.mail, c);
      const r = await rpc("anmelden_email", { p_token:t, p_geraet:GERAET.modus, p_bleiben:a.bleiben, p_pin:null, p_geraet_token:vertrautListe(), p_passwort:a.passwort });
      a.sendet = false;
      if(!r || !r.ok){ a.fehler = (r && r.fehler) || "Anmeldung fehlgeschlagen."; anmeldungZeigen(); return; }
      a.passwort = "";
      anmFertig(r);
    }catch(e){ a.sendet = false; a.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  kontEntsperren: x => kontoRpc("konto_entsperren", { p_konto:Number(x) }, () => { toast("Entsperrt – das Passwort gilt weiter"); glockeStand = 0; standorteCache = undefined; render(); }),
  glockeTeam: () => { modalZu(); A.geheMehr("konten"); },
  glockeTicket: x => { modalZu(); A.zumTicket(x); },   // ab 22.15.0
  anmZurueck: () => {
    if(!anm) return;
    if(anm.laedtFehler){ anm.laedtFehler = false; anm.fehler = ""; anmeldungZeigen(); return; }
    Object.assign(anm, { schritt: GERAET.standort ? "wer" : "standort", pin:"", altPin:"", passwort:"", fehler:"", konto:null });
    anmeldungZeigen();
  },
  anmGeraet: () => geraetDialog(),
  // Neue Werkstatt anmelden (ab 22.4.0)
  orgStatus: async x => {
    const [id, st] = x.split("|"), o = (Array.isArray(orgsCache) ? orgsCache : []).find(y => y.id === Number(id));
    const frage = st === "aktiv" ? "freigeben? Sie hat dann dauerhaft vollen Zugriff." : st === "gesperrt" ? "sperren? Sie kann dann nur noch lesen, gelöscht wird nichts." : "neu in den Probebetrieb setzen? Sie hat dann wieder 30 Tage vollen Zugriff.";
    if(!confirm((o ? o.name : "Werkstatt") + " " + frage)) return;
    sperren(true);
    try{ await rpc("org_status_setzen", { p_org:Number(id), p_status:st }); toast(ORG_STATUS[st] ? "Status: " + ORG_STATUS[st] : "Gespeichert"); orgsCache = undefined; frischLaden(); }
    catch(e){ toast(e.message, true); }
    finally{ sperren(false); }
  },
  regStart: () => { if(!anm) return; Object.assign(anm, { schritt:"reg", fehler:"", sendet:false, reg:anm.reg || {} }); anmeldungZeigen(); },
  regZurueck: () => { if(!anm) return; Object.assign(anm, { schritt:"reg", fehler:"" }); anmeldungZeigen(); },
  regMailOk: async () => {
    if(!anm || anm.sendet) return;
    if(anm.schritt === "reg"){
      anm.reg = { org:wert("regOrg").replace(/\s+/g, " "), kz:wert("regKz").toUpperCase(), name:wert("regName").replace(/\s+/g, " ") };
      anm.mail = wert("regMail").toLowerCase();
    }
    const r = anm.reg, f = !r.org ? "Bitte den Namen der Werkstatt bzw. des Vereins eingeben." :
      !/^[A-Z0-9]{2,4}$/.test(r.kz) ? "Kürzel: 2–4 Buchstaben oder Ziffern, z. B. RSV." :
      !/\S+\s+\S+/.test(r.name) ? "Bitte Vor- und Nachnamen eingeben." :
      !mailGueltig(anm.mail || "") ? "Bitte eine gültige E-Mail-Adresse eingeben." : "";
    if(f){ anm.fehler = f; anmeldungZeigen(); return; }
    anm.sendet = true;
    try{ await mailCodeSchicken(anm.mail); Object.assign(anm, { schritt:"regcode", fehler:"", sendet:false }); anmeldungZeigen(); toast("Code geschickt"); }
    catch(e){ anm.sendet = false; anm.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  regCodeOk: async () => {
    if(!anm || anm.sendet) return;
    const c = wert("regCode").replace(/\s+/g, ""), b = $("anmBleiben"), r = anm.reg;
    if(!/^[0-9]{4,8}$/.test(c)){ anm.fehler = "Bitte den Code aus der E-Mail eingeben."; anmeldungZeigen(); return; }
    anm.sendet = true;
    try{
      const t = await mailCodeEinloesen(anm.mail, c);
      const x = await rpc("werkstatt_registrieren", { p_auth:t, p_org:r.org, p_kuerzel:r.kz, p_name:r.name, p_geraet:GERAET.modus, p_bleiben:b ? b.checked : true });
      anm.sendet = false;
      if(!x || !x.ok){ anm.fehler = (x && x.fehler) || "Hat nicht geklappt."; Object.assign(anm, { schritt:"reg" }); anmeldungZeigen(); return; }
      GERAET.standort = x.standort_id; GERAET.standortName = x.standort; merkeGeraet();
      anmFertig(x);
      setTimeout(() => tourWillkommen(r.org), 600);   // Einrichtungstour (ab 22.18.0, js/tour.js)
    }catch(e){ anm.sendet = false; anm.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  anmMail: () => { Object.assign(anm, { schritt:"mail", fehler:"", sendet:false }); anmeldungZeigen(); },
  anmMailOk: async () => {
    if(!anm || anm.sendet) return;
    const m = anm.schritt === "mail" ? wert("anmMailFeld").toLowerCase() : anm.mail;
    if(!mailGueltig(m || "")){ anm.fehler = "Bitte eine gültige E-Mail-Adresse eingeben."; anmeldungZeigen(); return; }
    anm.mail = m; anm.sendet = true;
    try{ await mailCodeSchicken(m); Object.assign(anm, { schritt:"mailcode", fehler:"", sendet:false }); anmeldungZeigen(); toast("Code geschickt"); }
    catch(e){ anm.sendet = false; anm.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  anmMailCodeOk: async () => {
    if(!anm || anm.sendet) return;
    const c = wert("anmMailCode").replace(/\s+/g, ""), b = $("anmBleiben"), neu = $("anmNeuPin") && $("anmNeuPin").checked;
    const p1 = neu ? wert("anmPin1") : "", p2 = neu ? wert("anmPin2") : "";
    if(!/^[0-9]{4,8}$/.test(c)){ anm.fehler = "Bitte den Code aus der E-Mail eingeben."; anmeldungZeigen(); return; }
    if(neu && !p1){ anm.fehler = "Bitte das neue Passwort eingeben."; anm.neuPin = true; anmeldungZeigen(); return; }
    if(neu && p1 !== p2){ anm.fehler = "Die beiden Eingaben sind nicht gleich."; anm.neuPin = true; anmeldungZeigen(); return; }
    anm.sendet = true;
    try{
      const t = await mailCodeEinloesen(anm.mail, c);
      const r = await rpc("anmelden_email", { p_token:t, p_geraet:GERAET.modus, p_bleiben:b ? b.checked : true, p_pin:neu ? p1 : null, p_geraet_token:vertrautListe() });
      anm.sendet = false;
      if(!r || !r.ok){ anm.fehler = (r && r.fehler) || "Anmeldung fehlgeschlagen."; anm.neuPin = neu; anmeldungZeigen(); return; }
      anmFertig(r);
    }catch(e){ anm.sendet = false; anm.neuPin = neu; anm.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  linkWeg: () => { anm = null; try{ history.replaceState(null, "", location.pathname + location.search); }catch(e){} render(); },
  linkZurueck: () => { if(!anm) return; Object.assign(anm, { schritt:"link", fehler:"" }); anmeldungZeigen(); },
  linkMailOk: async () => {
    if(!anm || anm.sendet) return;
    if(anm.schritt === "link"){
      if($("lkName")) anm.name = wert("lkName");
      anm.mail = wert("lkMail").toLowerCase();
    }
    if(anm.linkInfo && (anm.linkInfo.art === "gruppe" || anm.linkInfo.art === "team") && !(anm.name || "").includes(" ")){ anm.fehler = "Bitte Vor- und Nachnamen eingeben."; anmeldungZeigen(); return; }
    if(!mailGueltig(anm.mail || "")){ anm.fehler = "Bitte eine gültige E-Mail-Adresse eingeben."; anmeldungZeigen(); return; }
    anm.sendet = true;
    try{ await mailCodeSchicken(anm.mail); Object.assign(anm, { schritt:"linkcode", fehler:"", sendet:false }); anmeldungZeigen(); toast("Code geschickt"); }
    catch(e){ anm.sendet = false; anm.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  linkCodeOk: async () => {
    if(!anm || anm.sendet) return;
    const c = wert("lkCode").replace(/\s+/g, ""), b = $("anmBleiben");
    if(!/^[0-9]{4,8}$/.test(c)){ anm.fehler = "Bitte den Code aus der E-Mail eingeben."; anmeldungZeigen(); return; }
    anm.sendet = true;
    try{
      const t = await mailCodeEinloesen(anm.mail, c);
      const team = anm.linkInfo && anm.linkInfo.art === "team";   // ab 22.16.0
      const r = team ? await rpc("team_link_einloesen", { p_token:anm.token, p_auth:t, p_name:anm.name || null, p_geraet:GERAET.modus, p_bleiben:b ? b.checked : true })
                     : await rpc("link_einloesen", { p_token:anm.token, p_auth:t, p_name:anm.name || null, p_pin:null, p_geraet:GERAET.modus, p_bleiben:b ? b.checked : true });
      anm.sendet = false;
      if(!r || !r.ok){ anm.fehler = (r && r.fehler) || "Hat nicht geklappt."; anmeldungZeigen(); return; }
      anmFertig(r);
    }catch(e){ anm.sendet = false; anm.fehler = fehlerText(e); anmeldungZeigen(); }
  },
  sportlerLink: async x => {
    const r = await kontoRpc("sportler_link", { p_sportler:Number(x) }, () => {});
    if(!r) return;
    linkZeigen("Zugang für " + esc(r.name), linkUrl(r.token),
      'Persönlicher Link, gilt bis ' + de(r.gueltig_bis) + ' und nur einmal. ' + (r.hat_konto ? 'Das bisherige Konto bekommt damit eine E-Mail-Adresse; das Passwort bleibt.' : 'Damit richtet ' + esc(r.name) + ' den Zugang mit der eigenen E-Mail ein.') +
      ' Ein neuer Link macht diesen ungültig.');
  },
  gruppenLink: async x => {
    if(x === "neu" && !confirm("Neuen Gruppen-Link erzeugen? Der bisherige Link funktioniert danach nicht mehr.")) return;
    const r = await kontoRpc("gruppen_link", { p_neu:x === "neu" }, () => {});
    if(!r) return;
    linkZeigen("Gruppen-Link für Sportler", linkUrl(r.token),
      'Für eure Sportler-Gruppe, z. B. im Gruppenchat. Wer ihn öffnet, trägt Namen und E-Mail ein und ist danach als Sportler dabei; gibt es den Namen schon (ohne Zugang), wird der vorhandene Eintrag genommen. ' +
      'Gilt bis 30 Tage nach der letzten Nutzung' + (r.gueltig_bis ? ' (zurzeit bis ' + de(r.gueltig_bis) + ')' : '') + '. Neue Sportler siehst du unter der Glocke oben.',
      '<button class="btn" data-a="gruppenLink" data-x="neu">neuen Link</button>');
  },
  glockeSportler: () => { modalZu(); A.geheMehr("sportler"); },
  mailHinterlegen: () => { mailDlg = { schritt:"mail" }; mailDialog(); },
  mailZurueck: () => { if(!mailDlg) return; Object.assign(mailDlg, { schritt:"mail", fehler:"" }); mailDialog(); },
  mailSchicken: async () => {
    const d = mailDlg; if(!d || d.sendet) return;
    const m = d.schritt === "mail" ? wert("mailNeu").toLowerCase() : d.mail;
    if(!mailGueltig(m || "")){ d.fehler = "Bitte eine gültige E-Mail-Adresse eingeben."; mailDialog(); return; }
    d.mail = m; d.sendet = true;
    try{ await mailCodeSchicken(m); Object.assign(d, { schritt:"code", fehler:"", sendet:false }); mailDialog(); toast("Code geschickt"); }
    catch(e){ d.sendet = false; d.fehler = fehlerText(e); mailDialog(); }
  },
  mailCodeOk: async () => {
    const d = mailDlg; if(!d || d.sendet) return;
    const c = wert("mailCode").replace(/\s+/g, "");
    if(!/^[0-9]{4,8}$/.test(c)){ d.fehler = "Bitte den Code aus der E-Mail eingeben."; mailDialog(); return; }
    d.sendet = true;
    try{
      const t = await mailCodeEinloesen(d.mail, c);
      const r = await rpc("email_bestaetigen", { p_token:t });
      d.sendet = false;
      if(!r || !r.ok){ d.fehler = (r && r.fehler) || "Hat nicht geklappt."; mailDialog(); return; }
      if(ICH) ICH.email = r.email;
      const s = aktiveSitzung(); if(s){ s.email = r.email; merkeSitzungen(); }
      mailDlg = null; modalZu(); toast("E-Mail gespeichert"); render();
    }catch(e){ d.sendet = false; d.fehler = fehlerText(e); mailDialog(); }
  },
  mailSpaeter: () => { try{ localStorage.setItem("wMailSpaeter", String(Date.now() + 7 * 864e5)); }catch(e){} renderBanner(); },
  anmAbbrechen: () => { const m = anm && anm.imModal; anm = null; if(m) modalZu(); render(); },
  kontoMenue: () => kontoMenue(),
  kontoAktiv: x => { aktivKonto = Number(x); merkeSitzungen(); modalZu(); toast("Aktiv: " + (aktiveSitzung() || {}).name); frischLaden(); },
  kontoAustragen: async x => {
    await austragen(Number(x));
    modalZu();
    if(!aktiveSitzung()){ DB = null; ICH = null; render(); return; }
    frischLaden();
  },
  kontoAlleAus: async () => {
    if(!confirm("Alle eingetragenen Personen austragen?")) return;
    for(const s of sitzungen().slice()) await austragen(s.konto_id);
    demoStandortZurueck(); modalZu(); DB = null; ICH = null; render();
  },
  abmelden: async () => { if(DEMO) return A.demoVerlassen(); await austragen(aktivKonto); try{ localStorage.removeItem("wSnap"); }catch(e){} demoStandortZurueck(); modalZu(); DB = null; ICH = null; render(); },
  // Demo-Werkstatt (ab 22.9.0, seit 1.0.3 unter …/demo/)
  demoStart: () => { if(DEMO) demoStarten(); else location.href = DEMO_ADRESSE; },
  demoVerlassen: async () => { await demoEnde(); location.href = STARTSEITE; },
  demoEigene: async () => { await demoEnde(); location.href = "../#neu"; },
  personEintragen: () => anmStart(true),
  standortWechseln: () => {
    const s = aktiveSitzung(), l = (s && s.standorte) || [];
    modal('<h3>Standort wechseln</h3><div style="display:grid;gap:8px">' +
      l.map(x => '<button class="btn' + (x.id === GERAET.standort ? " primary" : "") + '" data-a="standortHin" data-x="' + x.id + '">' + esc(x.name) + ' <span class="sub" style="color:inherit;opacity:.75">· ' + esc(rollenText(x)) + '</span></button>').join("") +
      '</div><button class="btn voll" style="margin-top:12px" data-a="modalZu">Abbrechen</button>');
  },
  standortHin: x => { const s = aktiveSitzung(), z = ((s && s.standorte) || []).find(y => y.id === Number(x)); if(z) standortSetzen(z.id, z.name); },
  pinAendern: () => {
    const s = aktiveSitzung() || {};
    modal('<h3>Passwort ändern</h3>' + '<div class="feld"><span class="lbl">Bisheriges Passwort (bzw. PIN)</span>' + geheimFeld("pinAlt", "current-password") + '</div>' +
    geheimFelder("pinNeu1", "pinNeu2") +
    '<p class="sub">' + geheimRegel(s.pin_laenge || 4) + ' Andere Geräte werden dabei abgemeldet.</p>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="pinAendernOk">Speichern</button></div>');
  },
  pinAendernOk: async () => {
    const neu = wert("pinNeu1");
    if(!neu){ toast("Bitte ein neues Passwort eingeben.", true); return; }
    if(neu !== wert("pinNeu2")){ toast("Die beiden neuen Eingaben sind nicht gleich.", true); return; }
    try{
      await rpc("pin_aendern", { p_alt:wert("pinAlt"), p_neu:neu }); modalZu();
      toast("Passwort gespeichert");
    }
    catch(e){ toast(e.message, true); }
  },
  geraetEinstellen: () => geraetDialog(),
  geraetModus: () => {
    const el = document.querySelector('input[name="gm"]:checked'); const m = el ? el.value : "handy";
    if(m !== GERAET.modus){
      GERAET.modus = m; merkeGeraet();
      if(m === "handy" && sitzungen().length > 1){
        const behalten = aktiveSitzung();
        sitzungen().filter(s => s !== behalten).forEach(s => austragen(s.konto_id));
      }
      toast(m === "werkstatt" ? "Werkstatt-Laptop: mehrere Personen, Abmeldung um 23 Uhr (gilt ab der nächsten Anmeldung)" : "Persönliches Gerät");
    }
    modalZu(); render();
  },
  werWahl: x => {
    const id = Number(x);
    if(id !== aktivKonto){ aktivKonto = id; merkeSitzungen(); bearbeiter = (aktiveSitzung() || {}).name || ""; $("wer").textContent = werText(); }
    werWahlSchliessen(true);
  },
  werWahlAbbrechen: () => werWahlSchliessen(false),
  codeKopieren: x => {
    const fertig = () => toast("Link kopiert");
    if(navigator.clipboard) navigator.clipboard.writeText(x).then(fertig, () => prompt("Link kopieren:", x));
    else prompt("Link kopieren:", x);
  },
  codeTeilen: x => { navigator.share({ title:"Einladung Werkstatt", text:"Deine Einladung für die Werkstatt-App:", url:x }).catch(() => {}); },
  kontNeu: () => {
    modal('<h3>Neues Konto</h3>' + feld("Name", "knName", "", "text", ' placeholder="bei Sportlern: leer = Name des Sportlers"') +
      rollenAuswahl("kn", ["trainer"], "") +
      '<div class="row wrapr" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
      '<button class="btn" data-a="kontNeuLink">Per Link einladen</button><button class="btn primary" data-a="kontNeuOk">Einladung erzeugen</button></div>' +
      '<p class="sub" style="margin:8px 0 0">Per Link richtet die Person den Zugang selbst ein (nicht für Sportler).</p>');
  },
  /* Team-Einladung per Link (ab 22.16.0) */
  kontNeuLink: async () => {
    const l = rollenGewaehlt("kn").filter(r => r !== "sportler");
    if(l.length !== 1){ toast("Für den Link genau eine Rolle wählen (nicht Sportler).", true); return; }
    const r = await kontoRpc("team_link", { p_rolle:l[0] }, () => {});
    if(!r) return;
    linkZeigen("Einladung als " + esc(ROLLEN_TEXT[r.rolle] || r.rolle), linkUrl(r.token),
      'Gilt bis ' + de(r.gueltig_bis) + ' und nur einmal. Die Person öffnet den Link, gibt Namen und E-Mail ein und bestätigt mit dem Code aus der E-Mail.');
  },
  kontNeuOk: () => {
    const l = rollenGewaehlt("kn"), sp = wert("knSportler");
    if(!l.length){ toast("Bitte mindestens eine Rolle wählen.", true); return; }
    if(l.indexOf("sportler") >= 0 && !sp){ toast("Bitte den Sportler wählen.", true); return; }
    if(l.indexOf("sportler") < 0 && !wert("knName")){ toast("Name fehlt.", true); return; }
    kontoRpc("konto_anlegen", { p_name:wert("knName") || null, p_rolle:l[0], p_sportler:sp ? Number(sp) : null, p_rollen:l }, x => { codeZeigen(x); render(); });
  },
  kontBearbeiten: x => {
    const k = (Array.isArray(kontenCache) ? kontenCache : []).find(y => y.id === Number(x)); if(!k) return;
    const l = k.rollen || [k.rolle];
    const rolleFest = l.indexOf("manager") >= 0 && !darf("admin");
    const spName = k.sportler_id ? (((DB.sportler||[]).find(s => s.id === k.sportler_id) || {}).name || "verknüpft") : "";
    modal('<h3>' + esc(k.name) + '</h3><p class="sub" style="margin-top:-6px">' + esc(rollenText(k)) + ' · ' + kontoStatus(k) + '</p>' +
      feld("Name", "kbName", k.name) +
      ("email" in k ? feld("E-Mail (optional)", "kbMail", k.email || "", "email", ' autocomplete="off" inputmode="email"') +
        '<p class="sub" style="margin-top:-6px">' + (k.email && k.email_bestaetigt ? 'Bestätigt. ' : k.email ? 'Noch nicht bestätigt. ' : '') +
        'Damit kann sich die Person mit einem Code per Mail anmelden; bestätigt ist die Adresse nach der ersten Anmeldung so.</p>' : '') +
      (rolleFest ? '<p class="sub">Die Rollen eines Werkstatt-Managers ändert nur der Gesamt-Admin.</p>' : rollenAuswahl("kb", l, spName)) +
      '<div class="row" style="gap:8px;margin-bottom:12px;flex-wrap:wrap"><button class="btn" data-a="kontCode" data-x="' + k.id + '">' + (k.pin_gesetzt ? "Passwort zurücksetzen (neuer Code)" : "Neuer Code") + '</button>' +
      '<button class="btn" data-a="kontAktiv" data-x="' + k.id + '">' + (k.aktiv ? "Deaktivieren" : "Aktivieren") + '</button></div>' +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="kontSpeichern" data-x="' + k.id + '">Speichern</button></div>');
  },
  kontSpeichern: async x => {
    const k = kontenCache.find(y => y.id === Number(x)), n = wert("kbName");
    const alt = k.rollen || [k.rolle], fest = !document.querySelector('[data-rolle="kb"]');
    const neu = fest ? alt : rollenGewaehlt("kb"), sp = wert("kbSportler");
    const gleich = neu.length === alt.length && neu.every(r => alt.indexOf(r) >= 0);
    if(!n){ toast("Name fehlt.", true); return; }
    if(!neu.length){ toast("Bitte mindestens eine Rolle wählen.", true); return; }
    if(neu.indexOf("sportler") >= 0 && !k.sportler_id && !sp){ toast("Bitte den Sportler wählen.", true); return; }
    // Mit Manager/Geschäftsstelle braucht das Konto 6 Ziffern: die alte PIN gilt dann nicht mehr,
    // die Datenbank gibt einen neuen Einladungscode zurück.
    if(!gleich && k.pin_gesetzt && pinLaengeFuer(neu) > pinLaengeFuer(alt) &&
       !confirm(k.name + " braucht als " + rollenText({ rollen:neu }) + " ein Passwort mit mindestens 8 Zeichen. Das bisherige Passwort (bzw. die PIN) gilt danach nicht mehr, alle Geräte werden abgemeldet und du bekommst einen neuen Einladungscode. Weiter?")) return;
    if(n !== k.name){
      const ok = await kontoRpc("konto_aendern", { p_konto:k.id, p_name:n, p_rolle:null, p_aktiv:null }, () => {});
      if(ok === undefined) return;   // Fehler wurde schon gemeldet
    }
    const mail = $("kbMail") ? wert("kbMail").toLowerCase() : null;
    if(mail !== null && mail !== (k.email || "")){
      if(mail && !mailGueltig(mail)){ toast("Bitte eine gültige E-Mail-Adresse eingeben.", true); return; }
      const ok = await kontoRpc("konto_email_setzen", { p_konto:k.id, p_email:mail || null }, () => {});
      if(ok === undefined) return;
    }
    if(gleich){ modalZu(); toast("Gespeichert"); render(); return; }
    kontoRpc("konto_rollen", { p_konto:k.id, p_rollen:neu, p_sportler:sp ? Number(sp) : null }, res => {
      if(res && res.code){ codeZeigen(res); render(); }
      else { modalZu(); toast("Gespeichert"); render(); }
    });
  },
  kontCode: x => {
    const k = kontenCache.find(y => y.id === Number(x));
    if(k.pin_gesetzt && !confirm("Passwort von " + k.name + " zurücksetzen? Das alte Passwort (bzw. die PIN) gilt sofort nicht mehr, alle Geräte werden abgemeldet.")) return;
    kontoRpc("konto_neuer_code", { p_konto:k.id }, r => { codeZeigen(r); render(); });
  },
  kontAktiv: x => {
    const k = kontenCache.find(y => y.id === Number(x));
    if(k.aktiv && !confirm(k.name + " deaktivieren? Die Person wird überall abgemeldet und kann sich nicht mehr anmelden.")) return;
    kontoRpc("konto_aendern", { p_konto:k.id, p_name:null, p_rolle:null, p_aktiv:!k.aktiv }, () => { modalZu(); render(); });
  },
  sportlerZugang: x => {
    const s = (DB.sportler||[]).find(y => y.id === Number(x));
    const k = Array.isArray(kontenCache) ? kontenCache.find(y => y.sportler_id === Number(x)) : null;
    const frage = k && k.aktiv && k.pin_gesetzt
      ? (s ? s.name : "Der Sportler") + " hat schon einen Zugang. Neuen Code erzeugen? Das alte Passwort gilt danach nicht mehr (nur nötig, wenn es vergessen wurde)."
      : "Einladung für " + (s ? s.name : "den Sportler") + " erzeugen?";
    if(!confirm(frage)) return;
    kontoRpc("sportler_zugang", { p_sportler:Number(x) }, r => { kontenCache = undefined; codeZeigen(r); render(); });
  },
  standortNeu: () => modal('<h3>Neuer Standort</h3>' + feld("Name", "snName", "", "text", ' placeholder="z. B. Greifswald"') +
    feld("Kürzel (2–3 Buchstaben, steht vor jedem Code)", "snKz", "", "text", ' maxlength="3" autocapitalize="characters" placeholder="z. B. HGW"') +
    feld("Name des Werkstatt-Managers (optional)", "snManager", "") +
    '<p class="sub">Das Kürzel steht auf allen Etiketten und lässt sich später nicht mehr ändern.</p>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="standortNeuOk">Anlegen</button></div>'),
  standortNeuOk: async () => {
    const n = wert("snName"), kz = wert("snKz").toUpperCase(), m = wert("snManager");
    if(!n){ toast("Name fehlt.", true); return; }
    if(!/^[A-Z]{2,3}$/.test(kz)){ toast("Kürzel: 2 bis 3 Buchstaben A–Z.", true); return; }
    const id = await kontoRpc("standort_anlegen", { p_name:n, p_kuerzel:kz }, () => {});
    if(!id) return;
    standorteCache = undefined;
    if(m) await kontoRpc("standort_manager_einladen", { p_standort:id, p_name:m }, r => { codeZeigen(r); });
    else { modalZu(); toast("Standort „" + n + "“ angelegt"); }
    render();
  },
  stManagerNeu: x => {
    const st = (standorteCache || []).find(y => y.id === Number(x)); if(!st) return;
    modal('<h3>Werkstatt-Manager für ' + esc(st.name) + '</h3>' + feld("Name", "smName", "") +
      '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="stManagerNeuOk" data-x="' + st.id + '">Einladung erzeugen</button></div>');
  },
  stManagerNeuOk: x => {
    const n = wert("smName"); if(!n){ toast("Name fehlt.", true); return; }
    kontoRpc("standort_manager_einladen", { p_standort:Number(x), p_name:n }, r => { standorteCache = undefined; codeZeigen(r); render(); });
  },
  stManagerCode: x => {
    const k = stManager(Number(x)); if(!k) return;
    if(k.pin_gesetzt && !confirm("Passwort von " + k.name + " zurücksetzen? Das alte Passwort (bzw. die PIN) gilt sofort nicht mehr, alle Geräte werden abgemeldet.")) return;
    kontoRpc("manager_neuer_code", { p_konto:k.id }, r => { standorteCache = undefined; codeZeigen(r); render(); });
  },
  stManagerAktiv: x => {
    const k = stManager(Number(x)); if(!k) return;
    if(k.aktiv && !confirm(k.name + " deaktivieren? Er wird überall abgemeldet und kann sich nicht mehr anmelden.")) return;
    kontoRpc("manager_aktiv", { p_konto:k.id, p_aktiv:!k.aktiv }, () => { standorteCache = undefined; modalZu(); render(); });
  },
  briefkopfSpeichern: () => {
    const d = {};
    BRIEFKOPF_FELDER.forEach(([k, , t]) => { const v = wert("bk_" + k); d[k] = t === "number" ? (v === "" ? 14 : Number(v)) : (v || null); });
    if(darf("manager") && $("bk_name")){ const n = wert("bk_name"); if(!n){ toast("Name fehlt.", true); return; } d.name = n; }
    aktion(() => aendern("standort", "id=eq." + GERAET.standort, d), "Briefkopf gespeichert").then(() => {
      if(d.name){ GERAET.standortName = d.name; merkeGeraet(); }
    });
  },
  logoWeg: x => { if(!confirm("Logo entfernen?")) return; delete logoCache[GERAET.standort]; aktion(() => aendern("standort", "id=eq." + GERAET.standort, { [x]:null }), "Logo entfernt"); },
  spProblem: x => spProblemForm(x),
  spTicket: x => spTicketForm(Number(x)),
  spZurueck: x => {
    const t = (DB.tickets||[]).find(y => y.id === Number(x)); if(!t) return;
    if(!confirm(tnr(t.id) + " zurückziehen? Die Werkstatt bekommt es dann nicht mehr.")) return;
    aktion(() => rpc("ticket_zurueckziehen", { p_ticket:t.id }), tnr(t.id) + " zurückgezogen");
  },
  spFotosOk: x => {
    const tid = Number(x), el = $("spFotos"), dateien = el ? Array.from(el.files || []) : [];
    if(!dateien.length){ toast("Bitte Fotos auswählen.", true); return; }
    const frei = Math.max(FOTOS_PRO_TICKET - ((DB.fotoAnzahl || {})[tid] || 0), 0);
    if(dateien.length > frei) toast("Höchstens " + FOTOS_PRO_TICKET + " Fotos pro Ticket — es werden nur " + frei + " gesendet.", true);
    const auswahl = dateien.slice(0, frei);
    aktion(async () => { for(const d of auswahl) await fotoHochladen(tid, await fotoAufbereiten(d)); return auswahl.length; },
           n => n + (n === 1 ? " Foto" : " Fotos") + " ergänzt");
  },
  spProblemOk: x => {
    const text = wert("spText"); if(!text){ toast("Bitte kurz beschreiben, was ist.", true); return; }
    const datum = wert("spDatum"), frueh = iso(plusTage(SPORTLER_FRUEHESTENS_TAGE));
    if(!datum){ toast("Bitte angeben, bis wann du es brauchst.", true); return; }
    if(datum < frueh){ toast("Frühestens bis übermorgen (" + de(frueh) + ") — für Dringendes bitte die Werkstatt direkt ansprechen.", true); return; }
    const el = $("spFotos"), alle = el ? Array.from(el.files || []) : [];
    if(alle.length > FOTOS_PRO_TICKET) toast("Höchstens " + FOTOS_PRO_TICKET + " Fotos pro Ticket — es werden die ersten " + FOTOS_PRO_TICKET + " gesendet.", true);
    const dateien = alle.slice(0, FOTOS_PRO_TICKET);
    const nr = String(x).indexOf("stueck:") === 0 ? String(x).slice(7) : null;
    const op = { p_rad:nr ? null : x, p_stueck:nr, p_problem:text, p_fahrbereit:wert("spFahr") !== "nein", p_soll_fertig:datum,
                 p_naechstmoeglich:false, p_anlass:null, p_arbeitsort:"Werkstatt", p_positionen:[], p_client_id:neueId() };
    aktion(async () => {
      const id = await rpc("ticket_anlegen", op);
      for(const d of dateien) await fotoHochladen(id, await fotoAufbereiten(d));
      return id;
    }, "Danke — die Werkstatt ist informiert");
  }
});
Object.assign(C, {
  logoDatei: (v, x, el) => {
    const d = (el.files || [])[0]; el.value = "";
    if(!d) return;
    aktion(async () => {
      const img = await bildLaden(d);
      const k = Math.min(1, 900 / img.width, 300 / img.height), c = document.createElement("canvas");
      c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
      const g = c.getContext("2d"); g.fillStyle = "#fff"; g.fillRect(0, 0, c.width, c.height); g.drawImage(img, 0, 0, c.width, c.height);
      const url = c.toDataURL("image/jpeg", 0.85);
      delete logoCache[GERAET.standort];
      return aendern("standort", "id=eq." + GERAET.standort, { [x]:url });
    }, "Logo gespeichert");
  }
});
