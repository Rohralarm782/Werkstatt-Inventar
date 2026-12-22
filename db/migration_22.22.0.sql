-- =====================================================================
-- Migration 22.22.0 — Datensicherung zum Herunterladen mit Erinnerung
-- Vorher gelaufen sein muss: migration_22.19.1.sql
-- (22.20.x und 22.21.0 hatten keine Migration)
--
-- Neue Tabellen sicherung_stand (je Standort) und sicherung_einstellung
-- (je Konto); neue Funktionen sicherung_info, sicherung_einstellen,
-- sicherung_erledigt, sicherung_daten; ich() liefert „sicherung“ mit.
-- Vorhandene Daten bleiben unverändert.
-- =====================================================================
begin;

-- Sicherung zum Herunterladen: Die App baut aus sicherung_daten() eine
-- Excel-Datei. Gemerkt wird je Standort nur, wann und von wem zuletzt
-- gesichert wurde. Wie oft erinnert wird, stellt jeder Manager für sich
-- ein (Wochen, 0 = nie, ohne Zeile: 2). Erinnert wird nur, wenn sich seit
-- der letzten Sicherung etwas geändert hat.
create table sicherung_stand (
  standort_id    bigint primary key references standort (id) on delete cascade,
  gesichert_am   timestamptz not null,                                  -- Stand der Daten in der Datei
  konto_id       bigint references konto (id) on delete set null,
  gesichert_von  text
);
create table sicherung_einstellung (
  konto_id  bigint primary key references konto (id) on delete cascade,
  wochen    integer not null default 2 check (wochen >= 0)              -- 0 = nie erinnern
);
alter table sicherung_stand enable row level security;
alter table sicherung_einstellung enable row level security;
revoke all on sicherung_stand, sicherung_einstellung from public, anonymous, authenticated;

-- Für den Hinweis in der App: nur für Manager des gewählten Standorts, sonst null.
create or replace function sicherung_info() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := akt_standort();
  v_org    bigint := akt_org();
  v_w      integer;
  s        sicherung_stand;
  v_basis  timestamptz;
  v_neu    boolean := false;
  v_alt    boolean := false;
begin
  if v_st is null or not rolle_in('manager') then return null; end if;
  select wochen into v_w from sicherung_einstellung where konto_id = ich_id();
  v_w := coalesce(v_w, 2);
  select * into s from sicherung_stand where standort_id = v_st;
  -- Noch nie gesichert: ab der ersten Buchung bzw. dem ersten Protokoll-Eintrag zählen
  v_basis := coalesce(s.gesichert_am,
    least((select min(b.zeit) from buchung b where b.standort_id = v_st),
          (select p.zeit from protokoll p where p.organisation_id = v_org and p.standort_id = v_st order by p.zeit limit 1)));
  if v_w > 0 and v_basis is not null then
    v_alt := (now() at time zone 'Europe/Berlin')::date - (v_basis at time zone 'Europe/Berlin')::date >= v_w::bigint * 7;
  end if;
  if v_alt then
    v_neu := s.gesichert_am is null
      or exists (select 1 from protokoll p
                  where p.organisation_id = v_org and p.zeit > s.gesichert_am and p.standort_id = v_st
                    and p.tabelle not in ('konto', 'konto_rolle', 'mitglied', 'organisation'))
      -- diese Tabellen führt das Protokoll nicht
      or exists (select 1 from bestellung b where b.standort_id = v_st and (b.bestellt_am > s.gesichert_am or b.erhalten_am > s.gesichert_am))
      or exists (select 1 from zaehlung z where z.standort_id = v_st and z.gezaehlt_am > s.gesichert_am)
      or exists (select 1 from sitzposition x where x.standort_id = v_st and (x.angelegt > s.gesichert_am or x.jig_am > s.gesichert_am))
      or exists (select 1 from ticket_position p join ticket t on t.id = p.ticket_id
                  where t.standort_id = v_st and p.erledigt_am > s.gesichert_am);
  end if;
  return jsonb_build_object('gesichert_am', s.gesichert_am, 'gesichert_von', s.gesichert_von, 'wochen', v_w,
                            'faellig', v_alt and v_neu);
end $$;

