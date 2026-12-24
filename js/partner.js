/* ===============================================================
   Partner und Verleihen (ab 22.3.0)

   Partnerschaft je Organisation: Der Werkstatt-Manager öffnet den Gruppen-
   Link einer anderen Organisation und tippt „Als Partner verbinden“.
   Verleihen (Manager, Trainer/Mechaniker) von der Rad-Seite aus, auch
   mehrere Räder auf einmal. Der Partner nimmt an (Werkstatt-Manager) und
   das Rad erscheint dort in der Räder-Liste unter „Geliehen“ (nur lesen,
   Tickets möglich). Rückgabe: Entleiher meldet, Eigentümer bestätigt oder
   holt direkt zurück. Entscheidungen stehen oben in der Räder-Liste, reine
   Infos in der Glocke.
   Datenbank: partner_verbinden, partner_liste, partner_beenden,
   leihe_anbieten, leihe_entscheiden, leihe_zurueckziehen, rueckgabe_melden,
   rueckgabe_bestaetigen, fahrerwechsel_anfragen, fahrerwechsel_entscheiden,
   leihen, kt_partner_verbinden; v_rad.leihe.
   Ab 22.17.0: Einzelstücke ohne Rad verleihen (leihe_anbieten p_stuecke),
   eigene Teile am Leihrad (gehen bei der Rückgabe zurück), Ticket an den
   Eigentümer abgeben (ticket_an_eigentuemer, js/aktionen.js), Eigentum
   übertragen (eigentum_anbieten, eigentum_annehmen).
   ===============================================================*/
let leihCache;        // undefined | "laedt" | "fehler" | [Leihen aus eigener Sicht]
let leihStand = 0;
let partnerCache;     // undefined | "laedt" | "fehler" | [Partner]
let partnerOffen = null;   // aufgeklappter Partner (Mehr › Partner)
let uebLeihe = null;  // nächste Übergabe gehört zu dieser Leihe (js/fotos.js)

const LEIH_STATUS = { angeboten:"angeboten", verliehen:"verliehen", rueckgabe_gemeldet:"Rückgabe gemeldet", zurueck:"zurück", abgelehnt:"abgelehnt", zurueckgezogen:"zurückgezogen", uebertragen:"übernommen" };
const LEIH_LAEUFT = ["angeboten", "verliehen", "rueckgabe_gemeldet"];

function leihTeam(){ return darf("arbeiten") || rolle() === "geschaeftsstelle"; }
function leihNeuLaden(){ leihCache = undefined; partnerCache = undefined; }
async function leihLaden(){
  if(leihCache === "laedt") return;
  leihCache = "laedt";
  try{ leihCache = await rpc("leihen") || []; }
  catch(e){ leihCache = "fehler"; }
  leihStand = Date.now();
  if(!modalOffen()) render();
}
async function partnerLaden(dann){
  if(partnerCache === "laedt") return;
  partnerCache = "laedt";
  try{ partnerCache = await rpc("partner_liste") || []; }
  catch(e){ partnerCache = "fehler"; }
  if(dann) dann(); else if(!modalOffen()) render();
}
/** Leihen (höchstens alle 5 Minuten neu, nach eigenen Änderungen sofort) */
function leihListe(){
  if(!leihTeam() || offline) return [];
  if((leihCache === undefined || (Date.now() - leihStand > 5 * 60e3 && leihCache !== "laedt")) && DB) setTimeout(leihLaden, 0);
  return Array.isArray(leihCache) ? leihCache : [];
}
function leihRaederText(l){
  return l.raeder.map(r => r.bezeichnung + " (" + r.id + ")")
    .concat((l.teile || []).map(t => t.typ + (t.marke ? " " + t.marke : "") + " (" + t.nummer + ")")).join(", ");
}
/** Laufende Leihe eines eigenen Einzelstücks (ab 22.17.0) oder null */
function stueckLeihe(nr){
  return leihListe().find(l => LEIH_LAEUFT.indexOf(l.status) >= 0 && (l.teile || []).some(t => t.nummer === nr)) || null;
}
function meineStandorte(){
  const st = (aktiveSitzung() || {}).standorte || [], hier = st.find(x => x.id === GERAET.standort);
  return hier && hier.organisation_id ? st.filter(x => x.organisation_id === hier.organisation_id) : st.filter(x => x.id === GERAET.standort);
}

