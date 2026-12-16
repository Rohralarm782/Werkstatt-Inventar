-- =====================================================================
--  Werkstatt — Migration auf 22.8.0
--  Defekt-Anhänger: wiederverwendbare Anhänger mit QR-Code (3D-Druck),
--  die beim Ticket zugeordnet werden. Scannen führt zum Ticket; nach dem
--  Abschließen oder Stornieren ist der Anhänger wieder frei.
--
--  Vorher muss gelaufen sein: db/migration_22.7.0.sql
--  Neu: Tabelle anhaenger (je Standort Nummer 1–999), Spalte
--  ticket.anhaenger (leer = ohne), Index ticket_anhaenger_belegt (ein
--  Anhänger höchstens an einem offenen Ticket), Funktionen
--  anhaenger_anlegen, anhaenger_aktiv, ticket_anhaenger.
--  Geändert: app_daten (liefert die Anhänger mit).
--  Vorhandene Daten bleiben unverändert.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 18. Defekt-Anhänger (ab 22.8.0)
-- ---------------------------------------------------------------------
-- Wiederverwendbare Anhänger (z. B. im 3D-Druck) mit QR-Code, die an
-- defektes Material gehängt werden. Jeder Standort hat seine eigene Reihe
-- 1, 2, 3 …; auf dem Anhänger steht ein Link …/?anh=SN-07.
-- Ein Anhänger ist belegt, solange sein Ticket offen oder in Arbeit ist;
-- Abschließen, Stornieren und Verfallen geben ihn von selbst wieder frei.
-- Die Nummer bleibt am alten Ticket stehen (Verlauf).
create table anhaenger (
  standort_id  bigint  not null references standort (id),
  nummer       integer not null check (nummer between 1 and 999),
  aktiv        boolean not null default true,       -- verloren/kaputt: ausblenden, Nummer wird nicht neu vergeben
  angelegt     timestamptz not null default now(),
  primary key (standort_id, nummer)
);

alter table ticket add column anhaenger integer;
alter table ticket add constraint ticket_anhaenger_fkey
  foreign key (standort_id, anhaenger) references anhaenger (standort_id, nummer);
-- Ein Anhänger hängt höchstens an einem offenen Ticket
create unique index ticket_anhaenger_belegt on ticket (standort_id, anhaenger)
  where anhaenger is not null and status in ('offen', 'angenommen');

alter table anhaenger enable row level security;
create policy lesen on anhaenger for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
grant select on anhaenger to anonymous;
create trigger anhaenger_nur_lesen before insert or update or delete on anhaenger
  for each statement execute function nur_lesen_pruefen();

-- Neue Anhänger anlegen (Werkstatt-Manager): die nächsten p_anzahl Nummern.
-- Gibt die neuen Nummern zurück.
create or replace function anhaenger_anlegen(p_anzahl integer) returns integer[]
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_ab  integer;
  v_neu integer[];
begin
  if p_anzahl is null or p_anzahl < 1 or p_anzahl > 50 then raise exception 'Bitte 1 bis 50 Anhänger auf einmal anlegen'; end if;
  perform pg_advisory_xact_lock(hashtext('anhaenger'), v_st::integer);
  select coalesce(max(nummer), 0) into v_ab from anhaenger where standort_id = v_st;
  if v_ab + p_anzahl > 999 then raise exception 'Höchstens 999 Anhänger je Standort'; end if;
  insert into anhaenger (standort_id, nummer)
    select v_st, g from generate_series(v_ab + 1, v_ab + p_anzahl) g;
  select array_agg(g order by g) into v_neu from generate_series(v_ab + 1, v_ab + p_anzahl) g;
  return v_neu;
end $$;

-- Anhänger aus- oder wieder einblenden (Werkstatt-Manager). Ein belegter
-- Anhänger lässt sich nicht ausblenden.
create or replace function anhaenger_aktiv(p_nummer integer, p_aktiv boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  v_t  bigint;
begin
  if not exists (select 1 from anhaenger where standort_id = v_st and nummer = p_nummer) then
    raise exception 'Anhänger % gibt es nicht', p_nummer;
  end if;
  if not coalesce(p_aktiv, true) then
    select id into v_t from ticket where standort_id = v_st and anhaenger = p_nummer and status in ('offen', 'angenommen');
    if v_t is not null then raise exception 'Anhänger % hängt noch an Ticket #% – erst dort abnehmen', p_nummer, v_t; end if;
  end if;
  update anhaenger set aktiv = coalesce(p_aktiv, true) where standort_id = v_st and nummer = p_nummer;
end $$;

-- Anhänger an ein offenes Ticket hängen, wechseln oder abnehmen (p_nummer leer).
create or replace function ticket_anhaenger(p_ticket bigint, p_nummer integer) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  t    ticket;
  v_t  bigint;
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if p_nummer is not null then
    if not exists (select 1 from anhaenger where standort_id = v_st and nummer = p_nummer and aktiv) then
      raise exception 'Anhänger % gibt es hier nicht (oder er ist ausgeblendet)', p_nummer;
    end if;
    perform pg_advisory_xact_lock(hashtext('anhaenger'), v_st::integer);
    select id into v_t from ticket
     where standort_id = v_st and anhaenger = p_nummer and status in ('offen', 'angenommen') and id <> p_ticket;
    if v_t is not null then raise exception 'Anhänger % hängt schon an Ticket #%', p_nummer, v_t; end if;
  end if;
  if t.anhaenger is not distinct from p_nummer then return; end if;
  update ticket set anhaenger = p_nummer where id = p_ticket;
end $$;

grant execute on function anhaenger_anlegen(integer), anhaenger_aktiv(integer, boolean), ticket_anhaenger(bigint, integer) to anonymous;

-- Laden: dazu die Anhänger des Standorts (ab 22.8.0)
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
                       'rad_vorlage', x.rad_vorlage, 'rad_stellen', x.rad_stellen)), '[]') from standort x),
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
