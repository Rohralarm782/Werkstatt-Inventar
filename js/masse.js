/* js/masse.js — Teile nach Maß (ab 22.24.0): „Vorbau 80“, „Kettenblatt 56“ oder
   „Ritzel 14“ im Suchfeld unter Räder & Teile zeigt, an welchen Rädern die Größe
   verbaut ist und was davon frei im Lager liegt. Dazu die Liste „Maße eintragen“
   für alle Räder und die losen Vorbauten.
   Die Maße stehen als Merkmale am Rad (Vorgaben „Vorbau“, „Kettenblatt“, „Ritzel“).
   Hängt ein nummeriertes Teil am Rad (z. B. SN-KB-56-01), zählt dessen Größe.
   Lose Teile: Ausrüstung und Artikel, erkannt am Merkmal oder am Namen.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

/* wort: so heißt das Teil in Typ, Name oder Kategorie; zusatz: weiteres Merkmal mit der Größe */
const MASS_TEILE = [
  { name:"Vorbau",      einheit:"mm",    von:20, bis:200, wort:/(^|[^a-zäöüß])vorbau(ten)?($|[^a-zäöüß])/i,                     suche:/^vorbau(ten|s)?$/ },
  { name:"Kettenblatt", einheit:"Zähne", von:20, bis:120, wort:/(^|[^a-zäöüß])kettenbl(att|ätter)($|[^a-zäöüß])/i, zusatz:"Zähnezahl", suche:/^(kettenbl(att|ätter|aetter)|kb)$/ },
  { name:"Ritzel",      einheit:"Zähne", von:9,  bis:60,  wort:/(^|[^a-zäöüß])ritzel($|[^a-zäöüß])/i,             zusatz:"Zähnezahl", suche:/^(ritzel|rz)$/ }
];
function massTeil(name){ return MASS_TEILE.find(t => t.name === name) || null; }
/** Vorgabe-Merkmal zu einem Maß (null vor Migration 22.24.0) */
function massMerkmal(name){ return mkDa() ? DB.mk.merkmale.find(m => istVorgabe(m) && m.name === name) || null : null; }
function massDa(){ return !!massMerkmal("Vorbau"); }
/** Zahl aus einem Merkmalswert (Zahl, Text oder Auswahl), sonst null */
function massWert(m, v){ const n = Number(String(m.typ === "auswahl" ? mkWertText(m, v) : v).replace(",", ".")); return v == null || isNaN(n) ? null : n; }
function massText(t, n){ return t.name + " " + zahl(n) + " " + t.einheit; }

/** Suchtext verstehen: „Vorbau 80“, „80er Vorbau“, „Kettenblatt 56 Zähne“, „KB56“.
    → { t, mass } (mass null, wenn nur das Teil dasteht), sonst null = normale Suche. */
function massSuche(text){
  if(!massDa()) return null;
  const w = String(text || "").toLowerCase().replace(/(\d)([a-zäöüß])/g, "$1 $2").replace(/([a-zäöüß])(\d)/g, "$1 $2").split(/[\s:=]+/).filter(Boolean);
  let t = null, mass = null;
  for(const x of w){
    const teil = MASS_TEILE.find(y => y.suche.test(x));
    if(teil){ if(t) return null; t = teil; }
    else if(/^\d{1,3}$/.test(x)){ if(mass !== null) return null; mass = Number(x); }
    else if(!/^(er|mm|z|zähne|zaehne|zahn)$/.test(x)) return null;   // z. B. „Vorbau Deda“: normale Suche
  }
  if(!t) return null;
  return { t, mass:mass !== null && mass >= t.von && mass <= t.bis ? mass : null };
}

