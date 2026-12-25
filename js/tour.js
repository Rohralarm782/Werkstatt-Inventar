/* ===============================================================
   Einrichtungstour und Mini-Tour (ab 22.18.0), Umstiegs-Tour (ab 22.28.0)

   Einrichtungstour für Werkstatt-Manager einer neuen Werkstatt: sechs
   Schritte (Lagerorte prüfen, erstes Rad, erstes Einzelstück z. B. ein
   Laufrad, Material, Team, erstes Ticket). Startet nach „Neue Werkstatt
   anmelden“ (Willkommen-Fenster) oder unter Mehr › Erste Schritte.
   Fortschritt als Karte oben in den Tickets, Schritt für Schritt mit
   Hervorhebung und Sprechblase. Ein Schritt gilt erst als erledigt, wenn
   es das Angelegte wirklich gibt (Lagerorte und Team bestätigt man selbst).

   Mini-Tour: drei kurze Hinweise beim ersten Anmelden eines neuen Kontos
   (Sportler bzw. Trainer/Mechaniker oder Manager einer bestehenden
   Werkstatt). Neu = das Konto hat „Was ist neu?“ noch nie gesehen.

   Umstiegs-Tour: Wer die App schon vor dem großen Update benutzt hat (Stand
   „Was ist neu?“ älter als 22.0.0), bekommt einmal ein paar Hinweise, was sich
   für die eigene Rolle geändert hat, statt des Fensters „Was ist neu?“.
   Später wieder über „Was ist neu?“ › „Kurze Tour“. Gemerkt wird sie über
   denselben Stand wie „Was ist neu?“ (js/neuigkeiten.js).

   Stand der Einrichtungstour nur im Browser (localStorage „wTour“).
   ===============================================================*/
const TOUR_SCHRITTE = [
  { id:"lagerorte", titel:"Lagerorte prüfen", ziel:'[data-a="ortBearbeiten"][data-x=""]', selbst:true,
    text:"Hier stehen eure Räume (z. B. Werkstatt, Lager) und Koffer. Passt die Liste, tippt „Passt so“. Neue Orte legt ihr mit „Neuer Lagerort“ an.",
    gehe:() => { view.tab = "mehr"; view.mehr = "lagerorte"; } },
  { id:"rad", titel:"Erstes Rad anlegen", ziel:'[data-a="radNeu"]',
    text:"Legt euer erstes Rad an: Typ, Bezeichnung, Fahrer. Die Nummer schlägt die App vor, das QR-Etikett druckt ihr später.",
    gehe:() => { view.tab = "raeder"; view.rt = "raeder"; view.rad = null; view.suche = ""; },
    fertig:() => (DB.raeder || []).some(r => !(r.leihe && r.leihe.richtung === "geliehen")) },
  { id:"stueck", titel:"Ausrüstung anlegen (z. B. Laufrad)", ziel:'[data-a="stueckNeu"]',
    text:"Zur Ausrüstung gehören Teile mit eigener Nummer, z. B. ein Laufrad oder ein Rahmen. Legt ein Teil an. Danach könnt ihr es an ein Rad bauen, einem Sportler geben oder verleihen.",
    gehe:() => { view.tab = "raeder"; view.rt = "teile"; view.rad = null; view.suche = ""; },
    fertig:() => (DB.stueck || []).length > 0 },
  { id:"material", titel:"Werkstattbedarf anlegen", ziel:'[data-a="artikelNeu"]',
    text:"Legt einen Artikel an, z. B. Schläuche oder Kettenöl. Den Bestand bucht ihr danach unter Bedarf am Artikel mit „Zugang“.",
    gehe:() => { view.tab = "mehr"; view.mehr = "artikel"; },
    fertig:() => (DB.artikel || []).length > 0 },
  { id:"team", titel:"Team einladen", ziel:'[data-a="kontNeu"]', selbst:true,
    text:"Ladet Mechaniker und Trainer ein: „Neues Konto“ und dort am einfachsten „Per Link einladen“. Sportler kommen über den Gruppen-Link unter Mehr › Sportler.",
    gehe:() => { view.tab = "mehr"; view.mehr = "konten"; } },
  { id:"ticket", titel:"Erstes Ticket anlegen", ziel:"#app .card",
    text:"Wählt ein Rad oder Teil, beschreibt das Problem und speichert. So sieht später jede Reparatur aus.",
    gehe:() => { if(!neu) neuStart(); view.tab = "neu"; view.ticket = null; },
    fertig:() => (DB.tickets || []).length > 0 }
];
const TOUR_MINI = {
  sportler:[
    { ziel:'#app [data-a="spProblem"]', titel:"Problem melden", text:"Ist etwas an deinem Rad oder deiner Ausrüstung, tippst du hier. Die Werkstatt bekommt ein Ticket." },
    { ziel:"#app .card .chip", titel:"Stand auf einen Blick", text:"Hier siehst du, ob alles in Ordnung ist oder ein Ticket offen ist. Ist es erledigt, steht es unten unter „Meine Tickets“." },
    { ziel:"#wer", titel:"Dein Konto", text:"Über deinen Namen oben: Benachrichtigungen, Passwort und Abmelden." }
  ],
  werkstatt:[
    { ziel:'#app [data-a="tab"][data-x="neu"]', titel:"Neues Ticket", text:"Hier legst du eine Reparatur an: Rad oder Teil wählen, Problem beschreiben, fertig.",
      gehe:() => { view.tab = "tickets"; view.ticket = null; view.filter = "offen"; } },
    { ziel:'#app [data-a="filter"][data-x="ich"]', titel:"Deine Tickets", text:"„Ich“ zeigt, was du übernommen hast und was dir angeboten wurde. Angebote nimmst du an oder lehnst sie ab." },
    { ziel:"#scanBtn", titel:"Scannen", text:"QR-Code an Rad, Teil oder Regal scannen öffnet es direkt. Auch zum Buchen von Werkstattbedarf." }
  ]
};

