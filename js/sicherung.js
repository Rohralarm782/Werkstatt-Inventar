/* js/sicherung.js — Datensicherung zum Herunterladen (ab 22.22.0)
   Eine Excel-Datei mit allen Daten des Standorts (ohne Fotos und Zugänge):
   vorn lesbare Blätter, dahinter ausgeblendete Blätter „roh_…“ mit den
   vollständigen Tabellen, aus denen sich der Standort wieder aufbauen lässt.
   Manager werden beim Öffnen erinnert, wenn die letzte Sicherung des
   Standorts älter ist als ihr eigener Abstand in Wochen und sich seitdem
   etwas geändert hat (sicherung_info in der Datenbank, kommt mit ich()).
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

const XLSX_TYP = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
let sicherungDatei = null;   // { name, blob, zeit } der gerade erstellten Datei

function sicherungInfo(){ return (ICH && ICH.sicherung) || null; }
function sicherungSchluessel(){ return (ICH ? ICH.konto_id : "") + ":" + GERAET.standort; }
function sicherungText(){
  const i = sicherungInfo(); if(!i) return "";
  if(!i.gesichert_am) return "Noch nie gesichert";
  const t = Math.round((heute() - new Date(new Date(i.gesichert_am).setHours(0, 0, 0, 0))) / 86400000);
  return "Letzte Sicherung " + (t <= 0 ? "heute" : t === 1 ? "gestern" : "vor " + t + " Tagen");
}
/** Hinweis oben in der App; „Später“ blendet ihn auf diesem Gerät eine Woche lang aus (ab 22.27.6). */
function sicherungBanner(){
  const i = sicherungInfo();
  if(offline || !i || !i.faellig || (lies("wSichSpaeter", {})[sicherungSchluessel()] || "") > iso(heute())) return "";
  return '<div class="banner gelb kurz"><span>' + (i.gesichert_am ? sicherungText() + ", seitdem wurde etwas geändert." : "Eure Daten wurden noch nie gesichert.") + '</span>' +
         '<span><button class="btn small" data-a="sicherungStart">sichern</button> <button class="btn small link" data-a="sicherungSpaeter">später</button></span></div>';
}

/* ---------- Mehr → Datensicherung (Werkstatt-Manager) ---------- */
function sicherungVerw(){
  const i = sicherungInfo();
  if(!i) return '<div class="leer">Die Datenbank ist noch nicht aktualisiert.</div>';
  const an = num(i.wochen) > 0;
  return '<div class="card"><p style="margin-top:0"><strong>' + sicherungText() + '</strong>' +
      (i.gesichert_am ? '<br><span class="sub">' + new Date(i.gesichert_am).toLocaleString("de-DE", { dateStyle:"medium", timeStyle:"short" }) + (i.gesichert_von ? " · " + esc(i.gesichert_von) : "") + '</span>' : '') + '</p>' +
    '<p class="sub">Eine Excel-Datei mit allen Daten dieses Standorts: Bestand, Räder, Ausrüstung, Tickets, Buchungen, Sportler, Rechnungen. Fotos sind nicht dabei.</p>' +
    '<button class="btn primary" data-a="sicherungStart">Jetzt sichern</button>' +
    '<p class="sub" style="margin-bottom:0">Die Datei enthält Namen von Sportlern. Bitte nur dort ablegen, wo niemand Fremdes herankommt.</p></div>' +
    '<div class="card"><h3 style="margin-top:0">Erinnerung</h3>' +
    '<label class="row" style="gap:8px;margin-bottom:12px"><input type="checkbox" id="siAn"' + (an ? " checked" : "") + ' style="width:auto"> Beim Öffnen der App an die Sicherung erinnern</label>' +
    feld("Alle wie viele Wochen?", "siWochen", an ? i.wochen : 2, "number", ' min="1" step="1" inputmode="numeric"') +
    '<button class="btn" data-a="sicherungEinstellen">Speichern</button>' +
    '<p class="sub" style="margin:12px 0 0">Gilt nur für dich. Du wirst nur erinnert, wenn sich seit der letzten Sicherung etwas geändert hat. Sichert jemand anderes aus eurem Team diesen Standort, zählt das auch für dich.</p></div>';
}