/* ---------- Entscheidungen oben in der Räder-Liste ---------- */
function leihEntscheidungen(){
  const l = leihListe(), mgr = darf("manager");
  let h = "";
  const karte = (text, knoepfe) => '<div class="card" style="border-color:#E8B04B;background:#FFF8EC"><div>' + text + '</div>' +
    (knoepfe ? '<div class="row wrapr" style="gap:8px;margin-top:8px">' + knoepfe + '</div>' : '') + '</div>';
  l.filter(x => x.richtung === "geliehen" && x.status === "angeboten").forEach(x => {
    h += karte('<strong>Leihangebot von ' + esc(x.partner) + '</strong><br><span class="sub">' + esc(leihRaederText(x)) +
               (x.wunsch_rueckgabe ? ' · Rückgabe gewünscht bis ' + esc(deLang(x.wunsch_rueckgabe)) : '') + (x.notiz ? ' · ' + esc(x.notiz) : '') + '</span>',
      mgr ? '<button class="btn small primary" data-a="leihAnnehmen" data-x="' + x.id + '">Annehmen</button><button class="btn small" data-a="leihAblehnen" data-x="' + x.id + '">Ablehnen</button>'
          : '<span class="sub">Annehmen kann ein Werkstatt-Manager.</span>');
  });
  l.filter(x => x.richtung === "geliehen" && x.status === "verliehen" && x.eigentum_angeboten).forEach(x => {
    h += karte('<strong>' + esc(x.partner) + ' bietet euch das Geliehene zum Übernehmen an</strong><br><span class="sub">' + esc(leihRaederText(x)) +
               ' · gehört danach euch und bekommt euer Kürzel. Die QR-Etiketten gelten weiter, der Fahrer wird ausgetragen.</span>',
      mgr ? '<button class="btn small primary" data-a="eigentumAnnehmen" data-x="' + x.id + '">Übernehmen</button><button class="btn small" data-a="eigentumAblehnen" data-x="' + x.id + '">Nein, danke</button>'
          : '<span class="sub">Entscheiden kann ein Werkstatt-Manager.</span>');
  });
  l.filter(x => x.richtung === "verliehen" && x.status === "rueckgabe_gemeldet").forEach(x => {
    h += karte('<strong>' + esc(x.partner) + ' meldet die Rückgabe</strong><br><span class="sub">' + esc(leihRaederText(x)) + '</span>',
      mgr ? '<button class="btn small primary" data-a="rueckgabeBestaetigen" data-x="' + x.id + '">Empfang bestätigen</button>'
          : '<span class="sub">Bestätigen kann ein Werkstatt-Manager.</span>');
  });
  // Geliehene Einzelstücke ohne Rad (ab 22.17.0): stehen nicht in der Teile-Liste, darum hier
  l.filter(x => x.richtung === "geliehen" && x.status === "verliehen" && !x.raeder.length && (x.teile || []).length).forEach(x => {
    h += '<div class="card"><strong>Geliehen von ' + esc(x.partner) + '</strong><br><span class="sub">' + esc(leihRaederText(x)) +
         (x.wunsch_rueckgabe ? ' · zurück bis ' + esc(deLang(x.wunsch_rueckgabe)) : '') + (x.notiz ? ' · ' + esc(x.notiz) : '') + '</span>' +
         (mgr && !offline ? '<div class="row wrapr" style="gap:8px;margin-top:8px"><button class="btn small" data-a="rueckgabeMelden" data-x="' + x.id + '">Rückgabe melden</button></div>' : '') + '</div>';
  });
  l.filter(x => x.richtung === "verliehen").forEach(x => (x.fahrerwechsel || []).forEach(f => {
    const r = x.raeder.find(y => y.id === f.rad_id) || { id:f.rad_id, bezeichnung:"" };
    h += karte('<strong>' + esc(x.partner) + ' fragt einen Fahrerwechsel an</strong><br><span class="sub">' + esc(r.bezeichnung + " (" + r.id + ")") + ': ' + esc(f.notiz) + '</span>',
      mgr ? '<button class="btn small primary" data-a="fwJa" data-x="' + f.id + '|' + esc(f.rad_id) + '">Genehmigen</button><button class="btn small" data-a="fwNein" data-x="' + f.id + '">Ablehnen</button>'
          : '<span class="sub">Entscheiden kann ein Werkstatt-Manager.</span>');
  }));
  return h;
}

