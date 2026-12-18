-- =====================================================================
--  Werkstatt — Migration auf 22.9.0
--  Demo-Werkstatt: eine Organisation mit Beispieldaten, in die jeder ohne
--  Konto hineinschauen kann („Demo ansehen“ auf der Anmeldeseite oder
--  Link …#demo). Besucher sind dort Werkstatt-Manager und können alles
--  ausprobieren; die Daten werden beim ersten Besuch jedes Tages auf den
--  Ausgangsstand zurückgesetzt. Konten, PIN, E-Mail, Einladungen,
--  Partner, Fotos und Push sind in der Demo gesperrt.
--
--  Vorher muss gelaufen sein: db/migration_22.8.0.sql
--  Neu: Spalten organisation.demo und organisation.demo_stand,
--  Funktionen demo_sitzung, demo_schutz, demo_konto_schutz,
--  demo_zuruecksetzen, demo_einrichten, demo_anmelden; Trigger *_demo.
--  Geändert: standorte_liste (ohne Demo), konto_info (Feld demo).
--  Legt die Organisation „Demo-Werkstatt“ (Kürzel DEMO) mit Standort,
--  vier Konten ohne PIN und Beispieldaten an. Vorhandene Daten bleiben
--  unverändert.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 19. Demo-Werkstatt (ab 22.9.0)
-- ---------------------------------------------------------------------
-- Eine Organisation mit demo = true ist für alle offen: demo_anmelden gibt
-- ohne PIN eine Sitzung als Werkstatt-Manager. Beim ersten Besuch eines
-- neuen Tages (Berliner Zeit) setzt demo_zuruecksetzen alle Daten der
-- Demo auf den Ausgangsstand zurück. Was Besucher dauerhaft verändern
-- oder nach außen tragen könnten (Konten, PIN, E-Mail, Einladungen,
-- Partner, Fotos, Push, Organisation), sperren Trigger.
alter table organisation add column demo boolean not null default false;
alter table organisation add column demo_stand timestamptz;   -- letztes Zurücksetzen der Demo

-- Gehört die angemeldete Person zu einer Demo-Organisation?
create or replace function demo_sitzung() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select ich_id() is not null
     and exists (select 1 from mitglied m join organisation o on o.id = m.organisation_id
                  where m.konto_id = ich_id() and o.demo);
$$;

-- Sperre für Demo-Besucher (je Anweisung)
create or replace function demo_schutz() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(current_setting('werkstatt.demo_reset', true), '') <> 'ja' and demo_sitzung() then
    raise exception 'In der Demo-Werkstatt nicht möglich – dafür bitte eine eigene Werkstatt anmelden.';
  end if;
  return null;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['konto_rolle', 'mitglied', 'einladung', 'einladungslink', 'partnerschaft', 'leihe',
                           'push_geraet', 'medium', 'foto', 'organisation'] loop
    execute format('create trigger %I before insert or update or delete on %I for each statement execute function demo_schutz()',
                   t || '_demo', t);
  end loop;
end $$;
create trigger standort_demo before insert or delete on standort for each statement execute function demo_schutz();

-- Konten: Besucher dürfen keine anlegen, löschen oder Name, PIN, E-Mail usw.
-- ändern. Erlaubt bleibt, was die App nebenbei setzt (zuletzt, neu_gesehen).
create or replace function demo_konto_schutz() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(current_setting('werkstatt.demo_reset', true), '') = 'ja' or not demo_sitzung() then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op <> 'UPDATE'
     or new.name is distinct from old.name or new.pin_hash is distinct from old.pin_hash
     or new.email is distinct from old.email or new.email_bestaetigt_am is distinct from old.email_bestaetigt_am
     or new.auth_user_id is distinct from old.auth_user_id or new.aktiv is distinct from old.aktiv
     or new.gesamt_admin is distinct from old.gesamt_admin or new.sportler_id is distinct from old.sportler_id then
    raise exception 'In der Demo-Werkstatt nicht möglich – dafür bitte eine eigene Werkstatt anmelden.';
  end if;
  return new;
end $$;
create trigger konto_demo before insert or update or delete on konto for each row execute function demo_konto_schutz();

-- Beim Anmelden: Demo-Standorte stehen nicht in der Standort-Auswahl
create or replace function standorte_liste() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel) order by st.name), '[]'::jsonb)
    from standort st join organisation o on o.id = st.organisation_id
   where st.aktiv and not o.demo;
$$;