/* ---------- Welches Maß hat was? ---------- */
/** Größe eines Einzelstücks oder Artikels, wenn es so ein Teil ist, sonst null. */
function massVonTeil(t, x, art){
  const nr = art === "artikel" ? x.code : x.nummer, mm = x.merkmale || {};
  const eigen = massMerkmal(t.name);
  if(eigen && mm[eigen.id] != null) return massWert(eigen, mm[eigen.id]);
  const name = art === "artikel" ? x.name : x.typ, kat = kategorieName(stueckKategorie(nr));
  // Die Kategorie zählt nur, wenn sie genau so heißt („Kettenblätter“), nicht „Cockpit & Vorbau“
  if(/schraub|bolzen|spacer|abzieher/i.test(name || "")) return null;   // „Kettenblatt-Schrauben“ sind kein Kettenblatt
  if(!t.wort.test(name || "") && !(art !== "artikel" && t.suche.test(kat.trim().toLowerCase()))) return null;
  if(t.zusatz){
    const z = Object.keys(mm).map(k => ({ m:mkMerkmal(k), v:mm[k] })).find(y => y.m && y.m.name === t.zusatz);
    if(z) return massWert(z.m, z.v);
  }
  // Größe aus dem Text: nur eine eindeutige Zahl im erlaubten Bereich („Vorbau 80 mm“)
  const zahlen = Array.from(new Set((((name || "") + " " + (x.detail || "")).match(/\d+(?:[.,]\d+)?/g) || []).filter(y => /^\d+$/.test(y)).map(Number))).filter(n => n >= t.von && n <= t.bis);
  return zahlen.length === 1 ? zahlen[0] : null;
}
/** Maß am Rad: { mass, stueck } — ein montiertes nummeriertes Teil geht vor der Angabe am Rad. */
function massAmRad(t, r){
  for(const s of stueckAm(r.id)){ const n = massVonTeil(t, s, "stueck"); if(n !== null) return { mass:n, stueck:s }; }
  const m = massMerkmal(t.name), v = m && r.merkmale ? r.merkmale[m.id] : null;
  return { mass:v == null ? null : num(v), stueck:null };
}
/** Wird dieses Maß an diesem Rad abgefragt (Radtyp, nicht ausgeblendet)? */
function massGilt(t, r){ const m = massMerkmal(t.name); return !!m && mkZiele(zielRad(r.typ)).some(z => z.merkmal_id === m.id); }
function massGeliehen(r){ return !!(r.leihe && r.leihe.richtung === "geliehen"); }
/** Alles zu einem Teil: { raeder:[{r, mass, stueck}], frei:[{mass, n, text, a, x}], vergeben:[{s, mass}], fehlt } */
function massListe(t){
  const e = { raeder:[], frei:[], vergeben:[], fehlt:0 };
  (DB.raeder || []).forEach(r => {
    const x = massAmRad(t, r);
    if(x.mass !== null) e.raeder.push({ r, mass:x.mass, stueck:x.stueck });
    else if(r.aktiv && !massGeliehen(r) && massGilt(t, r)) e.fehlt++;
  });
  (DB.stueck || []).forEach(s => {
    if(s.rad_id || s.ort === "ausgemustert") return;
    const n = massVonTeil(t, s, "stueck"); if(n === null) return;
    if(s.sportler_id || (s.zustand && s.zustand !== "frei") || stueckLeihe(s.nummer) || stueckTicket(s.nummer)) e.vergeben.push({ s, mass:n });
    else e.frei.push({ mass:n, n:1, text:s.nummer, ort:s.ort, a:"teilZeigen", x:s.nummer });
  });
  (DB.artikel || []).forEach(a => {
    if(a.aktiv === false || a.art !== "Stück") return;
    const n = massVonTeil(t, a, "artikel"); if(n === null) return;
    verteilung(a).forEach(([ort, menge]) => {
      const da = menge - reserviertAm(a.code, ort);   // für offene Tickets Reserviertes ist nicht frei
      if(da > 0) e.frei.push({ mass:n, n:da, text:a.name, ort, a:"massArtikel", x:a.code });
    });
  });
  return e;
}