/* ---------- Datei erstellen und speichern ---------- */
async function sicherungErstellen(){
  if(offline){ toast("Offline — sichern geht erst wieder mit Netz.", true); return; }
  if(!(await werMachtDas())) return;
  if(!darf("manager")){ toast("Sichern können nur Werkstatt-Manager.", true); return; }
  modal('<h3>Datensicherung</h3><p class="sub">Datei wird erstellt …</p>');
  try{
    const d = await rpc("sicherung_daten");
    const kz = ((STANDORT && STANDORT.kuerzel) || "Werkstatt");
    sicherungDatei = { name:"Werkstatt-Sicherung_" + kz + "_" + iso(new Date(d.zeit)) + ".xlsx", blob:await xlsxBauen(sicherungBlaetter(d)), zeit:d.zeit };
  }catch(e){
    modalZu();
    if(e instanceof AbgemeldetFehler){ DB = null; ICH = null; render(); }
    toast(e instanceof NetzFehler ? "Keine Verbindung — bitte nochmal versuchen." : e.message, true);
    return;
  }
  // Zweiter Tipp nötig: Teilen und Speichern erlauben Handys nur direkt nach einem Tipp
  const kb = Math.max(1, Math.round(sicherungDatei.blob.size / 1024));
  const teilen = sicherungTeilbar();
  modal('<h3>Datensicherung ist fertig</h3><p><strong>' + esc(sicherungDatei.name) + '</strong><br><span class="sub">' + zahl(kb) + ' KB · ohne Fotos</span></p>' +
    '<p class="sub">Die Datei landet bei den Downloads. Von dort kannst du sie z. B. in OneDrive oder auf einen anderen Rechner legen. Sie enthält Namen von Sportlern, bitte nicht offen herumliegen lassen.</p>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
    (teilen ? '<button class="btn" data-a="sicherungTeilen">Teilen …</button>' : '') +
    '<button class="btn primary" data-a="sicherungLaden">Speichern</button></div>');
}
function sicherungFile(){ return new File([sicherungDatei.blob], sicherungDatei.name, { type:XLSX_TYP }); }
function sicherungTeilbar(){ try{ return !!(navigator.share && navigator.canShare && navigator.canShare({ files:[sicherungFile()] })); }catch(e){ return false; } }
function sicherungMerken(){
  const zeit = sicherungDatei.zeit; sicherungDatei = null;
  return aktion(() => rpc("sicherung_erledigt", { p_zeit:zeit }), "Sicherung gespeichert");
}

/* ---------- Blätter ----------
   Lesbares Blatt: { name, spalten:[[Titel, Funktion(zeile)]], zeilen }
   Werte: Text, Zahl, true/false, null oder { d:Date, zeit:true|false }. */