/* Umstiegs-Tour (ab 22.28.0): nur, was sich gegenüber 21.x im Alltag ändert.
   Auswahl Hauke 24.12.2026. Sportler und Geschäftsstelle haben keine Schritte und
   bekommen kein Fenster. fuer wie in js/neuigkeiten.js; da = nur zeigen, wenn es das hier gibt; ziel = Selektor oder Funktion. */
const UMSTIEG_AB = "22.0.0";   // wer davor zuletzt da war, bekommt die Tour
const UMSTIEG_SCHRITTE = [
  { fuer:"werkstatt", titel:"Tickets an den Zuständigen", ziel:'#app [data-a="filter"][data-x="ich"]',
    text:"Lege bei Sportler oder Rad fest, wer zuständig ist. Neue Tickets kannst du ihm geben, er nimmt sie unter „Ich“ an.",
    gehe:() => { view.tab = "tickets"; view.ticket = null; view.filter = "offen"; view.suche = ""; } },
  { fuer:"werkstatt", titel:"Defekt-Anhänger und NFC", da:() => anhDa(), ziel:'#app [data-a="geheMehr"][data-x="etiketten"]',
    text:"Defekt-Anhänger scannen öffnet das Ticket. Neben QR- und Barcodes wird auch NFC voll unterstützt.",
    gehe:() => { view.tab = "mehr"; view.mehr = null; } },
  { fuer:"werkstatt", titel:"Nummern je Größe", ziel:'#app [data-a="rt"][data-x="teile"]',
    text:"Kettenblätter und Ritzel zählen jetzt je Größe: KB-56-01, KB-56-02, dann KB-57-01.",
    gehe:() => { view.tab = "raeder"; view.rt = "teile"; view.rad = null; view.sitz = null; view.masse = false; view.radWahl = null; view.suche = ""; } },
  { fuer:"manager", titel:"Einladen und verbinden per Link", ziel:() => umstiegBereich(["sportler", "konten", "partner"]),
    text:"Sportler und Team lädst du per Link ein. Andere Werkstätten werden über euren Gruppen-Link Partner.",
    gehe:() => { view.tab = "mehr"; view.mehr = null; } }
];

let tourAktiv = null;   // { art:"setup", i } | { art:"mini", liste, i, umstieg }

