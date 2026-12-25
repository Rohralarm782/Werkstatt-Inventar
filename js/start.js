/* js/start.js — Start: globale Ereignisse (Klick, Eingabe, Tasten) und Programmstart.
   Wird als letzte Datei geladen.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

document.addEventListener("click", ev => {
  const tab = ev.target.closest(".tab");
  if(tab){ A.tab(tab.dataset.tab); return; }
  if(ev.target.closest("#wer")){ kontoMenue(); return; }
  if(ev.target.closest("#scanBtn")){ scanGlobal(); return; }
  if(ev.target.closest("#glocke")){ glockeZeigen(); return; }
  const el = ev.target.closest("[data-a]");
  if(!el || el.disabled) return;
  if(!aktionErlaubt(el.dataset.a)){ toast("Dafür fehlt die Berechtigung.", true); return; }
  nutzMerken({ a:el.dataset.a });   // nur der Name des Knopfs, nie data-x (ab 22.0.0)
  const f = A[el.dataset.a];
  if(f) f(el.dataset.x, el, ev);
});
/* Texteingaben: laufend mitschreiben, ohne neu zu zeichnen (Fokus bleibt).
   Suche (ab 21.2.0): der Suchbegriff gilt sofort, neu gezeichnet wird erst,
   wenn 150 ms nichts mehr getippt wurde — sonst ruckelt es auf älteren Handys. */
let sucheTimer = null;
function sucheZeichnen(){
  sucheTimer = null;
  const a = document.activeElement, imFeld = !!(a && a.dataset && a.dataset.c === "suche");
  const pos = imFeld ? a.selectionStart : null;
  render();
  const n = document.querySelector('[data-c="suche"]');
  if(n && imFeld){ n.focus(); try{ n.setSelectionRange(pos,pos); }catch(e){} }
}
document.addEventListener("input", ev => {
  const el = ev.target, c = el.dataset && el.dataset.c;
  if(c === "suche"){
    C.suche(el.value);
    clearTimeout(sucheTimer);
    sucheTimer = setTimeout(sucheZeichnen, 150);
    return;
  }
  if(c === "nProblem" || c === "nAnlass") C[c](el.value);
  if(c === "nrVorschau") vorschauNummer();
  if(!c && el.dataset && el.dataset.mk && el.closest("#mkBox") && nrForm && nrForm.typ === "stueck") vorschauNummer();   // Nummer nach Merkmal (ab 22.7.0)
  if(c === "aGroessen"){ grBestandFelder(); grMinFelder(); }
  if(c === "radNrVorschau") radNrVorschau();
  if(c === "ktKzVorschau") C.ktKzVorschau(el.value);
  if(c === "nrBuch" || c === "nrKatName") C[c](el.value, el.dataset.x, el);
  if(c === "nWahlSuche"){ neu.wahlSuche = el.value; const l = $("wahlListe"); if(l) l.innerHTML = wahlListe(); }
  if(c === "gzSuche"){ if(gz){ gz.q = el.value; gzTeileNeu(); } }
  if(c === "gtSuche"){ const l = $("gtTreffer"); if(l) l.innerHTML = gtTreffer(el.value); }
  if(c === "tsSuche"){ tsSuche = el.value; const t = ticket(view.ticket), l = $("tsListe"); if(l && t) l.innerHTML = tsListe(t); }
});
/* Inventur: Enter übernimmt die Zahl und springt zur nächsten Zeile. */
document.addEventListener("keydown", ev => {
  const el = ev.target;
  if(ev.key !== "Enter" || !el.dataset || el.dataset.c !== "invZahl") return;
  ev.preventDefault();
  const code = el.dataset.x;
  invSetzen(code, el.value);
  invWeiter(code);
});
/* Auswahlfelder und abgeschlossene Eingaben: sofort übernehmen. */
document.addEventListener("change", ev => {
  const el = ev.target, c = el.dataset && el.dataset.c;
  // Häkchen blendet ein Feld ein/aus (ab 1.0.2 statt onchange im HTML, wegen der Sicherheitsregel)
  if(el.dataset && el.dataset.zeigt){ const z = document.getElementById(el.dataset.zeigt); if(z) z.hidden = !el.checked; }
  if(!c || c === "suche" || c === "nProblem") return;
  if(c === "nAnlass") return;
  if(!eingabeErlaubt(c)){ toast("Dafür fehlt die Berechtigung.", true); render(); return; }
  const f = C[c];
  if(f) f(el.value, el.dataset.x, el);
});

