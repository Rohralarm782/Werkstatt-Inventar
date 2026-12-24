/* ===============================================================
   Fotos an Rädern und Einzelstücken, Übergabeprotokolle (ab 22.2.0)

   Die Bilder liegen im privaten Foto-Speicher (Neon Object Storage). Die
   Datenbank prüft die Rechte und gibt kurzlebige Links aus:
     medien(ziel, id)          → Anzeige-Links (1 Stunde)
     foto_anlegen(ziel, id)    → zwei Upload-Links (Bild, Vorschau; 10 Minuten)
     foto_fertig(id, bytes)    → Upload abgeschlossen
     foto_loeschen(id)
     uebergabe_anlegen / uebergabe_ergaenzen / uebergaben
   ziel: "rad" | "stueck" | "uebergabe". Höchstens 3 Fotos je Rad bzw.
   Teil, 6 je Übergabe. Ticket-Fotos bleiben wie bisher (js/tickets.js).
   ===============================================================*/
const M_MAX = { rad:3, stueck:3, uebergabe:6 };
const M_BILD_MAX = 1600, M_BILD_Q = 0.75, M_VORSCHAU_MAX = 320, M_VORSCHAU_Q = 0.6;
const UEB_ZUSTAND = { ok:"in Ordnung", maengel:"kleine Mängel", schaden:"Schaden" };
const UEB_CHIP = { ok:"ok", maengel:"warn", schaden:"alarm" };
let mCache = {};     // "rad:ID" → "laedt" | "fehler" | { bereit, fotos:[…] }
let uebCache = {};   // "rad:ID" → "laedt" | "fehler" | [Protokolle]
let uebEntwurf = null;   // offenes Formular: { art, ziel, id, dateien:[File] }
let mZurueckZu = null;   // Fenster, zu dem „Schließen“ beim großen Foto zurückführt

function mSchluessel(ziel, id){ return ziel + ":" + id; }
/** Nach dem Laden die passende Anzeige auffrischen (Rad-Seite, Sportler-Seite oder offenes Fenster). */
function mAuffrischen(){
  const box = $("mModal");
  if(box) return mModalZeichnen(box.dataset.art, box.dataset.ziel, box.dataset.id);
  if(!modalOffen()) render();
}
async function mLaden(ziel, id){
  const k = mSchluessel(ziel, id);
  if(mCache[k] === "laedt") return;
  mCache[k] = "laedt";
  try{ mCache[k] = await rpc("medien", { p_ziel:ziel, p_id:String(id) }); }
  catch(e){ mCache[k] = "fehler"; }
  mAuffrischen();
}
async function uebLaden(ziel, id){
  const k = mSchluessel(ziel, id);
  if(uebCache[k] === "laedt") return;
  uebCache[k] = "laedt";
  try{ uebCache[k] = await rpc("uebergaben", { p_rad:ziel === "rad" ? id : null, p_stueck:ziel === "stueck" ? id : null }) || []; }
  catch(e){ uebCache[k] = "fehler"; }
  mAuffrischen();
}
function mVergessen(ziel, id){ delete mCache[mSchluessel(ziel, id)]; delete uebCache[mSchluessel(ziel, id)]; }

function mBilder(fotos, ziel, id){
  return '<div class="fotos">' + fotos.map(f => '<button class="foto" data-a="mZeigen" data-x="' + esc(ziel + "|" + id + "|" + f.id) + '"><img src="' + esc(f.vorschau) +
         '" alt="Foto vom ' + esc(zeitKurz(f.angelegt)) + '" loading="lazy"></button>').join("") + '</div>';
}