function tourAlle(){ try{ return JSON.parse(localStorage.getItem("wTour") || "{}") || {}; }catch(e){ return {}; } }
function tourStand(){ return tourAlle()[String(GERAET.standort)] || null; }
function tourSpeichern(st){
  const a = tourAlle();
  if(st) a[String(GERAET.standort)] = st; else delete a[String(GERAET.standort)];
  try{ localStorage.setItem("wTour", JSON.stringify(a)); }catch(e){}
}
/** Ist der Schritt erledigt? (angelegt oder selbst bestätigt; Erledigtes bleibt erledigt) */
function tourErledigt(s, st){
  st = st || tourStand() || {};
  return !!((st.ok || {})[s.id] || (s.fertig && DB && s.fertig()));
}
function tourAnzahl(st){ return TOUR_SCHRITTE.filter(s => tourErledigt(s, st)).length; }
/** Erledigtes festhalten (z. B. ein Ticket, das inzwischen geschlossen ist, zählt weiter) */
function tourAbgleich(){
  const st = tourStand(); if(!st || !DB) return st;
  let neuOk = false;
  st.ok = st.ok || {};
  TOUR_SCHRITTE.forEach(s => { if(!st.ok[s.id] && s.fertig && s.fertig()){ st.ok[s.id] = true; neuOk = true; } });
  if(neuOk) tourSpeichern(st);
  return st;
}

/** Kachel „Erste Schritte“ unter Mehr (ab 1.0.5): nur, solange die Einrichtung läuft oder
    noch Rad, Ausrüstung oder Bedarf fehlt. Eingerichtete Werkstätten sehen sie nicht mehr. */
function tourSichtbar(){
  const st = tourStand();
  if(st && !st.aus && tourAnzahl(st) < TOUR_SCHRITTE.length) return true;
  return TOUR_SCHRITTE.some(s => ["rad", "stueck", "material"].indexOf(s.id) >= 0 && !tourErledigt(s, st));
}

/* ---------- Karte oben in den Tickets ---------- */
function tourKarte(){
  if(!darf("manager") || offline) return "";
  const st = tourAbgleich();
  if(!st || st.aus) return "";
  const n = tourAnzahl(st), alle = TOUR_SCHRITTE.length;
  if(n >= alle) return "";
  const naechst = TOUR_SCHRITTE.find(s => !tourErledigt(s, st));
  return '<div class="card tour-karte"><div class="row" style="gap:8px;align-items:flex-start"><div style="flex:1"><span class="lbl">Einrichtung · ' + n + ' von ' + alle + '</span>' +
         '<div class="tour-balken"><span style="width:' + Math.round(n / alle * 100) + '%"></span></div>' +
         '<p style="margin:8px 0 0"><strong>Als Nächstes:</strong> ' + esc(naechst.titel) + '</p></div>' +
         '<button class="btn small link" data-a="tourAus" aria-label="Einrichtung ausblenden">✕</button></div>' +
         '<div class="row" style="gap:8px;margin-top:10px"><button class="btn small primary" data-a="tourSchritt" data-x="' + TOUR_SCHRITTE.indexOf(naechst) + '">Zeigen</button>' +
         '<button class="btn small" data-a="geheMehr" data-x="erstes">Alle Schritte</button></div></div>';
}

/* ---------- Mehr › Erste Schritte ---------- */
function erstesView(){
  const st = tourAbgleich() || {};
  let h = '<div class="card liste">';
  TOUR_SCHRITTE.forEach((s, i) => {
    const ok = tourErledigt(s, st);
    h += '<div class="eintrag"><div class="txt"><strong>' + (ok ? '✓ ' : (i + 1) + '. ') + esc(s.titel) + '</strong><br><span class="sub">' + esc(s.text) + '</span></div>' +
         '<div class="knoepfe"><button class="btn small' + (ok ? '' : ' primary') + '" data-a="tourSchritt" data-x="' + i + '">' + (ok ? 'ansehen' : 'zeigen') + '</button></div></div>';
  });
  h += '</div>';
  h += st.aus || !tourStand() ? '<button class="btn umbruch" data-a="tourEin">Fortschritt in den Tickets zeigen</button>'
                              : '<button class="btn umbruch" data-a="tourAus">Fortschritt in den Tickets ausblenden</button>';
  return h;
}

