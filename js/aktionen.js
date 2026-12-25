/* js/aktionen.js — Aktionen: Klick-Aktionen (A) und Eingabe-Aktionen (C), verteilt über
   data-a / data-x bzw. data-c. Weitere Aktionen hängt js/konto.js an.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

/* ---------------------------------------------------------------
   Aktionen
----------------------------------------------------------------*/
/** Vor dem Buchen: reicht der Bestand am Ort? Sonst nachfragen. true = weitermachen. */
function genugDa(code, ort, menge){
  if(istLeistung(code)) return true;
  const b = bestand(code); if(!b) return true;
  const physisch = amOrt(b, ort), res = istKoffer(ort) ? 0 : reserviertAm(code, ort, null);
  const frei = physisch - res;
  if(menge <= frei) return true;
  const folge = menge > physisch ? "Der Bestand wird dann negativ." : "Damit fehlen sie später bei den Tickets, für die sie reserviert sind.";
  return confirm("In " + ort + " sind nur " + zahl(Math.max(frei, 0)) + " " + b.einheit + " frei" +
                 (res ? " (" + zahl(res) + " reserviert)" : "") +
                 ". Trotzdem " + zahl(menge) + " buchen? " + folge);
}
function neuMaterial(code){
  const da = neu.pos.find(p => p.code && p.code === code);
  if(da){ da.menge = num(da.menge) + 1; render(); toast((artikel(code)||{}).name + " — jetzt " + zahl(da.menge) + "×"); return; }
  neu.pos.push({ code, menge:1 }); render();
}
/** Steht im Feld „Schritt ohne Material“ noch etwas, das nicht mit + übernommen wurde? Dann als Schritt eintragen. */
function neuSchrittUebernehmen(){
  const t = wert("nSchritt"), m = wert("nSchrittMin"); if(!t) return false;
  neu.pos.push({ titel:t, menge:1, dauer_min: m ? Math.max(0, Math.round(Number(m.replace(",", ".")) || 0)) : null });
  render(); return true;
}
/** Schritte im Ticket ändern (ab 1.0.4). Besteht die Beschreibung nur aus den Schritten, zieht sie mit;
    ein eigener Text bleibt unberührt. nachher = Liste der Schritte nach der Änderung. */
async function mitBeschreibung(t, nachher, fn){
  const text = t && nurSchritte(t) ? schritteText(nachher) : "";
  const r = await fn();
  // Der Schritt ist gespeichert; klappt nur der Text nicht, bleibt die alte Beschreibung stehen.
  if(text && text !== t.problem){ try{ await aendern("ticket", "id=eq." + t.id, { problem:text }); }catch(e){} }
  return r;
}
/** Schritt aus einem Ticket nehmen (Beschreibung zieht mit) */
function schrittWeg(id){
  const p = (DB.positionen||[]).find(y => y.id === Number(id)), t = p && ticket(p.ticket_id);
  return mitBeschreibung(t, t ? schritte(t.id).filter(y => y !== p) : [], () => aendern("ticket_position", "id=eq." + id, { status:"storniert" }));
}
function reservieren(code){
  const t = ticket(view.ticket); if(!t) return;
  const da = positionen(t.id).find(p => p.code === code);
  const name = (artikel(code)||{}).name || code;   // nur offene Schritte zählen hoch
  aktion(() => da ? aendern("ticket_position", "id=eq." + da.id, { menge:num(da.menge) + 1 })
                  : mitBeschreibung(t, schritte(t.id).concat({ code }), () => neuIn("ticket_position", { ticket_id:t.id, code, menge:1 })),
         () => {
           const tt = ticket(t.id);
           const menge = tt ? positionen(tt.id).filter(p => p.code === code).reduce((s, p) => s + num(p.menge), 0) : 1;
           return name + (menge > 1 ? " — jetzt " + zahl(menge) + "×" : "") +
                  (tt && zuBestellen(tt).indexOf(code) >= 0 ? " — fehlt, muss besorgt werden" :
                   tt && fehlend(tt).indexOf(code) >= 0 ? " — fehlt, ist bestellt" : " reserviert");
         });
}
function tAendern(felder, meldung){
  const t = ticket(view.ticket); if(!t) return;
  aktion(() => aendern("ticket", "id=eq." + t.id, felder), meldung);
}