-- Was die App über ein Konto wissen muss (ab 22.9.0 mit demo)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           -- Gesamt-Admin: Werkstätten im Probebetrieb (alle bzw. bald nur lesen)
           'orgs_offen', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe') end,
           'orgs_eilig', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe' and angelegt < now() - interval '23 days') end,
           -- ab 22.5.0: Monats-Rechenzeit ab 60 % → Spendenhinweis (die App zeigt ihn nur Managern)
           'spenden_hinweis', coalesce((verbrauch_stand() ->> 'hinweis')::boolean, false),
           -- ab 22.9.0: Konto der Demo-Werkstatt
           'demo', exists (select 1 from mitglied m join organisation o on o.id = m.organisation_id
                            where m.konto_id = k.id and o.demo),
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'organisation_id', st.organisation_id, 'organisation', o.name,
                                                 'org_status', o.status, 'nur_lesen', org_nur_lesen(o.id),
                                                 'probe_bis', case when o.status = 'probe' then o.angelegt + interval '30 days' end,
                                                 'demo', o.demo,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by o.name, st.name)
               from standort st
               join organisation o on o.id = st.organisation_id
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

-- Demo-Daten auf den Ausgangsstand setzen: alles am Demo-Standort löschen
-- und die Beispieldaten neu anlegen. Konten der Demo bleiben bestehen.
-- Datumsangaben sind relativ zu heute, damit die Demo immer „frisch“ aussieht.
create or replace function demo_zuruecksetzen() returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org   bigint;
  v_st    bigint;
  v_kz    text;
  v_mgr   text;
  v_mia   text;
  v_jonas text;
  k_mia   bigint;
  k_jonas bigint;
  v_heute date := (now() at time zone 'Europe/Berlin')::date;
  s       jsonb := '{}';   -- Sportler: Name → id
  r       record;
  t       bigint;
  b       bigint;
  g       uuid;
  v_rg    bigint;
  v_kopf  text := current_setting('request.headers', true);