/** Karte „Fotos“ an Rad bzw. Einzelstück */
function mKarte(ziel, id){
  const k = mSchluessel(ziel, id), m = mCache[k];
  if(m === undefined && !offline) setTimeout(() => mLaden(ziel, id), 0);
  const fotos = m && m.fotos ? m.fotos : [], n = fotos.length, max = M_MAX[ziel];
  let h = '<div class="card"><span class="lbl">Fotos' + (m && m.bereit ? ' (' + n + '/' + max + ')' : '') + '</span>';
  if(offline) return h + '<p class="sub" style="margin:0">Fotos erst wieder mit Netz.</p></div>';
  if(m === undefined || m === "laedt") return h + '<p class="sub" style="margin:0">lädt…</p></div>';
  if(m === "fehler") return h + '<p class="sub" style="margin:0">Fotos konnten nicht geladen werden.</p></div>';
  if(!m.bereit) return h + '<p class="sub" style="margin:0">Der Foto-Speicher ist hier noch nicht eingerichtet.</p></div>';
  h += n ? mBilder(fotos, ziel, id) : '<p class="sub" style="margin:0 0 8px">Noch keine Fotos.</p>';
  const fremd = ziel === "rad" && rad(id) && rad(id).leihe && rad(id).leihe.richtung === "geliehen";   // geliehen: nur ansehen (ab 22.3.0)
  if(darf("arbeiten") && !fremd){
    if(n >= max) h += '<p class="sub" style="margin:8px 0 0">Höchstens ' + max + ' Fotos — für ein neues erst eins löschen.</p>';
    else h += '<label class="btn small" style="margin-top:8px">+ Foto<input type="file" accept="image/*" multiple hidden data-c="mFoto" data-x="' + esc(ziel + "|" + id) + '"></label>';
  }
  return h + '</div>';
}
/** Nur Vorschaubilder, wenn es welche gibt (Sportler-Ansicht) */
function mVorschau(ziel, id){
  const m = mCache[mSchluessel(ziel, id)];
  if(m === undefined && !offline) setTimeout(() => mLaden(ziel, id), 0);
  return m && m.fotos && m.fotos.length ? '<div style="margin-top:10px">' + mBilder(m.fotos, ziel, id) + '</div>' : '';
}

/** Karte „Übergaben“ (Werkstatt und Geschäftsstelle) */
function uebKarte(ziel, id){
  if(!darf("arbeiten") && rolle() !== "geschaeftsstelle") return "";
  const k = mSchluessel(ziel, id), l = uebCache[k];
  if(l === undefined && !offline) setTimeout(() => uebLaden(ziel, id), 0);
  let h = '<div class="card"><span class="lbl">Übergaben</span>';
  if(offline) h += '<p class="sub" style="margin:0">Übergaben erst wieder mit Netz.</p>';
  else if(l === undefined || l === "laedt") h += '<p class="sub" style="margin:0">lädt…</p>';
  else if(l === "fehler") h += '<p class="sub" style="margin:0">Übergaben konnten nicht geladen werden.</p>';
  else if(!l.length) h += '<p class="sub" style="margin:0 0 8px">Noch keine Übergabe festgehalten.</p>';
  else {
    h += '<div class="liste">';
    l.slice(0, 5).forEach(u => h += '<button class="wahl-zeile" data-a="uebZeigen" data-x="' + esc(ziel + "|" + id + "|" + u.id) + '">' +
      '<strong>' + (u.art === "ausgabe" ? "Ausgabe" : "Rücknahme") + '</strong> ' + esc(deLang(u.zeit)) + (u.sportler ? ' · ' + esc(u.sportler) : '') +
      (ziel === "stueck" && u.rad_id ? ' <span class="sub">· mit ' + esc(rad(u.rad_id) ? radAnzeige(rad(u.rad_id)) : u.rad_id) + '</span>' : '') +
      ' <span class="chip ' + (UEB_CHIP[u.zustand] || "grau") + '">' + esc(UEB_ZUSTAND[u.zustand] || u.zustand || "") + '</span>' +
      (u.fotos && u.fotos.length ? ' <span class="sub">· ' + u.fotos.length + (u.fotos.length === 1 ? ' Foto' : ' Fotos') + '</span>' : '') + '</button>');
    h += '</div>';
  }
  const fremd = ziel === "rad" && rad(id) && rad(id).leihe && rad(id).leihe.richtung === "geliehen";
  // Mit diesem Rad ausgegebene Teile, die noch nicht zurück sind (ab 22.6.0)
  if(ziel === "rad") draussenAmRad(id).forEach(d => {
    h += '<div class="row wrapr" style="gap:8px;margin-top:8px"><span class="chip warn">noch nicht zurück: ' + esc(stueckText(d.nummer)) + ' · bei ' + esc(draussenWer(d)) + '</span>' +
         (darf("arbeiten") && !offline && !fremd ? '<button class="btn small" data-a="uebNeu" data-x="' + esc("rueckgabe|stueck|" + d.nummer) + '">Rücknahme</button>' : '') + '</div>';
  });
  if(darf("arbeiten") && !offline && !fremd)
    h += '<div class="row wrapr" style="gap:8px;margin-top:8px"><button class="btn small" data-a="uebNeu" data-x="' + esc("ausgabe|" + ziel + "|" + id) + '">Ausgabe festhalten</button>' +
         '<button class="btn small" data-a="uebNeu" data-x="' + esc("rueckgabe|" + ziel + "|" + id) + '">Rücknahme festhalten</button></div>';
  return h + '</div>';
}

