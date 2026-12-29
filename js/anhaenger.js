/* js/anhaenger.js — Defekt-Anhänger (ab 22.8.0).
   Teil der App, geladen von index.html (Reihenfolge dort beachten).

   Wiederverwendbare Anhänger mit QR-Code (z. B. im 3D-Druck), die an defektes
   Material gehängt werden. Jeder Standort hat seine eigene Reihe 1, 2, 3 …
   Der QR-Code enthält einen Link …/?anh=SN-07: die normale Handykamera öffnet
   damit die App, der Scanner in der App erkennt ihn ebenso.
   Belegt ist ein Anhänger, solange sein Ticket offen oder in Arbeit ist —
   Abschließen, Stornieren und Verfallen geben ihn wieder frei (Datenbank).

   Inhalt: Nummern und Links · Anzeige im Ticket · Auswahl beim neuen Ticket ·
   Scannen · Mehr → Defekt-Anhänger · Druckdatei (3MF für Bambu Studio mit zwei
   Farben, dazu STL) — alles ohne Bibliothek außer ZXing für den QR-Code. */

/* ---------------------------------------------------------------
   Nummern und Links
----------------------------------------------------------------*/
/** Anhänger in der Datenbank? (Migration 22.8.0) */
function anhDa(){ return !!(DB && Array.isArray(DB.anhaenger)); }
function anhNr(n){ return String(n).padStart(2, "0"); }
function anhName(n){ return "Anhänger " + anhNr(n); }
/** Code auf dem Anhänger: Standort-Kürzel + Nummer, z. B. SN-07 */
function anhCode(n, kz){ return (kz || kuerzel() || "XX") + "-" + anhNr(n); }
/** Adresse der Live-App — auch aus der Testumgebung, damit gedruckte Anhänger dauerhaft passen. */
function anhBasisUrl(){ return location.origin + location.pathname.replace(/index\.html$/, "").replace(/\/test\/$/, "/"); }
function anhLink(n, kz){ return anhBasisUrl() + "?anh=" + anhCode(n, kz); }
/** Aus gescanntem Text oder Link: { kz, nr } oder null */
function anhLesen(text){
  const m = /[?&]anh=([A-Z]{2,3})-([0-9]{1,3})(?:[&#]|$)/.exec(String(text || "").trim());
  return m ? { kz:m[1], nr:Number(m[2]) } : null;
}
function anhaengerListe(alle){ return anhDa() ? DB.anhaenger.filter(a => alle || a.aktiv).sort((a, b) => a.nummer - b.nummer) : []; }
/** Offenes Ticket, an dem der Anhänger hängt (oder null) */
function anhTicket(n){ return (DB.tickets || []).find(t => t.anhaenger === n && (t.status === "offen" || t.status === "angenommen")) || null; }
function anhFrei(){ return anhaengerListe().filter(a => !anhTicket(a.nummer)); }

/* ---------------------------------------------------------------
   Im Ticket (Detail): Anhänger anzeigen, anhängen, wechseln, abnehmen
----------------------------------------------------------------*/
function anhKarte(t, gesperrt){
  if(!anhDa()) return "";
  const kann = darf("arbeiten");
  if(!t.anhaenger && (!kann || !anhaengerListe().length)) return "";
  let h = '<div class="card"><div class="row" style="gap:8px"><span class="lbl" style="margin:0;flex:1">Defekt-Anhänger</span>';
  if(t.anhaenger){
    h += '<span class="chip anh">' + esc(anhName(t.anhaenger)) + '</span></div>';
    if(kann) h += '<div class="row" style="gap:8px;margin-top:8px"><button class="btn small" data-a="anhWahl" data-x="' + t.id + '"' + gesperrt + '>wechseln</button>' +
                  '<button class="btn small" data-a="anhAb" data-x="' + t.id + '"' + gesperrt + '>abnehmen</button></div>';
  } else {
    h += '<button class="btn small" data-a="anhWahl" data-x="' + t.id + '"' + gesperrt + '>+ anhängen</button></div>' +
         hilfe("Defekt-Anhänger", "Ans Teil hängen. Scannen führt dann direkt zu diesem Ticket.");
  }
  return h + '</div>';
}
/** Auswahl: freie Anhänger; ziel = Ticket-Id oder "neu" (neues Ticket) */
function anhWahl(ziel){
  const frei = anhFrei();
  let h = '<h3>Anhänger wählen</h3><p class="sub" style="margin-top:-6px">Freie Anhänger — oder den Anhänger scannen.</p>';
  h += '<button class="btn voll" data-a="scan" data-x="' + (ziel === "neu" ? "neuAnh" : "ticketAnh") + '" style="margin-bottom:10px">Anhänger scannen</button>';
  if(!frei.length) h += '<div class="leer">Kein freier Anhänger.' + (darf("manager") ? ' Unter Mehr → Etiketten &amp; Anhänger neue anlegen.' : '') + '</div>';
  else {
    h += '<div class="anh-wahl">';
    frei.forEach(a => h += '<button class="btn" data-a="anhSetzen" data-x="' + esc(ziel + "|" + a.nummer) + '">' + anhNr(a.nummer) + '</button>');
    h += '</div>';
  }
  modal(h + '<button class="btn voll" data-a="modalZu" style="margin-top:12px">Abbrechen</button>');
}
/** Anhänger am Ticket setzen (n = Nummer oder null zum Abnehmen) */
function anhAmTicket(id, n){
  const t = ticket(id); if(!t) return;
  const belegt = n ? anhTicket(n) : null;
  if(belegt && belegt.id !== t.id){ piep(false); toast(anhName(n) + " hängt schon an " + tnr(belegt.id) + ".", true); return; }
  return aktion(() => rpc("ticket_anhaenger", { p_ticket:t.id, p_nummer:n || null }),
                n ? anhName(n) + " hängt an " + tnr(t.id) : "Anhänger abgenommen — " + anhName(t.anhaenger) + " ist wieder frei");
}
/** Nach Abschließen/Stornieren: daran erinnern, den Anhänger abzunehmen */
function anhAbnehmenText(t){ return t && t.anhaenger ? " · " + anhName(t.anhaenger) + " abnehmen, er ist wieder frei" : ""; }

/* ---------------------------------------------------------------
   Neues Ticket: Feld „Defekt-Anhänger (optional)“
----------------------------------------------------------------*/
function anhNeuFeld(){
  if(!anhDa() || !anhaengerListe().length) return "";
  let h = '<div class="feld"><span class="lbl">Defekt-Anhänger (optional)</span><div class="row" style="gap:8px">';
  if(neu.anhaenger){
    h += '<span class="chip anh" style="font-size:15px;padding:6px 12px">' + esc(anhName(neu.anhaenger)) + '</span><span class="sp"></span>' +
         '<button class="btn small" data-a="anhNeuWahl">ändern</button><button class="btn small" data-a="anhNeuWeg" aria-label="Anhänger entfernen">✕</button>';
  } else {
    h += '<button class="btn small" data-a="scan" data-x="neuAnh"' + (offline ? " disabled" : "") + '>Scannen</button>' +
         '<button class="btn small" data-a="anhNeuWahl" style="flex:1">Anhänger wählen…</button>';
  }
  return h + '</div></div>';
}
/** Nach dem Anlegen den Anhänger ans neue Ticket hängen. Klappt das nicht (inzwischen belegt),
    bleibt das Ticket trotzdem bestehen — nur ein Hinweis. */
async function anhNachAnlegen(id, n, sz){
  if(!n || !id) return;
  try{ await rpc("ticket_anhaenger", { p_ticket:id, p_nummer:n }, sz); }
  catch(e){ if(e instanceof NetzFehler) throw e; toast(anhName(n) + " nicht angehängt: " + e.message, true); }
}

/* ---------------------------------------------------------------
   Scannen
----------------------------------------------------------------*/
/** ziel: "global" | "neuAnh" | "ticketAnh" | sonstiges (dann wie global). Gibt true zurück, wenn es ein Anhänger war. */
function anhScan(ziel, text){
  const a = anhLesen(text);
  if(!a) return false;
  if(!anhDa()){ piep(false); toast("Defekt-Anhänger: Datenbank noch nicht aktualisiert (22.8.0).", true); return true; }
  if(kuerzel() && a.kz !== kuerzel()){
    const st = ((aktiveSitzung() || {}).standorte || []).find(x => x.kuerzel === a.kz);
    piep(false); toast("Der Anhänger gehört zu " + (st ? st.name : "einem anderen Standort (" + a.kz + ")") + ".", true); return true;
  }
  const da = (DB.anhaenger || []).find(x => x.nummer === a.nr);
  if(!da){ piep(false); toast(anhName(a.nr) + " gibt es hier nicht.", true); return true; }
  const t = anhTicket(a.nr);
  if(ziel === "neuAnh" || ziel === "ticketAnh"){
    if(!da.aktiv){ piep(false); toast(anhName(a.nr) + " ist ausgeblendet.", true); return true; }
    if(ziel === "neuAnh"){
      if(t){ piep(false); toast(anhName(a.nr) + " hängt schon an " + tnr(t.id) + ".", true); return true; }
      neu.anhaenger = a.nr; modalZu(); render(); toast(anhName(a.nr) + " gewählt"); return true;
    }
    anhAmTicket(view.ticket, a.nr); return true;
  }
  // Scan-Knopf oben (oder Link): belegt → Ticket öffnen, frei → Auswahl
  if(t){ view.tab = "tickets"; view.ticket = t.id; modalZu(); render(); window.scrollTo(0, 0); toast(anhName(a.nr) + " · " + tnr(t.id)); return true; }
  anhFreiFenster(a.nr, da.aktiv);
  return true;
}
function anhFreiFenster(n, aktiv){
  let h = '<span class="lbl">Erkannt: Defekt-Anhänger</span><h3 style="margin:0">' + esc(anhName(n)) + ' · ' + (aktiv ? 'frei' : 'ausgeblendet') + '</h3>' +
          '<p class="sub" style="margin:2px 0 12px">Hängt an keinem offenen Ticket.</p><div style="display:grid;gap:8px">';
  if(aktiv && darf("arbeiten")){
    h += '<button class="btn rot" data-a="anhNeuTicket" data-x="' + n + '">Neues Ticket mit ' + esc(anhName(n)) + '</button>';
    if((DB.tickets || []).some(t => !t.anhaenger)) h += '<button class="btn" data-a="anhAnTicket" data-x="' + n + '">An offenes Ticket hängen …</button>';
  }
  modal(h + '<button class="btn" data-a="modalZu">Schließen</button></div>');
}
/** Freien Anhänger an ein offenes Ticket ohne Anhänger hängen: Liste */
function anhTicketWahl(n){
  const l = offeneTickets().filter(t => !t.anhaenger);
  let h = '<h3>' + esc(anhName(n)) + ' anhängen an …</h3><div class="wahl-liste" style="margin-bottom:12px">';
  l.forEach(t => h += '<button class="wahl-zeile" data-a="anhSetzen" data-x="' + esc(t.id + "|" + n) + '"><strong>' + esc(wer(t)) + '</strong> ' +
                     esc(ticketObjekt(t)) + ' <span class="sub">· ' + esc(t.problem) + '</span></button>');
  modal(h + '</div><button class="btn voll" data-a="modalZu">Abbrechen</button>');
}
/** Aufruf über den Link auf dem Anhänger (…?anh=SN-07), nach dem Laden */
function anhAusLink(){
  const p = new URLSearchParams(location.search).get("anh");
  if(!p || !DB) return;
  try{ history.replaceState(null, "", location.pathname); }catch(e){}
  if(rolle() === "sportler"){ toast("Defekt-Anhänger: Das Ticket sieht die Werkstatt.", true); return; }
  anhScan("global", "?anh=" + p);
}

/* ---------------------------------------------------------------
   Mehr → Defekt-Anhänger
----------------------------------------------------------------*/
let anhDruckAuswahl = null;   // Set der Nummern für die Druckdatei
/* NFC-Aussparung (ab 22.21.0): auf Wunsch eine runde Tasche im Inneren für einen NFC-Chip
   (z. B. NTAG213-Aufkleber/-Münze). Gemerkt auf dem Gerät: { an, d: Ø mm, h: Dicke mm }. */
function anhNfc(){
  let x = {};
  try{ x = JSON.parse(localStorage.getItem("wAnhNfc") || "{}") || {}; }catch(e){}
  const d = Number(x.d), h = Number(x.h);
  return { an:!!x.an, d:d >= 10 && d <= 35 ? d : 25, h:h > 0 && h <= 1.2 ? h : 0.8 };
}
function anhNfcSpeichern(x){ try{ localStorage.setItem("wAnhNfc", JSON.stringify(x)); }catch(e){} }
/** Tasche in 0,1 mm: Durchmesser mit 0,6 mm Luft; Tiefe auf ganze 0,2-mm-Schichten aufgerundet, Oberkante 2,2 mm */
function anhNfcTasche(){
  const n = anhNfc();
  if(!n.an) return null;
  const tiefe = Math.min(14, Math.ceil((n.h + 0.2) / 0.2 - 1e-9) * 2), oben = ANH.dicke - ANH.einlage - 2;
  return { r:Math.round(n.d * 10 + 6) / 2, z0:oben - tiefe, z1:oben, pause:(oben + 2) / 10 };
}
function anhNfcFeld(){
  const n = anhNfc(), t = anhNfcTasche();
  const zahl = x => String(x).replace(".", ",");
  let h = '<label class="row" style="gap:8px;margin:10px 0 0;cursor:pointer"><input type="checkbox" data-c="anhNfcAn"' + (n.an ? ' checked' : '') +
          ' style="width:20px;height:20px;min-height:0;flex:0 0 auto"> <span>Mit Aussparung für NFC-Chip</span></label>';
  if(n.an){
    h += '<div class="row" style="gap:8px;margin-top:8px"><label class="sub" style="flex:1">Chip Ø (mm)<input type="number" data-c="anhNfcD" min="10" max="35" step="0.5" inputmode="decimal" value="' + n.d + '"></label>' +
         '<label class="sub" style="flex:1">Chip-Dicke (mm)<input type="number" data-c="anhNfcH" min="0.1" max="1.2" step="0.1" inputmode="decimal" value="' + n.h + '"></label></div>' +
         '<p class="sub" style="margin:8px 0 0">Tasche Ø ' + zahl(t.r * 2 / 10) + ' mm, ' + zahl((t.z1 - t.z0) / 10) + ' mm tief (' + zahl(t.z0 / 10) + '–' + zahl(t.z1 / 10) + ' mm), hinter dem QR-Code. ' +
         'In Bambu Studio beim Schicht-Regler auf <strong>' + zahl(t.pause.toFixed(1)) + ' mm</strong> „Pause hinzufügen“, beim Halt den Chip einlegen (vorher beschreiben), weiterdrucken.</p>' +
         // ab 1.0.9: was auf den Chip kommt
         '<p class="sub" style="margin:8px 0 0">Auf den Chip kommt derselbe Link wie im QR, z. B. für Anhänger 01:</p>' +
         '<input readonly value="' + esc(anhLink(1)) + '" aria-label="Link für den Chip" style="font-size:13px;margin-top:4px">' +   // Eingabefeld: Kürzel bleibt sichtbar, Link kopierbar
         '<p class="sub" style="margin:6px 0 0">' +
         (typeof nfcDa === "function" && nfcDa() ? 'Beschreiben: oben beim Anhänger „NFC-Chip“ antippen.' : 'Beschreiben geht in der App mit Chrome auf Android (Knopf „NFC-Chip“ beim Anhänger), sonst mit einer App wie NXP TagWriter (Eintrag „Link/URL“).') + '</p>';
  }
  return h;
}
function anhVerw(){
  if(!anhDa()) return '<div class="leer">Die Datenbank kennt noch keine Defekt-Anhänger (Migration 22.8.0).</div>';
  const g = offline ? " disabled" : "", alle = anhaengerListe(true), aktiv = alle.filter(a => a.aktiv);
  const belegt = aktiv.filter(a => anhTicket(a.nummer)).length;
  hilfe("Defekt-Anhänger", "Wiederverwendbare Anhänger mit QR-Code für defektes Material. Beim Ticket zuordnen, Scannen führt direkt dorthin. Abschließen oder Stornieren gibt den Anhänger wieder frei.");
  let h = '';
  h += '<div class="card"><div class="row"><strong>' + aktiv.length + ' Anhänger</strong><span class="sp"></span><span class="mono">' + belegt + ' belegt · ' + (aktiv.length - belegt) + ' frei</span></div>';
  if(darf("manager")) h += '<div class="row" style="gap:8px;margin-top:10px"><input type="number" id="anhAnzahl" min="1" max="50" value="' + (alle.length ? 4 : 10) + '" inputmode="numeric" style="width:80px" aria-label="Anzahl">' +
                           '<button class="btn small" data-a="anhAnlegen" style="flex:1"' + g + '>+ Anhänger anlegen</button></div>';
  h += '</div>';
  if(aktiv.length){
    if(!anhDruckAuswahl) anhDruckAuswahl = new Set(aktiv.map(a => a.nummer));
    h += '<h2 class="sec">Anhänger</h2><div class="card liste">';
    alle.forEach(a => {
      const t = a.aktiv ? anhTicket(a.nummer) : null;
      h += '<div class="eintrag">' + (a.aktiv ? '<input type="checkbox" data-c="anhDruckWahl" data-x="' + a.nummer + '"' + (anhDruckAuswahl.has(a.nummer) ? ' checked' : '') + ' aria-label="Für die Druckdatei" style="width:20px;height:20px;min-height:0;flex:0 0 auto">' : '') +
           '<div class="txt"><strong>' + esc(anhName(a.nummer)) + '</strong><br><span class="sub">' +
           (!a.aktiv ? 'ausgeblendet' : t ? 'an ' + tnr(t.id) + ' · ' + esc(wer(t)) : 'frei') + '</span></div><div class="knoepfe">';
      if(t) h += '<button class="btn small" data-a="oeffnen" data-x="' + t.id + '">Ticket</button>';
      if(a.aktiv && nfcDa() && darf("arbeiten")) h += '<button class="btn small" data-a="anhNfcChip" data-x="' + a.nummer + '">NFC-Chip</button>';   // ab 1.0.9
      if(darf("manager") && !t) h += '<button class="btn small" data-a="anhAktiv" data-x="' + a.nummer + '|' + (a.aktiv ? 0 : 1) + '"' + g + '>' + (a.aktiv ? 'ausblenden' : 'einblenden') + '</button>';
      h += '</div></div>';
    });
    h += '</div>';
    const n = anhDruckAuswahl.size;
    h += '<h2 class="sec">Druckdatei für den 3D-Drucker</h2><div class="card">';
    h += '<p class="sub" style="margin:0 0 10px">' + ANH_MASS_TEXT() + '</p>';
    h += '<div class="anh-vorschau">' + anhVorschauSvg(aktiv[0].nummer) + '</div>' + anhNfcFeld();
    h += '<div style="display:grid;gap:8px;margin-top:10px">' +
         '<button class="btn primary" data-a="anhDatei" data-x="3mf"' + (n ? '' : ' disabled') + '>3MF für Bambu Studio · ' + n + ' Stück</button>' +
         '<button class="btn" data-a="anhDatei" data-x="stl"' + (n ? '' : ' disabled') + '>STL (Körper + Code, als ZIP)</button></div>';
    hilfe("3D-Druck mit 3MF", "Körper ist Filament 1 (weiß), Code und Schrift Filament 2 (schwarz). In Bambu Studio nur prüfen und slicen.");
    hilfe("3D-Druck mit STL", "Beide Dateien zusammen hineinziehen, „als ein Objekt mit mehreren Teilen laden“ mit Ja beantworten, dem Teil „Code“ Filament 2 geben.");
    h += '</div>';
  }
  return h;
}

/* ---------------------------------------------------------------
   Druckdatei: Raster → Netz → 3MF / STL
   Maße in 0,1 mm. Der Anhänger ist beidseitig: Code und Schrift liegen oben
   und unten als schwarze Einlage bündig im weißen Körper (unten gespiegelt,
   damit sie von der Rückseite richtig lesbar sind).
----------------------------------------------------------------*/
const ANH = {
  qrMax:396,      // QR-Code höchstens 39,6 mm breit
  modMax:12,      // Modul höchstens 1,2 mm
  ruhe:2,         // weiße Ruhezone in Modulen
  rand:15,        // Rand neben der Ruhezone 1,5 mm
  kopf:100,       // Bereich oben für das Loch: 10 mm
  lochY:52, lochR:30,   // Loch Ø 6 mm, Mitte 5,2 mm vom oberen Rand
  ecke:40,        // Eckenradius 4 mm
  schriftPx:7,    // Schrift aus Pixeln à 0,7 mm (5 × 7 Pixel je Zeichen)
  luft:10, unten:25,
  dicke:30, einlage:6   // 3,0 mm dick, Einlage 0,6 mm (3 Schichten à 0,2 mm)
};
function ANH_MASS_TEXT(){
  const r = anhRaster(1);
  return "Etwa " + (r.W / 10).toFixed(1).replace(".", ",") + " × " + (r.H / 10).toFixed(1).replace(".", ",") + " × " + (ANH.dicke / 10).toFixed(1).replace(".", ",") +
         " mm, Loch Ø " + (ANH.lochR / 5) + " mm. Weißer Körper, Code und Schrift schwarz auf beiden Seiten. Druck mit 0,2 mm Schichthöhe.";
}
// 5 × 7-Pixelschrift: je Zeichen 7 Zeilen, jede Zeile 5 Bit (links = 16)
const ANH_SCHRIFT = {
  "D":[30,17,17,17,17,17,30], "E":[31,16,16,30,16,16,31], "F":[31,16,16,30,16,16,16], "K":[17,18,20,24,20,18,17], "T":[31,4,4,4,4,4,4],
  "0":[14,17,19,21,25,17,14], "1":[4,12,4,4,4,4,14], "2":[14,17,1,2,4,8,31], "3":[31,2,4,2,1,17,14], "4":[2,6,10,18,31,2,2],
  "5":[31,16,30,1,1,17,14], "6":[6,8,16,30,17,17,14], "7":[31,1,2,4,8,8,8], "8":[14,17,17,14,17,17,14], "9":[14,17,17,15,1,2,12],
  " ":[0,0,0,0,0,0,0], "-":[0,0,0,31,0,0,0],
  "N":[17,25,21,19,17,17,17], "C":[14,17,16,16,16,17,14]   // für „NFC“ (ab 1.0.6)
};
/** NFC-Kennzeichen im Kopf (ab 1.0.6, nur mit NFC-Aussparung): links Funkwellen (Punkt + 3 Bögen),
    rechts „NFC“ in der Pixelschrift; das Loch in der Mitte bleibt frei. Zeichnet in marke. */
function anhNfcZeichen(marke, W, H){
  const cy = ANH.lochY, s = 56, sw = 7, dot = s * 0.12, x0 = ANH.rand + 26, setz = (x, y) => { if(x >= 0 && y >= 0 && x < W && y < H) marke[y * W + x] = 1; };
  for(let y = 0; y < ANH.kopf; y++) for(let x = 0; x < W / 2; x++){
    const dx = x + 0.5 - x0, dy = y + 0.5 - cy, d = Math.hypot(dx, dy);
    if(d <= dot){ setz(x, y); continue; }
    for(let i = 1; i <= 3; i++){
      const rr = dot + i * s * 0.27;
      // Bogen ±45° nach rechts, mit runden Enden
      if(dx > 0 && Math.abs(dy) <= dx && Math.abs(d - rr) <= sw / 2){ setz(x, y); break; }
      const ex = x0 + rr * Math.SQRT1_2, ey = rr * Math.SQRT1_2;
      if(Math.hypot(x + 0.5 - ex, Math.abs(dy) - ey) <= sw / 2){ setz(x, y); break; }
    }
  }
  const p = ANH.schriftPx, tx = W - ANH.rand - (3 * 6 * p - p) - 16, ty = Math.round(cy - 3.5 * p);
  "NFC".split("").forEach((z, i) => {
    const g = ANH_SCHRIFT[z];
    for(let r = 0; r < 7; r++) for(let c = 0; c < 5; c++) if(g[r] & (16 >> c))
      for(let y = ty + r * p; y < ty + (r + 1) * p; y++) for(let x = tx + (i * 6 + c) * p; x < tx + (i * 6 + c + 1) * p; x++) setz(x, y);
  });
}
/** Raster eines Anhängers: W, H (0,1 mm), Umriss und Einlage (von oben gesehen) als Uint8Array W*H, Zeile 0 = oben */
function anhRaster(n, kz){
  const qr = ZXing.QRCodeEncoder.encode(anhLink(n, kz), ZXing.QRCodeDecoderErrorCorrectionLevel.M, new Map()).getMatrix();
  const q = qr.getWidth(), mod = Math.min(ANH.modMax, Math.floor(ANH.qrMax / q));
  const innen = (q + 2 * ANH.ruhe) * mod, W = innen + 2 * ANH.rand;
  const text = "DEFEKT " + anhNr(n);
  let px = ANH.schriftPx;
  while(px > 4 && text.length * 6 * px - px > W - 2 * ANH.rand) px--;
  const textY = ANH.kopf + innen + ANH.luft, H = textY + 7 * px + ANH.unten;
  const umriss = new Uint8Array(W * H), marke = new Uint8Array(W * H);
  const lochX = W / 2, e = ANH.ecke;
  for(let y = 0; y < H; y++) for(let x = 0; x < W; x++){
    const cx = x + 0.5, cy = y + 0.5;
    // abgerundete Ecken
    const ex = cx < e ? e - cx : cx > W - e ? cx - (W - e) : 0, ey = cy < e ? e - cy : cy > H - e ? cy - (H - e) : 0;
    if(ex * ex + ey * ey > e * e) continue;
    const lx = cx - lochX, ly = cy - ANH.lochY;
    if(lx * lx + ly * ly < ANH.lochR * ANH.lochR) continue;
    umriss[y * W + x] = 1;
  }
  const qx = ANH.rand + ANH.ruhe * mod, qy = ANH.kopf + ANH.ruhe * mod;
  for(let r = 0; r < q; r++) for(let c = 0; c < q; c++) if(qr.get(c, r) === 1)
    for(let y = qy + r * mod; y < qy + (r + 1) * mod; y++) marke.fill(1, y * W + qx + c * mod, y * W + qx + (c + 1) * mod);
  const tx = Math.round((W - (text.length * 6 * px - px)) / 2);
  text.split("").forEach((z, i) => {
    const g = ANH_SCHRIFT[z] || ANH_SCHRIFT[" "];
    for(let r = 0; r < 7; r++) for(let c = 0; c < 5; c++) if(g[r] & (16 >> c)){
      const x0 = tx + (i * 6 + c) * px;
      for(let y = textY + r * px; y < textY + (r + 1) * px; y++) marke.fill(1, y * W + x0, y * W + x0 + px);
    }
  });
  if(anhNfcTasche()) anhNfcZeichen(marke, W, H);   // ab 1.0.6
  for(let i = 0; i < marke.length; i++) marke[i] &= umriss[i];
  return { W, H, umriss, marke, n, mx:qx + q * mod / 2, my:qy + q * mod / 2 };
}
function anhGespiegelt(m, W, H){
  const s = new Uint8Array(W * H);
  for(let y = 0; y < H; y++) for(let x = 0; x < W; x++) s[y * W + x] = m[y * W + (W - 1 - x)];
  return s;
}
/** Zwei Teile: Körper (weiß) und Code (schwarz), je eine Liste von Schichten { z0, z1, m } */
function anhTeile(r, tasche){
  const { W, H, umriss, marke } = r, d = ANH.einlage, T = ANH.dicke;
  const unten = anhGespiegelt(marke, W, H);
  const ohne = (a, b) => { const x = new Uint8Array(a.length); for(let i = 0; i < a.length; i++) x[i] = a[i] && !b[i] ? 1 : 0; return x; };
  let mitte = [{ z0:d, z1:T - d, m:umriss }];
  if(tasche){   // NFC-Aussparung (ab 22.21.0): runde Tasche hinter dem QR-Code, rundum geschlossen
    const loch = new Uint8Array(W * H), rr = tasche.r * tasche.r;
    for(let y = 0; y < H; y++) for(let x = 0; x < W; x++){ const a = x + 0.5 - r.mx, b = y + 0.5 - r.my; if(a * a + b * b < rr) loch[y * W + x] = 1; }
    mitte = [{ z0:d, z1:tasche.z0, m:umriss }, { z0:tasche.z0, z1:tasche.z1, m:ohne(umriss, loch) }, { z0:tasche.z1, z1:T - d, m:umriss }].filter(x => x.z1 > x.z0);
  }
  return {
    koerper:[{ z0:0, z1:d, m:ohne(umriss, unten) }].concat(mitte, [{ z0:T - d, z1:T, m:ohne(umriss, marke) }]),
    code:[{ z0:0, z1:d, m:unten }, { z0:T - d, z1:T, m:marke }]
  };
}
/** Netz aus Schichten: Flächen oben/unten als zusammengefasste Rechtecke, Wände als zusammengefasste Streifen.
    Liegt an einer Rechteckkante eine Ecke eines Nachbarn, wird das Rechteck von seiner Mitte aus aufgefächert —
    so entstehen keine offenen Kanten (T-Stöße) und das Netz ist geschlossen.
    Ergebnis: { v:[x,y,z,…] in mm, f:[a,b,c,…] }; dx/dy verschieben (mm). Y nach oben (Zeile 0 = oben). */
function anhNetz(schichten, W, H, dx, dy, netz){
  netz = netz || { v:[], f:[], idx:new Map() };
  const quads = [], linien = new Map();
  const linie = (k, wert) => { let l = linien.get(k); if(!l) linien.set(k, l = []); l.push(wert); };
  // Ecken als [x, Y, z] mit Y = H - y (Y nach oben); Reihenfolge wird über die Normale n festgelegt
  const quad = (a, b, c, d, n) => {
    const q = [a, b, c, d].map(p => [p[0], H - p[1], p[2]]);
    const u = [q[1][0] - q[0][0], q[1][1] - q[0][1], q[1][2] - q[0][2]], w = [q[2][0] - q[0][0], q[2][1] - q[0][1], q[2][2] - q[0][2]];
    const k = [u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0]];
    if(k[0] * n[0] + k[1] * n[1] + k[2] * n[2] < 0) q.reverse();
    quads.push(q);
    q.forEach(p => { linie("x|" + p[1] + "," + p[2], p[0]); linie("y|" + p[0] + "," + p[2], p[1]); linie("z|" + p[0] + "," + p[1], p[2]); });
  };
  schichten.forEach((sch, k) => {
    const m = sch.m, vor = schichten[k - 1], nach = schichten[k + 1];
    const mu = vor && vor.z1 === sch.z0 ? vor.m : null, mo = nach && nach.z0 === sch.z1 ? nach.m : null;
    // Waagerechte Flächen (gierige Rechtecke)
    [[sch.z0, mu, -1], [sch.z1, mo, 1]].forEach(([z, nb, nz]) => {
      const fl = new Uint8Array(W * H);
      for(let i = 0; i < fl.length; i++) fl[i] = m[i] && !(nb && nb[i]) ? 1 : 0;
      for(let y = 0; y < H; y++) for(let x = 0; x < W; x++){
        if(!fl[y * W + x]) continue;
        let w = 1; while(x + w < W && fl[y * W + x + w]) w++;
        let h = 1;
        aussen: while(y + h < H){ for(let i = 0; i < w; i++) if(!fl[(y + h) * W + x + i]) break aussen; h++; }
        for(let j = 0; j < h; j++) fl.fill(0, (y + j) * W + x, (y + j) * W + x + w);
        quad([x, y, z], [x + w, y, z], [x + w, y + h, z], [x, y + h, z], [0, 0, nz]);
      }
    });
    const an = (x, y) => x >= 0 && y >= 0 && x < W && y < H && m[y * W + x] === 1;
    // Senkrechte Wände in x-Richtung (zwischen Spalte x-1 und x), entlang y zusammengefasst
    for(let x = 0; x <= W; x++){
      let y = 0;
      while(y < H){
        const l = an(x - 1, y), r = an(x, y);
        if(l === r){ y++; continue; }
        let e = y + 1; while(e < H && an(x - 1, e) === l && an(x, e) === r) e++;
        quad([x, y, sch.z0], [x, e, sch.z0], [x, e, sch.z1], [x, y, sch.z1], [l ? 1 : -1, 0, 0]);
        y = e;
      }
    }
    // Wände in y-Richtung (zwischen Zeile y-1 und y), entlang x zusammengefasst; Zeile y-1 liegt oben (größeres Y)
    for(let y = 0; y <= H; y++){
      let x = 0;
      while(x < W){
        const o = an(x, y - 1), u = an(x, y);
        if(o === u){ x++; continue; }
        let e = x + 1; while(e < W && an(e, y - 1) === o && an(e, y) === u) e++;
        quad([x, y, sch.z0], [e, y, sch.z0], [e, y, sch.z1], [x, y, sch.z1], [0, o ? -1 : 1, 0]);
        x = e;
      }
    }
  });
  linien.forEach((l, k) => { const s = Array.from(new Set(l)).sort((a, b) => a - b); linien.set(k, s); });
  const s = 0.1;
  const P = p => {
    const k = p[0] + "," + p[1] + "," + p[2];
    let i = netz.idx.get(k);
    if(i === undefined){ i = netz.v.length / 3; netz.idx.set(k, i); netz.v.push(dx + p[0] * s, dy + p[1] * s, p[2] * s); }
    return i;
  };
  // Punkte strikt zwischen a und b auf derselben achsparallelen Linie (in Laufrichtung)
  const zwischen = (a, b) => {
    const ach = a[0] !== b[0] ? 0 : a[1] !== b[1] ? 1 : 2;
    const k = ach === 0 ? "x|" + a[1] + "," + a[2] : ach === 1 ? "y|" + a[0] + "," + a[2] : "z|" + a[0] + "," + a[1];
    const l = linien.get(k), lo = Math.min(a[ach], b[ach]), hi = Math.max(a[ach], b[ach]), r = [];
    let i = 0, j = l.length;
    while(i < j){ const mid = (i + j) >> 1; if(l[mid] <= lo) i = mid + 1; else j = mid; }   // erster Wert > lo
    for(; i < l.length && l[i] < hi; i++){ const p = a.slice(); p[ach] = l[i]; r.push(p); }
    if(a[ach] > b[ach]) r.reverse();
    return r;
  };
  quads.forEach(q => {
    const rand = [];
    let extra = false;
    for(let i = 0; i < 4; i++){ rand.push(q[i]); const z = zwischen(q[i], q[(i + 1) % 4]); if(z.length) extra = true; rand.push(...z); }
    if(!extra){ const [a, b, c, d] = q.map(P); netz.f.push(a, b, c, a, c, d); return; }
    const m = P([(q[0][0] + q[2][0]) / 2, (q[0][1] + q[2][1]) / 2, (q[0][2] + q[2][2]) / 2]), ids = rand.map(P);
    for(let i = 0; i < ids.length; i++) netz.f.push(m, ids[i], ids[(i + 1) % ids.length]);
  });
  return netz;
}
/** Anordnung mehrerer Anhänger auf der Druckplatte (Mitte 175/160 mm, H2D), 6 mm Abstand */
function anhAnordnung(raster){
  const sp = Math.min(5, Math.ceil(Math.sqrt(raster.length * 1.4))), ab = 6;
  const bw = Math.max(...raster.map(r => r.W)) / 10, bh = Math.max(...raster.map(r => r.H)) / 10;
  const zeilen = Math.ceil(raster.length / sp), gw = sp * bw + (sp - 1) * ab, gh = zeilen * bh + (zeilen - 1) * ab;
  return raster.map((r, i) => ({ x:175 - gw / 2 + (i % sp) * (bw + ab), y:160 + gh / 2 - (Math.floor(i / sp) + 1) * bh - Math.floor(i / sp) * ab }));
}

/* ---------- Dateiformate ---------- */
function anhStl(netz, name){
  const n = netz.f.length / 3, buf = new ArrayBuffer(84 + 50 * n), dv = new DataView(buf);
  const kopf = ("Werkstatt " + name).slice(0, 80);
  for(let i = 0; i < kopf.length; i++) dv.setUint8(i, kopf.charCodeAt(i) & 127);
  dv.setUint32(80, n, true);
  const v = netz.v;
  for(let t = 0; t < n; t++){
    const o = 84 + 50 * t, a = netz.f[3 * t] * 3, b = netz.f[3 * t + 1] * 3, c = netz.f[3 * t + 2] * 3;
    const u = [v[b] - v[a], v[b + 1] - v[a + 1], v[b + 2] - v[a + 2]], w = [v[c] - v[a], v[c + 1] - v[a + 1], v[c + 2] - v[a + 2]];
    let k = [u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0]];
    const l = Math.hypot(k[0], k[1], k[2]) || 1; k = k.map(x => x / l);
    [k[0], k[1], k[2], v[a], v[a + 1], v[a + 2], v[b], v[b + 1], v[b + 2], v[c], v[c + 1], v[c + 2]].forEach((x, j) => dv.setFloat32(o + 4 * j, x, true));
  }
  return new Uint8Array(buf);
}
function anhMeshXml(id, netz){
  const z = x => (Math.round(x * 1000) / 1000).toString();
  const t = ['<object id="' + id + '" type="model"><mesh><vertices>'];
  for(let i = 0; i < netz.v.length; i += 3) t.push('<vertex x="' + z(netz.v[i]) + '" y="' + z(netz.v[i + 1]) + '" z="' + z(netz.v[i + 2]) + '"/>');
  t.push('</vertices><triangles>');
  for(let i = 0; i < netz.f.length; i += 3) t.push('<triangle v1="' + netz.f[i] + '" v2="' + netz.f[i + 1] + '" v3="' + netz.f[i + 2] + '"/>');
  t.push('</triangles></mesh></object>');
  return t.join("\n");
}
/** 3MF im Aufbau von Bambu Studio: je Anhänger ein Objekt aus zwei Teilen,
    Körper Filament 1, Code Filament 2 (Metadata/model_settings.config). */