function siTag(s){ return s ? { d:new Date(String(s).slice(0, 10) + "T00:00:00") } : null; }
function siZeit(s){ return s ? { d:new Date(s), zeit:true } : null; }
function siJa(b){ return b == null ? null : b ? "ja" : "nein"; }
function sicherungBlaetter(d){
  const l = k => Array.isArray(d[k]) ? d[k] : [];
  const nach = (k, feldName) => { const m = new Map(); l(k).forEach(x => m.set(x[feldName], x)); return m; };
  const sp = nach("sportler", "id"), art = nach("artikel", "code"), rd = nach("rad", "id"), st = nach("stueck", "nummer"),
        kat = nach("kategorie", "buchstabe"), tg = nach("tag", "id"), rg = nach("rechnung", "id");
  const name = id => { const x = sp.get(id); return x ? x.name : null; };
  const artName = c => { const x = art.get(c); return x ? x.name : null; };
  const radBez = id => { const x = rd.get(id); return x ? x.bezeichnung : null; };
  const katName = c => { const k = kat.get(stueckKategorie(c)); return k ? k.name : null; };
  const tags = (k, f, wert) => l(k).filter(x => x[f] === wert).map(x => (tg.get(x.tag_id) || {}).name).filter(Boolean).join(", ");
  const ticketStuecke = new Map(); l("ticket_stueck").forEach(x => ticketStuecke.set(x.ticket_id, (ticketStuecke.get(x.ticket_id) || []).concat(x.nummer)));
  const best = nach("bestand", "code"), orte = [...new Set(l("bestand_ort").map(x => x.ort))].sort((a, b) => a.localeCompare(b, "de"));
  const jeOrt = new Map(); l("bestand_ort").forEach(x => jeOrt.set(x.code + "|" + x.ort, x.menge));
  const fahrer = new Map(); l("zuordnung").forEach(z => { if(!z.gueltig_bis) fahrer.set(z.rad_id, z.sportler_id); });
  const S = (d.standort || [])[0] || {};
  const blaetter = [
    { name:"Räder", zeilen:l("rad"), spalten:[["Nummer", r => r.id], ["Bezeichnung", r => r.bezeichnung], ["Typ", r => r.typ], ["Marke", r => r.marke], ["Größe", r => r.groesse],
      ["Merkmale", r => mkText(r, zielRad(r.typ), true)], ["Rahmennummer", r => r.rahmennummer], ["Fahrer", r => name(fahrer.get(r.id))],
      ["Eigentümer", r => r.eigentuemer_extern || (r.eigentuemer_fahrer ? "Fahrer selbst" : name(r.eigentuemer_id))], ["Ort", r => r.ort], ["Aktiv", r => siJa(r.aktiv)], ["Notiz", r => r.notiz]] },
    { name:"Ausrüstung", zeilen:l("stueck"), spalten:[["Nummer", s => s.nummer], ["Kategorie", s => katName(s.nummer)], ["Typ", s => s.typ], ["Marke", s => s.marke], ["Detail", s => s.detail],
      ["Merkmale", s => mkText(s, zielVon("stueck", s), true)], ["Tags", s => tags("stueck_tag", "nummer", s.nummer)], ["Ort", s => s.ort], ["Am Rad", s => s.rad_id], ["Sportler", s => name(s.sportler_id)],
      ["Zustand", s => s.zustand], ["Seriennummer", s => s.seriennummer], ["Kaufdatum", s => siTag(s.kaufdatum)], ["Wert €", s => s.wert], ["Notiz", s => s.notiz]] },
    { name:"Bedarf", zeilen:l("artikel"), spalten:[["Nummer", a => a.code], ["Name", a => a.name], ["Marke", a => a.marke], ["Kategorie", a => katName(a.code)], ["Merkmale", a => mkText(a, zielVon("artikel", a), true)],
      ["Tags", a => tags("artikel_tag", "code", a.code)], ["Einheit", a => a.einheit], ["Preis €", a => a.preis], ["Mindestbestand", a => a.mindestbestand], ["Gesamt", a => (best.get(a.code) || {}).gesamt], ["Frei", a => (best.get(a.code) || {}).frei]]
      .concat(orte.map(o => [o, a => jeOrt.get(a.code + "|" + o)]), [["Lieferant", a => a.lieferant], ["Bestellnummer", a => a.bestellnummer], ["Shop", a => a.shop_link], ["Aktiv", a => siJa(a.aktiv)]]) },
    { name:"Tickets", zeilen:l("ticket"), spalten:[["Ticket", t => tnr(t.id)], ["Angelegt", t => siZeit(t.angelegt)], ["Status", t => t.status], ["Rad", t => t.rad_id], ["Rad-Bezeichnung", t => radBez(t.rad_id)],
      ["Ausrüstung", t => (ticketStuecke.get(t.id) || []).join(", ")], ["Fahrer", t => name(t.fahrer_id)], ["Problem", t => t.problem], ["Fahrbereit", t => siJa(t.fahrbereit)], ["Aufwand", t => t.aufwand],
      ["Fertig bis", t => siTag(t.soll_fertig)], ["Anlass", t => t.anlass], ["Kostenträger", t => name(t.kostentraeger_id)], ["Arbeitsort", t => t.arbeitsort], ["Angelegt von", t => t.angelegt_von],
      ["In Arbeit bei", t => t.uebernommen_von], ["Erledigt am", t => siZeit(t.erledigt_am)], ["Erledigt von", t => t.erledigt_von], ["Storniert am", t => siZeit(t.storniert_am)]] },
    { name:"Ticket-Schritte", zeilen:l("ticket_position"), spalten:[["Ticket", p => tnr(p.ticket_id)], ["Schritt", p => p.titel || artName(p.code)], ["Artikel", p => p.code], ["Menge", p => p.menge], ["Minuten", p => p.dauer_min],
      ["Status", p => p.status], ["Erledigt am", p => siZeit(p.erledigt_am)], ["Erledigt von", p => p.erledigt_von]] },
    { name:"Buchungen", zeilen:l("buchung"), spalten:[["Buchung", b => b.id], ["Zeit", b => siZeit(b.zeit)], ["Art", b => b.art], ["Artikel", b => b.code], ["Name", b => artName(b.code)], ["Größe", b => b.groesse], ["Menge", b => b.menge], ["Ort", b => b.ort],
      ["Sportler", b => name(b.sportler_id)], ["Ticket", b => b.ticket_id ? tnr(b.ticket_id) : null], ["Einzelpreis €", b => b.einzelpreis], ["Abrechnen", b => siJa(b.abrechnen)],
      ["Rechnung", b => (rg.get(b.rechnung_id) || {}).nummer], ["Storno von", b => b.storno_von], ["Gebucht von", b => b.bearbeiter], ["Notiz", b => b.notiz]] },
    { name:"Bestellungen", zeilen:l("bestellung"), spalten:[["Artikel", b => b.code], ["Name", b => artName(b.code)], ["Menge", b => b.menge], ["Bestellt am", b => siZeit(b.bestellt_am)], ["Bestellt von", b => b.bearbeiter], ["Erhalten am", b => siZeit(b.erhalten_am)]] },
    { name:"Sportler", zeilen:l("sportler"), spalten:[["Name", s => s.name], ["Art", s => s.art === "kostentraeger" ? "Kostenträger" : "Sportler"], ["Kürzel", s => s.kuerzel], ["Wird berechnet", s => siJa(s.abrechnen)], ["Aktiv", s => siJa(s.aktiv)]] },
    { name:"Rechnungen", zeilen:l("rechnung"), spalten:[["Nummer", r => r.nummer], ["Datum", r => siTag(r.datum)], ["Empfänger", r => name(r.sportler_id)], ["Von", r => siTag(r.von)], ["Bis", r => siTag(r.bis)], ["Summe €", r => r.summe], ["Status", r => r.status], ["Storniert am", r => siZeit(r.storniert_am)], ["Storno-Grund", r => r.storno_grund]] },
    { name:"Fahrer-Verlauf", zeilen:l("zuordnung"), spalten:[["Rad", z => z.rad_id], ["Bezeichnung", z => radBez(z.rad_id)], ["Fahrer", z => name(z.sportler_id)], ["Ab", z => siTag(z.gueltig_ab)], ["Bis", z => siTag(z.gueltig_bis)]] },
    { name:"Sitzpositionen", zeilen:l("sitzposition"), spalten:[["Rad", s => s.rad_id], ["Art", s => s.art === "tt" ? "Zeitfahren" : "Standard"], ["Lenker", s => s.stueck_nummer], ["Sattelhöhe", s => s.sattelhoehe], ["Sattelversatz", s => s.sattelversatz], ["Lenker vorne", s => s.lenker_vorne],
      ["Vorbau", s => s.vorbau], ["Spacer", s => s.spacer], ["Reichweite", s => s.reichweite], ["Erhöhung", s => s.erhoehung], ["Angelegt", s => siZeit(s.angelegt)], ["Von", s => s.angelegt_von], ["Notiz", s => s.notiz]] },
    { name:"Übergaben", zeilen:l("uebergabe"), spalten:[["Zeit", u => siZeit(u.zeit)], ["Art", u => u.art === "ausgabe" ? "Ausgabe" : "Rückgabe"], ["Rad", u => u.rad_id], ["Ausrüstung", u => u.stueck_nummer || (u.teile || []).join(", ")], ["Sportler", u => name(u.sportler_id)], ["Zustand", u => u.zustand], ["Notiz", u => u.notiz]] },
    { name:"Koffer", zeilen:l("koffer_soll"), spalten:[["Koffer", k => k.ort], ["Artikel", k => k.code], ["Name", k => artName(k.code)], ["Soll", k => k.soll], ["Ist", k => jeOrt.get(k.code + "|" + k.ort) || 0]] },
    { name:"Termine", zeilen:l("termin"), spalten:[["Datum", t => siTag(t.datum)], ["Name", t => t.name], ["Koffer", t => t.koffer], ["Notiz", t => t.notiz]] }
  ].map(b => ({ name:b.name, titel:b.spalten.map(s => s[0]), zeilen:b.zeilen.map(z => b.spalten.map(s => s[1](z))) }));
  const info = { name:"Info", titel:["Datensicherung", ""], zeilen:[
    ["Werkstatt", S.name], ["Stand der Daten", siZeit(d.zeit)], ["Erstellt von", ICH ? ICH.name : null], ["App-Version", APP_VERSION], ["Nicht enthalten", "Fotos, Konten und Passwörter"],
    ["Zum Wiederherstellen", "Die ausgeblendeten Blätter „roh_…“ enthalten alle Daten vollständig. Datei bitte unverändert aufheben."], [null, null], ["Blatt", "Zeilen"]
  ].concat(blaetter.map(b => [b.name, b.zeilen.length])) };
  // Vollständige Tabellen, unverändert (Datum als Text, Listen und Merkmale als JSON)
  const roh = Object.keys(d).filter(k => Array.isArray(d[k]) && d[k].length).map(k => {
    const zeilen = d[k].map(z => z && typeof z === "object" ? z : { wert:z });   // personen ist eine reine Namensliste
    const sp2 = [...new Set(zeilen.flatMap(z => Object.keys(z)))];
    return { name:"roh_" + k, versteckt:true, titel:sp2, zeilen:zeilen.map(z => sp2.map(s => z[s] !== null && typeof z[s] === "object" ? JSON.stringify(z[s]) : z[s])) };
  });
  return [info].concat(blaetter, roh);
}

