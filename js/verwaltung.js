/* js/verwaltung.js — Verwaltung und Mehr: Stammdaten, Abrechnung, Lagerorte, Formulare,
   automatische Nummern, Rechnung drucken.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

/* ===============================================================
   Verwaltung — Stammdaten, Trainer, Rechnungen, Export
   ===============================================================*/
/** Verwaltung → Etiketten: Druckliste und Sammel-Auswahl (z. B. zum Start alles auf einmal). */
function etikettenVerw(){
  const dl = druckliste(), anz = drucklisteAnzahl();
  const bv = bandVorlage();
  let h = '<div class="card"><div class="row wrapr" style="gap:8px"><strong>Druckliste · ' + anz + ' Etikett' + (anz === 1 ? '' : 'en') + '</strong><span class="sp"></span>' +
          (dl.length ? '<button class="btn small" data-a="dlLeeren">leeren</button><button class="btn small primary" data-a="dlDrucken">Drucken …</button>' : '') + '</div>';
  if(anz && bv) h += '<p class="sub" style="margin:4px 0 0">Band: ' + esc(bandLaengeText(bv, anz)) + '</p>';
  if(dl.length){
    h += '<div class="liste" style="margin-top:8px">';
    dl.forEach(e => {
      const it = etikettAus(e);
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(it ? it.titel : e.id) + '</strong> <span class="sub">' + esc(it ? it.zeile : "gibt es nicht mehr") + '</span></div>' +
           ((e.n || 1) > 1 ? '<span class="chip grau">× ' + e.n + '</span>' : '') +
           '<button class="btn small link" data-a="dlEntfernen" data-x="' + esc(e.typ + "|" + e.id) + '">entfernen</button></div>';
    });
    h += '</div>';
  } else h += '<p class="sub" style="margin:6px 0 0">Leer. Etiketten sammeln mit „auf Druckliste“ im Druck-Dialog oder unten auswählen.</p>';
  h += '</div>';

  // Sammel-Auswahl
  const block = (key, titel, zeilen) => {
    if(!zeilen.length) return "";
    let b = '<div class="card"><div class="row wrapr" style="gap:8px"><strong>' + titel + '</strong><span class="sp"></span>' +
            '<span style="white-space:nowrap"><button class="btn small link" data-a="dlAlle" data-x="' + key + '">alle</button> <button class="btn small link" data-a="dlKeine" data-x="' + key + '">keine</button></span></div><div class="liste" style="margin-top:6px">';
    zeilen.forEach(z => b += '<label class="eintrag" style="cursor:pointer"><input type="checkbox" data-dl="' + key + '" value="' + esc(z.wert) + '" style="width:20px;height:20px">' +
                            '<div class="txt">' + z.html + '</div></label>');
    return b + '</div></div>';
  };
  h += '<h2 class="sec">Etiketten auswählen</h2>';
  h += block("rad", "Räder (QR → neues Ticket)", (DB.raeder||[]).filter(r => r.aktiv).map(r => ({ wert:"rad|" + r.id, html:'<strong>' + esc(r.id) + '</strong> ' + esc(r.bezeichnung) + (r.fahrer ? ' <span class="sub">· ' + esc(r.fahrer) + '</span>' : '') })));
  const teile = (DB.stueck||[]).filter(s => s.ort !== "ausgemustert").sort((a, b) => a.nummer.localeCompare(b.nummer, "de", { numeric:true }));
  const gruppen = {}, reihe = [];
  teile.forEach(s => { const k = serienSchluessel(s); if(!gruppen[k]){ gruppen[k] = []; reihe.push(k); } gruppen[k].push(s); });
  h += block("stueck", "Ausrüstung", reihe.map(k => { const g = gruppen[k];
    return { wert:g.map(s => "stueck|" + s.nummer).join(","), html:(g.length > 1 ? '<strong>' + g.length + '×</strong> ' : '<strong>' + esc(g[0].nummer) + '</strong> ') + esc(g[0].typ) + (g[0].marke ? ' · ' + esc(g[0].marke) : '') +
             (g.length > 1 ? ' <span class="sub">· ' + esc(nummernText(g.map(s => s.nummer))) + '</span>' : '') }; }));
  h += block("artikel", "Lager-Artikel (Regal-Etiketten)", (DB.artikel||[]).filter(a => a.aktiv && a.art !== "Pauschale").map(a => ({ wert:"artikel|" + a.code, html:'<strong>' + esc(a.code) + '</strong> ' + esc(a.name) })));
  h += '<button class="btn primary voll" data-a="dlAuswahl">Auswahl zur Druckliste</button>';
  h += '<p class="sub">Die Druckliste liegt auf diesem Gerät. Drucken füllt die Bögen der Reihe nach — beim angefangenen Bogen das erste freie Feld angeben.</p>';
  return h;
}


function sportlerVerw(){
  if(darf("manager") && kontenCache === undefined) ladeKonten();   // für „hat Zugang“ (ab 21.14.2)
  if(wkKonten === undefined && DB.sportler.length && "zustaendig_konto_id" in DB.sportler[0]) wkKontenLaden().then(render);   // Zuständige (ab 22.0.0)
  let h = '<div class="card"><span class="lbl">Neu anlegen</span><input type="text" id="sName" placeholder="Name, z. B. Anna Muster oder RST Dassow">' +
          '<div class="row wrapr" style="gap:8px;margin-top:8px"><button class="btn primary" data-a="sportlerNeu" data-x="sportler">als Sportler</button>' +
          '<button class="btn" data-a="sportlerNeu" data-x="kostentraeger">als Kostenträger</button></div>' +
          '<p class="sub" style="margin:8px 0 0">Sportler fahren Räder und können einen Zugang bekommen. Kostenträger sind Vereine, Verbände, Stützpunkte … — sie zahlen, fahren aber nicht.</p></div>';
  // Gruppen-Link (ab 22.1.0): Sportler tragen sich selbst ein
  if(darf("manager")) h += '<div class="card"><div class="row" style="gap:8px"><div class="txt"><strong>Gruppen-Link</strong><br><span class="sub">Sportler tragen sich selbst ein, z. B. über den Gruppenchat.</span></div><span class="sp"></span>' +
                           '<button class="btn small" data-a="gruppenLink">Link zeigen</button></div></div>';

  const sp = sportlerListe(), kt = ktListe();
  h += '<h2 class="sec">Kostenträger · ' + kt.length + '</h2><div class="card liste">';
  if(!kt.length) h += '<div class="sub">Noch keine. Vorhandene Einträge wie Vereine unten bei den Sportlern mit „→ Kostenträger“ umstellen.</div>';
  kt.forEach(s => {
    const n = (DB.raeder||[]).filter(r => r.eigentuemer_id === s.id).length;
    const info = [n ? n + (n === 1 ? " Rad" : " Räder") : "keine Räder"];
    if(s.kuerzel) info.push("eigene Nummern " + esc(s.kuerzel + "-" + radKuerzelVon(radTypNamen()[0] || "Bahn") + "-…"));
    if(!s.abrechnen) info.push("wird nicht berechnet");
    h += '<div class="eintrag"><div class="txt"><strong>' + esc(s.name) + '</strong>' + (s.aktiv ? "" : ' <span class="chip grau">ausgeblendet</span>') +
         '<br><span class="sub">' + info.join(" · ") + '</span></div>';
    h += '<div class="knoepfe"><button class="btn small" data-a="sportlerEinst" data-x="' + s.id + '">Einstellungen</button></div></div>';
  });
  h += '</div>';

  h += '<h2 class="sec">Sportler · ' + sp.length + '</h2><div class="card liste">';
  if(!sp.length) h += '<div class="sub">Noch niemand angelegt.</div>';
  sp.forEach(s => {
    const leih = ausgeliehenVon(s.id), info = [];
    if(leih.length) info.push("hat ausgeliehen: " + esc(leihText(leih)));
    if(!s.abrechnen) info.push("wird nicht berechnet");
    if(s.zustaendig_konto_id && wkName(s.zustaendig_konto_id)) info.push("zuständig: " + esc(wkName(s.zustaendig_konto_id)));
    const z = sportlerZugangStand(s);
    if(z === "hat" || z === "mail") info.push("hat Zugang");
    else if(z && z.bis) info.push("Einladung bis " + de(z.bis));
    h += '<div class="eintrag"><div class="txt"><strong>' + esc(s.name) + '</strong>' + (s.aktiv ? "" : ' <span class="chip grau">ausgeblendet</span>') +
         (info.length ? '<br><span class="sub">' + info.join(" · ") + '</span>' : '') + '</div>';
    h += '<div class="knoepfe">';
    // UCI-Größenkategorie, nur zur Info (ab 21.8.0)
    if("uci_kategorie" in s) h += '<select data-c="sportlerUci" data-x="' + s.id + '" aria-label="UCI-Kategorie von ' + esc(s.name) + '" style="width:auto;min-height:38px;padding:0 8px;font-size:14px">' +
      ['<option value="">UCI –</option>'].concat([1, 2, 3].map(k => '<option value="' + k + '"' + (s.uci_kategorie === k ? " selected" : "") + '>UCI Kat. ' + k + '</option>')).join("") + '</select>';
    h += '<button class="btn small" data-a="sportlerEinst" data-x="' + s.id + '">Einstellungen</button></div></div>';
  });
  return h + '</div>';
}
/** Zugangs-Stand eines Sportlers (ab 21.14.2): "hat" = Konto mit PIN, {bis} = Einladung offen,
 *  "kein" = noch kein Konto, null = Konten nicht geladen oder keine Berechtigung. */
function sportlerZugangStand(s){
  if(!darf("manager") || !Array.isArray(kontenCache)) return null;
  const k = kontenCache.find(x => x.sportler_id === s.id);
  if(k && k.aktiv && k.email) return "mail";
  if(k && k.aktiv && k.pin_gesetzt) return "hat";
  if(k && k.aktiv && k.einladung_bis) return { bis:k.einladung_bis };
  return "kein";
}
/** Einstellungen je Sportler/Kostenträger in einem Fenster (ab 21.14.2). */
function sportlerEinstellungen(id){
  const s = (DB.sportler||[]).find(x => x.id === Number(id)); if(!s) return;
  const kt = istKT(s), x = ' data-x="' + s.id + '"';
  // Konten fehlen (z. B. nach einer Änderung): laden, dann das Fenster neu zeichnen, falls es noch offen ist
  if(darf("manager") && kontenCache === undefined) ladeKonten().then(() => { if(Array.isArray(kontenCache) && $("modal").innerHTML.indexOf('data-a="sportlerAktiv" data-x="' + s.id + '"') >= 0) sportlerEinstellungen(id); });
  const zeile = (titel, knopf) => '<div class="eintrag"><div class="txt"><strong>' + titel + '</strong></div><div class="knoepfe">' + knopf + '</div></div>';
  let h = '<h3>' + esc(s.name) + '</h3><div class="liste">';
  h += zeile(s.abrechnen ? "Wird berechnet" : "Wird nicht berechnet",
    '<button class="btn small" data-a="sportlerAbr"' + x + '>' + (s.abrechnen ? "nicht berechnen" : "berechnen") + '</button>');
  if(kt && darf("manager")) h += zeile(s.kuerzel ? "Eigene Nummern " + esc(s.kuerzel) + "-…" : "Normale Rad-Nummern",
    '<button class="btn small" data-a="ktKuerzel"' + x + '>Nummern</button>');
  if(kt && darf("manager") && "leihe" in ((DB.raeder || [])[0] || {})) h += zeile("Selbst Werkstatt in der App?", '<button class="btn small" data-a="ktPartner"' + x + '>mit Partner verbinden</button>');   // ab 22.3.0
  if(!kt && darf("manager") && s.abrechnen && s.aktiv){
    const z = sportlerZugangStand(s);
    // ab 22.1.0: persönlicher Link statt Code; Konten ohne E-Mail bekommen damit ihre E-Mail (Umstieg)
    if(z === "mail") h += zeile("Hat Zugang mit E-Mail", '<button class="btn small" data-a="sportlerLink"' + x + '>neuer Link</button>');
    else if(z === "hat") h += zeile("Hat Zugang, noch ohne E-Mail", '<button class="btn small" data-a="sportlerLink"' + x + '>Link zum Umstieg</button>');
    else if(z && z.bis) h += zeile("Einladung bis " + de(z.bis), '<button class="btn small" data-a="sportlerLink"' + x + '>Link schicken</button>');
    else if(z === "kein") h += zeile("Noch kein Zugang", '<button class="btn small" data-a="sportlerLink"' + x + '>Link schicken</button>');
    else h += zeile("Zugang wird geladen …", '');
  }
  if(DB.sportler.length && "art" in DB.sportler[0] && !(kt && s.kuerzel))
    h += zeile(kt ? "Kostenträger" : "Sportler", '<button class="btn small" data-a="sportlerArt"' + x + '>' + (kt ? "ist doch Sportler" : "ist Kostenträger") + '</button>');
  h += zeile(s.aktiv ? "Sichtbar" : "Ausgeblendet", '<button class="btn small" data-a="sportlerAktiv"' + x + '>' + (s.aktiv ? "ausblenden" : "einblenden") + '</button>');
  // Zuständiger Mechaniker (ab 22.0.0)
  if(!kt && "zustaendig_konto_id" in s && darf("arbeiten")) h += zeile("Zuständig", zustaendigWahl("sportlerZust", s.id, s.zustaendig_konto_id, "niemand"));
  h += '</div><div class="row" style="margin-top:12px"><span class="sp"></span><button class="btn" data-a="modalZu">Schließen</button></div>';
  modal(h);
}
/** Kürzel für die Rad-Nummern eines Kostenträgers (Werkstatt-Manager). */
function ktKuerzelForm(id){
  const s = (DB.sportler||[]).find(x => x.id === Number(id)); if(!s) return;
  modal('<h3>Rad-Nummern · ' + esc(s.name) + '</h3>' +
    '<p class="sub" style="margin-top:0">Mit Kürzel bekommen neue Räder dieses Kostenträgers eine eigene Nummernreihe und zählen nicht in eure eigenen Nummern mit. ' +
    'Vorhandene Räder behalten ihre Nummer (umstellen: Rad → bearbeiten → Erweitert → „Nummer ändern“, dann neues Etikett).</p>' +
    feld("Kürzel (2–4 Buchstaben, leer = keine eigene Reihe)", "ktKz", s.kuerzel || "", "text", ' maxlength="4" autocapitalize="characters" autocomplete="off" placeholder="z. B. DAS" data-c="ktKzVorschau"') +
    '<p class="sub" id="ktKzVorschau" style="margin:0 0 12px">' + ktKuerzelVorschau(s.kuerzel || "") + '</p>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
    '<button class="btn primary" data-a="ktKuerzelOk" data-x="' + s.id + '">Speichern</button></div>');
}
function ktKuerzelVorschau(v){
  v = String(v || "").toUpperCase().replace(/\s+/g, "");
  if(!v) return 'Neue Räder bekommen eure normalen Nummern (' + esc(radPraefix("Bahn") + "1".padStart(radStellen(), "0")) + ' …).';
  if(!/^[A-Z]{2,4}$/.test(v)) return '<span style="color:var(--sprint)">Nur 2–4 Buchstaben A–Z.</span>';
  const t = typ => esc(v + "-" + radKuerzelVon(typ) + "-" + "1".padStart(radStellen(), "0"));
  return 'Neue Räder: <strong class="mono">' + t("Bahn") + '</strong>, <strong class="mono">' + t("Straße") + '</strong> …';
}
/* Räder: gewählter Filter bleibt auf dem Gerät („meine Gruppe“, ab 21.14.0). Mit 22.0.0
   kommt die feste Zuordnung Trainer ↔ Gruppe; bis dahin gilt der zuletzt gewählte Filter. */
let radFilterGeladen = false;
function radFilterMerken(){ try{ localStorage.setItem("wRadFilter", JSON.stringify({ typ:view.rTyp || "", ort:view.rOrt === undefined ? null : view.rOrt, mk:view.radMk || {} })); }catch(e){} }
function radFilterLaden(){
  radFilterGeladen = true;
  try{ const f = JSON.parse(localStorage.getItem("wRadFilter") || "null"); if(f){ view.rTyp = f.typ || ""; view.rOrt = f.ort === null ? undefined : f.ort; view.radMk = f.mk || {}; } }catch(e){}
}
function radGrZu(){ try{ const l = JSON.parse(localStorage.getItem("wRadGrZu") || "[]"); return Array.isArray(l) ? l : []; }catch(e){ return []; } }
function radZeile(r, sArt){
  if(view.radWahl) return radWahlZeile(r);   // Mehrfachauswahl (ab 22.14.0)
  const tk = (DB.tickets||[]).filter(t => t.rad_id === r.id), steht = tk.some(t => !t.fahrbereit);
  const info = [r.typ, mkText(r, zielRad(r.typ)), r.ort].filter(Boolean).join(" · ");
  return '<button class="zeile-btn" data-a="radAuf" data-x="' + esc(r.id) + '"><span class="txt"><span class="titel">' + esc(r.fahrer || (r.leihe && r.leihe.fahrer) || "ohne Fahrer") +
         ' <span class="sub" style="font-weight:400">' + esc(r.id) + (r.leihe && r.leihe.richtung === "geliehen" ? ' · ' + esc(r.leihe.partner) : '') + ' · ' + esc(r.bezeichnung) + '</span></span>' + (info ? '<span class="sub" style="font-size:13px">' + esc(info) + '</span>' : '') + '<span class="chips" style="margin-top:4px">' +
         (!r.aktiv ? '<span class="chip grau">inaktiv</span>' : steht ? '<span class="chip alarm">steht</span>' : '<span class="chip ok">fährt</span>') +
         (tk.length ? '<span class="chip warn">' + tk.length + ' Ticket' + (tk.length === 1 ? '' : 's') + '</span>' : '') +
         (r.leihe && r.leihe.richtung === "verliehen" ? '<span class="chip warn">' + (r.leihe.status === "angeboten" ? "angeboten an " : "verliehen an ") + esc(r.leihe.partner) + '</span>' : '') +
         (stueckAm(r.id).length ? '<span class="chip grau">' + stueckAm(r.id).length + (stueckAm(r.id).length === 1 ? ' Teil' : ' Teile') + '</span>' : '') +
         (sArt === "geaendert" && geaendertText(r) ? '<span class="sub" style="font-size:12px;align-self:center">' + esc(geaendertText(r)) + '</span>' : '') + '</span></span>' + SVG_PFEIL + '</button>';
}
/** Räder & Teile: Liste der Räder (nach Radtyp gruppiert, Gruppen aufklappbar) oder der Einzelstücke;
    ein Rad antippen öffnet die Rad-Seite. Kopf: Suche + Filter-Knopf (ab 21.14.0). */
function raederView(){
  if(view.rad && rad(view.rad)) return view.sitz === view.rad ? sitzSeite(view.rad) : radSeite(view.rad);   // Sitzposition ab 21.8.0
  view.rad = null; view.sitz = null;
  if(view.masse && massDa() && darf("arbeiten")) return massView();   // Maße eintragen (ab 22.24.0)
  if(!radFilterGeladen) radFilterLaden();
  const nTeile = (DB.stueck||[]).filter(s => s.ort !== "ausgemustert").length;
  let h = '<div class="seg" style="margin-bottom:12px">' + segBtn("rt", "raeder", "Räder · " + (DB.raeder||[]).filter(r => r.aktiv).length, view.rt) +
          segBtn("rt", "teile", "Ausrüstung · " + nTeile, view.rt) + '</div>';
  if(view.rt === "teile") return h + inventarView();
  h += leihEntscheidungen();   // Leihangebote, gemeldete Rückgaben, Fahrerwechsel (ab 22.3.0)
  const gesperrt = offline ? " disabled" : "";
  // „Vorbau 80“ im Suchfeld: Fundstellen statt Liste (ab 22.24.0, masse.js)
  const mass = view.radWahl ? null : massSuche(view.suche), feldText = massDa() ? "Fahrer, Rad, Marke, „Vorbau 80“" : "Fahrer, Rad-ID, Marke, Größe, Ort";
  massMerk = mass && mass.mass !== null ? { q:view.suche, rt:view.rt } : null;
  if(massMerk) return h + '<div class="suchzeile"><input type="search" data-c="suche" placeholder="' + feldText + '" value="' + esc(view.suche) + '"></div>' + massErgebnis(mass);
  const q = view.suche.toLowerCase();
  const sArt = sortArt("rad"), zeit = r => geaendertZeit(r);
  const gesucht = (DB.raeder||[]).filter(r => !q || [r.fahrer, r.bezeichnung, r.id, r.marke, r.typ, r.ort, mkSuchtext(r)].join(" ").toLowerCase().indexOf(q) >= 0);
  // Typ, Lagerort, Merkmale (ab 21.0.0) — im Filter-Bereich
  const rf = radFilter(gesucht), gefunden = rf.liste;
  radFilterMerken();
  const mk = Object.keys(view.radMk || {}).length;
  const nFilter = (view.rTyp ? 1 : 0) + (view.rOrt !== undefined ? 1 : 0) + (mk ? 1 : 0) + (sArt !== "standard" ? 1 : 0);
  h += '<div class="suchzeile"><input type="search" data-c="suche" placeholder="' + feldText + '" value="' + esc(view.suche) + '">' +
       '<button class="btn filterknopf' + (nFilter ? ' primary' : '') + '" data-a="rFilterAuf" aria-expanded="' + !!view.rFilterAuf + '">Filter' + (nFilter ? ' · ' + nFilter : '') + '</button></div>';
  if(view.rFilterAuf) h += '<div class="filterbereich">' + rf.html + sortZeile("rad", "Fahrer") + '</div>';
  else if(nFilter){
    const t = [];
    if(view.rTyp) t.push(view.rTyp);
    if(view.rOrt !== undefined) t.push(view.rOrt || "Ort nicht erfasst");
    if(mk) t.push(mk === 1 ? "1 Merkmal" : mk + " Merkmale");
    if(sArt !== "standard") t.push(sArt === "nummer" ? "nach Nummer" : "zuletzt geändert");
    h += '<div class="filterkurz"><span class="sub">Filter: ' + esc(t.join(" · ")) + '</span><button class="btn small link" data-a="rFilterWeg">zurücksetzen</button></div>';
  }
  if(mass) h += massErgebnis(mass);
  if(sArt === "geaendert") h += geaendertFehlt(gefunden, zeit);
  // Sortierung: Standard = aktive zuerst, mit Fahrer zuerst, nach Name; sonst nach Nummer bzw. letzter Änderung (aktive bleiben vorn)
  const liste = sArt === "standard"
    ? gefunden.sort((a, b) => (b.aktiv ? 1 : 0) - (a.aktiv ? 1 : 0) || (a.fahrer ? 0 : 1) - (b.fahrer ? 0 : 1) || (a.fahrer || a.bezeichnung).localeCompare(b.fahrer || b.bezeichnung, "de"))
    : nachArt(gefunden, sArt, r => r.id, zeit).sort((a, b) => (b.aktiv ? 1 : 0) - (a.aktiv ? 1 : 0));
  radWahlSichtbar = liste.filter(r => r.aktiv).map(r => r.id);
  if(view.radWahl) h += radWahlLeiste();
  if(!liste.length) h += '<div class="leer">' + ((DB.raeder||[]).length ? "Nichts gefunden." : "Noch keine Räder angelegt.") + '</div>';
  else if(sArt !== "standard" || view.rTyp){
    h += '<div class="card" style="padding-top:2px;padding-bottom:2px">' + liste.map(r => radZeile(r, sArt)).join("") + '</div>';
  } else {
    // Gruppen nach Radtyp in der Reihenfolge der Radtypen; inaktive Räder als eigene Gruppe am Ende.
    // Bei einer Suche sind alle Gruppen offen.
    const zu = q ? [] : radGrZu(), gr = {}, reihe = [];
    liste.forEach(r => { const k = !r.aktiv ? "inaktiv" : r.leihe && r.leihe.richtung === "geliehen" ? "Geliehen" : (r.typ || "ohne Typ"); if(!gr[k]){ gr[k] = []; reihe.push(k); } gr[k].push(r); });
    const rang = k => { if(k === "inaktiv") return 1e6; if(k === "Geliehen") return 9e5; const i = radTypenAlle().map(t => t.name).indexOf(k); return i < 0 ? 1e5 : i; };
    reihe.sort((a, b) => rang(a) - rang(b) || a.localeCompare(b, "de"));
    reihe.forEach(k => {
      const offen = zu.indexOf(k) < 0, n = gr[k].length;
      h += '<button class="kat-kopf" data-a="radGrKlapp" data-x="' + esc(k) + '" aria-expanded="' + offen + '"><span class="pfeil">' + (offen ? "▾" : "▸") + '</span>' +
           esc(k === "inaktiv" ? "Inaktiv" : k) + ' <span class="sub">· ' + n + (n === 1 ? ' Rad' : ' Räder') + '</span></button>';
      if(offen) h += '<div class="card" style="padding-top:2px;padding-bottom:2px">' + gr[k].map(r => radZeile(r, sArt)).join("") + '</div>';
    });
  }
  if(view.radWahl) return h;
  h += '<div class="row wrapr" style="gap:8px;margin-top:10px"><button class="btn" data-a="radNeu"' + gesperrt + '>+ Neues Rad</button>' +
       (darf("arbeiten") ? '<button class="btn" data-a="radWahlStart">Mehrere auswählen</button>' : '') +
       '<button class="btn" data-a="radEtikettenAlle">QR-Etiketten aller Räder</button>' +
       (massDa() && darf("arbeiten") && !offline ? massKnopf("btn") : '') + '</div>';
  return h;
}