begin
  select id into v_org from organisation where demo order by id limit 1 for update;
  if v_org is null then raise exception 'Keine Demo-Werkstatt eingerichtet'; end if;
  select id, kuerzel into v_st, v_kz from standort where organisation_id = v_org order by id limit 1;

  -- Ohne Sitzung arbeiten: Bearbeiter und Protokoll nicht dem Besucher zuschreiben
  perform set_config('request.headers', '{}', true);
  perform set_config('werkstatt.demo_reset', 'ja', true);
  perform set_config('werkstatt.vorgabe', 'ja', true);

  -- 1. Alles löschen, was Besucher angelegt oder verändert haben könnten
  delete from medium where organisation_id = v_org;
  delete from uebergabe where organisation_id = v_org;
  delete from fahrerwechsel where leihe_id in (select id from leihe where eigentuemer_org = v_org or entleiher_org = v_org);
  delete from leihe_teil where leihe_id in (select id from leihe where eigentuemer_org = v_org or entleiher_org = v_org);
  delete from einladungslink where organisation_id = v_org;
  delete from leihe where eigentuemer_org = v_org or entleiher_org = v_org;
  delete from partnerschaft where org_a = v_org or org_b = v_org;
  delete from foto where ticket_id in (select id from ticket where standort_id = v_st);
  delete from ticket_position where ticket_id in (select id from ticket where standort_id = v_st);
  delete from ticket_stueck where ticket_id in (select id from ticket where standort_id = v_st);
  delete from buchung where standort_id = v_st;
  delete from rechnung where standort_id = v_st;
  delete from ticket where standort_id = v_st;
  delete from anhaenger where standort_id = v_st;
  delete from bestellung where standort_id = v_st;
  delete from koffer_soll where standort_id = v_st;
  delete from termin where standort_id = v_st;
  delete from zaehlung where standort_id = v_st;
  delete from inventur_lauf where standort_id = v_st;
  delete from sitzposition where standort_id = v_st;
  delete from zuordnung where rad_id in (select id from rad where standort_id = v_st);
  delete from stueck_tag where nummer in (select nummer from stueck where standort_id = v_st);
  delete from artikel_tag where code in (select code from artikel where standort_id = v_st);
  delete from stueck where standort_id = v_st;
  delete from rad where standort_id = v_st;
  delete from artikel where standort_id = v_st;
  delete from code_alt where organisation_id = v_org;
  delete from sportler where standort_id = v_st;
  delete from ausblendung where standort_id = v_st or organisation_id = v_org;
  delete from merkmal_pflicht where standort_id = v_st;
  delete from merkmal_ziel where standort_id = v_st;
  delete from merkmal_wert where standort_id = v_st;
  delete from kategorie where standort_id = v_st;
  delete from merkmal where standort_id = v_st;
  delete from radtyp where standort_id = v_st;
  delete from tag where standort_id = v_st;
  delete from tag_gruppe where standort_id = v_st;
  delete from push_einstellung where standort_id = v_st;
  delete from lagerort where standort_id = v_st;

  -- Standort und Konten auf den Ausgangsstand
  update standort set name = 'Demo-Werkstatt', aktiv = true, rad_vorlage = null, rad_stellen = 2, zahlungsziel_tage = 14,
                      rg_empfaenger = 'Demo-Werkstatt (Beispiel)',
                      rg_absender = 'Demo-Werkstatt · Musterstraße 1 · 12345 Musterstadt',
                      rg_kopf = E'Demo-Werkstatt\nMusterstraße 1 · 12345 Musterstadt\nwerkstatt@example.org',
                      rg_fuss = E'Demo-Werkstatt\nBeispieldaten – keine echte Rechnung',
                      rg_text = 'Für Werkstattleistungen und Material berechnen wir:',
                      iban = null, bic = null, bank = null, logo = null, fuss_logo = null
   where id = v_st;
  update organisation set name = 'Demo-Werkstatt', status = 'aktiv', freigabe_am = coalesce(freigabe_am, now()) where id = v_org;
  delete from sitzung where gueltig_bis < now();
  update konto set fehlversuche = 0, gesperrt_bis = null, neu_gesehen = '999.0.0'
   where id in (select konto_id from mitglied where organisation_id = v_org);

  select k.name into v_mgr from mitglied m join konto k on k.id = m.konto_id
   where m.organisation_id = v_org and m.org_manager order by k.id limit 1;
  select k.id, k.name into k_mia, v_mia from konto k join konto_rolle kr on kr.konto_id = k.id
   where kr.standort_id = v_st and kr.rolle = 'trainer' order by k.id limit 1;
  select k.id, k.name into k_jonas, v_jonas from konto k join konto_rolle kr on kr.konto_id = k.id
   where kr.standort_id = v_st and kr.rolle = 'trainer' and k.id <> k_mia order by k.id limit 1;
  v_mgr := coalesce(v_mgr, 'Demo');
  v_mia := coalesce(v_mia, v_mgr);
  v_jonas := coalesce(v_jonas, v_mia);

  -- 2. Grundausstattung wie bei einer neuen Werkstatt
  perform standard_kategorien(v_st);
  perform standard_lagerorte(v_st);
  perform disziplin_abgleich(v_st);
  insert into lagerort (standort_id, name, art, reihenfolge) values
    (v_st, 'Keller', 'raum', 1), (v_st, 'Koffer Bahn', 'koffer', 2), (v_st, 'Koffer Straße', 'koffer', 3);
  insert into tag (standort_id, buchstabe, name) values
    (v_st, 'A', 'Ketten'), (v_st, 'A', 'Kassetten'), (v_st, 'B', 'Bremsbeläge'), (v_st, 'L', 'Schläuche'),
    (v_st, 'L', 'Reifen'), (v_st, 'L', 'Laufräder'), (v_st, 'W', 'Pflege');

  -- 3. Sportler und Kostenträger (ausgedachte Namen)
  insert into sportler (standort_id, name, art, kuerzel, abrechnen) values (v_st, 'Verein', 'kostentraeger', 'VER', false);
  for r in select * from (values ('Lena Brandt', 1), ('Tim Kowalski', 1), ('Sophie Neumann', 2), ('Ben Hartmann', 2),
                                 ('Emma Vogt', 2), ('Paul Schröder', 2), ('Mila Krüger', 1), ('Finn Lorenz', 1)) x(n, wer) loop
    insert into sportler (standort_id, name, zustaendig_konto_id)
    values (v_st, r.n, case when r.wer = 1 then k_mia else k_jonas end) returning id into t;
    s := s || jsonb_build_object(r.n, t);
  end loop;
  s := s || jsonb_build_object('Verein', (select id from sportler where standort_id = v_st and name = 'Verein'));

  -- 4. Räder mit Fahrer
  for r in select * from (values
      ('BR-01', 'Bahnrad Lena',      'Bahn',       'Look',     'Werkstatt',     'Verein', false, 'Lena Brandt'),
      ('BR-02', 'Bahnrad Tim',       'Bahn',       'Look',     'Werkstatt',     'Verein', false, 'Tim Kowalski'),
      ('BR-03', 'Bahnrad Mila',      'Bahn',       'Dolan',    'Werkstatt',     'Verein', false, 'Mila Krüger'),
      ('BR-04', 'Bahnrad Ersatz',    'Bahn',       'Dolan',    'Keller',        'Verein', false, null),
      ('SR-01', 'Straßenrad Sophie', 'Straße',     'Canyon',   'beim Sportler', 'Verein', false, 'Sophie Neumann'),
      ('SR-02', 'Straßenrad Ben',    'Straße',     'Rose',     'beim Sportler', null,     true,  'Ben Hartmann'),
      ('SR-03', 'Straßenrad Finn',   'Straße',     'Canyon',   'Werkstatt',     'Verein', false, 'Finn Lorenz'),
      ('ZF-01', 'Zeitfahrrad Emma',  'Zeitfahren', 'Cervélo',  'Werkstatt',     'Verein', false, 'Emma Vogt'),
      ('CX-01', 'Crosser Paul',      'Cross',      'Stevens',  'beim Sportler', 'Verein', false, 'Paul Schröder')
    ) x(nr, bez, typ, marke, ort, eig, selbst, fahrer) loop
    insert into rad (id, bezeichnung, typ, marke, ort, eigentuemer_id, eigentuemer_fahrer, standort_id)
    values (v_kz || '-' || r.nr, r.bez, r.typ, r.marke, r.ort, (s ->> r.eig)::bigint, r.selbst, v_st);
    if r.fahrer is not null then
      insert into zuordnung (rad_id, sportler_id, gueltig_ab) values (v_kz || '-' || r.nr, (s ->> r.fahrer)::bigint, v_heute - 120);
    end if;
  end loop;

  -- 5. Artikel (Verbrauchsmaterial, Vorräte, Pauschalen)
  insert into artikel (code, name, einheit, preis, mindestbestand, art, marke, lieferant, dauer_min, standort_id) values
    (v_kz || '-A-101', 'Kette 11-fach',             'Stück', 24.90,  3, 'Stück',    'Shimano',     'Radteile-Versand', 10, v_st),
    (v_kz || '-A-102', 'Kette 12-fach',             'Stück', 34.90,  2, 'Stück',    'Sram',        'Radteile-Versand', 10, v_st),
    (v_kz || '-A-103', 'Kassette 11-fach 11-28',    'Stück', 49.90,  1, 'Stück',    'Shimano',     'Radteile-Versand', 15, v_st),
    (v_kz || '-A-104', 'Pedalplatten Look Kéo',     'Paar',  17.90,  2, 'Stück',    'Look',        'Radteile-Versand', null, v_st),
    (v_kz || '-A-105', 'Kettenblattschraube',       'Stück',  0.80, 10, 'Stück',    null,          null,               null, v_st),
    (v_kz || '-B-101', 'Bremsbeläge Scheibe',       'Paar',  14.50,  4, 'Stück',    'Shimano',     'Radteile-Versand', 10, v_st),
    (v_kz || '-B-102', 'Bremsbeläge Felge',         'Paar',   9.90,  2, 'Stück',    'Shimano',     'Radteile-Versand', 10, v_st),
    (v_kz || '-B-501', 'Mineralöl Bremse',          'ml',     0.00, 250, 'Vorrat',  'Shimano',     'Radteile-Versand', null, v_st),
    (v_kz || '-C-101', 'Lenkerband',                'Paar',  19.90,  3, 'Stück',    null,          'Radteile-Versand', 15, v_st),
    (v_kz || '-L-101', 'Schlauch 700x25',           'Stück',  5.90,  6, 'Stück',    'Schwalbe',    'Radteile-Versand', 10, v_st),
    (v_kz || '-L-102', 'Reifen 700x25',             'Stück', 49.90,  2, 'Stück',    'Continental', 'Radteile-Versand', 15, v_st),
    (v_kz || '-L-103', 'Bahn-Schlauchreifen',       'Stück', 89.00,  2, 'Stück',    'Vittoria',    null,               90, v_st),
    (v_kz || '-W-101', 'Kettenöl',                  'Stück',  0.00,  2, 'Stück',    null,          'Baumarkt',         null, v_st),
    (v_kz || '-W-102', 'Bremsenreiniger',           'Stück',  0.00,  2, 'Stück',    null,          'Baumarkt',         null, v_st),
    (v_kz || '-W-103', 'Montagepaste',              'Stück',  0.00,  1, 'Stück',    null,          null,               null, v_st);
  insert into artikel (code, name, einheit, preis, art, verbraucht_code, verbrauch_menge, dauer_min, standort_id) values
    (v_kz || '-B-901', 'Bremse entlüften',          'Stück', 10.00, 'Pauschale', v_kz || '-B-501', 100, 25, v_st),
    (v_kz || '-W-901', 'Inspektion',                'Stück', 25.00, 'Pauschale', null,             null, 45, v_st);
  insert into artikel_tag (code, tag_id)
    select a.code, tg.id from artikel a join tag tg on tg.standort_id = v_st and tg.gruppe is null
     where a.standort_id = v_st and (a.code, tg.name) in ((v_kz || '-A-101', 'Ketten'), (v_kz || '-A-102', 'Ketten'), (v_kz || '-A-103', 'Kassetten'),
                                                         (v_kz || '-B-101', 'Bremsbeläge'), (v_kz || '-B-102', 'Bremsbeläge'),
                                                         (v_kz || '-L-101', 'Schläuche'), (v_kz || '-L-102', 'Reifen'), (v_kz || '-L-103', 'Reifen'),
                                                         (v_kz || '-W-101', 'Pflege'), (v_kz || '-W-102', 'Pflege'));

  -- Zugänge vor einigen Wochen (Bestand ergibt sich aus dem Journal)
  insert into buchung (zeit, art, code, menge, ort, einzelpreis, bearbeiter, notiz, standort_id)
  select now() - (x.tage || ' days')::interval, 'zugang', v_kz || '-' || x.c, x.m, x.o, a.preis, v_mgr, 'Lieferung', v_st
    from (values ('A-101', 5, 'Werkstatt', 40), ('A-102', 2, 'Werkstatt', 40), ('A-103', 2, 'Werkstatt', 40),
                 ('A-104', 1, 'Werkstatt', 40), ('A-105', 30, 'Werkstatt', 60), ('B-101', 4, 'Werkstatt', 40),
                 ('B-102', 3, 'Werkstatt', 40), ('B-501', 500, 'Werkstatt', 60), ('C-101', 4, 'Werkstatt', 40),
                 ('L-101', 10, 'Werkstatt', 40), ('L-102', 4, 'Werkstatt', 40), ('L-103', 3, 'Keller', 60),
                 ('W-101', 3, 'Werkstatt', 60), ('W-102', 2, 'Werkstatt', 60), ('W-103', 1, 'Werkstatt', 60),
                 ('L-101', 3, 'Koffer Bahn', 30), ('A-105', 6, 'Koffer Bahn', 30), ('L-101', 4, 'Koffer Straße', 30),
                 ('B-101', 1, 'Koffer Straße', 30)) x(c, m, o, tage)
    join artikel a on a.code = v_kz || '-' || x.c;

  -- Koffer: Soll und nächstes Rennen (Koffer Bahn ist nicht komplett)
  insert into koffer_soll (code, ort, soll, standort_id) values
    (v_kz || '-L-101', 'Koffer Bahn', 4, v_st), (v_kz || '-A-105', 'Koffer Bahn', 6, v_st), (v_kz || '-L-103', 'Koffer Bahn', 1, v_st),
    (v_kz || '-L-101', 'Koffer Straße', 4, v_st), (v_kz || '-B-101', 'Koffer Straße', 1, v_st);
  insert into termin (datum, name, koffer, standort_id) values
    (v_heute + 4, 'Bahn-Meeting (Beispiel)', 'Koffer Bahn', v_st),
    (v_heute + 25, 'Straßenrennen (Beispiel)', 'Koffer Straße', v_st);

  -- Offene Bestellung
  insert into bestellung (code, menge, bestellt_am, bearbeiter, standort_id)
  values (v_kz || '-A-102', 2, now() - interval '3 days', v_mgr, v_st);

  -- 6. Einzelstücke (Laufräder, Lenker, Powermeter)
  insert into stueck (nummer, typ, detail, marke, ort, rad_id, zustand, wert, kaufdatum, standort_id) values
    (v_kz || '-L-201', 'Laufrad', 'Scheibe hinten',   'Mavic',          'am Rad',    v_kz || '-BR-01', 'frei',      900, v_heute - 400, v_st),
    (v_kz || '-L-202', 'Laufrad', 'Speiche vorne',    'Mavic',          'am Rad',    v_kz || '-BR-01', 'frei',      450, v_heute - 400, v_st),
    (v_kz || '-L-203', 'Laufrad', 'Speiche vorne',    'Mavic',          'Werkstatt', null,             'defekt',    450, v_heute - 400, v_st),
    (v_kz || '-L-204', 'Laufrad', 'Scheibe hinten',   'FFWD',           'Werkstatt', null,             'frei',      950, v_heute - 200, v_st),
    (v_kz || '-L-205', 'Laufrad', 'Ersatz vorne',     'Vision',         'Koffer Bahn', null,           'frei',      300, v_heute - 200, v_st),
    (v_kz || '-C-201', 'Lenker',  'Aero-Aufsatz',     'Profile Design', 'Werkstatt', null,             'zu prüfen', 180, v_heute - 300, v_st),
    (v_kz || '-A-201', 'Powermeter', 'Kurbel 170 mm', 'Shimano',        'am Rad',    v_kz || '-SR-01', 'frei',      600, v_heute - 150, v_st);

  -- 7. Defekt-Anhänger
  insert into anhaenger (standort_id, nummer) select v_st, n from generate_series(1, 6) n;

  -- 8. Tickets
  -- offen: Kette springt (Bahnrad Lena), Kette reserviert
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, kostentraeger_id, arbeitsort,
                      status, angelegt_von, bestaetigt_am, bestaetigt_von, standort_id)
  values (now() - interval '1 day', v_kz || '-BR-01', (s ->> 'Lena Brandt')::bigint, 'Kette springt unter Last, wohl gelängt', true, 'klein',
          v_heute + 2, (s ->> 'Verein')::bigint, 'Werkstatt', 'offen', v_mia, now() - interval '1 day', v_mia, v_st)
  returning id into t;
  insert into ticket_position (ticket_id, code, menge) values (t, v_kz || '-A-101', 1);

  -- in Arbeit: Bremse schleift (Straßenrad Sophie), Beläge + Entlüften
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, kostentraeger_id, arbeitsort,
                      status, angelegt_von, uebernommen_von, bestaetigt_am, bestaetigt_von, standort_id)
  values (now() - interval '2 days', v_kz || '-SR-01', (s ->> 'Sophie Neumann')::bigint, 'Bremse vorne schleift, Beläge fast runter', true, 'mittel',
          v_heute + 1, (s ->> 'Verein')::bigint, 'Werkstatt', 'angenommen', v_jonas, v_jonas, now() - interval '2 days', v_jonas, v_st)
  returning id into t;
  insert into ticket_position (ticket_id, code, menge) values (t, v_kz || '-B-101', 1), (t, v_kz || '-B-901', 1);

  -- offen, vor dem Rennen: Lenkerband (Zeitfahrrad Emma)
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, anlass, kostentraeger_id, arbeitsort,
                      status, angelegt_von, bestaetigt_am, bestaetigt_von, standort_id)
  values (now() - interval '5 hours', v_kz || '-ZF-01', (s ->> 'Emma Vogt')::bigint, 'Lenkerband rechts eingerissen', true, 'klein',
          v_heute + 4, 'Bahn-Meeting', (s ->> 'Verein')::bigint, 'Werkstatt', 'offen', v_mgr, now() - interval '5 hours', v_mgr, v_st)
  returning id into t;
  insert into ticket_position (ticket_id, code, menge) values (t, v_kz || '-C-101', 1);

  -- offen, nicht fahrbereit: Laufrad mit Höhenschlag, Defekt-Anhänger 1
  insert into ticket (angelegt, problem, fahrbereit, aufwand, naechstmoeglich, arbeitsort, status, angelegt_von,
                      bestaetigt_am, bestaetigt_von, standort_id, anhaenger)
  values (now() - interval '3 days', 'Höhenschlag nach Sturz, Speiche gerissen', false, 'mittel', true, 'Werkstatt', 'offen', v_mia,
          now() - interval '3 days', v_mia, v_st, 1)
  returning id into t;
  insert into ticket_stueck (ticket_id, nummer) values (t, v_kz || '-L-203');
  insert into ticket_position (ticket_id, titel, menge, dauer_min) values (t, 'Speiche tauschen und zentrieren', 1, 40);

  -- vom Sportler gemeldet, noch nicht bestätigt: Schaltung (Crosser Paul)
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, soll_fertig, kostentraeger_id, arbeitsort, status, angelegt_von, standort_id)
  values (now() - interval '6 hours', v_kz || '-CX-01', (s ->> 'Paul Schröder')::bigint, 'Schaltung springt hinten auf den großen Ritzeln', true,
          v_heute + 5, (s ->> 'Verein')::bigint, 'Werkstatt', 'offen', 'Paul Schröder', v_st);

  -- erledigt (privates Rad, Ben zahlt selbst): Reifen + Schlauch → offene Posten für eine Rechnung
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, kostentraeger_id, arbeitsort, status,
                      angelegt_von, uebernommen_von, bestaetigt_am, bestaetigt_von, erledigt_am, erledigt_von, standort_id)
  values (now() - interval '6 days', v_kz || '-SR-02', (s ->> 'Ben Hartmann')::bigint, 'Platten hinten, Reifen abgefahren', true, 'klein',
          (s ->> 'Ben Hartmann')::bigint, 'Werkstatt', 'erledigt', v_jonas, v_jonas, now() - interval '6 days', v_jonas,
          now() - interval '5 days', v_jonas, v_st)
  returning id into t;
  for r in select * from (values ('L-102', 1), ('L-101', 1)) x(c, m) loop
    insert into buchung (zeit, art, code, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen, bearbeiter, standort_id)
    select now() - interval '5 days', 'entnahme', a.code, -r.m, 'Werkstatt', (s ->> 'Ben Hartmann')::bigint, t, a.preis, true, v_jonas, v_st
      from artikel a where a.code = v_kz || '-' || r.c
    returning id into b;
    insert into ticket_position (ticket_id, code, menge, status, erledigt_am, erledigt_von, buchung_id)
    values (t, v_kz || '-' || r.c, r.m, 'gebucht', now() - interval '5 days', v_jonas, b);
  end loop;

  -- erledigt (Vereinsrad): Inspektion Bahnrad Tim mit Kette
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, kostentraeger_id, arbeitsort, status,
                      angelegt_von, uebernommen_von, bestaetigt_am, bestaetigt_von, erledigt_am, erledigt_von, standort_id)
  values (now() - interval '12 days', v_kz || '-BR-02', (s ->> 'Tim Kowalski')::bigint, 'Inspektion vor der Saison', true, 'mittel',
          (s ->> 'Verein')::bigint, 'Werkstatt', 'erledigt', v_mia, v_mia, now() - interval '12 days', v_mia,
          now() - interval '10 days', v_mia, v_st)
  returning id into t;
  g := gen_random_uuid();
  for r in select * from (values ('W-901', 1), ('A-101', 1)) x(c, m) loop
    insert into buchung (zeit, art, code, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen, bearbeiter, standort_id)
    select now() - interval '10 days', 'entnahme', a.code, -r.m, 'Werkstatt', (s ->> 'Verein')::bigint, t, a.preis, false, v_mia, v_st
      from artikel a where a.code = v_kz || '-' || r.c
    returning id into b;
    insert into ticket_position (ticket_id, code, menge, status, erledigt_am, erledigt_von, buchung_id)
    values (t, v_kz || '-' || r.c, r.m, 'gebucht', now() - interval '10 days', v_mia, b);
  end loop;

  -- Material direkt an Sportler ausgegeben (abzurechnen)
  insert into buchung (zeit, art, code, menge, ort, sportler_id, einzelpreis, abrechnen, bearbeiter, standort_id)
  select now() - x.vor, 'entnahme', a.code, -x.m, 'Werkstatt', (s ->> x.wer)::bigint, a.preis, true, x.von, v_st
    from (values ('A-104', 1, 'Lena Brandt', interval '8 days', v_mia), ('L-101', 2, 'Tim Kowalski', interval '4 days', v_mia),
                 ('L-101', 1, 'Finn Lorenz', interval '2 days', v_jonas)) x(c, m, wer, vor, von)
    join artikel a on a.code = v_kz || '-' || x.c;

  -- Eine schon bezahlte Rechnung aus dem Vormonat (Sophie)
  insert into buchung (zeit, art, code, menge, ort, sportler_id, einzelpreis, abrechnen, bearbeiter, standort_id)
  select now() - interval '35 days', 'entnahme', a.code, -1, 'Werkstatt', (s ->> 'Sophie Neumann')::bigint, a.preis, true, v_jonas, v_st
    from artikel a where a.code in (v_kz || '-C-101', v_kz || '-B-102');
  insert into rechnung (nummer, datum, sportler_id, von, bis, summe, status, standort_id)
  select 'R-' || to_char(v_heute - 30, 'YYYY') || '-001', v_heute - 30, (s ->> 'Sophie Neumann')::bigint, v_heute - 60, v_heute - 31,
         sum(-b2.menge * b2.einzelpreis), 'bezahlt', v_st
    from buchung b2 where b2.standort_id = v_st and b2.sportler_id = (s ->> 'Sophie Neumann')::bigint and b2.abrechnen
  returning id into v_rg;
  update buchung set rechnung_id = v_rg
   where standort_id = v_st and sportler_id = (s ->> 'Sophie Neumann')::bigint and abrechnen and rechnung_id is null;

  -- Bestand Mineralöl: einmal entlüftet (Verbrauch aus der Pauschale)
  insert into buchung (zeit, art, code, menge, ort, einzelpreis, abrechnen, notiz, bearbeiter, gruppe, standort_id)
  values (now() - interval '20 days', 'entnahme', v_kz || '-B-501', -100, 'Werkstatt', 0, false, 'Verbrauch aus ' || v_kz || '-B-901', v_mia, g, v_st);

  -- 9. Protokoll der Demo leeren (die Einträge vom Zurücksetzen braucht niemand)
  delete from protokoll where organisation_id = v_org or standort_id = v_st;

  update organisation set demo_stand = now() where id = v_org;
  perform set_config('werkstatt.vorgabe', '', true);
  perform set_config('werkstatt.demo_reset', '', true);
  perform set_config('request.headers', coalesce(v_kopf, ''), true);