/* ---------- Excel-Datei selbst schreiben (keine Bibliothek) ----------
   Texte stehen als inlineStr in der Datei, also nie als Formel. */
function xlsxText(s){
  // Steuerzeichen und halbe Emojis sind in XML verboten; Excel erlaubt 32767 Zeichen je Zelle
  return esc(String(s).slice(0, 32767).replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g, "")
    .replace(/[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(^|[^\uD800-\uDBFF])[\uDC00-\uDFFF]/g, "$1"));
}
function xlsxSpalte(i){ let s = ""; for(i++; i > 0; i = Math.floor((i - 1) / 26)) s = String.fromCharCode(65 + (i - 1) % 26) + s; return s; }
function xlsxZelle(v, ref, stil){
  if(v === null || v === undefined) return "";
  if(typeof v === "number" && isFinite(v)) return '<c r="' + ref + '"><v>' + v + '</v></c>';
  if(typeof v === "boolean") return '<c r="' + ref + '" t="b"><v>' + (v ? 1 : 0) + '</v></c>';
  if(v.d instanceof Date){
    if(isNaN(v.d)) return "";
    // Excel zählt Tage seit 30.12.1899 in Ortszeit
    const t = Date.UTC(v.d.getFullYear(), v.d.getMonth(), v.d.getDate(), v.zeit ? v.d.getHours() : 0, v.zeit ? v.d.getMinutes() : 0, v.zeit ? v.d.getSeconds() : 0) / 86400000 + 25569;
    return '<c r="' + ref + '" s="' + (v.zeit ? 3 : 2) + '"><v>' + t + '</v></c>';
  }
  return '<c r="' + ref + '" t="inlineStr"' + (stil ? ' s="' + stil + '"' : '') + '><is><t xml:space="preserve">' + xlsxText(v) + '</t></is></c>';
}
function xlsxBlatt(b){
  const breite = b.titel.map((t, i) => Math.min(50, Math.max(8, String(t || "").length + 3,
    ...b.zeilen.slice(0, 200).map(z => z[i] == null ? 0 : z[i].d ? (z[i].zeit ? 17 : 12) : String(z[i]).length + 2))));
  const zeile = (z, n, stil) => '<row r="' + n + '">' + z.map((v, i) => xlsxZelle(v, xlsxSpalte(i) + n, stil)).join("") + '</row>';
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
    '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>' +
    '<cols>' + breite.map((w, i) => '<col min="' + (i + 1) + '" max="' + (i + 1) + '" width="' + w + '" customWidth="1"/>').join("") + '</cols>' +
    '<sheetData>' + zeile(b.titel, 1, 1) + b.zeilen.map((z, i) => zeile(z, i + 2)).join("") + '</sheetData></worksheet>';
}
async function xlsxBauen(blaetter){
  const kopf = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n', pk = "http://schemas.openxmlformats.org/package/2006/", od = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
  const zip = await anhZip([
    ["[Content_Types].xml", kopf + '<Types xmlns="' + pk + 'content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>' +
      '<Override PartName="/xl/workbook.xml" ContentType="' + XLSX_TYP + '.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' +
      blaetter.map((b, i) => '<Override PartName="/xl/worksheets/sheet' + (i + 1) + '.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join("") + '</Types>'],
    ["_rels/.rels", kopf + '<Relationships xmlns="' + pk + 'relationships"><Relationship Id="rId1" Type="' + od + '/officeDocument" Target="xl/workbook.xml"/></Relationships>'],
    ["xl/workbook.xml", kopf + '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="' + od + '"><sheets>' +
      blaetter.map((b, i) => '<sheet name="' + esc(b.name) + '" sheetId="' + (i + 1) + '"' + (b.versteckt ? ' state="hidden"' : '') + ' r:id="rId' + (i + 1) + '"/>').join("") + '</sheets></workbook>'],
    ["xl/_rels/workbook.xml.rels", kopf + '<Relationships xmlns="' + pk + 'relationships">' +
      blaetter.map((b, i) => '<Relationship Id="rId' + (i + 1) + '" Type="' + od + '/worksheet" Target="worksheets/sheet' + (i + 1) + '.xml"/>').join("") +
      '<Relationship Id="rId' + (blaetter.length + 1) + '" Type="' + od + '/styles" Target="styles.xml"/></Relationships>'],
    // Stile: 0 normal, 1 Kopfzeile fett, 2 Datum, 3 Datum mit Uhrzeit
    ["xl/styles.xml", kopf + '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="2"><numFmt numFmtId="164" formatCode="dd\\.mm\\.yyyy"/><numFmt numFmtId="165" formatCode="dd\\.mm\\.yyyy\\ hh:mm"/></numFmts>' +
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>' +
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>' +
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Standard" xfId="0" builtinId="0"/></cellStyles></styleSheet>']
  ].concat(blaetter.map((b, i) => ["xl/worksheets/sheet" + (i + 1) + ".xml", xlsxBlatt(b)])));
  return new Blob([zip], { type:XLSX_TYP });
}

Object.assign(A, {
  sicherungStart: () => sicherungErstellen(),
  sicherungSpaeter: () => {
    const s = lies("wSichSpaeter", {}), bis = heute(); bis.setDate(bis.getDate() + 7);
    s[sicherungSchluessel()] = iso(bis);   // ab diesem Tag wieder zeigen
    try{ localStorage.setItem("wSichSpaeter", JSON.stringify(s)); }catch(e){}
    render();
    toast("Erinnerung kommt in einer Woche wieder");
  },
  sicherungLaden: () => {
    if(!sicherungDatei) return;
    const url = URL.createObjectURL(sicherungDatei.blob), a = document.createElement("a");
    a.href = url; a.download = sicherungDatei.name; document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
    sicherungMerken();
  },
  sicherungTeilen: async () => {
    if(!sicherungDatei) return;
    try{ await navigator.share({ files:[sicherungFile()], title:"Werkstatt-Sicherung" }); }
    catch(e){ if(!e || e.name !== "AbortError") toast("Teilen ging nicht — bitte „Speichern“ nehmen.", true); return; }
    sicherungMerken();
  },
  sicherungEinstellen: () => {
    const an = $("siAn").checked, w = Number(wert("siWochen"));
    if(an && !(Number.isInteger(w) && w >= 1 && w <= 9999)){ toast("Bitte eine ganze Zahl ab 1 eintragen.", true); return; }
    aktion(() => rpc("sicherung_einstellen", { p_wochen:an ? w : 0 }), an ? "Erinnerung " + (w === 1 ? "jede Woche" : "alle " + w + " Wochen") : "Keine Erinnerung mehr");
  }
});
