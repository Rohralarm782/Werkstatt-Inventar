/* js/etiketten.js — Etiketten: Vorlagen, QR-Codes/Barcodes, Druck.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

/* ===============================================================
   Etiketten — Vorlagen (rechteckig/rund, A4-Bogen oder Einzeletikett),
   eigene Vorlagen nach den Maßen auf der Packung, Testseite mit Umrissen,
   und eine Druckliste zum Sammeln, damit Bögen voll werden.
   QR-Codes erzeugt das eingebaute ZXing; Barcodes (Code 128) erzeugt
   barcode128() unten selbst — nichts wird nachgeladen.
   ===============================================================*/
// Maße in mm. seite: "A4" (Bogen, Raster sp × ze) oder "einzeln" (ein Etikett je Seite, z. B. Etikettendrucker)
// titel/info (ab 21.14.0): verständliche Namen im Etiketten-Assistenten; name bleibt die technische Angabe
const ETIKETT_VORLAGEN = [
  { id:"a4_70x37",  name:"A4 · 3 × 8 · 70 × 37 mm",            form:"rechteck", seite:"A4", b:70,   h:37,   sp:3, ze:8, ro:0,     li:0,    ah:0,   av:0,
    titel:"A4-Bogen mit 24 Etiketten", info:"70 × 37 mm, randlos (3 × 8) · Regale, Räder, Teile" },
  { id:"a4_63x38",  name:"A4 · 3 × 7 · 63,5 × 38,1 mm",        form:"rechteck", seite:"A4", b:63.5, h:38.1, sp:3, ze:7, ro:15.15, li:7.25, ah:2.5, av:0,
    titel:"A4-Bogen mit 21 Etiketten", info:"63,5 × 38,1 mm, mit Rand (3 × 7) · Regale, Räder, Teile" },
  { id:"rolle_62x29", name:"Etikettendrucker · 62 × 29 mm",     form:"rechteck", seite:"einzeln", b:62, h:29,
    titel:"Etikettendrucker", info:"62 × 29 mm, ein Etikett nach dem anderen" },
  // Lagerkästen (ab 21.9.0): Endlosband 15 mm, einheitlich 75 mm lang (passt auf breite und schmale Kästen); Code links, Bezeichnung rechts
  // band: Endlosband — „als Bild“ setzt alle Etiketten hintereinander auf ein Bild mit Schnittstrichen (ab 21.10.0)
  { id:"band15_75",  name:"Lagerkasten · Band 15 mm · 75 × 15 mm", form:"rechteck", seite:"einzeln", b:75, h:15, band:true,
    titel:"Schmales Band für Lagerkästen", info:"15 mm hoch, je Etikett 75 mm · Code links, Name rechts" },
  // Für die Klarsichttaschen an den Laufradtaschen: normales Papier, per Hand schneiden (siehe taschen… unten)
  { id:"a4_tasche_80x53", name:"Laufradtaschen-Tag · A4 · 2 × 5 · 80 × 53 mm", form:"rechteck", seite:"A4", b:80, h:53, sp:2, ze:5, ro:10, li:25, ah:0, av:3, tasche:true,
    titel:"Anhänger für Laufradtaschen", info:"normales A4-Papier, 10 je Blatt, ausschneiden · für die Klarsichttasche" }
];
function eigeneVorlagen(){ try{ return JSON.parse(localStorage.getItem("wEtikettVorlagen") || "[]"); }catch(e){ return []; } }
function eigeneSpeichern(l){ localStorage.setItem("wEtikettVorlagen", JSON.stringify(l)); }
function alleVorlagen(){ return ETIKETT_VORLAGEN.concat(eigeneVorlagen()); }
function vorlage(id){ return alleVorlagen().find(v => v.id === id) || ETIKETT_VORLAGEN[0]; }
function vorlageText(v){
  return (v.titel || v.name) + (v.eigen ? " (eigene)" : "");
}
/** Zweite Zeile im Assistenten: Maße und wofür. */
function vorlageInfo(v){
  if(v.info) return v.info;
  return (v.form === "rund" ? "rund Ø " + v.b : v.b + " × " + v.h) + " mm · " + (v.seite === "A4" ? "A4-Bogen " + v.sp + " × " + v.ze : "einzeln / Rolle") + " · eigene Art";
}
function felderJeSeite(v){ return v.seite === "A4" ? v.sp * v.ze : 1; }
/** Band-Vorlage für Längenangaben: die auf dem Gerät gewählte, wenn sie ein Band ist, sonst die Lagerkasten-Vorlage. */
function bandVorlage(){ const v = vorlage(localStorage.getItem("wEtikettVorlage") || ""); return v.band ? v : ETIKETT_VORLAGEN.find(x => x.band); }
/** Länge in mm lesbar: „450 mm“ bzw. „1,35 m“. */
function laengeText(mm){ return mm < 1000 ? Math.round(mm) + " mm" : (mm / 1000).toFixed(2).replace(".", ",") + " m"; }
/** „6 × 75 mm = 450 mm“ — Gesamtlänge von n Etiketten auf dem Band. */
function bandLaengeText(v, n){ return n + " × " + String(v.b).replace(".", ",") + " mm = " + laengeText(n * Number(v.b)); }

let etikettAuftrag = null, etikettQuelle = null;
function appUrl(){ return location.origin + location.pathname; }
function radQrText(id){ return appUrl() + "?rad=" + encodeURIComponent(id); }
function etikettStueck(s){ return { typ:"stueck", id:s.nummer, qr:s.uid || s.nummer, bc:s.nummer, titel:s.nummer, zeile:s.typ + (s.marke ? " · " + s.marke : ""), art:s.typ, marke:s.marke || "",
                                     name:kurzName(stueckSportlerName(s)) }; }
function etikettArtikel(a){ return { typ:"artikel", id:a.code, qr:a.code, bc:a.code, titel:a.code, zeile:a.name }; }
function etikettRad(r){ return { typ:"rad", id:r.id, qr:radQrText(r.uid || r.id), bc:r.id, titel:r.id, zeile:r.bezeichnung, fuss:"Problem? Scannen → Ticket", name:r.fahrer ? kurzName(r.fahrer) : "" }; }
/** Eintrag der Druckliste → Etikett mit aktuellen Daten (oder null, wenn es das nicht mehr gibt). */
function etikettAus(e){
  if(e.typ === "stueck"){ const s = stueckNr(e.id); return s ? etikettStueck(s) : null; }
  if(e.typ === "artikel"){ const a = artikel(e.id); return a ? etikettArtikel(a) : null; }
  if(e.typ === "rad"){ const r = rad(e.id); return r ? etikettRad(r) : null; }
  return null;
}

/* ---- Druckliste: sammeln, später zusammen drucken (liegt auf dem Gerät) ---- */
function druckliste(){ try{ return JSON.parse(localStorage.getItem("wDruckliste") || "[]"); }catch(e){ return []; } }
function drucklisteSpeichern(l){ localStorage.setItem("wDruckliste", JSON.stringify(l)); }
function drucklisteAnzahl(){ return druckliste().reduce((m, e) => m + (e.n || 1), 0); }
function aufDruckliste(items, n){
  const l = druckliste();
  items.forEach(it => {
    const da = l.find(e => e.typ === it.typ && e.id === it.id);
    if(da) da.n = Math.max(da.n || 1, n || 1); else l.push({ typ:it.typ, id:it.id, n:n || 1 });
  });
  drucklisteSpeichern(l);
  return l;
}

/* Etiketten-Assistent (ab 21.14.0): 1. Worauf wird gedruckt? (Etiketten-Art mit
   verständlichem Namen)  2. Was steht drauf, wie viele, ab welchem Feld → Drucken.
   Ist auf dem Gerät schon eine Art gewählt, startet er gleich bei Schritt 2 („ändern“ führt zurück). */