/* ---------- Rad-Seite ---------- */
/** Karte zur Leihe auf der Rad-Seite (verliehen bzw. geliehen) oder Knopf „Verleihen“ */
function leihKarte(r){
  const L = r.leihe, mgr = darf("manager");
  if(!L){
    if(!darf("arbeiten") || !r.aktiv || offline) return "";
    return '<div class="row wrapr" style="gap:8px;margin:-4px 0 12px"><button class="btn small" data-a="leihForm" data-x="' + esc(r.id) + '">Verleihen …</button></div>';
  }
  const x = leihListe().find(y => y.id === L.id);
  let h = '<div class="card" style="border-color:#E8B04B;background:#FFF8EC">';
  if(L.richtung === "geliehen"){
    h += '<span class="lbl">Geliehen</span><strong>von ' + esc(L.partner_name) + ' (' + esc(L.partner) + ')</strong>' +
         '<p class="sub" style="margin:4px 0 0">' + esc([L.fahrer ? "Fahrer: " + L.fahrer : "ohne Fahrer", L.seit ? "seit " + deLang(L.seit) : "",
                                                     L.wunsch_rueckgabe ? "Rückgabe gewünscht bis " + deLang(L.wunsch_rueckgabe) : ""].filter(Boolean).join(" · ")) + '</p>';
    const tkE = x ? (x.tickets || []).filter(t => t.rad_id === r.id) : [];
    if(tkE.length) h += '<p class="sub" style="margin:8px 0 0"><strong>Tickets beim Eigentümer:</strong> ' + tkE.map(t => esc(t.problem.split("\n")[0]) + ' (' + esc(t.status) + ')').join(" · ") + '</p>';
    if(L.eigentum_angeboten && L.status === "verliehen") h += '<p style="margin:6px 0 0"><span class="chip warn">Zum Übernehmen angeboten</span> <span class="sub">Entscheidung oben in der Räder-Liste.</span></p>';
    if(L.status === "rueckgabe_gemeldet") h += '<p class="sub" style="margin:6px 0 0">Rückgabe gemeldet — der Eigentümer bestätigt den Empfang.</p>';
    else if(!offline){
      h += '<div class="row wrapr" style="gap:8px;margin-top:8px">' +
           (darf("arbeiten") ? '<button class="btn small" data-a="fwAnfragen" data-x="' + L.id + '|' + esc(r.id) + '">Fahrerwechsel anfragen</button>' : '') +
           (mgr ? '<button class="btn small" data-a="rueckgabeMelden" data-x="' + L.id + '">Rückgabe melden</button>' : '') + '</div>';
    }
    h += '<p class="sub" style="margin:8px 0 0">Nur lesen: Fahrer und Daten pflegt der Eigentümer. Tickets legt ihr wie gewohnt an oder gebt sie an den Eigentümer ab. Eigene Teile könnt ihr unten anbauen, sie kommen bei der Rückgabe zurück in eure Werkstatt.</p>';
  } else {
    h += '<span class="lbl">' + (L.status === "angeboten" ? "Angeboten" : "Verliehen") + '</span><strong>an ' + esc(L.partner_name) + ' (' + esc(L.partner) + ')</strong>' +
         '<p class="sub" style="margin:4px 0 0">' + esc([L.seit ? "seit " + deLang(L.seit) : "wartet auf Annahme", x && x.standort ? "steht in " + x.standort : "",
                                                     L.wunsch_rueckgabe ? "Rückgabe gewünscht bis " + deLang(L.wunsch_rueckgabe) : ""].filter(Boolean).join(" · ")) + '</p>';
    if(L.status === "rueckgabe_gemeldet") h += '<p style="margin:6px 0 0"><span class="chip warn">Rückgabe gemeldet</span></p>';
    const tk = x ? (x.tickets || []).filter(t => t.rad_id === r.id) : [];
    if(tk.length) h += '<p class="sub" style="margin:8px 0 0"><strong>Tickets beim Partner:</strong> ' + tk.map(t => esc(t.problem) + ' (' + esc(t.status) + ')').join(" · ") + '</p>';
    if(!offline){
      h += '<div class="row wrapr" style="gap:8px;margin-top:8px">';
      if(L.status === "angeboten") h += '<button class="btn small" data-a="leihZurueckziehen" data-x="' + L.id + '">Angebot zurückziehen</button>';
      else if(mgr) h += '<button class="btn small" data-a="rueckgabeBestaetigen" data-x="' + L.id + '">' + (L.status === "rueckgabe_gemeldet" ? "Empfang bestätigen" : "Zurückholen") + '</button>';
      if(mgr && L.status === "verliehen")   // ab 22.17.0
        h += L.eigentum_angeboten ? '<button class="btn small" data-a="eigentumZurueck" data-x="' + L.id + '">Übertragung zurückziehen</button>'
                                  : '<button class="btn small" data-a="eigentumAnbieten" data-x="' + L.id + '">Eigentum übertragen …</button>';
      h += '</div>';
      if(L.eigentum_angeboten && L.status === "verliehen") h += '<p class="sub" style="margin:6px 0 0">Übertragung angeboten — ' + esc(L.partner_name) + ' entscheidet.</p>';
    }
  }
  return h + '</div>';
}