/* ---------- Teile „noch draußen“ (ab 22.6.0) ----------
   Ein Teil ist draußen, wenn das letzte Übergabeprotokoll, in dem es vorkommt
   (selbst oder als mitgegebenes Teil), eine Ausgabe ist. Die Liste liefert
   app_daten (teile_draussen). */
function draussen(nr){ return ((DB && DB.draussen) || []).find(d => d.nummer === nr) || null; }
function draussenWer(d){ return d.partner ? "Partner " + d.partner : d.sportler || "ausgegeben"; }
function draussenHinweis(nr){
  const d = draussen(nr); if(!d) return "";
  return '<div class="row wrapr" style="gap:8px;margin:0 0 8px"><span class="chip warn">laut Übergabe noch bei ' + esc(draussenWer(d)) + ' · seit ' + esc(deLang(d.seit)) + '</span>' +
         (darf("arbeiten") && !offline ? '<button class="btn small" data-a="uebNeu" data-x="' + esc("rueckgabe|stueck|" + nr) + '">Rücknahme festhalten</button>' : '') + '</div>';
}
/** Teile, die mit diesem Rad ausgegeben wurden und noch nicht zurück sind */
function draussenAmRad(radId){ return ((DB && DB.draussen) || []).filter(d => d.rad_id === radId); }

/** Verlauf eines Einzelstücks: Änderungen und Tickets (stueck_verlauf) */
let stVerlaufCache = {};
async function stVerlaufLaden(nr){
  if(stVerlaufCache[nr] === "laedt") return;
  stVerlaufCache[nr] = "laedt";
  try{ stVerlaufCache[nr] = await rpc("stueck_verlauf", { p_nummer:nr }) || []; }catch(e){ stVerlaufCache[nr] = "fehler"; }
  mAuffrischen();
}
const ST_FELDER = { ort:"Ort", rad_id:"Rad", zustand:"Zustand", sportler_id:"Sportler", typ:"Typ", marke:"Marke", detail:"Detail", notiz:"Notiz",
                    seriennummer:"Seriennummer", kaufdatum:"Kaufdatum", wert:"Wert", nummer:"Nummer" };
function stVerlaufWert(k, v){
  if(v === null || v === undefined || v === "") return "–";
  if(k === "rad_id"){ const r = rad(v); return r ? radAnzeige(r) : v; }
  if(k === "sportler_id") return sportlerName(Number(v)) || v;
  return String(v);
}
function stVerlaufKarte(nr){
  const v = stVerlaufCache[nr];
  if(v === undefined && !offline) setTimeout(() => stVerlaufLaden(nr), 0);
  let h = '<div class="card"><span class="lbl">Verlauf</span>';
  if(offline) return h + '<p class="sub" style="margin:0">Verlauf erst wieder mit Netz.</p></div>';
  if(v === undefined || v === "laedt") return h + '<p class="sub" style="margin:0">lädt…</p></div>';
  if(v === "fehler") return h + '<p class="sub" style="margin:0">Verlauf konnte nicht geladen werden.</p></div>';
  if(!v.length) return h + '<p class="sub" style="margin:0">Noch nichts.</p></div>';
  h += '<div class="liste">';
  v.slice(0, 25).forEach(e => {
    let t;
    if(e.art === "ticket") t = '<strong>' + tnr(e.id) + '</strong> ' + esc(e.problem) + ' <span class="sub">· ' + esc({ erledigt:"erledigt", storniert:"storniert", offen:"offen", angenommen:"in Arbeit" }[e.status] || e.status) + '</span>';
    else if(e.aktion === "anlegen") t = '<strong>angelegt</strong>';
    else if(e.aktion === "loeschen") t = '<strong>gelöscht</strong>';
    else t = Object.keys(e.nachher || {}).filter(k => ST_FELDER[k]).map(k => esc(ST_FELDER[k]) + ': ' + esc(stVerlaufWert(k, (e.vorher || {})[k])) + ' → ' + esc(stVerlaufWert(k, e.nachher[k]))).join("<br>") || 'geändert';
    h += '<div class="eintrag"><div class="txt">' + t + '<br><span class="sub">' + esc(zeitKurz(e.zeit)) + (e.wer ? ' · ' + esc(e.wer) : '') + '</span></div></div>';
  });
  return h + '</div></div>';
}