/* ---------- Ergebnis ---------- */
function massRadZeile(z){
  const r = z.r, steht = (DB.tickets || []).some(t => t.rad_id === r.id && !t.fahrbereit), fahrer = r.fahrer || (r.leihe && r.leihe.fahrer);
  return '<button class="zeile-btn" data-a="radAuf" data-x="' + esc(r.id) + '"><span class="txt"><span class="titel">' + esc(fahrer || "ohne Fahrer") + '</span><span class="sub">' +
         esc([r.id, r.bezeichnung, r.typ, z.stueck ? z.stueck.nummer : "", massGeliehen(r) ? "geliehen von " + r.leihe.partner : ""].filter(Boolean).join(" · ")) + '</span></span>' +
         (!r.aktiv ? '<span class="chip grau">inaktiv</span>' : steht ? '<span class="chip alarm">steht</span>' : '<span class="chip ok">fährt</span>') + SVG_PFEIL + '</button>';
}
/** Ergebnis der Suche nach Maß; ersetzt unter dem Suchfeld die normale Liste. */
function massErgebnis(s){
  const t = s.t, l = massListe(t), groessen = {};
  const g = n => groessen[n] = groessen[n] || { rad:0, frei:0 };
  l.raeder.forEach(x => g(x.mass).rad++);
  l.frei.forEach(x => g(x.mass).frei += x.n);
  l.vergeben.forEach(x => g(x.mass));
  const alle = Object.keys(groessen).map(Number).sort((a, b) => a - b);
  let h = "";
  if(s.mass === null){
    // Nur das Teil getippt: Größen zur Auswahl, darunter bleibt die normale Liste
    if(alle.length) h += '<h2 class="sec">' + esc(t.name) + ': welche Größe?</h2><div class="masswahl">' + alle.map(n => '<button class="btn" data-a="massWahl" data-x="' + esc(t.name + "|" + n) + '"><strong>' + zahl(n) + '</strong><span class="sub">' +
           groessen[n].rad + ' am Rad · ' + zahl(groessen[n].frei) + ' frei</span></button>').join("") + '</div>';
    return h + massFehltText(t, l.fehlt);
  }
  const frei = l.frei.filter(x => x.mass === s.mass), raeder = l.raeder.filter(x => x.mass === s.mass), vergeben = l.vergeben.filter(x => x.mass === s.mass);
  h += '<p class="big" style="margin:6px 0 10px">' + esc(massText(t, s.mass)) + '</p>';
  if(frei.length){
    h += '<div class="card" style="padding-bottom:2px"><span class="lbl">Frei im Lager · ' + zahl(frei.reduce((m, x) => m + x.n, 0)) + '</span>' +
         frei.map(x => '<button class="zeile-btn" data-a="' + x.a + '" data-x="' + esc(x.x) + '"><span class="txt"><span class="titel">' + esc(x.ort) + '</span><span class="sub">' + esc(x.text) + '</span></span><span class="big">' + zahl(x.n) + '×</span>' + SVG_PFEIL + '</button>').join("") + '</div>';
  } else {
    // Nächste Größe, von der etwas frei ist (bei gleichem Abstand die kleinere)
    const nah = alle.filter(n => groessen[n].frei > 0).sort((a, b) => Math.abs(a - s.mass) - Math.abs(b - s.mass) || a - b)[0];
    h += '<div class="banner gelb row"><span style="flex:1"><strong>Nichts frei im Lager.</strong>' + (nah !== undefined ? '<br>Am nächsten: ' + zahl(nah) + ' ' + t.einheit + ', ' + zahl(groessen[nah].frei) + ' frei' : '') + '</span>' +
         (nah !== undefined ? '<button class="btn small" data-a="massWahl" data-x="' + esc(t.name + "|" + nah) + '">' + zahl(nah) + 'er zeigen</button>' : '') + '</div>';
  }
  // Räder ohne Fahrer zuerst: dort lässt sich am ehesten tauschen
  raeder.sort((a, b) => (a.r.fahrer ? 1 : 0) - (b.r.fahrer ? 1 : 0) || natSort(a.r.fahrer || a.r.id, b.r.fahrer || b.r.id));
  h += '<div class="card" style="padding-bottom:2px"><span class="lbl">Verbaut an · ' + raeder.length + '</span>' +
       (raeder.length ? raeder.map(massRadZeile).join("") : '<p class="sub" style="margin:0 0 12px">An keinem Rad eingetragen.</p>') + '</div>';
  if(vergeben.length) h += '<div class="card" style="padding-bottom:2px"><span class="lbl">Nicht frei · ' + vergeben.length + '</span>' +
       vergeben.map(({ s:x }) => '<button class="zeile-btn" data-a="teilZeigen" data-x="' + esc(x.nummer) + '"><span class="txt"><span class="titel">' + esc(x.nummer) + '</span><span class="sub">' +
         esc([x.typ, stueckOrtText(x)].filter(Boolean).join(" · ")) + '</span></span>' +
         (x.zustand && x.zustand !== "frei" ? '<span class="chip alarm">' + esc(x.zustand) + '</span>' : stueckLeihe(x.nummer) ? '<span class="chip warn">verliehen</span>' : stueckTicket(x.nummer) ? '<span class="chip warn">Ticket</span>' : '') + SVG_PFEIL + '</button>').join("") + '</div>';
  return h + massFehltText(t, l.fehlt);
}
/** Knopf zur Liste „Maße eintragen“; sagt dazu, wenn dort noch Eingaben warten. */
function massKnopf(klasse){ return '<button class="' + klasse + '" data-a="massAuf">Maße eintragen' + (massOffen() ? ' · nicht gespeichert' : '') + '</button>'; }
/** Hinweis, bei wie vielen Rädern die Angabe fehlt, mit Knopf zum Eintragen. */
function massFehltText(t, n){
  const kann = darf("arbeiten") && !offline;
  if(!n && !kann) return "";
  return '<div class="row wrapr" style="gap:8px;margin:4px 0 10px">' + (n ? '<span class="sub" style="flex:1 1 180px">Bei ' + n + (n === 1 ? ' Rad' : ' Rädern') + ' ist ' + 'kein ' + esc(t.name) + ' eingetragen.</span>' : '<span class="sp"></span>') +
         (kann ? massKnopf("btn small") : '') + '</div>';
}