/* ---------------------------------------------------------------
   Räder: Mehrfachauswahl (ab 22.14.0) — ankreuzen, dann für alle auf
   einmal: Check anlegen (je Rad ein Ticket), Verleihen, Zuständig setzen,
   Etiketten drucken.
----------------------------------------------------------------*/
let radWahlSichtbar = [];
function radWahlGewaehlt(){ return (view.radWahl || []).filter(id => rad(id)); }
function radWahlZeile(r){
  const an = view.radWahl.indexOf(r.id) >= 0, aus = !r.aktiv;
  return '<button class="zeile-btn" data-a="radWahlUm" data-x="' + esc(r.id) + '"' + (aus ? ' disabled' : '') + ' aria-pressed="' + an + '">' +
         '<span class="wahlkreuz' + (an ? ' an' : '') + '" aria-hidden="true">' + (an ? '✓' : '') + '</span>' +
         '<span class="txt"><span class="titel">' + esc(r.fahrer || (r.leihe && r.leihe.fahrer) || "ohne Fahrer") +
         ' <span class="sub" style="font-weight:400">' + esc(r.id) + ' · ' + esc(r.bezeichnung) + '</span></span>' +
         '<span class="sub" style="font-size:13px">' + esc([r.typ, mkText(r, zielRad(r.typ)), r.ort].filter(Boolean).join(" · ")) + '</span></span></button>';
}
function radWahlLeiste(){
  const n = radWahlGewaehlt().length, aus = n ? '' : ' disabled', off = offline ? ' disabled' : '';
  const zust = (DB.raeder || []).length && "zustaendig_konto_id" in DB.raeder[0];
  return '<div class="card wahlleiste"><div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><strong>' + n + ' ausgewählt</strong>' +
    '<button class="btn small link" data-a="radWahlAlle">alle angezeigten</button>' +
    (n ? '<button class="btn small link" data-a="radWahlKeine">keine</button>' : '') +
    '<span class="sp"></span><button class="btn small" data-a="radWahlEnde">Fertig</button></div>' +
    '<div class="row wrapr" style="gap:8px;margin-top:8px">' +
    '<button class="btn primary" data-a="radWahlCheck"' + (aus || off) + '>Check anlegen</button>' +
    '<button class="btn" data-a="radWahlLeihen"' + (aus || off) + '>Verleihen</button>' +
    (zust && darf("arbeiten") ? '<button class="btn" data-a="radWahlZust"' + (aus || off) + '>Zuständig</button>' : '') +
    '<button class="btn" data-a="radWahlEtiketten"' + aus + '>Etiketten</button></div>' +
    '<p class="sub" style="margin:8px 0 0">Tipp: Filter oder Suche nutzen und dann „alle angezeigten“.</p></div>';
}
function radWahlCheckForm(){
  const l = radWahlGewaehlt();
  const morgen = new Date(); morgen.setDate(morgen.getDate() + 7);
  modal('<h3>Check für ' + l.length + (l.length === 1 ? ' Rad' : ' Räder') + '</h3>' +
    '<p class="sub" style="margin-top:-6px">Für jedes Rad entsteht ein eigenes Ticket mit diesem Text, damit sich jedes einzeln abhaken lässt.</p>' +
    '<div class="feld"><span class="lbl">Was ist zu tun?</span><input type="text" id="rwText" maxlength="200" placeholder="z. B. Check vor dem Trainingslager"></div>' +
    '<div class="grid2">' + feld("Soll fertig", "rwSoll", iso(morgen), "date") +
    '<div class="feld"><span class="lbl">Räder fahren noch?</span><select id="rwFaehrt"><option value="1">Ja, fahren</option><option value="0">Nein, stehen</option></select></div></div>' +
    '<p class="sub">' + esc(l.slice(0, 12).map(id => { const r = rad(id); return r.fahrer || r.bezeichnung; }).join(", ") + (l.length > 12 ? " … (+" + (l.length - 12) + ")" : "")) + '</p>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="radWahlCheckOk">' + l.length + (l.length === 1 ? ' Ticket' : ' Tickets') + ' anlegen</button></div>');
  setTimeout(() => { const e = $("rwText"); if(e) e.focus(); }, 50);
}
function radWahlZustForm(){
  const l = radWahlGewaehlt();
  modal('<h3>Zuständig für ' + l.length + (l.length === 1 ? ' Rad' : ' Räder') + '</h3>' +
    '<p class="sub" style="margin-top:-6px">Gilt nur für diese Räder, abweichend vom Sportler. „wie beim Sportler“ nimmt die Abweichung wieder weg.</p>' +
    '<div class="feld"><span class="lbl">Zuständiger Mechaniker</span>' + zustaendigWahl("", "rwZust", null, "wie beim Sportler") + '</div>' +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="radWahlZustOk">Speichern</button></div>');
}
const SVG_PFEIL = '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#545B64" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg>';

/* ---------------------------------------------------------------
   Rad-Seite: Fahrer, Teile am Rad (tauschen), offene Tickets, Verlauf
----------------------------------------------------------------*/
let verlaufCache = {};   // Rad-ID → [{ ticket…, schritte:[…] }] | "laedt" | "fehler"
async function ladeVerlauf(id){
  if(verlaufCache[id] === "laedt") return;
  verlaufCache[id] = "laedt";
  try{
    const t = await rest("/ticket?rad_id=eq." + encodeURIComponent(id) + "&status=in.(erledigt,storniert)&order=id.desc&limit=15&select=id,problem,status,angelegt,erledigt_am,erledigt_von,storniert_am");
    const pos = t.length ? await rest("/ticket_position?ticket_id=in.(" + t.map(x => x.id).join(",") + ")&status=in.(gebucht,erledigt)&select=ticket_id,code,titel,menge&order=id") : [];
    t.forEach(x => x.schritte = pos.filter(p => p.ticket_id === x.id));
    verlaufCache[id] = t;
  }catch(e){ verlaufCache[id] = "fehler"; }
  if(view.tab === "raeder" && view.rad === id) render();
}
function radSeite(id){
  const r = rad(id), geliehen = !!(r.leihe && r.leihe.richtung === "geliehen");   // geliehenes Rad (ab 22.3.0): nur lesen
  const gesperrt = offline || geliehen ? " disabled" : "";
  const tk = sortiert((DB.tickets||[]).filter(t => t.rad_id === id)), steht = tk.some(t => !t.fahrbereit);
  let h = '<button class="btn small zurueck" data-a="radZu">← Räder &amp; Teile</button>';
  h += '<div class="card"><div class="row wrapr"><span class="big" style="font-size:26px">' + esc(r.bezeichnung) + '</span><span class="sp"></span>' +
       (!r.aktiv ? '<span class="chip grau">inaktiv</span>' : steht ? '<span class="chip alarm">steht</span>' : '<span class="chip ok">fährt</span>') + '</div>';
  h += '<p class="sub" style="margin:2px 0 ' + (mkText(r, zielRad(r.typ)) ? '4px' : '10px') + '">' + esc([r.id, r.typ, r.marke, r.groesse ? "Größe " + r.groesse : "", r.rahmennummer ? "Rahmen " + r.rahmennummer : "", r.eigentuemer_fahrer ? "gehört dem Fahrer" : r.eigentuemer_id ? "gehört " + sportlerName(r.eigentuemer_id) : ""].filter(Boolean).join(" · ")) + '</p>';
  if(mkText(r, zielRad(r.typ))) h += '<p style="margin:0 0 10px">' + mkListe(r, zielRad(r.typ)).map(x => '<span class="chip grau" title="' + esc(x.m.name) + '">' + esc(x.m.typ === "janein" ? x.m.name + (x.v ? "" : ": nein") : mkKurz(x)) + '</span>').join(" ") + '</p>';
  if(r.notiz && String(r.notiz).trim()) h += '<p style="margin:0 0 10px;white-space:pre-wrap;overflow-wrap:anywhere"><span class="lbl" style="display:inline;margin:0 6px 0 0">Notiz</span>' + esc(String(r.notiz).trim()) + '</p>';
  if(geliehen) h += '<p style="margin:0 0 4px"><span class="lbl" style="display:inline;margin:0 6px 0 0">Fahrer</span>' + esc(r.leihe.fahrer || "kein Fahrer") + '</p>';
  else {
    h += '<div class="row" style="gap:8px"><span class="lbl" style="margin:0">Fahrer</span><select data-c="radFahrer" data-x="' + esc(r.id) + '" style="flex:1"' + gesperrt + '><option value="">— kein Fahrer —</option>';
    (DB.sportler||[]).filter(s => (s.aktiv && !istKT(s)) || s.id === r.fahrer_id).forEach(s => h += '<option value="' + s.id + '"' + (r.fahrer_id === s.id ? " selected" : "") + '>' + esc(s.name) + (s.aktiv ? "" : " (ausgeblendet)") + '</option>');
    h += '</select></div>';
  }
  if(r.fahrer_seit && !geliehen) h += '<p class="sub" style="margin:4px 0 0">fährt es seit ' + deLang(r.fahrer_seit) + '</p>';
  if("ort" in r && !geliehen) h += '<div class="row" style="gap:8px;margin-top:8px"><span class="lbl" style="margin:0">Lagerort</span><select data-c="radOrt" data-x="' + esc(r.id) + '" style="flex:1"' + gesperrt + '>' + radOrtOptionen(r.ort) + '</select></div>';
  h += '<button class="btn rot voll" style="margin-top:12px" data-a="ticketRad" data-x="' + esc(r.id) + '">Problem melden · neues Ticket</button>';
  if(!geliehen) h += '<div class="row wrapr" style="gap:8px;margin-top:8px"><button class="btn small" data-a="radBearbeiten" data-x="' + esc(r.id) + '"' + gesperrt + '>bearbeiten</button>' +
       '<button class="btn small" data-a="radEtikett" data-x="' + esc(r.id) + '">QR-Etikett</button></div>';
  h += '</div>' + leihKarte(r);   // Leihe bzw. „Verleihen …“ (ab 22.3.0, js/partner.js)

  if(tk.length){
    h += '<h2 class="sec">Offene Tickets</h2>' + tk.map(t => ticketKarte(t, !t.fahrbereit)).join("");
  }
  if(!geliehen) h += spRadKarte(r);   // Sitzposition (ab 21.8.0)
  h += mKarte("rad", id) + uebKarte("rad", id);   // Fotos und Übergaben (ab 22.2.0, js/fotos.js)

  const teile = stueckAm(id);
  // Geliehenes Rad (ab 22.17.0): eigene Teile anbauen, sie kommen bei der Rückgabe zurück in die Werkstatt
  const tGesperrt = offline ? " disabled" : "";
  if(geliehen && !darf("arbeiten")) return h + verlaufKarte(id);
  h += '<div class="card"><span class="lbl">' + (geliehen ? 'Eigene Teile am Rad' : 'Teile am Rad') + '</span>';
  if(!teile.length) h += '<p class="sub" style="margin:0 0 8px">' + (geliehen ? 'Keine eigenen Teile angebaut. Die Teile des Eigentümers seht ihr hier nicht.' : 'Keine nummerierten Teile am Rad.') + '</p>';
  else {
    h += '<div class="liste">';
    teile.forEach(s => {
      // Antippen öffnet das Teil unter „Räder & Teile“ (ab 22.27.2)
      h += '<div class="eintrag"><button class="txt teil-auf" data-a="teilZeigen" data-x="' + esc(s.nummer) + '"><span><strong>' + esc(s.nummer) + '</strong> ' + esc(s.typ) + (s.marke ? ' · ' + esc(s.marke) : '') + '<br>' +
           (s.zustand === "frei" ? '<span class="chip ok">' + zustandText("frei") + '</span>' : '<span class="chip alarm">' + esc(s.zustand) + '</span>') + '</span>' + SVG_PFEIL + '</button>' +
           '<div class="knoepfe"><button class="btn small" data-a="teilTausch" data-x="' + esc(s.nummer) + '"' + tGesperrt + '>tauschen</button>' +
           '<button class="btn small" data-a="teilAb" data-x="' + esc(s.nummer) + '"' + tGesperrt + '>abnehmen</button></div></div>';
    });
    h += '</div>';
  }
  h += '<button class="btn small" style="margin-top:8px" data-a="teilTausch" data-x=""' + tGesperrt + '>+ Teil anbauen</button>' +
       (geliehen ? '<p class="sub" style="margin:8px 0 0">Bei der Rückgabe kommen sie von selbst zurück in eure Werkstatt.</p>' : '') + '</div>';

  return h + verlaufKarte(id);
}
/** Verlauf · erledigte Tickets eines Rads (ab 22.3.0 eigene Funktion) */
function verlaufKarte(id){
  let h = '';
  const v = verlaufCache[id];
  if(v === undefined && !offline) setTimeout(() => ladeVerlauf(id), 0);
  h += '<div class="card"><span class="lbl">Verlauf · erledigte Tickets</span>';
  if(offline) h += '<p class="sub" style="margin:0">Verlauf erst wieder mit Netz.</p>';
  else if(v === undefined || v === "laedt") h += '<p class="sub" style="margin:0">lädt…</p>';
  else if(v === "fehler") h += '<p class="sub" style="margin:0">Verlauf konnte nicht geladen werden.</p>';
  else if(!v.length) h += '<p class="sub" style="margin:0">Noch keine abgeschlossenen Tickets.</p>';
  else {
    h += '<div class="liste">';
    v.forEach(t => {
      const gem = (t.schritte || []).map(p => p.code ? (zahl(p.menge) + "× " + ((artikel(p.code) || {}).name || p.code)) : p.titel);
      h += '<div class="eintrag"><div class="txt"><strong>' + tnr(t.id) + '</strong> ' + esc(t.problem) +
           (gem.length ? '<br><span class="sub">gemacht: ' + esc(gem.join(", ")) + '</span>' : '') +
           '<br><span class="sub">' + (t.status === "erledigt" ? 'erledigt ' + deLang(t.erledigt_am) + (t.erledigt_von ? ' · ' + esc(t.erledigt_von) : '') : 'storniert ' + deLang(t.storniert_am)) + '</span></div></div>';
    });
    h += '</div>';
  }
  return h + '</div>';
}
/** Was für ein Teil ist das? Danach richtet sich, wogegen es getauscht werden darf (ab 22.27.2).
    Lenker (auch TT) und Laufräder sind je eine Art, Kettenblätter und Ritzel ebenso (egal welche Größe);
    sonst zählt der gleiche Typ in der gleichen Kategorie. */
function teilArt(s){
  if(spLenkerArt(s)) return "Lenker";
  const typ = String(s.typ || "").trim().toLowerCase().replace(/\s+/g, " "), k = stueckKategorie(s.nummer), kat = kategorieName(k).toLowerCase();
  if(/laufr[aä]d|vorderrad|hinterrad|scheibenrad/.test(typ)) return "Laufrad";
  if(!/schraub|bolzen|spacer|abzieher/.test(typ)){
    if(/kettenbl[aä]tt/.test(typ) || /^kettenbl[aä]tt(er)?$/.test(kat)) return "Kettenblatt";
    if(/ritzel/.test(typ) || kat === "ritzel") return "Ritzel";
  }
  return k + "|" + typ;
}
/** Auswahl beim Tauschen/Anbauen: freie Teile (nicht am Rad, nicht ausgemustert).
    Tauschen nur gegen die gleiche Art (ab 22.27.2), genau gleicher Typ zuerst; Anbauen zeigt alle. */
function teilWahl(alt){
  const r = rad(view.rad); if(!r) return;
  const altS = alt ? stueckNr(alt) : null; if(alt && !altS) return;
  const art = altS ? teilArt(altS) : "", typ = s => String(s.typ || "").trim().toLowerCase(), fern = s => altS && typ(s) !== typ(altS) ? 1 : 0;
  const frei = (DB.stueck||[]).filter(s => !s.rad_id && s.ort !== "ausgemustert" && !stueckLeihe(s.nummer) && (!altS || teilArt(s) === art))   // verliehene nicht (ab 22.17.0)
    .sort((a, b) => fern(a) - fern(b) || a.nummer.localeCompare(b.nummer, "de", { numeric:true }));
  let h = '<h3>' + (alt ? esc(stueckText(alt)) + ' tauschen' : 'Teil anbauen') + '</h3><p class="sub" style="margin-top:-6px">' +
          (alt ? 'Neues Teil wählen — ' + esc(alt) + ' geht zurück in die Werkstatt.' : 'Freies Teil an ' + esc(r.fahrer || r.bezeichnung) + ' anbauen.') + '</p>';
  if(!frei.length) h += '<div class="leer">' + (altS ? 'Kein passendes Teil frei (' + esc(art.indexOf("|") < 0 ? art : altS.typ) + ').' : 'Kein freies Ausrüstungsteil vorhanden.') + '</div>';
  else {
    h += '<div class="wahl-liste" style="margin-bottom:12px">';
    frei.forEach(s => h += '<button class="wahl-zeile" data-a="teilTauschOk" data-x="' + esc((alt || "") + "|" + s.nummer) + '"><strong>' + esc(s.nummer) + '</strong> ' + esc(s.typ) +
                          (s.marke ? ' · ' + esc(s.marke) : '') + ' <span class="sub">' + (s.detail ? '· ' + esc(s.detail) + ' ' : '') + '· ' + esc(s.ort) + (s.zustand !== "frei" ? ' · ' + esc(s.zustand) : '') + '</span></button>');
    h += '</div>';
  }
  modal(h + '<button class="btn voll" data-a="modalZu">Abbrechen</button>');
}

/* ===============================================================
   Mehr — Abrechnung, Stammdaten, Werkzeuge
   ===============================================================*/
/* Gruppen unter „Mehr“ (ab 21.14.0 neu geordnet): Ich · Personen · Abrechnung ·
   Werkstatt einrichten · Sonstiges · Gesamt-Admin. Leere Gruppen fallen weg. */
function mehrGruppen(){
  const ich = [], personen = [], abr = [], werkstatt = [], sonst = [], admin = [];
  // Morgen-Benachrichtigungen (ab 20.2.0, js/push.js): Werkstatt-Manager und Trainer/Mechaniker
  if(darf("arbeiten")) ich.push(["benachrichtigungen", "Benachrichtigungen", pushMehrText]);
  ich.push(["datenschutz", "Datenschutz", () => "Welche Daten die App speichert"]);
  ich.push(["impressum", "Impressum", () => "Wer die App betreibt"]);
  if(darf("manager")) ich.push(["spenden", "App unterstützen", () => "Spende für Datenbank und Betrieb"]);
  personen.push(["sportler", "Sportler &amp; Kostenträger", () => { const k = ktListe().length; return sportlerListe().length + " Sportler · " + k + " Kostenträger" + (darf("manager") ? " · Zugänge, Rad-Nummern" : ""); }]);
  if(darf("manager")) personen.push(["konten", "Team", () => "Konten und Rollen · Personen einladen, Passwort zurücksetzen"]);
  if(darf("arbeiten") || rolle() === "geschaeftsstelle") personen.push(["partner", "Partner-Werkstätten", () => (Array.isArray(partnerCache) ? partnerCache.length + " Partner · " : "") + "Räder leihen und verleihen"]);   // ab 22.3.0
  // Organisation und Änderungsprotokoll (ab 22.0.0)
  if(darf("manager") || rolle() === "geschaeftsstelle"){
    personen.push(["organisation", "Organisation", () => (orgName() || "Name, Kürzel") + " · Kontakt, Organisations-Manager"]);
    personen.push(["protokoll", "Änderungsprotokoll", () => "Wer hat wann was geändert"]);
  }
  abr.push(["rechnungen", "Rechnungen", () => { const n = new Set((DB.offenePosten||[]).map(p => p.sportler_id)).size, o = (DB.rechnungen||[]).filter(r => r.status === "offen").length; return (n ? n + " mit offenen Posten" : "keine offenen Posten") + (o ? " · " + o + " Rechnung" + (o === 1 ? "" : "en") + " unbezahlt" : ""); }]);
  if(darf("rechnen")) abr.push(["briefkopf", "Briefkopf &amp; Bank", () => (STANDORT && STANDORT.iban) ? "für die Rechnungen" : "IBAN noch nicht eingetragen"]);
  if(darf("manager")) werkstatt.push(["erstes", "Erste Schritte", () => { const st = tourStand(); return tourAnzahl(st || {}) + " von " + TOUR_SCHRITTE.length + " erledigt · Einrichtungstour"; }]);   // ab 22.18.0, js/tour.js
  werkstatt.push(["artikel", "Artikel", () => "Preise, Mindestbestand, Lieferant, Arbeitszeit"]);
  werkstatt.push(["tags", mkDa() ? "Kategorien, Tags &amp; Merkmale" : "Tags", () => !tagDa() ? "Datenbank noch nicht aktualisiert" : mkDa() ? "Radtypen, Kategorien, Merkmale wie Rahmengröße" : (DB.tags.length ? DB.tags.length + " angelegt" : "z. B. Laufrad &amp; Reifen → Schläuche")]);
  if(darf("manager")) werkstatt.push(["lagerorte", "Lagerorte", () => { const r = raumOrte().length, k = kofferOrte().length; return r + (r === 1 ? " Raum" : " Räume") + " · " + k + " Koffer/Werkzeugkästen"; }]);
  if(darf("manager")) werkstatt.push(["radnummern", "Rad-Nummern", () => radVorlage() ? "Vorlage " + radPraefix("Bahn") + "1".padStart(radStellen(), "0") + " …" : "Standard (" + radPraefix("Bahn") + "01) · eigene Vorlage möglich"]);
  if(darf("manager") && STANDORT && "inventur_tage" in STANDORT) werkstatt.push(["invnebenbei", "Inventur nebenbei", () => invNebenbeiTage() ? "Beim Scannen nachfragen, wenn " + invNebenbeiTage() + " Tage nicht gezählt" : "ausgeschaltet"]);   // ab 22.14.0
  if(darf("arbeiten") && anhDa()) werkstatt.push(["anhaenger", "Defekt-Anhänger", () => { const a = anhaengerListe(), b = a.filter(x => anhTicket(x.nummer)).length; return a.length ? a.length + " Anhänger · " + b + " belegt · Druckdatei" : "Anhänger mit QR-Code für defektes Material"; }]);   // ab 22.8.0
  werkstatt.push(["termine", "Rennen &amp; Termine", () => { const t = (DB.termine||[])[0]; return t ? t.name + " · " + deLang(t.datum) : "Koffer-Warnung vor Rennen"; }]);
  sonst.push(["etiketten", "Etiketten &amp; Druckliste", () => { const n = drucklisteAnzahl(); return n ? "Druckliste · " + n + " Etikett" + (n === 1 ? "" : "en") : "QR-Codes für Räder, Teile, Regale"; }]);
  if(darf("manager")) sonst.push(["sicherung", "Datensicherung", () => sicherungText() || "Excel-Datei mit allen Daten"]);   // ab 22.22.0, js/sicherung.js
  sonst.push(["export", "Export", () => "Einzelne Tabellen als CSV für Excel"]);
  if(darf("admin")) admin.push(["werkstaetten", "Werkstätten", () => ICH.orgs_offen ? ICH.orgs_offen + " im Probebetrieb · Freigabe" : "Alle Organisationen, Freigabe neuer Werkstätten"]);
  if(darf("admin")) admin.push(["verbrauch", "Rechenzeit &amp; Speicher", () => "Auslastung des Datenbank-Tarifs, Anteil je Werkstatt"]);
  if(darf("admin")) admin.push(["standorte", "Standorte", () => "Übersicht, Werkstatt-Manager einladen"]);
  if(darf("admin")) admin.push(["vorgaben", "Vorgaben für alle Standorte", () => "Radtypen, Kategorien, Tag-Gruppen, Merkmale"]);
  return [["Ich", ich], ["Personen", personen], ["Abrechnung", abr], ["Werkstatt einrichten", werkstatt], ["Sonstiges", sonst], ["Gesamt-Admin", admin]].filter(x => x[1].length);
}
function mehrView(){
  if(view.mehr){
    const titel = mehrGruppen().flatMap(g => g[1]).find(x => x[0] === view.mehr);
    let h = '<button class="btn small zurueck" data-a="mehrZu">← Mehr</button><h2 class="sec" style="margin-top:0">' + (titel ? titel[1] : "") + '</h2>';
    if(offline) return h + '<div class="leer">Offline — erst wieder mit Netz.</div>';
    const v = view.mehr;
    return h + (v === "rechnungen" ? rechnungenVerw() : v === "sportler" ? sportlerVerw() : v === "artikel" ? artikelVerw() : v === "tags" ? ukVerw() : v === "konten" ? kontenVerw() : v === "briefkopf" ? briefkopfVerw() : v === "radnummern" ? radNummernVerw() : v === "standorte" ? standorteVerw() : v === "werkstaetten" ? orgsVerw() : v === "vorgaben" ? vorgabenVerw() : v === "lagerorte" ? lagerorteVerw() : v === "benachrichtigungen" ? pushVerw() : v === "datenschutz" ? datenschutzHtml() : v === "impressum" ? impressumHtml() : v === "spenden" ? spendenHtml() : v === "verbrauch" ? verbrauchView() : v === "organisation" ? orgView() : v === "protokoll" ? protokollView() : v === "partner" ? partnerView() : v === "anhaenger" ? anhVerw() : v === "invnebenbei" ? invNebenbeiVerw() : v === "erstes" ? erstesView() :
                v === "etiketten" ? etikettenVerw() : v === "termine" ? termineView() : v === "sicherung" ? sicherungVerw() : exportVerw());
  }
  let h = "";
  mehrGruppen().forEach(g => {
    h += '<h2 class="sec" style="margin-top:6px">' + g[0] + '</h2><div class="card" style="padding-top:0;padding-bottom:0">';
    g[1].forEach(x => h += '<button class="zeile-btn" data-a="geheMehr" data-x="' + x[0] + '"><span class="txt"><span class="titel">' + x[1] + '</span><span class="sub">' + esc(x[2]()) + '</span></span>' + SVG_PFEIL + '</button>');
    h += '</div>';
  });
  return h;
}

/* ===============================================================
   Mehr → Lagerorte (ab 15.0.0, nur Werkstatt-Manager)
   ===============================================================*/
function lagerorteVerw(){
  const g = offline ? " disabled" : "";
  const alle = lagerorte(true);
  let h = "";
  [["raum", "Räume", "Lagerbestand: daraus kommt „frei“, Reservierungen und Nachbestellen."],
   ["bekleidung", "Bekleidung", "Wie ein Raum, dazu Ausleihe an Sportler mit Größen (Bedarf → Bekleidung)."],
   ["koffer", "Koffer &amp; Werkzeugkästen", "Zum Mitnehmen: Packliste mit Soll/Ist, Warnung vor Rennen."]].forEach(([art, titel, text]) => {
    const l = alle.filter(o => o.art === art && o.aktiv);
    h += '<h2 class="sec">' + titel + '</h2><p class="sub" style="margin-top:-6px">' + text + '</p><div class="card liste">';
    if(!l.length) h += '<div class="sub">' + (art === "bekleidung" ? 'Noch kein Bekleidungslager — „Neuer Lagerort“, Art „Bekleidung“.' : 'Noch keine angelegt.') + '</div>';
    l.forEach((o, i) => {
      const n = (DB.bestand||[]).filter(b => amOrt(b, o.name) !== 0).length;
      const st = (DB.stueck||[]).filter(s => s.ort === o.name).length;
      const pl = (DB.koffer||[]).filter(k => k.ort === o.name).length;
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(o.name) + '</strong>' +
           (o.haupt ? ' <span class="chip grau">Hauptraum</span>' : '') + (o.aktiv ? '' : ' <span class="chip grau">deaktiviert</span>') +
           '<br><span class="sub">' + n + ' Artikel' + (st ? ' · ' + st + ' Ausrüstungsteil' + (st === 1 ? '' : 'e') : '') + (art === "koffer" ? ' · Packliste ' + pl : '') + '</span></div>';
      if(!o.haupt){
        h += '<div class="knoepfe">';
        if(i > 0 && !l[i - 1].haupt) h += '<button class="btn small" data-a="ortHoch" data-x="' + o.id + '" aria-label="Nach oben: ' + esc(o.name) + '"' + g + '>↑</button>';
        h += '<button class="btn small" data-a="ortBearbeiten" data-x="' + o.id + '"' + g + '>bearbeiten</button></div>';
      }
      h += '</div>';
    });
    h += '</div>';
  });
  // Deaktivierte Orte: zugeklappt unten (bleiben für alte Buchungen erhalten)
  const aus = alle.filter(o => !o.aktiv);
  if(aus.length){
    h += '<button class="btn small link" data-a="ortAusZeigen" style="margin-top:10px">' + (view.ortAus ? 'Deaktivierte ausblenden' : 'Deaktivierte zeigen · ' + aus.length) + '</button>';
    if(view.ortAus){
      h += '<div class="card liste" style="margin-top:8px">';
      aus.forEach(o => h += '<div class="eintrag"><div class="txt"><strong>' + esc(o.name) + '</strong> <span class="chip grau">deaktiviert</span><br><span class="sub">' +
                            (o.art === "koffer" ? "Koffer / Werkzeugkasten" : o.art === "bekleidung" ? "Bekleidung" : "Raum") + '</span></div><div class="knoepfe">' +
                            '<button class="btn small" data-a="ortBearbeiten" data-x="' + o.id + '"' + g + '>bearbeiten</button></div></div>');
      h += '</div>';
    }
  }
  h += '<button class="btn primary" data-a="ortBearbeiten" data-x=""' + g + ' style="margin-top:12px;display:block">Neuer Lagerort</button>';
  h += '<p class="sub">Die Werkstatt ist an jedem Standort der Hauptraum und bleibt fest. Umbenennen zieht in allen Buchungen, Tickets und Packlisten nach. ' +
       'Löschen geht nur, solange an einem Ort nie gebucht wurde (auch eine Buchung, die später zurückgebucht wurde, zählt) — sonst deaktivieren: vorher leer räumen, dann verschwindet der Ort aus allen Listen.</p>';
  return h;
}
let ortArtWahl = "raum";
function formLagerort(id){
  const o = id ? (DB.lagerorte||[]).find(x => x.id === id) : { name:"", art:"raum", aktiv:true };
  if(!o) return;
  ortArtWahl = o.art;
  const benutzt = id && ((DB.bestand||[]).some(b => amOrt(b, o.name) !== 0) || (DB.stueck||[]).some(s => s.ort === o.name));
  modal('<h3>' + (id ? 'Lagerort bearbeiten' : 'Neuer Lagerort') + '</h3>' +
    '<div class="feld"><span class="lbl">Name</span><input type="text" id="oName" maxlength="40" value="' + esc(o.name) + '" placeholder="z. B. Kleiderkammer, Werkzeugkasten Bahn"></div>' +
    '<div class="feld"><span class="lbl">Art</span><div class="seg">' + segBtn("ortArt", "raum", "Raum", o.art) + segBtn("ortArt", "bekleidung", "Bekleidung", o.art) + segBtn("ortArt", "koffer", "Koffer", o.art) + '</div>' +
    '<p class="sub" style="margin:6px 0 0">Raum: zählt zum Lager („frei“). Bekleidung: wie ein Raum, mit Größen und Ausleihe an Sportler. Koffer/Werkzeugkasten: zum Mitnehmen, mit Packliste und Soll/Ist.</p></div>' +
    (id ? '<label class="row" style="gap:8px;margin-bottom:12px"><input type="checkbox" id="oAktiv"' + (o.aktiv ? ' checked' : '') + ' style="width:20px;height:20px"> aktiv (in Auswahllisten)</label>' +
          (benutzt ? '<p class="sub" style="margin-top:-6px">Hier liegt noch etwas — zum Deaktivieren erst umbuchen oder per Inventur auf 0 setzen.</p>' : '') : '') +
    '<div class="row wrapr" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="modalZu">Abbrechen</button>' +
    (id ? '<button class="btn" data-a="ortLoeschen" data-x="' + id + '">Löschen</button>' : '') +
    '<span class="sp"></span><button class="btn primary" data-a="ortSpeichern" data-x="' + (id || "") + '">' + (id ? 'Speichern' : 'Anlegen') + '</button></div>');
  setTimeout(() => { const e = $("oName"); if(e && !id) e.focus(); }, 50);
}

function termineView(){
  const gesperrt = offline ? " disabled" : "";
  let h = "";
  h += '<div class="card">';
  if(!(DB.termine||[]).length) h += '<p class="sub" style="margin:0 0 10px">Keine Termine eingetragen. Mit Termin warnt die App zehn Tage vorher, wenn im Koffer etwas fehlt.</p>';
  else {
    h += '<div class="liste">';
    DB.termine.forEach(t => h += '<div class="eintrag"><div class="txt"><strong>' + deLang(t.datum) + '</strong> ' + esc(t.name) + '<br><span class="sub">' + esc(t.koffer || "kein Koffer") + '</span></div>' +
      '<button class="btn small" data-a="terminWeg" data-x="' + t.id + '"' + gesperrt + '>löschen</button></div>');
    h += '</div>';
  }
  h += '<div class="trenn"><div class="grid2"><div class="feld"><span class="lbl">Datum</span><input type="date" id="tDatum"></div>' +
       '<div class="feld"><span class="lbl">Koffer</span><select id="tKoffer">' + kofferOrte().map(o => '<option value="' + esc(o) + '">' + esc(o) + '</option>').join("") + '<option value="">keiner</option></select></div></div>' +
       '<div class="feld"><span class="lbl">Rennen</span><input type="text" id="tName" placeholder="z. B. LM Bahn Cottbus"></div>' +
       '<button class="btn" data-a="terminNeu"' + gesperrt + '>Termin eintragen</button></div></div>';
  return h;
}
function artikelVerw(){
  let h = '<button class="btn primary" data-a="artikelNeu" style="margin-bottom:10px">Neuer Artikel</button><div class="card liste">';
  if(!(DB.artikel||[]).length) h += '<div class="sub">Noch keine Artikel angelegt.</div>';
  (DB.artikel||[]).forEach(a => {
    h += '<div class="eintrag"><div class="txt"><strong>' + esc(a.name) + '</strong> <span class="sub">' + esc(a.code) + ' · ' + esc(a.art) + ' · ' + eur(a.preis) +
         (a.lieferzeit_tage ? ' · Lieferzeit ' + werktageText(num(a.lieferzeit_tage)) : '') + '</span>' + (a.aktiv ? "" : ' <span class="chip grau">inaktiv</span>') + '</div>';
    h += '<button class="btn small" data-a="artikelBearbeiten" data-x="' + esc(a.code) + '">bearbeiten</button></div>';
  });
  return h + '</div>';
}
/** Mehr → Tags: erst die Kategorien, antippen öffnet deren Tag-Liste. */
function tagAnzahl(id){
  return { a:(DB.artikelTags||[]).filter(z => z.tag_id === id).length, s:(DB.stueckTags||[]).filter(z => z.tag_id === id).length };
}
function ukVerw(){
  if(!tagDa()) return '<div class="card"><p style="margin:0">Für Tags muss die Datenbank einmal aktualisiert werden: <span class="mono">db/migration_11.0.0.sql</span> im SQL-Editor von Neon ausführen, danach Data API → „Refresh schema cache“.</p></div>';
  const k = view.ukKat;
  if(k && k.charAt(0) === "#") return globVerw(k.slice(1));
  if(k && k.indexOf("@rt:") === 0 && mkDa()) return radtypVerw(Number(k.slice(4)));
  if(k && k.indexOf("@mk:") === 0 && mkDa()) return merkmalVerw(Number(k.slice(4)));
  if(k && k.charAt(0) === "@"){ view.ukKat = null; return ukVerw(); }
  if(!k){
    let h = mkDa() ? radtypenAbschnitt() + '<h2 class="sec">Kategorien · Artikel &amp; Ausrüstung</h2>' : '';
    h += '<div class="card" style="padding-top:0;padding-bottom:0">';
    kategorien("artikel").forEach(([b, name]) => {
      const l = tagListe(b);
      const kk = mkDa() ? katKopfKnoepfe(b) : null, nm = mkDa() ? mkZiele({ buchstabe:b }).length : 0;
      h += '<button class="zeile-btn' + (katAusgeblendet(b) ? ' aus' : '') + '" data-a="ukKatAuf" data-x="' + esc(b) + '"><span class="txt"><span class="titel">' + esc(name || "Kategorie " + b) + ' <span class="sub">· ' + esc(b) + '</span></span>' +
           '<span class="sub">' + (l.length ? esc(l.map(t => t.name).join(", ")) : "keine Tags") + (nm ? ' · ' + anzahlText(nm, "Merkmal", "Merkmale") : '') + '</span></span>' + (kk ? '<span class="chips">' + kk.chip + '</span>' : '') + SVG_PFEIL + '</button>';
    });
    h += '</div><p class="sub">Tags gehören zu einer Kategorie (dem Buchstaben im Code). Ein Artikel oder Teil kann mehrere Tags seiner Kategorie haben, z. B. Kettenblattschrauben unter „Kurbel“ und „Kleinteile“. Codes und Etiketten bleiben gleich.</p>';
    if(!globDa()) return h + '<div class="card"><p style="margin:0">Für übergreifende Tags (Marke, Disziplin …) muss die Datenbank einmal aktualisiert werden: <span class="mono">db/migration_20.8.0.sql</span> im SQL-Editor von Neon ausführen, danach Data API → „Refresh schema cache“.</p></div>';
    if(mkDa()) h += merkmaleAbschnitt();
    h += '<h2 class="sec">Übergreifende Tags</h2><div class="card" style="padding-top:0;padding-bottom:0">';
    tagGruppenAlle().forEach(gr => {
      const g = gr.name, l = globListe(g);
      h += '<button class="zeile-btn' + (gr.aus ? ' aus' : '') + '" data-a="ukKatAuf" data-x="#' + esc(g) + '"><span class="txt"><span class="titel">' + esc(g) + '</span>' +
           '<span class="sub">' + (l.length ? esc(l.slice(0, 8).map(t => t.name).join(", ") + (l.length > 8 ? " … (" + l.length + ")" : "")) : "noch keine") + '</span></span>' +
           (mkDa() ? '<span class="chips">' + herkunftChip(gr.vorgabe, gr.aus) + '</span>' : '') + SVG_PFEIL + '</button>';
    });
    h += '</div>';
    if(mkDa() && darf("manager")) h += '<div class="row wrapr" style="gap:8px;margin:-4px 0 10px"><button class="btn small" data-a="tgForm" data-x="">+ eigene Tag-Gruppe</button></div>';
    return h + '<p class="sub">Übergreifende Tags passen zu jeder Kategorie — z. B. ein Schlauch mit „Straße“, „Cross“ und „Schwalbe“. Marken entstehen aus dem Feld „Marke“ an Artikeln und Ausrüstungsteilen, Disziplinen aus den Radtypen.' +
           (mkDa() ? ' Mit Schloss: zentrale Vorgabe — gilt an allen Standorten und lässt sich hier nur ausblenden.' : '') + '</p>';
  }
  const l = tagListe(k);
  const kk = mkDa() ? katKopfKnoepfe(k) : null;
  let h = '<button class="btn small zurueck" data-a="ukKatZu">← ' + (mkDa() ? 'Kategorien, Tags &amp; Merkmale' : 'alle Kategorien') + '</button>' +
          '<div class="row wrapr" style="gap:8px;align-items:center;margin:4px 0 10px"><h3 style="margin:0">' + esc(kategorieName(k)) + ' <span class="sub">· ' + esc(k) + '</span></h3>' +
          (kk ? kk.chip + '<span class="sp"></span>' + kk.knoepfe : katDa() ? '<span class="sp"></span><button class="btn small" data-a="katUmbenennen" data-x="' + esc(k) + '">Name ändern</button>' : '') +
          '</div>' + (kk && katAusgeblendet(k) ? '<p class="sub" style="margin:-4px 0 10px">Ausgeblendet: für neue Artikel und Ausrüstungsteile nicht mehr wählbar; vorhandene bleiben.</p>' : '') +
          '<h2 class="sec" style="margin-top:4px">Tags</h2><div class="card"><div class="liste">';
  if(!l.length) h += '<div class="sub">Noch keine Tags.</div>';
  l.forEach((t, i) => {
    const n = tagAnzahl(t.id);
    const txt = [n.a ? n.a + " Artikel" : "", n.s ? n.s + " Teile" : ""].filter(Boolean).join(" · ") || "leer";
    // Umbenennen, Löschen und Reihenfolge: nur Werkstatt-Manager; Trainer sehen die Tags als Liste
    h += '<div class="eintrag">' + (darf("manager")
           ? '<button class="lzeile" data-a="ukUmbenennen" data-x="' + t.id + '"><strong>' + esc(t.name) + '</strong><br><span class="sub">' + txt + '</span></button>'
           : '<div class="txt"><strong>' + esc(t.name) + '</strong><br><span class="sub">' + txt + '</span></div>') +
         (i ? '<button class="btn small" data-a="ukHoch" data-x="' + t.id + '" aria-label="' + esc(t.name) + ' nach oben">↑</button>' : '') + '</div>';
  });
  h += '</div>' + (darf("manager") ? '<p class="sub" style="margin:8px 0 0">Name antippen: umbenennen oder löschen. ↑ ändert die Reihenfolge der Filter und Überschriften.</p>' : '') +
       '<div class="row" style="gap:8px;margin-top:10px"><input type="text" id="ukNeuName" placeholder="Neuer Tag, z. B. Schläuche" style="flex:1">' +
       '<button class="btn primary" data-a="ukNeu" data-x="' + esc(k) + '">Hinzufügen</button></div></div>';
  if(l.length || globWahlListe().length){
    const ohneA = (DB.artikel||[]).filter(a => a.aktiv && stueckKategorie(a.code) === k && !tagsVon("artikel", a.code).length).length;
    const ohneS = (DB.stueck||[]).filter(s => s.ort !== "ausgemustert" && stueckKategorie(s.nummer) === k && !tagsVon("stueck", s.nummer).length).length;
    h += '<h2 class="sec">Zuordnen</h2><div class="card" style="padding-top:0;padding-bottom:0">' +
         '<button class="zeile-btn" data-a="ukZuordnen" data-x="artikel|' + esc(k) + '"><span class="txt"><span class="titel">Lager-Artikel</span><span class="sub">' + (ohneA ? ohneA + " ohne Tag" : "alle haben Tags") + '</span></span>' + SVG_PFEIL + '</button>' +
         '<button class="zeile-btn" data-a="ukZuordnen" data-x="stueck|' + esc(k) + '"><span class="txt"><span class="titel">Ausrüstung</span><span class="sub">' + (ohneS ? ohneS + " ohne Tag" : "alle haben Tags") + '</span></span>' + SVG_PFEIL + '</button></div>';
  }
  if(mkDa() && (DB.kategorien || []).some(x => x.buchstabe === k)) h += zielAbschnitt({ buchstabe:k }) + nrMerkmalAbschnitt(k);
  return h;
}
/** Wählbare übergreifende Tags (Disziplin, eigene Gruppen), nach Gruppe und Name. */
function globWahlListe(){ return tagGruppenWahl().reduce((l, g) => l.concat(globListe(g).filter(globWaehlbar)), []); }
/** Mehr → Tags → eine Gruppe übergreifender Tags (Marke, Disziplin, eigene). */
function globVerw(g){
  const l = globListe(g), diszi = mkDa() && g === DISZIPLIN, mgr = darf("manager") && !diszi;
  const gk = mkDa() ? gruppeKopfKnoepfe(g) : { chip:"", knoepfe:"" };
  let h = '<button class="btn small zurueck" data-a="ukKatZu">← ' + (mkDa() ? 'Kategorien, Tags &amp; Merkmale' : 'alle Tags') + '</button>' +
          '<div class="row wrapr" style="gap:8px;align-items:center;margin:4px 0 10px"><h3 style="margin:0">' + esc(g) + ' <span class="sub">· übergreifend</span></h3>' + gk.chip + '<span class="sp"></span>' + gk.knoepfe + '</div><div class="card"><div class="liste">';
  if(!l.length) h += '<div class="sub">Noch keine.</div>';
  l.forEach(t => {
    const n = tagAnzahl(t.id);
    const txt = [n.a ? n.a + " Artikel" : "", n.s ? n.s + " Teile" : ""].filter(Boolean).join(" · ") || "leer";
    const ausTxt = diszi && !globWaehlbar(t) ? ' · Radtyp hier ausgeblendet' : '';
    h += '<div class="eintrag">' + (mgr
           ? '<button class="lzeile" data-a="ukUmbenennen" data-x="' + t.id + '"><strong>' + esc(t.name) + '</strong><br><span class="sub">' + txt + '</span></button>'
           : '<div class="txt"><strong>' + esc(t.name) + '</strong><br><span class="sub">' + txt + ausTxt + '</span></div>') +
         '<button class="btn small" data-a="gzAuf" data-x="' + t.id + '|artikel">zuordnen</button></div>';
  });
  h += '</div><p class="sub" style="margin:8px 0 0">' + (mgr ? 'Name antippen: umbenennen' + (g === "Marke" ? ' oder zusammenführen' : '') + ', löschen. ' : '') + '„zuordnen“: vielen Artikeln oder Ausrüstungsteilen auf einmal geben.</p>' +
       (diszi ? '' : '<div class="row" style="gap:8px;margin-top:10px"><input type="text" id="ukNeuName" placeholder="' + (g === "Marke" ? "Neue Marke, z. B. Campagnolo" : "Neu, z. B. Winter") + '" style="flex:1">' +
       '<button class="btn primary" data-a="ukNeu" data-x="#' + esc(g) + '">Hinzufügen</button></div>') + '</div>';
  h += diszi
    ? '<p class="sub">Die Disziplinen sind die Radtypen dieses Standorts (außer „Sonstiges“). Eine neue Disziplin entsteht mit einem neuen Radtyp, umbenannt wird beim Radtyp. Ein Teil kann mehrere Disziplinen haben; ohne Disziplin passt es zu allem.</p>'
    : g === "Marke"
    ? '<p class="sub">Marken setzt das Feld „Marke“ an Artikeln und Ausrüstungsteilen. Umbenennen ändert das Feld überall mit. Heißt der neue Name wie eine vorhandene Marke, werden beide zusammengeführt — so lassen sich Schreibweisen wie „shimano“ und „Shimano“ vereinen. Eine Marke, die noch eingetragen ist, lässt sich nicht löschen.</p>'
    : '<p class="sub">Vergeben im Formular des Artikels bzw. Ausrüstungsteils (unter „Übergreifend“) oder für viele auf einmal über eine Kategorie → Zuordnen.</p>';
  return h;
}
/** Einen Tag vielen Artikeln/Einzelstücken einer Kategorie auf einmal geben oder wegnehmen:
    Tag wählen — angehakt ist, wer ihn schon hat. */
let uzZeilen = [];
function ukZuordnenDialog(x){
  const [tab, k] = x.split("|"), l = tagListe(k), gl = globWahlListe();
  if(!l.length && !gl.length) return;
  if(tab === "artikel"){
    uzZeilen = katSortieren("l", (DB.bestand||[]).filter(b => b.aktiv && stueckKategorie(b.code) === k), b => b.code).map(b => {
      const ids = tagsVon("artikel", b.code);
      return { werte:[b.code], ids, glob:globTagsVon("artikel", b.code, true), html:'<strong>' + esc(b.name) + '</strong> <span class="sub">' + esc(b.code) + '</span>' };
    });
  } else {
    // Serien als eine Zeile
    const gruppen = {}, reihe = [];
    katSortieren("inv", (DB.stueck||[]).filter(s => s.ort !== "ausgemustert" && stueckKategorie(s.nummer) === k), s => s.nummer).forEach(s => {
      const key = serienSchluessel(s); if(!gruppen[key]){ gruppen[key] = []; reihe.push(key); } gruppen[key].push(s);
    });
    uzZeilen = reihe.map(key => {
      const g = gruppen[key];
      return { werte:g.map(s => s.nummer), ids:tagsVon("stueck", g[0].nummer), glob:globTagsVon("stueck", g[0].nummer, true),
               html:(g.length > 1 ? '<strong>' + g.length + '×</strong> ' : '<strong>' + esc(g[0].nummer) + '</strong> ') + esc(g[0].typ) + (g[0].marke ? ' · ' + esc(g[0].marke) : '') +
                    (g.length > 1 ? ' <span class="sub">' + esc(nummernText(g.map(s => s.nummer))) + '</span>' : '') };
    });
  }
  if(!uzZeilen.length){ toast("In " + kategorieName(k) + " gibt es keine " + (tab === "artikel" ? "Artikel." : "Ausrüstungsteile."), true); return; }
  let h = '<h3>Zuordnen · ' + esc(kategorieName(k)) + '</h3><p class="sub" style="margin-top:-6px">Tag wählen, dann ' + (tab === "artikel" ? "Lager-Artikel" : "Ausrüstungsteile") + ' an- oder abhaken. Angehakt = hat den Tag.</p>' +
          '<div class="feld"><span class="lbl">Tag</span><select id="uzZiel" data-c="uzTag">' +
            (gl.length && l.length ? '<optgroup label="' + esc(kategorieName(k)) + '">' : '') + l.map(t => '<option value="' + t.id + '">' + esc(t.name) + '</option>').join("") + (gl.length && l.length ? '</optgroup>' : '') +
            tagGruppenWahl().map(g => { const gl2 = globListe(g).filter(globWaehlbar); return gl2.length ? '<optgroup label="' + g + ' (übergreifend)">' + gl2.map(t => '<option value="' + t.id + '">' + esc(t.name) + '</option>').join("") + '</optgroup>' : ''; }).join("") +
          '</select></div>' +
          '<div class="row" style="gap:4px;justify-content:flex-end"><button class="btn small link" data-a="uzOhne">nur ohne Tag</button><button class="btn small link" data-a="uzAlle">alle</button><button class="btn small link" data-a="uzKeine">keine</button></div>' +
          '<div class="liste" id="uzListe" style="max-height:50vh;overflow:auto;margin-bottom:10px">' + uzListe((l[0] || gl[0]).id) + '</div>' +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="ukZuordnenSpeichern" data-x="' + esc(x) + '">Speichern</button></div>';
  modal(h);
}
function uzListe(tagId){
  return uzZeilen.map((z, i) => { const alle = z.ids.concat(z.glob || []);
    return '<label class="eintrag" style="cursor:pointer"><input type="checkbox" data-uz="' + i + '" data-ohne="' + (z.ids.length ? 0 : 1) + '"' + (alle.indexOf(tagId) >= 0 ? " checked" : "") + ' style="width:20px;height:20px">' +
           '<div class="txt">' + z.html + '<br><span class="sub">' + (z.ids.length ? esc(tagNamen(z.ids)) : 'ohne Tag') + (z.glob && z.glob.length ? ' · ' + esc(tagNamen(z.glob)) : '') + '</span></div></label>'; }).join("");
}
/* ---------------------------------------------------------------
   Übergreifenden Tag vielen zuordnen (ab 20.9.0): eine Liste aller
   Lager-Artikel bzw. Einzelstücke über alle Kategorien, mit Suche,
   Kategorie-Filter und „nur ohne …“. Angehakt = hat den Tag.
   Baugruppe/Disziplin speichern über tag_zuordnen; bei einer Marke wird
   das Feld „Marke“ gesetzt bzw. geleert (der Tag folgt in der Datenbank).
----------------------------------------------------------------*/
let gz = null;   // { tagId, art:"artikel"|"stueck", kat, q, nurOhne, zeilen:[…], haken:{ key:bool } }
/** Zeilen für die Liste: Artikel einzeln, Einzelstücke als Serie (eine Zeile). */
function gzZeilen(art, t){
  const marke = t.gruppe === "Marke", gleich = v => (v || "").trim().toLowerCase() === t.name.toLowerCase();
  if(art === "artikel"){
    return katSortieren("l", (DB.bestand || []).filter(b => b.aktiv), b => b.code).map(b => {
      const a = artikel(b.code) || {}, glob = globTagsVon("artikel", b.code);
      return { key:b.code, werte:[b.code], kat:stueckKategorie(b.code), marke:(a.marke || "").trim(),
               hat: marke ? gleich(a.marke) : glob.indexOf(t.id) >= 0,
               ohne: marke ? !(a.marke || "").trim() : !glob.some(id => (tagNachId(id) || {}).gruppe === t.gruppe),
               such:(b.name + " " + b.code + " " + (a.marke || "") + " " + tagNamen(alleTagsVon("artikel", b.code))).toLowerCase(),
               html:'<strong>' + esc(b.name) + '</strong> <span class="sub">' + esc(b.code) + '</span>', glob };
    });
  }
  const gruppen = {}, reihe = [];
  katSortieren("inv", (DB.stueck || []).filter(s => s.ort !== "ausgemustert"), s => s.nummer).forEach(s => {
    const k = serienSchluessel(s); if(!gruppen[k]){ gruppen[k] = []; reihe.push(k); } gruppen[k].push(s);
  });
  return reihe.map(k => {
    const g = gruppen[k], s = g[0], glob = globTagsVon("stueck", s.nummer);
    return { key:k, werte:g.map(x => x.nummer), kat:stueckKategorie(s.nummer), marke:(s.marke || "").trim(),
             hat: marke ? gleich(s.marke) : glob.indexOf(t.id) >= 0,
             ohne: marke ? !(s.marke || "").trim() : !glob.some(id => (tagNachId(id) || {}).gruppe === t.gruppe),
             such:(g.map(x => x.nummer).join(" ") + " " + s.typ + " " + (s.marke || "") + " " + (s.detail || "") + " " + tagNamen(alleTagsVon("stueck", s.nummer))).toLowerCase(),
             html:(g.length > 1 ? '<strong>' + g.length + '×</strong> ' : '<strong>' + esc(s.nummer) + '</strong> ') + esc(s.typ) +
                  (g.length > 1 ? ' <span class="sub">' + esc(nummernText(g.map(x => x.nummer))) + '</span>' : ''), glob };
  });
}
function gzOeffnen(tagId, art){
  const t = tagNachId(tagId); if(!t || !t.gruppe) return;
  gz = { tagId:t.id, art:art === "stueck" ? "stueck" : "artikel", kat:"", q:"", nurOhne:false, zeilen:[], haken:{} };
  gzLaden();
  gzZeigen();
}
function gzLaden(){
  const t = tagNachId(gz.tagId);
  gz.zeilen = gzZeilen(gz.art, t);
  gz.haken = {}; gz.zeilen.forEach(z => gz.haken[z.key] = z.hat);
}
/** Sichtbare Zeilen nach Suche, Kategorie und „nur ohne“. */
function gzSichtbar(){
  const q = gz.q.trim().toLowerCase();
  return gz.zeilen.filter(z => (!gz.kat || z.kat === gz.kat) && (!gz.nurOhne || z.ohne || gz.haken[z.key] !== z.hat) && (!q || z.such.indexOf(q) >= 0));
}
function gzAenderungen(){
  const dazu = gz.zeilen.filter(z => gz.haken[z.key] && !z.hat), weg = gz.zeilen.filter(z => !gz.haken[z.key] && z.hat);
  return { dazu, weg, n:dazu.reduce((m, z) => m + z.werte.length, 0) + weg.reduce((m, z) => m + z.werte.length, 0) };
}
function gzListeHtml(){
  const t = tagNachId(gz.tagId), marke = t.gruppe === "Marke", l = gzSichtbar();
  if(!l.length) return '<div class="sub" style="padding:8px 0">Nichts gefunden.</div>';
  return l.map(z => {
    const an = !!gz.haken[z.key];
    // Was die Zeile in dieser Gruppe schon hat (bei Marke: die eingetragene, wenn sie abweicht)
    const sonst = marke ? (z.marke && z.marke.toLowerCase() !== t.name.toLowerCase() ? z.marke : "")
                        : z.glob.map(tagNachId).filter(x => x && x.gruppe === t.gruppe && x.id !== t.id).map(x => x.name).join(", ");
    return '<label class="eintrag" style="cursor:pointer"><input type="checkbox" data-c="gzHaken" data-x="' + esc(z.key) + '"' + (an ? " checked" : "") + ' style="width:20px;height:20px;flex:0 0 auto">' +
           '<div class="txt">' + z.html + '<br><span class="sub">' + esc(kategorieName(z.kat)) +
           (sonst ? ' · <span style="color:' + (marke && an ? 'var(--warn)' : 'inherit') + '">' + esc((marke ? "Marke " : "") + sonst) + (marke && an ? ' → wird ' + esc(t.name) : '') + '</span>' : '') +
           (an !== z.hat ? ' · <strong>' + (an ? 'neu' : 'entfernen') + '</strong>' : '') + '</span></div></label>';
  }).join("");
}
function gzKopfHtml(){
  const t = tagNachId(gz.tagId), marke = t.gruppe === "Marke";
  const c = {}; gz.zeilen.forEach(z => { if(!gz.nurOhne || z.ohne || gz.haken[z.key] !== z.hat) c[z.kat] = (c[z.kat] || 0) + 1; });
  let h = '<div class="chipzeile" style="margin-bottom:8px"><button class="btn small' + (gz.kat ? '' : ' primary') + '" data-a="gzKat" data-x="">Alle</button>';
  Object.keys(c).sort().forEach(k => h += '<button class="btn small' + (gz.kat === k ? ' primary' : '') + '" data-a="gzKat" data-x="' + esc(k) + '">' + esc(kategorieName(k)) + ' · ' + c[k] + '</button>');
  h += '</div><div class="row" style="gap:4px;justify-content:flex-end;flex-wrap:wrap">' +
       '<button class="btn small' + (gz.nurOhne ? ' primary' : ' link') + '" data-a="gzOhne">' + (marke ? 'nur ohne Marke' : 'nur ohne ' + esc(t.gruppe)) + '</button>' +
       '<button class="btn small link" data-a="gzAlle" data-x="1">alle sichtbaren an</button><button class="btn small link" data-a="gzAlle" data-x="">aus</button></div>';
  return h;
}
function gzFussHtml(){
  const a = gzAenderungen();
  return '<span class="sub">' + (a.n ? a.n + (a.n === 1 ? " Änderung" : " Änderungen") : "keine Änderung") + '</span>';
}
function gzZeigen(){
  const t = tagNachId(gz.tagId), marke = t.gruppe === "Marke";
  modal('<h3>' + esc(t.name) + ' zuordnen</h3><p class="sub" style="margin-top:-6px">' + esc(t.gruppe) + ' · über alle Kategorien. Angehakt = ' +
        (marke ? 'hat diese Marke. Anhaken setzt das Feld „Marke“, abhaken leert es.' : 'hat den Tag.') + '</p>' +
        '<div class="feld"><div class="seg">' + segBtn("gzArt", "artikel", "Lager-Artikel", gz.art) + segBtn("gzArt", "stueck", "Ausrüstung", gz.art) + '</div></div>' +
        '<div class="feld"><input type="search" id="gzSuche" data-c="gzSuche" placeholder="Name, Nummer, Marke, Tag" value="' + esc(gz.q) + '" autocomplete="off"></div>' +
        '<div id="gzKopf">' + gzKopfHtml() + '</div>' +
        '<div class="liste" id="gzListe" style="max-height:50vh;overflow:auto;margin-bottom:10px">' + gzListeHtml() + '</div>' +
        '<div class="row wrapr" style="gap:8px;align-items:center"><button class="btn" data-a="modalZu">Abbrechen</button><span id="gzFuss">' + gzFussHtml() + '</span>' +
        '<span class="sp"></span><button class="btn primary" data-a="gzSpeichern">Speichern</button></div>');
}
/** Nur Liste, Filterzeile und Zähler neu (Fokus im Suchfeld bleibt). */
function gzTeileNeu(){
  if(!gz) return;
  const l = $("gzListe"), k = $("gzKopf"), f = $("gzFuss");
  if(l) l.innerHTML = gzListeHtml();
  if(k) k.innerHTML = gzKopfHtml();
  if(f) f.innerHTML = gzFussHtml();
}
function rechnungenVerw(){
  const summen = {};
  (DB.offenePosten||[]).forEach(p => { summen[p.sportler_id] = (summen[p.sportler_id] || 0) + (-num(p.menge) * num(p.einzelpreis)); });
  let h = '<h2 class="sec" style="margin-top:0">Offen, noch nicht berechnet</h2><div class="card liste">';
  const ids = Object.keys(summen).filter(id => summen[id] > 0);
  if(!ids.length) h += '<div class="sub">Keine offenen Posten.</div>';
  ids.forEach(id => {
    h += '<div class="eintrag"><div class="txt"><strong>' + esc(sportlerName(Number(id))) + '</strong><br><span class="sub">' + eur(summen[id]) + '</span></div>' +
         '<div class="knoepfe"><button class="btn small" data-a="postenZeigen" data-x="' + id + '">Posten</button>' +
         '<button class="btn small primary" data-a="rechnungErstellen" data-x="' + id + '">Rechnung erstellen</button></div></div>';
  });
  h += '</div><h2 class="sec">Rechnungen</h2><div class="card liste">';
  if(!(DB.rechnungen||[]).length) h += '<div class="sub">Noch keine Rechnungen.</div>';
  (DB.rechnungen||[]).forEach(r => {
    const st = r.status === "storniert";
    h += '<div class="eintrag"><div class="txt"><strong' + (st ? ' style="text-decoration:line-through;color:var(--ink-2)"' : '') + '>' + esc(r.nummer) + '</strong> · ' + esc(sportlerName(r.sportler_id)) + '<br><span class="sub">' + deLang(r.datum) + ' · ' + eur(r.summe) + '</span></div>';
    h += '<div class="knoepfe"><button class="btn small" data-a="rechnungZeigen" data-x="' + r.id + '">anzeigen</button>';
    h += st ? '<span class="chip grau">storniert</span></div></div>'
            : '<button class="btn small' + (r.status === "offen" ? "" : " primary") + '" data-a="rechnungStatus" data-x="' + r.id + '">' + (r.status === "offen" ? "offen" : "bezahlt ✓") + '</button></div></div>';
  });
  return h + '</div>';
}
function exportVerw(){
  return '<div class="card"><p style="margin-top:0">Einzelne Tabellen zum Weiterverarbeiten in Excel. Getrennt mit Semikolon, Dezimalkomma.</p>' +
    '<div style="display:grid;gap:8px"><button class="btn" data-a="export" data-x="bestand">Bestand</button>' +
    '<button class="btn" data-a="export" data-x="buchungen">Alle Buchungen</button>' +
    '<button class="btn" data-a="export" data-x="tickets">Alle Tickets</button>' +
    '<button class="btn" data-a="export" data-x="stueck">Ausrüstung</button>' +
    '<button class="btn" data-a="export" data-x="raeder">Räder</button></div></div>';
}

/* ---------------------------------------------------------------
   Formulare für Stammdaten
----------------------------------------------------------------*/
function feld(label, id, wert, typ, extra){
  return '<div class="feld"><span class="lbl">' + label + '</span><input type="' + (typ || "text") + '" id="' + id + '" value="' + esc(wert == null ? "" : wert) + '"' + (extra || "") + '></div>';
}
function auswahl(label, id, optionen, wert){
  let h = '<div class="feld"><span class="lbl">' + label + '</span><select id="' + id + '">';
  optionen.forEach(o => { const v = Array.isArray(o) ? o[0] : o, t = Array.isArray(o) ? o[1] : o; h += '<option value="' + esc(v) + '"' + (String(v) === String(wert == null ? "" : wert) ? " selected" : "") + '>' + esc(t) + '</option>'; });
  return h + '</select></div>';
}
/* ---------------------------------------------------------------
   Automatische Nummern: Kategorie wählen (= Buchstabe), die Zifferngruppe
   folgt aus der Art (Stück 1xx, Vorrat 5xx, Pauschale 9xx, Einzelstück 2xx).
   Die Datenbank vergibt beim Speichern die nächste freie Nummer
   (höchste + 1). Die Vorschau zeigt, was es voraussichtlich wird.
----------------------------------------------------------------*/
const BUCHSTABEN = [["A","Antrieb"],["B","Bremse"],["C","Cockpit & Vorbau"],["L","Laufrad & Reifen"],["R","Rahmen"],["W","Werkstattmaterial"]];
const GRUPPE_FUER_ART = { "Stück":1, "Vorrat":5, "Pauschale":9 };
let nrForm = null;      // { typ:"artikel"|"stueck"|"rad", modus:"auto"|"eigen" }
let nrLauf = 0;

/** Gibt es die Tabelle kategorie (Migration 13.0.0)? */
function katDa(){ return Array.isArray(DB.kategorien); }
/** Buchstabe → Name: aus der Datenbank, sonst die festen Namen im Code. */
function katNamen(){
  const m = {};
  if(katDa()) DB.kategorien.forEach(k => m[k.buchstabe] = k.name);
  else BUCHSTABEN.forEach(b => m[b[0]] = b[1]);
  return m;
}
/** Ist der Buchstabe schon belegt — mit Namen oder in einem Code? */
function katBelegt(b){
  if(katNamen()[b]) return true;
  const re = new RegExp("^" + b + "-");
  return (DB.artikel||[]).some(a => re.test(a.code)) || (DB.stueck||[]).some(x => re.test(x.nummer));
}
/** Kategorien: alle mit Namen plus alle Buchstaben, die in Codes schon vorkommen. */
/** Kategorien, die es bei Einzelstücken nicht gibt (solange keins davon existiert). */
const NICHT_BEI_EINZELSTUECK = ["B"];
function kategorien(typ){
  const da = {}, namen = katNamen();
  Object.keys(namen).forEach(k => { if(typ !== "stueck" || NICHT_BEI_EINZELSTUECK.indexOf(k) < 0) da[k] = namen[k]; });
  const codes = typ === "stueck" ? (DB.stueck||[]).map(x => x.nummer) : (DB.artikel||[]).map(a => a.code).concat((DB.stueck||[]).map(x => x.nummer));
  codes.forEach(c => {
    const b = codeBuchstabe(c); if(b && !da[b]) da[b] = "";
  });
  return Object.keys(da).sort().map(k => [k, da[k]]);
}
function kategorieOptionen(gruppe){
  let h = '<option value="">— bitte wählen —</option>';
  kategorien(nrForm && nrForm.typ).filter(([k]) => !katAusgeblendet(k)).forEach(([k, name]) => {
    const nm = nrForm && nrForm.typ === "stueck" ? nrMerkmalVon(k) : null;   // Nummer nach Merkmal (ab 22.7.0)
    h += '<option value="' + k + '">' + esc(name || "Kategorie " + k) + ' · ' + esc(kuerzel()) + '-' + k + '-' + (nm ? esc(nm.name) + '-01' : gruppe + 'xx') + '</option>';
  });
  return h + (darf("arbeiten") ? '<option value="_neu">＋ neue Kategorie …</option>' : '');
}
/** Gewählter Buchstabe — aus der Liste oder bei „neue Kategorie“ aus dem Eingabefeld. */
function nrBuchstabe(){
  const k = wert("nrKat");
  return (k === "_neu" ? wert("nrBuch") : k).toUpperCase();
}
/* Feld „Tags“ in den Formularen: Chips zum An-/Austippen. Oben die Tags der gewählten
   Kategorie („+ neuer Tag“ legt direkt einen in dieser Kategorie an), darunter
   übergreifende Tags (ab 20.8.0): nur die gewählten und die in dieser Kategorie
   häufigsten; alle übrigen findet das Suchfeld, das auch neue anlegt. */
/** Kategorie-Buchstabe im offenen Formular: beim Bearbeiten fest (aus dem Code),
    beim Anlegen aus der Kategorie-Auswahl bzw. der eigenen Nummer. */
function formKat(){
  const box = $("ukBox"); if(!box) return "";
  if(box.dataset.kat) return box.dataset.kat;
  if(!nrForm) return "";
  if(nrForm.modus === "auto"){ const b = nrBuchstabe(); return /^[A-Z]{1,3}$/.test(b) ? b : ""; }
  return codeBuchstabe(mitKuerzel(wert("nrEigenWert")));
}
const GLOB_VORSCHLAEGE = 6;   // so viele nicht gewählte übergreifende Tags als Vorschlag
function tagAuswahl(kat, aktuell){
  let h;
  if(!kat) h = '<span class="lbl">Tags</span><p class="sub" style="margin:0 0 6px">Kategorie-Tags: erst Kategorie wählen.</p>';
  else {
    h = '<span class="lbl">Tags (antippen = an/aus)</span><div class="tagwahl">';
    tagListe(kat).forEach(t => h += '<button type="button" class="btn small" data-a="tagUmschalten" data-t="' + t.id + '" aria-pressed="' + (aktuell.indexOf(t.id) >= 0) + '">' + esc(t.name) + '</button>');
    h += '<button type="button" class="btn small link" data-a="tagNeuImFormular">+ neuer Tag</button></div>';
  }
  return h + (globDa() ? globAuswahl(kat, aktuell) : '');
}
/** Übergreifende Tags, die in der Kategorie (ohne Kategorie: überall) am häufigsten vergeben sind. */
function globVorschlaege(kat){
  const n = {};
  const sichtbar = tagGruppenWahl();
  const z = (schluessel, id) => { const t = tagNachId(id); if(globWaehlbar(t) && sichtbar.indexOf(t.gruppe) >= 0 && (!kat || stueckKategorie(schluessel) === kat)) n[id] = (n[id] || 0) + 1; };
  (DB.artikelTags || []).forEach(x => z(x.code, x.tag_id));
  (DB.stueckTags || []).forEach(x => z(x.nummer, x.tag_id));
  return Object.keys(n).map(Number).sort((a, b) => (n[b] - n[a]) || globSort(tagNachId(a), tagNachId(b)));
}
function globAuswahl(kat, aktuell){
  const gew = aktuell.map(tagNachId).filter(globWahl).sort(globSort).map(t => t.id);
  const vor = globVorschlaege(kat).filter(id => gew.indexOf(id) < 0).slice(0, GLOB_VORSCHLAEGE);
  let h = '<div class="globwahl"><span class="lbl" style="margin-top:8px">Übergreifend (' + esc(tagGruppenWahl().join(", ")) + ')</span><div class="tagwahl">';
  gew.concat(vor).forEach(id => { const t = tagNachId(id);
    h += '<button type="button" class="btn small glob" data-a="tagUmschalten" data-t="' + t.id + '" aria-pressed="' + (gew.indexOf(id) >= 0) + '" title="' + esc(t.gruppe) + '">' + esc(t.name) + '</button>'; });
  if(!gew.length && !vor.length) h += '<span class="sub">Noch keine — unten suchen oder neu anlegen.</span>';
  const neuOk = tagGruppenNeu().length;
  h += '</div><input type="search" id="gtSuche" data-c="gtSuche" placeholder="' + (globWahlListe().length ? (neuOk ? 'Weitere suchen oder neu anlegen …' : 'Weitere suchen: Bahn, Straße …') : 'Neu anlegen …') + '" autocomplete="off" style="margin-top:6px">' +
       '<div class="tagwahl" id="gtTreffer" style="margin-top:6px"></div></div>';
  return h;
}
/** Treffer zur Eingabe im Suchfeld: passende übergreifende Tags (noch nicht gewählt) und „neu anlegen“. */
function gtTreffer(eingabe){
  const q = (eingabe || "").trim().toLowerCase(); if(!q) return "";
  const gew = tagsImFormular();
  const alle = globWahlListe(), genau = alle.some(t => t.name.toLowerCase() === q);
  const l = alle.filter(t => t.name.toLowerCase().indexOf(q) >= 0 && gew.indexOf(t.id) < 0).slice(0, 12);
  let h = l.map(t => '<button type="button" class="btn small glob" data-a="gtWaehlen" data-x="' + t.id + '">' + esc(t.name) + ' <span class="sub">· ' + esc(t.gruppe) + '</span></button>').join("");
  if(!genau) tagGruppenNeu().forEach(g => h += '<button type="button" class="btn small link" data-a="gtNeu" data-x="' + g + '">+ „' + esc(eingabe.trim()) + '“ als ' + g + '</button>');
  return h || '<span class="sub">' + (genau ? 'Schon gewählt.' : 'Nichts gefunden.') + '</span>';
}
/** kat: fester Buchstabe (Bearbeiten) oder leer (folgt der Nummernwahl). */
function ukBox(kat, aktuell){
  if(!tagDa()) return "";
  return '<div class="feld" id="ukBox" data-kat="' + esc(kat || "") + '">' + tagAuswahl(kat, aktuell || []) + '</div>';
}
function tagsImFormular(){ return Array.from(document.querySelectorAll('#ukBox [data-t][aria-pressed="true"]')).map(b => Number(b.dataset.t)); }
function ukBoxAktualisieren(){
  mkBoxAktualisieren();   // Merkmal-Felder folgen der Kategorie bzw. dem Radtyp (ab 21.0.0)
  const box = $("ukBox"); if(!box || box.dataset.kat) return;
  box.innerHTML = tagAuswahl(formKat(), tagsImFormular());
}
/** Für Speichern: undefined = kein Feld (Tags nicht anfassen), sonst die gewählten ids der Kategorie. */
function ukFormWert(){
  if(!$("ukBox")) return undefined;
  const k = formKat();
  return tagsImFormular().filter(id => { const t = tagNachId(id); return t && (t.buchstabe === k || globWahl(t)); });
}
/** Tag-Feld neu zeichnen und dabei ids dazunehmen (übergreifende Tags aus Suche/Neu). */
function ukBoxMit(ids){
  const box = $("ukBox"); if(!box) return;
  const gew = tagsImFormular(); ids.forEach(id => { if(gew.indexOf(id) < 0) gew.push(id); });
  box.innerHTML = tagAuswahl(formKat(), gew);
}
/* ---------------------------------------------------------------
   Rad-Nummern (ab 19.0.0): Jeder Standort kann eine Vorlage festlegen
   (Mehr → Rad-Nummern), z. B. HSG-TR. Dann heißen Räder
   <Kürzel>-HSG-TR-BR-0042; eingetippt wird nur die Zahl, das Kürzel
   und der feste Teil kommen automatisch davor.
----------------------------------------------------------------*/
function radVorlage(){ return (STANDORT && STANDORT.rad_vorlage) || ""; }
function radStellen(){ return Number(STANDORT && STANDORT.rad_stellen) || 2; }
/** Fester Teil der Rad-ID ohne Kürzel, z. B. „HSG-TR-BR-“ (ohne Vorlage „BR-“).
    Gehört das Rad einem Kostenträger mit Kürzel: dessen Reihe, z. B. „DAS-BR-“ (ab 21.3.0). */
function radPraefix(typ, eig){ const m = ktKuerzel(eig) || radVorlage(); return (m ? m + "-" : "") + radKuerzelVon(typ) + "-"; }   // Kürzel aus den Radtypen (ab 21.0.0)
/** Eigentümer im Rad-Formular: Id des Kostenträgers oder null („Fahrer selbst“ / nicht festgelegt). */
function formEig(){ const v = wert("rEig"); return v && v !== "fahrer" ? Number(v) : null; }
/** Rad-ID ohne Standort-Kürzel (für Anzeige und Eingabe). */
function ohneKuerzel(id){ const k = kuerzel() + "-"; return id && kuerzel() && String(id).indexOf(k) === 0 ? String(id).slice(k.length) : String(id || ""); }
/** Eingabe → volle Rad-ID. Nur Ziffern (mit Vorlage): fester Teil davor, mit Nullen aufgefüllt.
    Sonst wie eingetippt, das Kürzel kommt davor. */
function radIdAusEingabe(eingabe, typ, eig){
  const t = String(eingabe || "").trim().toUpperCase().replace(/\s+/g, "");
  if(!t) return "";
  if((radVorlage() || ktKuerzel(eig)) && /^[0-9]+$/.test(t)) return kuerzel() + "-" + radPraefix(typ, eig) + t.padStart(radStellen(), "0");
  return mitKuerzel(t);
}
const NUMMER_FORMAT = /^[A-Z0-9]+(-[A-Z0-9]+)*$/;
/** Eingabefeld für die Rad-Nummer mit Vorlage: fester Teil davor, nur die Zahl eintippen. */
function radNummerFeld(typ, wertZahl, eig){
  return '<div class="row" style="gap:6px;align-items:center;flex-wrap:nowrap"><span class="mono" id="nrPraefix" style="white-space:nowrap">' + esc(radPraefix(typ, eig)) + '</span>' +
         '<input type="text" id="nrEigenWert" data-c="nrEigen" inputmode="numeric" autocomplete="off" value="' + esc(wertZahl || "") + '" placeholder="' + "0".repeat(Math.max(radStellen() - 1, 0)) + '1" style="flex:1;min-width:0"></div>';
}
/** Nummernfeld für neue Artikel/Einzelstücke/Räder: automatisch (Standard) oder eigene Nummer.
    Räder mit Vorlage: „eigene Nummer“ ist vorgewählt (die Räder haben schon Nummern) —
    außer das Rad gehört einem Kostenträger mit Kürzel (eigene Reihe, automatisch). */
function nummernWahl(typ, gruppe, radTyp, eig){
  const kt = typ === "rad" && !!ktKuerzel(eig), vorlage = typ === "rad" && !!radVorlage() && !kt, modus = vorlage ? "eigen" : "auto";
  nrForm = { typ, modus };
  let h = '<div class="feld"><span class="lbl">' + (typ === "rad" ? "Rad-ID" : typ === "stueck" ? "Nummer" : "Code") + '</span>';
  h += '<div class="seg" style="margin-bottom:8px">' + segBtn("nrModus", "auto", "automatisch", modus) + segBtn("nrModus", "eigen", "eigene Nummer", modus) + '</div>';
  h += '<div id="nrAuto"' + (modus === "auto" ? '' : ' hidden') + '>';
  if(typ !== "rad"){
    h += '<span class="lbl">Kategorie</span><select id="nrKat" data-c="nrKat">' + kategorieOptionen(gruppe) + '</select>';
    h += '<input type="hidden" id="nrGruppe" value="' + gruppe + '">';
    h += '<div id="nrNeu" hidden style="margin-top:8px">' +
         (katDa() ? '<span class="lbl">Name der neuen Kategorie</span>' +
                    '<input type="text" id="nrKatName" maxlength="40" placeholder="z. B. Orga" data-c="nrKatName" style="margin-bottom:8px">' : '') +
         '<span class="lbl">Buchstabe im Code</span>' +
         '<input type="text" id="nrBuch" maxlength="3" autocapitalize="characters" placeholder="1–3 Buchstaben, z. B. O" data-c="nrBuch"></div>';
  }
  h += '<p class="sub" style="margin:6px 0 0" id="nrVorschau">' + (typ === "rad" ? "" : "Kategorie wählen …") + '</p></div>';
  h += '<div id="nrEigen"' + (modus === "eigen" ? '' : ' hidden') + '>';
  if(vorlage || kt) h += radNummerFeld(radTyp || "Bahn", "", eig) + '<p class="sub" style="margin:6px 0 0">Nur die Zahl eintragen, z. B. 42 → ' + esc("42".padStart(radStellen(), "0")) + '. Der Teil davor folgt aus ' + (kt ? 'Eigentümer und Typ' : 'dem Typ') + '.</p>';
  else h += '<input type="text" id="nrEigenWert" data-c="nrEigen" autocapitalize="characters" placeholder="' + (typ === "rad" ? "z. B. BR-01" : typ === "stueck" ? "z. B. L-201 oder eigene Nummer" : "z. B. B-120") + ' — ' + esc(kuerzel()) + '- wird ergänzt">';
  return h + '</div></div>';
}
/* ---------------------------------------------------------------
   Nummer nach Merkmal (ab 22.7.0): Eine Kategorie kann festlegen, dass
   Einzelstücke ihre Nummer nach einem Merkmal bekommen, z. B. Kettenblätter
   nach Zähnezahl: SN-KB-56-01, SN-KB-56-02 … und SN-KB-57-01 … Jeder Wert
   hat seine eigene Reihe; vergeben wird in der Datenbank (stueck_anlegen).
----------------------------------------------------------------*/
/** Merkmal, nach dem die Kategorie Nummern vergibt, oder null. */
function nrMerkmalVon(k){
  const kat = (DB.kategorien || []).find(x => x.buchstabe === k);
  return kat && kat.nummer_merkmal_id ? mkMerkmal(kat.nummer_merkmal_id) : null;
}
/** Gibt es die Einstellung schon (Migration 22.7.0)? */
function nrMerkmalDa(){ return mkDa() && (DB.kategorien || []).some(k => "nummer_merkmal_id" in k); }
/** Reihe aus einem Merkmalswert wie in der Datenbank (nummer_reihe): 56 → „56“, „53/14“ → „5314“; "" = passt nicht. */
function nrReihe(m, v){
  if(!m || v == null || v === "" || m.typ === "janein") return "";
  const roh = m.typ === "auswahl" ? ((mkWert(v) || {}).wert || "") : String(v);
  const t = roh.toUpperCase().replace(/Ä/g, "A").replace(/Ö/g, "O").replace(/Ü/g, "U").replace(/ß/g, "SS").replace(/[^A-Z0-9]/g, "");
  return t.length >= 1 && t.length <= 6 ? t : "";
}
/** Passende Reihe für ein Einzelstück, wenn seine Nummer nicht dazu passt; sonst "". */
function nrReiheFalsch(s){
  if(!s) return "";
  const k = stueckKategorie(s.nummer), m = nrMerkmalVon(k); if(!m) return "";
  const r = nrReihe(m, (s.merkmale || {})[m.id]); if(!r) return "";
  return new RegExp("^[A-Z]{2,3}-" + k + "-" + r + "-[0-9]+$").test(s.nummer) ? "" : r;
}
/** Abschnitt „Nummern“ in Mehr → Kategorien: Nummer nach Merkmal wählen (Werkstatt-Manager). */
function nrMerkmalAbschnitt(k){
  if(!nrMerkmalDa() || !(DB.kategorien || []).some(x => x.buchstabe === k)) return "";
  const akt = nrMerkmalVon(k), bsp = kuerzel() + "-" + k + "-";
  let h = '<h2 class="sec">Nummern der Ausrüstungsteile</h2><div class="card">';
  if(darf("manager")){
    const l = mkZiele({ buchstabe:k }).map(z => mkMerkmal(z.merkmal_id)).filter(m => m && m.typ !== "janein");
    if(akt && !l.some(m => m.id === akt.id)) l.push(akt);
    h += '<label class="lbl" for="katNrMk">Fortlaufend je Wert von</label><select id="katNrMk" data-c="katNrMk" data-x="' + esc(k) + '">' +
         '<option value="">— nein, eine Reihe für alle (' + esc(bsp) + '101 …) —</option>' +
         l.map(m => '<option value="' + m.id + '"' + (akt && akt.id === m.id ? " selected" : "") + '>' + esc(m.name) + '</option>').join("") + '</select>' +
         (l.length ? '' : '<p class="sub" style="margin:6px 0 0">Dafür zuerst unten ein Merkmal hinzufügen, z. B. „Zähnezahl“.</p>');
  } else h += '<p style="margin:0">' + (akt ? 'Fortlaufend je „' + esc(akt.name) + '“' : 'Eine Reihe für alle') + '</p>';
  h += '<p class="sub" style="margin:6px 0 0">' + (akt ? 'Neue Ausrüstungsteile heißen z. B. <span class="mono">' + esc(bsp) + '56-01</span>, <span class="mono">' + esc(bsp) + '56-02</span> … und <span class="mono">' + esc(bsp) + '57-01</span> … — der Wert von „' + esc(akt.name) + '“ steht in der Nummer, jeder Wert zählt für sich weiter. Vorhandene Nummern bleiben; am Ausrüstungsteil lassen sie sich mit „Nummer anpassen“ einreihen.'
                                                 : 'Mit einem Merkmal (z. B. Zähnezahl) bekommt jeder Wert eine eigene, fortlaufende Nummernreihe: ' + esc(bsp) + '56-01 … und ' + esc(bsp) + '57-01 …') + '</p></div>';
  return h;
}
/** Anzahl im Einzelstück-Formular (1, wenn es das Feld nicht gibt). Bei mehreren Stück gilt die Seriennummer nicht. */
function serienAnzahl(){
  const e = $("eAnzahl"); if(!e) return 1;
  const n = Math.floor(Number(e.value));
  const ser = $("eSer");
  if(ser){ ser.disabled = n > 1; ser.placeholder = n > 1 ? "später je Stück eintragen" : ""; if(n > 1) ser.value = ""; }
  return n >= 1 ? n : 1;
}
async function vorschauNummer(){
  const el = $("nrVorschau"); if(!el || !nrForm || nrForm.modus !== "auto") return;
  const lauf = ++nrLauf;
  let fn, args;
  if(nrForm.typ === "rad"){ fn = "naechste_rad_id"; args = { p_typ:wert("rTyp") || "Bahn" }; if(formEig()) args.p_eigentuemer = formEig(); }
  else {
    const b = nrBuchstabe();
    if(!b){ el.textContent = wert("nrKat") === "_neu" ? "Buchstabe eingeben …" : "Kategorie wählen …"; el.style.color = ""; return; }
    if(wert("nrKat") === "_neu"){
      if(!/^[A-Z]{1,3}$/.test(b)){ el.style.color = "var(--sprint)"; el.textContent = "Nur 1–3 Buchstaben A–Z."; return; }
      if(katBelegt(b)){ el.style.color = "var(--sprint)"; el.textContent = b + " ist schon vergeben (" + kategorieName(b) + ") — bitte oben aus der Liste wählen."; return; }
    }
    fn = "naechster_code"; args = { p_buchstabe:b, p_gruppe:Number(wert("nrGruppe")) };
    // Einzelstück in einer Kategorie mit Nummer nach Merkmal (ab 22.7.0): Reihe aus dem Merkmal
    const nm = nrForm.typ === "stueck" && wert("nrKat") !== "_neu" ? nrMerkmalVon(b) : null;
    if(nm){
      const ein = mkFormEingaben();
      if(!nrReihe(nm, ein[nm.id])){ el.style.color = ""; el.textContent = "Nummer nach „" + nm.name + "“ — bitte unten angeben …"; return; }
      fn = "naechste_stueck_nummer"; args = { p_buchstabe:b, p_gruppe:Number(wert("nrGruppe")), p_merkmale:ein };
    }
  }
  el.textContent = "…";
  try{
    const nr = await rpc(fn, args);
    if(lauf !== nrLauf) return;
    const n = serienAnzahl(), m = /^(.*-)(\d+)$/.exec(nr);
    const text = n > 1 && m ? esc(nr) + '</strong> bis <strong class="mono">' + esc(m[1] + String(Number(m[2]) + n - 1).padStart(m[2].length, "0")) : esc(nr);
    el.style.color = ""; el.innerHTML = 'wird voraussichtlich <strong class="mono">' + text + '</strong> — endgültig beim Speichern';
  }catch(e){
    if(lauf !== nrLauf) return;
    el.style.color = "var(--sprint)"; el.textContent = e instanceof NetzFehler ? "Vorschau braucht Netz" : e.message;
  }
}
/** Neue Kategorie im Formular prüfen. Gibt null zurück (Fehler gemeldet) oder
    { b, anlegen } — anlegen() legt die Kategorie mit Namen an (nur bei „neue Kategorie“). */
function nrKategoriePruefen(){
  const b = nrBuchstabe(), neuK = wert("nrKat") === "_neu";
  if(!/^[A-Z]{1,3}$/.test(b)){ toast(b ? "Buchstabe: 1–3 Buchstaben A–Z." : "Bitte eine Kategorie wählen.", true); return null; }
  if(!neuK || !katDa()) return { b, anlegen:async () => {} };
  const name = wert("nrKatName").trim();
  if(!name){ toast("Name der neuen Kategorie fehlt.", true); return null; }
  if(katBelegt(b)){ toast(b + " ist schon vergeben (" + kategorieName(b) + ").", true); return null; }
  const namen = katNamen();
  const gleich = Object.keys(namen).find(k => namen[k].toLowerCase() === name.toLowerCase());
  if(gleich){ toast("„" + name + "“ gibt es schon (Buchstabe " + gleich + ").", true); return null; }
  return { b, anlegen:() => neuIn("kategorie", { buchstabe:b, name }) };
}
/** Gibt es die Nummer schon — als Artikel ODER als Einzelstück? (Ein Scan muss eindeutig sein.) */
function nummerVergeben(nr){ return !!artikel(nr) || (DB.stueck||[]).some(x => x.nummer === nr); }

/** Marken: Vorschläge aus dem Bestand; gleiche Marke in anderer Schreibweise wird vereinheitlicht. */
function markenListe(){
  const m = {};
  // Marke-Tags zuerst: deren Schreibweise gilt (Umbenennen in Mehr → Tags → Marke)
  globListe("Marke").map(t => ({ marke:t.name })).concat(DB.raeder||[], DB.stueck||[], DB.artikel||[])
    .forEach(x => { const v = (x.marke || "").trim(); if(v && !m[v.toLowerCase()]) m[v.toLowerCase()] = v; });
  return Object.values(m).sort((a,b) => a.localeCompare(b, "de"));
}
/** Typen für Einzelstücke (ab 21.1.0): Tags der Kategorie und schon vergebene Typen —
    damit gleiche Teile gleich heißen (Typ = was es ist, Modell ins Detail, Marke ins Feld Marke). */
function typenListe(kat){
  const m = {};
  (kat ? tagListe(kat) : (DB.tags || []).filter(t => t.buchstabe)).map(t => t.name)
    .concat((DB.stueck || []).filter(s => !kat || stueckKategorie(s.nummer) === kat).map(s => s.typ))
    .forEach(x => { const v = (x || "").trim(); if(v && !m[v.toLowerCase()]) m[v.toLowerCase()] = v; });
  return Object.values(m).sort((a, b) => a.localeCompare(b, "de"));
}
function typenDL(kat){ return '<datalist id="typenDL">' + typenListe(kat).map(x => '<option value="' + esc(x) + '"></option>').join("") + '</datalist>'; }
function markenDL(){ return '<datalist id="markenDL">' + markenListe().map(x => '<option value="' + esc(x) + '"></option>').join("") + '</datalist>'; }
function marke(v){
  v = (v || "").trim(); if(!v) return null;
  return markenListe().find(x => x.toLowerCase() === v.toLowerCase()) || v;
}

/** Einheiten zur Auswahl: Stück, Paar, ml – plus Einheiten, die bei Artikeln schon vorkommen (gehen beim Bearbeiten nicht verloren). */
const EINHEITEN = ["Stück","Paar","ml"];
function einheitenListe(aktuell){
  const l = EINHEITEN.slice();
  (DB.artikel||[]).map(x => x.einheit).concat([aktuell]).forEach(e => { if(e && !l.includes(e)) l.push(e); });
  return l;
}
/* Artikelformular (ab 17.1.0) in zwei Varianten: „Werkstatt“ (Teile, Vorräte,
   Leistungen) und „Bekleidung“ (Artikel mit Größen). Gezeigt wird nur, was zur
   Variante und zur Art passt; ausgeblendete Felder behalten ihren Wert.
   Steuerung über data-zeig="W K L P A" (eines davon muss zutreffen):
   W = Werkstatt, K = Bekleidung, L = mit Bestand (Bekleidung oder kein Pauschale),
   P = Pauschale (Werkstatt), A = Arbeitszeit (Werkstatt, Stück oder Pauschale),
   G = Größen beim Werkstattmaterial (Kategorie W, kein Pauschale; ab 21.4.0). */
let artZweck = "werkstatt";
function artikelSichtbar(){
  const k = artZweck === "kleidung", art = wert("aArt") || "Stück";
  const an = { W:!k, K:k, L:k || art !== "Pauschale", P:!k && art === "Pauschale", A:!k && art !== "Vorrat", G:!k && art !== "Pauschale" && grWmatForm() };
  document.querySelectorAll("#modal [data-zeig]").forEach(e => { e.hidden = !e.dataset.zeig.split(" ").some(t => an[t]); });
  const m = $("aMinLbl"); if(m) m.textContent = k ? "Mindestbestand je Größe" : "Mindestbestand";
  const g = $("aGroessen"); if(g) g.placeholder = k ? "z. B. XS, S, M, L, XL" : "z. B. 1 L, 3 L, 5 L — leer = ohne Größen";
  grMinFelder();
}
/** Steht das Formular auf Werkstattmaterial (Kategorie W) und ist Migration 21.4.0 gelaufen? */
function grWmatForm(){
  const box = $("ukBox"), kat = box && box.dataset.kat ? box.dataset.kat : formKat();
  return kat === W_MAT && grDa();
}
/** Größen-Feld beim Werkstattmaterial sichtbar? (sonst gelten die Größen dort nicht) */
function grFeldAn(){ const b = $("aGrMinBox"); return !!b && !b.hidden && grWmatForm(); }
/** Werkstattmaterial mit Größen (ab 21.4.0): je Größe Mindestbestand (und beim neuen Artikel
    „Bestand jetzt“). Mit Größen treten die allgemeinen Felder Mindestbestand und Bestand zurück.
    Eingaben bleiben beim Ändern der Größenliste erhalten. */
function grMinFelder(){
  const box = $("aGrMin"), wrap = $("aGrMinBox"); if(!box || !wrap) return;
  const alt = JSON.parse(box.dataset.alt || "{}"), altJ = {};
  box.querySelectorAll("[data-agm]").forEach(e => { alt[e.dataset.agm] = e.value; });
  box.querySelectorAll("[data-agj]").forEach(e => { altJ[e.dataset.agj] = e.value; });
  box.dataset.alt = JSON.stringify(alt);
  const gr = grWmatForm() && artZweck !== "kleidung" ? groessenLesenStill(wert("aGroessen")) : [], neu = box.dataset.neu === "1";
  const an = !wrap.hidden && gr.length > 0;
  box.innerHTML = gr.length
    ? '<div class="grtab" style="grid-template-columns:auto 1fr' + (neu ? ' 1fr' : '') + '"><span class="lbl">Größe</span><span class="lbl">Mindestbestand</span>' + (neu ? '<span class="lbl">Bestand jetzt</span>' : '') +
      gr.map(x => '<strong>' + esc(x) + '</strong><input type="number" min="0" step="any" inputmode="decimal" data-agm="' + esc(x) + '" value="' + esc(alt[x] == null ? "" : alt[x]) + '" placeholder="–" aria-label="Mindestbestand ' + esc(x) + '">' +
                  (neu ? '<input type="number" min="0" step="any" inputmode="decimal" data-agj="' + esc(x) + '" value="' + esc(altJ[x] || "") + '" placeholder="0" aria-label="Bestand jetzt ' + esc(x) + '">' : '')).join("") + '</div>'
    : "";
  box.parentElement.querySelector(".lbl").hidden = !gr.length;
  // Mit Größen: allgemeiner Mindestbestand und „Bestand jetzt“ zurücktreten lassen
  const min = $("aMin"), bst = $("aBestandBox");
  if(min) min.closest(".feld").style.display = an ? "none" : "";
  if(bst) bst.style.display = an ? "none" : "";
}
/** Anfangsbestand je Größe (nur neue Bekleidung): ein Feld je Größe aus dem Größen-Feld, Eingaben bleiben erhalten. */
function grBestandFelder(){
  const box = $("aGrBestand"); if(!box) return;
  const alt = {};
  box.querySelectorAll("[data-agr]").forEach(e => { alt[e.dataset.agr] = e.value; });
  const gr = groessenLesenStill(wert("aGroessen"));
  box.innerHTML = gr.length
    ? gr.map(x => '<div class="feld"><span class="lbl">' + esc(x) + '</span><input type="number" min="0" step="any" inputmode="decimal" placeholder="0" data-agr="' + esc(x) + '" value="' + esc(alt[x] || "") + '"></div>').join("")
    : '<p class="sub" style="margin:0">Erst Größen eintragen.</p>';
}
function groessenLesenStill(t){
  const l = [];
  String(t || "").split(/[,;]/).map(x => x.trim()).filter(x => x && x.length <= 20).forEach(x => { if(l.indexOf(x) < 0) l.push(x); });
  return l.slice(0, 40);
}
function artikelForm(code, zweck){
  const a = code ? artikel(code) : { code:"", name:"", einheit:"Stück", preis:0, mindestbestand:0, lieferzeit_tage:LIEFERZEIT_STANDARD, art:"Stück", aktiv:true };
  const verbrauch = [["","—"]].concat((DB.artikel||[]).filter(x => x.art === "Vorrat").map(x => [x.code, x.name]));
  if(code) nrForm = null;
  const ko = kleiderOrte();
  artZweck = code ? (istKleidung(code) ? "kleidung" : "werkstatt") : (zweck === "kleidung" && ko.length ? "kleidung" : "werkstatt");
  const wahl = ko.length || artZweck === "kleidung";
  const preisGesperrt = code && !darf("manager");
  const bestellOffen = !!(a.lieferant || a.bestellnummer || a.shop_link || a.packungsinhalt || (num(a.lieferzeit_tage) && num(a.lieferzeit_tage) !== LIEFERZEIT_STANDARD));
  const artFeld = '<div class="feld" data-zeig="W"><span class="lbl">Art</span><select id="aArt" data-c="artGruppe">' +
    ["Stück","Vorrat","Pauschale"].map(x => '<option' + (a.art === x ? " selected" : "") + '>' + x + '</option>').join("") + '</select></div>';
  modal('<h3>' + (code ? "Artikel bearbeiten · " + esc(code) : "Neuer Artikel") + '</h3>' +
    (wahl ? '<div class="feld"><div class="seg">' + segBtn("aZweck", "werkstatt", "Werkstatt", artZweck) + segBtn("aZweck", "kleidung", "Bekleidung", artZweck) + '</div></div>' : '') +
    artFeld + (code ? '' : nummernWahl("artikel", 1)) +
    ukBox(code ? stueckKategorie(code) : "", code ? alleTagsVon("artikel", code) : []) +
    mkBox("artikel", code ? zielVon("artikel", a) : null, a.merkmale, code ? stueckKategorie(code) : "") +
    feld("Bezeichnung", "aName", a.name) +
    // Marke (ab 20.8.0): setzt in der Datenbank den Marke-Tag gleichen Namens
    (globDa() ? feld("Marke", "aMarke", a.marke, "text", ' list="markenDL" placeholder="z. B. Shimano" autocomplete="off"') + markenDL() : '') +
    // Größen: Bekleidung, ab 21.4.0 auch Werkstattmaterial (G)
    '<div class="feld" data-zeig="K G"><span class="lbl">Größen (durch Komma getrennt)</span><input type="text" id="aGroessen" data-c="aGroessen" value="' + esc((a.groessen || []).join(", ")) + '" placeholder="z. B. XS, S, M, L, XL">' +
      '<div class="row wrapr" data-zeig="K" style="gap:6px;margin-top:6px">' + GROESSEN_VORLAGEN.map((v, i) => '<button class="btn small" data-a="grVorlage" data-x="' + i + '">' + esc(v[0]) + '</button>').join("") + '</div></div>' +
    '<div class="feld" id="aGrMinBox" data-zeig="G"><span class="lbl">Je Größe</span><div id="aGrMin" data-neu="' + (code ? 0 : 1) + '" data-alt="' + esc(JSON.stringify(a.mindest_groesse || {})) + '"></div>' +
      '<p class="sub" style="margin:4px 0 0">Mindestbestand leer = ' + (num(a.mindestbestand) ? zahl(a.mindestbestand) + ' (allgemeiner Wert)' : 'keine Warnung') + '. Die Bestellliste meldet, welche Größe nachgekauft werden muss.</p></div>' +
    // kleine Felder: im Raster rücken ausgeblendete Felder einfach heraus
    '<div class="grid2">' +
      auswahl("Einheit", "aEinheit", einheitenListe(a.einheit), a.einheit || "Stück") +
      feld("Preis (€)" + (preisGesperrt ? " · ändert der Manager" : ""), "aPreis", a.preis, "number", ' step="0.01" min="0"' + (preisGesperrt ? " disabled" : "")) +
      '<div class="feld" data-zeig="L"><span class="lbl" id="aMinLbl">Mindestbestand</span><input type="number" id="aMin" value="' + esc(a.mindestbestand == null ? "" : a.mindestbestand) + '" step="any" min="0"></div>' +
      '<div class="feld" data-zeig="A"><span class="lbl">Arbeitszeit (min)</span><input type="number" id="aDauer" value="' + esc(a.dauer_min == null ? "" : a.dauer_min) + '" step="1" min="0" inputmode="numeric" placeholder="z. B. 15"></div>' +
    '</div>' +
    // Anfangsbestand (nur neu)
    (code ? '' :
      '<div class="grid2" id="aBestandBox" data-zeig="W"><div data-zeig="L">' + feld("Bestand jetzt", "aBestand", "", "number", ' step="any" min="0" inputmode="decimal" placeholder="0"') + '</div>' +
        '<div class="feld" data-zeig="L"><span class="lbl">liegt in</span><select id="aBestandOrt">' + ortOptionen(standardOrt(), true) + '</select></div></div>' +
      (ko.length ? '<div class="feld" data-zeig="K"><span class="lbl">Bestand jetzt je Größe' + (ko.length > 1 ? '' : ' · ' + esc(ko[0])) + '</span>' +
        (ko.length > 1 ? '<select id="aKleidOrt" style="margin-bottom:8px">' + ko.map(o => '<option' + (o === view.kOrt ? " selected" : "") + '>' + esc(o) + '</option>').join("") + '</select>' : '<input type="hidden" id="aKleidOrt" value="' + esc(ko[0]) + '">') +
        '<div class="grgrid" id="aGrBestand"></div></div>' : '')) +
    // Pauschale: Verbrauch
    '<div class="grid2" data-zeig="P">' + auswahl("Verbraucht dabei", "aVerb", verbrauch, a.verbraucht_code) + feld("Menge je Leistung", "aVerbM", a.verbrauch_menge, "number", ' step="any" min="0"') + '</div>' +
    // Bestellangaben aufklappbar
    '<details class="mehrfelder" data-zeig="L"' + (bestellOffen ? " open" : "") + '><summary>Bestellangaben' + (a.lieferant ? ' · ' + esc(a.lieferant) : '') + '</summary>' +
      '<div class="grid2">' + feld("Lieferant", "aLief", a.lieferant) + feld("Bestellnummer", "aBest", a.bestellnummer) + '</div>' +
      '<div class="grid2">' + feld("Lieferzeit (Werktage Mo–Fr)", "aLz", a.lieferzeit_tage, "number", ' step="1" min="0"') +
        feld("Inhalt je Packung (in Einheit)", "aPack", a.packungsinhalt, "number", ' step="any" min="0" inputmode="decimal" placeholder="leer = 1"') + '</div>' +
      feld("Shop-Link", "aLink", a.shop_link) +
      '<p class="sub">Inhalt je Packung: z. B. 500, wenn der Shop das Bremsöl als 500-ml-Kanister verkauft und die Einheit ml ist. Der Warenkorb bestellt dann ganze Packungen.</p></details>' +
    (code ? auswahl("Status", "aAktiv", [["true","aktiv"],["false","inaktiv"]], String(a.aktiv)) : '<input type="hidden" id="aAktiv" value="true">') +
    '<p class="sub" data-zeig="K">Bestand wird je Größe geführt; ausgegeben wird als Leihgabe an Sportler (nie berechnet).</p>' +
    (code ? '' : '<p class="sub" data-zeig="W">Die Ziffer richtet sich nach der Art: Stück 1xx, Vorrat 5xx, Pauschale 9xx.</p>') +
    (code ? erweitertBox([
      darf("arbeiten") && ["nrAendern", "artikel|" + code, "Code ändern"],
      darf("manager") && ["artikelLoeschen", code, "Löschen"]]) : '') +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="artikelSpeichern" data-x="' + esc(code || "") + '">Speichern</button></div>');
  artikelSichtbar();
  grBestandFelder();
}
/** Aufklappbarer Bereich „Erweitert“ unten im Formular (ab 22.27.3). Zeilen: [Aktion, data-x, Text]; Leeres fällt weg. */
function erweitertBox(zeilen){
  const z = zeilen.filter(Boolean);
  if(!z.length) return '';
  return '<details class="mehrfelder"><summary>Erweitert</summary><div class="aktliste">' +
    z.map(([a, x, text]) => '<button data-a="' + a + '" data-x="' + esc(x) + '"' + (/Loeschen$/.test(a) ? ' class="weg"' : '') + '>' + esc(text) + '</button>').join("") + '</div></details>';
}
function radForm(id){
  const r = id ? rad(id) : { id:"", bezeichnung:"", typ:radTypNamen()[0] || "Bahn", marke:"", rahmennummer:"", groesse:"", eigentuemer_id:null, aktiv:true, notiz:"", ort:HAUPT, merkmale:{} };
  if(id) nrForm = null;
  const typFeld = '<div class="feld"><span class="lbl">Typ</span><select id="rTyp" data-c="nrVorschau">' +
    radTypNamen(r.typ).map(x => '<option' + (r.typ === x ? " selected" : "") + '>' + esc(x) + '</option>').join("") + '</select></div>';
  modal('<h3>' + (id ? "Rad bearbeiten · " + esc(id) : "Neues Rad") + '</h3>' +
    typFeld + eigFeld(r) + (id ? "" : '<div id="nrWahlBox">' + nummernWahl("rad", 0, r.typ, r.eigentuemer_id) + '</div>') +
    '<div class="grid2">' + feld("Bezeichnung", "rBez", r.bezeichnung, "text", ' placeholder="z. B. Bahnrad 01"') + feld("Marke", "rMarke", r.marke, "text", ' list="markenDL" placeholder="z. B. Look"') + '</div>' + markenDL() +
    // Größe steht ab 21.0.0 in den Merkmalen (Rahmengröße, Laufraddimension); das alte Feld nur, solange noch etwas drinsteht
    (mkDa() && !r.groesse ? feld("Rahmennummer", "rRahmen", r.rahmennummer)
                          : '<div class="grid2">' + feld("Rahmennummer", "rRahmen", r.rahmennummer) + feld(mkDa() ? "Größe (alt — bitte als Merkmal)" : "Größe", "rGr", r.groesse) + '</div>') +
    mkBox("rad", zielRad(r.typ), r.merkmale) +
    (mkDa() && (!id || "ort" in r) ? '<div class="feld"><span class="lbl">Lagerort</span><select id="rOrt">' + radOrtOptionen(r.ort) + '</select></div>' : '') +
    // Zuständig am Rad, abweichend vom Sportler (ab 22.0.0)
    (id && "zustaendig_konto_id" in r ? '<div class="feld"><span class="lbl">Zuständiger Mechaniker (nur wenn anders als beim Sportler)</span>' + zustaendigWahl("", "rZust", r.zustaendig_konto_id, "wie beim Sportler") + '</div>' : '') +
    feld("Notiz", "rNotiz", r.notiz) + auswahl("Status", "rAktiv", [["true","aktiv"],["false","inaktiv"]], String(r.aktiv)) +
    (id ? erweitertBox([darf("arbeiten") && ["nrAendern", "rad|" + id, "Nummer ändern"]]) : '') +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="radSpeichern" data-x="' + esc(id || "") + '">Speichern</button></div>');
}
/** Eigentümer des Rads (ab 21.3.0): „Fahrer selbst“ oder ein Kostenträger.
    Steht dort noch eine einzelne Person (alter Stand), bleibt sie wählbar. */
function eigFeld(r){
  const w = r.eigentuemer_fahrer ? "fahrer" : r.eigentuemer_id ? String(r.eigentuemer_id) : "";
  const o = (v, t) => '<option value="' + esc(v) + '"' + (w === String(v) ? " selected" : "") + '>' + esc(t) + '</option>';
  let h = '<div class="feld"><span class="lbl">Eigentümer (zahlt Material am Rad)</span><select id="rEig" data-c="nrEig">' +
          o("", "— nicht festgelegt —") + o("fahrer", "Fahrer selbst (zahlt, wer es fährt)");
  const kt = ktListe().filter(s => s.aktiv || s.id === r.eigentuemer_id);
  if(kt.length) h += '<optgroup label="Kostenträger">' + kt.map(s => o(s.id, s.name + (s.kuerzel ? " · " + s.kuerzel + "-Nummern" : "") + (s.aktiv ? "" : " (ausgeblendet)"))).join("") + '</optgroup>';
  const alt = r.eigentuemer_id && !istKT((DB.sportler||[]).find(s => s.id === r.eigentuemer_id));
  if(alt) h += '<optgroup label="bisher eingetragen">' + o(r.eigentuemer_id, sportlerName(r.eigentuemer_id) + " (Sportler)") + '</optgroup>';
  return h + '</select></div>';
}
/** Feld „Zugeordnet an“ (ab 21.11.0; vorher „fest zugeordnet an“ und „am Rad“ getrennt). */
function zuordnungFeld(s, neu){
  return '<div class="feld"><span class="lbl">Zugeordnet an</span><select id="eZu">' + zuordnungOptionen(s, !neu) + '</select>' +
         '<p class="sub" style="margin:6px 0 0">' + (neu ? 'An ein Rad hängst du das Teil nach dem Anlegen. ' : 'Rad = gehört dem jeweiligen Fahrer. ') +
         'Der Name steht auf Etikett und Laufradtaschen-Tag; der Sportler sieht das Stück in seiner App.</p></div>';
}
function stueckForm(nr){
  const s = nr ? (DB.stueck||[]).find(x => x.nummer === nr) : { nummer:"", typ:"", marke:"", detail:"", seriennummer:"", kaufdatum:"", wert:"", notiz:"" };
  if(nr) nrForm = null;
  modal('<h3>' + (nr ? "Ausrüstungsteil bearbeiten · " + esc(nr) : "Neues Ausrüstungsteil") + '</h3>' +
    (nr ? "" : nummernWahl("stueck", 2)) +
    ukBox(nr ? stueckKategorie(nr) : "", nr ? alleTagsVon("stueck", nr) : []) +
    mkBox("stueck", nr ? zielVon("stueck", s) : null, s.merkmale, nr ? stueckKategorie(nr) : "") +
    (nr && nrReiheFalsch(s) && darf("arbeiten") ? '<p class="sub" style="margin:-4px 0 10px">Die Nummer passt nicht zu „' + esc(nrMerkmalVon(stueckKategorie(nr)).name) + '“ (' + esc(nrReiheFalsch(s)) + '). ' +
      '<button class="btn small" data-a="stueckNrNachziehen" data-x="' + esc(nr) + '">Nummer anpassen</button></p>' : '') +
    '<div class="grid2">' + feld("Typ", "eTyp", s.typ, "text", ' list="typenDL" autocomplete="off" placeholder="z. B. Laufrad, TT-Lenker"') + feld("Marke", "eMarke", s.marke, "text", ' list="markenDL" placeholder="z. B. Mavic"') + '</div>' + markenDL() +
    typenDL(nr ? stueckKategorie(nr) : "") + feld("Detail", "eDet", s.detail, "text", ' placeholder="Modell, z. B. FFWD Scheibe Holz"') +
    (nr ? '' : '<div class="feld"><span class="lbl">Anzahl gleicher Teile</span><input type="number" id="eAnzahl" value="1" min="1" max="50" step="1" inputmode="numeric" data-c="nrVorschau" style="max-width:120px">' +
              '<p class="sub" style="margin:6px 0 0">Mehr als 1, z. B. 4 Laufräder vorne: legt alle mit fortlaufenden Nummern an.</p></div>') +
    '<div class="grid2">' + feld("Seriennummer", "eSer", s.seriennummer) + kaufFeld("eKauf", s.kaufdatum) + '</div>' +
    zuordnungFeld(s, !nr) +
    feld("Notiz", "eNotiz", s.notiz) +
    (nr ? erweitertBox([
      ["stueckEtikett", nr, "Etikett drucken"],
      nfcDa() && s.uid && darf("arbeiten") && ["nfcTeil", nr, "NFC-Chip beschreiben"],   // ab 22.23.0, js/nfc.js
      darf("arbeiten") && ["nrAendern", "stueck|" + nr, "Nummer ändern"],
      darf("manager") && ["stueckLoeschen", nr, "Löschen"]]) : '') +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="stueckSpeichern" data-x="' + esc(nr || "") + '">Speichern</button></div>');
}
/* ---------------------------------------------------------------
   Nummer ändern (ab 19.0.0): Artikel, Einzelstück oder Rad bekommt eine
   neue Nummer, alles Verknüpfte zieht in der Datenbank mit
   (nummer_aendern). Trainer/Mechaniker dürfen das, solange noch nichts
   gebucht bzw. kein Ticket abgeschlossen ist — sonst der Werkstatt-Manager.
----------------------------------------------------------------*/
const NR_ART_TEXT = { artikel:"Artikel", stueck:"Ausrüstungsteil", rad:"Rad" };
function nummerAendernForm(art, alt){
  const r = art === "rad" ? rad(alt) : null;
  if(art === "rad" && !r) return;
  const kurz = ohneKuerzel(alt), p = r ? radPraefix(r.typ, r.eigentuemer_id) : "";
  const mitVorlage = !!(r && (radVorlage() || ktKuerzel(r.eigentuemer_id)));
  let feldH;
  if(mitVorlage){
    const zahl = kurz.indexOf(p) === 0 && /^[0-9]+$/.test(kurz.slice(p.length)) ? kurz.slice(p.length) : "";
    feldH = radNummerFeld(r.typ, zahl, r.eigentuemer_id) + '<p class="sub" style="margin:6px 0 0">Nur die Zahl. Der Teil davor folgt aus ' + (ktKuerzel(r.eigentuemer_id) ? 'Eigentümer (' + esc(sportlerName(r.eigentuemer_id)) + ')' : 'Vorlage') + ' und Typ (' + esc(r.typ) + ') — stimmt das nicht, erst im Rad ändern und speichern.</p>';
  } else {
    feldH = '<input type="text" id="nrEigenWert" autocapitalize="characters" autocomplete="off" value="' + esc(kurz) + '">' +
            '<p class="sub" style="margin:6px 0 0">' + esc(kuerzel()) + '- wird ergänzt.' + (art === "artikel" ? ' Format wie B-120.' : '') + '</p>';
  }
  modal('<h3>' + (art === "artikel" ? "Code" : "Nummer") + ' ändern · ' + esc(alt) + '</h3>' +
    '<p class="sub" style="margin-top:0">' + NR_ART_TEXT[art] + ': Buchungen, Tickets, Tags und Zuordnungen ziehen mit. ' + (art === "artikel" ? 'Das alte Etikett passt danach nicht mehr — neues drucken.' : 'Ältere Etiketten finden es weiter; neue tragen die neue Nummer.') + '</p>' +
    '<div class="feld"><span class="lbl">Neue ' + (art === "artikel" ? "Code" : "Nummer") + '</span>' + feldH + '</div>' +
    (darf("manager") ? '' : '<p class="sub">Ist schon etwas gebucht oder ein Ticket abgeschlossen, ändert das nur der Werkstatt-Manager.</p>') +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
    '<button class="btn primary" data-a="nrAendernOk" data-x="' + esc(art + "|" + alt) + '">Ändern</button></div>');
  const e = $("nrEigenWert"); if(e){ e.focus(); try{ e.select(); }catch(x){} }
}
/** Neue Nummer aus dem Formular „Nummer ändern“ (voll, mit Kürzel). */
function nummerAusFormular(art, alt){
  const eing = wert("nrEigenWert");
  if(art === "rad"){ const r = rad(alt); return radIdAusEingabe(eing, r ? r.typ : "Sonstiges", r ? r.eigentuemer_id : null); }
  return mitKuerzel(eing);
}

/* ---------- Mehr → Inventur nebenbei (Werkstatt-Manager, ab 22.14.0) ---------- */
function invNebenbeiVerw(){
  const t = invNebenbeiTage(), wahl = [0, 30, 60, 90, 120, 180, 365];
  if(wahl.indexOf(t) < 0) wahl.push(t);
  let h = '<div class="card"><p class="sub" style="margin-top:0">Wer einen Artikel scannt, der in einem Raum dieses Standorts länger nicht gezählt wurde, ' +
          'bekommt auf der Artikel-Seite eine kurze Frage: „Stimmt“, „Andere Menge“ oder „Später“. So bleibt der Bestand aktuell, ohne große Inventur. ' +
          'Koffer, Leistungen und Bekleidung sind ausgenommen.</p>';
  h += '<div class="feld"><span class="lbl">Nachfragen, wenn nicht gezählt seit</span><select id="invTage">' +
       wahl.sort((a, b) => a - b).map(n => '<option value="' + n + '"' + (n === t ? " selected" : "") + '>' + (n ? n + " Tagen" : "aus (nie nachfragen)") + '</option>').join("") + '</select></div>';
  h += '<button class="btn primary" data-a="invIntervallSpeichern">Speichern</button>';
  h += '<p class="sub" style="margin:12px 0 0">Gilt für alle an diesem Standort. „Später“ gilt 7 Tage auf dem jeweiligen Gerät.</p></div>';
  return h;
}

/* ---------- Mehr → Rad-Nummern (Werkstatt-Manager) ---------- */
function radNummernVerw(){
  const S = STANDORT || {};
  let h = '<div class="card"><p class="sub" style="margin-top:0">Haben eure Räder schon feste Nummern, z. B. HSG-TR-BR-0042, hier den gleichbleibenden Teil eintragen (HSG-TR). ' +
          'Beim Anlegen wird dann nur noch die Zahl eingetippt; Bahn/Straße usw. kommt aus dem Typ. Das Standort-Kürzel ' + esc(kuerzel()) + '- steht intern immer davor, damit kein Etikett mit einem anderen Standort verwechselt wird.</p>';
  h += '<div class="grid2">' + feld("Fester Teil (leer = Standard)", "rnVorlage", S.rad_vorlage || "", "text", ' autocapitalize="characters" maxlength="20" placeholder="z. B. HSG-TR" data-c="radNrVorschau"') +
       '<div class="feld"><span class="lbl">Stellen der Zahl</span><select id="rnStellen" data-c="radNrVorschau">' +
       [2,3,4,5,6].map(n => '<option' + (n === radStellen() ? " selected" : "") + '>' + n + '</option>').join("") + '</select></div></div>';
  h += '<p class="sub" id="rnVorschau" style="margin:0 0 12px">' + radNrVorschauText(S.rad_vorlage || "", radStellen()) + '</p>';
  h += '<button class="btn primary" data-a="radNrSpeichern">Speichern</button>';
  h += '<p class="sub" style="margin:12px 0 0">Vorhandene Räder behalten ihre Nummer. Falsch vergebene Nummern: Rad öffnen → Bearbeiten → Erweitert → „Nummer ändern“.</p></div>';
  return h;
}
/** Vorschau für Vorlage v und Stellen n (beim Zeichnen aus der Datenbank, beim Tippen aus den Feldern). */
function radNrVorschauText(v, n){
  v = String(v || "").toUpperCase().replace(/\s+/g, "");
  if(v && !/^[A-Z0-9]+(-[A-Z0-9]+){0,3}$/.test(v)) return '<span style="color:var(--sprint)">Nur Buchstaben und Ziffern, Teile mit Bindestrich, z. B. HSG-TR.</span>';
  const t = (v ? v + "-" : "");
  return 'Bahnrad: <strong class="mono">' + esc(t + "BR-" + "42".padStart(n, "0")) + '</strong> · Straßenrad: <strong class="mono">' + esc(t + "SR-" + "7".padStart(n, "0")) + '</strong>';
}
function radNrVorschau(){ const e = $("rnVorschau"); if(e) e.innerHTML = radNrVorschauText(wert("rnVorlage"), Number(wert("rnStellen")) || 2); }

const wert = id => { const e = $(id); return e ? e.value.trim() : ""; };
const zahlOderNull = id => { const v = wert(id); return v === "" ? null : Number(v.replace(",", ".")); };

/* ---------------------------------------------------------------
   Rechnung drucken — mit Briefkopf des Verbands, Zahlungshinweis,
   eindeutigem Verwendungszweck und GiroCode (EPC-QR für Banking-Apps).
   Bankverbindung hier eintragen; ohne IBAN wird ein Platzhalter gedruckt.
----------------------------------------------------------------*/

/** Eindeutiger Verwendungszweck: Rechnungsnummer + Werkstatt + Nachname (max. 140 Zeichen, SEPA). */
function verwendungszweck(r){
  const name = sportlerName(r.sportler_id).trim().split(/\s+/).pop() || "";
  return (r.nummer + " Werkstatt " + name).trim().slice(0, 140);
}
function faelligAm(r){ const d = new Date(String(r.datum).slice(0,10) + "T12:00:00"); d.setDate(d.getDate() + num((STANDORT || {}).zahlungsziel_tage == null ? 14 : STANDORT.zahlungsziel_tage)); return iso(d); }
/** GiroCode nach EPC069-12 (Version 002, UTF-8, Fehlerkorrektur M). */
function giroCode(r){
  const S = STANDORT || {};
  const iban = String(S.iban || "").replace(/\s+/g, "").toUpperCase();
  if(!iban) return "";
  const text = ["BCD", "002", "1", "SCT", String(S.bic || "").replace(/\s+/g, "").toUpperCase(), String(S.rg_empfaenger || "").slice(0, 70), iban,
                "EUR" + num(r.summe).toFixed(2), "", "", verwendungszweck(r)].join("\n");
  const hints = new Map(); hints.set(ZXing.EncodeHintType.MARGIN, 0); hints.set(ZXing.EncodeHintType.ERROR_CORRECTION, "M");
  const svg = new ZXing.BrowserQRCodeSvgWriter().write(text, 200, 200, hints);
  svg.setAttribute("viewBox", "0 0 200 200"); svg.setAttribute("width", "100%"); svg.setAttribute("height", "100%");
  return svg.outerHTML;
}
/** Bezeichnung auf der Rechnung: Leistungen (Pauschalen) mit Zusatz. Ihr Verbrauch (z. B. Bremsöl) steht nie darauf. */
function rechnungText(code){ const a = artikel(code); return a ? a.name + (a.art === "Pauschale" ? " (Leistung)" : "") : code; }
function rechnungZeitraum(pos){
  if(!pos.length) return "";
  const t = pos.map(p => iso(new Date(p.zeit))).sort(), a = t[0], b = t[t.length - 1];
  return a === b ? deLang(a) : de(a) + "–" + deLang(b);
}
async function rechnungDrucken(id){
  const r = (DB.rechnungen||[]).find(x => x.id === id); if(!r || r.status === "storniert") return;
  let pos;
  try{ pos = await rest("/buchung?rechnung_id=eq." + id + "&order=zeit"); }catch(e){ return toast(e.message, true); }
  let bilder = {};
  try{ bilder = await standortLogos(); }catch(e){}
  const S = STANDORT || {}, name = sportlerName(r.sportler_id), vz = verwendungszweck(r), qr = giroCode(r), betrag = eur(r.summe);
  const zeilen = t => String(t || "").split("\n").map(z => z.trim()).filter(Boolean);
  const kopf = zeilen(S.rg_kopf), spalten = String(S.rg_fuss || "").split(/\n\s*\n/).map(zeilen).filter(z => z.length);
  const fett = z => z.length ? '<b>' + esc(z[0]) + '</b>' + z.slice(1).map(x => '<br>' + esc(x)).join("") : "";
  let h = '<div class="rechnung">';
  if(bilder.logo) h += '<div class="logo"><img src="' + bilder.logo + '" alt=""></div>';
  h += '<div class="kopf"><div><div class="absender">' + esc(S.rg_absender || "") + '</div>' +
       '<div class="empf">' + esc(name) + '</div></div>' +
       '<div class="verein">' + fett(kopf) + '</div></div>';
  h += '<div class="daten"><div class="l">Rechnungsnummer</div><div class="l">Rechnungsdatum</div><div class="l">Leistungszeitraum</div><div class="l">Fahrer / Kostenträger</div>' +
       '<div class="w"><b>' + esc(r.nummer) + '</b></div><div class="w">' + deLang(r.datum) + '</div><div class="w">' + rechnungZeitraum(pos) + '</div><div class="w">' + esc(name) + '</div></div>';
  h += '<h1>Rechnung</h1><div>' + esc(S.rg_text || "Für Werkstattleistungen und Material berechnen wir Ihnen:") + '</div>';
  h += '<table><thead><tr><th style="width:17mm">Datum</th><th>Leistung / Material</th><th class="r" style="width:14mm">Menge</th><th class="r" style="width:22mm">Einzelpreis</th><th class="r" style="width:22mm">Betrag</th></tr></thead><tbody>';
  pos.forEach(p => {
    h += '<tr><td>' + de(iso(new Date(p.zeit))) + '</td><td>' + esc(rechnungText(p.code)) + '</td><td class="r">' + zahl(-p.menge) + '</td>' +
         '<td class="r">' + eur(p.einzelpreis) + '</td><td class="r">' + eur(-p.menge * p.einzelpreis) + '</td></tr>';
  });
  h += '</tbody></table><div class="summe"><div><span>Rechnungsbetrag</span><span>' + betrag + '</span></div></div>';
  h += '<div class="zahlung"><div style="flex:1"><div class="t">Bitte überweisen Sie ' + betrag + ' bis zum ' + deLang(faelligAm(r)) + '.</div><div class="g">' +
       '<div class="l">Empfänger</div><div>' + esc(S.rg_empfaenger || "[Empfänger fehlt]") + '</div>' +
       '<div class="l">IBAN</div><div>' + esc(S.iban || "[IBAN folgt]") + '</div>' +
       '<div class="l">BIC / Bank</div><div>' + esc([S.bic, S.bank].filter(Boolean).join(" · ") || "[BIC / Bank folgt]") + '</div>' +
       '<div class="l">Verwendungszweck</div><div class="vz">' + esc(vz) + '</div></div>' +
       '<div class="hinweis">Bitte den Verwendungszweck genau so angeben – nur so können wir Ihre Zahlung zuordnen.</div></div>' +
       (qr ? '<div class="giro"><div class="qr">' + qr + '</div>GiroCode – mit Banking-App scannen</div>' : '') + '</div>';
  h += '<div class="gruss">Mit sportlichen Grüßen<br><b>' + esc(S.rg_empfaenger || "") + '</b></div>';
  h += '<div class="fuss"><div class="sp4" style="grid-template-columns:repeat(' + Math.max(1, spalten.length) + ',1fr)">' + spalten.map(z => '<div>' + fett(z) + '</div>').join("") + '</div>' +
       (bilder.fuss_logo ? '<div class="bank"><img src="' + bilder.fuss_logo + '" alt=""></div>' : '') + '</div>';
  h += '</div>';
  if(!S.iban) toast("Hinweis: IBAN ist noch nicht eingetragen (Mehr → Briefkopf & Bank) — Platzhalter wird gedruckt");
  modalZu();
  let d = $("druck"); if(!d){ d = document.createElement("div"); d.id = "druck"; document.body.appendChild(d); }
  d.innerHTML = h;
  let st = $("druckSeite"); if(!st){ st = document.createElement("style"); st.id = "druckSeite"; document.head.appendChild(st); }
  st.textContent = "@page{size:A4;margin:0}";
  document.body.classList.add("drucken");
  const fertig = () => { document.body.classList.remove("drucken"); st.textContent = ""; window.removeEventListener("afterprint", fertig); };
  window.addEventListener("afterprint", fertig);
  setTimeout(() => { window.print(); setTimeout(fertig, 1500); }, 50);
}
async function rechnungZeigen(id){
  const r = (DB.rechnungen||[]).find(x => x.id === id);
  if(r.status === "storniert"){
    modal('<h3>' + esc(r.nummer) + ' <span class="chip grau">storniert</span></h3><p class="sub" style="margin-top:-6px">' + esc(sportlerName(r.sportler_id)) + ' · ' + eur(r.summe) + '</p>' +
          '<p>Storniert ' + (r.storniert_am ? zeitKurz(r.storniert_am) : '') + (r.storniert_von ? ' von ' + esc(r.storniert_von) : '') + '.<br>Grund: ' + esc(r.storno_grund || "—") + '</p>' +
          '<p class="sub">Die Posten sind wieder offen und kommen in die nächste Rechnung.</p><button class="btn voll" data-a="modalZu">Schließen</button>');
    return;
  }
  try{
    const pos = await rest("/buchung?rechnung_id=eq." + id + "&order=zeit");
    let h = '<h3>' + esc(r.nummer) + '</h3><p class="sub" style="margin-top:-6px">' + esc(sportlerName(r.sportler_id)) + ' · ' + rechnungZeitraum(pos) + '</p>';
    h += '<p style="margin:0 0 8px">Verwendungszweck: <strong>' + esc(verwendungszweck(r)) + '</strong><br><span class="sub">fällig ' + deLang(faelligAm(r)) + '</span></p>';
    h += '<div class="card tabwrap"><table><thead><tr><th>Datum</th><th>Artikel</th><th>Menge</th><th>Betrag</th></tr></thead><tbody>';
    pos.forEach(p => { h += '<tr><td>' + de(iso(new Date(p.zeit))) + '</td><td style="text-align:left">' + esc(rechnungText(p.code)) + '</td><td class="mono">' + zahl(-p.menge) + '</td><td class="mono">' + eur(-p.menge * p.einzelpreis) + '</td></tr>'; });
    h += '</tbody></table><div class="row trenn"><strong>Summe</strong><span class="sp"></span><strong>' + eur(r.summe) + '</strong></div></div>';
    h += '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Schließen</button>' +
         (r.status === "offen" ? '<button class="btn small" data-a="rStorno" data-x="' + r.id + '">Stornieren</button>' : '') +
         '<span class="sp"></span><button class="btn primary" data-a="rechnungDrucken" data-x="' + r.id + '">Drucken</button></div>';
    modal(h);
  }catch(e){ toast(e.message, true); }
}


/* ===============================================================
   Datenschutz (ab 21.14.0) — stille Seite unter Mehr › Ich und als Link
   unten auf jeder Seite (auch vor der Anmeldung). Kein Fenster, kein Hinweis.
   Die App ist ein privates Projekt; Verantwortlicher siehe DATENSCHUTZ_WER.
   Vor dem Gang auf main die Angaben in eckigen Klammern ausfüllen.
   ===============================================================*/
const DATENSCHUTZ_WER = { name:"[Vorname Name]", anschrift:"[Anschrift]", mail:"[E-Mail]" };
function datenschutzHtml(){
  const w = DATENSCHUTZ_WER;
  return '<div class="card text">' +
    '<h3>Wer ist verantwortlich?</h3><p>Diese App ist ein privates, nicht-kommerzielles Projekt von ' + esc(w.name) + ', ' + esc(w.anschrift) + ', ' + esc(w.mail) + '. Sie wird von keinem Verein oder Verband betrieben.</p>' +
    '<h3>Welche Daten speichert die App?</h3><ul>' +
      '<li>Konten: Name, E-Mail-Adresse, Rolle, Organisation, Standort und das Passwort bzw. die frühere PIN (nur verschlüsselt, nie im Klartext).</li>' +
      '<li>Sportler: Name, Gruppe bzw. Disziplin, Kostenträger, zugeordnete Räder und Material, bei Bedarf Sitzpositionen.</li>' +
      '<li>Werkstattarbeit: Tickets, Buchungen, Rechnungen und Fotos, die an Tickets hängen, jeweils mit Zeit und dem Konto, das sie angelegt hat.</li>' +
      '<li>Benachrichtigungen: Wer sie einschaltet, für den speichert die App eine technische Adresse des Browsers, um Nachrichten zustellen zu können.</li>' +
      '<li>Änderungsprotokoll: Wer wann was geändert hat (Konto, Rolle, vorher/nachher). Einsehbar für Werkstatt-Manager und Geschäftsstelle der eigenen Organisation.</li>' +
      '<li>Nutzungsauswertung: welche Ansichten und Knöpfe benutzt werden und ob Fehler auftreten, mit Rolle, Standort und einer pseudonymen Kennung statt des Namens. Keine Eingaben, keine Namen von Sportlern oder Material. Dient nur dazu, die Bedienung zu verbessern.</li></ul>' +
    '<h3>Wozu?</h3><p>Für die Verwaltung von Werkstatt und Lager, die Abrechnung von Material mit Sportlern bzw. Kostenträgern und die Verbesserung der App. Grundlage ist das berechtigte Interesse (Art. 6 Abs. 1 f DSGVO).</p>' +
    '<h3>Wo liegen die Daten?</h3><p>In einer Datenbank bei Neon (Rechenzentrum Frankfurt). Anmelde-Codes per E-Mail verschickt Neon Auth über das E-Mail-Postfach des Betreibers. Die App selbst wird über GitHub Pages ausgeliefert; dabei verarbeitet GitHub technisch bedingt die IP-Adresse. Benachrichtigungen laufen über den Push-Dienst des jeweiligen Browsers (z. B. Google, Apple, Mozilla). Es gibt keine Werbung, kein Google Analytics und keine Weitergabe an Dritte.</p>' +
    '<h3>Auf dem Gerät</h3><p>Die App speichert die Anmeldung und Einstellungen im Browser. Cookies zur Verfolgung gibt es nicht.</p>' +
    '<h3>Wie lange?</h3><p>Buchungen und Rechnungen, solange es die Aufbewahrungspflichten verlangen (bis zu 10 Jahre). Änderungsprotokoll 24 Monate, bei Rädern, Leihen, Rollen und erledigten Tickets 5 Jahre. Nutzungsauswertung 180 Tage. Alles andere, bis es nicht mehr gebraucht wird oder das Konto gelöscht wird.</p>' +
    '<h3>Deine Rechte</h3><p>Du kannst Auskunft, Berichtigung, Löschung oder Einschränkung verlangen und widersprechen. Wende dich dafür an ' + esc(w.mail) + '. Außerdem kannst du dich bei der Datenschutz-Aufsichtsbehörde beschweren.</p>' +
    '</div>';
}
/* Impressum (ab 22.4.0): Angaben nach § 5 DDG. Vor dem Gang auf main in
   DATENSCHUTZ_WER (oben) Name, Anschrift und E-Mail eintragen. */
function impressumHtml(){
  const w = DATENSCHUTZ_WER;
  return '<div class="card text">' +
    '<h3>Angaben zum Betreiber</h3><p>' + esc(w.name) + '<br>' + esc(w.anschrift) + '</p>' +
    '<h3>Kontakt</h3><p>E-Mail: ' + esc(w.mail) + '</p>' +
    '<h3>Hinweis</h3><p>Die Werkstatt-App ist ein privates, nicht-kommerzielles Projekt. Sie wird von keinem Verein oder Verband betrieben. ' +
    'Für die Inhalte, die Werkstätten und ihre Mitglieder in der App eintragen, sind diese selbst verantwortlich.</p>' +
    '</div>';
}
/* ===============================================================
   Rechenzeit und Spenden (ab 22.5.0)
   Der Morgenlauf trägt einmal am Tag den Verbrauch des Neon-Projekts ein.
   Gesamt-Admin: Auslastung und grober Anteil je Werkstatt. Werkstatt-Manager:
   ab 60 % der Monats-Rechenzeit (Stand oder Hochrechnung) ein Spendenhinweis.
   ===============================================================*/
const SPENDEN_URL = "https://www.paypal.com/donate/?business=Hauke.Schwarm%40gmx.de&currency_code=EUR&item_name=Werkstatt-App";
function spendenHtml(){
  return '<div class="card text"><p style="margin-top:0">Die Werkstatt-App ist ein privates, nicht-kommerzielles Projekt. Sie läuft auf einem kostenlosen Datenbank-Tarif, ' +
    'der nur eine bestimmte Rechenzeit im Monat enthält. Je mehr Werkstätten mitmachen, desto eher reicht das nicht mehr, und ein bezahlter Tarif wird nötig.</p>' +
    '<p>Wenn euch die App hilft, freut sich der Betreiber über eine kleine Spende — einmalig, freiwillig, ohne Gegenleistung. Eine Spendenquittung gibt es nicht.</p>' +
    '<a class="btn primary voll" href="' + SPENDEN_URL + '" target="_blank" rel="noopener">Mit PayPal spenden</a></div>';
}
let verbrauchCache;   // undefined | "laedt" | "fehler" | {...}
async function ladeVerbrauch(){
  if(verbrauchCache === "laedt") return;
  verbrauchCache = "laedt";
  try{ verbrauchCache = await rpc("verbrauch"); }catch(e){ verbrauchCache = "fehler"; toast(e.message, true); }
  render();
}
function verbrauchBalken(lbl, wert, max, einheit, extra){
  const p = max ? Math.min(100, Math.round(wert / max * 100)) : 0;
  const farbe = p >= 80 ? "var(--sprint)" : p >= 60 ? "var(--warn)" : "var(--ok)";
  return '<div style="margin:10px 0"><div class="row" style="gap:8px"><strong style="flex:1">' + lbl + '</strong><span>' + String(wert).replace(".", ",") + ' / ' + max + ' ' + einheit + ' · ' + p + ' %</span></div>' +
         '<div class="fortschritt"><div style="width:' + p + '%;background:' + farbe + '"></div></div>' + (extra ? '<span class="sub">' + extra + '</span>' : '') + '</div>';
}
function verbrauchView(){
  if(verbrauchCache === undefined){ ladeVerbrauch(); return '<div class="leer">Lädt…</div>'; }
  if(verbrauchCache === "laedt") return '<div class="leer">Lädt…</div>';
  if(verbrauchCache === "fehler") return '<div class="leer">Konnte nicht geladen werden. <button class="btn small" data-a="geheMehr" data-x="verbrauch">nochmal</button></div>';
  const v = verbrauchCache;
  let h = '';
  if(!v.gemessen){
    h += '<div class="card"><p style="margin-top:0">Noch keine Messung. Der Morgenlauf trägt den Verbrauch einmal am Tag ein, sobald das GitHub-Secret <strong>NEON_API_KEY</strong> eingerichtet ist ' +
         '(und erst nach dem Gang auf main, weil der Morgenlauf nur dort läuft).</p></div>';
  } else {
    h += '<div class="card"><span class="lbl">Monat ' + deLang(v.periode_start) + ' – ' + deLang(new Date(new Date(v.periode_ende) - 864e5).toISOString().slice(0, 10)) + '</span>' +
         verbrauchBalken("Rechenzeit", v.cu_h, v.limit_cu_h, "CU-h", v.hochrechnung != null ? "Hochrechnung bis Monatsende: etwa " + v.hochrechnung + " %" + (v.hochrechnung >= 60 ? " — Werkstatt-Manager sehen den Spendenhinweis" : "") : "Hochrechnung ab dem 7. Tag des Monats") +
         verbrauchBalken("Datenbank", v.db_mb, v.db_limit_mb, "MB") +
         verbrauchBalken("Datenübertragung", v.transfer_gb, v.transfer_limit_gb, "GB") +
         '<p class="sub" style="margin:6px 0 0">Datenbank wach: ' + String(v.aktiv_h).replace(".", ",") + ' h · gemessen ' + de(v.gemessen) + ' · Grenzen des kostenlosen Neon-Tarifs</p></div>';
  }
  const o = (v.orgs || []).filter(x => x.tickets + x.buchungen > 0);
  h += '<h3 class="sec">Aktivität je Werkstatt (30 Tage)</h3><div class="card">';
  if(!o.length) h += '<div class="sub">Keine Tickets oder Buchungen in den letzten 30 Tagen.</div>';
  o.forEach(x => h += '<div class="row" style="gap:8px;padding:6px 0;border-top:1px solid var(--line)"><span style="flex:1"><strong>' + esc(x.name) + '</strong> <span class="sub">' + esc(x.kuerzel) + '</span></span>' +
                      '<span class="sub">' + x.tickets + ' Tickets · ' + x.buchungen + ' Buchungen</span><span class="chip grau">' + x.anteil + ' %</span></div>');
  h += '</div><p class="sub">Grober Anhaltspunkt, wer wie viel Last erzeugt: Tickets und Buchungen, nicht die echte Rechenzeit je Werkstatt.</p>';
  return h;
}
function impressumZeigen(){ modal('<h2 class="sec" style="margin-top:0">Impressum</h2>' + impressumHtml() + '<button class="btn voll" data-a="modalZu">Schließen</button>'); }
/** Als Fenster (Link unten auf der Seite, auch ohne Anmeldung). */
function datenschutzZeigen(){ modal('<h2 class="sec" style="margin-top:0">Datenschutz</h2>' + datenschutzHtml() + '<button class="btn voll" data-a="modalZu">Schließen</button>'); }


/* ===============================================================
   Zuständige (ab 22.0.0): Mechaniker je Sportler, am Rad abweichend
   ===============================================================*/
let wkKonten;   // undefined | "laedt" | [...]
async function wkKontenLaden(){
  if(wkKonten === "laedt") return;
  wkKonten = "laedt";
  try{ wkKonten = await rpc("werkstatt_konten"); }catch(e){ wkKonten = []; }
  // offene Auswahlfelder (auch im Fenster) mit den geladenen Namen neu zeichnen
  document.querySelectorAll("select[data-zw]").forEach(el => {
    el.outerHTML = zustaendigWahl(el.dataset.c || "", el.dataset.c ? el.dataset.x : el.id, el.value ? Number(el.value) : null, el.dataset.zw);
  });
}
function wkName(id){ return id && Array.isArray(wkKonten) ? ((wkKonten.find(k => k.id === id) || {}).name || "") : ""; }
/** Auswahl Zuständiger; data-c = Feld-Handler, x = Sportler- bzw. Rad-ID */
function zustaendigWahl(c, x, wert, leer){
  if(wkKonten === undefined) wkKontenLaden();
  const l = Array.isArray(wkKonten) ? wkKonten : [];
  const attr = c ? 'data-c="' + c + '" data-x="' + x + '"' : 'id="' + x + '"';
  return '<select ' + attr + ' data-zw="' + esc(leer) + '" aria-label="Zuständig"' + (c ? ' style="width:auto;min-height:38px;padding:0 8px;font-size:14px"' : '') + '>' +
    '<option value="">' + esc(leer) + '</option>' +
    l.map(k => '<option value="' + k.id + '"' + (k.id === wert ? " selected" : "") + '>' + esc(k.name) + '</option>').join("") +
    (wert && !l.some(k => k.id === wert) ? '<option value="' + wert + '" selected>' + (l.length ? "(nicht mehr aktiv)" : "…") + '</option>' : '') + '</select>';
}

/* ===============================================================
   Mehr → Organisation (ab 22.0.0)
   ===============================================================*/
let orgCache;   // undefined | "laedt" | "fehler" | {...}
function orgName(){
  const s = aktiveSitzung(), st = s && (s.standorte || []).find(x => x.id === GERAET.standort);
  return (st && st.organisation) || (orgCache && orgCache.name) || "";
}
async function orgLaden(){
  if(orgCache === "laedt") return;
  orgCache = "laedt";
  try{ orgCache = await rpc("org_info"); }catch(e){ orgCache = "fehler"; toast(e.message, true); }
  render();
}
function orgView(){
  if(orgCache === undefined){ orgLaden(); return '<div class="leer">Lädt…</div>'; }
  if(orgCache === "laedt") return '<div class="leer">Lädt…</div>';
  if(orgCache === "fehler" || !orgCache) return '<div class="leer">Konnte nicht geladen werden. <button class="btn small" data-a="geheMehr" data-x="organisation">nochmal</button></div>';
  const o = orgCache;
  let h = '<div class="card"><div class="angaben">' +
    '<div><span class="sub">Name</span><span>' + esc(o.name) + '</span></div>' +
    '<div><span class="sub">Kürzel</span><span>' + esc(o.kuerzel) + '</span></div>' +
    '<div><span class="sub">Kontakt</span><span>' + (o.kontakt_name || o.kontakt_mail ? esc([o.kontakt_name, o.kontakt_mail].filter(Boolean).join(" · ")) : '<span class="sub">noch nicht eingetragen</span>') + '</span></div>' +
    '<div><span class="sub">Standorte</span><span>' + esc((o.standorte || []).map(x => x.name).join(", ")) + '</span></div></div>' +
    (o.darf_aendern ? '<button class="btn" style="margin-top:10px" data-a="orgBearbeiten">bearbeiten</button>' : '') + '</div>' +
    '<p class="sub">Das Kürzel erscheint später nur an Rädern und Material, die ihr an andere Organisationen verleiht (z. B. „BR-01 · ' + esc(o.kuerzel) + '“).</p>';
  if(Array.isArray(o.mitglieder)){
    h += '<h2 class="sec">Team · ' + o.mitglieder.length + '</h2><div class="card liste">';
    o.mitglieder.forEach(m => {
      h += '<div class="eintrag"><div class="txt"><strong>' + esc(m.name) + '</strong>' + (m.org_manager ? ' <span class="chip ok">Organisations-Manager</span>' : '') +
           (m.aktiv ? '' : ' <span class="chip grau">deaktiviert</span>') +
           '<br><span class="sub">' + esc(rollenText({ rollen:m.rollen || [] })) + (m.heimat_standort && (o.standorte || []).length > 1 ? ' · ' + esc(m.heimat_standort) : '') + '</span></div>';
      if(o.darf_aendern && m.aktiv && (m.rollen || []).some(r => r !== "sportler"))
        h += '<div class="knoepfe"><button class="btn small" data-a="orgManager" data-x="' + m.konto_id + '">' + (m.org_manager ? "Org-Manager entfernen" : "zum Org-Manager") + '</button></div>';
      h += '</div>';
    });
    h += '</div><p class="sub">Organisations-Manager haben an allen Standorten der Organisation die Rechte eines Werkstatt-Managers und verwalten Name, Kürzel und Kontakt.</p>';
  }
  return h;
}
function orgForm(){
  const o = orgCache; if(!o || typeof o !== "object") return;
  modal('<h3>Organisation</h3>' + feld("Name", "orgName", o.name) +
    feld("Kürzel (2–4 Buchstaben/Ziffern)", "orgKz", o.kuerzel, "text", ' maxlength="4" autocapitalize="characters" autocomplete="off"') +
    feld("Kontaktperson", "orgKName", o.kontakt_name || "") + feld("Kontakt-E-Mail", "orgKMail", o.kontakt_mail || "", "email", ' inputmode="email"') +
    '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="orgSpeichern">Speichern</button></div>');
}

/* ===============================================================
   Mehr → Änderungsprotokoll (ab 22.0.0; Manager und Geschäftsstelle)
   ===============================================================*/
const PROT_TABELLEN = { rad:"Rad", stueck:"Teil", sportler:"Sportler", artikel:"Artikel", zuordnung:"Zuordnung", ticket:"Ticket",
  rechnung:"Rechnung", buchung:"Buchung", lagerort:"Lagerort", konto:"Konto", sperre:"Anmeldesperre", konto_rolle:"Rolle", mitglied:"Mitglied",
  organisation:"Organisation", leihe:"Leihe", leihe_teil:"Leihe", fahrerwechsel:"Fahrerwechsel", partnerschaft:"Partner",
  uebergabe:"Übergabe", kategorie:"Kategorie", tag:"Tag", termin:"Termin", koffer_soll:"Packliste" };
const PROT_FILTER = [["", "alles"], ["rad,stueck,zuordnung,uebergabe,leihe,leihe_teil,fahrerwechsel", "Räder & Teile"], ["artikel,buchung,koffer_soll,lagerort", "Werkstattbedarf"],
  ["ticket", "Tickets"], ["sportler,rechnung", "Sportler & Rechnungen"], ["konto,konto_rolle,mitglied,organisation,sperre", "Team"]];
let protCache = null;   // { filter, liste, mehr, laedt }
async function protLaden(mehr){
  const f = view.protFilter || "";
  if(!protCache || protCache.filter !== f) protCache = { filter:f, liste:[], mehr:true };
  if(protCache.laedt) return;
  protCache.laedt = true;
  try{
    const vor = mehr && protCache.liste.length ? "&id=lt." + protCache.liste[protCache.liste.length - 1].id : "";
    const r = await rest("/protokoll?select=id,zeit,konto_name,rolle,tabelle,objekt,aktion,vorher,nachher&order=id.desc&limit=50" +
                         (f ? "&tabelle=in.(" + f + ")" : "") + vor);
    protCache.liste = protCache.liste.concat(r || []);
    protCache.mehr = (r || []).length === 50;
  }catch(e){ protCache.fehler = e.message; }
  protCache.laedt = false;
  render();
}
function protObjekt(e){
  const o = e.objekt || "";
  if(e.tabelle === "rad"){ const r = (DB.raeder || []).find(x => String(x.id) === o); return r ? r.nummer : o; }
  if(e.tabelle === "sportler"){ const r = (DB.sportler || []).find(x => String(x.id) === o); return r ? r.name : o; }
  if(e.tabelle === "ticket") return typeof tnr === "function" && /^\d+$/.test(o) ? tnr(Number(o)) : o;
  if(e.tabelle === "artikel"){ const a = artikel(o); return a ? a.name : o; }
  if(/^(konto|konto_rolle|mitglied|sperre)$/.test(e.tabelle)) return kontoNameVon(Number(o)) || o;
  return o;
}
function kontoNameVon(id){
  const l = (Array.isArray(wkKonten) ? wkKonten : []).concat(Array.isArray(kontenCache) ? kontenCache : []);
  return ((l.find(k => k.id === id) || {}).name) || "";
}
function protWert(v, feld){
  if(feld && /konto_id$/.test(feld) && v) return kontoNameVon(Number(v)) || "Konto " + v;
  if(feld === "sportler_id" && v) return sportlerName(Number(v)) || v;
  if(v === null || v === undefined || v === "") return "–";
  if(typeof v === "boolean") return v ? "ja" : "nein";
  if(typeof v === "object") return JSON.stringify(v).slice(0, 60);
  const t = String(v);
  return /^\d{4}-\d{2}-\d{2}T/.test(t) ? new Date(t).toLocaleString("de-DE", { day:"2-digit", month:"2-digit", year:"2-digit", hour:"2-digit", minute:"2-digit" }) : t.slice(0, 60);
}
/** Übergaben (ab 22.6.0): Titel „Ausgabe an …“ und Einzelheiten statt nur der Nummer */
function protUebergabe(e){
  const d = e.nachher || e.vorher || {};
  const r = d.rad_id ? rad(d.rad_id) : null;
  const was = d.rad_id ? (r ? r.bezeichnung + " (" + r.id + ")" : d.rad_id) : d.stueck_nummer ? stueckText(d.stueck_nummer) : "";
  const sp = d.sportler_id ? sportlerName(Number(d.sportler_id)) : "";
  const titel = (d.art === "rueckgabe" ? "Rücknahme" : "Ausgabe") + (sp ? (d.art === "rueckgabe" ? " von " : " an ") + sp : "") + (was ? " · " + was : "");
  const zeilen = [];
  if(d.zustand) zeilen.push("Zustand: " + ({ ok:"in Ordnung", maengel:"kleine Mängel", schaden:"Schaden" }[d.zustand] || d.zustand));
  if(Array.isArray(d.teile) && d.teile.length) zeilen.push((d.art === "rueckgabe" ? "Zurückbekommen: " : "Mitgegeben: ") + d.teile.map(stueckText).join(", "));
  const notiz = String(d.notiz || "").split("\n").filter(z => !/^(Mitgegeben|Zurückbekommen): /.test(z)).join(" · ");
  if(notiz) zeilen.push("Notiz: " + notiz.slice(0, 200));
  return { titel, details:zeilen.map(esc).join("<br>") };
}
function protAenderung(e){
  if(e.tabelle === "uebergabe" && e.aktion === "anlegen") return protUebergabe(e).details;
  if(e.aktion === "aendern" && e.nachher){
    return Object.keys(e.nachher).filter(k => !/_id$|^id$|^uid$|organisation_id|standort_id/.test(k) || k === "sportler_id" || k === "zustaendig_konto_id")
      .map(k => esc(k.replace(/_konto_id$/, "").replace(/_id$/, "").replace(/_/g, " ")) + ': ' + esc(protWert((e.vorher || {})[k], k)) + ' → ' + esc(protWert(e.nachher[k], k))).join("<br>");
  }
  const d = e.nachher || e.vorher || {};
  const t = d.name || d.bezeichnung || d.titel || d.nummer || d.code || (d.menge !== undefined ? "Menge " + d.menge + (d.code ? " " + d.code : "") : "");
  return t ? esc(String(t).slice(0, 80)) : "";
}
function protokollView(){
  const f = view.protFilter || "";
  if(wkKonten === undefined && darf("arbeiten")) wkKontenLaden().then(render);
  if(kontenCache === undefined && darf("manager")) ladeKonten();
  if(!protCache || protCache.filter !== f){ protLaden(false); return protFilterHtml() + '<div class="leer">Lädt…</div>'; }
  let h = protFilterHtml();
  if(protCache.fehler) return h + '<div class="fehlerbox">' + esc(protCache.fehler) + '</div>';
  if(!protCache.liste.length) return h + '<div class="leer">' + (protCache.laedt ? "Lädt…" : "Noch keine Einträge.") + '</div>';
  h += '<div class="card liste">';
  protCache.liste.forEach(e => {
    const was = e.tabelle === "sperre" ? (e.aktion === "loeschen" ? "entsperrt" : "gesperrt")   // ab 22.13.0
              : { anlegen:"angelegt", aendern:"geändert", loeschen:"gelöscht" }[e.aktion] || e.aktion;
    const kopf = e.tabelle === "uebergabe" && e.aktion === "anlegen" ? '<strong>' + esc(protUebergabe(e).titel) + '</strong> <span class="sub">festgehalten</span>'
               : '<strong>' + esc(PROT_TABELLEN[e.tabelle] || e.tabelle) + ' ' + esc(protObjekt(e)) + '</strong> <span class="sub">' + was + '</span>';
    h += '<div class="eintrag"><div class="txt">' + kopf +
         '<br><span class="sub">' + protWert(e.zeit) + ' · ' + esc(e.konto_name || "System") + (e.rolle ? ' (' + esc(ROLLEN_TEXT[e.rolle] || e.rolle) + ')' : '') + '</span>' +
         (protAenderung(e) ? '<br><span class="sub" style="font-size:12px">' + protAenderung(e) + '</span>' : '') + '</div></div>';
  });
  h += '</div>';
  if(protCache.mehr) h += '<button class="btn voll" data-a="protMehr"' + (protCache.laedt ? ' disabled' : '') + '>ältere laden</button>';
  return h + '<p class="sub">Alltag (z. B. Buchungen) bleibt 24 Monate, Räder, Leihen, Rollen und erledigte Tickets 5 Jahre, Rechnungen 10 Jahre.</p>';
}
function protFilterHtml(){
  return '<div class="row wrapr" style="gap:6px;margin-bottom:10px">' + PROT_FILTER.map(([k, t]) =>
    '<button class="btn small' + ((view.protFilter || "") === k ? " primary" : "") + '" data-a="protFilter" data-x="' + k + '">' + t + '</button>').join("") + '</div>';
}

