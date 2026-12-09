-- =====================================================================
--  Werkstatt — Migration auf 22.0.0
--  Organisationen, Mitgliedschaften, Konten mit E-Mail und alle neuen
--  Tabellen für Links, Partner, Leihe, Protokoll, Fotos/Übergaben und
--  Nutzungsauswertung.
--
--  Vorher muss gelaufen sein: db/migration_21.13.2.sql
--  (21.13.3, 21.13.4 und 21.14.0 hatten keine Migration)
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen (Run, nicht Explain),
--  danach: Data API → "Refresh schema cache".
--
--  Was passiert:
--  1. Neue Tabelle organisation. Jeder Standort gehört zu genau einer
--     Organisation. Schwerin (SN) → „LV M-V“ (Kürzel MV), Greifswald (HGW)
--     → „HSG Uni Greifswald“ (Kürzel HGW). Jeder weitere Standort wird
--     eine eigene Organisation mit Name und Kürzel des Standorts.
--     Neue Standorte (standort_anlegen) bekommen automatisch eine eigene
--     Organisation.
--  2. Neue Tabelle mitglied: Konto ↔ Organisation (Heimat-Organisation,
--     Heimat-Standort, Organisations-Manager). Die Rollen je Standort
--     (konto_rolle) bleiben. Organisations-Manager haben an allen
--     Standorten ihrer Organisation die Rechte eines Werkstatt-Managers.
--     Alle heutigen Werkstatt-Manager werden Organisations-Manager.
--  3. Katalog, Sportler, Räder, Teile und Rechnungen bekommen die Spalte
--     organisation_id (wird beim Anlegen aus dem Standort gesetzt). Die
--     Rechte bleiben vorerst am Standort; da jede Organisation heute genau
--     einen Standort hat, ändert sich nichts an dem, was jemand sieht.
--  4. Konten: E-Mail (eindeutig), Zeitpunkt der Bestätigung, Verknüpfung
--     zu Neon Auth. Sportler: Verknüpfung zum Konto (sportler.konto_id,
--     aus konto.sportler_id übernommen) und zuständiger Mechaniker.
--     Räder: zuständiger Mechaniker (abweichend vom Sportler), Eigentümer
--     außerhalb der App. Räder und Teile: interne, unsichtbare ID (uid);
--     alte Codes stehen zusätzlich in code_alt.
--  5. Neue Tabellen ohne Funktion in der App (kommen mit 22.1–22.4):
--     einladungslink, partnerschaft, leihe, leihe_teil, fahrerwechsel,
--     medium (Fotos in Neon Object Storage), uebergabe.
--  6. Protokoll: Die Datenbank schreibt Änderungen an den wichtigen
--     Tabellen selbst mit (wer, Rolle, Standort, vorher/nachher, nur
--     geänderte Felder). Lesen dürfen Manager und Geschäftsstelle.
--  7. Nutzungsauswertung: Tabelle nutzung_ereignis und RPC nutzung_melden
--     (pseudonyme Nutzer-Kennung, 180 Tage).
--  Vorhandene Daten bleiben erhalten.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
--  1. Organisation
-- ---------------------------------------------------------------------
create table organisation (
  id            bigint generated always as identity primary key,
  name          text not null unique check (trim(name) <> '' and length(name) <= 80),
  kuerzel       text not null unique check (kuerzel ~ '^[A-Z0-9]{2,4}$'),   -- selbst gewählt, nur an Geliehenem sichtbar
  kontakt_name  text,
  kontakt_mail  text check (kontakt_mail is null or kontakt_mail ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  status        text not null default 'probe' check (status in ('probe', 'aktiv', 'gesperrt')),   -- probe = Selbstregistrierung, Freigabe nach 30 Tagen
  freigabe_am   timestamptz,
  angelegt      timestamptz not null default now()
);

alter table standort add column organisation_id bigint references organisation (id);

insert into organisation (name, kuerzel, status, freigabe_am)
select case st.kuerzel when 'SN' then 'LV M-V' when 'HGW' then 'HSG Uni Greifswald' else st.name end,
       case st.kuerzel when 'SN' then 'MV' else st.kuerzel end,
       'aktiv', now()
  from standort st order by st.id;
update standort st set organisation_id = o.id
  from organisation o
 where o.kuerzel = case st.kuerzel when 'SN' then 'MV' else st.kuerzel end;
alter table standort alter column organisation_id set not null;
create index standort_organisation on standort (organisation_id);

-- Neuer Standort ohne Organisation (standort_anlegen): eigene Organisation mit Name und Kürzel
create or replace function standort_organisation() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.organisation_id is null then
    insert into organisation (name, kuerzel, status, freigabe_am)
    values (new.name, new.kuerzel, 'aktiv', now())
    returning id into new.organisation_id;
  end if;
  return new;
end $$;
create trigger standort_organisation before insert on standort for each row execute function standort_organisation();

-- Organisation des gewählten Standorts (null, wenn kein Standort)
create or replace function akt_org() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select st.organisation_id from standort st where st.id = akt_standort();
$$;

-- ---------------------------------------------------------------------
--  2. Mitgliedschaften
-- ---------------------------------------------------------------------
create table mitglied (
  konto_id          bigint not null references konto (id) on delete cascade,
  organisation_id   bigint not null references organisation (id),
  org_manager       boolean not null default false,   -- Rechte eines Werkstatt-Managers an allen Standorten der Organisation
  heimat            boolean not null default false,   -- Heimat-Organisation der Person (genau eine)
  heimat_standort_id bigint references standort (id),
  seit              timestamptz not null default now(),
  primary key (konto_id, organisation_id)
);
create unique index mitglied_eine_heimat on mitglied (konto_id) where heimat;
create index mitglied_organisation on mitglied (organisation_id);

insert into mitglied (konto_id, organisation_id, org_manager, heimat_standort_id)
select r.konto_id, st.organisation_id, bool_or(r.rolle = 'manager'),
       (array_agg(r.standort_id order by r.standort_id))[1]
  from konto_rolle r join standort st on st.id = r.standort_id
 group by r.konto_id, st.organisation_id;
-- Heimat: die Organisation mit der stärksten Rolle, bei Gleichstand die älteste
update mitglied m set heimat = true
  from (select distinct on (r.konto_id) r.konto_id, st.organisation_id
          from konto_rolle r join standort st on st.id = r.standort_id
         order by r.konto_id, array_position(array['manager', 'trainer', 'geschaeftsstelle', 'sportler'], r.rolle), st.id) h
 where m.konto_id = h.konto_id and m.organisation_id = h.organisation_id;

-- Bekommt jemand eine Rolle an einem Standort, ist er Mitglied der Organisation
create or replace function mitglied_aus_rolle() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_org bigint;
begin
  select organisation_id into v_org from standort where id = new.standort_id;
  insert into mitglied (konto_id, organisation_id, heimat, heimat_standort_id)
  values (new.konto_id, v_org, not exists (select 1 from mitglied where konto_id = new.konto_id and heimat), new.standort_id)
  on conflict (konto_id, organisation_id) do nothing;
  return null;
end $$;
create trigger konto_rolle_mitglied after insert on konto_rolle for each row execute function mitglied_aus_rolle();

-- Rollen eines Kontos an einem Standort: Organisations-Manager zählen überall in ihrer Organisation als Manager
create or replace function rollen_von(p_konto bigint, p_standort bigint) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(x.rolle order by array_position(array['manager', 'trainer', 'geschaeftsstelle', 'sportler'], x.rolle)),
                  '{}'::text[])
    from (select r.rolle from konto_rolle r where r.konto_id = p_konto and r.standort_id = p_standort
          union
          select 'manager' from mitglied m join standort st on st.organisation_id = m.organisation_id
           where m.konto_id = p_konto and st.id = p_standort and m.org_manager) x;