/* ---------------------------------------------------------------
   Maße eintragen: alle Räder untereinander, dazu lose Vorbauten zählen.
   Gespeichert wird am Ende alles auf einmal (masse_speichern).
----------------------------------------------------------------*/
let massMerk = null;  // letzte Suche nach Maß { q, rt }, für „zurück“ vom Rad zum Ergebnis
/** Beim Zurückgehen in die Liste: der Suchtext von vorher, wenn dort nach einem Maß gesucht war. */
function massZurueck(){ return massMerk && view.tab === "raeder" && !view.rad && view.rt === massMerk.rt ? massMerk.q : ""; }

let massEin = null;   // { rad:{ "BR-01|Vorbau":"80" }, lose:{ 80:"3" }, neu:[mm], nurFehlt, zeigen:[Rad-IDs], st:Standort }
/** Eigene aktive Räder, an denen mindestens ein Maß abgefragt wird. */
function massRaeder(){ return (DB.raeder || []).filter(r => r.aktiv && !massGeliehen(r) && MASS_TEILE.some(t => massGilt(t, r))); }
function massLuecke(r){ return MASS_TEILE.some(t => massGilt(t, r) && massAmRad(t, r).mass === null); }
function massStart(){
  massEin = { rad:{}, lose:{}, neu:[], nurFehlt:false, zeigen:null, st:GERAET.standort };
}
/** Artikel „loser Vorbau“ je Länge (Kategorie C mit Merkmal Vorbau): { 80:[Artikel] } */
function massLose(){
  const m = massMerkmal("Vorbau"), o = {};
  (DB.artikel || []).filter(a => a.aktiv !== false && a.art === "Stück" && !hatGroessen(a.code) && stueckKategorie(a.code) === "C" && a.merkmale && a.merkmale[m.id] != null)
    .forEach(a => { const n = num(a.merkmale[m.id]); (o[n] = o[n] || []).push(a); });
  return o;
}
function massLoseDa(){ const m = massMerkmal("Vorbau"); return !!m && !!katNamen().C && mkZiele(zielKat("C")).some(z => z.merkmal_id === m.id); }
function massAlt(id, name){ const v = massAmRad(massTeil(name), rad(id)).mass; return v === null ? "" : String(v); }
/** Offene Änderungen: { raeder:[{rad, werte}], vorbauten:[{mm, anzahl}] }; ungültige Eingabe → Fehler. */
function massAenderungen(){
  const je = {}, lose = massLose(), vorbauten = [];
  Object.keys(massEin.rad).forEach(k => {
    const [id, name] = k.split("|"), t = massTeil(name), v = massEin.rad[k].trim(), r = rad(id);
    if(!r || v === massAlt(id, name)) return;
    if(v !== "" && (!/^\d+$/.test(v) || Number(v) < t.von || Number(v) > t.bis)) throw new Error((r.fahrer || r.id) + ", " + name + ": ganze Zahl von " + t.von + " bis " + t.bis + " " + t.einheit);
    (je[id] = je[id] || {})[name] = v === "" ? null : Number(v);
  });
  Object.keys(massEin.lose).forEach(mm => {
    const v = massEin.lose[mm].trim(), a = (lose[mm] || [])[0];
    if(v === "" || v === String(a ? amOrt(a, HAUPT) : 0)) return;
    if(!/^\d{1,3}$/.test(v)) throw new Error("Lose Vorbauten " + mm + " mm: ganze Zahl von 0 bis 999");
    vorbauten.push({ mm:Number(mm), anzahl:Number(v) });
  });
  return { raeder:Object.keys(je).map(id => ({ rad:id, werte:je[id] })), vorbauten };
}
/** Steht etwas Ungespeichertes in der Liste? (auch Ungültiges zählt) */
function massOffen(){ if(!massEin || massEin.st !== GERAET.standort) return false; try{ const a = massAenderungen(); return !!(a.raeder.length || a.vorbauten.length); }catch(e){ return true; } }
function massView(){
  if(!massOffen() && !(massEin && massEin.st === GERAET.standort)) massStart();
  let raeder = massRaeder();
  const luecken = raeder.filter(massLuecke).length;
  if(massEin.zeigen) raeder = raeder.filter(r => massEin.zeigen.indexOf(r.id) >= 0);
  const gesperrt = offline ? " disabled" : "";
  let h = '<button class="btn small zurueck" data-a="massZu">← Räder &amp; Teile</button><h2 class="seitentitel">Maße eintragen</h2>' +
          '<p class="sub" style="margin:0 0 10px">Danach findet die Suche z. B. „Vorbau 80“. Vorbau in mm, Kettenblatt und Ritzel in Zähnen (bei zwei Kettenblättern das große).</p>';
  h += '<div class="seg" style="margin-bottom:12px"><button data-a="massFilter" data-x="0" aria-pressed="' + !massEin.nurFehlt + '">Alle Räder</button>' +
       '<button data-a="massFilter" data-x="1" aria-pressed="' + massEin.nurFehlt + '">Mit Lücken · ' + luecken + '</button></div>';
  const gr = {};
  raeder.forEach(r => (gr[r.typ] = gr[r.typ] || []).push(r));
  const typen = radTypenAlle().map(t => t.name).filter(t => gr[t]);
  if(!typen.length) h += '<div class="leer">' + (massEin.zeigen ? "Keine Lücken, alles eingetragen." : "Noch keine Räder angelegt.") + '</div>';
  typen.forEach(typ => {
    const teile = MASS_TEILE.filter(t => massGilt(t, gr[typ][0]));
    h += '<div class="card massliste" style="--spalten:' + teile.length + '"><div class="massreihe kopf"><span class="lbl">' + esc(typ) + '</span>' + teile.map(t => '<span>' + esc(t.name) + '</span>').join("") + '</div>';
    gr[typ].sort((a, b) => (a.fahrer ? 0 : 1) - (b.fahrer ? 0 : 1) || natSort(a.fahrer || a.id, b.fahrer || b.id)).forEach(r => {
      h += '<div class="massreihe"><span class="wer"><strong>' + esc(r.fahrer || "ohne Fahrer") + '</strong><span class="sub">' + esc(r.id + " · " + r.bezeichnung) + '</span></span>';
      teile.forEach(t => {
        const x = massAmRad(t, r), k = r.id + "|" + t.name;
        // Größe kommt vom nummerierten Teil am Rad: hier nur zeigen
        if(x.stueck) h += '<span class="fest" title="' + esc(x.stueck.nummer) + '">' + zahl(x.mass) + '</span>';
        else h += '<input type="text" inputmode="numeric" maxlength="3" autocomplete="off" data-c="massRad" data-x="' + esc(k) + '" aria-label="' + esc(t.name + ", " + (r.fahrer || r.id)) + '" placeholder="' + (t.einheit === "mm" ? "mm" : "Z") + '" value="' + esc(k in massEin.rad ? massEin.rad[k] : x.mass === null ? "" : x.mass) + '"' + gesperrt + '>';
      });
      h += '</div>';
    });
    h += '</div>';
  });
  if(massLoseDa()){
    const lose = massLose(), laengen = Array.from(new Set(Object.keys(lose).map(Number).concat(massEin.neu))).sort((a, b) => a - b);
    h += '<div class="card massliste" style="--spalten:1"><span class="lbl">Lose Vorbauten in der ' + esc(HAUPT) + '</span>';
    laengen.forEach(mm => {
      const l = lose[mm] || [], woanders = l.reduce((m, a) => m.concat(verteilung(a).filter(v => v[0] !== HAUPT)), []);
      h += '<div class="massreihe"><span class="wer"><strong>' + zahl(mm) + ' mm</strong>' + (woanders.length ? '<span class="sub">dazu ' + esc(woanders.map(v => zahl(v[1]) + "× " + v[0]).join(", ")) + '</span>' : '') + '</span>';
      if(l.length > 1) h += '<span class="fest" title="mehrere Artikel">' + zahl(l.reduce((m, a) => m + amOrt(a, HAUPT), 0)) + '</span></div><p class="sub" style="margin:0 0 6px">Mehrere Artikel (' + esc(l.map(a => a.code).join(", ")) + '), bitte dort zählen.</p>';
      else h += '<input type="text" inputmode="numeric" maxlength="3" autocomplete="off" data-c="massLose" data-x="' + mm + '" aria-label="Anzahl lose Vorbauten ' + mm + ' mm" placeholder="Stück" value="' + esc(mm in massEin.lose ? massEin.lose[mm] : l.length ? amOrt(l[0], HAUPT) : "") + '"' + gesperrt + '></div>';
    });
    if(!laengen.length) h += '<p class="sub" style="margin:0 0 8px">Noch keine Länge angelegt.</p>';
    h += '<div class="row" style="gap:8px;margin-top:8px"><input type="text" inputmode="numeric" maxlength="3" autocomplete="off" id="massNeu" aria-label="Neue Länge in mm" placeholder="Länge in mm" style="flex:1"' + gesperrt + '>' +
         '<button class="btn" data-a="massNeu"' + gesperrt + '>+ Länge</button></div></div>';
  }
  return h + '<div class="massfuss"><button class="btn primary voll" data-a="massSpeichern"' + gesperrt + '>Speichern</button></div>';
}