/* ---------- Verleihen ---------- */
function leihForm(radId, vor){
  if(!Array.isArray(partnerCache)) return partnerLaden(() => leihForm(radId, vor));
  vor = vor || [];   // schon angekreuzt (Mehrfachauswahl in der Radliste, ab 22.14.0)
  const r = rad(radId); if(!r) return;
  let h = '<h3>Verleihen</h3><p class="sub" style="margin-top:-6px">' + esc(r.bezeichnung + " (" + r.id + ")") + (r.fahrer ? ' · Fahrer ' + esc(r.fahrer) + ' geht mit' : '') + '</p>';
  // Ab 22.16.0 auch an Werkstätten, die noch kein Partner sind: per Leih-Link
  h += '<div class="feld"><span class="lbl">An</span><select id="leihPartner">' + partnerCache.map(p => '<option value="' + p.id + '">' + esc(p.name) + ' (' + esc(p.kuerzel) + ')</option>').join("") +
       '<option value="link"' + (partnerCache.length ? '' : ' selected') + '>Andere Werkstatt (per Link)</option></select></div>' +
       '<p class="sub" style="margin-top:-6px">Per Link: Der Werkstatt-Manager der anderen Werkstatt öffnet ihn und nimmt die Räder an. Damit seid ihr auch Partner. Nutzt sie die App noch nicht, meldet sie sich vorher kostenlos an.</p>';
  const weitere = (DB.raeder || []).filter(x => x.id !== r.id && x.aktiv && !x.leihe);
  if(weitere.length){
    h += '<div class="feld"><span class="lbl">Weitere Räder mitgeben (optional)</span><div class="wahl-liste" style="max-height:200px;overflow:auto">' +
         weitere.map(x => '<label class="wahl-zeile"><input type="checkbox" class="leihRad" value="' + esc(x.id) + '"' + (vor.indexOf(x.id) >= 0 ? ' checked' : '') + '> <strong>' + esc(x.id) + '</strong> ' + esc(x.bezeichnung) + (x.fahrer ? ' <span class="sub">· ' + esc(x.fahrer) + '</span>' : '') + '</label>').join("") + '</div></div>';
  }
  h += feld("Rückgabe gewünscht bis (optional)", "leihWunsch", "", "date") + feld("Notiz (optional)", "leihNotiz", "", "text", ' maxlength="200" placeholder="z. B. für das GC-Wochenende"') +
       '<p class="sub">Der Partner nimmt das Angebot an und sieht das Rad danach in seiner Liste. Weiterverleihen geht nicht.</p>' +
       '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="leihOk" data-x="' + esc(r.id) + '">Anbieten</button></div>';
  modal(h);
}
/** Einzelstück ohne Rad verleihen (ab 22.17.0), nur an Partner */
function leihStueckForm(nr){
  if(!Array.isArray(partnerCache)) return partnerLaden(() => leihStueckForm(nr));
  const s = stueckNr(nr); if(!s) return;
  let h = '<h3>Verleihen</h3><p class="sub" style="margin-top:-6px">' + esc(s.nummer + " · " + s.typ + (s.marke ? " · " + s.marke : "")) + '</p>';
  if(!partnerCache.length)
    return modal(h + '<p class="sub">Ausrüstungsteile verleiht ihr an Partner-Werkstätten. Verbindet euch zuerst (Mehr › Partner) oder verleiht ein Rad per Link.</p><button class="btn voll" data-a="modalZu">Schließen</button>');
  h += '<div class="feld"><span class="lbl">An</span><select id="leihPartner">' + partnerCache.map(p => '<option value="' + p.id + '">' + esc(p.name) + ' (' + esc(p.kuerzel) + ')</option>').join("") + '</select></div>';
  const kat = stueckKategorie(nr);
  const weitere = (DB.stueck || []).filter(x => x.nummer !== nr && !x.rad_id && !x.sportler_id && x.ort !== "ausgemustert" && stueckKategorie(x.nummer) === kat && !stueckLeihe(x.nummer));
  if(weitere.length){
    h += '<div class="feld"><span class="lbl">Weitere mitgeben (optional)</span><div class="wahl-liste" style="max-height:200px;overflow:auto">' +
         weitere.map(x => '<label class="wahl-zeile"><input type="checkbox" class="leihStueck" value="' + esc(x.nummer) + '"> <strong>' + esc(x.nummer) + '</strong> ' + esc(x.typ) + (x.marke ? ' <span class="sub">· ' + esc(x.marke) + '</span>' : '') + '</label>').join("") + '</div></div>';
  }
  h += feld("Rückgabe gewünscht bis (optional)", "leihWunsch", "", "date") + feld("Notiz (optional)", "leihNotiz", "", "text", ' maxlength="200"') +
       '<p class="sub">Das Stück bleibt in eurer Liste und ist als verliehen markiert. Der Partner nimmt an und meldet später die Rückgabe.</p>' +
       '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="leihStueckOk" data-x="' + esc(nr) + '">Anbieten</button></div>';
  modal(h);
}
/** Hinweis am Einzelstück (js/inventar.js): verliehen bzw. „Verleihen …“ */
function stueckLeihHinweis(s){
  const L = stueckLeihe(s.nummer);
  if(L) return '<p style="margin:0 0 8px"><span class="chip warn">' + (L.status === "angeboten" ? "angeboten" : L.status === "rueckgabe_gemeldet" ? "Rückgabe gemeldet" : "verliehen") +
               ' an ' + esc(L.kuerzel) + '</span> <span class="sub">' + esc(L.partner) + (L.wunsch_rueckgabe ? ' · zurück bis ' + esc(deLang(L.wunsch_rueckgabe)) : '') + '</span></p>' +
               '<div class="row wrapr" style="gap:8px;margin:0 0 8px">' + (offline ? '' : L.status === "angeboten"
                 ? '<button class="btn small" data-a="leihZurueckziehen" data-x="' + L.id + '">Angebot zurückziehen</button>'
                 : darf("manager") ? '<button class="btn small" data-a="rueckgabeBestaetigen" data-x="' + L.id + '">' + (L.status === "rueckgabe_gemeldet" ? "Empfang bestätigen" : "Zurückholen") + '</button>' : '') + '</div>';
  return "";
}
function stueckVerleihbar(s){ return darf("arbeiten") && !offline && !s.rad_id && !s.sportler_id && s.ort !== "ausgemustert" && !stueckLeihe(s.nummer); }
/** Anmeldeseite bei einem Leih-Link (ab 22.16.0) */
function leihLinkKarte(L, wo){
  const n = (L.raeder || []).length;
  let h = '<div class="card"><h3 style="margin:0 0 6px">Räder zum Leihen</h3><p class="sub" style="margin-top:0">' + wo + ' möchte euch ' +
          (n === 1 ? 'ein Rad' : n + ' Räder') + ' leihen' + (L.wunsch ? ', Rückgabe bis ' + deLang(L.wunsch) : '') + '.</p>';
  if(n) h += '<div class="liste" style="margin-bottom:10px">' + L.raeder.map(r => '<div class="eintrag"><div class="txt"><strong>' + esc(r.bezeichnung) + '</strong> <span class="sub">' + esc(r.typ || "") + '</span></div></div>').join("") + '</div>';
  if(L.notiz) h += '<p class="sub">Notiz: ' + esc(L.notiz) + '</p>';
  if(sitzungen().length)
    h += '<p class="sub">Annehmen kann der Werkstatt-Manager. Die Räder kommen an den gerade gewählten Standort, und eure Werkstätten sind danach Partner.</p>' +
         '<div class="row" style="gap:8px"><button class="btn" data-a="linkWeg">Nicht jetzt</button><span class="sp"></span><button class="btn primary" data-a="leihLinkAnnehmen">Räder annehmen</button></div>';
  else
    h += '<p class="sub">Zum Annehmen bitte zuerst als Werkstatt-Manager anmelden und den Link danach noch einmal öffnen. Nutzt ihr die App noch nicht, könnt ihr eure Werkstatt kostenlos anmelden.</p>' +
         '<div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" data-a="linkWeg">Zur Anmeldung</button><span class="sp"></span><button class="btn primary" data-a="regStart">Neue Werkstatt anmelden</button></div>';
  return h + '</div>';
}
async function leihAktion(fn, args, meldung){
  if(offline){ toast("Offline — erst wieder mit Netz.", true); return false; }
  sperren(true);
  try{ await rpc(fn, args); }
  catch(e){ toast(e.message, true); return false; }
  finally{ sperren(false); }
  leihNeuLaden(); leihStand = 0;
  modalZu();
  try{ await ladeAlles(); }catch(e){}
  render();
  if(meldung) toast(meldung);
  return true;
}
/** Nach dem Anbieten bzw. Zurücknehmen: Übergabe festhalten? (freiwillig) */
function leihUebergabeFrage(art, leiheId, radId){
  modal('<h3>' + (art === "ausgabe" ? "Übergabe festhalten?" : "Rücknahme festhalten?") + '</h3>' +
        '<p class="sub">Zustand, Notiz und Fotos zu ' + esc(mZielText("rad", radId)) + ' festhalten. Das ist freiwillig' + (art === "ausgabe" ? ', der Partner sieht das Protokoll' : '') + '.</p>' +
        '<div class="row" style="gap:8px"><button class="btn" data-a="uebUeberspringen">Überspringen</button><span class="sp"></span>' +
        '<button class="btn primary" data-a="leihUeb" data-x="' + esc(art + "|" + leiheId + "|" + radId) + '">Festhalten</button></div>');
}