/** Alle Klick-Aktionen, verteilt über data-a / data-x. */
const A = {
  tab: x => {
    // Reiter erneut antippen führt zurück zur Übersicht dieses Reiters
    view.tab = x; view.ticket = null; view.suche = "";
    if(x === "tickets" && view.filter === "verlauf") view.filter = "offen";
    if(x === "raeder"){ view.rad = null; view.sitz = null; view.masse = false; }
    if(x === "mehr") view.mehr = null;
    if(x === "material"){ view.koffer = null; view.artikel = null; }
    if(x === "neu" && !neu) neuStart();
    render(); window.scrollTo(0,0);
  },
  filter: x => { if(x === "verlauf" || view.filter === "verlauf") view.suche = ""; view.filter = x; render(); window.scrollTo(0,0); },
  verlaufArt: x => { verlaufArt = x; render(); },
  verlaufMehr: () => ladeTicketVerlauf(true),
  verlaufNeu: () => { ticketVerlauf = undefined; render(); },
  verlaufTicket: x => verlaufTicket(Number(x)),
  verlaufRad: x => { modalZu(); view.tab = "raeder"; view.rad = x; view.sitz = null; view.suche = ""; render(); window.scrollTo(0,0); },
  mat: x => { view.mat = x; view.koffer = null; view.artikel = null; view.suche = ""; render(); window.scrollTo(0,0); },
  matFilter: x => {
    // Wechsel zwischen Werkstattmaterial und dem übrigen Lager: Kategorie-Filter zurücksetzen
    if((x === "werkstatt") !== (view.matFilter === "werkstatt")){ view.lKat = ""; view.lUk = ""; }
    view.matFilter = x; render();
  },
  kofferAuf: x => { modalZu(); view.tab = "material"; view.mat = "lager"; view.artikel = null; view.koffer = x; view.suche = ""; render(); window.scrollTo(0,0); },
  kofferZu: () => { view.koffer = null; render(); window.scrollTo(0,0); },
  /* Artikel-Seite und Filter-Bereich (ab 21.14.0) */
  artikelZu: () => { view.artikel = null; render(); },
  lFilterAuf: () => { view.lFilterAuf = !view.lFilterAuf; render(); },
  lFilterWeg: () => { view.matFilter = "alle"; view.lKat = ""; view.lUk = ""; view.lGt = ""; view.lMk = {}; sortSetzen("l", "standard"); render(); },
  rFilterAuf: () => { view.rFilterAuf = !view.rFilterAuf; render(); },
  rFilterWeg: () => { view.rTyp = ""; view.rOrt = undefined; view.radMk = {}; sortSetzen("rad", "standard"); radFilterMerken(); render(); },
  radGrKlapp: x => { const l = radGrZu(), i = l.indexOf(x); if(i >= 0) l.splice(i, 1); else l.push(x); try{ localStorage.setItem("wRadGrZu", JSON.stringify(l)); }catch(e){} render(); },
  datenschutz: () => datenschutzZeigen(),
  hilfe: () => hilfeZeigen(),
  impressum: () => impressumZeigen(),
  spendeSpaeter: () => { try{ localStorage.setItem("wSpendeSpaeter", String(Date.now() + 30 * 864e5)); }catch(e){} render(); },
  ortFilter: x => { view.lOrt = view.lOrt === x ? "" : x; view.suche = ""; render(); },
  ortBearbeiten: x => formLagerort(x ? Number(x) : null),
  ortArt: x => { ortArtWahl = x; document.querySelectorAll('[data-a="ortArt"]').forEach(b => b.setAttribute("aria-pressed", String(b.dataset.x === x))); },
  ortSpeichern: x => {
    const name = (wert("oName") || "").trim();
    if(!name){ toast("Name fehlt.", true); return; }
    if(/\|/.test(name)){ toast("Der Strich | ist im Namen nicht möglich.", true); return; }
    if(!x){ aktion(() => rpc("lagerort_anlegen", { p_name:name, p_art:ortArtWahl }), name + " angelegt"); return; }
    const o = (DB.lagerorte||[]).find(z => z.id === Number(x)); if(!o) return;
    const e = $("oAktiv"), aktiv = e ? e.checked : o.aktiv;
    aktion(() => rpc("lagerort_aendern", { p_id:o.id, p_name:name !== o.name ? name : null, p_art:ortArtWahl !== o.art ? ortArtWahl : null,
                                           p_aktiv:aktiv !== o.aktiv ? aktiv : null }), "Gespeichert");
  },
  ortAusZeigen: () => { view.ortAus = !view.ortAus; render(); },
  /* Bekleidung */
  kleidungAuf: x => { view.tab = "material"; view.mat = "kleidung"; view.kOrt = x; view.suche = ""; render(); window.scrollTo(0,0); },
  kOrt: x => { view.kOrt = x; render(); },
  grVorlage: x => { const e = $("aGroessen"), v = GROESSEN_VORLAGEN[Number(x)]; if(e && v) e.value = v[1]; grBestandFelder(); },
  /* Artikelformular: Werkstatt oder Bekleidung (ab 17.1.0) */
  aZweck: x => {
    artZweck = x === "kleidung" ? "kleidung" : "werkstatt";
    document.querySelectorAll('#modal [data-a="aZweck"]').forEach(b => b.setAttribute("aria-pressed", String(b.dataset.x === artZweck)));
    // Bekleidung ist immer Art „Stück“ (Codegruppe 1xx)
    const art = $("aArt");
    if(artZweck === "kleidung" && art && art.value !== "Stück"){ art.value = "Stück"; C.artGruppe("Stück"); }
    artikelSichtbar();
  },
  grZugang: x => formGroessen(x, "zugang"),
  grZaehlen: x => formGroessen(x, "zaehlen"),
  grSpeichern: () => {
    const f = grForm; if(!f) return;
    const ort = wert("gOrt") || f.ort, werte = [];
    let falsch = false;
    document.querySelectorAll("#modal [data-gr]").forEach(e => {
      const t = String(e.value).trim(); if(t === "") return;
      const n = Number(t.replace(",", "."));
      if(isNaN(n) || n < 0) falsch = true; else werte.push({ gr:e.dataset.gr, n });
    });
    if(falsch){ toast("Ungültige Zahl.", true); return; }
    if(f.art === "zugang"){
      const z = werte.filter(w => w.n > 0);
      if(!z.length){ toast("Keine Menge eingetragen.", true); return; }
      if(z.some(w => !w.gr)){ toast("Zugang nur mit Größe.", true); return; }
      const notiz = wert("gNotiz") || null, summe = z.reduce((m, w) => m + w.n, 0);
      aktion(() => neuIn("buchung", z.map(w => ({ art:"zugang", code:f.code, groesse:w.gr, menge:w.n, ort, notiz, bearbeiter:bearbeiter || null }))),
             "Zugang gebucht · " + zahl(summe) + " in " + ort);
    } else {
      if(!werte.length){ toast("Nichts gezählt.", true); return; }
      aktion(() => rpc("kleidung_zaehlen", { p_code:f.code, p_ort:ort, p_zaehlung:werte.map(w => ({ groesse:w.gr || null, gezaehlt:w.n })) }),
             n => n ? n + (n === 1 ? " Größe korrigiert" : " Größen korrigiert") : "Stimmt bereits");
    }
  },
  leihNeu: () => leihStart(null, ""),
  leihGr: x => {
    const l = leih; if(!l || !l.code) return;
    const p = l.posten.find(z => z.code === l.code && z.gr === x);
    if(p) p.menge += 1; else l.posten.push({ code:l.code, gr:x, menge:1 });
    leihZeichnen();
  },
  leihWeg: x => { if(leih){ leih.posten.splice(Number(x), 1); leihZeichnen(); } },
  leihBuchen: () => {
    const l = leih; if(!l) return;
    if(!l.sportler){ toast("Bitte Sportler wählen.", true); return; }
    if(!l.posten.length){ toast("Noch kein Teil gewählt.", true); return; }
    const knapp = [];
    const sum = {};
    l.posten.forEach(p => { const k = p.code + "|" + p.gr; sum[k] = (sum[k] || 0) + p.menge; });
    Object.keys(sum).forEach(k => { const [c, g] = [k.slice(0, k.lastIndexOf("|")), k.slice(k.lastIndexOf("|") + 1)];
      const da = hatGroessen(c) ? amOrtGr(c, l.ort, g) : amOrt({ code:c }, l.ort);
      if(sum[k] > da) knapp.push(((artikel(c) || {}).name || c) + " " + grName(g) + " (da: " + zahl(da) + ")"); });
    if(knapp.length && !confirm("Nicht genug im Lager:\n• " + knapp.join("\n• ") + "\n\nTrotzdem ausleihen? Der Bestand wird dann negativ.")) return;
    const n = l.posten.reduce((m, p) => m + p.menge, 0), name = sportlerName(Number(l.sportler));
    aktion(() => rpc("kleidung_ausleihen", { p_sportler:Number(l.sportler), p_ort:l.ort,
                                              p_posten:l.posten.map(p => ({ code:p.code, groesse:p.gr || null, menge:p.menge })), p_notiz:l.notiz || null }),
           zahl(n) + (n === 1 ? " Teil" : " Teile") + " an " + name + " ausgeliehen").then(r => { if(r !== undefined) leih = null; });
  },
  rueckNeu: x => rueckStart(x ? Number(x) : null),
  rueckBuchen: () => {
    const r = rueck; if(!r || !r.sportler) return;
    const l = ausgeliehenVon(Number(r.sportler)), posten = [];
    let falsch = false;
    document.querySelectorAll("#modal [data-rueck]").forEach(e => {
      const z = l[Number(e.dataset.rueck)], n = Number(String(e.value).replace(",", "."));
      if(!z) return;
      if(isNaN(n) || n < 0 || n > num(z.menge)) falsch = true;
      else if(n > 0) posten.push({ code:z.code, groesse:z.groesse || null, menge:n });
    });
    if(falsch){ toast("Menge prüfen — höchstens so viel, wie ausgeliehen ist.", true); return; }
    if(!posten.length){ toast("Nichts zurückzubuchen.", true); return; }
    const ort = wert("rOrt") || r.ort, n = posten.reduce((m, p) => m + p.menge, 0);
    aktion(() => rpc("kleidung_rueckgabe", { p_sportler:Number(r.sportler), p_ort:ort, p_posten:posten }),
           zahl(n) + (n === 1 ? " Teil" : " Teile") + " zurück in " + ort);
  },
  ortLoeschen: x => {
    const o = (DB.lagerorte||[]).find(z => z.id === Number(x)); if(!o) return;
    // Liegt dort etwas, gibt es Buchungen — dann geht nur Deaktivieren (nach dem Leerräumen)
    const da = (DB.bestand||[]).filter(b => amOrt(b, o.name) !== 0).map(b => b.name);
    const st = (DB.stueck||[]).filter(s => s.ort === o.name).map(s => s.nummer);
    if(da.length || st.length){
      alert(o.name + " lässt sich nicht löschen: Dort " + (da.length ? "liegt " + da.slice(0, 3).join(", ") + (da.length > 3 ? " u. a." : "") : "") +
            (da.length && st.length ? " und " : "") + (st.length ? "liegen Ausrüstungsteile (" + st.slice(0, 3).join(", ") + ")" : "") +
            ".\n\nGebuchte Orte bleiben für die Buchungsgeschichte erhalten. Zum Aufräumen: Bestand umbuchen oder per Inventur auf 0 setzen, Ausrüstungsteile umlagern, dann „aktiv“ ausschalten — der Ort verschwindet aus allen Listen.");
      return;
    }
    if(!confirm(o.name + " löschen?" + (o.art === "koffer" ? " Packliste und Termin-Zuordnung gehen mit." : ""))) return;
    aktion(() => rpc("lagerort_loeschen", { p_id:o.id }), o.name + " gelöscht");
  },
  ortHoch: x => {
    // nur unter den aktiven Orten tauschen (so wie sie angezeigt werden), deaktivierte hinten anhängen
    const l = lagerorte(), i = l.findIndex(o => o.id === Number(x));
    if(i <= 0) return;
    const ids = l.map(o => o.id); [ids[i - 1], ids[i]] = [ids[i], ids[i - 1]];
    lagerorte(true).filter(o => !o.aktiv).forEach(o => ids.push(o.id));
    aktion(() => rpc("lagerorte_sortieren", { p_ids:ids }));
  },
  rt: x => { view.rt = x; view.suche = ""; render(); },
  radAuf: x => { modalZu(); view.tab = "raeder"; view.rad = x; view.sitz = null; view.ticket = null; view.suche = ""; render(); window.scrollTo(0,0); },
  radZu: () => { view.rad = null; view.sitz = null; view.suche = massZurueck(); render(); window.scrollTo(0,0); },
  geheMehr: x => { if(x === "standorte") standorteCache = undefined; if(x === "werkstaetten") orgsCache = undefined; if(x === "verbrauch") verbrauchCache = undefined; if(x === "vorgaben"){ vorgabenCache = undefined; view.vgMk = null; } if(x === "tags") view.ukKat = null; if(x === "konten" || x === "sportler") kontenCache = undefined; if(x === "organisation") orgCache = undefined; if(x === "protokoll") protCache = null; if(x === "partner"){ partnerCache = undefined; leihStand = 0; } if(x === "sportler") wkKonten = undefined; if(x === "benachrichtigungen") pushCache = undefined; view.tab = "mehr"; view.mehr = x; view.suche = ""; render(); window.scrollTo(0,0); },
  mehrZu: () => { view.mehr = null; view.ukKat = null; render(); window.scrollTo(0,0); },
  ticketRad: x => { modalZu(); ticketFuerRad(x); },
  ticketStueck: x => { modalZu(); neuStart(); view.tab = "neu"; view.ticket = null; neuStueckWaehlen(x); window.scrollTo(0,0); },
  // Vom Rad aus geöffnet: „← Rad“ über der Teile-Liste führt zurück (ab 22.27.2)
  teilZeigen: x => { modalZu(); view.teilVon = view.tab === "raeder" && view.rad ? { nr:x, rad:view.rad, rt:view.rt } : null; view.tab = "raeder"; view.rt = "teile"; view.rad = null; view.invKat = ""; view.invUk = ""; view.suche = x; render(); window.scrollTo(0,0); },
  teilZuRad: () => { const v = view.teilVon; if(!v) return; view.teilVon = null; view.rt = v.rt; view.rad = v.rad; view.sitz = null; view.suche = ""; render(); window.scrollTo(0,0); },
  teilTausch: x => teilWahl(x),
  teilAb: x => {
    if(!confirm(stueckText(x) + " vom Rad nehmen? Es kommt in die Werkstatt.")) return;
    aktion(() => aendern("stueck", "nummer=eq." + encodeURIComponent(x), { ort:"Werkstatt", rad_id:null }), x + " abgenommen");
  },
  teilTauschOk: x => {
    const [alt, neuNr] = x.split("|"), rid = view.rad;
    aktion(async () => {
      if(alt) await aendern("stueck", "nummer=eq." + encodeURIComponent(alt), { ort:"Werkstatt", rad_id:null });
      await aendern("stueck", "nummer=eq." + encodeURIComponent(neuNr), { ort:"am Rad", rad_id:rid });
    }, alt ? alt + " → " + neuNr + " getauscht" : neuNr + " angebaut");
  },
  oeffnen: x => { view.tab = "tickets"; view.ticket = Number(x); render(); window.scrollTo(0,0); },
  zurueck: () => { view.ticket = null; render(); },
  navVerwerfen: () => navVerwerfen(),   // „Ticket verwerfen?“ nach Zurück-Taste (ab 21.13.1)
  modalZu: () => modalZu(),
  sicherOk: () => { if(sicherOkFn) sicherOkFn(); },   // Sicherheitsabfrage mit Wartezeit, js/core.js
  modalHintergrund: (x, el, ev) => { if(ev.target === el) modalZu(); },
  scan: x => scanStart(x),
  drucken: () => window.print(),

  /* Neues Ticket */
  nArt: x => { neu.art = x; render(); },
  nRadTypAuf: x => { neu.radTypOffen = neu.radTypOffen || {}; neu.radTypOffen[x] = !neu.radTypOffen[x]; const l = $("wahlListe"); if(l) l.innerHTML = wahlListe(); },
  nFahrbereit: x => { neu.fahrbereit = x === "ja"; render(); },
  nOrt: x => { neu.arbeitsort = x; render(); },
  nTermin: x => { Object.assign(neu, terminWert(x)); render(); },
  nMatWeg: x => { neu.pos.splice(Number(x), 1); render(); },
  nSchrittText: () => {
    if(!neuSchrittUebernehmen()){ toast("Was ist zu tun?", true); return; }
    const el = $("nSchritt"); if(el) el.focus();
  },
  anlegen: () => { neuSchrittUebernehmen(); ticketAnlegen(); },
  /* Ticket an den Zuständigen geben (ab 22.15.0) */
  nAnfrageJa: x => { modalZu(); ticketAnlegen(Number(x)); },
  nAnfrageNein: () => { modalZu(); ticketAnlegen(null); },
  anfrageStellen: () => {
    const t = ticket(view.ticket), k = Number(wert("tAnfrageAn")); if(!t || !k) return;
    aktion(() => rpc("ticket_anfragen", { p_ticket:t.id, p_konto:k }),
           k === aktivKonto ? "Übernommen" : "An " + (wkName(k) || "die Person") + " gegeben — muss noch annehmen");
  },
  anfrageJa: () => {
    const t = ticket(view.ticket); if(!t) return;
    glockeStand = 0;
    aktion(() => rpc("ticket_anfrage_antwort", { p_ticket:t.id, p_annehmen:true }), "Angenommen — " + tnr(t.id) + " ist bei dir in Arbeit");
  },
  anfrageNein: () => {
    const t = ticket(view.ticket); if(!t) return;
    const mir = anfrageAnMich(t);
    if(!confirm(mir ? "Anfrage ablehnen? Das Ticket bleibt offen, und wer gefragt hat, sieht das." : "Anfrage zurückziehen?")) return;
    glockeStand = 0;
    aktion(() => rpc("ticket_anfrage_antwort", { p_ticket:t.id, p_annehmen:false }), mir ? "Abgelehnt — das Ticket bleibt offen" : "Anfrage zurückgezogen");
  },

  /* Ticket-Detail */
  tTermin: x => { const w = terminWert(x); tAendern(w, "Termin geändert"); },
  tFahrbereit: x => tAendern({ fahrbereit: x === "ja" }),
  pruefen: x => {
    const s = (DB.stueck||[]).find(y => y.nummer === x);
    aktion(() => aendern("stueck", "nummer=eq." + encodeURIComponent(x), { zustand: s.zustand === "frei" ? "zu prüfen" : "frei" }));
  },
  posWeg: x => aktion(() => schrittWeg(x), "Schritt entfernt"),
  schrittText: () => {
    const t = ticket(view.ticket); if(!t) return;
    const titel = wert("tSchritt"), m = wert("tSchrittMin");
    if(!titel){ toast("Was ist zu tun?", true); return; }
    aktion(() => mitBeschreibung(t, schritte(t.id).concat({ titel }), () =>
      neuIn("ticket_position", { ticket_id:t.id, titel, menge:1, dauer_min: m ? Math.max(0, Math.round(Number(m.replace(",", ".")) || 0)) : null })), "Schritt hinzugefügt");
  },
  schrittAb: x => {
    const p = (DB.positionen||[]).find(y => y.id === Number(x)); if(!p) return;
    const t = ticket(p.ticket_id); if(!t) return;
    if(p.code && fehlend(t).indexOf(p.code) >= 0 &&
       !confirm(schrittName(p) + " ist nicht genug da. Trotzdem abhaken? Der Bestand wird dann negativ.")) return;
    aktion(() => rpc("position_erledigen", { p_position:p.id, p_bearbeiter:bearbeiter || null }),
           b => schrittName(p) + " erledigt" + (num(b) ? " · " + eur(b) + " gebucht" : ""))
      .then(b => {
        if(b === undefined) return;
        const tt = ticket(t.id);
        if(tt && !positionen(tt.id).length && schritte(tt.id).length)
          modal('<h3>Alle Schritte erledigt</h3><p class="sub" style="margin-top:-6px">Ticket jetzt schließen?</p><div style="display:grid;gap:8px">' +
                '<button class="btn primary" data-a="erledigt">Ticket schließen</button><button class="btn" data-a="modalZu">Noch offen lassen</button></div>');
      });
  },
  schrittZurueck: x => {
    const p = (DB.positionen||[]).find(y => y.id === Number(x)); if(!p) return;
    if(!confirm(schrittName(p) + " wieder öffnen?" + (p.status === "gebucht" ? " Die Buchung wird storniert." : ""))) return;
    aktion(() => rpc("position_zuruecknehmen", { p_position:p.id, p_bearbeiter:bearbeiter || null }), schrittName(p) + " wieder offen");
  },
  // Beschreibung nachträglich ändern (ab 21.13.2), z. B. wenn bei der Arbeit mehr dazukommt
  problemAendern: () => {
    const t = ticket(view.ticket); if(!t) return;
    modal('<h3 style="margin:0 0 8px">Beschreibung ändern</h3>' +
          '<textarea id="tProblemNeu" rows="4" style="width:100%">' + esc(t.problem) + '</textarea>' +
          '<p class="sub" style="margin:6px 0 0">Die erste Zeile erscheint in der Morgen-Nachricht, offene Schritte werden dort zusätzlich genannt.</p>' +
          '<div class="row wrapr" style="gap:8px;margin-top:12px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
          '<button class="btn primary" data-a="problemSpeichern">Speichern</button></div>');
    const f = $("tProblemNeu"); if(f){ f.focus(); f.setSelectionRange(f.value.length, f.value.length); }
  },
  problemSpeichern: () => {
    const t = ticket(view.ticket), f = $("tProblemNeu"); if(!t || !f) return;
    const v = f.value.trim() || schritteText(schritte(t.id));   // leer: Arbeitsschritte als Beschreibung (ab 1.0.4)
    if(!v){ toast("Bitte kurz beschreiben, was zu tun ist.", true); return; }
    modalZu();
    if(v === t.problem) return;
    tAendern({ problem:v }, "Beschreibung geändert");
  },
  annehmen: () => tAendern({ status:"angenommen", uebernommen_von:bearbeiter || null }, "Übernommen"),
  bestaetigen: () => {   // ab 21.13.0: vom Sportler gemeldetes Ticket
    const t = ticket(view.ticket); if(!t) return;
    aktion(() => rpc("ticket_bestaetigen", { p_ticket:t.id }), "Bestätigt — " + tnr(t.id) + " ist jetzt fest eingeplant");
  },
  erledigt: () => {
    modalZu();
    const t = ticket(view.ticket); if(!t) return;
    const f = fehlend(t);
    if(f.length && !confirm("Es fehlt noch Material (" + f.map(c => (artikel(c)||{}).name || c).join(", ") + "). Trotzdem abschließen? Der Bestand wird dann negativ.")) return;
    aktion(() => rpc("ticket_abschliessen", { p_ticket:t.id, p_bearbeiter:bearbeiter || null }), s => { view.ticket = null; return "Ticket erledigt" + (num(s) ? " · " + eur(s) + " gebucht" : "") + " · steht jetzt im Verlauf" + anhAbnehmenText(t); })
      .then(() => { if(!ticket(t.id)){ view.ticket = null; render(); } });
  },
  stornieren: () => {
    if(!confirm("Ticket stornieren? Offene Schritte werden freigegeben" + (schritte(view.ticket).some(p => p.status === "gebucht") ? ", abgehaktes Material bleibt gebucht." : "."))) return;
    const id = view.ticket;
    aktion(() => rpc("ticket_stornieren", { p_ticket:id, p_bearbeiter:bearbeiter || null }), "Storniert · steht im Verlauf" + anhAbnehmenText(ticket(id))).then(() => { if(!ticket(id)){ view.ticket = null; render(); } });
  },

  // Ab 22.17.0: Ticket an einem geliehenen Rad an den Eigentümer abgeben
  anEigentuemer: () => {
    const t = ticket(view.ticket), L = t && rad(t.rad_id) && rad(t.rad_id).leihe; if(!L) return;
    modal('<h3>An ' + esc(L.partner_name) + ' abgeben?</h3><p class="sub">Die Werkstatt des Eigentümers bekommt ein neues Ticket mit derselben Beschreibung' +
          ' (ist dort jemand für das Rad zuständig, wird er gefragt). Euer Ticket wird storniert, reservierte Teile werden frei.</p>' +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="anEigentuemerOk">Abgeben</button></div>');
  },
  anEigentuemerOk: () => {
    const id = view.ticket;
    modalZu();
    aktion(async () => { const n = await rpc("ticket_an_eigentuemer", { p_ticket:id }); leihNeuLaden(); return n; },
           n => "Abgegeben · beim Eigentümer als " + tnr(n)).then(() => { if(!ticket(id)){ view.ticket = null; render(); } });
  },

  /* Lager */
  artikelMenue: x => artikelMenue(x),
  formZugang: x => formZugang(x),
  formAusgabe: x => formAusgabe(x),
  formInventur: x => formInventur(x),
  // Inventur nebenbei (ab 22.14.0, js/lager.js)
  invNbOk: x => {
    const i = x.indexOf("|"), c = x.slice(0, i), o = x.slice(i + 1), b = bestand(c);
    view.invFrage = null;
    aktion(() => rpc("inventur", { p_code:c, p_ort:o, p_gezaehlt:num(amOrt(b, o)), p_bearbeiter:bearbeiter || null }),
           d => d == 0 ? "Danke, als gezählt vermerkt" : "Korrigiert um " + (d > 0 ? "+" : "") + zahl(d));
  },
  invNbZaehlen: x => { const i = x.indexOf("|"); view.invFrage = null; render(); formInventur(x.slice(0, i), x.slice(i + 1)); },
  invNbSpaeter: x => {
    const sp = invNebenbeiSpaeter(), jetzt = Date.now();
    Object.keys(sp).forEach(k => { if(sp[k] < jetzt) delete sp[k]; });
    sp[x] = jetzt + 7 * 86400000;
    try{ localStorage.setItem("wInvSpaeter", JSON.stringify(sp)); }catch(e){}
    view.invFrage = null; render();
  },
  /* Räder: Mehrfachauswahl (ab 22.14.0, js/verwaltung.js) */
  radWahlStart: () => { view.radWahl = []; render(); },
  radWahlEnde: () => { view.radWahl = null; render(); },
  radWahlUm: x => { const l = view.radWahl || [], i = l.indexOf(x); if(i >= 0) l.splice(i, 1); else l.push(x); view.radWahl = l; render(); },
  radWahlAlle: () => { const l = view.radWahl || []; radWahlSichtbar.forEach(id => { if(l.indexOf(id) < 0) l.push(id); }); view.radWahl = l; render(); },
  radWahlKeine: () => { view.radWahl = []; render(); },
  radWahlCheck: () => radWahlCheckForm(),
  radWahlCheckOk: () => {
    const l = radWahlGewaehlt(), t = wert("rwText");
    if(!t){ toast("Bitte eintragen, was zu tun ist.", true); return; }
    const id = neueId();
    aktion(() => rpc("tickets_fuer_raeder", { p_raeder:l, p_problem:t, p_fahrbereit:wert("rwFaehrt") !== "0", p_soll_fertig:wert("rwSoll") || null, p_client_id:id }),
           ids => (ids || []).length + ((ids || []).length === 1 ? " Ticket" : " Tickets") + " angelegt")
      .then(r => { if(r !== undefined){ view.radWahl = null; render(); } });
  },
  radWahlLeihen: () => {
    const l = radWahlGewaehlt().filter(id => { const r = rad(id); return r && r.aktiv && !r.leihe; });
    if(!l.length){ toast("Keins der gewählten Räder lässt sich verleihen (schon verliehen oder geliehen).", true); return; }
    leihForm(l[0], l.slice(1));
  },
  radWahlZust: () => radWahlZustForm(),
  radWahlZustOk: () => {
    const l = radWahlGewaehlt(), v = wert("rwZust"), n = v ? Number(v) : null;
    const filter = "id=in.(" + l.map(id => encodeURIComponent('"' + id + '"')).join(",") + ")";
    aktion(() => aendern("rad", filter, { zustaendig_konto_id:n }), (n ? wkName(n) + " ist zuständig für " : "Zuständigkeit wie beim Sportler für ") + l.length + (l.length === 1 ? " Rad" : " Räder"));
  },
  radWahlEtiketten: () => { const l = radWahlGewaehlt().map(rad).filter(Boolean); etikettDialog(l.map(etikettRad), "QR-Etiketten · " + l.length + (l.length === 1 ? " Rad" : " Räder")); },
  invIntervallSpeichern: () => {
    const t = Number(wert("invTage"));
    aktion(() => rpc("inventur_intervall_setzen", { p_tage:t }), t ? "Inventur nebenbei: alle " + t + " Tage" : "Inventur nebenbei ausgeschaltet");
  },
  formEntnahme: x => formEntnahme(x),
  entnahmeBuchen: x => {
    const m = zahlOderNull("fMenge"), gr = hatGroessen(x) ? wert("fGr") : "";
    if(!m || m <= 0){ toast("Menge fehlt.", true); return; }
    if(hatGroessen(x) && !gr){ toast("Bitte die Größe wählen.", true); return; }
    if(gr ? !genugDaGr(x, wert("fOrt"), gr, m) : !genugDa(x, wert("fOrt"), m)) return;
    const a = artikel(x), p = { p_code:x, p_menge:m, p_ort:wert("fOrt"), p_notiz:wert("fNotiz") || null, p_bearbeiter:bearbeiter || null };
    if(gr) p.p_groesse = gr;
    aktion(() => rpc("material_ausgeben", p), "Entnahme gebucht · " + zahl(m) + " " + (a ? a.einheit : "") + (gr ? " " + gr : ""));
  },
  wEntnahme: x => {
    // Mit Größen (ab 21.4.0): erst die Größe antippen
    if(hatGroessen(x)) return grWahl(x, HAUPT, "Eins entnehmen", gr => {
      if(!genugDaGr(x, HAUPT, gr, 1)) return;
      const a = artikel(x);
      aktion(() => rpc("material_ausgeben", { p_code:x, p_menge:1, p_ort:HAUPT, p_bearbeiter:bearbeiter || null, p_groesse:gr }),
             () => "−1 " + (a ? a.name : x) + " " + gr + " · noch " + zahl(amOrtGr(x, HAUPT, gr)));
    });
    if(!genugDa(x, "Werkstatt", 1)) return;
    const a = artikel(x);
    aktion(() => rpc("material_ausgeben", { p_code:x, p_menge:1, p_ort:"Werkstatt", p_bearbeiter:bearbeiter || null }),
           () => { const b = bestand(x); return "−1 " + (a ? a.name : x) + " · noch " + zahl(b ? amOrt(b, HAUPT) : 0) + " " + (a ? a.einheit : ""); });
  },
  zugangBuchen: x => {
    const m = zahlOderNull("fMenge");
    if(!m || m <= 0){ toast("Menge fehlt.", true); return; }
    aktion(() => neuIn("buchung", { art:"zugang", code:x, menge:m, ort:wert("fOrt"), notiz:wert("fNotiz") || null, bearbeiter:bearbeiter || null }), "Zugang gebucht");
  },
  ausgabeBuchen: x => {
    const m = zahlOderNull("fMenge"), s = wert("fSportler");
    if(!s){ toast("Bitte Sportler wählen.", true); return; }
    if(!m || m <= 0){ toast("Menge fehlt.", true); return; }
    if(!genugDa(x, wert("fOrt"), m)) return;
    aktion(() => rpc("material_ausgeben", { p_code:x, p_menge:m, p_ort:wert("fOrt"), p_sportler:Number(s), p_notiz:wert("fNotiz") || null, p_bearbeiter:bearbeiter || null }),
           b => "Gebucht · " + eur(b));
  },
  inventurBuchen: x => {
    const m = zahlOderNull("fMenge");
    if(m === null || m < 0){ toast("Gezählte Menge fehlt.", true); return; }
    aktion(() => rpc("inventur", { p_code:x, p_ort:wert("fOrt"), p_gezaehlt:m, p_bearbeiter:bearbeiter || null }), d => d == 0 ? "Stimmt bereits" : "Korrigiert um " + (d > 0 ? "+" : "") + zahl(d));
  },

  /* Koffer */
  /* Position aus der Packliste nehmen (ab 21.6.0 mit eigenem Knopf, auch für Trainer/Mechaniker).
     Liegt noch etwas davon im Koffer, erst zurückbuchen — sonst wäre es dort unsichtbar. */
  kofferWeg: x => {
    const [c, o] = x.split("|"), k = (DB.koffer||[]).find(y => y.code === c && y.ort === o);
    if(!k) return;
    if(num(k.ist) !== 0){ toast("Im Koffer liegen noch " + zahl(k.ist) + " " + ((artikel(c) || {}).einheit || "") + " — erst mit „Menge…“ zurück in die Werkstatt buchen.", true); render(); return; }
    if(!confirm(k.name + " aus der Packliste von " + o + " nehmen?")){ render(); return; }
    aktion(() => loeschen("koffer_soll", "code=eq." + encodeURIComponent(c) + "&ort=eq." + encodeURIComponent(o)), "Aus der Packliste genommen");
  },
  kofferRein: x => {
    const [c, o] = x.split("|");
    if(hatGroessen(c)) return grWahl(c, "Werkstatt", "+1 in " + o, gr => { if(genugDaGr(c, "Werkstatt", gr, 1)) kofferUmbuchen(c, "Werkstatt", o, 1, gr + " eingepackt", gr); });
    if(!genugDa(c, "Werkstatt", 1)) return; aktion(() => rpc("umbuchen", { p_code:c, p_menge:1, p_von:"Werkstatt", p_nach:o, p_bearbeiter:bearbeiter || null }));
  },
  kofferRaus: x => {
    const [c, o] = x.split("|");
    if(hatGroessen(c)) return grWahl(c, o, "−1 aus " + o, gr => { if(genugDaGr(c, o, gr, 1)) kofferUmbuchen(c, o, "Werkstatt", 1, gr + " zurück in die Werkstatt", gr); });
    if(!genugDa(c, o, 1)) return; aktion(() => rpc("umbuchen", { p_code:c, p_menge:1, p_von:o, p_nach:"Werkstatt", p_bearbeiter:bearbeiter || null }));
  },
  grWahlOk: x => { const z = grWahlZiel; if(!z) return; const gr = z.l[Number(x)]; grWahlZiel = null; modalZu(); if(gr != null) z.cb(gr); },
  kofferMenge: x => { const [c, o] = x.split("|"); formKofferMenge(c, o); },
  kofferSollSpeichern: x => { const e = $("fSoll"); if(e && String(e.value).trim() !== "") C.kofferSoll(e.value, x); },   // Soll im Fenster (ab 22.2.2)
  kofferMengeRein: x => {
    const [c, o] = x.split("|"), m = zahlOderNull("fMenge"), gr = hatGroessen(c) ? wert("fGr") : "";
    if(!m || m <= 0){ toast("Menge fehlt.", true); return; }
    if(hatGroessen(c) && !gr){ toast("Bitte die Größe wählen.", true); return; }
    if(gr ? !genugDaGr(c, "Werkstatt", gr, m) : !genugDa(c, "Werkstatt", m)) return;
    kofferUmbuchen(c, "Werkstatt", o, m, zahl(m) + " " + ((artikel(c)||{}).einheit || "") + (gr ? " " + gr : "") + " eingepackt", gr);
  },
  kofferMengeRaus: x => {
    const [c, o] = x.split("|"), m = zahlOderNull("fMenge"), gr = hatGroessen(c) ? wert("fGr") : "";
    if(!m || m <= 0){ toast("Menge fehlt.", true); return; }
    if(hatGroessen(c) && !gr){ toast("Bitte die Größe wählen.", true); return; }
    if(gr ? !genugDaGr(c, o, gr, m) : !genugDa(c, o, m)) return;
    kofferUmbuchen(c, o, "Werkstatt", m, zahl(m) + " " + ((artikel(c)||{}).einheit || "") + (gr ? " " + gr : "") + " zurück in die Werkstatt", gr);
  },
  kofferAuffuellen: o => {
    const plan = [], knapp = [];
    const mitGr = [];   // Artikel mit Größen: einzeln einpacken, dort die Größe wählen (ab 21.4.0)
    (DB.koffer||[]).filter(k => k.ort === o && num(k.fehlt) > 0).forEach(k => {
      if(hatGroessen(k.code)){ mitGr.push(k.name); return; }
      const b = bestand(k.code), frei = istLeistung(k.code) || !b ? num(k.fehlt) : Math.max(greifbar(k.code, HAUPT, null), 0);
      const m = Math.min(num(k.fehlt), frei);
      if(m > 0) plan.push({ code:k.code, menge:m });
      if(m < num(k.fehlt)) knapp.push(k.name + " (" + zahl(m) + " von " + zahl(k.fehlt) + ")");
    });
    if(!plan.length){ toast(mitGr.length ? "Artikel mit Größen bitte einzeln einpacken (+1 oder „Menge…“): " + mitGr.join(", ") : "In der Werkstatt ist nichts davon frei.", true); return; }
    const text = "Einpacken in " + o + ":\n" + plan.map(p => "• " + zahl(p.menge) + " " + ((artikel(p.code)||{}).einheit || "") + " " + ((artikel(p.code)||{}).name || p.code)).join("\n") +
                 (knapp.length ? "\n\nNicht genug frei in der Werkstatt:\n" + knapp.map(t => "• " + t).join("\n") : "") +
                 (mitGr.length ? "\n\nMit Größen, bitte einzeln einpacken:\n" + mitGr.map(t => "• " + t).join("\n") : "") + "\n\nUmbuchen?";
    if(!confirm(text)) return;
    aktion(async () => {
      for(const p of plan) await rpc("umbuchen", { p_code:p.code, p_menge:p.menge, p_von:"Werkstatt", p_nach:o, p_bearbeiter:bearbeiter || null });
      return plan.length;
    }, n => n + (n === 1 ? " Position" : " Positionen") + " eingepackt" + (knapp.length ? " — " + knapp.length + " bleibt offen" : ""));
  },
  terminNeu: () => {
    if(!wert("tDatum") || !wert("tName")){ toast("Datum und Name fehlen.", true); return; }
    aktion(() => neuIn("termin", { datum:wert("tDatum"), name:wert("tName"), koffer:wert("tKoffer") || null }), "Termin eingetragen");
  },
  terminWeg: x => {
    const t = (DB.termine||[]).find(y => y.id === Number(x));
    if(!confirm((t ? t.name + " (" + deLang(t.datum) + ")" : "Termin") + " löschen?")) return;
    aktion(() => loeschen("termin", "id=eq." + x), "Termin gelöscht");
  },

  /* Inventar */
  stueckNeu: () => stueckForm(null),
  stueckBearbeiten: x => stueckForm(x),
  stueckSpeichern: x => {
    let kauf;
    try{ kauf = kaufWert("eKauf"); }catch(e){ toast(e.message, true); return; }
    const d = { typ:wert("eTyp"), marke:marke(wert("eMarke")), detail:wert("eDet") || null, seriennummer:wert("eSer") || null, kaufdatum:kauf, notiz:wert("eNotiz") || null };
    if($("eZu")){   // ab 21.11.0: Rad oder Sportler, nie beides
      const z = wert("eZu"), alt = x ? stueckNr(x) : null;
      if(z.indexOf("rad:") === 0) Object.assign(d, { rad_id:z.slice(4), ort:"am Rad", sportler_id:null });
      else {
        d.sportler_id = z.indexOf("sp:") === 0 ? Number(z.slice(3)) : null;
        if(alt && alt.rad_id) Object.assign(d, { rad_id:null, ort:orte()[0] || "Werkstatt" });   // vom Rad genommen → erster Lagerort
      }
    }
    try{ const mk = mkFormWert(); if(mk !== undefined) d.merkmale = mk; }catch(e){ toast(e.message, true); return; }
    const tags = ukFormWert();   // undefined = ohne Tag-Feld (Datenbank noch ohne Tags)
    const mitTags = tags === undefined ? d : Object.assign({}, d, { tags });   // für die Anlege-Funktionen
    const tagsSetzen = nummern => tags === undefined ? null : rpc("tags_setzen", { p_art:"stueck", p_schluessel:nummern, p_tags:tags });
    if(!d.typ){ toast("Typ fehlt.", true); return; }
    if(x){
      const vorher = nrReiheFalsch(stueckNr(x));
      aktion(async () => { await aendern("stueck", "nummer=eq." + encodeURIComponent(x), d); await tagsSetzen([x]); return true; }, "Gespeichert")
        .then(ok => {   // ab 22.7.0: Merkmal (z. B. Zähnezahl) geändert → Nummer in die neue Reihe?
          const r = ok ? nrReiheFalsch(stueckNr(x)) : "";
          if(r && r !== vorher && darf("arbeiten")) A.stueckNrNachziehen(x);
        });
      return;
    }
    if(nrForm && nrForm.modus === "auto"){
      const kp = nrKategoriePruefen(); if(!kp) return;
      const b = kp.b;
      const n = Number(wert("eAnzahl") || 1);
      if(!Number.isInteger(n) || n < 1 || n > 50){ toast("Anzahl: 1 bis 50.", true); return; }
      if(n === 1){
        aktion(async () => { await kp.anlegen(); return rpc("stueck_anlegen", { p_buchstabe:b, p_gruppe:Number(wert("nrGruppe")), p_daten:mitTags }); }, nr => nr + " angelegt")
          .then(nr => { if(nr) etikettDialog([etikettStueck(stueckNr(nr) || Object.assign({ nummer:nr }, d))], nr + " angelegt — Etikett drucken?"); });
        return;
      }
      d.seriennummer = null; mitTags.seriennummer = null;
      aktion(async () => { await kp.anlegen(); return rpc("stueck_serie_anlegen", { p_buchstabe:b, p_gruppe:Number(wert("nrGruppe")), p_daten:mitTags, p_anzahl:n }); },
             l => l.length + " Stück angelegt: " + l[0] + " bis " + l[l.length - 1])
        .then(l => { if(l && l.length) etikettDialog(l.map(nr => etikettStueck(stueckNr(nr) || Object.assign({ nummer:nr }, d))), l.length + " Stück angelegt — Etiketten drucken?"); });
      return;
    }
    if(Number(wert("eAnzahl") || 1) > 1){ toast("Mehrere Stück auf einmal nur mit automatischer Nummer.", true); return; }
    const nr = mitKuerzel(wert("nrEigenWert"));
    if(!nr){ toast("Nummer fehlt.", true); return; }
    if(!NUMMER_FORMAT.test(nr)){ toast("Nummer: nur Buchstaben, Ziffern und Bindestriche.", true); return; }
    if(nummerVergeben(nr) || rad(nr)){ toast(nr + " ist schon vergeben.", true); return; }
    aktion(async () => { await neuIn("stueck", Object.assign({ nummer:nr }, d)); await tagsSetzen([nr]); }, nr + " angelegt");
  },

  /* Verwaltung */
  sportlerNeu: x => {
    const n = wert("sName"); if(!n){ toast("Name fehlt.", true); return; }
    const kt = x === "kostentraeger";
    // Kostenträger (Verein, Verband …) werden meist nicht einzeln berechnet — umstellbar
    aktion(() => neuIn("sportler", kt ? { name:n, art:"kostentraeger" } : { name:n }), n + (kt ? " als Kostenträger" : "") + " angelegt");
  },
  sportlerArt: x => {
    const s = DB.sportler.find(y => y.id === Number(x)); if(!s) return;
    const zuKT = !istKT(s);
    if(zuKT && !confirm(s.name + " ist dann Kostenträger: fährt kein Rad, kein Zugang. Umstellen?")) return;
    aktion(() => aendern("sportler", "id=eq." + x, { art: zuKT ? "kostentraeger" : "sportler" }), s.name + (zuKT ? " ist jetzt Kostenträger" : " ist jetzt Sportler"));
  },
  sportlerEinst: x => sportlerEinstellungen(x),
  ktKuerzel: x => ktKuerzelForm(x),
  ktKuerzelOk: x => {
    const v = wert("ktKz").toUpperCase().replace(/\s+/g, "");
    if(v && !/^[A-Z]{2,4}$/.test(v)){ toast("Kürzel: 2–4 Buchstaben, z. B. DAS.", true); return; }
    if(v && ktListe().some(s => s.kuerzel === v && s.id !== Number(x))){ toast(v + " hat schon ein anderer Kostenträger.", true); return; }
    if(v && v === radVorlage()){ toast(v + " ist schon der feste Teil eurer eigenen Rad-Nummern.", true); return; }
    aktion(() => aendern("sportler", "id=eq." + x, { kuerzel: v || null }), v ? "Neue Räder bekommen " + v + "-Nummern" : "Keine eigene Nummernreihe mehr");
  },
  sportlerAbr: x => { const s = DB.sportler.find(y => y.id === Number(x)); aktion(() => aendern("sportler", "id=eq." + x, { abrechnen:!s.abrechnen })); },
  sportlerAktiv: x => { const s = DB.sportler.find(y => y.id === Number(x)); aktion(() => aendern("sportler", "id=eq." + x, { aktiv:!s.aktiv })); },
  radNeu: () => { radForm(null); vorschauNummer(); },
  radBearbeiten: x => radForm(x),
  radSpeichern: x => {
    const d = { bezeichnung:wert("rBez"), typ:wert("rTyp"), marke:marke(wert("rMarke")), rahmennummer:wert("rRahmen") || null,
                eigentuemer_id: formEig(), notiz:wert("rNotiz") || null, aktiv: wert("rAktiv") === "true" };
    if(!DB.raeder.length || "eigentuemer_fahrer" in DB.raeder[0]) d.eigentuemer_fahrer = wert("rEig") === "fahrer";   // ab 21.3.0
    if($("rGr")) d.groesse = wert("rGr") || null;    // altes Feld Größe: nur, solange noch etwas drinsteht
    if($("rOrt")) d.ort = wert("rOrt") || null;      // Lagerort (ab 21.0.0)
    if($("rZust")) d.zustaendig_konto_id = wert("rZust") ? Number(wert("rZust")) : null;   // ab 22.0.0
    if(!d.bezeichnung){ toast("Bezeichnung fehlt.", true); return; }
    try{ const mk = mkFormWert(); if(mk !== undefined) d.merkmale = mk; }catch(e){ toast(e.message, true); return; }
    if(x){
      // Neuer Eigentümer mit anderer Nummernreihe: die Nummer bleibt (Etiketten), nur Hinweis
      const r = rad(x), anders = r && radPraefix(r.typ, r.eigentuemer_id) !== radPraefix(d.typ, d.eigentuemer_id) && ohneKuerzel(x).indexOf(radPraefix(d.typ, d.eigentuemer_id)) !== 0;
      aktion(() => aendern("rad", "id=eq." + encodeURIComponent(x), d), anders ? "Gespeichert · Nummer bleibt " + x + " (ändern: bearbeiten → Erweitert → „Nummer ändern“)" : "Gespeichert");
      return;
    }
    if(nrForm && nrForm.modus === "auto"){
      aktion(() => rpc("rad_anlegen", { p_daten:d }), id => d.bezeichnung + " angelegt als " + id);
      return;
    }
    const id = radIdAusEingabe(wert("nrEigenWert"), d.typ, d.eigentuemer_id);
    if(!id){ toast(radVorlage() || ktKuerzel(d.eigentuemer_id) ? "Bitte die Nummer (Zahl) eintragen." : "Rad-ID fehlt.", true); return; }
    if(!NUMMER_FORMAT.test(id)){ toast("Rad-ID: nur Buchstaben, Ziffern und Bindestriche.", true); return; }
    if(rad(id) || nummerVergeben(id)){ toast(id + " ist schon vergeben.", true); return; }
    aktion(() => neuIn("rad", Object.assign({ id }, d)), d.bezeichnung + " angelegt");
  },
  artikelNeu: x => artikelForm(null, x),
  artikelBearbeiten: x => artikelForm(x),
  // Endgültig löschen (ab 21.7.0) — nur für Fehleingaben; die Datenbank lehnt ab, was schon an Sportlern, Tickets oder Rechnungen hängt
  artikelLoeschen: x => {
    const a = artikel(x);
    if(!a) return;
    const b = bestand(x), n = b && a.art !== "Pauschale" ? num(b.gesamt) : 0;
    sicherFrage(x + " löschen?", '<p style="margin:0 0 10px">' + esc(a.name) + '</p>' +
      (n ? '<p style="margin:0 0 10px"><strong>Im Lager sind noch ' + esc(zahl(n) + " " + a.einheit) + ' gebucht — die verschwinden mit.</strong></p>' : '') +
      '<p class="sub">Endgültig, nur für Fehleingaben: Lagerbuchungen, Bestellungen, Packlisten-Zeilen und Tags dieses Artikels gehen mit. ' +
      'Artikel, die es gab und die nicht mehr gebraucht werden, besser auf „inaktiv“ setzen.</p>',
      "Löschen", () => aktion(() => rpc("artikel_loeschen", { p_code:x }), a.name + " gelöscht"), true);
  },
  artikelSpeichern: x => {
    const kleid = artZweck === "kleidung";
    const d = { name:wert("aName"), einheit:wert("aEinheit") || "Stück", preis:zahlOderNull("aPreis") || 0, mindestbestand:zahlOderNull("aMin") || 0,
                lieferzeit_tage: !kleid && wert("aArt") === "Pauschale" ? 0 : Math.max(0, Math.round(zahlOderNull("aLz") || 0)), art:kleid ? "Stück" : wert("aArt"), verbraucht_code:wert("aVerb") || null,
                verbrauch_menge: zahlOderNull("aVerbM"), lieferant:wert("aLief") || null, bestellnummer:wert("aBest") || null,
                shop_link:wert("aLink") || null, packungsinhalt: zahlOderNull("aPack") > 0 ? zahlOderNull("aPack") : null, aktiv: wert("aAktiv") === "true",
                dauer_min: zahlOderNull("aDauer") == null ? null : Math.max(0, Math.round(zahlOderNull("aDauer"))) };
    // Bekleidung braucht Größen; Werkstattmaterial darf welche haben (ab 21.4.0), andere Artikel nicht
    let gr = null, mg = null;
    const wGr = !kleid && grFeldAn();
    if(kleid){
      gr = groessenLesen(wert("aGroessen"));
      if(gr === false) return;
      if(!gr){ toast("Bitte Größen eintragen (oder „One Size“).", true); return; }
    } else if(wGr){
      gr = groessenLesen(wert("aGroessen"));
      if(gr === false) return;
      if(gr){
        mg = {};
        let falsch = false;
        document.querySelectorAll("#modal [data-agm]").forEach(e => {
          const t = String(e.value).trim(); if(t === "" || gr.indexOf(e.dataset.agm) < 0) return;
          const n = Number(t.replace(",", "."));
          if(isNaN(n) || n < 0) falsch = true; else mg[e.dataset.agm] = n;
        });
        if(falsch){ toast("Mindestbestand: ungültige Zahl.", true); return; }
      }
      if(x && hatGroessen(x) && !gr && !confirm("Größen entfernen? Der Bestand wird dann nicht mehr je Größe geführt.")) return;
    } else if(x && hatGroessen(x) && !confirm("Als Werkstatt-Artikel speichern? Die Größen (" + groessen(x).join(", ") + ") werden entfernt.")) return;
    d.groessen = gr;
    if(grDa()) d.mindest_groesse = mg && Object.keys(mg).length ? mg : null;   // ab 21.4.0
    const grNeu = wGr && gr && x && !hatGroessen(x) && num((bestand(x) || {}).gesamt) !== 0;   // vorhandener Bestand ist noch ohne Größe
    if($("aMarke")) d.marke = marke(wert("aMarke"));   // ab 20.8.0; setzt den Marke-Tag
    try{ const mk = mkFormWert(); if(mk !== undefined) d.merkmale = mk; }catch(e){ toast(e.message, true); return; }
    const tags = ukFormWert();   // undefined = ohne Tag-Feld (Datenbank noch ohne Tags)
    const tagsSetzen = c => tags === undefined ? null : rpc("tags_setzen", { p_art:"artikel", p_schluessel:[c], p_tags:tags });
    if(!d.name){ toast("Bezeichnung fehlt.", true); return; }
    if(x){ aktion(async () => { await aendern("artikel", "code=eq." + encodeURIComponent(x), d); await tagsSetzen(x); },
                  grNeu ? "Gespeichert · Bestand bitte einmal je Größe zählen (Artikel → Inventur)" : "Gespeichert"); return; }
    // Anfangsbestand: wird direkt nach dem Anlegen als Zugang gebucht (nicht bei Pauschalen).
    // Bekleidung: je Größe ins gewählte Bekleidungslager.
    const startGr = [];
    let falsch = false;
    // Werkstattmaterial mit Größen (ab 21.4.0): Bestand jetzt je Größe aus der Größen-Tabelle
    if(wGr && gr) document.querySelectorAll("#modal [data-agj]").forEach(e => {
      const t = String(e.value).trim(); if(t === "") return;
      const n = Number(t.replace(",", "."));
      if(isNaN(n) || n < 0) falsch = true; else if(n > 0 && gr.indexOf(e.dataset.agj) >= 0) startGr.push({ gr:e.dataset.agj, n });
    });
    if(kleid) document.querySelectorAll("#modal [data-agr]").forEach(e => {
      const t = String(e.value).trim(); if(t === "") return;
      const n = Number(t.replace(",", "."));
      if(isNaN(n) || n < 0) falsch = true; else if(n > 0 && gr.indexOf(e.dataset.agr) >= 0) startGr.push({ gr:e.dataset.agr, n });
    });
    if(falsch){ toast("Bestand: ungültige Zahl.", true); return; }
    const mitGr = kleid || (wGr && gr);
    const start = mitGr ? startGr.reduce((m, w) => m + w.n, 0) : d.art === "Pauschale" ? 0 : (zahlOderNull("aBestand") || 0);
    if(start < 0){ toast("Bestand darf nicht negativ sein.", true); return; }
    const startOrt = (kleid ? wert("aKleidOrt") : wert("aBestandOrt")) || "Werkstatt";
    const mitBestand = async c => {
      if(mitGr && startGr.length) await neuIn("buchung", startGr.map(w => ({ art:"zugang", code:c, groesse:w.gr, menge:w.n, ort:startOrt, notiz:"Anfangsbestand", bearbeiter:bearbeiter || null })));
      else if(!mitGr && start > 0) await neuIn("buchung", { art:"zugang", code:c, menge:start, ort:startOrt, notiz:"Anfangsbestand", bearbeiter:bearbeiter || null });
      return c;
    };
    const meldung = c => c + " angelegt" + (start > 0 ? " · " + zahl(start) + " " + d.einheit + " in " + startOrt : "");
    const etikett = c => { if(c) etikettDialog([etikettArtikel(artikel(c) || Object.assign({ code:c }, d))], meldung(c) + " — Etikett drucken?", true); };
    if(nrForm && nrForm.modus === "auto"){
      const kp = nrKategoriePruefen(); if(!kp) return;
      const b = kp.b;
      aktion(async () => { await kp.anlegen(); return mitBestand(await rpc("artikel_anlegen", { p_buchstabe:b, p_gruppe:Number(wert("nrGruppe")), p_daten:tags === undefined ? d : Object.assign({}, d, { tags }) })); }, meldung).then(etikett);
      return;
    }
    const code = mitKuerzel(wert("nrEigenWert"));
    if(!/^[A-Z]{2,3}-[A-Z]{1,3}-[0-9]+$/.test(code)){ toast("Code im Format B-120.", true); return; }
    if(nummerVergeben(code)){ toast(code + " ist schon vergeben.", true); return; }
    aktion(async () => { await neuIn("artikel", Object.assign({ code }, d)); await tagsSetzen(code); return mitBestand(code); }, meldung).then(etikett);
  },
  rechnungErstellen: x => {
    if(!confirm("Rechnung für " + sportlerName(Number(x)) + " über alle offenen Posten erstellen?")) return;
    aktion(() => rpc("rechnung_erstellen", { p_sportler:Number(x) }), "Rechnung erstellt");   // Zeitraum: alles bis heute (Datenbankzeit)
  },
  rechnungZeigen: x => rechnungZeigen(Number(x)),
  rechnungDrucken: x => rechnungDrucken(Number(x)),
  rechnungStatus: x => {
    const r = DB.rechnungen.find(y => y.id === Number(x));
    if(r.status === "bezahlt" && !confirm(r.nummer + " wieder auf „offen“ setzen?")) return;
    aktion(() => aendern("rechnung", "id=eq." + x, { status: r.status === "offen" ? "bezahlt" : "offen" })); },
  export: x => exportiere(x),

  /* Neues Ticket: Rad oder Einzelstück */
  nWahlRad: x => { radImNeuen(x); neu.wahlSuche = ""; render(); },
  nWahlStueck: x => { if(!neu.rad && !neu.stuecke.length) neu.pickerOffen = true; neuStueckUmschalten(x); },
  nWahlSerie: x => {
    const l = x.split(","), alle = l.every(n => neu.stuecke.indexOf(n) >= 0);
    if(alle) neu.stuecke = neu.stuecke.filter(n => l.indexOf(n) < 0);
    else l.forEach(n => neuStueckWaehlen(n, true));
    neu.pickerOffen = true; render();
  },
  nRadWeg: () => { const alt = neu.rad; neu.rad = ""; neu.stuecke = neu.stuecke.filter(n => (stueckNr(n) || {}).rad_id !== alt); render(); },
  nPickerAuf: () => { neu.pickerOffen = true; neu.loseOffen = true; render(); },
  nPickerZu: () => { neu.pickerOffen = false; neu.wahlSuche = ""; render(); },
  nLoseAuf: () => { neu.loseOffen = !neu.loseOffen; const l = $("wahlListe"); if(l) l.innerHTML = wahlListe(); },
  nKatAuf: x => { neu.katOffen = neu.katOffen || {}; neu.katOffen[x] = !neu.katOffen[x]; const l = $("wahlListe"); if(l) l.innerHTML = wahlListe(); },
  nTeil: x => neuStueckUmschalten(x),

  /* Fotos */
  fotoZeigen: x => fotoZeigen(Number(x)),
  fotoLoeschen: x => {
    if(!confirm("Foto löschen?")) return;
    delete fotoCache[view.ticket];
    aktion(() => loeschen("foto", "id=eq." + Number(x)), "Foto gelöscht");
  },
  nFotoWeg: x => { neu.fotos = neu.fotos.filter(f => f.client_id !== x); render(); },

  /* Bestellliste */
  bestellZu: () => { view.mat = "lager"; render(); },
  bestellMarkieren: x => {
    const e = bestellBedarf().find(y => y.a.code === x); if(!e) return;
    const pk = packungen(e.a, e.rest);
    modal('<h3>Als bestellt markieren</h3><p class="sub" style="margin-top:-6px">' + esc(e.a.name) + ' · ' + esc(e.a.code) + (pk ? ' · ' + esc(packungText(e.a, pk)) : '') + '</p>' +
          feld("Bestellte Menge (" + esc(e.a.einheit) + ")", "bMenge", bestellVorschlag(e), "number", ' min="0" step="any" inputmode="decimal"') +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="bestellSpeichern" data-x="' + esc(x) + '">Bestellt</button></div>');
  },
  bestellSpeichern: x => {
    const m = zahlOderNull("bMenge"); if(!m || m <= 0){ toast("Menge fehlt.", true); return; }
    aktion(() => neuIn("bestellung", { code:x, menge:m, bearbeiter:bearbeiter || null }), "Als bestellt markiert");
  },
  bestellAlle: x => {
    const g = bestellBedarf().filter(y => (y.a.lieferant || "") === x && y.rest > 0);
    if(!g.length || !confirm(g.length + " Artikel" + (x ? " bei " + x : "") + " als bestellt markieren (jeweils die vorgeschlagene Menge)?")) return;
    aktion(() => neuIn("bestellung", g.map(y => ({ code:y.a.code, menge:bestellVorschlag(y), bearbeiter:bearbeiter || null }))), g.length + " Artikel als bestellt markiert");
  },
  bestellZurueck: x => {
    if(!confirm("Bestellung zurücknehmen?")) return;
    aktion(() => loeschen("bestellung", "id=eq." + Number(x)), "Bestellung zurückgenommen");
  },
  bestellWarenkorb: x => {
    const w = warenkorbPositionen(x); if(!w.mit.length) return;
    if(!w.ohne.length){ warenkorbSenden(w.mit); toast(w.mit.length + " Positionen an den Warenkorb geschickt"); return; }
    modal('<h3>In Warenkorb legen</h3><p>' + w.mit.length + ' Artikel kommen in den Warenkorb. Ohne Produkt-Link (bitte von Hand dazulegen):</p>' +
          '<ul>' + w.ohne.map(y => '<li>' + (packungen(y.a, y.rest) ? esc(packungText(y.a, packungen(y.a, y.rest))) : zahl(y.rest) + ' ' + esc(y.a.einheit)) + ' ' + esc(y.a.name) + '</li>').join("") + '</ul>' +
          '<p class="sub">Damit ein Artikel automatisch mitkommt, als Shop-Link die Form <span class="mono">bike-discount.de/de/detail/&lt;Produkt-ID&gt;</span> eintragen.</p>' +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="bestellWarenkorbOk" data-x="' + esc(x) + '">Warenkorb öffnen</button></div>');
  },
  bestellWarenkorbOk: x => { const n = warenkorbSenden(warenkorbPositionen(x).mit); modalZu(); if(n) toast(n + " Positionen an den Warenkorb geschickt"); },
  bestellKopieren: async x => {
    const t = bestellText(x);
    try{ await navigator.clipboard.writeText(t); toast("Bestellliste kopiert"); }
    catch(e){ modal('<h3>Bestellliste</h3><textarea rows="10" style="width:100%">' + esc(t) + '</textarea><button class="btn voll" data-a="modalZu">Schließen</button>'); }
  },

  /* Etiketten */
  serieEtiketten: x => { const g = (DB.stueck||[]).filter(s => serienSchluessel(s) === x && s.ort !== "ausgemustert"); etikettDialog(g.map(etikettStueck), g.length + " Etiketten · " + g[0].typ); },
  stueckEtikett: x => { const s = stueckNr(x); if(s) etikettDialog([etikettStueck(s)], "Etikett " + x); },
  artikelEtikett: x => { const a = artikel(x); if(a) etikettDialog([etikettArtikel(a)], "Etikett " + a.name, true); },
  radEtikett: x => { const r = rad(x); if(r) etikettDialog([etikettRad(r)], "QR-Etikett " + r.bezeichnung); },
  radEtikettenAlle: () => { const l = (DB.raeder||[]).filter(r => r.aktiv); etikettDialog(l.map(etikettRad), "QR-Etiketten · " + l.length + " Räder"); },
  etDrucken: () => {
    const w = etikettWahl(), v = w.v, art = w.art, start = Math.min(felderJeSeite(v), Math.max(1, Number(wert("etStart") || 1)));
    const k = Math.min(50, Math.max(1, Number(wert("etKopien") || 1)));
    const items = (etikettAuftrag || []).map(it => etikettFuer(it, w.name, w.code)), quelle = etikettQuelle, leeren = !!($("etLeeren") && $("etLeeren").checked);
    let schmal = 0;
    if(art === "bar" && !v.tasche){
      const fehler = items.find(it => { try{ code128Werte(it.bc); return false; }catch(e){ return true; } });
      if(fehler){ toast("„" + fehler.titel + "“ enthält Zeichen, die als Barcode nicht gehen — bitte QR-Code wählen.", true); return; }
      schmal = Math.min.apply(null, items.map(it => barModulMm(barText(it), barBreiteMm(v, barText(it)))));
    }
    modalZu();
    if(quelle === "druckliste" && leeren){ drucklisteSpeichern([]); render(); }
    if(art === "bar" && !v.tasche && schmal < 0.19) toast("Achtung: Der Barcode wird sehr fein (Strich " + schmal.toFixed(2).replace(".", ",") + " mm) — ggf. breitere Etiketten oder QR-Code nehmen.", true);
    etikettenDrucken(items, v, v.seite === "A4" ? start : 1, k, false, art);
  },
  etBilder: () => {
    const w = etikettWahl(), v = w.v, art = w.art;
    let items = (etikettAuftrag || []).map(it => etikettFuer(it, w.name, w.code));
    // Band: Anzahl je Etikett gilt auch für das Bild am Stück
    if(v.band && $("etKopien")){ const k = Math.min(50, Math.max(1, Number(wert("etKopien") || 1))); items = items.flatMap(it => Array(k).fill(it)); }
    if(v.tasche){ toast("Laufradtaschen-Tags gibt es nur zum Drucken auf A4 — bitte „Drucken“ nehmen.", true); return; }
    if(art === "bar"){
      const fehler = items.find(it => { try{ code128Werte(it.bc); return false; }catch(e){ return true; } });
      if(fehler){ toast("„" + fehler.titel + "“ enthält Zeichen, die als Barcode nicht gehen — bitte QR-Code wählen.", true); return; }
    }
    if(!v.band && items.length > 60){ toast("Höchstens 60 Bilder auf einmal — bitte weniger auswählen.", true); return; }
    if(v.band && items.length > 60 * bandJeBild(v)){ toast("Höchstens " + 60 * bandJeBild(v) + " Etiketten (60 Bilder) auf einmal — bitte weniger auswählen.", true); return; }
    etikettBilderZeigen(items, v, art).catch(e => toast(e.message, true));
  },
  etTeilen: x => etikettBilderTeilen(x),
  sortWahl: x => { const [p, a] = x.split("|"); sortSetzen(p, a); render(); },
  etSammeln: () => {
    const k = Math.min(50, Math.max(1, Number(wert("etKopien") || 1)));
    aufDruckliste(etikettAuftrag || [], k);
    modalZu(); render();
    toast("Auf der Druckliste: " + drucklisteAnzahl() + " Etiketten — Mehr → Etiketten");
  },
  etZurueck: () => etikettDialog(etikettAuftrag || [], etikettTitel, etikettKopien, etikettQuelle),
  etArt: x => { try{ localStorage.setItem("wEtikettVorlage", x); }catch(e){} etikettDialog(etikettAuftrag || [], etikettTitel, etikettKopien, etikettQuelle, 2); },
  etArtAendern: () => etikettDialog(etikettAuftrag || [], etikettTitel, etikettKopien, etikettQuelle, 1),
  vorlagenVerwalten: () => vorlagenVerwalten(),
  vorlageForm: x => vorlageForm(x),
  vorlageSpeichern: x => {
    const n = id => Number(String(wert(id) || "0").replace(",", "."));
    const v = { id:x || "eigen_" + Date.now(), eigen:true, name:wert("vName"), form:wert("vForm"), seite:wert("vSeite"),
                b:n("vB"), h:wert("vForm") === "rund" ? n("vB") : n("vH"), sp:Math.round(n("vSp")), ze:Math.round(n("vZe")),
                ro:n("vRo"), li:n("vLi"), ah:n("vAh"), av:n("vAv") };
    if(!v.name){ toast("Bitte einen Namen eingeben.", true); return; }
    if(!(v.b > 0 && v.h > 0)){ toast("Breite und Höhe fehlen.", true); return; }
    if(v.seite === "A4"){
      if(!(v.sp >= 1 && v.ze >= 1)){ toast("Spalten und Zeilen fehlen.", true); return; }
      const breit = v.li + v.sp * v.b + (v.sp - 1) * v.ah, hoch = v.ro + v.ze * v.h + (v.ze - 1) * v.av;
      if(breit > 210.5 || hoch > 297.5){ toast("Passt nicht auf A4 (" + breit.toFixed(1) + " × " + hoch.toFixed(1) + " mm) — Maße prüfen.", true); return; }
    }
    const l = eigeneVorlagen().filter(y => y.id !== v.id); l.push(v); eigeneSpeichern(l);
    try{ localStorage.setItem("wEtikettVorlage", v.id); }catch(e){}
    toast("Gespeichert: " + v.name); vorlagenVerwalten();
  },
  vorlageLoeschen: x => { if(!confirm("Diese Etiketten-Art löschen?")) return; eigeneSpeichern(eigeneVorlagen().filter(y => y.id !== x)); vorlagenVerwalten(); },
  vorlageTest: x => { modalZu(); etikettenDrucken([], vorlage(x), 1, 1, true); },
  /* Druckliste */
  dlEntfernen: x => { const [t, id] = x.split("|"); drucklisteSpeichern(druckliste().filter(e => !(e.typ === t && e.id === id))); render(); },
  dlLeeren: () => { if(!confirm("Druckliste leeren?")) return; drucklisteSpeichern([]); render(); },
  dlDrucken: () => {
    const items = [];
    druckliste().forEach(e => { const it = etikettAus(e); if(it) for(let i = 0; i < (e.n || 1); i++) items.push(it); });
    if(!items.length){ toast("Die Druckliste ist leer.", true); return; }
    etikettDialog(items, "Druckliste drucken", false, "druckliste");
  },
  dlAlle: x => { document.querySelectorAll('[data-dl="' + x + '"]').forEach(c => c.checked = true); },
  dlKeine: x => { document.querySelectorAll('[data-dl="' + x + '"]').forEach(c => c.checked = false); },
  dlAuswahl: () => {
    const items = [];
    document.querySelectorAll("[data-dl]:checked").forEach(c => c.value.split(",").forEach(v => {
      const [t, id] = v.split("|"); const it = etikettAus({ typ:t, id }); if(it) items.push(it);
    }));
    if(!items.length){ toast("Nichts ausgewählt.", true); return; }
    aufDruckliste(items, 1); render(); window.scrollTo(0,0);
    toast(items.length + " Etiketten zur Druckliste hinzugefügt");
  },
  zurDruckliste: () => { modalZu(); view.tab = "mehr"; view.mehr = "etiketten"; render(); window.scrollTo(0,0); },
  zeigAus: () => { view.zeigAus = !view.zeigAus; render(); },

  /* Lager/Inventar: Kategorie → Tag (x = "l|L" bzw. "inv|L"; leer = zurück) */
  katFilter: x => { const [p, k] = x.split("|"); view[p + "Kat"] = k || ""; view[p + "Uk"] = ""; view[p + "Mk"] = {}; render(); },
  ukFilter: x => { const [p, u] = x.split("|"); view[p + "Uk"] = view[p + "Uk"] === u ? "" : u; render(); },
  // Übergreifender Tag als Filter (gilt zusätzlich zu Kategorie und Tag); nochmal antippen = aufheben
  gtFilter: x => { const [p, g] = x.split("|"); view[p + "Gt"] = view[p + "Gt"] === g ? "" : g; view[p + "GtOffen"] = false; render(); },
  gtOffen: x => { view[x + "GtOffen"] = !view[x + "GtOffen"]; render(); },
  /* Übergreifenden Tag vielen zuordnen (ab 20.9.0, siehe gzZeigen) */
  gzAuf: x => { const [id, art] = x.split("|"); gzOeffnen(Number(id), art); },
  gzArt: x => { if(!gz || gz.art === x) return; gz.art = x; gz.kat = ""; gzLaden(); gzZeigen(); },
  gzKat: x => { if(!gz) return; gz.kat = x || ""; gzTeileNeu(); },
  gzOhne: () => { if(!gz) return; gz.nurOhne = !gz.nurOhne; gzTeileNeu(); },
  gzAlle: x => { if(!gz) return; gzSichtbar().forEach(z => gz.haken[z.key] = !!x); gzTeileNeu(); },
  gzSpeichern: () => {
    if(!gz) return;
    const t = tagNachId(gz.tagId); if(!t) return;
    const a = gzAenderungen(), tab = gz.art, werte = l => l.reduce((m, z) => m.concat(z.werte), []);
    if(!a.n){ modalZu(); toast("Nichts geändert."); return; }
    const anz = l => werte(l).length;
    const text = t.name + ": " + [a.dazu.length ? anz(a.dazu) + " dazu" : "", a.weg.length ? anz(a.weg) + " entfernt" : ""].filter(Boolean).join(", ");
    if(t.gruppe === "Marke"){
      // Feld „Marke“ setzen bzw. leeren; den Tag stellt die Datenbank passend ein
      const ersetzt = a.dazu.filter(z => z.marke);
      if(ersetzt.length && !confirm(anz(ersetzt) + (anz(ersetzt) === 1 ? " Eintrag hat" : " Einträge haben") + " schon eine andere Marke (" +
         Array.from(new Set(ersetzt.map(z => z.marke))).join(", ") + ").\n\nDurch „" + t.name + "“ ersetzen?")) return;
      const feld = tab === "artikel" ? "code" : "nummer";
      const filter = l => feld + "=in.(" + werte(l).map(encodeURIComponent).join(",") + ")";
      aktion(async () => {
        if(a.dazu.length) await aendern(tab, filter(a.dazu), { marke:t.name });
        if(a.weg.length) await aendern(tab, filter(a.weg), { marke:null });
      }, text);
      return;
    }
    aktion(() => rpc("tag_zuordnen", { p_tag:t.id, p_art:tab, p_mit:werte(a.dazu), p_ohne:werte(a.weg) }), text);
  },
  ukVerwalten: x => { view.tab = "mehr"; view.mehr = "tags"; view.ukKat = x || null; view.suche = ""; render(); window.scrollTo(0,0); },
  serieAuf: x => { if(!view.serieOffen) view.serieOffen = {}; view.serieOffen[x] = !view.serieOffen[x]; render(); },

  stueckLoeschen: x => stueckeLoeschen([x]),
  /* Nummer nach Merkmal (ab 22.7.0): Nummer in die passende Reihe setzen, z. B. SN-KB-57-02 → SN-KB-56-05 */
  stueckNrNachziehen: x => {
    const s = stueckNr(x); if(!s) return;
    const r = nrReiheFalsch(s); if(!r){ toast("Die Nummer passt schon.", false); return; }
    sicherFrage("Nummer ändern?", '<p style="margin:0 0 10px"><strong>' + esc(x) + '</strong> bekommt die nächste freie Nummer der Reihe ' + esc(r) + '.</p>' +
      '<p class="sub">Buchungen, Tickets und Zuordnungen ziehen mit. Das alte Etikett findet das Teil weiter.</p>', "Nummer ändern", () => aktion(() => rpc("stueck_nummer_nachziehen", { p_nummer:x }), n => x + " → " + n)
      .then(n => { if(n && stueckNr(n)) etikettDialog([etikettStueck(stueckNr(n))], x + " → " + n + " — neues Etikett drucken?"); }));
  },
  stFahrbereit: (x, el) => { stFahrbereit = x === "ja"; el.parentNode.querySelectorAll("button").forEach(b => b.setAttribute("aria-pressed", String(b.dataset.x === x))); },
  stueckTicketAnlegen: x => {
    const s = stueckNr(x); if(!s) return;
    const problem = wert("stProblem");
    if(!problem){ toast("Bitte kurz beschreiben, was ist.", true); return; }
    aktion(() => rpc("ticket_anlegen", { p_rad:s.rad_id || null, p_stueck:x, p_problem:problem, p_fahrbereit:s.rad_id ? stFahrbereit : true,
                                         p_bearbeiter:bearbeiter || null, p_client_id:neueId() }),
           id => "Ticket " + tnr(id) + " angelegt");
  },
  tsDazu: () => { tsSuche = ""; tsDazuForm(); },
  tsNimm: async x => {
    const t = ticket(view.ticket); if(!t) return;
    const l = x.split(",");
    const r = await aktion(() => rpc("ticket_stuecke_aendern", { p_ticket:t.id, p_mit:l }), l.join(", ") + " im Ticket");
    if(r !== undefined && ticket(t.id)) tsDazuForm();   // offen lassen, um weitere dazuzunehmen
  },
  tsWeg: x => {
    const t = ticket(view.ticket); if(!t) return;
    if(!confirm(stueckText(x) + " aus " + tnr(t.id) + " nehmen?")) return;
    aktion(() => rpc("ticket_stuecke_aendern", { p_ticket:t.id, p_ohne:[x] }), x + " aus dem Ticket genommen");
  },
  zumTicket: x => { view.tab = "tickets"; view.ticket = Number(x); view.suche = ""; render(); window.scrollTo(0,0); },
  katKlapp: x => {
    const [p, k] = x.split("|"), key = KAT_QUELLE[p].zuKey, l = katZu(key), i = l.indexOf(k);
    if(i >= 0) l.splice(i, 1); else l.push(k);
    katZuSpeichern(l, key); render();
  },
  katAlle: x => {
    const [p, w] = x.split("|"), key = KAT_QUELLE[p].zuKey;
    const alle = p === "l" ? (DB.bestand||[]).map(b => stueckKategorie(b.code)) : (DB.stueck||[]).map(s => stueckKategorie(s.nummer));
    katZuSpeichern(w === "zu" ? Array.from(new Set(alle)) : [], key); render();
  },

  /* Mehr → Tags */
  ukKatAuf: x => { if(String(x).indexOf("@mk:") === 0 && view.ukKat !== x) view.ukVon = view.ukKat; view.ukKat = x; render(); window.scrollTo(0,0); },
  ukKatZu: () => { view.ukKat = null; render(); window.scrollTo(0,0); },
  katUmbenennen: x => {
    const alt = katNamen()[x] || "";
    modal('<h3>Kategorie ' + esc(x) + '</h3><p class="sub" style="margin-top:-6px">Nur der Name ändert sich — Codes und Etiketten bleiben gleich.</p>' + feld("Name", "katName", alt) +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
          '<button class="btn primary" data-a="katNameSpeichern" data-x="' + esc(x) + '">Speichern</button></div>');
  },
  katNameSpeichern: x => {
    const n = wert("katName").trim(); if(!n){ toast("Name fehlt.", true); return; }
    const namen = katNamen();
    if(Object.keys(namen).some(k => k !== x && namen[k].toLowerCase() === n.toLowerCase())){ toast("„" + n + "“ gibt es schon.", true); return; }
    // Upsert: Buchstaben, die bisher nur in Codes vorkamen, bekommen so erstmals einen Namen.
    // Schlüssel ist Standort + Buchstabe (seit 14.0.0); der Standort kommt aus dem Vorgabewert der Spalte.
    aktion(() => rest("/kategorie?on_conflict=standort_id,buchstabe", { method:"POST", body:{ buchstabe:x, name:n },
                      headers:{ Prefer:"resolution=merge-duplicates,return=minimal" } }), "Gespeichert");
  },
  ukNeu: x => {
    const n = wert("ukNeuName");
    if(!n){ toast("Name fehlt.", true); return; }
    if(x.charAt(0) === "#"){   // übergreifender Tag einer Gruppe
      const g = x.slice(1);
      if(mkDa() && g === DISZIPLIN){ toast("Disziplinen entstehen über die Radtypen.", true); return; }
      if(globListe(g).some(t => t.name.toLowerCase() === n.toLowerCase())){ toast(n + " gibt es schon.", true); return; }
      aktion(() => neuIn("tag", { gruppe:g, name:n }), n + " angelegt");
      return;
    }
    const l = tagListe(x);
    if(l.some(t => t.name.toLowerCase() === n.toLowerCase())){ toast(n + " gibt es schon.", true); return; }
    const sort = l.reduce((m, t) => Math.max(m, t.sortierung), -1) + 1;
    aktion(() => neuIn("tag", { buchstabe:x, name:n, sortierung:sort }), n + " angelegt");
  },
  ukHoch: x => {
    const t = tagNachId(x); if(!t) return;
    const l = tagListe(t.buchstabe), i = l.indexOf(t); if(i <= 0) return;
    l.splice(i, 1); l.splice(i - 1, 0, t);
    // Reihenfolge neu durchnummerieren — nur Zeilen schreiben, die sich ändern
    aktion(async () => { for(let j = 0; j < l.length; j++) if(l[j].sortierung !== j) await aendern("tag", "id=eq." + l[j].id, { sortierung:j }); });
  },
  ukUmbenennen: x => {
    const t = tagNachId(x); if(!t) return;
    if(mkDa() && t.gruppe === DISZIPLIN){ toast("Disziplinen heißen wie die Radtypen — dort umbenennen.", true); return; }
    const n = tagAnzahl(t.id), markeBelegt = t.gruppe === "Marke" && (n.a || n.s);
    modal('<h3>' + (t.gruppe === "Marke" ? "Marke bearbeiten" : "Tag bearbeiten") + '</h3><p class="sub" style="margin-top:-6px">' + esc(t.gruppe ? t.gruppe + " · übergreifend" : kategorieName(t.buchstabe)) + '</p>' +
          feld("Name", "ukName", t.name, "text", t.gruppe === "Marke" ? ' list="markenDL" autocomplete="off"' : '') + (t.gruppe === "Marke" ? markenDL() : '') +
          (t.gruppe === "Marke" ? '<p class="sub" style="margin-top:-4px">Ändert das Feld „Marke“ überall mit. Eine vorhandene Marke als Name führt beide zusammen.</p>' : '') +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button>' +
          (markeBelegt ? '' : '<button class="btn small" data-a="ukLoeschen" data-x="' + t.id + '">Löschen</button>') +
          '<span class="sp"></span><button class="btn primary" data-a="ukNameSpeichern" data-x="' + t.id + '">Speichern</button></div>');
  },
  ukNameSpeichern: x => {
    const t = tagNachId(x), n = wert("ukName"); if(!t) return;
    if(!n){ toast("Name fehlt.", true); return; }
    if(t.gruppe === "Marke"){
      // Marke: über die Datenbank, damit das Feld „Marke“ mitzieht (und zusammenführen geht)
      const ziel = globListe("Marke").find(y => y.id !== t.id && y.name.toLowerCase() === n.toLowerCase());
      if(ziel){
        const z = tagAnzahl(t.id), betr = [z.a ? z.a + " Artikel" : "", z.s ? z.s + (z.s === 1 ? " Ausrüstungsteil" : " Ausrüstungsteile") : ""].filter(Boolean).join(" und ");
        if(!confirm("„" + ziel.name + "“ gibt es schon. „" + t.name + "“ damit zusammenführen?" + (betr ? "\n\n" + betr + " bekommen die Marke „" + ziel.name + "“." : ""))) return;
        if(view.lGt === String(t.id)) view.lGt = String(ziel.id);
        if(view.invGt === String(t.id)) view.invGt = String(ziel.id);
      }
      aktion(() => rpc("marke_umbenennen", { p_tag:t.id, p_name:n }), ziel ? "Zusammengeführt" : "Umbenannt");
      return;
    }
    const geschw = t.gruppe ? globListe(t.gruppe) : tagListe(t.buchstabe);
    if(geschw.some(y => y.id !== t.id && y.name.toLowerCase() === n.toLowerCase())){ toast(n + " gibt es schon.", true); return; }
    aktion(() => aendern("tag", "id=eq." + t.id, { name:n }), "Umbenannt");
  },
  ukLoeschen: x => {
    const t = tagNachId(x); if(!t) return;
    const n = tagAnzahl(t.id);
    if(t.gruppe === "Marke" && (n.a || n.s)){ toast("„" + t.name + "“ ist noch eingetragen — erst dort ändern oder mit einer anderen Marke zusammenführen.", true); return; }
    if(view.lGt === String(t.id)) view.lGt = "";
    if(view.invGt === String(t.id)) view.invGt = "";
    const betr = [n.a ? n.a + " Artikel" : "", n.s ? n.s + (n.s === 1 ? " Ausrüstungsteil" : " Ausrüstungsteile") : ""].filter(Boolean).join(" und ");
    if(!confirm("„" + t.name + "“ löschen?" + (betr ? "\n\n" + betr + " verlieren nur diesen Tag, sonst bleibt alles wie es ist." : ""))) return;
    if(view.lUk === String(t.id)) view.lUk = "";
    if(view.invUk === String(t.id)) view.invUk = "";
    aktion(() => loeschen("tag", "id=eq." + t.id), t.name + " gelöscht");
  },
  ukZuordnen: x => ukZuordnenDialog(x),
  uzAlle: () => document.querySelectorAll("[data-uz]").forEach(c => c.checked = true),
  uzOhne: () => document.querySelectorAll("[data-uz]").forEach(c => c.checked = c.dataset.ohne === "1"),
  uzKeine: () => document.querySelectorAll("[data-uz]").forEach(c => c.checked = false),
  ukZuordnenSpeichern: x => {
    const [tab] = x.split("|"), tagId = Number(wert("uzZiel")), t = tagNachId(tagId);
    if(!t) return;
    const mit = [], ohne = [];
    document.querySelectorAll("[data-uz]").forEach(c => { const z = uzZeilen[Number(c.dataset.uz)]; if(z) (c.checked ? mit : ohne).push(...z.werte); });
    const vorher = new Set(uzZeilen.filter(z => z.ids.indexOf(tagId) >= 0).flatMap(z => z.werte));
    const dazu = mit.filter(v => !vorher.has(v)).length, weg = ohne.filter(v => vorher.has(v)).length;
    if(!dazu && !weg){ modalZu(); toast("Nichts geändert."); return; }
    aktion(() => rpc("tag_zuordnen", { p_tag:tagId, p_art:tab, p_mit:mit, p_ohne:ohne }),
           t.name + ": " + [dazu ? dazu + " dazu" : "", weg ? weg + " entfernt" : ""].filter(Boolean).join(", "));
  },
  /* Tags im Formular */
  tagUmschalten: (x, el) => el.setAttribute("aria-pressed", String(el.getAttribute("aria-pressed") !== "true")),
  // Übergreifende Tags: Treffer aus dem Suchfeld wählen bzw. neu anlegen (Gruppe = x)
  gtWaehlen: x => ukBoxMit([Number(x)]),
  gtNeu: async x => {
    const n = wert("gtSuche").trim(); if(!n || tagGruppenNeu().indexOf(x) < 0) return;
    if(offline){ toast("Offline — Änderungen sind erst mit Netz möglich.", true); return; }
    const da = globListe(x).find(t => t.name.toLowerCase() === n.toLowerCase());
    try{
      let id = da ? da.id : null;
      if(!id){
        const r = await rest("/tag", { method:"POST", body:{ gruppe:x, name:n }, headers:{ Prefer:"return=representation" } });
        const neuT = Array.isArray(r) ? r[0] : r; id = neuT.id;
        DB.tags = (DB.tags || []).concat([neuT]);
      }
      ukBoxMit([id]);
    }catch(e){ toast(e.message, true); }
  },
  tagNeuImFormular: async () => {
    const k = formKat(); if(!k){ toast("Erst Kategorie wählen.", true); return; }
    const n = (prompt("Neuer Tag in " + kategorieName(k) + ":") || "").trim(); if(!n) return;
    if(offline){ toast("Offline — Änderungen sind erst mit Netz möglich.", true); return; }
    const l = tagListe(k), da = l.find(t => t.name.toLowerCase() === n.toLowerCase());
    const gewaehlt = tagsImFormular();
    try{
      let id = da ? da.id : null;
      if(!id){
        const r = await rest("/tag", { method:"POST", body:{ buchstabe:k, name:n, sortierung:l.reduce((m, t) => Math.max(m, t.sortierung), -1) + 1 }, headers:{ Prefer:"return=representation" } });
        const neuT = Array.isArray(r) ? r[0] : r; id = neuT.id;
        DB.tags = (DB.tags || []).concat([neuT]);
      }
      gewaehlt.push(id);
      const box = $("ukBox"); if(box) box.innerHTML = tagAuswahl(k, gewaehlt);
    }catch(e){ toast(e.message, true); }
  },
  serieBearbeiten: x => serieForm(x),
  serieSpeichern: x => {
    const g = (DB.stueck||[]).filter(s => serienSchluessel(s) === x);
    let kauf;
    try{ kauf = kaufWert("eKauf"); }catch(e){ toast(e.message, true); return; }
    const d = { typ:wert("eTyp"), marke:marke(wert("eMarke")), detail:wert("eDet") || null, notiz:wert("eNotiz") || null };
    // „Zugeordnet an“ gibt es nur im Einzelstück (ab 21.10.2), die Serie lässt Rad und Sportler unverändert.
    if(!d.typ){ toast("Typ fehlt.", true); return; }
    const monate = Array.from(new Set(g.map(s => (s.kaufdatum || "").slice(0, 7))));
    if(kauf){ if(!(monate.length === 1 && monate[0] === kauf.slice(0, 7))) d.kaufdatum = kauf; }   // gleicher Monat: genaue Daten behalten
    else if(monate.length === 1) d.kaufdatum = null;                                               // gemeinsames Datum bewusst geleert
    if(!wert("eNotiz") && new Set(g.map(s => s.notiz || "")).size > 1) delete d.notiz;  // verschiedene Notizen nicht überschreiben
    try{ const mk = mkFormWert(); if(mk !== undefined) d.merkmale = mk; }catch(e){ toast(e.message, true); return; }
    const tags = ukFormWert();
    aktion(async () => {
      await aendern("stueck", "nummer=in.(" + g.map(s => encodeURIComponent(s.nummer)).join(",") + ")", d);
      if(tags !== undefined) await rpc("tags_setzen", { p_art:"stueck", p_schluessel:g.map(s => s.nummer), p_tags:tags });
    }, g.length + " Stück geändert");
  },
  serieLoeschen: x => stueckeLoeschen((DB.stueck||[]).filter(s => serienSchluessel(s) === x).map(s => s.nummer)),

  /* Storno */
  buchungenArtikel: x => buchungenArtikel(x),
  postenZeigen: x => postenZeigen(Number(x)),
  bStorno: x => grundAbfragen("Buchung stornieren", "Es wird eine Gegenbuchung angelegt; die ursprüngliche Buchung bleibt sichtbar.", "bStornoOk", x, "Stornieren"),
  bStornoOk: x => {
    const g = wert("sGrund"); if(!g){ toast("Bitte einen Grund angeben.", true); return; }
    aktion(() => rpc("buchung_stornieren", { p_buchung:Number(x), p_grund:g, p_bearbeiter:bearbeiter || null }),
           n => n > 1 ? n + " zusammengehörige Buchungen storniert" : "Buchung storniert");
  },
  rStorno: x => {
    const r = DB.rechnungen.find(y => y.id === Number(x));
    grundAbfragen("Rechnung " + esc(r.nummer) + " stornieren", "Nummer und Betrag bleiben als „storniert“ stehen. Die Posten werden wieder offen und kommen in die nächste Rechnung.", "rStornoOk", x, "Rechnung stornieren");
  },
  rStornoOk: x => {
    const g = wert("sGrund"); if(!g){ toast("Bitte einen Grund angeben.", true); return; }
    aktion(() => rpc("rechnung_stornieren", { p_rechnung:Number(x), p_grund:g, p_bearbeiter:bearbeiter || null }), "Rechnung storniert");
  },

  /* Inventur-Modus */
  invStart: () => { view.tab = "material"; view.mat = "inventur"; view.suche = ""; modalZu(); render(); window.scrollTo(0,0); },
  invNeu: x => { inv = { ort:x, start:new Date().toISOString(), ids:{}, z:{} }; (x === INV_ALLE ? orte() : [x]).forEach(o => inv.ids[o] = neueId()); invSpeichern(); invAnsicht = { filter:"alle", buchstabe:"" }; view.tab = "material"; view.mat = "inventur"; view.suche = ""; modalZu(); render(); window.scrollTo(0,0); },
  invPause: () => { view.mat = "lager"; view.suche = ""; render(); },
  invFilter: x => { invAnsicht.filter = x; render(); },
  invBuchstabe: x => { invAnsicht.buchstabe = x; render(); },
  invOk: x => { invSetzen(x, String(invSystem(x))); invWeiter(x); },
  invAbbrechen: () => {
    const n = Object.keys(inv.z).length;
    if(n && !confirm("Zählung verwerfen? " + n + " gezählte Artikel gehen verloren, es wird nichts gebucht.")) return;
    inv = null; invSpeichern(); render();
  },
  invAbschluss: () => invAbschluss(),
  invBuchen: () => {
    const lauf = inv;
    // Je Ort eine Buchung mit eigener Kennung — wird nach einem Abbruch neu gesendet,
    // bucht die Datenbank bereits erledigte Orte nicht noch einmal.
    const jeOrt = {};
    Object.keys(lauf.z).forEach(k => { const t = invTeile(k); (jeOrt[t.ort] = jeOrt[t.ort] || []).push({ code:t.code, gezaehlt:num(lauf.z[k].g), basis:num(lauf.z[k].b) }); });
    aktion(async () => {
      let summe = 0;
      for(const o of Object.keys(jeOrt)){
        if(!lauf.ids[o]) lauf.ids[o] = neueId();
        summe += await rpc("inventur_buchen", { p_ort:o, p_zaehlung:jeOrt[o], p_bearbeiter:bearbeiter || null, p_lauf:lauf.ids[o] });
      }
      return summe;
    }, n => "Inventur gebucht · " + n + " Korrektur" + (n === 1 ? "" : "en"))
      .then(r => { if(r !== undefined && inv === lauf){ inv = null; invSpeichern(); view.mat = "lager"; render(); } });
  },

  /* Nummernvergabe */
  nrAendern: x => { const i = x.indexOf("|"); nummerAendernForm(x.slice(0, i), x.slice(i + 1)); },
  nrAendernOk: x => {
    const i = x.indexOf("|"), art = x.slice(0, i), alt = x.slice(i + 1);
    const nr = nummerAusFormular(art, alt);
    if(!nr || nr === kuerzel() + "-"){ toast("Neue Nummer fehlt.", true); return; }
    if(nr === alt){ modalZu(); return; }
    if(!NUMMER_FORMAT.test(nr)){ toast("Nur Buchstaben, Ziffern und Bindestriche.", true); return; }
    if(art === "artikel" && !/^[A-Z]{2,3}-[A-Z]{1,3}-[0-9]+$/.test(nr)){ toast("Code im Format B-120.", true); return; }
    if(nummerVergeben(nr) || rad(nr)){ toast(nr + " ist schon vergeben.", true); return; }
    sicherFrage(art === "artikel" ? "Code ändern?" : "Nummer ändern?",
      '<p style="margin:0 0 10px;font-size:20px"><strong>' + esc(alt) + ' → ' + esc(nr) + '</strong></p>' +
      '<p class="sub">' + (art === "artikel" ? "Das alte Etikett passt danach nicht mehr." : "Ältere Etiketten finden es weiter.") + '</p>',
      art === "artikel" ? "Code ändern" : "Nummer ändern", () => aktion(() => rpc("nummer_aendern", { p_art:art, p_alt:alt, p_neu:nr }), n => alt + " → " + n)
      .then(n => {
        if(!n) return;
        if(view.rad === alt){ view.rad = n; render(); }
        const et = art === "rad" ? (rad(n) && etikettRad(rad(n))) : art === "stueck" ? (stueckNr(n) && etikettStueck(stueckNr(n))) : (artikel(n) && etikettArtikel(artikel(n)));
        if(et) etikettDialog([et], alt + " → " + n + " — neues Etikett drucken?");
      }));
  },
  radNrSpeichern: () => {
    const v = wert("rnVorlage").toUpperCase().replace(/\s+/g, ""), n = Number(wert("rnStellen"));
    if(v && !/^[A-Z0-9]+(-[A-Z0-9]+){0,3}$/.test(v)){ toast("Fester Teil: Buchstaben und Ziffern, Teile mit Bindestrich, z. B. HSG-TR.", true); return; }
    aktion(() => rpc("rad_nummern_setzen", { p_vorlage:v || null, p_stellen:n }), "Rad-Nummern gespeichert");
  },
  nrModus: (x, el) => {
    if(!nrForm) return;
    nrForm.modus = x;
    el.parentNode.querySelectorAll("button").forEach(b => b.setAttribute("aria-pressed", String(b.dataset.x === x)));
    $("nrAuto").hidden = x !== "auto"; $("nrEigen").hidden = x !== "eigen";
    if(x === "auto") vorschauNummer(); else { const e = $("nrEigenWert"); if(e) e.focus(); }
    ukBoxAktualisieren();
  },

  /* Abgelehnte Offline-Tickets */
  fehlerZeigen: () => fehlerZeigen(),
  fehlerNochmal: x => {
    const f = fehlerListe(), e = f.find(y => y.op.p_client_id === x);
    if(!e) return;
    speichereFehler(f.filter(y => y !== e));
    inWarteschlange(e.op);
    modalZu(); render();
    sendeWarteschlange();
  },
  fehlerVerwerfen: x => {
    if(!confirm("Ticket endgültig verwerfen? Es ist nur auf diesem Gerät gespeichert.")) return;
    speichereFehler(fehlerListe().filter(y => y.op.p_client_id !== x));
    fehlerZeigen(); render();
  }
};

/** Änderungen an Feldern, verteilt über data-c. */
const C = {
  uzTag: v => { const l = $("uzListe"); if(l) l.innerHTML = uzListe(Number(v)); },
  gzHaken: (v, x, el) => { if(!gz) return; gz.haken[x] = !!el.checked; gzTeileNeu(); },
  suche: v => { view.suche = v; },
  lOrtWahl: v => { view.lOrt = v || ""; render(); },
  nRad: v => { neu.rad = v; render(); },
  nProblem: v => { neu.problem = v; },
  nAnlass: v => { neu.anlass = v; },
  nDatum: v => { neu.soll_fertig = v || null; neu.naechstmoeglich = false; render(); },
  nMat: v => { if(v) neuMaterial(v); },
  tDatum: v => tAendern({ soll_fertig:v || null, naechstmoeglich:false }, "Termin geändert"),
  tAnlass: v => tAendern({ anlass:v || null }),
  tOrt: v => tAendern({ arbeitsort:v }),
  tKosten: v => tAendern({ kostentraeger_id: v ? Number(v) : null }),
  tMatWahl: v => { if(v) reservieren(v); },
  posMenge: (v, x) => {
    const n = Number(String(v).replace(",", "."));
    if(v === "" || isNaN(n) || n < 0){ render(); return; }
    aktion(() => n === 0 ? schrittWeg(x) : aendern("ticket_position", "id=eq." + x, { menge:n }),
           n === 0 ? "Reservierung freigegeben" : "Menge geändert");
  },
  nMenge: (v, x) => {
    const n = Number(String(v).replace(",", "."));
    if(v === "" || isNaN(n) || n < 0){ render(); return; }
    if(n === 0) neu.pos.splice(Number(x), 1);
    else { const p = neu.pos[Number(x)]; if(p) p.menge = n; }
    render();
  },
  nrVorschau: () => {
    const p = $("nrPraefix"), t = $("rTyp"); if(p && t) p.textContent = radPraefix(t.value, formEig());
    vorschauNummer(); ukBoxAktualisieren();
  },
  /* Eigentümer im Rad-Formular gewechselt: bei neuen Rädern Nummernfeld neu (eigene Reihe des Kostenträgers) */
  nrEig: () => {
    const box = $("nrWahlBox"); if(!box) return;
    box.innerHTML = nummernWahl("rad", 0, wert("rTyp") || "Bahn", formEig());
    vorschauNummer();
  },
  ktKzVorschau: v => { const e = $("ktKzVorschau"); if(e) e.innerHTML = ktKuerzelVorschau(v); },
  radNrVorschau: () => radNrVorschau(),
  nrBuch: (v, x, el) => { if(el) el.dataset.selbst = el.value ? "1" : ""; vorschauNummer(); ukBoxAktualisieren(); },
  /* Name der neuen Kategorie: schlägt den Anfangsbuchstaben vor, solange er frei ist
     und der Buchstabe nicht selbst eingetragen wurde. */
  nrKatName: v => {
    const e = $("nrBuch"); if(!e || e.dataset.selbst === "1") return;
    const ersterB = (String(v).trim().normalize("NFD").replace(/[^A-Za-z]/g, "")[0] || "").toUpperCase();
    e.value = ersterB && !katBelegt(ersterB) ? ersterB : "";
    vorschauNummer(); ukBoxAktualisieren();
  },
  nrEigen: () => ukBoxAktualisieren(),
  /* Mehr → Kategorien: Nummer nach Merkmal (ab 22.7.0, Werkstatt-Manager) */
  katNrMk: (v, x) => {
    const m = v ? mkMerkmal(v) : null;
    aktion(() => aendern("kategorie", "buchstabe=eq." + encodeURIComponent(x), { nummer_merkmal_id:m ? m.id : null }),
           m ? "Neue Ausrüstungsteile: Nummer je „" + m.name + "“" : "Wieder eine Nummernreihe für alle");
  },
  etVorlage: v => {
    const vo = vorlage(v), f = $("etStartFeld"), i = $("etStart"), c = $("etCodeFeld"), mc = $("etMitCodeFeld"), cb = $("etMitCode");
    if(f) f.hidden = vo.seite !== "A4";
    if(mc) mc.hidden = !!vo.tasche;
    if(c) c.hidden = !!vo.tasche || !!(cb && !cb.checked);
    if(i){ i.max = felderJeSeite(vo); if(Number(i.value) > felderJeSeite(vo)) i.value = 1; }
    const bl = $("etBandLaenge");
    if(bl){ bl.hidden = !vo.band; if(vo.band) bl.textContent = "Band: " + bandLaengeText(vo, Number(bl.dataset.n) || 0) + ($("etKopien") ? " (je Kopie)" : "") + " — „als Bild“ gibt die Etiketten am Stück mit Schnittstrichen (je Bild höchstens " + BAND_MAX_MM + " mm)."; }
  },
  etMitCode: () => { const c = $("etCodeFeld"), cb = $("etMitCode"), vo = vorlage(wert("etVorlage")); if(c) c.hidden = !!vo.tasche || !!(cb && !cb.checked); },
  artGruppe: v => {
    artikelSichtbar();
    const g = $("nrGruppe"), k = $("nrKat");
    if(!g || !GRUPPE_FUER_ART[v]) return;
    g.value = String(GRUPPE_FUER_ART[v]);
    if(k){ const alt = k.value; k.innerHTML = kategorieOptionen(GRUPPE_FUER_ART[v]); k.value = alt; }
    vorschauNummer();
  },
  nrKat: v => {
    const box = $("nrNeu"); if(box) box.hidden = v !== "_neu";
    if(v === "_neu"){ const e = $("nrKatName") || $("nrBuch"); if(e) e.focus(); }
    vorschauNummer();
    ukBoxAktualisieren();
    if($("aGroessen")) artikelSichtbar();   // Größen beim Werkstattmaterial (ab 21.4.0)
  },
  invZahl: (v, x) => invSetzen(x, v),
  fotoDatei: (v, x, el) => {
    const dateien = Array.from(el.files || []); el.value = "";
    if(!dateien.length) return;
    const tid = Number(x), da = Array.isArray(fotoCache[tid]) ? fotoCache[tid].length : 0, frei = Math.max(FOTOS_PRO_TICKET - da, 0);
    if(dateien.length > frei){
      toast(frei ? "Höchstens " + FOTOS_PRO_TICKET + " Fotos pro Ticket — es werden nur " + frei + " gespeichert." : "Das Ticket hat schon " + FOTOS_PRO_TICKET + " Fotos.", true);
      dateien.splice(frei);
      if(!dateien.length) return;
    }
    aktion(async () => {
      delete fotoCache[tid];
      let n = 0;
      for(const d of dateien){ await fotoHochladen(tid, await fotoAufbereiten(d), bearbeiter); n++; }
      return n;
    }, n => n + (n === 1 ? " Foto" : " Fotos") + " gespeichert");
  },
  nFoto: async (v, x, el) => {
    const dateien = Array.from(el.files || []); el.value = "";
    for(const d of dateien){
      if(offline && neu.fotos.length >= FOTOS_OFFLINE){ toast("Offline höchstens " + FOTOS_OFFLINE + " Fotos.", true); break; }
      if(neu.fotos.length >= FOTOS_PRO_TICKET){ toast("Höchstens " + FOTOS_PRO_TICKET + " Fotos pro Ticket.", true); break; }
      try{ neu.fotos.push(await fotoAufbereiten(d)); }catch(e){ toast(e.message, true); }
    }
    render();
  },
  nOrtWahl: v => { neu.arbeitsort = v; render(); },
  nZuweisen: v => { neu.zuweisen = v; render(); },
  grOrt: v => { if(grForm) formGroessen(grForm.code, grForm.art, v); },
  leihSportler: v => { if(leih) leih.sportler = v; },
  leihOrt: v => { if(leih){ leih.ort = v; leihZeichnen(); } },
  leihArtikel: v => { if(leih){ leih.code = v; leihZeichnen(); } },
  leihNotiz: v => { if(leih) leih.notiz = v; },
  rueckSportler: v => { if(rueck){ rueck.sportler = v; rueckZeichnen(); } },
  invOrt: (v, x) => { const e = $("fMenge"), b = bestand(x); if(e) e.placeholder = "bisher " + zahl(b ? amOrt(b, v) : 0); },
  kofferSoll: (v, x) => {
    const [c, o] = x.split("|"), s = Number(String(v).replace(",", "."));
    if(isNaN(s) || s < 0) return;
    if(s === 0){ A.kofferWeg(x); return; }
    aktion(() => aendern("koffer_soll", "code=eq." + encodeURIComponent(c) + "&ort=eq." + encodeURIComponent(o), { soll:s }), "Soll gespeichert");
  },
  kofferNeu: (v, x) => { if(v) aktion(() => neuIn("koffer_soll", { code:v, ort:x, soll:1 }), "Zur Packliste hinzugefügt"); },
  stueckOrt: (v, x) => {
    const d = v.indexOf("rad:") === 0 ? { ort:"am Rad", rad_id:v.slice(4) } : { ort:v, rad_id:null };
    aktion(() => aendern("stueck", "nummer=eq." + encodeURIComponent(x), d), x + " umgebucht");
  },
  stueckZustand: async (v, x) => {
    const r = await aktion(() => aendern("stueck", "nummer=eq." + encodeURIComponent(x), { zustand:v }), "Zustand: " + zustandText(v));
    if(r === undefined) return;
    if((v === "zu prüfen" || v === "defekt") && !stueckTicket(x)) stueckTicketForm(x, v);
  },
  radFahrer: (v, x) => aktion(() => rpc("rad_zuordnen", { p_rad:x, p_sportler: v ? Number(v) : null }), "Fahrer geändert")
};

/* Organisation, Änderungsprotokoll, Zuständige (ab 22.0.0; Ansichten in verwaltung.js) */
Object.assign(C, {
  /** Zuständiger Mechaniker beim Sportler (ab 22.0.0) */
  sportlerZust: (v, x) => {
    const n = v ? Number(v) : null;
    aktion(() => aendern("sportler", "id=eq." + x, { zustaendig_konto_id:n }), n ? wkName(n) + " ist zuständig" : "Niemand mehr zuständig");
  }
});
Object.assign(A, {
  orgBearbeiten: () => orgForm(),
  orgSpeichern: async () => {
    const n = wert("orgName"), kz = wert("orgKz").toUpperCase().replace(/\s+/g, ""), km = wert("orgKMail").toLowerCase();
    if(!n){ toast("Name fehlt.", true); return; }
    if(!/^[A-Z0-9]{2,4}$/.test(kz)){ toast("Kürzel: 2–4 Buchstaben oder Ziffern.", true); return; }
    if(km && !mailGueltig(km)){ toast("Bitte eine gültige E-Mail-Adresse eingeben.", true); return; }
    const r = await kontoRpc("org_aendern", { p_name:n, p_kuerzel:kz, p_kontakt_name:wert("orgKName") || null, p_kontakt_mail:km || null }, () => {});
    if(r === undefined) return;
    orgCache = undefined; modalZu(); toast("Gespeichert"); render();
  },
  orgManager: async x => {
    const m = (orgCache && orgCache.mitglieder || []).find(y => y.konto_id === Number(x)); if(!m) return;
    if(m.org_manager && !confirm(m.name + " ist dann kein Organisations-Manager mehr. Die Rollen an den Standorten bleiben. Weiter?")) return;
    if(!m.org_manager && !confirm(m.name + " bekommt an allen Standorten der Organisation die Rechte eines Werkstatt-Managers. Weiter?")) return;
    const r = await kontoRpc("org_manager_setzen", { p_konto:m.konto_id, p_ja:!m.org_manager }, () => {});
    if(r === undefined) return;
    orgCache = undefined; toast("Gespeichert"); render();
  },
  protFilter: x => { view.protFilter = x || ""; render(); },
  protMehr: () => protLaden(true)
});