let etikettTitel = "", etikettKopien = false;
function etikettDialog(items, titel, mitKopien, quelle, schritt){
  if(!items.length) return;
  etikettAuftrag = items; etikettQuelle = quelle || null; etikettTitel = titel || "Etiketten drucken"; etikettKopien = !!mitKopien;
  const gemerkt = localStorage.getItem("wEtikettVorlage");
  if(schritt === 1 || (!schritt && !(gemerkt && alleVorlagen().some(v => v.id === gemerkt)))) return etikettSchritt1();
  etikettSchritt2();
}
function etikettKopf(schritt){
  const items = etikettAuftrag;
  return '<h3>' + esc(etikettTitel) + '</h3><p class="sub" style="margin-top:-6px">Schritt ' + schritt + ' von 2 · ' + items.length + ' Etikett' + (items.length === 1 ? '' : 'en') + ': ' +
         esc(items.slice(0, 6).map(x => x.titel).join(", ") + (items.length > 6 ? " …" : "")) + '</p>';
}
function etikettSchritt1(){
  const gemerkt = localStorage.getItem("wEtikettVorlage");
  let h = etikettKopf(1) + '<span class="lbl">Worauf druckst du?</span><div class="etartliste">';
  alleVorlagen().forEach(v => {
    h += '<button class="etart" data-a="etArt" data-x="' + esc(v.id) + '"' + (v.id === gemerkt ? ' aria-pressed="true"' : '') + '><strong>' + esc(vorlageText(v)) + '</strong>' +
         (v.id === gemerkt ? ' <span class="chip grau">zuletzt</span>' : '') + '<span class="sub">' + esc(vorlageInfo(v)) + '</span></button>';
  });
  h += '</div><button class="btn small link umbruch" data-a="vorlagenVerwalten">Andere Etiketten? Eigene Art anlegen …</button>';
  h += '<div class="row wrapr" style="gap:8px;margin-top:10px"><button class="btn" data-a="modalZu">Abbrechen</button></div>';
  modal(h);
}
function etikettSchritt2(){
  const items = etikettAuftrag, mitKopien = etikettKopien, quelle = etikettQuelle;
  const v = vorlage(localStorage.getItem("wEtikettVorlage") || ETIKETT_VORLAGEN[0].id);
  let h = etikettKopf(2);
  h += '<input type="hidden" id="etVorlage" value="' + esc(v.id) + '">';
  h += '<div class="etgewaehlt"><span><span class="sub">Gedruckt auf</span><br><strong>' + esc(vorlageText(v)) + '</strong> <span class="sub">' + esc(vorlageInfo(v)) + '</span></span>' +
       '<button class="btn small" data-a="etArtAendern">ändern</button></div>';
  const mitN = items.filter(x => x.name).length;
  h += '<div class="feld"><span class="lbl">Auf dem Etikett</span><div class="row wrapr" style="gap:16px">' +
       '<label class="row" style="gap:6px"><input type="checkbox" id="etName"' + (mitName() ? " checked" : "") + '> Name (Sportler bzw. Fahrer)</label>' +
       '<label class="row" style="gap:6px" id="etMitCodeFeld"' + (v.tasche ? " hidden" : "") + '><input type="checkbox" id="etMitCode" data-c="etMitCode"' + (mitCode() ? " checked" : "") + '> Code</label></div>' +
       '<p class="sub" style="margin:6px 0 0">' + (mitN ? (mitN === items.length ? (items.length === 1 ? 'Name: ' + esc(items[0].name) : 'Alle haben einen Namen.') : mitN + ' von ' + items.length + ' haben einen Namen, die anderen bleiben ohne.')
                                                    : 'Keins hat einen zugeordneten Sportler bzw. Fahrer.') +
       ' Ohne Code: nur Name und Nummer, groß.</p></div>';
  h += '<div class="feld" id="etCodeFeld"' + (v.tasche || !mitCode() ? " hidden" : "") + '><span class="lbl">Code</span><div class="row wrapr" style="gap:4px 16px">' +
       [["qr","QR-Code"],["bar","Barcode (für schmale Etiketten)"]].map(o => '<label class="row" style="gap:6px"><input type="radio" name="etCode" value="' + o[0] + '"' + (codeArt() === o[0] ? " checked" : "") + '> ' + o[1] + '</label>').join("") +
       '</div><label class="row" style="gap:6px;margin-top:6px"><input type="checkbox" id="etKurz"' + (barKurz() ? " checked" : "") + '> Kurzer Barcode: Standort-Kürzel nicht mit in die Striche (dickere Striche, besser lesbar)</label></div>';
  h += '<p class="sub" id="etBandLaenge" data-n="' + items.length + '"' + (v.band ? '' : ' hidden') + '>Band: ' + (v.band ? esc(bandLaengeText(v, items.length)) : '') +
       (mitKopien ? ' (je Kopie)' : '') + ' — „als Bild“ gibt die Etiketten am Stück mit Schnittstrichen (je Bild höchstens ' + BAND_MAX_MM + ' mm).</p>';
  h += '<div class="grid2"><div class="feld" id="etStartFeld"' + (v.seite === "A4" ? "" : " hidden") + '><span class="lbl">Erstes freies Feld</span>' +
       '<input type="number" id="etStart" value="1" min="1" max="' + felderJeSeite(v) + '" inputmode="numeric"></div>';
  h += mitKopien ? feld("Anzahl je Etikett", "etKopien", 1, "number", ' min="1" max="50" inputmode="numeric"') : '';
  h += '</div>';
  if(v.tasche){
    const k = taschenKopf();
    h += '<div class="feld"><span class="lbl">Kopfzeile der Anhänger (z. B. Verein)</span><div class="grid2">' +
         '<input type="text" id="etKopf1" maxlength="30" value="' + esc(k[0]) + '" placeholder="Zeile 1">' +
         '<input type="text" id="etKopf2" maxlength="40" value="' + esc(k[1]) + '" placeholder="Zeile 2 (optional)"></div></div>';
  }
  h += '<p class="sub">' + (v.seite === "A4" ? 'Bei einem angefangenen Bogen das erste freie Feld angeben — gezählt wird zeilenweise von links oben. ' : '') +
       (v.seite === "einzeln" ? '„als Bild“: für Etikettendrucker mit Handy-App. ' : '') +
       (v.tasche ? 'Auf normales Papier drucken, im Druckdialog „Hintergrundgrafiken“ einschalten, an den Schnittmarken schneiden.' : '') + '</p>';
  if(quelle === "druckliste") h += '<label class="row" style="gap:8px;margin-bottom:10px"><input type="checkbox" id="etLeeren" checked> Druckliste danach leeren</label>';
  h += '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>';
  if(quelle !== "druckliste") h += '<button class="btn" data-a="etSammeln">auf Druckliste</button>';
  h += '<button class="btn" data-a="etBilder" title="für Etikettendrucker mit Handy-App">als Bild</button>';
  h += '<button class="btn primary" data-a="etDrucken">Drucken</button></div>';
  modal(h);
}

/** Name mit drucken? / Code mit drucken? (Gerät merkt es sich; Standard: ja.) */
function mitName(){ try{ return localStorage.getItem("wEtikettName") !== "0"; }catch(e){ return true; } }
function mitCode(){ try{ return localStorage.getItem("wEtikettMitCode") !== "0"; }catch(e){ return true; } }
/** Häkchen und Auswahl aus dem Druckdialog lesen und merken. Gibt { v, art, name, code }. */
function etikettWahl(){
  const v = vorlage(wert("etVorlage")), wahl = document.querySelector('input[name="etCode"]:checked'), art = wahl && wahl.value === "bar" ? "bar" : "qr";
  const name = !$("etName") || $("etName").checked, code = v.tasche || !$("etMitCode") || $("etMitCode").checked;
  try{
    localStorage.setItem("wEtikettVorlage", v.id); localStorage.setItem("wEtikettCode", art);
    if($("etKurz")) localStorage.setItem("wEtikettKurz", $("etKurz").checked ? "1" : "0");
    if($("etName")) localStorage.setItem("wEtikettName", name ? "1" : "0");
    if($("etMitCode") && !v.tasche) localStorage.setItem("wEtikettMitCode", code ? "1" : "0");
    if($("etKopf1")) localStorage.setItem("wTaschenKopf", JSON.stringify([$("etKopf1").value.trim(), $("etKopf2") ? $("etKopf2").value.trim() : ""]));
  }catch(e){}
  return { v, art:code ? art : "text", name, code };
}
/** Etikett für den Druck: ohne Name, wenn nicht gewählt; ohne Code fällt der Scan-Hinweis weg. */
function etikettFuer(it, name, code){
  const x = Object.assign({}, it);
  if(!name) x.name = "";
  if(!code) x.fuss = "";
  return x;
}
/** Barcode-Etikett: wo der Name hinkommt. Mit Platz für zwei Textzeilen unten statt des Hinweises,
    sonst ersetzt er die Bezeichnung oben (kleine Etiketten wie 62 × 29 mm). */