end $$;

-- Demo-Werkstatt einmalig einrichten (Organisation, Standort, Konten ohne PIN)
create or replace function demo_einrichten() returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org  bigint;
  v_st   bigint;
  v_k    bigint;
  r      record;
begin
  select id into v_org from organisation where demo order by id limit 1;
  if v_org is not null then return v_org; end if;
  perform set_config('werkstatt.demo_reset', 'ja', true);

  insert into organisation (name, kuerzel, kontakt_name, status, freigabe_am, demo)
  values ('Demo-Werkstatt', case when exists (select 1 from organisation where kuerzel = 'DEMO') then 'DEM' || floor(random() * 10)::int else 'DEMO' end,
          'Demo', 'aktiv', now(), true)
  returning id into v_org;
  insert into standort (name, kuerzel, organisation_id) values ('Demo-Werkstatt', standort_kuerzel_frei('DM'), v_org) returning id into v_st;

  for r in select * from (values ('Alex (Demo)', 'manager', 1), ('Mia Becker', 'trainer', 2), ('Jonas Weber', 'trainer', 3),
                                 ('Kim Schulz', 'geschaeftsstelle', 4)) x(n, rolle, i) order by i loop
    insert into konto (name, neu_gesehen) values (r.n, '999.0.0') returning id into v_k;
    insert into konto_rolle (konto_id, standort_id, rolle) values (v_k, v_st, r.rolle);
    if r.rolle = 'manager' then update mitglied set org_manager = true where konto_id = v_k and organisation_id = v_org; end if;
  end loop;

  perform set_config('werkstatt.demo_reset', '', true);
  perform demo_zuruecksetzen();
  return v_org;