/* ---------- Hervorhebung mit Sprechblase ---------- */
function tourWeg(){ const o = document.getElementById("tourEbene"); if(o) o.remove(); }
function tourEbene(){
  let o = document.getElementById("tourEbene");
  if(!o){ o = document.createElement("div"); o.id = "tourEbene"; document.body.appendChild(o); }
  return o;
}
function tourSchrittDaten(){
  const t = tourAktiv; if(!t) return null;
  return t.art === "setup" ? TOUR_SCHRITTE[t.i] : t.liste[t.i];
}
/** Element, das der Schritt hervorhebt (Selektor oder Funktion) */
function tourZiel(s){ return (typeof s.ziel === "function" ? s.ziel() : document.querySelector(s.ziel)) || null; }
/** Nach jedem render(): Hervorhebung neu setzen bzw. Schritt als erledigt erkennen */
function tourMalen(){
  if(!tourAktiv || !DB){ tourWeg(); return; }
  const s = tourSchrittDaten(); if(!s){ tourAktiv = null; tourWeg(); return; }
  if(tourAktiv.art === "setup" && !tourAktiv.warFertig && s.fertig && s.fertig()){
    const st = tourStand() || {}; st.ok = st.ok || {}; st.ok[s.id] = true; tourSpeichern(st);
    tourAktiv = null; tourWeg();
    const n = tourAnzahl(st);
    if(n >= TOUR_SCHRITTE.length) setTimeout(tourFertigFenster, 400);
    else toast("✓ " + s.titel + " · " + n + " von " + TOUR_SCHRITTE.length);
    return;
  }
  if(String(($("modal") || {}).innerHTML || "").trim()){ tourWeg(); return; }   // Fenster offen: nicht stören
  const el = tourZiel(s);
  const o = tourEbene();
  const nr = tourAktiv.art === "setup" ? "Schritt " + (tourAktiv.i + 1) + " von " + TOUR_SCHRITTE.length
                                       : (tourAktiv.i + 1) + " von " + tourAktiv.liste.length;
  const letzter = tourAktiv.art === "mini" && tourAktiv.i === tourAktiv.liste.length - 1;
  const knoepfe = tourAktiv.art === "setup"
    ? (tourAktiv.warFertig ? '<span class="chip ok">erledigt</span><span class="sp"></span><button class="btn small" data-a="tourSpaeter">Schließen</button>'
       : (s.selbst ? '<button class="btn small primary" data-a="tourPasst">Passt so</button>' : '') + '<button class="btn small" data-a="tourSpaeter">Später</button>')
    : (letzter ? '' : '<button class="btn small" data-a="tourSpaeter">Überspringen</button>') + '<span class="sp"></span><button class="btn small primary" data-a="tourMiniWeiter">' + (letzter ? "Fertig" : "Weiter") + '</button>';
  let h = '';
  const r = el ? el.getBoundingClientRect() : null;
  if(r && r.width){
    h += '<div class="tour-spot" style="top:' + (r.top + window.scrollY - 6) + 'px;left:' + (r.left - 6) + 'px;width:' + (r.width + 12) + 'px;height:' + (r.height + 12) + 'px"></div>';
  }
  const unten = !r || r.top < window.innerHeight * 0.55;
  const y = r ? (unten ? r.bottom + window.scrollY + 14 : r.top + window.scrollY - 14) : window.scrollY + 90;
  h += '<div class="tour-blase' + (unten ? '' : ' oben') + '" role="dialog" aria-label="' + esc(s.titel) + '" style="top:' + y + 'px">' +
       '<span class="lbl">' + nr + '</span><strong>' + esc(s.titel) + '</strong><p>' + esc(s.text) + '</p>' +
       '<div class="row" style="gap:8px">' + knoepfe + '</div>' +
       (tourAktiv.art === "setup" ? '<button class="btn small link tour-ende" data-a="tourStopp">Tour beenden</button>' : '') + '</div>';
  o.innerHTML = h;
}
function tourZeigen(){
  const s = tourSchrittDaten(); if(!s) return;
  modalZu();
  if(s.gehe) s.gehe();
  render();
  const el = tourZiel(s);
  if(el && el.scrollIntoView){ try{ el.scrollIntoView({ block:"center" }); }catch(e){ el.scrollIntoView(); } }
  tourMalen();
}
function tourFertigFenster(){
  modal('<h3>Eure Werkstatt ist startklar</h3><p>Alle sechs Schritte sind erledigt. Was sich jetzt lohnt:</p><ul class="text">' +
        '<li><strong>QR-Etiketten</strong> für Räder, Teile und Regale drucken (Mehr › Etiketten).</li>' +
        '<li><strong>Sportler</strong> über den Gruppen-Link einladen (Mehr › Sportler). Sie melden Probleme dann selbst.</li>' +
        '<li><strong>Benachrichtigungen</strong> einschalten (Mehr › Benachrichtigungen).</li>' +
        '<li>Mit anderen Werkstätten als <strong>Partner</strong> verbinden und Räder leihen.</li></ul>' +
        '<button class="btn primary voll" data-a="modalZu">Alles klar</button>');
}