function barMitName(it, v){
  if(!it.name) return it;
  const L = barLayout(Object.assign({}, it, { fuss:"x" }), v);
  return Object.assign({}, it, L.mitFuss ? { fuss:it.name, nameUnten:true } : { zeile:it.name, nameOben:true });
}

/** Gewählte Code-Art auf diesem Gerät: "qr" oder "bar". */
function codeArt(){ try{ return localStorage.getItem("wEtikettCode") === "bar" ? "bar" : "qr"; }catch(e){ return "qr"; } }
/** Barcode ohne eigenes Standort-Kürzel? (Gerät merkt es sich; Standard: ja.) Kürzerer Inhalt = dickere Striche.
    Der Scanner ergänzt das Kürzel des eigenen Standorts (scanTreffer). Der QR-Code behält immer die volle Nummer. */
function barKurz(){ try{ return localStorage.getItem("wEtikettKurz") !== "0"; }catch(e){ return true; } }
/** Text, der im Barcode steht. */
function barText(it){ return barKurz() ? anzeigeNummer(it.bc) : String(it.bc); }

/* ---- Barcode Code 128 (liest der Scanner der App, ebenso jedes Handscanner-Gerät) ----
   Muster je Zeichenwert 0–106 als Strich-/Lückenbreiten in Modulen; 106 = Stopp. */
const C128 = ("212222,222122,222221,121223,121322,131222,122213,122312,132212,221213,221312,231212,112232,122132,122231,113222,123122,123221,223211,221132," +
  "221231,213212,223112,312131,311222,321122,321221,312212,322112,322211,212123,212321,232121,111323,131123,131321,112313,132113,132311,211313,231113,231311," +
  "112133,112331,132131,113123,113321,133121,313121,211331,231131,213113,213311,213131,311123,311321,331121,312113,312311,332111,314111,221411,431111,111224," +
  "111422,121124,121421,141122,141221,112214,112412,122114,122411,142112,142211,241211,221114,413111,241112,134111,111242,121142,121241,114212,124112,124211," +
  "411212,421112,421211,212141,214121,412121,111143,111341,131141,114113,114311,411113,411311,113141,114131,311141,411131,211412,211214,211232,2331112").split(",");
/** Zeichenwerte für text: Zeichensatz B, längere Ziffernfolgen platzsparend in Zeichensatz C. Wirft bei Zeichen außerhalb ASCII 32–126. */
function code128Werte(text){
  const t = String(text);
  if(!t.length) throw new Error("Leerer Code");
  for(const ch of t){ const c = ch.charCodeAt(0); if(ch.length !== 1 || c < 32 || c > 126) throw new Error("Zeichen nicht für Barcode geeignet: " + ch); }
  const ziffern = i => { let n = 0; while(i + n < t.length && t[i + n] >= "0" && t[i + n] <= "9") n++; return n; };
  // Lohnt C? am Anfang/Ende ab 4 Ziffern, mittendrin ab 6 (sonst kostet der Wechsel mehr, als er spart)
  const lohntC = (i, n) => n >= ((i === 0 || i + n === t.length) ? 4 : 6) || (i === 0 && n === t.length && n >= 2 && n % 2 === 0);
  const w = []; let satz = null, i = 0;
  while(i < t.length){
    const n = ziffern(i);
    if(lohntC(i, n)){
      // bei ungerader Anzahl die erste Ziffer noch in B (am Anfang: letzte Ziffer ans Ende in B)
      let paare = Math.floor(n / 2);
      if(n % 2 && i > 0){ if(satz !== "B"){ w.push(satz ? 100 : 104); satz = "B"; } w.push(t.charCodeAt(i) - 32); i++; }
      w.push(satz === null ? 105 : 99); satz = "C";
      for(let k = 0; k < paare; k++){ w.push(Number(t.substr(i, 2))); i += 2; }
    } else {
      if(satz !== "B"){ w.push(satz === null ? 104 : 100); satz = "B"; }
      w.push(t.charCodeAt(i) - 32); i++;
    }
  }
  let summe = w[0];
  for(let k = 1; k < w.length; k++) summe += w[k] * k;
  return w.concat([summe % 103, 106]);
}
/** Breiten (Strich, Lücke, Strich, …) aller Module ohne Ruhezone. */
function code128Breiten(text){ return code128Werte(text).map(v => C128[v]).join("").split("").map(Number); }
/** Anzahl Module inkl. Ruhezone 10 links und rechts. */
function code128Module(text){ return code128Breiten(text).reduce((m, x) => m + x, 0) + 20; }
function barSvg(text, cache){
  const k = "bar:" + text;
  if(cache[k]) return cache[k];
  const br = code128Breiten(text), n = br.reduce((m, x) => m + x, 0) + 20;
  let x = 10, r = "";
  br.forEach((b, i) => { if(i % 2 === 0) r += '<rect x="' + x + '" y="0" width="' + b + '" height="1"/>'; x += b; });
  return (cache[k] = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + n + ' 1" preserveAspectRatio="none" shape-rendering="crispEdges" width="100%" height="100%" fill="#000">' + r + '</svg>');
}
/** Breite eines Strich-Moduls in mm, wenn text auf breiteMm gedruckt wird. Unter ca. 0,19 mm wird es für Kameras schwierig. */
function barModulMm(text, breiteMm){ return breiteMm / code128Module(text); }
/** Nutzbare Breite für den Barcode auf Vorlage v (wie in barcodeInhalt bzw. streifenLayout; dort hängt sie vom text ab). */
function barBreiteMm(v, text){
  const b = Number(v.b), h = Number(v.h);
  if(istStreifen(v)) return streifenBarBreite(v, text || "0000");
  if(v.form === "rund") return Math.min(b, h) * 0.74;
  return b - 2 * Math.min(2, b * 0.05, h * 0.08);
}
/** Gezeigte Nummer ohne das eigene Standort-Kürzel (wie in der Anzeige, siehe core.js). */
function anzeigeNummer(t){
  const re = typeof kuerzelRegex === "function" ? kuerzelRegex() : null;
  if(!re) return String(t);
  re.lastIndex = 0;
  return String(t).replace(re, "$1$2");
}
/** Maße eines Barcode-Etiketts in mm (für Druck und Bild gleich). */
function barLayout(it, v){
  const b = Number(v.b), h = Number(v.h), rund = v.form === "rund", d = Math.min(b, h);
  const W = barBreiteMm(v), H = rund ? d * 0.6 : h - 2 * Math.min(2, b * 0.05, h * 0.08);
  const pad = rund ? 0 : Math.min(2, b * 0.05, h * 0.08);
  const titel = anzeigeNummer(it.titel || it.bc);   // ohne eigenes Standort-Kürzel (ab 21.6.0)
  const t = Math.max(1.6, Math.min(4.5, H * 0.2, W / (anzeigeNummer(titel).length * 0.7)));
  const mitZeile = !!it.zeile && H >= 14, z = Math.max(1.6, Math.min(2.8, H * 0.12));
  const mitFuss = !!it.fuss && !rund && H >= 26;
  const strich = Math.max(2, H - t * 1.15 - (mitZeile ? z * 1.3 : 0) - (mitFuss ? z * 1.1 : 0) - 0.6);
  return { b, h, rund, W, pad, titel, t, mitZeile, z, mitFuss, strich };
}
/** Barcode-Etikett: Bezeichnung oben (wenn Platz), Striche über die volle Breite, Nummer darunter. */
function barcodeInhalt(it, v, cache){
  const L = barLayout(it, v), mm = x => x.toFixed(2) + "mm";
  return { cls:"hoch barcode" + (L.rund ? " rund" : ""), stil:"padding:" + mm(L.pad),
    html:(L.mitZeile ? '<div class="z' + (it.nameOben ? ' name' : '') + '" style="font-size:' + mm(L.z) + ';max-width:' + mm(L.W) + '">' + esc(it.zeile) + '</div>' : '') +
         '<div class="bar" style="width:' + mm(L.W) + ';height:' + mm(L.strich) + '">' + barSvg(barText(it), cache) + '</div>' +
         '<div class="t" style="font-size:' + mm(L.t) + ';margin-top:' + mm(0.4) + '">' + esc(L.titel) + '</div>' +
         (L.mitFuss ? '<div class="z' + (it.nameUnten ? ' name' : '') + '" style="font-size:' + mm(L.z * (it.nameUnten ? 1 : 0.8)) + ';max-width:' + mm(L.W) + '">' + esc(it.fuss) + '</div>' : '') };
}