/* ---------- Fenster (Einzelstück, Foto groß, Protokoll) ---------- */
function mZielText(ziel, id){
  if(ziel === "rad"){ const r = rad(id); return r ? r.bezeichnung + " (" + r.id + ")" : id; }
  return stueckText(id);
}
function mZielSportler(ziel, id){
  if(ziel === "rad"){ const r = rad(id); return r && r.fahrer_id ? sportlerName(r.fahrer_id) : ""; }
  const s = stueckNr(id); return s ? stueckSportlerName(s) : "";
}
/** art: "stueck" (Fotos + Übergaben eines Teils) | "foto" (groß) | "ueb" (ein Protokoll).
    extra: bei "foto" die Foto-Angabe (ziel|id|fotoId bzw. ziel|id|uebId|fotoId), bei "ueb" ziel|id|uebId. */
function mModalZeichnen(art, ziel, id, extra){
  const box = $("mModal");
  extra = extra !== undefined ? extra : (box ? box.dataset.extra : "");
  let h = '<div id="mModal" data-art="' + esc(art) + '" data-ziel="' + esc(ziel) + '" data-id="' + esc(id) + '" data-extra="' + esc(extra || "") + '">';
  if(art === "stueck"){
    h += '<h3>' + esc(stueckText(id)) + '</h3>' + draussenHinweis(id) + mKarte("stueck", id) + uebKarte("stueck", id) + stVerlaufKarte(id) + '<button class="btn voll" data-a="modalZu">Schließen</button>';
  } else if(art === "foto"){
    const quelle = ziel === "uebergabe" ? uebFotosVon(extra) : ((mCache[mSchluessel(ziel, id)] || {}).fotos || []);
    const fid = String(extra).split("|").pop(), f = quelle.find(x => String(x.id) === fid);
    if(!f) return modalZu();
    const loeschbar = ziel === "uebergabe" ? !!(uebProtokoll(extra) || {}).eigenes : darf("arbeiten");
    h += '<img class="fotogross" src="' + esc(f.bild) + '" alt="Foto">' +
         '<p class="sub" style="margin:6px 0 0">' + esc(zeitKurz(f.angelegt)) + (f.von ? ' · ' + esc(f.von) : '') + '</p>' +
         '<div class="row" style="gap:8px;margin-top:10px"><button class="btn" data-a="mZurueck">Schließen</button><span class="sp"></span>' +
         (loeschbar && !offline ? '<button class="btn small" data-a="mLoeschen" data-x="' + esc(ziel + "|" + f.id) + '">Foto löschen</button>' : '') + '</div>';
  } else if(art === "ueb"){
    const u = uebProtokoll(extra);
    if(!u) return modalZu();
    h += '<h3>' + (u.art === "ausgabe" ? "Ausgabe" : "Rücknahme") + ' · ' + esc(mZielText(ziel, id)) + '</h3>' +
         '<p class="sub" style="margin-top:-6px">' + esc(zeitKurz(u.zeit)) + (u.sportler ? ' · ' + esc(u.sportler) : '') + (u.von ? ' · festgehalten von ' + esc(u.von) : '') + '</p>' +
         '<p><span class="chip ' + (UEB_CHIP[u.zustand] || "grau") + '">' + esc(UEB_ZUSTAND[u.zustand] || u.zustand || "") + '</span></p>';
    if(u.notiz) h += '<p style="white-space:pre-wrap;overflow-wrap:anywhere">' + esc(u.notiz) + '</p>';
    if(ziel === "stueck" && u.rad_id) h += '<p class="sub">' + (u.art === "ausgabe" ? "Mitgegeben" : "Zurückbekommen") + ' mit ' + esc(rad(u.rad_id) ? radAnzeige(rad(u.rad_id)) + " (" + u.rad_id + ")" : u.rad_id) + '</p>';
    if(u.fotos && u.fotos.length) h += mBilder(u.fotos, "uebergabe", ziel + "|" + id + "|" + u.id);
    if(u.eigenes && !offline && (u.fotos || []).length < M_MAX.uebergabe)
      h += '<label class="btn small" style="margin-top:8px">+ Foto<input type="file" accept="image/*" multiple hidden data-c="mFoto" data-x="' + esc("uebergabe|" + u.id) + '"></label>';
    if(darf("arbeiten") && !offline)
      h += '<div class="feld" style="margin-top:12px"><span class="lbl">Ergänzen (das Protokoll selbst bleibt unverändert)</span><textarea id="uebZusatz" rows="2"></textarea></div>' +
           '<button class="btn small" data-a="uebErgaenzen" data-x="' + u.id + '">Ergänzung speichern</button>';
    h += '<button class="btn voll" style="margin-top:12px" data-a="mZurueck">Schließen</button>';
  }
  h += '</div>';
  if(box && modalOffen()) $("modal").querySelector(".sheet").innerHTML = h;
  else modal(h);
}
/** extra = "ziel|id|uebId" → Protokoll aus dem Zwischenspeicher */
function uebProtokoll(extra){
  const p = String(extra || "").split("|");
  const l = uebCache[mSchluessel(p[0], p[1])];
  return Array.isArray(l) ? l.find(u => String(u.id) === p[2]) || null : null;
}
function uebFotosVon(extra){
  const p = String(extra || "").split("|"), u = uebProtokoll(p.slice(0, 3).join("|"));
  return u ? u.fotos || [] : [];
}