Object.assign(A, {
  massWahl: x => { const [n, m] = x.split("|"); view.suche = n + " " + m; render(); window.scrollTo(0, 0); },
  massArtikel: x => { view.tab = "material"; view.mat = "lager"; view.koffer = null; view.suche = ""; view.artikel = x; render(); window.scrollTo(0, 0); },
  massAuf: () => { if(!massOffen()) massStart(); view.masse = true; view.rad = null; render(); window.scrollTo(0, 0); },
  massZu: () => {
    if(massOffen() && !confirm("Eingaben verwerfen? Sie sind noch nicht gespeichert.")) return;
    massEin = null; view.masse = false; render(); window.scrollTo(0, 0);
  },
  massFilter: x => { massEin.nurFehlt = x === "1"; massEin.zeigen = massEin.nurFehlt ? massRaeder().filter(massLuecke).map(r => r.id) : null; render(); },   // feste Auswahl, damit beim Tippen nichts verschwindet
  massNeu: () => {
    const v = wert("massNeu").trim(), t = massTeil("Vorbau");
    if(!/^\d+$/.test(v) || Number(v) < t.von || Number(v) > t.bis){ toast("Länge: ganze Zahl von " + t.von + " bis " + t.bis + " mm.", true); return; }
    if(massEin.neu.indexOf(Number(v)) < 0) massEin.neu.push(Number(v));
    render();
    const e = document.querySelector('[data-c="massLose"][data-x="' + Number(v) + '"]'); if(e) e.focus();
  },
  massSpeichern: () => {
    let a;
    try{ a = massAenderungen(); }catch(e){ toast(e.message, true); return; }
    if(!a.raeder.length && !a.vorbauten.length){ toast("Nichts geändert."); return; }
    const teile = [];
    if(a.raeder.length) teile.push(a.raeder.length + (a.raeder.length === 1 ? " Rad" : " Räder"));
    if(a.vorbauten.length) teile.push(a.vorbauten.length + (a.vorbauten.length === 1 ? " Länge" : " Längen") + " im Lager");
    aktion(async () => { await rpc("masse_speichern", { p_raeder:a.raeder, p_vorbauten:a.vorbauten }); massEin = null; view.masse = false; window.scrollTo(0, 0); }, "Gespeichert: " + teile.join(", "));
  }
});
/* Eingaben gleich beim Tippen merken, damit ein Neuzeichnen nichts verliert */
document.addEventListener("input", ev => {
  const c = ev.target.dataset && ev.target.dataset.c;
  if(!massEin || (c !== "massRad" && c !== "massLose")) return;
  (c === "massRad" ? massEin.rad : massEin.lose)[ev.target.dataset.x] = ev.target.value;
});