/* ---- Streifen (ab 21.9.0): lange, flache Etiketten wie 75 × 15 mm für Lagerkästen.
   Code links (QR in voller Höhe bzw. Barcode mit Nummer darunter), rechts die Bezeichnung fett,
   bei Bedarf auf zwei Zeilen, darunter klein Nummer (nur beim QR-Code) und Name.
   Gilt für jede rechteckige Vorlage, die mindestens dreimal so lang wie hoch ist. ---- */
function istStreifen(v){ return !!v && v.form !== "rund" && !v.tasche && Number(v.b) / Number(v.h) >= 3; }
function streifenRand(v){ return Math.min(1.2, Number(v.h) * 0.08); }
/** Breite des Barcodes auf einem Streifen: mind. 0,33 mm je Modul, höchstens die halbe Länge. */
function streifenBarBreite(v, text){
  const b = Number(v.b), H = Number(v.h) - 2 * streifenRand(v);
  let m = 80; try{ m = code128Module(text); }catch(e){}
  return Math.min(b * 0.5, Math.max(H * 1.6, m * 0.33));
}
/** Text auf eine oder zwei Zeilen verteilen, so groß wie möglich (Werte in mm). zb = mittlere Zeichenbreite fett in em. */
function streifenZeilen(text, breite, hoehe, max){
  text = String(text || "").trim();
  const zb = 0.58;
  if(!text) return { zeilen:[], mm:0 };
  const eine = Math.min(max, hoehe / 1.1, breite / (text.length * zb));
  if(text.indexOf(" ") < 0 || eine >= max * 0.8) return { zeilen:[text], mm:eine };
  const mitte = text.length / 2;
  let pos = -1;
  // nicht vor „·“, „×“ oder Strichen umbrechen und nicht direkt nach „×“ (sonst steht „· Marke“ bzw. „× 100“ allein)
  const geht = i => text[i] === " " && !"·×-–/".includes(text[i + 1] || "") && !"×".includes(text[i - 1] || "");
  for(let i = 0; i < text.length; i++) if(geht(i) && (pos < 0 || Math.abs(i - mitte) < Math.abs(pos - mitte))) pos = i;
  if(pos < 0) return { zeilen:[text], mm:eine };
  const z = [text.slice(0, pos), text.slice(pos + 1)];
  const zwei = Math.min(max, hoehe / 2.2, breite / (Math.max(z[0].length, z[1].length) * zb));
  return zwei > eine * 1.1 ? { zeilen:z, mm:zwei } : { zeilen:[text], mm:eine };
}
/** Maße eines Streifen-Etiketts in mm (für Druck und Bild gleich). art: "qr" | "bar" | "text". */
function streifenLayout(it, v, art){
  const b = Number(v.b), h = Number(v.h), pad = streifenRand(v), H = h - 2 * pad;
  const nummer = anzeigeNummer(it.titel || it.bc || "");
  const code = art === "qr" ? "qr" : (art === "bar" && it.bc ? "bar" : "");
  const cw = code === "qr" ? H : code === "bar" ? streifenBarBreite(v, barText(it)) : 0;
  const gap = code ? pad * 1.6 : 0, tx = pad + cw + gap, tw = b - tx - pad;
  // Barcode: Nummer unter den Strichen; QR/ohne Code: Nummer klein rechts unter der Bezeichnung
  const bt = code === "bar" ? Math.max(1.8, Math.min(2.8, H * 0.21, cw / (Math.max(1, nummer.length) * 0.62))) : 0;
  const strich = code === "bar" ? H - bt * 1.15 - 0.3 : 0;
  // kleine Zeile rechts: Nummer (wenn nicht schon unterm Barcode) und Name
  const klein = [code === "bar" ? "" : nummer, it.name || ""].filter(Boolean).join(" · ");
  const haupt = it.zeile || (code === "bar" ? "" : nummer);
  const kz = klein && haupt ? Math.max(1.8, Math.min(2.8, H * 0.22)) : 0;
  const z = streifenZeilen(haupt || klein, tw, H - (kz ? kz * 1.25 : 0), Math.min(7, H * 0.6));
  return { b, h, pad, H, code, cw, gap, tx, tw, nummer, bt, strich, haupt:haupt || klein, klein:haupt ? klein : "", kz, z };
}
function streifenInhalt(it, v, cache, art){
  const L = streifenLayout(it, v, art), mm = x => x.toFixed(2) + "mm";
  let c = "";
  if(L.code === "qr") c = '<div class="qr" style="width:' + mm(L.cw) + ';height:' + mm(L.cw) + '">' + qrSvg(it.qr, cache) + '</div>';
  if(L.code === "bar") c = '<div class="code" style="width:' + mm(L.cw) + '"><div class="bar" style="width:' + mm(L.cw) + ';height:' + mm(L.strich) + '">' + barSvg(barText(it), cache) + '</div>' +
                           '<div class="t" style="font-size:' + mm(L.bt) + ';margin-top:' + mm(0.3) + '">' + esc(L.nummer) + '</div></div>';
  return { cls:"streifen", stil:"padding:" + mm(L.pad) + ";gap:" + mm(L.gap),
    html:c + '<div class="txt"><div class="zb" style="font-size:' + mm(L.z.mm) + '">' + L.z.zeilen.map(x => '<div>' + esc(x) + '</div>').join("") + '</div>' +
         (L.klein ? '<div class="z" style="font-size:' + mm(L.kz) + ';margin-top:' + mm(L.kz * 0.2) + '">' + esc(L.klein) + '</div>' : '') + '</div>' };
}

/* ---- Etikett als Bild (PNG) — für Etikettendrucker mit Handy-App (z. B. Katasymbol E11):
   Bild in der Größe des Etiketts mit 8 Punkten je mm (203 dpi, übliche Auflösung solcher Drucker).
   Striche des Barcodes auf ganze Punkte gerundet, damit sie scharf bleiben. ---- */
const BILD_PX_MM = 8;
/** Text einpassen: verkleinern bis minPx, sonst mit … kürzen. */
function bildText(ctx, text, x, y, maxW, px, fett, minPx){
  text = String(text || "");
  const font = g => (fett ? "bold " : "") + g + "px Arial, Helvetica, sans-serif";
  let g = px; ctx.font = font(g);
  while(g > (minPx || px * 0.6) && ctx.measureText(text).width > maxW){ g -= 1; ctx.font = font(g); }
  if(ctx.measureText(text).width > maxW){
    while(text.length > 1 && ctx.measureText(text + "…").width > maxW) text = text.slice(0, -1);
    text += "…";
  }
  ctx.fillText(text, x, y);
}
function bildQr(ctx, text, x, y, groesse){
  const m = ZXing.QRCodeEncoder.encode(text, ZXing.QRCodeDecoderErrorCorrectionLevel.M, new Map()).getMatrix();
  const n = m.getWidth(), k = Math.max(1, Math.floor(groesse / n)), ox = Math.round(x + (groesse - n * k) / 2), oy = Math.round(y + (groesse - n * k) / 2);
  for(let r = 0; r < n; r++) for(let c = 0; c < n; c++) if(m.get(c, r) === 1) ctx.fillRect(ox + c * k, oy + r * k, k, k);
}
/** Druckpunkte je Strich-Modul für text auf breitePx: Ruhezone 10 Module; werden die Striche mit 5 Modulen
    einen Punkt dicker, dann 5 — dazu kommt der weiße Etikettenrand (barLayout.pad), zusammen rund 8 Module.
    ZXing braucht vor dem Startzeichen mind. 5,5 Module Weiß. */