/* ---------- Mehr › Partner ---------- */
function partnerView(){
  if(partnerCache === undefined) setTimeout(() => partnerLaden(), 0);
  const mgr = darf("manager");
  let h = '<p class="sub" style="margin-top:0">Partner-Werkstätten könnt ihr Räder leihen und von ihnen leihen. Verbinden: Schickt der anderen Werkstatt euren Gruppen-Link, deren Werkstatt-Manager öffnet ihn und tippt „Als Partner verbinden“ — oder umgekehrt.</p>';
  if(mgr) h += '<button class="btn small" style="margin-bottom:12px" data-a="gruppenLink">Unseren Gruppen-Link zeigen</button>';
  if(partnerCache === undefined || partnerCache === "laedt") return h + '<div class="leer">lädt…</div>';
  if(partnerCache === "fehler") return h + '<div class="leer">Konnte nicht geladen werden. <button class="btn small" data-a="geheMehr" data-x="partner">nochmal</button></div>';
  if(!partnerCache.length) return h + '<div class="leer">Noch keine Partner.</div>';
  const l = leihListe();
  h += '<div class="card" style="padding-top:2px;padding-bottom:2px">';
  partnerCache.forEach(p => {
    const offen = partnerOffen === p.id;
    h += '<button class="zeile-btn" data-a="partnerAuf" data-x="' + p.id + '"><span class="txt"><span class="titel">' + esc(p.name) + ' <span class="sub" style="font-weight:400">' + esc(p.kuerzel) + '</span></span>' +
         '<span class="sub" style="font-size:13px">seit ' + esc(deLang(p.seit)) + ' · ' + p.verliehen + ' verliehen · ' + p.geliehen + ' geliehen</span></span>' + SVG_PFEIL + '</button>';
    if(offen){
      const mit = l.filter(x => x.partner_id === p.id);
      h += '<div style="padding:4px 0 12px">';
      if(!mit.length) h += '<p class="sub" style="margin:0">Keine Leihen in den letzten 90 Tagen.</p>';
      mit.forEach(x => {
        h += '<div class="eintrag row" style="gap:8px;margin:6px 0"><div class="txt" style="flex:1"><strong>' + (x.richtung === "verliehen" ? "an " : "von ") + esc(p.kuerzel) + '</strong> · ' + esc(leihRaederText(x)) +
             '<br><span class="sub">' + esc(LEIH_STATUS[x.status] || x.status) + (x.verliehen_am ? ' · seit ' + esc(deLang(x.verliehen_am)) : '') +
             (x.zurueck_am ? ' · zurück ' + esc(deLang(x.zurueck_am)) : '') + (x.standort && x.status !== "zurueck" ? ' · ' + esc(x.standort) : '') + '</span></div>' +
             (x.status !== "zurueck" && x.raeder.length === 1 && rad(x.raeder[0].id) ? '<div class="knoepfe"><button class="btn small" data-a="radAuf" data-x="' + esc(x.raeder[0].id) + '">öffnen</button></div>' : '') + '</div>';
      });
      if(mgr) h += '<button class="btn small" style="margin-top:6px" data-a="partnerBeenden" data-x="' + p.id + '">Partnerschaft beenden</button>';
      h += '</div>';
    }
  });
  return h + '</div>';
}