/* ---------- Start ---------- */
/** Willkommen nach „Neue Werkstatt anmelden“ (js/konto.js) */
function tourWillkommen(org){
  tourAktiv = null; tourWeg();
  tourSpeichern({ ok:{}, aus:false, start:new Date().toISOString() });
  modal('<h3>Willkommen, ' + esc(org) + '!</h3><p>Eure Werkstatt ist angelegt und du bist Werkstatt-Manager. In sechs kurzen Schritten ist sie startklar:</p>' +
        '<ol class="text">' + TOUR_SCHRITTE.map(s => '<li>' + esc(s.titel) + '</li>').join("") + '</ol>' +
        '<p class="sub">Den Fortschritt seht ihr oben in den Tickets, alle Schritte unter Mehr › Erste Schritte. Probebetrieb: 30 Tage voller Zugriff, in der Zeit gibt der Betreiber die Werkstatt frei.</p>' +
        '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Später</button><span class="sp"></span><button class="btn primary" data-a="tourSchritt" data-x="0">Los geht’s</button></div>');
}
/** Neues Konto (noch nie „Was ist neu?“ gesehen, js/neuigkeiten.js): passende Tour. true = gestartet */
function tourNeuesKonto(){
  if(!DB || offline) return false;
  if(String(($("modal") || {}).innerHTML || "").trim()) return false;
  const leer = !(DB.raeder || []).length && !(DB.stueck || []).length && !(DB.artikel || []).length;
  if(darf("manager") && leer){
    if(!tourStand()) tourSpeichern({ ok:{}, aus:false, start:new Date().toISOString() });
    return false;   // Karte in den Tickets genügt
  }
  const liste = rolle() === "sportler" ? TOUR_MINI.sportler : darf("arbeiten") ? TOUR_MINI.werkstatt : null;
  if(!liste) return false;
  const da = liste.filter(s => !s.gehe ? document.querySelector(s.ziel) : true);
  if(!da.length) return false;
  tourAktiv = { art:"mini", liste:da, i:0 };
  setTimeout(tourZeigen, 300);
  return true;
}

/* ---------- Umstiegs-Tour (ab 22.28.0) ---------- */
/** Mehrere Zeilen unter „Mehr“ gemeinsam hervorheben (stehen dort beieinander) */
function umstiegBereich(namen){
  const l = namen.map(n => document.querySelector('#app [data-a="geheMehr"][data-x="' + n + '"]')).filter(Boolean);
  if(!l.length) return null;
  return {
    scrollIntoView: o => l[Math.floor(l.length / 2)].scrollIntoView(o),
    getBoundingClientRect: () => {
      const r = l.map(x => x.getBoundingClientRect());
      const top = Math.min(...r.map(x => x.top)), bottom = Math.max(...r.map(x => x.bottom)), left = Math.min(...r.map(x => x.left)), right = Math.max(...r.map(x => x.right));
      return { top, bottom, left, right, width:right - left, height:bottom - top };
    }
  };
}
/** Die Schritte für die angemeldete Person */
function umstiegSchritte(){ return UMSTIEG_SCHRITTE.filter(s => neuFuerMich(s) && (!s.da || s.da())); }
let umstiegGefragt = "";   // Konto, dem das Fenster seit dem Laden der Seite schon gezeigt wurde
/** Aus js/neuigkeiten.js: Ist diese Person vom alten Stand umgestiegen? Dann Fenster anbieten.
    true = zuständig („Was ist neu?“ bleibt zu). Weggetippt ohne Wahl: beim nächsten Öffnen der App wieder. */