function barPunkte(text, breitePx){
  const m = code128Breiten(text).reduce((s, w) => s + w, 0);
  return Math.max(1, Math.floor(breitePx / (m + 20)), Math.floor(breitePx / (m + 10)));
}
function bildBarcode(ctx, text, x, y, breite, hoehe){
  const br = code128Breiten(text), m = br.reduce((s, w) => s + w, 0), k = barPunkte(text, breite);
  let cx = Math.round(x + (breite - m * k) / 2);
  br.forEach((w, i) => { if(i % 2 === 0) ctx.fillRect(cx, Math.round(y), w * k, Math.round(hoehe)); cx += w * k; });
}
/** Zeichnet ein Etikett auf eine Leinwand; art "qr" oder "bar". */
function etikettBild(it, v, art){
  const P = BILD_PX_MM, b = Number(v.b), h = Number(v.h), rund = v.form === "rund";
  const cv = document.createElement("canvas");
  cv.width = Math.round(b * P); cv.height = Math.round(h * P);
  const ctx = cv.getContext("2d");
  ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, cv.width, cv.height);
  ctx.fillStyle = "#000"; ctx.textAlign = "center"; ctx.textBaseline = "alphabetic";
  const titel = anzeigeNummer(it.titel || it.bc || it.qr);
  if(istStreifen(v)){
    const L = streifenLayout(it, v, art);
    if(L.code === "qr") bildQr(ctx, it.qr, L.pad * P, L.pad * P, L.cw * P);
    if(L.code === "bar"){
      bildBarcode(ctx, barText(it), L.pad * P, L.pad * P, L.cw * P, L.strich * P);
      bildText(ctx, L.nummer, (L.pad + L.cw / 2) * P, (L.pad + L.strich + 0.3 + L.bt * 0.9) * P, L.cw * P, L.bt * P, true);
    }
    ctx.textAlign = "left";
    const zh = L.z.mm * 1.08, hoch = L.z.zeilen.length * zh + (L.klein ? L.kz * 1.25 : 0);
    let y = (h - hoch) / 2;
    L.z.zeilen.forEach(x => { bildText(ctx, x, L.tx * P, (y + L.z.mm * 0.86) * P, L.tw * P, L.z.mm * P, true, L.z.mm * P * 0.75); y += zh; });
    if(L.klein) bildText(ctx, L.klein, L.tx * P, (y + L.kz * 0.2 + L.kz * 0.86) * P, L.tw * P, L.kz * P, false);
    return cv;
  }
  if(art === "text"){
    // ohne Code (ab 21.5.0): Nummer groß, Name darunter, Bezeichnung klein
    const L = textLayout(it, v);
    const hoch = L.t * 1.05 + (L.mitName ? L.n * 1.2 : 0) + (L.mitZeile ? L.z * 1.3 : 0);
    let y = (h - hoch) / 2;
    bildText(ctx, L.titel, b * P / 2, (y + L.t * 0.85) * P, L.W * P, L.t * P, true); y += L.t * 1.05;
    if(L.mitName){ bildText(ctx, it.name, b * P / 2, (y + L.n * 0.95) * P, L.W * P, L.n * P, true); y += L.n * 1.2; }
    if(L.mitZeile) bildText(ctx, it.zeile, b * P / 2, (y + L.z * 1.05) * P, L.W * P, L.z * P, false);
    return cv;
  }
  if(art === "bar" && it.bc){
    it = barMitName(it, v);
    const L = barLayout(it, v);
    const hoch = (L.mitZeile ? L.z * 1.3 : 0) + L.strich + 0.4 + L.t * 1.15 + (L.mitFuss ? L.z * 1.1 : 0);
    let y = (h - hoch) / 2;
    if(L.mitZeile){ bildText(ctx, it.zeile, b * P / 2, (y + L.z) * P, L.W * P, L.z * P, !!it.nameOben); y += L.z * 1.3; }
    bildBarcode(ctx, barText(it), (b - L.W) / 2 * P, y * P, L.W * P, L.strich * P); y += L.strich + 0.4;
    bildText(ctx, titel, b * P / 2, (y + L.t * 0.95) * P, L.W * P, L.t * P, true); y += L.t * 1.15;
    if(L.mitFuss) bildText(ctx, it.fuss, b * P / 2, (y + L.z * 0.8) * P, L.W * P, L.z * (it.nameUnten ? 1 : 0.8) * P, !!it.nameUnten);
    return cv;
  }
  if(!rund && b / h >= 1.4){
    // quer: QR links, Text rechts
    const pad = Math.min(3, h * 0.08), q = h - 2 * pad, tx = pad * 2 + q, tw = b - tx - pad;
    const t = Math.min(5.5, h * 0.15), z = Math.max(2.2, Math.min(3, h * 0.08));
    bildQr(ctx, it.qr, pad * P, pad * P, q * P);
    ctx.textAlign = "left";
    let y = h / 2 - (t + (it.zeile ? z * 1.4 : 0) + (it.name ? z * 1.5 : 0) + (it.fuss ? z * 1.2 : 0)) / 2 + t * 0.85;
    bildText(ctx, titel, tx * P, y * P, tw * P, t * P, true); y += z * 1.4;
    if(it.zeile){ bildText(ctx, anzeigeNummer(it.zeile), tx * P, y * P, tw * P, z * P, false); y += z * 1.2; }
    if(it.name){ y += z * 0.2; bildText(ctx, it.name, tx * P, y * P, tw * P, z * 1.15 * P, true); y += z * 1.3; }
    if(it.fuss) bildText(ctx, it.fuss, tx * P, y * P, tw * P, z * 0.8 * P, false);
    return cv;
  }
  // hoch oder rund: QR oben, Nummer darunter
  const d = Math.min(b, h), q = rund ? d * 0.5 : Math.min(b * 0.75, h * 0.62), t = Math.min(5, d * 0.12), z = Math.max(1.8, d * 0.06);
  const mitZeile = !!it.zeile && (!rund || d >= 35), mitN = !!it.name && (!rund || d >= 35);
  const hoch = q + d * 0.03 + t * 1.05 + (mitZeile ? z * 1.2 : 0) + (mitN ? z * 1.35 : 0);
  let y = (h - hoch) / 2;
  bildQr(ctx, it.qr, (b - q) / 2 * P, y * P, q * P); y += q + d * 0.03;
  bildText(ctx, titel, b * P / 2, (y + t * 0.9) * P, (rund ? d * 0.8 : b * 0.94) * P, t * P, true); y += t * 1.05;
  if(mitZeile){ bildText(ctx, anzeigeNummer(it.zeile), b * P / 2, (y + z) * P, (rund ? d * 0.7 : b * 0.94) * P, z * P, false); y += z * 1.2; }
  if(mitN) bildText(ctx, it.name, b * P / 2, (y + z * 1.15) * P, (rund ? d * 0.7 : b * 0.94) * P, z * 1.15 * P, true);
  return cv;
}
function leinwandBlob(cv){ return new Promise((ok, nein) => cv.toBlob(bl => bl ? ok(bl) : nein(new Error("Bild konnte nicht erstellt werden.")), "image/png")); }
function bildDateiname(it){ return anzeigeNummer(it.titel || it.bc || "etikett").replace(/[^A-Za-z0-9_-]+/g, "_") + ".png"; }

/* ---- Band-Bild (ab 21.10.0): alle Etiketten hintereinander auf einem Bild, kurze Schnittstriche
   oben und unten an jeder Grenze (auch Anfang und Ende). Je Bild höchstens BAND_MAX_MM lang
   (der Etikettendrucker druckt höchstens 200 mm am Stück, ab 21.10.1), mindestens ein Etikett;
   damit Handy-Browser und Drucker-App das Bild noch verarbeiten. ---- */
const BAND_MAX_MM = 200;
/** Etiketten je Bild auf Band-Vorlage v: so viele, wie in BAND_MAX_MM passen (mind. 1). */
function bandJeBild(v){ return Math.max(1, Math.floor(BAND_MAX_MM / Number(v.b))); }
function bandBild(items, v, art){
  const P = BILD_PX_MM, b = Number(v.b), h = Number(v.h), w = Math.round(b * P), hp = Math.round(h * P);
  const cv = document.createElement("canvas");
  cv.width = w * items.length; cv.height = hp;
  const ctx = cv.getContext("2d");
  ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, cv.width, cv.height);
  items.forEach((it, i) => ctx.drawImage(etikettBild(it, v, art), i * w, 0));
  // Schnittstriche: 2 Punkte breit, 1,5 mm lang; am Anfang/Ende ganz im Bild
  ctx.fillStyle = "#000";
  const lang = Math.round(1.5 * P);
  for(let i = 0; i <= items.length; i++){
    const x = Math.min(cv.width - 2, Math.max(0, i * w - 1));
    ctx.fillRect(x, 0, 2, lang); ctx.fillRect(x, hp - lang, 2, lang);
  }
  return cv;
}

/** Namen eindeutig machen: Zeitstempel und bei gleichen Namen eine laufende Nummer. Sonst fragt Chrome auf
    Android bei jedem weiteren Speichern, ob die Datei nochmal heruntergeladen werden soll (ab 22.23.1). */