/* ---------- Kostenträger, der selbst Organisation ist ---------- */
function ktPartnerForm(ktId){
  if(!Array.isArray(partnerCache)) return partnerLaden(() => ktPartnerForm(ktId));
  const s = (DB.sportler || []).find(x => x.id === Number(ktId)); if(!s) return;
  const raeder = (DB.raeder || []).filter(r => r.eigentuemer_id === s.id && r.aktiv && !r.leihe);
  let h = '<h3>' + esc(s.name) + ' als Partner</h3>';
  if(!partnerCache.length){
    h += '<p class="sub">Ist ' + esc(s.name) + ' selbst mit einer Werkstatt in der App? Dann verbindet euch zuerst als Partner (Mehr › Partner). Danach können die Räder hier übergehen.</p>';
    return modal(h + '<button class="btn voll" data-a="modalZu">Schließen</button>');
  }
  h += '<p class="sub" style="margin-top:-6px">Die ' + raeder.length + (raeder.length === 1 ? ' Rad' : ' Räder') + ' von ' + esc(s.name) + ' gehören danach der Partner-Organisation und stehen als Leihe weiter bei euch. Der Partner sieht sie und ihre Tickets.</p>' +
       '<div class="feld"><span class="lbl">Partner-Organisation</span><select id="ktPartner">' + partnerCache.map(p => '<option value="' + p.id + '">' + esc(p.name) + ' (' + esc(p.kuerzel) + ')</option>').join("") + '</select></div>' +
       (raeder.length ? '<p class="sub">' + esc(raeder.map(r => r.id).join(", ")) + '</p>' : '<p class="sub">Dieser Kostenträger hat gerade keine Räder.</p>') +
       '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span>' +
       (raeder.length ? '<button class="btn primary" data-a="ktPartnerOk" data-x="' + s.id + '">Räder übergeben</button>' : '') + '</div>';
  modal(h);
}