-- ich() liefert den Stand der Sicherung mit (nur für Manager)
create or replace function ich() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when ich_id() is null then null
              else konto_info(ich_id()) || jsonb_build_object('rolle', meine_rolle(), 'rollen', to_jsonb(meine_rollen()),
                                                              'standort_id', akt_standort(), 'sicherung', sicherung_info()) end;
$$;

create or replace function sicherung_einstellen(p_wochen integer) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform recht_manager();
  if demo_sitzung() then raise exception 'In der Demo-Werkstatt nicht möglich – dafür bitte eine eigene Werkstatt anmelden.'; end if;
  if p_wochen is null or p_wochen < 0 then raise exception 'Bitte eine Zahl ab 1 eintragen'; end if;
  insert into sicherung_einstellung (konto_id, wochen) values (ich_id(), p_wochen)
    on conflict (konto_id) do update set wochen = excluded.wochen;
end $$;

-- Nach dem Speichern der Datei. p_zeit = „zeit“ aus sicherung_daten: Was danach
-- geändert wurde, steht nicht in der Datei und zählt für die nächste Erinnerung.
create or replace function sicherung_erledigt(p_zeit timestamptz) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  if demo_sitzung() then return; end if;
  if p_zeit is null or p_zeit > now() or p_zeit < now() - interval '1 day' then raise exception 'Die Sicherung ist zu alt – bitte neu erstellen.'; end if;
  insert into sicherung_stand (standort_id, gesichert_am, konto_id, gesichert_von)
  values (v_st, p_zeit, ich_id(), ich_name())
  on conflict (standort_id) do update
    set gesichert_am = excluded.gesichert_am, konto_id = excluded.konto_id, gesichert_von = excluded.gesichert_von
    where sicherung_stand.gesichert_am <= excluded.gesichert_am;
end $$;

-- Alle Daten des gewählten Standorts, ohne Fotos, Konten und Zugänge.
-- security invoker: Der Zeilenschutz gilt zusätzlich zum Filter auf den
-- Standort (geliehene Räder anderer Werkstätten gehören nicht hinein).
create or replace function sicherung_daten() returns jsonb
language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  v_st   bigint := akt_standort();
  v_org  bigint := akt_org();
  v_a    jsonb;
  v_b    jsonb;