function bildNamenEindeutig(bilder, jetzt){
  const z = n => String(n).padStart(2, "0"), d = jetzt || new Date(), zahl = {};
  const stempel = d.getFullYear() + z(d.getMonth() + 1) + z(d.getDate()) + "-" + z(d.getHours()) + z(d.getMinutes()) + z(d.getSeconds());
  bilder.forEach(x => {
    const basis = x.name.replace(/\.png$/, ""), nr = zahl[basis] = (zahl[basis] || 0) + 1;
    x.name = basis + "_" + stempel + (nr > 1 ? "_" + nr : "") + ".png";
  });
}
/** Android: Heruntergeladene Bilder zeigt die Galerie im Album „Download“; das Teilen-Menü bietet die Galerie
    dort nicht an. Auf iPhone/iPad ist es umgekehrt: „Bild sichern“ steht nur im Teilen-Menü. */
function bilderPerDownload(){ return /Android/.test(navigator.userAgent); }
let etikettBilder = [];   // [{ name, blob, url }] — zuletzt erstellte Bilder
/** Erstellt die Bilder und zeigt sie an; Teilen/Sichern danach per Knopf (Teilen braucht ein frisches Antippen). */
async function etikettBilderZeigen(items, v, art){
  etikettBilder.forEach(x => { try{ URL.revokeObjectURL(x.url); }catch(e){} });
  etikettBilder = [];
  if(v.band){
    const je = bandJeBild(v);
    for(let i = 0; i < items.length; i += je){
      const teil = items.slice(i, i + je), nr = Math.floor(i / je) + 1;
      const blob = await leinwandBlob(bandBild(teil, v, art));
      etikettBilder.push({ name:"Etiketten_Band_" + nr + ".png", blob, url:URL.createObjectURL(blob), n:teil.length });
    }
  } else for(const it of items){
    const blob = await leinwandBlob(etikettBild(it, v, art));
    etikettBilder.push({ name:bildDateiname(it), blob, url:URL.createObjectURL(blob) });
  }
  bildNamenEindeutig(etikettBilder);
  // Barcode: Striche unter 2 Druckpunkten (0,25 mm) liest die Kamera schlecht
  const fein = art === "bar" && items.some(it => it.bc && barPunkte(barText(it), barBreiteMm(v, barText(it)) * BILD_PX_MM) < 2);
  const teilen = !!(navigator.canShare && navigator.share && navigator.canShare({ files:[new File([etikettBilder[0].blob], etikettBilder[0].name, { type:"image/png" })] }));
  let h = v.band ? '<h3>Etiketten am Stück</h3><p class="sub" style="margin-top:-6px"><strong>Gesamtlänge: ' + esc(bandLaengeText(v, items.length)) + '</strong>' +
          (etikettBilder.length > 1 ? ' · ' + etikettBilder.length + ' Bilder, je höchstens ' + bandJeBild(v) + ' Etikett' + (bandJeBild(v) === 1 ? '' : 'en') + ' (' + laengeText(bandJeBild(v) * Number(v.b)) + ', Drucker max. ' + BAND_MAX_MM + ' mm)' : '') +
          '. In der App des Etikettendruckers als Bild einfügen, Länge des Etiketts = Länge des Bilds. Nach dem Druck an den Strichen schneiden.</p>'
        : '<h3>Etiketten als Bild</h3><p class="sub" style="margin-top:-6px">' + etikettBilder.length + ' Bild' + (etikettBilder.length === 1 ? '' : 'er') + ' · ' +
          esc(String(v.b).replace(".", ",") + " × " + String(v.h).replace(".", ",")) + ' mm · 203 dpi. In der App des Etikettendruckers als Bild einfügen und auf die volle Etikettengröße ziehen.</p>';
  if(fein) h += '<p class="sub" style="color:var(--warn)">Achtung: Für diese Etikettenbreite ist der Barcode sehr fein (1 Druckpunkt je Strich) — breiteres Band, kürzere Nummer oder QR-Code nehmen und vorher testen.</p>';
  h += '<div class="bildvorschau' + (v.band ? ' band' : '') + '">' + etikettBilder.map(x => '<img src="' + x.url + '" alt="' + esc(x.name) + '" style="aspect-ratio:' + Number(v.b) * (x.n || 1) + '/' + Number(v.h) + '">').join("") + '</div>';
  const android = bilderPerDownload(), mehrere = etikettBilder.length > 1;
  h += '<p class="sub">' + (android ? '„Speichern“ legt ' + (mehrere ? 'die Bilder' : 'das Bild') + ' in den Ordner „Download“, in der Galerie meist als Album „Download“ zu finden.' +
         (mehrere ? ' Fragt Chrome, ob mehrere Dateien heruntergeladen werden dürfen: „Zulassen“ antippen.' : '')
       : (teilen ? '„Teilen“ öffnet das Teilen-Menü: „Bilder sichern“ wählen.' : 'Bilder werden heruntergeladen.') + ' Einzelnes Bild: lange antippen → sichern.') + '</p>';
  h += '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="etZurueck">Zurück</button><span class="sp"></span>' +
       (android && teilen ? '<button class="btn" data-a="etTeilen" data-x="teilen">Teilen</button>' : '') +
       (android ? '<button class="btn primary" data-a="etTeilen" data-x="laden">Speichern</button>'
        : '<button class="btn primary" data-a="etTeilen" data-x="' + (teilen ? "teilen" : "laden") + '">' + (teilen ? "Teilen / Sichern" : "Herunterladen") + '</button>') + '</div>';
  modal(h);
}
async function etikettBilderTeilen(art){
  if(!etikettBilder.length) return;
  if(art === "teilen"){
    const files = etikettBilder.map(x => new File([x.blob], x.name, { type:"image/png" }));
    try{ await navigator.share({ files, title:"Etiketten" }); return; }
    catch(e){ if(e && e.name === "AbortError") return; toast("Teilen ging nicht (" + e.message + ") — Bilder werden heruntergeladen."); }
  }
  etikettBilder.forEach((x, i) => setTimeout(() => {
    const a = document.createElement("a"); a.href = x.url; a.download = x.name; document.body.appendChild(a); a.click(); a.remove();
  }, i * 300));
  if(art === "laden" && bilderPerDownload()) toast((etikettBilder.length > 1 ? etikettBilder.length + " Bilder werden" : "Bild wird") + " gespeichert – Ordner „Download“");
}

/* ---- Laufradtaschen-Tag (80 × 53 mm, Klarsichttasche): Kopfband (frei einstellbar), Typ groß, Nummer ohne Standort-Kürzel.
   Bogen: 2 Spalten ohne Lücke (die Bänder stoßen aneinander, ein Schnitt in der Mitte), Zeilen mit 3 mm Lücke.
   Das Band läuft 2 mm über den Rand nach oben und außen (Beschnitt), damit schiefe Schnitte keine weißen Blitzer geben. ---- */