/* ---------- Aktionen ---------- */
Object.assign(A, {
  leihForm: x => leihForm(x),
  leihOk: async x => {
    const partner = Number(($("leihPartner") || {}).value);
    const raeder = [x].concat(Array.from(document.querySelectorAll(".leihRad:checked")).map(c => c.value));
    const wunsch = ($("leihWunsch") || {}).value || null, notiz = ($("leihNotiz") || {}).value || null;
    if(offline){ toast("Offline — erst wieder mit Netz.", true); return; }
    if((($("leihPartner") || {}).value) === "link"){   // Leih-Link (ab 22.16.0)
      sperren(true);
      let r;
      try{ r = await rpc("leih_link", { p_raeder:raeder, p_wunsch:wunsch, p_notiz:notiz }); }
      catch(e){ toast(e.message, true); return; }
      finally{ sperren(false); }
      linkZeigen("Leih-Link für " + raeder.length + (raeder.length === 1 ? " Rad" : " Räder"), linkUrl(r.token),
        'Gilt bis ' + de(r.gueltig_bis) + ' und nur einmal. Schick ihn dem Werkstatt-Manager der anderen Werkstatt. Wenn er annimmt, seid ihr Partner und die Räder stehen bei ihm unter „Geliehen“. Bis dahin bleiben sie bei euch.');
      return;
    }
    let id;
    sperren(true);
    try{ id = await rpc("leihe_anbieten", { p_partner:partner, p_raeder:raeder, p_wunsch:wunsch, p_notiz:notiz }); }
    catch(e){ toast(e.message, true); return; }
    finally{ sperren(false); }
    leihNeuLaden(); leihStand = 0;
    try{ await ladeAlles(); }catch(e){}
    render();
    toast(raeder.length === 1 ? "Angeboten" : raeder.length + " Räder angeboten");
    leihUebergabeFrage("ausgabe", id, x);
  },
  leihStueck: x => leihStueckForm(x),
  leihStueckOk: async x => {
    const stuecke = [x].concat(Array.from(document.querySelectorAll(".leihStueck:checked")).map(c => c.value));
    const ok = await leihAktion("leihe_anbieten", { p_partner:Number(($("leihPartner") || {}).value), p_raeder:[], p_stuecke:stuecke,
                                                    p_wunsch:($("leihWunsch") || {}).value || null, p_notiz:($("leihNotiz") || {}).value || null },
                                stuecke.length === 1 ? "Angeboten" : stuecke.length + " Stück angeboten");
    if(ok) leihLaden();
  },
  eigentumAnbieten: x => {
    const l = leihListe().find(y => y.id === Number(x));
    modal('<h3>Eigentum übertragen?</h3><p class="sub">' + esc(l ? leihRaederText(l) : "") + '</p>' +
          '<p class="sub">Nimmt ' + esc(l ? l.partner : "der Partner") + ' an, gehört alles danach dem Partner: Räder mit den Teilen daran und die Ausrüstungsteile wandern zu ihm, bekommen sein Kürzel und verschwinden bei euch. Der Fahrer wird ausgetragen. Erledigte Tickets und Übergaben bleiben bei euch im Verlauf.</p>' +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="eigentumAnbietenOk" data-x="' + esc(x) + '">Anbieten</button></div>');
  },
  eigentumAnbietenOk: x => leihAktion("eigentum_anbieten", { p_leihe:Number(x), p_ja:true }, "Angeboten — der Partner entscheidet"),
  eigentumZurueck: x => leihAktion("eigentum_anbieten", { p_leihe:Number(x), p_ja:false }, "Übertragung zurückgezogen"),
  eigentumAnnehmen: x => {
    if(!confirm("Übernehmen? Alles gehört danach euch und bekommt euer Kürzel.")) return;
    leihAktion("eigentum_annehmen", { p_leihe:Number(x), p_annehmen:true }, "Übernommen — steht jetzt bei euch unter den eigenen Rädern bzw. Teilen");
  },
  eigentumAblehnen: x => leihAktion("eigentum_annehmen", { p_leihe:Number(x), p_annehmen:false }, "Abgelehnt — die Leihe läuft weiter"),
  leihUeb: x => { const p = x.split("|"); uebLeihe = Number(p[1]); A.uebNeu(p[0] + "|rad|" + p.slice(2).join("|")); },
  leihZurueckziehen: x => { if(confirm("Angebot zurückziehen?")) leihAktion("leihe_zurueckziehen", { p_leihe:Number(x) }, "Angebot zurückgezogen"); },
  leihAnnehmen: x => {
    const st = meineStandorte();
    if(st.length <= 1) return leihAktion("leihe_entscheiden", { p_leihe:Number(x), p_annehmen:true, p_standort:GERAET.standort }, "Angenommen — die Räder stehen jetzt unter „Geliehen“");
    modal('<h3>Leihe annehmen</h3><div class="feld"><span class="lbl">Wo steht das Rad?</span><select id="leihStandort">' +
          st.map(s => '<option value="' + s.id + '"' + (s.id === GERAET.standort ? " selected" : "") + '>' + esc(s.name) + '</option>').join("") + '</select></div>' +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="leihAnnehmenOk" data-x="' + esc(x) + '">Annehmen</button></div>');
  },
  leihAnnehmenOk: x => leihAktion("leihe_entscheiden", { p_leihe:Number(x), p_annehmen:true, p_standort:Number($("leihStandort").value) }, "Angenommen"),
  leihAblehnen: x => { if(confirm("Leihangebot ablehnen?")) leihAktion("leihe_entscheiden", { p_leihe:Number(x), p_annehmen:false, p_standort:null }, "Abgelehnt"); },
  rueckgabeMelden: x => { if(confirm("Rückgabe melden? Der Eigentümer bestätigt danach den Empfang.")) leihAktion("rueckgabe_melden", { p_leihe:Number(x) }, "Rückgabe gemeldet"); },
  rueckgabeBestaetigen: async x => {
    const l = leihListe().find(y => y.id === Number(x)), r = view.rad ? rad(view.rad) : null;
    const gemeldet = (l && l.status === "rueckgabe_gemeldet") || (r && r.leihe && r.leihe.status === "rueckgabe_gemeldet");
    if(!confirm(gemeldet ? "Empfang bestätigen? Das Rad ist dann wieder bei euch." : "Rad zurückholen? Die Leihe endet sofort.")) return;
    const ok = await leihAktion("rueckgabe_bestaetigen", { p_leihe:Number(x) }, gemeldet ? "Empfang bestätigt" : "Zurückgeholt");
    const eins = l && l.raeder.length === 1 ? l.raeder[0].id : (r && r.leihe && r.leihe.id === Number(x) ? r.id : null);
    if(ok && eins && darf("arbeiten")) leihUebergabeFrage("rueckgabe", Number(x), eins);
  },
  fwAnfragen: x => {
    const p = x.split("|");
    modal('<h3>Fahrerwechsel anfragen</h3><p class="sub" style="margin-top:-6px">Der Eigentümer entscheidet und trägt den Fahrer ein.</p>' +
          feld("Wer soll das Rad fahren, ab wann?", "fwNotiz", "", "text", ' maxlength="300"') +
          '<div class="row wrapr" style="gap:8px"><button class="btn" data-a="modalZu">Abbrechen</button><span class="sp"></span><button class="btn primary" data-a="fwAnfragenOk" data-x="' + esc(x) + '">Anfragen</button></div>');
  },
  fwAnfragenOk: x => { const p = x.split("|"); leihAktion("fahrerwechsel_anfragen", { p_leihe:Number(p[0]), p_rad:p.slice(1).join("|"), p_notiz:($("fwNotiz") || {}).value || "" }, "Angefragt"); },
  fwJa: async x => {
    const p = x.split("|");
    if(await leihAktion("fahrerwechsel_entscheiden", { p_id:Number(p[0]), p_ja:true }, "Genehmigt — bitte den neuen Fahrer am Rad eintragen")){
      view.tab = "raeder"; view.rad = p.slice(1).join("|"); render(); window.scrollTo(0, 0);
    }
  },
  fwNein: x => leihAktion("fahrerwechsel_entscheiden", { p_id:Number(x), p_ja:false }, "Abgelehnt"),
  partnerAuf: x => { partnerOffen = partnerOffen === Number(x) ? null : Number(x); render(); },
  partnerBeenden: x => { if(confirm("Partnerschaft beenden? Verleihen geht danach erst nach neuem Verbinden.")) leihAktion("partner_beenden", { p_org:Number(x) }, "Partnerschaft beendet"); },
  /* Leih-Link annehmen (ab 22.16.0): angemeldet als Werkstatt-Manager der anderen Werkstatt */
  leihLinkAnnehmen: async () => {
    if(!anm || !anm.token) return;
    sperren(true);
    try{
      const r = await rpc("leih_link_annehmen", { p_token:anm.token });
      anm = null; try{ history.replaceState(null, "", location.pathname + location.search); }catch(e){}
      leihNeuLaden();
      try{ await ladeAlles(); }catch(e){}
      toast((r.anzahl === 1 ? "1 Rad" : r.anzahl + " Räder") + " von " + r.organisation + " angenommen");
      view.tab = "raeder"; view.rad = null; render();
    }catch(e){ anm.fehler = e.message; anmeldungZeigen(); }
    finally{ sperren(false); }
  },
  partnerVerbinden: async () => {
    if(!anm || !anm.token) return;
    sperren(true);
    try{
      const r = await rpc("partner_verbinden", { p_token:anm.token });
      anm = null; try{ history.replaceState(null, "", location.pathname + location.search); }catch(e){}
      leihNeuLaden();
      toast("Partner verbunden: " + r.organisation);
      view.tab = "mehr"; view.mehr = "partner"; render();
    }catch(e){ anm.fehler = e.message; anmeldungZeigen(); }
    finally{ sperren(false); }
  },
  ktPartner: x => ktPartnerForm(x),
  ktPartnerOk: async x => {
    if(!confirm("Die Räder gehören danach der Partner-Organisation. Fortfahren?")) return;
    leihAktion("kt_partner_verbinden", { p_kt:Number(x), p_partner:Number($("ktPartner").value) }, "Räder übergeben — sie stehen jetzt als Leihe bei euch");
  }
});