async function anh3mf(teile){
  const uuid = () => (crypto.randomUUID ? crypto.randomUUID() : "00000000-0000-4000-8000-" + String(Math.random()).slice(2, 14).padEnd(12, "0"));
  const P = 'xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06"';
  const NS = 'xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"';
  const meshes = [], objekte = [], items = [], cfg = [];
  let id = 1;
  teile.forEach(t => {
    const k = id++, c = id++, o = id++;
    meshes.push(anhMeshXml(k, t.koerper), anhMeshXml(c, t.code));
    objekte.push('<object id="' + o + '" p:UUID="' + uuid() + '" type="model"><components>' +
      '<component p:path="/3D/Objects/anhaenger.model" objectid="' + k + '" p:UUID="' + uuid() + '" transform="1 0 0 0 1 0 0 0 1 0 0 0"/>' +
      '<component p:path="/3D/Objects/anhaenger.model" objectid="' + c + '" p:UUID="' + uuid() + '" transform="1 0 0 0 1 0 0 0 1 0 0 0"/>' +
      '</components></object>');
    items.push('<item objectid="' + o + '" p:UUID="' + uuid() + '" transform="1 0 0 0 1 0 0 0 1 0 0 0" printable="1"/>');
    cfg.push('  <object id="' + o + '">\n    <metadata key="name" value="' + t.name + '"/>\n    <metadata key="extruder" value="1"/>\n' +
      '    <part id="' + k + '" subtype="normal_part">\n      <metadata key="name" value="Körper"/>\n      <metadata key="extruder" value="1"/>\n    </part>\n' +
      '    <part id="' + c + '" subtype="normal_part">\n      <metadata key="name" value="Code"/>\n      <metadata key="extruder" value="2"/>\n    </part>\n  </object>');
  });
  const haupt = '<?xml version="1.0" encoding="UTF-8"?>\n<model unit="millimeter" xml:lang="de-DE" ' + NS + ' ' + P + ' requiredextensions="p">\n' +
    '<metadata name="Application">BambuStudio-01.10.00.00</metadata>\n<metadata name="BambuStudio:3mfVersion">1</metadata>\n' +
    '<metadata name="Title">Defekt-Anhänger</metadata>\n<resources>\n' + objekte.join("\n") + '\n</resources>\n<build p:UUID="' + uuid() + '">\n' + items.join("\n") + '\n</build>\n</model>\n';
  const obj = '<?xml version="1.0" encoding="UTF-8"?>\n<model unit="millimeter" xml:lang="de-DE" ' + NS + ' ' + P + ' requiredextensions="p">\n<resources>\n' + meshes.join("\n") + '\n</resources>\n<build/>\n</model>\n';
  const rel = '<?xml version="1.0" encoding="UTF-8"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\n';
  return await anhZip([
    ["[Content_Types].xml", '<?xml version="1.0" encoding="UTF-8"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\n' +
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\n' +
      '<Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>\n' +
      '<Default Extension="config" ContentType="text/xml"/>\n</Types>\n'],
    ["_rels/.rels", rel + '<Relationship Target="/3D/3dmodel.model" Id="rel-1" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>\n</Relationships>\n'],
    ["3D/3dmodel.model", haupt],
    ["3D/_rels/3dmodel.model.rels", rel + '<Relationship Target="/3D/Objects/anhaenger.model" Id="rel-1" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>\n</Relationships>\n'],
    ["3D/Objects/anhaenger.model", obj],
    ["Metadata/model_settings.config", '<?xml version="1.0" encoding="UTF-8"?>\n<config>\n' + cfg.join("\n") + '\n</config>\n']
  ]);
}
/* ZIP ohne Kompression (reicht für 3MF und STL-Paket) */
let anhCrcTab = null;
function anhCrc(d){
  if(!anhCrcTab){ anhCrcTab = new Uint32Array(256); for(let n = 0; n < 256; n++){ let c = n; for(let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; anhCrcTab[n] = c >>> 0; } }
  let c = 0xFFFFFFFF; for(let i = 0; i < d.length; i++) c = anhCrcTab[(c ^ d[i]) & 255] ^ (c >>> 8);
  return (c ^ 0xFFFFFFFF) >>> 0;
}
async function anhPacken(d){
  // Komprimieren, wo der Browser es kann (deflate-raw); sonst unkomprimiert ablegen
  if(typeof CompressionStream === "undefined") return null;
  try{
    const s = new Blob([d]).stream().pipeThrough(new CompressionStream("deflate-raw"));
    return new Uint8Array(await new Response(s).arrayBuffer());
  }catch(e){ return null; }
}
async function anhZip(dateien){
  const enc = new TextEncoder(), teile = [], zentral = [];
  let pos = 0;
  for(const [name, inhalt] of dateien){
    const n = enc.encode(name), d = typeof inhalt === "string" ? enc.encode(inhalt) : inhalt, crc = anhCrc(d);
    const z8 = await anhPacken(d), roh = !z8 || z8.length >= d.length, daten = roh ? d : z8, meth = roh ? 0 : 8;
    const k = new DataView(new ArrayBuffer(30));
    k.setUint32(0, 0x04034b50, true); k.setUint16(4, 20, true); k.setUint16(6, 0x0800, true); k.setUint16(8, meth, true);
    k.setUint16(10, 0, true); k.setUint16(12, 0x21, true); k.setUint32(14, crc, true); k.setUint32(18, daten.length, true); k.setUint32(22, d.length, true);
    k.setUint16(26, n.length, true); k.setUint16(28, 0, true);
    const z = new DataView(new ArrayBuffer(46));
    z.setUint32(0, 0x02014b50, true); z.setUint16(4, 20, true); z.setUint16(6, 20, true); z.setUint16(8, 0x0800, true); z.setUint16(10, meth, true);
    z.setUint16(12, 0, true); z.setUint16(14, 0x21, true); z.setUint32(16, crc, true); z.setUint32(20, daten.length, true); z.setUint32(24, d.length, true);
    z.setUint16(28, n.length, true); z.setUint32(42, pos, true);
    teile.push(new Uint8Array(k.buffer), n, daten); zentral.push(new Uint8Array(z.buffer), n);
    pos += 30 + n.length + daten.length;
  }
  const zl = zentral.reduce((s, x) => s + x.length, 0), e = new DataView(new ArrayBuffer(22));
  e.setUint32(0, 0x06054b50, true); e.setUint16(8, dateien.length, true); e.setUint16(10, dateien.length, true); e.setUint32(12, zl, true); e.setUint32(16, pos, true);
  return new Blob(teile.concat(zentral, [new Uint8Array(e.buffer)]), { type:"application/zip" });
}
/** Druckdatei bauen: nummern = Liste, art = "3mf" | "stl". Gibt { name, blob } zurück. */
async function anhDruckdatei(nummern, art){
  const raster = nummern.map(n => anhRaster(n)), pos = anhAnordnung(raster), tasche = anhNfcTasche(), nfc = tasche ? "_NFC" : "";
  const kz = kuerzel() || "XX", bereich = nummern.length === 1 ? anhNr(nummern[0]) : anhNr(nummern[0]) + "-" + anhNr(nummern[nummern.length - 1]);
  if(art === "3mf"){
    const teile = raster.map((r, i) => { const t = anhTeile(r, tasche); return { name:anhName(r.n), koerper:anhNetz(t.koerper, r.W, r.H, pos[i].x, pos[i].y), code:anhNetz(t.code, r.W, r.H, pos[i].x, pos[i].y) }; });
    return { name:"Anhaenger_" + kz + "_" + bereich + nfc + ".3mf", blob:new Blob([await anh3mf(teile)], { type:"model/3mf" }) };
  }
  let k = null, c = null;
  raster.forEach((r, i) => { const t = anhTeile(r, tasche); k = anhNetz(t.koerper, r.W, r.H, pos[i].x, pos[i].y, k); c = anhNetz(t.code, r.W, r.H, pos[i].x, pos[i].y, c); });
  return { name:"Anhaenger_" + kz + "_" + bereich + nfc + "_STL.zip",
           blob:await anhZip([["Anhaenger_" + bereich + "_Koerper_weiss.stl", anhStl(k, "Koerper")], ["Anhaenger_" + bereich + "_Code_schwarz.stl", anhStl(c, "Code")]]) };
}
function anhHerunterladen(datei){
  const url = URL.createObjectURL(datei.blob);
  const a = document.createElement("a"); a.href = url; a.download = datei.name; document.body.appendChild(a); a.click();
  setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
}
/** Vorschau (SVG): so sieht der Anhänger von vorn aus — die Rückseite von hinten gesehen genauso. */
function anhVorschauSvg(n){
  const r = anhRaster(n), W = r.W, H = r.H, m = r.marke;
  let d = "";
  for(let y = 0; y < H; y++){
    let x = 0;
    while(x < W){
      if(!m[y * W + x]){ x++; continue; }
      let e = x + 1; while(e < W && m[y * W + e]) e++;
      d += "M" + x + " " + y + "h" + (e - x) + "v1h" + (x - e) + "z";
      x = e;
    }
  }
  return '<figure><svg viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="' + esc(anhName(n)) + '">' +
         '<rect x="1" y="1" width="' + (W - 2) + '" height="' + (H - 2) + '" rx="' + ANH.ecke + '" fill="#fff" stroke="#999" stroke-width="3"/>' +
         '<circle cx="' + (W / 2) + '" cy="' + ANH.lochY + '" r="' + ANH.lochR + '" fill="var(--paper)" stroke="#999" stroke-width="3"/>' +
         '<path d="' + d + '" fill="#111" shape-rendering="crispEdges"/>' +
         (anhNfcTasche() ? '<circle cx="' + r.mx + '" cy="' + r.my + '" r="' + anhNfcTasche().r + '" fill="none" stroke="#C8102E" stroke-width="6" stroke-dasharray="18 12"/>' : '') + '</svg><figcaption class="sub">Vorder- und Rückseite gleich</figcaption></figure>';
}

/* ---------------------------------------------------------------
   Aktionen
----------------------------------------------------------------*/
Object.assign(A, {
  // ab 1.0.9: Chip mit dem Link des Anhängers beschreiben (Web NFC, Chrome auf Android; Funktion aus nfc.js)
  anhNfcChip: x => { const n = +x; if(n && nfcDa()) nfcSchreiben(anhName(n), anhLink(n), { live:true, danach:"Zum Ausprobieren das Handy wieder dranhalten: Es öffnet sich dieser Anhänger in der App." }); }
});
Object.assign(A, {
  anhWahl: x => anhWahl(Number(x)),
  anhAb: x => { const t = ticket(Number(x)); if(t && t.anhaenger) anhAmTicket(t.id, null); },
  anhSetzen: x => {
    const [ziel, n] = String(x).split("|");
    if(ziel === "neu"){
      if(anhTicket(Number(n))){ toast(anhName(Number(n)) + " ist schon belegt.", true); return; }
      neu.anhaenger = Number(n); modalZu(); render(); return;
    }
    anhAmTicket(Number(ziel), Number(n));
  },
  anhNeuWahl: () => anhWahl("neu"),
  anhNeuWeg: () => { if(neu){ neu.anhaenger = null; render(); } },
  anhNeuTicket: x => {
    modalZu();
    if(!darf("arbeiten")) return;
    neuStart(); neu.anhaenger = Number(x);
    view.tab = "neu"; view.ticket = null; render(); window.scrollTo(0, 0);
    toast("Neues Ticket mit " + anhName(Number(x)) + " — Rad oder Teil wählen");
  },
  anhAnTicket: x => anhTicketWahl(Number(x)),
  anhAnlegen: () => {
    const n = Math.round(Number(($("anhAnzahl") || {}).value) || 0);
    if(n < 1 || n > 50){ toast("Bitte 1 bis 50 Anhänger.", true); return; }
    aktion(() => rpc("anhaenger_anlegen", { p_anzahl:n }), l => { anhDruckAuswahl = new Set((l || []).map(Number)); return (l && l.length) + " Anhänger angelegt: " + anhNr(l[0]) + (l.length > 1 ? "–" + anhNr(l[l.length - 1]) : "") + " · für die Druckdatei ausgewählt"; });
  },
  anhAktiv: x => {
    const [n, an] = String(x).split("|");
    aktion(() => rpc("anhaenger_aktiv", { p_nummer:Number(n), p_aktiv:an === "1" }), anhName(Number(n)) + (an === "1" ? " wieder eingeblendet" : " ausgeblendet"));
  },
  anhDatei: async x => {
    const l = anhaengerListe().map(a => a.nummer).filter(n => anhDruckAuswahl && anhDruckAuswahl.has(n));
    if(!l.length){ toast("Erst Anhänger auswählen.", true); return; }
    if(typeof ZXing === "undefined"){ toast("QR-Erzeugung noch nicht geladen — gleich nochmal.", true); return; }
    toast("Druckdatei wird erstellt …");
    await new Promise(r => setTimeout(r, 30));
    try{ const d = await anhDruckdatei(l, x === "stl" ? "stl" : "3mf"); anhHerunterladen(d); toast(d.name + " · " + l.length + " Anhänger"); }
    catch(e){ toast("Druckdatei ging nicht: " + e.message, true); }
  }
});
Object.assign(C, {
  anhNfcAn: (v, x, el) => { const n = anhNfc(); n.an = !!(el && el.checked); anhNfcSpeichern(n); render(); },
  anhNfcD: v => { const n = anhNfc(), d = Number(String(v).replace(",", ".")); if(d >= 10 && d <= 35) n.d = d; else toast("Chip-Durchmesser 10 bis 35 mm.", true); anhNfcSpeichern(n); render(); },
  anhNfcH: v => { const n = anhNfc(), h = Number(String(v).replace(",", ".")); if(h > 0 && h <= 1.2) n.h = h; else toast("Chip-Dicke bis 1,2 mm.", true); anhNfcSpeichern(n); render(); },
  anhDruckWahl: (v, x, el) => {
    if(!anhDruckAuswahl) anhDruckAuswahl = new Set();
    const n = Number(x);
    if(el && el.checked) anhDruckAuswahl.add(n); else anhDruckAuswahl.delete(n);
    render();
  }
});