/* Kopfzeile (ab 21.14.0): frei einstellbar im Druckdialog, auf dem Gerät gemerkt; ohne Eingabe der Standortname. */
function taschenKopf(){
  try{ const k = JSON.parse(localStorage.getItem("wTaschenKopf") || "null"); if(Array.isArray(k)) return [String(k[0] || ""), String(k[1] || "")]; }catch(e){}
  return [String(GERAET.standortName || "").toUpperCase(), ""];
}
const TASCHE = { farbe:"#0C447C", nameFarbe:"#A32D2D", band:14, beschnitt:2 };
/** Typ einpassen: eine Zeile, bei langem Text zwei Zeilen an der Leerstelle nahe der Mitte. Gibt { zeilen, mm }. */
function taschenTyp(text, breite, hoehe){
  text = String(text || "").trim() || "Laufrad";
  const zb = 0.62;   // mittlere Zeichenbreite fett in em (großzügig, Großbuchstaben sind breiter)
  const eine = Math.min(13, breite / (text.length * zb), hoehe * 0.8);
  if(eine >= 8 || text.indexOf(" ") < 0) return { zeilen:[text], mm:Math.max(4, eine) };
  const mitte = text.length / 2;
  let pos = -1;
  for(let i = 0; i < text.length; i++) if(text[i] === " " && (pos < 0 || Math.abs(i - mitte) < Math.abs(pos - mitte))) pos = i;
  const z = [text.slice(0, pos), text.slice(pos + 1)], lang = Math.max(z[0].length, z[1].length);
  const zwei = Math.min(11, breite / (lang * zb), hoehe / 2.3);
  return zwei > eine ? { zeilen:z, mm:Math.max(4, zwei) } : { zeilen:[text], mm:Math.max(4, eine) };
}
function taschenInhalt(it, v){
  const b = Number(v.b), h = Number(v.h), mm = x => x.toFixed(2) + "mm", rand = 4, fuss = 9;
  const nummer = anzeigeNummer(it.titel || it.bc || "");
  // Name (ab 21.5.0): rot unter dem Typ, nimmt dem Typ etwas Höhe
  const nameMm = it.name ? Math.max(4, Math.min(8, (b - 2 * rand) / (it.name.length * 0.62))) : 0;
  const typ = taschenTyp(it.art || it.zeile || "", b - 2 * rand, h - TASCHE.band - fuss - 2 - (nameMm ? nameMm * 1.25 : 0));
  return { cls:"tasche", stil:"",
    html:'<div class="kopf" style="height:' + mm(TASCHE.band) + ';padding:0 ' + mm(rand) + '"><div class="v1">' + esc(taschenKopf()[0]) + '</div><div class="v2">' + esc(taschenKopf()[1]) + '</div></div>' +
         '<div class="typ" style="font-size:' + mm(typ.mm) + ';padding:0 ' + mm(rand) + '">' + typ.zeilen.map(esc).join("<br>") + '</div>' +
         (nameMm ? '<div class="name" style="font-size:' + mm(nameMm) + ';padding:0 ' + mm(rand) + ';color:' + TASCHE.nameFarbe + '">' + esc(it.name) + '</div>' : '') +
         '<div class="fuss" style="height:' + mm(fuss) + ';padding:0 ' + mm(rand) + ' ' + mm(2.5) + '"><span class="marke">' + esc(it.marke || "") + '</span>' +
         '<span class="nr">' + esc(nummer) + '</span></div>' };
}
/** Farbiges Band eines Tags samt Beschnitt (liegt unter dem Etikett); sp/ze = Position im Raster. */
function taschenBand(v, x, y, sp){
  const mm = n => Number(n).toFixed(2) + "mm", k = TASCHE.beschnitt;
  const links = sp === 0 ? k : 0, rechts = sp === v.sp - 1 ? k : 0;
  return '<div class="tband" style="left:' + mm(x - links) + ';top:' + mm(y - k) + ';width:' + mm(Number(v.b) + links + rechts) + ';height:' + mm(TASCHE.band + k) + ';background:' + TASCHE.farbe + '"></div>';
}
/** Schnittmarken im Rand: senkrechte Schnitte oben/unten, waagerechte links/rechts. Nie im Bereich eines Tags samt Beschnitt. */
function taschenMarken(v){
  const mm = n => Number(n).toFixed(2) + "mm", b = Number(v.b), h = Number(v.h), k = TASCHE.beschnitt;
  const li = Number(v.li), ro = Number(v.ro), ah = Number(v.ah), av = Number(v.av);
  const rechts = li + v.sp * b + (v.sp - 1) * ah, unten = ro + v.ze * h + (v.ze - 1) * av;
  const xs = [], ys = [];
  for(let s = 0; s < v.sp; s++){ const x = li + s * (b + ah); if(!xs.includes(x)) xs.push(x); xs.push(x + b); }
  for(let z = 0; z < v.ze; z++){ const y = ro + z * (h + av); ys.push(y, y + h); }
  let r = "";
  const linie = (x, y, w, hh) => r += '<div class="schnitt" style="left:' + mm(x) + ';top:' + mm(y) + ';width:' + mm(w) + ';height:' + mm(hh) + '"></div>';
  [...new Set(xs)].forEach(x => { linie(x - 0.1, 1.5, 0.2, ro - k - 2); linie(x - 0.1, unten + 1.5, 0.2, 296 - unten - 2); });
  ys.forEach(y => { linie(3, y - 0.1, li - k - 4.5, 0.2); linie(rechts + k + 1.5, y - 0.1, 210 - rechts - k - 4.5, 0.2); });
  return r;
}