/* ---------- Formular „Übergabe festhalten“ ---------- */
function uebForm(art, ziel, id){
  uebEntwurf = { art, ziel, id, dateien:[], leihe:uebLeihe };   // leihe: Übergabe an einen Partner (ab 22.3.0, js/partner.js)
  uebLeihe = null;
  const lr = uebEntwurf.leihe && ziel === "rad" && rad(id) ? rad(id).leihe : null;
  const sp = lr ? lr.partner_name : mZielSportler(ziel, id);
  let h = '<h3>' + (art === "ausgabe" ? "Ausgabe" + (sp ? " an " + esc(sp) : "") : "Rücknahme" + (sp ? " von " + esc(sp) : "")) + '</h3>' +
          '<p class="sub" style="margin-top:-6px">' + esc(mZielText(ziel, id)) + '</p>';
  // Bei der Rücknahme: letzte Ausgabe zum Vergleich daneben
  const l = uebCache[mSchluessel(ziel, id)], letzte = Array.isArray(l) ? l.find(u => u.art === "ausgabe") : null;
  if(art === "rueckgabe" && letzte){
    h += '<div class="card" style="background:#F6F4F0"><span class="lbl">Letzte Ausgabe · ' + esc(deLang(letzte.zeit)) + '</span>' +
         '<span class="chip ' + (UEB_CHIP[letzte.zustand] || "grau") + '">' + esc(UEB_ZUSTAND[letzte.zustand] || "") + '</span>' +
         (letzte.notiz ? '<p class="sub" style="white-space:pre-wrap;margin:6px 0 0">' + esc(letzte.notiz) + '</p>' : '') +
         (letzte.fotos && letzte.fotos.length ? '<div style="margin-top:8px">' + mBilder(letzte.fotos, "uebergabe", ziel + "|" + id + "|" + letzte.id).replace(/data-a="mZeigen"/g, 'data-a="uebVergleich"') + '</div>' : '') + '</div>';
  }
  h += '<div class="feld"><span class="lbl">Zustand</span><div class="row wrapr" style="gap:6px">' +
       Object.keys(UEB_ZUSTAND).map(z => '<label class="chip grau" style="cursor:pointer"><input type="radio" name="uebZustand" value="' + z + '"' + (z === "ok" ? " checked" : "") + '> ' + esc(UEB_ZUSTAND[z]) + '</label>').join("") + '</div></div>';
  h += '<div class="feld"><span class="lbl">Notiz</span><textarea id="uebNotiz" rows="3" placeholder="z. B. Kratzer am Oberrohr, Luftdruck geprüft"></textarea></div>';
  if(ziel === "rad"){
    const r = rad(id), drauss = art === "rueckgabe" ? draussenAmRad(id).map(d => stueckNr(d.nummer)).filter(Boolean) : [];
    const ohne = s => !drauss.some(x => x.nummer === s.nummer);
    const am = stueckAm(id).filter(ohne);
    const zubehoer = r && r.fahrer_id ? (DB.stueck || []).filter(s => s.sportler_id === r.fahrer_id && s.ort !== "ausgemustert").filter(ohne) : [];
    const frei = (DB.stueck || []).filter(s => !s.rad_id && !s.sportler_id && s.ort !== "ausgemustert" && s.ort !== "am Rad").filter(ohne);
    if(am.length || zubehoer.length || frei.length || drauss.length){
      h += '<div class="feld"><span class="lbl">' + (art === "ausgabe" ? "Mitgegeben" : "Zurückbekommen") + '</span>' +
           (drauss.length ? '<p class="sub" style="margin:0 0 6px">Bei der Ausgabe mitgegeben: bitte anhaken, was zurück ist. Der Rest bleibt als „noch draußen“ vermerkt.</p>' : '') +
           '<div class="wahl-liste" style="max-height:220px;overflow:auto">';
      drauss.forEach(s => h += '<label class="wahl-zeile" style="background:#FFF8EC"><input type="checkbox" class="uebTeil" value="' + esc(s.nummer) + '"' + (s.rad_id === id ? ' checked' : '') + '> <strong>' + esc(s.nummer) + '</strong> ' + esc(s.typ) + (s.marke ? ' · ' + esc(s.marke) : '') + ' <span class="sub">· mitgegeben</span></label>');
      am.concat(zubehoer).forEach(s => h += '<label class="wahl-zeile"><input type="checkbox" class="uebTeil" value="' + esc(s.nummer) + '" checked> <strong>' + esc(s.nummer) + '</strong> ' + esc(s.typ) + (s.marke ? ' · ' + esc(s.marke) : '') + '</label>');
      frei.forEach(s => h += '<label class="wahl-zeile"><input type="checkbox" class="uebTeil" value="' + esc(s.nummer) + '"> <strong>' + esc(s.nummer) + '</strong> ' + esc(s.typ) + (s.marke ? ' · ' + esc(s.marke) : '') + ' <span class="sub">· ' + esc(s.ort) + '</span></label>');
      h += '</div></div>';
    }
  }
  const bereit = (mCache[mSchluessel(ziel, id)] || {}).bereit;
  if(bereit) h += '<div class="feld"><span class="lbl">Fotos (bis ' + M_MAX.uebergabe + ')</span><label class="btn small">+ Fotos wählen<input type="file" accept="image/*" multiple hidden data-c="uebFotos"></label> <span class="sub" id="uebFotoZahl"></span></div>';
  h += '<p class="sub">Das Protokoll lässt sich danach nicht mehr ändern, nur ergänzen.</p>' +
       '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="uebSpeichern">Speichern</button></div>';
  modal(h);
}