function umstiegPruefen(k, ab){
  if(!ab || versionVergleich(ab, UMSTIEG_AB) >= 0 || versionVergleich(APP_VERSION, UMSTIEG_AB) < 0) return false;
  if(offline || umstiegGefragt === k || tourAktiv || modalOffen()) return true;
  // Über QR-Code, NFC-Chip oder Benachrichtigung geöffnet: erst die Aufgabe, Tour beim nächsten Mal
  if(/[?&](rad|teil|anh|ziel)=/.test(location.search)){ umstiegGefragt = k; return true; }
  umstiegGefragt = k;
  const n = umstiegSchritte().length;
  if(!n){ umstiegMerken(); return true; }   // für diese Rolle nichts Wichtiges: still als gesehen merken
  modal('<h3>Die Werkstatt-App ist neu</h3><p>' + (n === 1 ? 'Ein kurzer Hinweis zeigt' : n + ' kurze Hinweise zeigen') + ' dir das Wichtigste.</p>' +
        '<div class="row" style="gap:8px"><button class="btn" data-a="umstiegWeg">Überspringen</button><span class="sp"></span><button class="btn primary" data-a="umstiegStart">Zeig’s mir</button></div>');
  return true;
}
/** Als gesehen merken. Beim Gang auf 1.x nur bis 1.0.0, damit spätere Neuerungen noch als „Was ist neu?“ kommen. */
function umstiegMerken(){
  const ab = neuGesehen(neuKonto());
  if(ab && versionVergleich(ab, UMSTIEG_AB) < 0) neuMerken(versionVergleich(APP_VERSION, "1.0.0") >= 0 ? "1.0.0" : APP_VERSION);
}
function umstiegEnde(){ if(rolle() !== "sportler"){ view.tab = "tickets"; view.ticket = null; view.rad = null; view.mehr = null; view.filter = "offen"; } render(); window.scrollTo(0, 0); }

// render() bekommt die Hervorhebung dazu (ohne core.js zu ändern)
const tourRenderAlt = render;
render = function(){ tourRenderAlt(); try{ tourMalen(); }catch(e){} };
window.addEventListener("resize", () => { if(tourAktiv) tourMalen(); });

Object.assign(A, {
  tourSchritt: x => {
    const i = Number(x) || 0;
    if(!tourStand()) tourSpeichern({ ok:{}, aus:false });
    tourAktiv = { art:"setup", i, warFertig:tourErledigt(TOUR_SCHRITTE[i]) };   // Erledigtes nur ansehen
    tourZeigen();
  },
  tourPasst: () => {
    const s = tourSchrittDaten(); if(!s) return;
    const st = tourStand() || {}; st.ok = st.ok || {}; st.ok[s.id] = true; tourSpeichern(st);
    tourAktiv = null; tourWeg();
    const n = tourAnzahl(st);
    if(n >= TOUR_SCHRITTE.length) return tourFertigFenster();
    const naechst = TOUR_SCHRITTE.findIndex(x => !tourErledigt(x, st));
    toast("✓ " + s.titel + " · " + n + " von " + TOUR_SCHRITTE.length);
    if(naechst >= 0){ tourAktiv = { art:"setup", i:naechst, warFertig:false }; tourZeigen(); }
  },
  tourSpaeter: () => { const u = tourAktiv && tourAktiv.umstieg; tourAktiv = null; tourWeg(); if(u) umstiegEnde(); },
  tourStopp: () => { tourAktiv = null; tourWeg(); if(tourSichtbar()) toast("Die Schritte findest du unter Mehr › Erste Schritte"); },
  tourMiniWeiter: () => {
    if(!tourAktiv || tourAktiv.art !== "mini") return;
    tourAktiv.i++;
    if(tourAktiv.i >= tourAktiv.liste.length){ const u = tourAktiv.umstieg; tourAktiv = null; tourWeg(); if(u) umstiegEnde(); return; }
    tourZeigen();
  },
  umstiegStart: () => {
    if(!DB) return;
    if(rolle() !== "sportler" && neuHatInhalt()){ modalZu(); toast("Bitte erst das neue Ticket speichern oder verwerfen.", true); return; }
    umstiegMerken();
    modalZu();
    const liste = umstiegSchritte(); if(!liste.length) return;
    tourAktiv = { art:"mini", liste, i:0, umstieg:true };
    tourZeigen();
  },
  umstiegWeg: () => { umstiegMerken(); modalZu(); toast("Du findest die Tour unten unter „Was ist neu?“"); },
  tourAus: () => { const st = tourStand() || { ok:{} }; st.aus = true; tourSpeichern(st); render(); toast(tourSichtbar() ? "Ausgeblendet — wieder unter Mehr › Erste Schritte" : "Ausgeblendet"); },
  tourEin: () => { const st = tourStand() || { ok:{} }; st.aus = false; tourSpeichern(st); render(); }
});