/* Standort-Kürzel in der Anzeige ausblenden (siehe core.js): alles, was neu
   in die Seite kommt — Ansichten, Fenster, Meldungen, Druckbereich. */
new MutationObserver(liste => {
  liste.forEach(m => {
    if(m.type === "characterData") kuerzelAusblenden(m.target);
    else m.addedNodes.forEach(n => kuerzelAusblenden(n));
  });
}).observe(document.body, { childList:true, subtree:true, characterData:true });

/* ===============================================================
   Start
   ===============================================================*/
/** Aufruf über den QR-Code am Rad (…?rad=BR-01): direkt ein neues Ticket für dieses Rad. */
function radAusLink(){
  const id = new URLSearchParams(location.search).get("rad");
  if(!id || !DB || offline && !rolle()) return;
  try{ history.replaceState(null, "", location.pathname); }catch(e){}
  const nr = codeVonUid(id);   // ab 22.12.2 steht die interne ID im Link
  if(!rad(nr) && rolle() && rolle() !== "sportler"){ codeAltSuchen([nr]).then(n => ticketFuerRad(n || nr)); return; }
  ticketFuerRad(nr);
}
function ticketFuerRad(id){
  const r = rad(id);
  if(rolle() === "sportler"){ if(r) spProblemForm(id); else toast("Das Rad " + id + " gehört nicht zu dir.", true); return; }
  if(!darf("arbeiten")){ toast("Tickets legen Werkstatt und Trainer an.", true); return; }
  if(!r){ toast("Unbekanntes Rad: " + id, true); return; }
  neuStart(); neu.rad = r.id;
  view.tab = "neu"; view.ticket = null; render(); window.scrollTo(0,0);
  toast("Neues Ticket für " + (r.fahrer || r.bezeichnung));
}

async function start(){
  $("ver").textContent = APP_VERSION;
  einladungAusLink();
  linkAusUrl();   // Einladungs-Link …#link=… (ab 22.1.0)
  // Link …#demo (ab 22.9.0): ohne Anmeldung in die Demo-Werkstatt; wer schon angemeldet ist, bleibt es
  if(demoAusUrl()){
    if(!anm && !aktiveSitzung()){ render(); demoStarten(); return; }
    demoHashWeg();
  }
  if(anm || !aktiveSitzung() || !GERAET.standort){ render(); return; }
  standortAusLink();   // aus einer Benachrichtigung für einen anderen Standort (push.js)
  app.innerHTML = '<div class="leer">Lädt…</div>';
  $("stand").textContent = "lädt…";
  try{
    await holeJwt(true);
    await ladeAlles();
    render();
    neuigkeitenPruefen();   // „Was ist neu?“ einmal nach einem Update (ab 21.4.0)
    radAusLink();
    teilAusLink();       // NFC-Chip an einem Ausrüstungsteil (…?teil=<uid>, ab 22.23.0, js/nfc.js)
    anhAusLink();        // Link auf einem Defekt-Anhänger (…?anh=SN-07, ab 22.8.0)
    zielAusLink();       // aus einer Benachrichtigung: Tickets oder Bestellliste (push.js)
    sendeWarteschlange();
  }catch(e){
    if(e instanceof AbgemeldetFehler){ DB = null; render(); toast(e.message, true); return; }
    if(e instanceof NetzFehler){ offlineAnzeigen(); if(DB){ render(); radAusLink(); teilAusLink(); anhAusLink(); } zeigeStand(); return; }
    app.innerHTML = '<div class="fehlerbox">' + esc(e.message) + '</div><button class="btn" data-a="kontoMenue">Konto / Standort</button>';
  }
  zeigeStand();
}

start();

/* Einladungs-Link in einem schon offenen Tab (ab 22.1.0) */
window.addEventListener("hashchange", () => {
  if(linkAusUrl()) render();
  else if(demoAusUrl()){ if(!aktiveSitzung()) demoStarten(); else demoHashWeg(); }   // ab 22.9.0
});