$$;

create or replace function akt_standort() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select st.id
    from standort st
   where st.aktiv
     and st.id = (select case when kopfzeile('x-standort') ~ '^[0-9]{1,18}$' then kopfzeile('x-standort')::bigint end)
     and (exists (select 1 from konto_rolle r where r.konto_id = ich_id() and r.standort_id = st.id)
          or exists (select 1 from mitglied m where m.konto_id = ich_id() and m.organisation_id = st.organisation_id and m.org_manager));
$$;

-- ---------------------------------------------------------------------
--  3. Organisation an Katalog, Sportlern, Rädern, Teilen, Rechnungen
-- ---------------------------------------------------------------------
create or replace function org_setzen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.organisation_id is null and new.standort_id is not null then
    select organisation_id into new.organisation_id from standort where id = new.standort_id;
  end if;
  return new;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['sportler', 'kategorie', 'tag', 'tag_gruppe', 'radtyp', 'merkmal', 'merkmal_wert', 'merkmal_ziel',
                           'merkmal_pflicht', 'ausblendung', 'artikel', 'rad', 'stueck', 'rechnung'] loop
    execute format('alter table %I add column organisation_id bigint references organisation (id)', t);
    execute format('update %I x set organisation_id = st.organisation_id from standort st where st.id = x.standort_id', t);
    execute format('create index %I on %I (organisation_id)', t || '_organisation', t);
    execute format('create trigger %I before insert on %I for each row execute function org_setzen()', t || '_org', t);
  end loop;
