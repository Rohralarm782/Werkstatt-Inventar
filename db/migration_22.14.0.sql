-- =====================================================================
-- Migration 22.14.0 — Inventur nebenbei, Check für mehrere Räder
-- Vorher gelaufen sein muss: migration_22.12.2.sql
-- (und, falls schon auf test: migration_22.13.0.sql aus der Sicherheitsprüfung;
--  diese Migration fasst deren Funktionen nicht an).
--
-- Inventur nebenbei: neue Spalte standort.inventur_tage (Standard 90, 0 = aus),
-- Funktion inventur_intervall_setzen für den Werkstatt-Manager, app_daten
-- liefert die Einstellung mit.
-- Mehrfachauswahl Räder: Funktion tickets_fuer_raeder (Check für viele Räder).
-- Vorhandene Daten bleiben unverändert.
-- =====================================================================
begin;

alter table standort add column if not exists inventur_tage integer not null default 90 check (inventur_tage between 0 and 730);

create or replace function inventur_intervall_setzen(p_tage integer)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  if p_tage is null or p_tage < 0 or p_tage > 730 then raise exception 'Intervall: 0 (aus) bis 730 Tage'; end if;
  update standort set inventur_tage = p_tage where id = v_st;
end $$;
revoke execute on function inventur_intervall_setzen(integer) from public, anonymous, authenticated;
grant execute on function inventur_intervall_setzen(integer) to anonymous;

-- Check für mehrere Räder auf einmal (ab 22.14.0): je Rad ein Ticket mit
-- demselben Text, alles oder nichts. p_client_id macht den Aufruf
-- wiederholbar (je Rad eine abgeleitete Kennung).
create or replace function tickets_fuer_raeder(p_raeder text[], p_problem text, p_fahrbereit boolean default true,
                                               p_soll_fertig date default null, p_client_id uuid default null)
returns bigint[]
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_r   text;
  v_ids bigint[] := '{}';
  v_n   integer;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not rolle_in('admin', 'manager', 'trainer') then raise exception 'Keine Berechtigung'; end if;
  select count(distinct r) into v_n from unnest(coalesce(p_raeder, '{}')) r where nullif(trim(r), '') is not null;
  if v_n = 0 then raise exception 'Keine Räder gewählt'; end if;
  if v_n > 150 then raise exception 'Höchstens 150 Räder auf einmal'; end if;
  for v_r in select distinct r from unnest(p_raeder) r where nullif(trim(r), '') is not null order by 1 loop
    v_ids := v_ids || ticket_anlegen(v_r, p_problem, coalesce(p_fahrbereit, true), p_soll_fertig, false, null, 'Werkstatt',
                                     '[]'::jsonb, null,
                                     case when p_client_id is null then null else md5(p_client_id::text || '|' || v_r)::uuid end);
  end loop;
  return v_ids;
end $$;
revoke execute on function tickets_fuer_raeder(text[], text, boolean, date, uuid) from public, anonymous, authenticated;
grant execute on function tickets_fuer_raeder(text[], text, boolean, date, uuid) to anonymous;

create or replace function app_daten() returns jsonb
language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  v_ich  jsonb := ich();
  v_t    bigint[];
  v_a    jsonb;
  v_b    jsonb;
begin
  if v_ich is null or coalesce(v_ich ->> 'rolle', '') not in ('manager', 'trainer', 'geschaeftsstelle') then
    return jsonb_build_object('ich', v_ich, 'daten', null);
  end if;
  select coalesce(array_agg(t.id), '{}') into v_t from ticket t where t.status in ('offen', 'angenommen');
  v_a := jsonb_build_object(
    'bestand',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.code), '[]') from v_bestand x),
    'artikel',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.code), '[]') from artikel x),
    'raeder',       (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from v_rad x),
    'sportler',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.name), '[]') from sportler x),
    'stueck',       (select coalesce(jsonb_agg(to_jsonb(x) order by x.nummer), '[]') from stueck x),
    'tickets',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from ticket x where x.id = any (v_t)),
    'positionen',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from ticket_position x
                      where x.ticket_id = any (v_t) and x.status <> 'storniert'),
    'ticket_stueck',(select coalesce(jsonb_agg(to_jsonb(x)), '[]') from ticket_stueck x where x.ticket_id = any (v_t)),
    'koffer',       (select coalesce(jsonb_agg(to_jsonb(x) order by x.ort, x.code), '[]') from v_koffer x),
    'termine',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.datum), '[]') from termin x
                      where x.datum >= (now() at time zone 'Europe/Berlin')::date),
    'standort',     (select coalesce(jsonb_agg(jsonb_build_object(
                       'id', x.id, 'name', x.name, 'kuerzel', x.kuerzel, 'aktiv', x.aktiv, 'rg_empfaenger', x.rg_empfaenger,
                       'rg_absender', x.rg_absender, 'rg_kopf', x.rg_kopf, 'rg_fuss', x.rg_fuss, 'rg_text', x.rg_text,
                       'iban', x.iban, 'bic', x.bic, 'bank', x.bank, 'zahlungsziel_tage', x.zahlungsziel_tage,
                       'rad_vorlage', x.rad_vorlage, 'rad_stellen', x.rad_stellen,
                       'inventur_tage', x.inventur_tage)), '[]') from standort x),
    'rechnungen',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]')
                       from (select * from rechnung order by id desc limit 100) x),
    'offene_posten',(select coalesce(jsonb_agg(to_jsonb(x) order by x.zeit), '[]') from v_offene_posten x),
    'zaehlung',     (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from zaehlung x),
    'bestellungen', (select coalesce(jsonb_agg(to_jsonb(x) order by x.bestellt_am), '[]') from bestellung x where x.erhalten_am is null)
  );
  v_b := jsonb_build_object(
    'draussen',     teile_draussen(),   -- ab 22.6.0: Teile, die laut Übergabe noch bei jemandem sind
    'tags',         (select coalesce(jsonb_agg(to_jsonb(x) order by x.buchstabe, x.sortierung, x.name), '[]') from tag x),
    'artikel_tag',  (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from artikel_tag x),
    'stueck_tag',   (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from stueck_tag x),
    'kategorien',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.buchstabe), '[]') from kategorie x),
    'lagerorte',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from lagerort x),
    'bestand_ort',  (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from v_bestand_ort x),
    'bestand_groesse', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from v_bestand_groesse x),
    'ausgeliehen',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.seit desc), '[]') from v_ausgeliehen x),
    'personen',     case when rolle_in('manager', 'trainer') then werkstatt_personen() end,
    'radtypen',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from radtyp x),
    'gruppen',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from tag_gruppe x),
    'merkmale',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from merkmal x),
    'werte',        (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.id), '[]') from merkmal_wert x),
    'ziele',        (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.id), '[]') from merkmal_ziel x),
    'pflicht',      (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from merkmal_pflicht x),
    'aus',          (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from ausblendung x),
    'sitzpos',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.rad_id, x.id), '[]') from v_sitzposition x),
    'anhaenger',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.nummer), '[]') from anhaenger x)   -- ab 22.8.0
  );
  return jsonb_build_object('ich', v_ich, 'daten', v_a || v_b);
end $$;

commit;