begin
  -- recht_manager() darf die App nicht aufrufen, daher hier direkt geprüft
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null or not rolle_in('manager') then raise exception 'Keine Berechtigung'; end if;
  v_a := jsonb_build_object(
    'zeit',            now(),
    'standort',        (select jsonb_agg(to_jsonb(x) - 'logo' - 'fuss_logo') from standort x where x.id = v_st),
    'lagerort',        (select jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name) from lagerort x where x.standort_id = v_st),
    'sportler',        (select jsonb_agg(to_jsonb(x) order by x.name) from sportler x where x.standort_id = v_st),
    'personen',        werkstatt_personen(),
    'kategorie',       (select jsonb_agg(to_jsonb(x) order by x.buchstabe) from kategorie x where x.standort_id = v_st),
    'tag',             (select jsonb_agg(to_jsonb(x) order by x.id) from tag x where x.standort_id = v_st),
    'artikel',         (select jsonb_agg(to_jsonb(x) order by x.code) from artikel x where x.standort_id = v_st),
    'artikel_tag',     (select jsonb_agg(to_jsonb(x) order by x.code, x.tag_id) from artikel_tag x join artikel a on a.code = x.code where a.standort_id = v_st),
    'bestand',         (select jsonb_agg(to_jsonb(x) order by x.code) from v_bestand x join artikel a on a.code = x.code where a.standort_id = v_st),
    'bestand_ort',     (select jsonb_agg(to_jsonb(x) order by x.code, x.ort) from v_bestand_ort x join artikel a on a.code = x.code where a.standort_id = v_st),
    'rad',             (select jsonb_agg(to_jsonb(x) order by x.id) from rad x where x.standort_id = v_st),
    'zuordnung',       (select jsonb_agg(to_jsonb(x) order by x.id) from zuordnung x join rad r on r.id = x.rad_id where r.standort_id = v_st),
    'stueck',          (select jsonb_agg(to_jsonb(x) order by x.nummer) from stueck x where x.standort_id = v_st),
    'stueck_tag',      (select jsonb_agg(to_jsonb(x) order by x.nummer, x.tag_id) from stueck_tag x join stueck s on s.nummer = x.nummer where s.standort_id = v_st),
    'sitzposition',    (select jsonb_agg(to_jsonb(x) order by x.rad_id, x.id) from sitzposition x where x.standort_id = v_st),
    'ticket',          (select jsonb_agg(to_jsonb(x) order by x.id) from ticket x where x.standort_id = v_st),
    'ticket_stueck',   (select jsonb_agg(to_jsonb(x) order by x.ticket_id, x.nummer) from ticket_stueck x join ticket t on t.id = x.ticket_id where t.standort_id = v_st),
    'ticket_position', (select jsonb_agg(to_jsonb(x) order by x.id) from ticket_position x join ticket t on t.id = x.ticket_id where t.standort_id = v_st),
    'buchung',         (select jsonb_agg(to_jsonb(x) order by x.id) from buchung x where x.standort_id = v_st),
    'rechnung',        (select jsonb_agg(to_jsonb(x) order by x.id) from rechnung x where x.standort_id = v_st),
    'bestellung',      (select jsonb_agg(to_jsonb(x) order by x.id) from bestellung x where x.standort_id = v_st));
  v_b := jsonb_build_object(
    'koffer_soll',     (select jsonb_agg(to_jsonb(x) order by x.ort, x.code) from koffer_soll x where x.standort_id = v_st),
    'termin',          (select jsonb_agg(to_jsonb(x) order by x.datum, x.id) from termin x where x.standort_id = v_st),
    'zaehlung',        (select jsonb_agg(to_jsonb(x) order by x.code, x.ort) from zaehlung x where x.standort_id = v_st),
    'inventur_lauf',   (select jsonb_agg(to_jsonb(x) order by x.gebucht) from inventur_lauf x where x.standort_id = v_st),
    'anhaenger',       (select jsonb_agg(to_jsonb(x) order by x.nummer) from anhaenger x where x.standort_id = v_st),
    'uebergabe',       (select jsonb_agg(to_jsonb(x) order by x.id) from uebergabe x where x.standort_id = v_st),
    -- Leihen nur mit Rädern und Teilen dieses Standorts
    'leihe',           (select jsonb_agg(to_jsonb(x) order by x.id) from leihe x where x.eigentuemer_org = v_org and exists (
                          select 1 from leihe_teil t left join rad r on r.id = t.rad_id left join stueck s on s.nummer = t.stueck_nummer
                           where t.leihe_id = x.id and v_st in (r.standort_id, s.standort_id))),
    'leihe_teil',      (select jsonb_agg(to_jsonb(x) order by x.id) from leihe_teil x join leihe l on l.id = x.leihe_id
                          left join rad r on r.id = x.rad_id left join stueck s on s.nummer = x.stueck_nummer
                         where l.eigentuemer_org = v_org and v_st in (r.standort_id, s.standort_id)),
    'radtyp',          (select jsonb_agg(to_jsonb(x) order by x.id) from radtyp x),
    'tag_gruppe',      (select jsonb_agg(to_jsonb(x) order by x.id) from tag_gruppe x),
    'merkmal',         (select jsonb_agg(to_jsonb(x) order by x.id) from merkmal x),
    'merkmal_wert',    (select jsonb_agg(to_jsonb(x) order by x.id) from merkmal_wert x),
    'merkmal_ziel',    (select jsonb_agg(to_jsonb(x) order by x.id) from merkmal_ziel x),
    'merkmal_pflicht', (select jsonb_agg(to_jsonb(x) order by x.ziel_id) from merkmal_pflicht x where x.standort_id = v_st),
    'ausblendung',     (select jsonb_agg(to_jsonb(x) order by x.art, x.objekt_id) from ausblendung x where x.standort_id = v_st),
    'code_alt',        (select jsonb_agg(to_jsonb(x) order by x.code) from code_alt x where x.organisation_id = v_org
                          and (exists (select 1 from rad r where r.uid = x.uid and r.standort_id = v_st)
                               or exists (select 1 from stueck s where s.uid = x.uid and s.standort_id = v_st))));
  return v_a || v_b;
end $$;

revoke execute on function sicherung_info(), ich(), sicherung_einstellen(integer), sicherung_erledigt(timestamptz), sicherung_daten()
  from public, anonymous, authenticated;
grant execute on function ich(), sicherung_einstellen(integer), sicherung_erledigt(timestamptz), sicherung_daten() to anonymous;

commit;