/* ---------- Hochladen ---------- */
function mBlob(img, max, q){
  const f = Math.min(1, max / Math.max(img.naturalWidth, img.naturalHeight));
  const c = document.createElement("canvas");
  c.width = Math.max(1, Math.round(img.naturalWidth * f)); c.height = Math.max(1, Math.round(img.naturalHeight * f));
  c.getContext("2d").drawImage(img, 0, 0, c.width, c.height);
  return new Promise((ok, nein) => c.toBlob(b => b ? ok({ blob:b, w:c.width, h:c.height }) : nein(new Error("Foto konnte nicht verkleinert werden")), "image/jpeg", q));
}
async function mPut(url, blob){
  let r;
  try{ r = await fetch(url, { method:"PUT", headers:{ "Content-Type":"image/jpeg" }, body:blob }); }
  catch(e){ throw new Error("Foto-Speicher nicht erreichbar – bitte später noch einmal."); }
  if(!r.ok) throw new Error("Foto-Speicher: HTTP " + r.status);
}
/** Eine Datei verkleinern und hochladen (zwei Dateien: Bild und Vorschau) */
async function mHochladen(ziel, id, datei){
  const img = await bildLaden(datei);
  const bild = await mBlob(img, M_BILD_MAX, M_BILD_Q), vor = await mBlob(img, M_VORSCHAU_MAX, M_VORSCHAU_Q);
  const z = await rpc("foto_anlegen", { p_ziel:ziel, p_id:String(id), p_breite:bild.w, p_hoehe:bild.h });
  await mPut(z.bild, bild.blob);
  await mPut(z.vorschau, vor.blob);
  await rpc("foto_fertig", { p_id:z.id, p_bytes:bild.blob.size + vor.blob.size });
}
let mLaeuft = false;
async function mHochladenListe(ziel, id, dateien){
  if(offline){ toast("Offline — Fotos erst wieder mit Netz.", true); return 0; }
  if(mLaeuft){ toast("Moment — es wird noch hochgeladen.", true); return 0; }
  mLaeuft = true; sperren(true);
  let n = 0;
  try{
    for(const d of dateien){ await mHochladen(ziel, id, d); n++; }
  }catch(e){ toast(e.message + (n ? " (" + n + " gespeichert)" : ""), true); }
  finally{ mLaeuft = false; sperren(false); }
  return n;
}

