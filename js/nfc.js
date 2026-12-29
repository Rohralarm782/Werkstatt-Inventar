/* js/nfc.js — NFC-Chips (ab 22.23.0): Chip mit dem Link eines Ausrüstungsteils beschreiben
   (z. B. Aufkleber am Schild in der Klarsichthülle der Laufradtasche) und den Link …?teil=<uid>
   beim Öffnen auswerten: direkt ins neue Ticket für dieses Teil.
   Beschreiben geht nur mit Web NFC (Chrome auf Android); wo es fehlt, erscheint kein Knopf.
   Lesen braucht keine App: Das Handy öffnet den Link vom Chip selbst.
   Chips werden bewusst nicht gesperrt, damit sie sich neu beschreiben lassen.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

function nfcDa(){ return typeof NDEFReader !== "undefined"; }
/** Link für den Chip. In der Testumgebung führt er in die Testumgebung (die uid gilt nur in der jeweiligen Datenbank). */
function teilLink(s){ return appUrl().replace(/index\.html$/, "") + "?teil=" + encodeURIComponent(s.uid); }

/* ---------- Beschreiben ---------- */
let nfcLauf = null;   // AbortController, solange das Fenster auf einen Chip wartet
function nfcStopp(){ const l = nfcLauf; nfcLauf = null; if(l) l.abort(); }
function nfcFehlerText(e){
  const n = e && e.name;
  if(n === "NotAllowedError") return "NFC ist für diese Seite nicht erlaubt. In Chrome links neben der Adresse auf das Symbol tippen und NFC zulassen.";
  if(n === "NotReadableError") return "NFC ist am Handy ausgeschaltet. Bitte in den Einstellungen einschalten.";
  if(n === "NotSupportedError") return "Dieses Handy oder dieser Chip unterstützt das Beschreiben nicht.";
  if(n === "NetworkError") return "Der Chip ließ sich nicht beschreiben. Handy ruhig halten und nochmal versuchen. Ein gesperrter Chip lässt sich nicht mehr ändern.";
  return "Beschreiben fehlgeschlagen: " + ((e && e.message) || e);
}
/** Fenster „Chip beschreiben“. Allgemein gehalten: titel = was, link = was auf den Chip kommt.
    opt (ab 1.0.9): danach = Text nach dem Beschreiben, live = Link führt immer in die Live-App (kein Test-Hinweis). */
async function nfcSchreiben(titel, link, opt){
  opt = opt || {};
  nfcStopp();
  const lauf = nfcLauf = new AbortController();
  const zeige = (text, knoepfe) => modal('<h3>NFC-Chip beschreiben</h3><p style="margin:0 0 4px"><strong>' + esc(titel) + '</strong></p>' + text +
    ((TEST || DEMO) && !opt.live ? '<p class="sub">' + (TEST ? 'Testumgebung: Der Chip führt in die Testumgebung.' : 'Demo: Der Chip führt in die Demo.') + ' Für den echten Betrieb später neu beschreiben.</p>' : '') +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Schließen</button><span class="sp"></span>' + (knoepfe || '') + '</div>');
  zeige('<p>Handy jetzt mit der Rückseite an den Chip halten …</p><p class="sub">Was schon auf dem Chip steht, wird überschrieben.</p>');
  try{
    const ndef = new NDEFReader();
    // Mitlesen, solange das Fenster offen ist: sonst öffnet Android den frisch beschriebenen Link sofort
    await ndef.scan({ signal:lauf.signal });
    await ndef.write({ records:[{ recordType:"url", data:link }] }, { signal:lauf.signal });
    if(nfcLauf !== lauf) return;
    piep(true);
    zeige('<p><strong>✓ Chip ist beschrieben.</strong> Erst das Handy wegnehmen, dann schließen.</p><p class="sub">' + esc(opt.danach || "Zum Ausprobieren danach das Handy wieder dranhalten: Es öffnet sich ein neues Ticket für dieses Teil.") + '</p>');
  }catch(e){
    if(nfcLauf !== lauf) return;   // Fenster geschlossen
    nfcStopp(); piep(false);
    zeige('<div class="fehlerbox">' + esc(nfcFehlerText(e)) + '</div>', '<button class="btn primary" data-a="nfcNochmal">Nochmal</button>');
    nfcLetzt = { titel, link, opt };
  }
}
let nfcLetzt = null;

/* ---------- Öffnen über den Link (…?teil=<uid>) ---------- */
function teilAusLink(){
  const id = new URLSearchParams(location.search).get("teil");
  if(!id || !DB || offline && !rolle()) return;
  try{ history.replaceState(null, "", location.pathname); }catch(e){}
  const nr = codeVonUid(id);
  if(!stueckNr(nr) && rolle() && rolle() !== "sportler"){ codeAltSuchen([nr]).then(n => ticketFuerTeil(n || nr)); return; }
  ticketFuerTeil(nr);
}
function ticketFuerTeil(nr){
  const s = stueckNr(nr);
  if(rolle() === "sportler"){ spProblemForm("stueck:" + nr); return; }
  if(!darf("arbeiten")){ toast("Tickets legen Werkstatt und Trainer an.", true); return; }
  if(!s){ toast("Dieses Teil gibt es am Standort " + (GERAET.standortName || "") + " nicht. Gehört es zu einem anderen Standort, erst dorthin wechseln.", true); return; }
  const t = stueckTicket(nr);
  if(!t){ A.ticketStueck(nr); return; }
  // Schon gemeldet: nicht versehentlich ein zweites Ticket anlegen
  modal('<h3>' + esc(stueckText(nr)) + '</h3><p>Dafür gibt es schon ein offenes Ticket: <strong>' + esc(t.problem) + '</strong></p>' +
    '<div style="display:grid;gap:8px"><button class="btn primary" data-a="nfcTicketAuf" data-x="' + t.id + '">Ticket ' + tnr(t.id) + ' öffnen</button>' +
    '<button class="btn" data-a="ticketStueck" data-x="' + esc(nr) + '">Neues Ticket anlegen</button>' +
    '<button class="btn" data-a="modalZu">Schließen</button></div>');
}

Object.assign(A, {
  nfcTeil: x => { const s = stueckNr(x); if(s && s.uid && nfcDa()) nfcSchreiben(stueckText(x), teilLink(s)); },
  nfcNochmal: () => { if(nfcLetzt) nfcSchreiben(nfcLetzt.titel, nfcLetzt.link, nfcLetzt.opt); },
  nfcTicketAuf: x => { modalZu(); A.zumTicket(x); }
});