end $$;

-- „Demo ansehen“: Sitzung als Werkstatt-Manager der Demo, ohne PIN
-- (12 Stunden). Beim ersten Besuch eines neuen Tages wird zurückgesetzt.
create or replace function demo_anmelden(p_geraet text default 'handy') returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  o     organisation;
  v_st  bigint;
  v_stn text;
  v_k   bigint;
  v_s   jsonb;
begin
  -- Zeile sperren: kommen zwei Besucher gleichzeitig, setzt nur der erste zurück
  select * into o from organisation where demo order by id limit 1 for update;
  if o.id is null then return jsonb_build_object('ok', false, 'fehler', 'Die Demo ist gerade nicht verfügbar.'); end if;
  if o.demo_stand is null or (o.demo_stand at time zone 'Europe/Berlin')::date < (now() at time zone 'Europe/Berlin')::date then
    perform demo_zuruecksetzen();
  end if;
  select id, name into v_st, v_stn from standort where organisation_id = o.id and aktiv order by id limit 1;
  select m.konto_id into v_k from mitglied m join konto k on k.id = m.konto_id
   where m.organisation_id = o.id and m.org_manager and k.aktiv order by m.konto_id limit 1;
  if v_st is null or v_k is null then return jsonb_build_object('ok', false, 'fehler', 'Die Demo ist gerade nicht verfügbar.'); end if;
  -- Zur Sicherheit: höchstens 500 Demo-Sitzungen, die ältesten fallen weg
  delete from sitzung where konto_id = v_k and token_hash in (
    select token_hash from sitzung where konto_id = v_k order by gueltig_bis desc offset 499);
  v_s := sitzung_erzeugen(v_k, 'handy', false);
  return jsonb_build_object('ok', true, 'standort_id', v_st, 'standort', v_stn) || v_s || jsonb_build_object('konto', konto_info(v_k));
end $$;

revoke execute on function demo_sitzung(), demo_schutz(), demo_konto_schutz(), demo_zuruecksetzen(), demo_einrichten()
  from public, anonymous;
grant execute on function demo_anmelden(text) to anonymous;

select demo_einrichten();

commit;