end $$;
-- Diese Zeilen haben immer einen Standort, also auch eine Organisation (Vorgaben ohne Standort bleiben ohne)
alter table sportler alter column organisation_id set not null;
alter table artikel  alter column organisation_id set not null;
alter table rad      alter column organisation_id set not null;
alter table stueck   alter column organisation_id set not null;
alter table rechnung alter column organisation_id set not null;
alter table kategorie alter column organisation_id set not null;
alter table tag      alter column organisation_id set not null;

-- ---------------------------------------------------------------------
--  4. Konten mit E-Mail, Sportler ↔ Konto, Zuständige, interne IDs
-- ---------------------------------------------------------------------
alter table konto add column email text check (email is null or (email = lower(trim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'));
alter table konto add column email_bestaetigt_am timestamptz;
alter table konto add column auth_user_id text;   -- Benutzer in Neon Auth (nach der ersten Anmeldung per E-Mail)
create unique index konto_email on konto (email);
create unique index konto_auth_user on konto (auth_user_id);

alter table sportler add column konto_id bigint references konto (id) on delete set null;
alter table sportler add column zustaendig_konto_id bigint references konto (id) on delete set null;   -- zuständiger Mechaniker
update sportler s set konto_id = k.id from konto k where k.sportler_id = s.id;
create unique index sportler_konto_org on sportler (organisation_id, konto_id);

-- Kurze, zufällige interne ID (steht künftig im QR-Code; die Nummer bleibt sichtbar)
create or replace function neue_uid() returns text
language sql volatile set search_path = public, extensions, pg_temp as $$
  select upper(encode(gen_random_bytes(5), 'hex'));
$$;

alter table rad add column uid text not null default neue_uid();
alter table rad add column zustaendig_konto_id bigint references konto (id) on delete set null;   -- abweichend vom Sportler
alter table rad add column eigentuemer_extern text check (eigentuemer_extern is null or (trim(eigentuemer_extern) <> '' and length(eigentuemer_extern) <= 80));
create unique index rad_uid on rad (uid);
alter table stueck add column uid text not null default neue_uid();
create unique index stueck_uid on stueck (uid);

-- Rad-Liste der App mit den neuen Spalten (angehängt, Reihenfolge der alten bleibt)
create or replace view v_rad with (security_invoker = true) as
select r.id, r.bezeichnung, r.typ, r.rahmennummer, r.groesse, r.eigentuemer_id, r.aktiv, r.notiz,
       z.sportler_id as fahrer_id,
       s.name        as fahrer,
       z.gueltig_ab  as fahrer_seit,
       r.marke,
       r.geaendert_am,
       r.ort,
       r.merkmale,
       r.eigentuemer_fahrer,
       r.uid,
       r.zustaendig_konto_id,
       r.eigentuemer_extern,
       r.organisation_id
from rad r
left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
left join sportler s  on s.id = z.sportler_id;

-- Alte Codes (SN-BR-01, SN-L-301 …) → interne ID, damit alte Etiketten weiter scannen
create table code_alt (
  code             text primary key,
  art              text not null check (art in ('rad', 'stueck')),
  uid              text not null,
  organisation_id  bigint not null references organisation (id),
  angelegt         timestamptz not null default now()
);
insert into code_alt (code, art, uid, organisation_id) select id, 'rad', uid, organisation_id from rad;
insert into code_alt (code, art, uid, organisation_id) select nummer, 'stueck', uid, organisation_id from stueck;

-- ---------------------------------------------------------------------
--  5. Links, Partner, Leihe, Fahrerwechsel, Fotos, Übergaben
-- ---------------------------------------------------------------------
-- Einladungs-Links (22.1): Gruppe (Sportler einer Organisation), persönlich
-- (für einen angelegten Sportler), Team (Rolle) und Leih-Link (Partner + Räder)
create table einladungslink (
  id               bigint generated always as identity primary key,
  organisation_id  bigint not null references organisation (id),
  art              text not null check (art in ('gruppe', 'persoenlich', 'team', 'leih')),
  token_hash       text not null unique,            -- nur die Prüfsumme
  standort_id      bigint references standort (id),
  sportler_id      bigint references sportler (id) on delete cascade,
  rolle            text check (rolle is null or rolle in ('manager', 'trainer', 'geschaeftsstelle', 'sportler', 'org_manager')),
  leihe_id         bigint,                          -- Verweis unten nach Anlage von leihe
  einmalig         boolean not null default false,
  angelegt_von     bigint references konto (id) on delete set null,
  angelegt         timestamptz not null default now(),
  zuletzt_benutzt  timestamptz,
  gueltig_bis      timestamptz,                     -- Gruppen-Link: 30 Tage nach letzter Nutzung
  benutzt_am       timestamptz,
  widerrufen_am    timestamptz
);
create index einladungslink_org on einladungslink (organisation_id);

create table partnerschaft (
  id           bigint generated always as identity primary key,
  org_a        bigint not null references organisation (id),
  org_b        bigint not null references organisation (id),
  seit         timestamptz not null default now(),
  angelegt_von bigint references konto (id) on delete set null,
  beendet_am   timestamptz,
  beendet_von  bigint references konto (id) on delete set null,
  check (org_a < org_b)
);
create unique index partnerschaft_aktiv on partnerschaft (org_a, org_b) where beendet_am is null;

create table leihe (
  id                     bigint generated always as identity primary key,
  eigentuemer_org        bigint not null references organisation (id),
  entleiher_org          bigint not null references organisation (id),
  entleiher_standort_id  bigint references standort (id),          -- wo das Rad beim Entleiher steht
  fahrer_sportler_id     bigint references sportler (id) on delete set null,
  wunsch_rueckgabe       date,
  status                 text not null default 'angeboten'
                           check (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet', 'zurueck', 'abgelehnt', 'zurueckgezogen')),
  notiz                  text,
  angelegt_von           bigint references konto (id) on delete set null,
  angelegt               timestamptz not null default now(),
  verliehen_am           timestamptz,
  rueckgabe_gemeldet_am  timestamptz,
  zurueck_am             timestamptz,
  erinnert_am            timestamptz,
  check (eigentuemer_org <> entleiher_org)
);
create index leihe_eigentuemer on leihe (eigentuemer_org);
create index leihe_entleiher on leihe (entleiher_org);
alter table einladungslink add constraint einladungslink_leihe_fkey foreign key (leihe_id) references leihe (id) on delete cascade;

create table leihe_teil (
  id             bigint generated always as identity primary key,
  leihe_id       bigint not null references leihe (id) on delete cascade,
  rad_id         text references rad (id) on update cascade,
  stueck_nummer  text references stueck (nummer) on update cascade,
  eigenes_teil   boolean not null default false,   -- Teil des Entleihers, virtuell ans Leihrad gebaut
  check ((rad_id is null) <> (stueck_nummer is null))
);
create unique index leihe_teil_rad on leihe_teil (leihe_id, rad_id) where rad_id is not null;
create unique index leihe_teil_stueck on leihe_teil (leihe_id, stueck_nummer) where stueck_nummer is not null;

create table fahrerwechsel (
  id               bigint generated always as identity primary key,
  leihe_id         bigint not null references leihe (id) on delete cascade,
  rad_id           text not null references rad (id) on update cascade,
  neuer_sportler_id bigint references sportler (id) on delete set null,
  notiz            text,
  status           text not null default 'offen' check (status in ('offen', 'genehmigt', 'abgelehnt')),
  angefragt_von    bigint references konto (id) on delete set null,
  angefragt_am     timestamptz not null default now(),
  entschieden_von  bigint references konto (id) on delete set null,
  entschieden_am   timestamptz
);
create index fahrerwechsel_leihe on fahrerwechsel (leihe_id);

-- Übergabeprotokolle (22.2): Ausgabe/Rückgabe eines Rads oder Teils, auch bei Leihen
create table uebergabe (
  id               bigint generated always as identity primary key,
  organisation_id  bigint not null references organisation (id),
  standort_id      bigint references standort (id),
  art              text not null check (art in ('ausgabe', 'rueckgabe')),
  rad_id           text references rad (id) on update cascade,
  stueck_nummer    text references stueck (nummer) on update cascade,
  leihe_id         bigint references leihe (id) on delete set null,
  sportler_id      bigint references sportler (id) on delete set null,
  zustand          text,
  notiz            text,
  konto_id         bigint references konto (id) on delete set null,
  zeit             timestamptz not null default now(),
  check (rad_id is not null or stueck_nummer is not null)
);
create index uebergabe_org on uebergabe (organisation_id);
create index uebergabe_rad on uebergabe (rad_id);

-- Fotos an Rädern, Teilen und Übergaben (22.2). Die Datei liegt im privaten
-- Bucket von Neon Object Storage; hier nur Schlüssel und Angaben.
-- Höchstens 3 je Rad bzw. Teil, 6 je Übergabe (Trigger medium_grenze).
create table medium (
  id               bigint generated always as identity primary key,
  organisation_id  bigint not null references organisation (id),
  rad_id           text references rad (id) on update cascade on delete cascade,
  stueck_nummer    text references stueck (nummer) on update cascade on delete cascade,
  uebergabe_id     bigint references uebergabe (id) on delete cascade,
  schluessel       text not null unique check (schluessel ~ '^[A-Za-z0-9/_.-]{8,200}$'),
  mime             text not null default 'image/jpeg' check (mime in ('image/jpeg', 'image/webp', 'image/png')),
  bytes            integer check (bytes is null or bytes between 1 and 5000000),
  breite           integer,
  hoehe            integer,
  konto_id         bigint references konto (id) on delete set null,
  angelegt         timestamptz not null default now(),
  geloescht_am     timestamptz,   -- Datei wird danach vom Morgenlauf entfernt
  check (num_nonnulls(rad_id, stueck_nummer, uebergabe_id) = 1)
);
create index medium_rad on medium (rad_id) where geloescht_am is null;
create index medium_stueck on medium (stueck_nummer) where geloescht_am is null;
create index medium_uebergabe on medium (uebergabe_id) where geloescht_am is null;

create or replace function medium_grenze() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.rad_id is not null and (select count(*) from medium where rad_id = new.rad_id and geloescht_am is null) >= 3 then
    raise exception 'Höchstens 3 Fotos je Rad';
  elsif new.stueck_nummer is not null and (select count(*) from medium where stueck_nummer = new.stueck_nummer and geloescht_am is null) >= 3 then
    raise exception 'Höchstens 3 Fotos je Teil';
  elsif new.uebergabe_id is not null and (select count(*) from medium where uebergabe_id = new.uebergabe_id and geloescht_am is null) >= 6 then
    raise exception 'Höchstens 6 Fotos je Übergabe';
  end if;
  return new;
end $$;
create trigger medium_grenze before insert on medium for each row execute function medium_grenze();

-- ---------------------------------------------------------------------
--  6. Protokoll (schreibt die Datenbank selbst, per Trigger)
--  Stufen: alltag (24 Monate), lang (5 Jahre: Räder, Leihen, Fahrerwechsel,
--  Rollen, neu angelegtes Material, erledigte Tickets), rechnung (10 Jahre).
-- ---------------------------------------------------------------------
create table protokoll (
  id               bigint generated always as identity primary key,
  zeit             timestamptz not null default now(),
  konto_id         bigint references konto (id) on delete set null,
  konto_name       text,
  rolle            text,
  organisation_id  bigint references organisation (id),
  standort_id      bigint references standort (id) on delete set null,
  tabelle          text not null,
  objekt           text,
  aktion           text not null check (aktion in ('anlegen', 'aendern', 'loeschen')),
  vorher           jsonb,
  nachher          jsonb,
  stufe            text not null default 'alltag' check (stufe in ('alltag', 'lang', 'rechnung'))
);
create index protokoll_org_zeit on protokoll (organisation_id, zeit desc);
create index protokoll_objekt on protokoll (tabelle, objekt);

create or replace function protokoll_schreiben() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_alt   jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_neu   jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_z     jsonb := coalesce(v_neu, v_alt);
  v_weg   text[] := array['geaendert_am', 'pin_hash', 'fehlversuche', 'gesperrt_bis', 'zuletzt', 'neu_gesehen', 'logo', 'fuss_logo',
                          'daten', 'vorschau', 'token_hash'];
  v_vor   jsonb := '{}';
  v_nach  jsonb := '{}';
  k       text;
  v_org   bigint;
  v_st    bigint;
  v_stufe text := 'alltag';
  v_obj   text;
begin
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(v_neu) loop
      if k <> all (v_weg) and (v_alt -> k) is distinct from (v_neu -> k) then
        v_vor := v_vor || jsonb_build_object(k, v_alt -> k);
        v_nach := v_nach || jsonb_build_object(k, v_neu -> k);
      end if;
    end loop;
    if v_nach = '{}'::jsonb then return null; end if;
  else
    v_vor := case when tg_op = 'DELETE' then v_alt - v_weg end;
    v_nach := case when tg_op = 'INSERT' then v_neu - v_weg end;
  end if;
  v_st := coalesce(case when v_z ? 'standort_id' then (v_z ->> 'standort_id')::bigint end, akt_standort());
  v_org := coalesce(case when v_z ? 'organisation_id' then (v_z ->> 'organisation_id')::bigint end,
                    case when v_z ? 'eigentuemer_org' then (v_z ->> 'eigentuemer_org')::bigint end,
                    (select organisation_id from standort where id = v_st));
  v_obj := coalesce(v_z ->> 'id', v_z ->> 'code', v_z ->> 'nummer',
                    case when tg_table_name in ('konto_rolle', 'mitglied') then v_z ->> 'konto_id' end);
  if tg_table_name = 'rechnung' then v_stufe := 'rechnung';
  elsif tg_table_name in ('rad', 'zuordnung', 'leihe', 'leihe_teil', 'fahrerwechsel', 'partnerschaft', 'mitglied', 'konto_rolle', 'konto', 'organisation') then v_stufe := 'lang';
  elsif tg_op = 'INSERT' and tg_table_name in ('artikel', 'stueck', 'sportler') then v_stufe := 'lang';
  elsif tg_table_name = 'ticket' and tg_op = 'UPDATE' and (v_neu ->> 'status') = 'erledigt' then v_stufe := 'lang';
  end if;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  values (ich_id(), ich_name(), meine_rolle(), v_org, v_st, tg_table_name, v_obj,
          case tg_op when 'INSERT' then 'anlegen' when 'UPDATE' then 'aendern' else 'loeschen' end,
          nullif(v_vor, '{}'::jsonb), nullif(v_nach, '{}'::jsonb), v_stufe);
  return null;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['rad', 'stueck', 'sportler', 'artikel', 'zuordnung', 'ticket', 'rechnung', 'buchung', 'lagerort',
                           'konto', 'konto_rolle', 'mitglied', 'organisation', 'leihe', 'leihe_teil', 'fahrerwechsel',
                           'partnerschaft', 'uebergabe', 'kategorie', 'tag', 'termin', 'koffer_soll'] loop
    execute format('create trigger %I after insert or update or delete on %I for each row execute function protokoll_schreiben()',
                   t || '_protokoll', t);
  end loop;
end $$;

-- Alte Einträge löschen (läuft mit nutzung_melden mit, höchstens einmal am Tag)
create or replace function protokoll_aufraeumen() returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  delete from protokoll
   where (stufe = 'alltag' and zeit < now() - interval '24 months')
      or (stufe = 'lang' and zeit < now() - interval '5 years')
      or (stufe = 'rechnung' and zeit < now() - interval '10 years');
$$;

-- ---------------------------------------------------------------------
--  7. Nutzungsauswertung
-- ---------------------------------------------------------------------
create table app_geheimnis (
  name  text primary key,
  wert  text not null
);
insert into app_geheimnis (name, wert) values ('nutzung', encode(gen_random_bytes(32), 'hex'));

create table nutzung_ereignis (
  id           bigint generated always as identity primary key,
  zeit         timestamptz not null,
  nutzer       text not null,         -- pseudonyme Kennung, z. B. N-7f3a91c2 (aus Konto + Geheimnis)
  sitzung      text,                  -- zufällige Kennung je App-Öffnung
  rolle        text,
  standort_id  bigint references standort (id) on delete set null,
  ansicht      text,
  aktion       text,
  suche        boolean not null default false,
  fehler       text,
  app_version  text
);
create index nutzung_zeit on nutzung_ereignis (zeit);

-- p_ereignisse: [{ "t": ISO-Zeit, "s": Sitzung, "v": Ansicht, "a": Aktion, "q": Suche ja/nein, "f": Fehler }]
-- Keine Texte aus Eingaben, keine IDs von Artikeln, Rädern oder Sportlern.
create or replace function nutzung_melden(p_ereignisse jsonb, p_version text default null) returns integer
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_k    bigint := ich_id();
  v_n    text;
  n      integer;
begin
  if v_k is null or jsonb_typeof(p_ereignisse) <> 'array' then return 0; end if;
  v_n := 'N-' || substr(encode(hmac(v_k::text, (select wert from app_geheimnis where name = 'nutzung'), 'sha256'), 'hex'), 1, 8);
  insert into nutzung_ereignis (zeit, nutzer, sitzung, rolle, standort_id, ansicht, aktion, suche, fehler, app_version)
  select least(greatest(coalesce((e ->> 't')::timestamptz, now()), now() - interval '2 days'), now()),
         v_n, left(e ->> 's', 20), meine_rolle(), akt_standort(),
         left(e ->> 'v', 40), left(e ->> 'a', 40), coalesce((e ->> 'q')::boolean, false), left(e ->> 'f', 120), left(p_version, 20)
    from (select e from jsonb_array_elements(p_ereignisse) e limit 300) x;
  get diagnostics n = row_count;
  -- Aufräumen: Nutzung nach 180 Tagen, Protokoll nach Stufe (höchstens einmal am Tag)
  if not exists (select 1 from app_geheimnis where name = 'aufgeraeumt' and wert = current_date::text) then
    delete from nutzung_ereignis where zeit < now() - interval '180 days';
    perform protokoll_aufraeumen();
    insert into app_geheimnis (name, wert) values ('aufgeraeumt', current_date::text)
      on conflict (name) do update set wert = excluded.wert;
  end if;
  return n;
end $$;

-- ---------------------------------------------------------------------
--  8. Zugriff: Zeilenschutz für die neuen Tabellen
--  Gelesen wird nur die eigene Organisation; geschrieben wird nur über
--  Datenbankfunktionen (kommen mit 22.1–22.4).
-- ---------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['organisation', 'mitglied', 'code_alt', 'einladungslink', 'partnerschaft', 'leihe', 'leihe_teil',
                           'fahrerwechsel', 'uebergabe', 'medium', 'protokoll', 'app_geheimnis', 'nutzung_ereignis'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anonymous', t);
  end loop;
end $$;

grant select on organisation, mitglied, code_alt, partnerschaft, leihe, leihe_teil, fahrerwechsel, uebergabe, medium, protokoll to anonymous;

create policy lesen on organisation for select to anonymous
  using (id = (select akt_org())
         or exists (select 1 from partnerschaft p where p.beendet_am is null
                       and (select akt_org()) in (p.org_a, p.org_b) and organisation.id in (p.org_a, p.org_b)));
create policy lesen on mitglied for select to anonymous
  using (organisation_id = (select akt_org()) and ((select rolle_in('admin', 'manager')) or konto_id = (select ich_id())));
create policy lesen on code_alt for select to anonymous
  using (organisation_id = (select akt_org()));
create policy lesen on partnerschaft for select to anonymous
  using ((select akt_org()) in (org_a, org_b) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on leihe for select to anonymous
  using ((select akt_org()) in (eigentuemer_org, entleiher_org) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on leihe_teil for select to anonymous
  using (exists (select 1 from leihe l where l.id = leihe_teil.leihe_id));
create policy lesen on fahrerwechsel for select to anonymous
  using (exists (select 1 from leihe l where l.id = fahrerwechsel.leihe_id));
create policy lesen on uebergabe for select to anonymous
  using (organisation_id = (select akt_org()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on medium for select to anonymous
  using (organisation_id = (select akt_org()) and geloescht_am is null
         and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on protokoll for select to anonymous
  using (organisation_id = (select akt_org()) and (select rolle_in('admin', 'manager', 'geschaeftsstelle')));

-- Funktionen: nur, was die App aufrufen soll
revoke execute on function standort_organisation(), mitglied_aus_rolle(), org_setzen(), medium_grenze(), protokoll_schreiben(),
  protokoll_aufraeumen(), neue_uid() from public, anonymous;
grant execute on function akt_org(), nutzung_melden(jsonb, text) to anonymous;

commit;