/* ---------- Aktionen ---------- */
Object.assign(A, {
  stueckMedien: x => mModalZeichnen("stueck", "stueck", x, ""),
  mZeigen: x => {
    const p = x.split("|");   // ziel|id|fotoId bzw. uebergabe|ziel|id|uebId|fotoId
    if(p[0] === "uebergabe") return mModalZeichnen("foto", "uebergabe", p[2], p.slice(1).join("|"));   // uebergabe|ziel|id|uebId|fotoId
    const vorher = $("mModal") ? { art:$("mModal").dataset.art, ziel:$("mModal").dataset.ziel, id:$("mModal").dataset.id } : null;
    mZurueckZu = vorher;
    mModalZeichnen("foto", p[0], p[1], x);
  },
  uebVergleich: x => { const p = x.split("|"); window.open(uebFotosVon(p.slice(1).join("|")).find(f => String(f.id) === p[4]).bild, "_blank", "noopener"); },
  mZurueck: () => {
    const b = $("mModal"), z = mZurueckZu; mZurueckZu = null;
    if(b && b.dataset.art === "foto" && b.dataset.ziel === "uebergabe"){ const p = b.dataset.extra.split("|"); return mModalZeichnen("ueb", p[0], p[1], p.slice(0, 3).join("|")); }
    if(z && z.art === "stueck") return mModalZeichnen("stueck", "stueck", z.id, "");
    modalZu();
  },
  mLoeschen: async x => {
    const p = x.split("|"), fid = Number(p[1]);   // ziel|fotoId
    if(!confirm("Foto wirklich löschen?")) return;
    const b = $("mModal"), ex = b ? b.dataset.extra.split("|") : [];
    try{ await rpc("foto_loeschen", { p_id:fid }); }
    catch(e){ toast(e.message, true); return; }
    toast("Foto gelöscht");
    if(p[0] === "uebergabe"){ delete uebCache[mSchluessel(ex[0], ex[1])]; return mZurueckNachUeb(ex); }
    delete mCache[mSchluessel(ex[0], ex[1])];
    A.mZurueck();
    mAuffrischen();
  },
  uebNeu: async x => {
    const p = x.split("|"), ziel = p[1], id = p.slice(2).join("|");
    // Für den Vergleich bei der Rücknahme die Protokolle laden, falls noch nicht da
    if(!Array.isArray(uebCache[mSchluessel(ziel, id)]) || mCache[mSchluessel(ziel, id)] === undefined){
      try{
        uebCache[mSchluessel(ziel, id)] = await rpc("uebergaben", { p_rad:ziel === "rad" ? id : null, p_stueck:ziel === "stueck" ? id : null }) || [];
        if(!mCache[mSchluessel(ziel, id)] || mCache[mSchluessel(ziel, id)] === "laedt") mCache[mSchluessel(ziel, id)] = await rpc("medien", { p_ziel:ziel, p_id:id });
      }catch(e){}
    }
    uebForm(p[0], ziel, id);
  },
  uebZeigen: x => { const p = x.split("|"); mModalZeichnen("ueb", p[0], p[1], x); },
  uebSpeichern: async () => {
    const e = uebEntwurf; if(!e) return;
    const zust = (document.querySelector('input[name="uebZustand"]:checked') || {}).value;
    const teile = Array.from(document.querySelectorAll(".uebTeil:checked")).map(c => c.value);
    const notiz = ($("uebNotiz") || {}).value || "";
    if(offline){ toast("Offline — Übergaben erst wieder mit Netz.", true); return; }
    let uid;
    try{
      sperren(true);
      uid = await rpc("uebergabe_anlegen", { p_art:e.art, p_rad:e.ziel === "rad" ? e.id : null, p_stueck:e.ziel === "stueck" ? e.id : null,
                                             p_zustand:zust, p_notiz:notiz, p_teile:teile, p_leihe:e.leihe || null });
      if(!uid) throw new Error("Übergabe wurde nicht gespeichert – bitte noch einmal.");
    }catch(err){ toast(err.message, true); return; }
    finally{ sperren(false); }
    const n = e.dateien.length ? await mHochladenListe("uebergabe", uid, e.dateien.slice(0, M_MAX.uebergabe)) : 0;
    uebEntwurf = null;
    delete uebCache[mSchluessel(e.ziel, e.id)];
    modalZu();
    toast((e.art === "ausgabe" ? "Ausgabe" : "Rücknahme") + " festgehalten" + (n ? " · " + n + (n === 1 ? " Foto" : " Fotos") : ""));
    delete stVerlaufCache[e.id];
    (e.teile || teile).forEach(nr => { delete uebCache[mSchluessel("stueck", nr)]; delete stVerlaufCache[nr]; });
    frischLaden();   // Liste „noch draußen“ (ab 22.6.0)
    if(e.ziel === "stueck") return mModalZeichnen("stueck", "stueck", e.id, "");
  },
  uebErgaenzen: async x => {
    const t = ($("uebZusatz") || {}).value || "";
    if(!t.trim()){ toast("Bitte einen Text eingeben.", true); return; }
    const b = $("mModal"), ex = b ? b.dataset.extra : "", q = ex.split("|");
    try{
      await rpc("uebergabe_ergaenzen", { p_id:Number(x), p_text:t });
      delete uebCache[mSchluessel(q[0], q[1])];
      toast("Ergänzung gespeichert");
      mZurueckNachUeb(q);
    }catch(e){ toast(e.message, true); }
  },
  uebUeberspringen: () => modalZu()
});
/** Nach einer Änderung am Protokoll: neu laden und das Protokoll wieder zeigen */
async function mZurueckNachUeb(q){
  try{ uebCache[mSchluessel(q[0], q[1])] = await rpc("uebergaben", { p_rad:q[0] === "rad" ? q[1] : null, p_stueck:q[0] === "stueck" ? q[1] : null }) || []; }
  catch(e){ uebCache[mSchluessel(q[0], q[1])] = "fehler"; }
  mModalZeichnen("ueb", q[0], q[1], q.slice(0, 3).join("|"));
}