function qrSvg(text, cache){
  if(cache[text]) return cache[text];
  const hints = new Map(); hints.set(ZXing.EncodeHintType.MARGIN, 0);
  const svg = new ZXing.BrowserQRCodeSvgWriter().write(text, 200, 200, hints);
  svg.setAttribute("viewBox", "0 0 200 200"); svg.setAttribute("width", "100%"); svg.setAttribute("height", "100%");
  return (cache[text] = svg.outerHTML);
}
/** Inhalt eines Etiketts passend zur Größe: quer (QR links, Text rechts) oder hoch/rund (QR oben, Nummer darunter). */
function etikettInhalt(it, v, cache, art){
  if(v.tasche) return taschenInhalt(it, v);
  if(istStreifen(v)) return streifenInhalt(it, v, cache, art);
  if(art === "text") return textInhalt(it, v);
  if(art === "bar" && it.bc) return barcodeInhalt(barMitName(it, v), v, cache);
  const b = Number(v.b), h = Number(v.h), rund = v.form === "rund";
  const mm = x => x.toFixed(2) + "mm";
  if(!rund && b / h >= 1.4){
    const pad = Math.min(3, h * 0.08), q = h - 2 * pad;
    const t = Math.min(5.5, h * 0.15, (b - q - 3 * pad) / 4.2), z = Math.max(2.2, Math.min(3, h * 0.08));
    return { cls:"quer", stil:"padding:" + mm(pad) + ";gap:" + mm(pad),
      html:'<div class="qr" style="width:' + mm(q) + ';height:' + mm(q) + '">' + qrSvg(it.qr, cache) + '</div><div class="txt"><div class="t" style="font-size:' + mm(t) + '">' + esc(anzeigeNummer(it.titel)) + '</div>' +
           '<div class="z" style="font-size:' + mm(z) + ';margin-top:' + mm(z * 0.4) + '">' + esc(it.zeile || "") + '</div>' +
           (it.name ? '<div class="z name" style="font-size:' + mm(z * 1.15) + ';margin-top:' + mm(z * 0.4) + '">' + esc(it.name) + '</div>' : '') +
           (it.fuss ? '<div class="z" style="font-size:' + mm(z * 0.8) + ';margin-top:' + mm(z * 0.4) + '">' + esc(it.fuss) + '</div>' : '') + '</div>' };
  }
  // hoch oder rund: QR oben, Nummer darunter; bei rund kleiner, damit alles im Kreis liegt
  const d = Math.min(b, h), q = rund ? d * 0.5 : Math.min(b * 0.75, h * 0.62), t = Math.min(5, d * 0.12), z = Math.max(1.8, d * 0.06);
  return { cls:"hoch" + (rund ? " rund" : ""), stil:"padding:" + mm(d * 0.06),
    html:'<div class="qr" style="width:' + mm(q) + ';height:' + mm(q) + '">' + qrSvg(it.qr, cache) + '</div>' +
         '<div class="t" style="font-size:' + mm(t) + ';margin-top:' + mm(d * 0.03) + '">' + esc(anzeigeNummer(it.titel)) + '</div>' +
         (it.zeile && !rund ? '<div class="z" style="font-size:' + mm(z) + '">' + esc(it.zeile) + '</div>' : '') +
         (it.zeile && rund && d >= 35 ? '<div class="z" style="font-size:' + mm(z) + ';max-width:' + mm(d * 0.7) + ';white-space:nowrap;overflow:hidden;text-overflow:ellipsis">' + esc(it.zeile) + '</div>' : '') +
         (it.name && (!rund || d >= 35) ? '<div class="z name" style="font-size:' + mm(z * 1.15) + ';max-width:' + mm(rund ? d * 0.7 : b * 0.94) + ';white-space:nowrap;overflow:hidden;text-overflow:ellipsis">' + esc(it.name) + '</div>' : '') };
}
/** Maße für ein Etikett ohne Code: Nummer groß, Name darunter, Bezeichnung klein (wenn Platz). Werte in mm. */
function textLayout(it, v){
  const b = Number(v.b), h = Number(v.h), rund = v.form === "rund", d = Math.min(b, h);
  const W = rund ? d * 0.78 : b - 2 * Math.min(3, b * 0.06), H = rund ? d * 0.7 : h - 2 * Math.min(2.5, h * 0.08);
  const titel = anzeigeNummer(it.titel || it.bc || "");
  const mitName = !!it.name, mitZeile = !!it.zeile && H >= (mitName ? 24 : 14);
  const t = Math.max(3, Math.min(H * (mitName ? 0.36 : 0.5), W / (Math.max(1, titel.length) * 0.62), 14));
  const n = mitName ? Math.max(2.5, Math.min(H * 0.26, W / (Math.max(1, it.name.length) * 0.58), 10)) : 0;
  const z = mitZeile ? Math.max(1.8, Math.min(3, H * 0.11)) : 0;
  return { b, h, rund, W, titel, t, n, z, mitName, mitZeile };
}
function textInhalt(it, v){
  const L = textLayout(it, v), mm = x => x.toFixed(2) + "mm";
  return { cls:"hoch text" + (L.rund ? " rund" : ""), stil:"",
    html:'<div class="t" style="font-size:' + mm(L.t) + ';max-width:' + mm(L.W) + '">' + esc(L.titel) + '</div>' +
         (L.mitName ? '<div class="z name" style="font-size:' + mm(L.n) + ';max-width:' + mm(L.W) + ';margin-top:' + mm(L.n * 0.15) + '">' + esc(it.name) + '</div>' : '') +
         (L.mitZeile ? '<div class="z" style="font-size:' + mm(L.z) + ';max-width:' + mm(L.W) + ';margin-top:' + mm(L.z * 0.3) + '">' + esc(it.zeile) + '</div>' : '') };
}
/** Druckt items auf Vorlage v; start = erstes freies Feld (Bogen); test = nur Umrisse mit Feldnummern; art = "qr" oder "bar". */
function etikettenDrucken(items, v, start, kopien, test, art){
  const liste = [];
  items.forEach(it => { for(let i = 0; i < kopien; i++) liste.push(it); });
  const cache = {}, mm = x => Number(x).toFixed(2) + "mm";
  const b = Number(v.b), h = Number(v.h);
  let html = "";
  if(v.seite === "A4"){
    const jeSeite = v.sp * v.ze;
    const felder = test ? Array.from({ length:jeSeite }, (_, i) => i + 1) : Array(Math.max(0, start - 1)).fill(null).concat(liste);
    for(let i = 0; i < felder.length; i += jeSeite){
      html += '<div class="seite" style="width:210mm;height:296mm">' + (v.tasche && !test ? taschenMarken(v) : "");
      felder.slice(i, i + jeSeite).forEach((it, k) => {
        if(it === null) return;
        const sp = k % v.sp, ze = Math.floor(k / v.sp);
        if(v.tasche && !test) html += taschenBand(v, Number(v.li) + sp * (b + Number(v.ah)), Number(v.ro) + ze * (h + Number(v.av)), sp);
        const pos = "left:" + mm(Number(v.li) + sp * (b + Number(v.ah))) + ";top:" + mm(Number(v.ro) + ze * (h + Number(v.av))) + ";width:" + mm(b) + ";height:" + mm(h) + ";";
        if(test){ html += '<div class="etikett umriss hoch' + (v.form === "rund" ? " rund" : "") + '" style="' + pos + '"><span class="nr">' + it + '</span></div>'; return; }
        const c = etikettInhalt(it, v, cache, art);
        html += '<div class="etikett ' + c.cls + '" style="' + pos + c.stil + '">' + c.html + '</div>';
      });
      html += '</div>';
    }
  } else {
    (test ? [{ qr:"TEST", titel:"TEST", zeile:"Testetikett" }] : liste).forEach(it => {
      const c = etikettInhalt(it, v, cache, test ? "qr" : art);
      html += '<div class="seite" style="width:' + mm(b) + ';height:' + mm(h) + '"><div class="etikett ' + c.cls + (test ? " umriss" : "") + '" style="left:0;top:0;width:' + mm(b) + ';height:' + mm(h) + ';' + c.stil + '">' + c.html + '</div></div>';
    });
  }
  let d = $("druck"); if(!d){ d = document.createElement("div"); d.id = "druck"; document.body.appendChild(d); }
  d.innerHTML = html;
  let st = $("druckSeite"); if(!st){ st = document.createElement("style"); st.id = "druckSeite"; document.head.appendChild(st); }
  st.textContent = v.seite === "A4" ? "@page{size:A4;margin:0}" : "@page{size:" + mm(b) + " " + mm(h) + ";margin:0}";
  document.body.classList.add("drucken");
  const fertig = () => { document.body.classList.remove("drucken"); st.textContent = ""; window.removeEventListener("afterprint", fertig); };
  window.addEventListener("afterprint", fertig);
  setTimeout(() => { window.print(); setTimeout(fertig, 1500); }, 50);
}

/* ---- Eigene Vorlagen: Maße von der Packung ---- */
function vorlagenVerwalten(){
  const l = eigeneVorlagen();
  let h = '<h3>Eigene Etiketten-Arten</h3><p class="sub" style="margin-top:-6px">Maße stehen auf der Packung bzw. dem Bogen. Mit „Testseite“ auf normales Papier drucken und gegen den Bogen halten.</p>';
  h += '<div class="card liste">' + (l.length ? l.map(v => '<div class="eintrag"><div class="txt"><strong>' + esc(v.name) + '</strong><br><span class="sub">' +
        (v.form === "rund" ? "rund Ø " + v.b : v.b + " × " + v.h) + ' mm · ' + (v.seite === "A4" ? "A4 " + v.sp + " × " + v.ze : "einzeln") + '</span></div>' +
        '<div class="knoepfe"><button class="btn small" data-a="vorlageTest" data-x="' + esc(v.id) + '">Testseite</button><button class="btn small" data-a="vorlageForm" data-x="' + esc(v.id) + '">bearbeiten</button></div></div>').join("")
        : '<div class="sub">Noch keine eigene Art angelegt.</div>') + '</div>';
  h += '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="etArtAendern">Zurück</button><span class="sp"></span><button class="btn primary" data-a="vorlageForm" data-x="">Neue Etiketten-Art</button></div>';
  modal(h);
}
function vorlageForm(id){
  const v = id ? eigeneVorlagen().find(x => x.id === id) : { name:"", form:"rund", seite:"A4", b:40, h:40, sp:4, ze:6, ro:13.5, li:15, ah:5, av:5 };
  if(!v) return;
  const zahlFeld = (l, i, w) => feld(l, i, w, "number", ' step="0.01" min="0" inputmode="decimal"');
  let h = '<h3>' + (id ? "Etiketten-Art bearbeiten" : "Neue Etiketten-Art") + '</h3>';
  h += feld("Name", "vName", v.name, "text", ' placeholder="z. B. Zweckform rund 40 mm"');
  h += '<div class="grid2">' + auswahl("Form", "vForm", [["rechteck","rechteckig"],["rund","rund"]], v.form) + auswahl("Papier", "vSeite", [["A4","A4-Bogen"],["einzeln","einzeln / Rolle"]], v.seite) + '</div>';
  h += '<div class="grid2">' + zahlFeld("Breite bzw. Ø (mm)", "vB", v.b) + zahlFeld("Höhe (mm, bei rund = Ø)", "vH", v.h) + '</div>';
  h += '<p class="sub" style="margin:-4px 0 8px">Nur für A4-Bögen:</p>';
  h += '<div class="grid2">' + zahlFeld("Spalten", "vSp", v.sp) + zahlFeld("Zeilen", "vZe", v.ze) + '</div>';
  h += '<div class="grid2">' + zahlFeld("Rand oben (mm)", "vRo", v.ro) + zahlFeld("Rand links (mm)", "vLi", v.li) + '</div>';
  h += '<div class="grid2">' + zahlFeld("Abstand waagerecht (mm)", "vAh", v.ah) + zahlFeld("Abstand senkrecht (mm)", "vAv", v.av) + '</div>';
  h += '<p class="sub">Rand = vom Papierrand bis zum ersten Etikett. Abstand = Lücke zwischen zwei Etiketten.</p>';
  h += '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="vorlagenVerwalten">Zurück</button>' +
       (id ? '<button class="btn small" data-a="vorlageLoeschen" data-x="' + esc(id) + '">löschen</button>' : '') +
       '<span class="sp"></span><button class="btn primary" data-a="vorlageSpeichern" data-x="' + esc(id || "") + '">Speichern</button></div>';
  modal(h);
}