Object.assign(C, {
  mFoto: async (v, x, el) => {
    const dateien = Array.from(el.files || []); el.value = "";
    if(!dateien.length) return;
    const p = x.split("|"), ziel = p[0], id = p.slice(1).join("|");
    let frei;
    if(ziel === "uebergabe"){
      const b = $("mModal"), u = b ? uebProtokoll(b.dataset.extra) : null;
      frei = M_MAX.uebergabe - (u && u.fotos ? u.fotos.length : 0);
    } else {
      const m = mCache[mSchluessel(ziel, id)];
      frei = M_MAX[ziel] - (m && m.fotos ? m.fotos.length : 0);
    }
    if(dateien.length > frei){
      toast(frei > 0 ? "Höchstens " + M_MAX[ziel] + " Fotos — es werden nur " + frei + " gespeichert." : "Es sind schon " + M_MAX[ziel] + " Fotos da.", true);
      dateien.splice(Math.max(frei, 0));
      if(!dateien.length) return;
    }
    const n = await mHochladenListe(ziel, id, dateien);
    if(!n) return;
    toast(n + (n === 1 ? " Foto" : " Fotos") + " gespeichert");
    if(ziel === "uebergabe"){ const q = $("mModal").dataset.extra.split("|"); delete uebCache[mSchluessel(q[0], q[1])]; return mZurueckNachUeb(q); }
    delete mCache[mSchluessel(ziel, id)];
    mAuffrischen();
  },
  uebFotos: (v, x, el) => {
    if(!uebEntwurf) return;
    const d = Array.from(el.files || []); el.value = "";
    uebEntwurf.dateien = uebEntwurf.dateien.concat(d).slice(0, M_MAX.uebergabe);
    const z = $("uebFotoZahl"); if(z) z.textContent = uebEntwurf.dateien.length + (uebEntwurf.dateien.length === 1 ? " Foto gewählt" : " Fotos gewählt");
  }
});

/* Lagerort „beim Sportler“: Übergabe festhalten? (Rücknahme beim Zurückstellen) */
(function(){
  const alt = C.radOrt;
  C.radOrt = async (v, x) => {
    const vorher = (rad(x) || {}).ort || "";
    await alt(v, x);
    const jetzt = (rad(x) || {}).ort || "";
    if(!darf("arbeiten") || offline || jetzt === vorher || modalOffen()) return;
    let art = null;
    if(jetzt === BEIM_SPORTLER) art = "ausgabe";
    else if(vorher === BEIM_SPORTLER) art = "rueckgabe";
    if(!art) return;
    modal('<h3>' + (art === "ausgabe" ? "Übergabe festhalten?" : "Rücknahme festhalten?") + '</h3>' +
          '<p class="sub">Zustand, Notiz und Fotos zu ' + esc(mZielText("rad", x)) + ' festhalten. Das ist freiwillig.</p>' +
          '<div class="row" style="gap:8px"><button class="btn" data-a="uebUeberspringen">Überspringen</button><span class="sp"></span>' +
          '<button class="btn primary" data-a="uebNeu" data-x="' + esc(art + "|rad|" + x) + '">Festhalten</button></div>');
  };
})();
