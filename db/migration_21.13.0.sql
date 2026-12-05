-- =====================================================================
--  Werkstatt — Migration auf 21.13.0
--  Sportler-Tickets: bis zu 3 je Rad (gesamt 5), Bestätigung durch die Werkstatt,
--  Verfall nach 5 Tagen, Zurückziehen, Push „Ticket fertig“
--
--  Vorher muss gelaufen sein: db/migration_21.11.0.sql
--  (21.11.1 bis 21.12.1 hatten keine Migration)
--
--  Einmal komplett im SQL-Editor von Neon ausführen (Run, nicht Explain),
--  danach: Data API → "Refresh schema cache".
--
--  Was passiert:
--  - Neue Spalten in ticket: bestaetigt_am, bestaetigt_von, verfallen,
--    fahrer_info_am. Alle vorhandenen Tickets gelten als bestätigt (auch
--    offene, die ein Sportler gemeldet hat) — es verfällt also nichts
--    Bestehendes. Für bereits abgeschlossene Tickets wird keine
--    Push-Nachricht mehr verschickt.
--  - ticket_anlegen: insgesamt höchstens 5 offene Tickets je Rad; Sportler
--    melden nur, solange weniger als 3 offen sind (je Rad bzw. Teil, vorher
--    1). Wunschtermin Pflicht und frühestens übermorgen, ihre Tickets sind
--    zuerst „zu bestätigen“.
--  - Neu: ticket_bestaetigen (Werkstatt, braucht einen Schritt mit Zeit),
--    ticket_zurueckziehen (Sportler, solange unbestätigt),
--    tickets_verfallen (Morgenlauf, nach 5 Tagen).
--  - Unbestätigte Tickets lassen sich nicht übernehmen, abhaken oder
--    abschließen (stornieren geht). Sportler laden Fotos nur, solange ihr
--    Ticket unbestätigt ist.
--  - Push: Sportler können ein Gerät anmelden und bekommen eine Nachricht,
--    wenn ihr Ticket erledigt oder verfallen ist (push_fahrer_faellig,
--    push_fahrer_erledigt; nur für den Morgenlauf).
--  Sonst bleiben alle Daten erhalten.
-- =====================================================================
begin;

alter table ticket add column bestaetigt_am  timestamptz;
alter table ticket add column bestaetigt_von text;
alter table ticket add column verfallen      boolean not null default false;
alter table ticket add column fahrer_info_am timestamptz;

-- Alles Bestehende gilt als bestätigt; für Abgeschlossenes keine Nachricht mehr
update ticket set bestaetigt_am = angelegt, bestaetigt_von = coalesce(uebernommen_von, angelegt_von);
update ticket set fahrer_info_am = coalesce(erledigt_am, storniert_am, now()) where status in ('erledigt', 'storniert');

create or replace function ticket_uebernahme() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- Vom Sportler gemeldet: erst bestätigen, dann übernehmen (ab 21.13.0)
  if new.status = 'angenommen' and old.status = 'offen' and new.bestaetigt_am is null then
    raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“';
  end if;
  if new.uebernommen_von is distinct from old.uebernommen_von and new.uebernommen_von is not null then
    new.uebernommen_von := coalesce(ich_name(), new.uebernommen_von);
  end if;
  return new;
end $$;

-- Ticket anlegen samt vorgemerktem Material, in einem Schritt. Kommt dieselbe
-- Kennung vom Gerät ein zweites Mal (Nachsenden nach Funkloch), gibt es kein
-- zweites Ticket. Einzelstücke: p_stuecke (Liste) und/oder p_stueck (eines).
-- Sportler dürfen Tickets für ihre eigenen Räder anlegen — ohne Material und
-- Arbeitsschritte, nur in der Werkstatt, mit Wunschtermin (frühestens
-- übermorgen) und nur, solange am Rad bzw. Teil weniger als 3 Tickets offen
-- sind (ab 21.13.0). Insgesamt höchstens 5 offene Tickets je Rad — die
-- letzten 2 Plätze bleiben der Werkstatt. Sportler-Tickets sind zuerst
-- „zu bestätigen“ (bestaetigt_am leer), Tickets der Werkstatt gelten gleich
-- als bestätigt.
-- Ab 20.5.0: p_zuweisen = Name einer Person mit Werkstatt-Rolle (Manager oder
-- Trainer) an diesem Standort — das Ticket ist dann gleich übernommen, mit
-- p_aufwand (klein | mittel | groß). Sportler können nicht zuweisen.
create or replace function ticket_anlegen(
  p_rad text, p_problem text, p_fahrbereit boolean,
  p_soll_fertig date default null, p_naechstmoeglich boolean default false,
  p_anlass text default null, p_arbeitsort text default 'Werkstatt',
  p_positionen jsonb default '[]'::jsonb, p_bearbeiter text default null,
  p_client_id uuid default null, p_stueck text default null, p_stuecke text[] default null,
  p_zuweisen text default null, p_aufwand text default null
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint;
  v_rolle    text;
  v_id       bigint;
  v_rad      text := nullif(trim(coalesce(p_rad, '')), '');
  v_fahrer   bigint;
  v_kt       bigint;
  v_pos      jsonb;
  v_stuecke  text[];
  v_fehlt    text;
  v_raeder   text[];
  v_wer      text;
  v_aufwand  text;
  v_fest     boolean;
  v_voll     text;
  v_frueh    date := (now() at time zone 'Europe/Berlin')::date + 2;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  -- Werkstatt-Rolle geht vor; sonst nur als Sportler (eigene Räder und fest zugeordnetes Material)
  v_rolle := case when rolle_in('admin', 'manager', 'trainer') then 'werkstatt'
                  when mein_sportler() is not null then 'sportler' end;
  if v_rolle is null then raise exception 'Keine Berechtigung'; end if;
  p_bearbeiter := ich_name();

  if p_client_id is not null then
    select id into v_id from ticket where client_id = p_client_id;
    if found then return v_id; end if;
  end if;

  if coalesce(trim(p_problem), '') = '' then raise exception 'Problem fehlt'; end if;

  -- Einzelstücke: beide Angaben zusammen, ohne Leere und Doppelte, Reihenfolge bleibt
  select coalesce(array_agg(n order by i), '{}') into v_stuecke
    from (select n, min(i) as i
            from unnest(coalesce(p_stuecke, '{}') || array[p_stueck]) with ordinality as x(n, i)
           where nullif(trim(n), '') is not null
           group by n) y;

  select string_agg(n, ', ') into v_fehlt
    from unnest(v_stuecke) as n where not exists (select 1 from stueck where nummer = n and standort_id = v_st);
  if v_fehlt is not null then raise exception 'Unbekanntes Einzelstück: %', v_fehlt; end if;

  -- Sportler meldet für eigenes Material (ab 21.6.0): alle Teile fest ihm zugeordnet
  v_fest := v_rolle = 'sportler' and cardinality(v_stuecke) > 0
            and not exists (select 1 from stueck where nummer = any (v_stuecke) and sportler_id is distinct from mein_sportler());

  -- Ohne Rad: stecken die Teile an genau einem Rad, gilt das Ticket für dieses Rad
  -- (nicht bei eigenem Material eines Sportlers: dann gilt es für die Teile)
  if v_rad is null and cardinality(v_stuecke) > 0 and not v_fest then
    select array_agg(distinct rad_id) into v_raeder from stueck where nummer = any (v_stuecke) and rad_id is not null;
    if cardinality(v_raeder) = 1 then v_rad := v_raeder[1]; end if;
  end if;
  -- Ohne Rad und ohne Einzelstück: allgemeines Ticket (z. B. Werkstatt aufräumen), nicht für Sportler

  if v_rolle = 'sportler' then
    p_positionen := '[]'::jsonb;
    p_arbeitsort := 'Werkstatt';
    p_naechstmoeglich := false;
    -- Wunschtermin (ab 21.13.0): Pflicht, frühestens übermorgen
    if p_soll_fertig is null then raise exception 'Bitte angeben, bis wann du es brauchst'; end if;
    if p_soll_fertig < v_frueh then
      raise exception 'Frühestens bis übermorgen (%) – für Dringendes bitte die Werkstatt direkt ansprechen', to_char(v_frueh, 'DD.MM.');
    end if;
    if v_rad is null and v_fest then
      -- Eigenes Material: nur solange pro Teil weniger als 3 Tickets offen sind (ab 21.13.0; vorher 1)
      perform pg_advisory_xact_lock(hashtext('ticket_sportler_' || mein_sportler()));
      select string_agg(n, ', ' order by n) into v_voll
        from unnest(v_stuecke) as n
       where (select count(*) from ticket t join ticket_stueck ts on ts.ticket_id = t.id
               where ts.nummer = n and t.status in ('offen', 'angenommen')) >= 3;
      if v_voll is not null then
        raise exception 'Für % sind schon 3 Tickets offen – weitere bitte direkt mit der Werkstatt', v_voll;
      end if;
    else
      if v_rad is null or not mein_rad(v_rad) then raise exception 'Tickets nur für die eigenen Räder und das eigene Material'; end if;
      if exists (select 1 from stueck where nummer = any (v_stuecke) and rad_id is distinct from v_rad) then
        raise exception 'Nur Teile, die an deinem Rad sind';
      end if;
      -- Sportler: nur solange am Rad weniger als 3 Tickets offen sind (ab 21.13.0; vorher 1)
      perform pg_advisory_xact_lock(hashtext('ticket_rad_' || v_rad));
      if (select count(*) from ticket where rad_id = v_rad and status in ('offen', 'angenommen')) >= 3 then
        raise exception 'Für dieses Rad sind schon 3 Tickets offen – weitere bitte direkt mit der Werkstatt';
      end if;
    end if;
  elsif v_rad is not null then
    -- Werkstatt: insgesamt höchstens 5 offene Tickets je Rad (ab 21.13.0)
    perform pg_advisory_xact_lock(hashtext('ticket_rad_' || v_rad));
    if (select count(*) from ticket where rad_id = v_rad and status in ('offen', 'angenommen')) >= 5 then
      raise exception 'Für dieses Rad sind schon 5 Tickets offen – erst eins abschließen oder ergänzen';
    end if;
  end if;

  p_arbeitsort := coalesce(nullif(trim(p_arbeitsort), ''), 'Werkstatt');
  perform ort_pruefen(v_st, p_arbeitsort);

  -- Gleich jemandem zuweisen (nur Werkstatt-Rolle, nur an Manager/Trainer hier)
  if v_rolle = 'werkstatt' and nullif(trim(coalesce(p_zuweisen, '')), '') is not null then
    select k.name into v_wer
      from konto k
     where k.aktiv and lower(trim(k.name)) = lower(trim(p_zuweisen))
       and exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = v_st
                                               and r.rolle in ('manager', 'trainer'))
     order by k.id limit 1;
    if v_wer is null then raise exception 'Zuweisen geht nur an Werkstatt-Personen dieses Standorts: %', p_zuweisen; end if;
    v_aufwand := coalesce(nullif(trim(coalesce(p_aufwand, '')), ''), 'klein');
    if v_aufwand not in ('klein', 'mittel', 'groß') then raise exception 'Unbekannter Aufwand: %', p_aufwand; end if;
  end if;

  if v_rad is not null then
    select sportler_id into v_fahrer from zuordnung where rad_id = v_rad and gueltig_bis is null;
    -- Kostenträger: Eigentümer des Rads; „Fahrer selbst“ = wer es gerade fährt (ab 21.3.0)
    select case when eigentuemer_fahrer then v_fahrer else eigentuemer_id end into v_kt
      from rad where id = v_rad and standort_id = v_st;
    if not found then raise exception 'Unbekanntes Rad: %', v_rad; end if;
  elsif cardinality(v_stuecke) > 0 then
    -- Nur Einzelstücke, alle fest bei einem Sportler (ab 21.6.0): er ist der Fahrer des Tickets
    select min(sportler_id) into v_fahrer from stueck where nummer = any (v_stuecke)
    having count(distinct sportler_id) = 1 and count(*) = count(sportler_id);
  end if;

  insert into ticket (rad_id, fahrer_id, problem, fahrbereit, soll_fertig, naechstmoeglich,
                      anlass, kostentraeger_id, arbeitsort, angelegt_von, client_id, standort_id,
                      status, uebernommen_von, aufwand, bestaetigt_am, bestaetigt_von)
  values (v_rad, v_fahrer, trim(p_problem), coalesce(p_fahrbereit, true), p_soll_fertig, coalesce(p_naechstmoeglich, false),
          nullif(trim(p_anlass), ''), v_kt, p_arbeitsort, p_bearbeiter, p_client_id, v_st,
          case when v_wer is null then 'offen' else 'angenommen' end, v_wer, coalesce(v_aufwand, 'klein'),
          case when v_rolle = 'werkstatt' then now() end, case when v_rolle = 'werkstatt' then p_bearbeiter end)
  on conflict (client_id) do nothing
  returning id into v_id;

  -- Gleichzeitig angekommen: das andere hat gewonnen, dessen Ticket gilt.
  if v_id is null then
    select id into v_id from ticket where client_id = p_client_id;
    return v_id;
  end if;

  insert into ticket_stueck (ticket_id, nummer) select v_id, n from unnest(v_stuecke) as n;

  -- Schritte: {"code":"A-104","menge":1} oder {"titel":"Laufrad zentrieren","dauer_min":20}
  for v_pos in select * from jsonb_array_elements(coalesce(p_positionen, '[]'::jsonb)) loop
    if nullif(v_pos ->> 'code', '') is not null
       and not exists (select 1 from artikel where code = v_pos ->> 'code' and standort_id = v_st) then
      raise exception 'Unbekannter Artikel: %', v_pos ->> 'code';
    end if;
    insert into ticket_position (ticket_id, code, titel, menge, dauer_min)
    values (v_id, nullif(v_pos ->> 'code', ''), nullif(trim(v_pos ->> 'titel'), ''),
            coalesce((v_pos ->> 'menge')::numeric, 1), (v_pos ->> 'dauer_min')::integer);
  end loop;

  -- Einzelstücke mit Ticket müssen geprüft werden: „frei“ wird zu „zu prüfen“
  -- („defekt“ bleibt „defekt“).
  update stueck set zustand = 'zu prüfen' where nummer = any (v_stuecke) and zustand = 'frei';

  return v_id;
end $$;

-- Ticket abschließen: alle noch offenen Schritte auf einmal (Material wird zur
-- Entnahme am Arbeitsort). Blockiert, solange ein Teil am Rad oder ein
-- Einzelstück des Tickets "zu prüfen" ist.
create or replace function ticket_abschliessen(p_ticket bigint, p_bearbeiter text default null) returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint := recht_arbeiten();
  t          ticket;
  p          record;
  v_summe    numeric := 0;
  v_offen    text;
  v_buchung  bigint;
begin
  p_bearbeiter := ich_name();
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status in ('erledigt', 'storniert') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.bestaetigt_am is null then raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“'; end if;

  select string_agg(nummer, ', ' order by nummer) into v_offen
    from stueck
   where (rad_id = t.rad_id or nummer in (select nummer from ticket_stueck where ticket_id = p_ticket))
     and zustand = 'zu prüfen';
  if v_offen is not null then raise exception 'Erst prüfen und freigeben: %', v_offen; end if;

  for p in select * from ticket_position
            where ticket_id = p_ticket and status = 'reserviert' order by id for update loop
    if p.code is null then
      update ticket_position set status = 'erledigt', erledigt_am = now(), erledigt_von = p_bearbeiter where id = p.id;
    else
      v_summe := v_summe + material_ausgeben(p.code, p.menge, t.arbeitsort, t.kostentraeger_id, p_ticket, null, p_bearbeiter);
      select max(id) into v_buchung from buchung where ticket_id = p_ticket and code = p.code and art = 'entnahme';
      update ticket_position set status = 'gebucht', erledigt_am = now(), erledigt_von = p_bearbeiter, buchung_id = v_buchung
       where id = p.id;
    end if;
  end loop;

  update ticket set status = 'erledigt', erledigt_am = now(), erledigt_von = p_bearbeiter where id = p_ticket;
  perform fotos_aufraeumen();
  return v_summe;
end $$;

-- ---------------------------------------------------------------------
--  Einen Schritt abhaken. Material wird sofort am Arbeitsort an den
--  Kostenträger gebucht; das Ticket bleibt offen. Gibt den Betrag zurück.
-- ---------------------------------------------------------------------
create or replace function position_erledigen(p_position bigint, p_bearbeiter text default null) returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint := recht_arbeiten();
  v_tid      bigint;
  t          ticket;
  p          ticket_position;
  v_betrag   numeric := 0;
  v_buchung  bigint;
begin
  p_bearbeiter := ich_name();
  select ticket_id into v_tid from ticket_position where id = p_position;
  if not found then raise exception 'Schritt % nicht gefunden', p_position; end if;
  select * into t from ticket where id = v_tid and standort_id = v_st for update;          -- erst das Ticket, dann der Schritt (wie beim Abschließen)
  if not found then raise exception 'Schritt % nicht gefunden', p_position; end if;
  select * into p from ticket_position where id = p_position for update;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.bestaetigt_am is null then raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“'; end if;
  if p.status <> 'reserviert' then raise exception 'Schritt ist schon erledigt oder freigegeben'; end if;

  if p.code is not null then
    v_betrag := material_ausgeben(p.code, p.menge, t.arbeitsort, t.kostentraeger_id, t.id, null, p_bearbeiter);
    select max(id) into v_buchung from buchung where ticket_id = t.id and code = p.code and art = 'entnahme';
    update ticket_position set status = 'gebucht', erledigt_am = now(), erledigt_von = p_bearbeiter, buchung_id = v_buchung
     where id = p.id;
  else
    update ticket_position set status = 'erledigt', erledigt_am = now(), erledigt_von = p_bearbeiter
     where id = p.id;
  end if;
  return v_betrag;
end $$;

-- ---------------------------------------------------------------------
--  Vom Sportler gemeldete Tickets (ab 21.13.0)
-- ---------------------------------------------------------------------
-- Bestätigen: mindestens ein offener Schritt mit Arbeitszeit (Teile nach
-- Bedarf) und ein Termin. Erst danach lässt sich das Ticket übernehmen,
-- abhaken und abschließen. Bereits bestätigt: nichts zu tun.
create or replace function ticket_bestaetigen(p_ticket bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  t    ticket;
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.bestaetigt_am is not null then return; end if;
  if not exists (select 1 from ticket_position p
                   left join artikel a on a.code = p.code and a.standort_id = v_st
                  where p.ticket_id = p_ticket and p.status = 'reserviert'
                    and coalesce(case when p.code is null then p.dauer_min else a.dauer_min end, 0) > 0) then
    raise exception 'Erst mindestens einen Schritt mit Arbeitszeit eintragen';
  end if;
  if t.soll_fertig is null and not t.naechstmoeglich then raise exception 'Bitte erst „Soll fertig“ setzen'; end if;
  update ticket set bestaetigt_am = now(), bestaetigt_von = ich_name() where id = p_ticket;
end $$;

-- Zurückziehen durch den Sportler: nur eigene Tickets, solange sie noch
-- nicht bestätigt sind. Wie Stornieren, Reservierungen werden frei.
create or replace function ticket_zurueckziehen(p_ticket bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint;
  t    ticket;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found or mein_sportler() is null
     or not (t.fahrer_id = mein_sportler() or t.kostentraeger_id = mein_sportler()
             or (t.rad_id is not null and mein_rad(t.rad_id))) then
    raise exception 'Ticket % nicht gefunden', p_ticket;
  end if;
  if t.status <> 'offen' or t.bestaetigt_am is not null then
    raise exception 'Die Werkstatt hat das Ticket schon bestätigt – bitte direkt ansprechen';
  end if;
  update ticket_position set status = 'storniert' where ticket_id = p_ticket and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = ich_name() where id = p_ticket;
  perform fotos_aufraeumen();
end $$;

-- Nicht binnen 5 Tagen bestätigte Tickets automatisch stornieren (verfallen).
-- Läuft im Morgenlauf; nur für den Besitzer der Datenbank, nicht für die App.
-- p_nur_zaehlen: nichts ändern, nur sagen, wie viele es wären.
create or replace function tickets_verfallen(p_nur_zaehlen boolean default false) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_ids bigint[];
begin
  select coalesce(array_agg(id order by id), '{}') into v_ids
    from ticket
   where status = 'offen' and bestaetigt_am is null and angelegt < now() - interval '5 days';
  if p_nur_zaehlen or cardinality(v_ids) = 0 then return cardinality(v_ids); end if;
  update ticket_position set status = 'storniert' where ticket_id = any (v_ids) and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = 'nicht bestätigt', verfallen = true
   where id = any (v_ids);
  perform fotos_aufraeumen();
  return cardinality(v_ids);
end $$;

-- ---------------------------------------------------------------------
--  Foto hochladen — mit Kennung vom Gerät, kommt nur einmal an.
--  Sportler: nur an Tickets für ihre Räder und (ab 21.13.0) nur, solange
--  das Ticket noch nicht bestätigt ist. Höchstens 5 Fotos pro Ticket.
-- ---------------------------------------------------------------------
create or replace function foto_hochladen(p_ticket bigint, p_thumb text, p_bild text, p_mime text default 'image/jpeg',
                                          p_bearbeiter text default null, p_client_id uuid default null)
returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint;
  v_id  bigint;
  t     ticket;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  p_bearbeiter := ich_name();
  if p_client_id is not null then
    select id into v_id from foto where client_id = p_client_id;
    if found then return v_id; end if;
  end if;
  select * into t from ticket where id = p_ticket and standort_id = v_st and status <> 'storniert' for update;
  if not found then raise exception 'Ticket % nicht gefunden oder storniert', p_ticket; end if;
  if not rolle_in('admin', 'manager', 'trainer')
     and not (mein_sportler() is not null and (t.fahrer_id = mein_sportler() or t.kostentraeger_id = mein_sportler()
                                               or (t.rad_id is not null and mein_rad(t.rad_id)))) then
    raise exception 'Keine Berechtigung';
  end if;
  if not rolle_in('admin', 'manager', 'trainer') and (t.bestaetigt_am is not null or t.status <> 'offen') then
    raise exception 'Die Werkstatt hat das Ticket schon bestätigt – Fotos bitte direkt zeigen';
  end if;
  if (select count(*) from foto where ticket_id = p_ticket) >= 5 then
    raise exception 'Höchstens 5 Fotos pro Ticket – erst ein Foto löschen';
  end if;
  insert into foto (ticket_id, client_id, bearbeiter, mime, thumb, bild)
  values (p_ticket, p_client_id, p_bearbeiter, coalesce(p_mime, 'image/jpeg'), p_thumb, p_bild)
  on conflict (client_id) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from foto where client_id = p_client_id;
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
--  Morgen-Benachrichtigungen (ab 20.2.0): Funktionen für die App
-- ---------------------------------------------------------------------
-- Darf das Konto an diesem Standort Ticket- bzw. Bestell-Nachrichten bekommen?
create or replace function push_darf(p_konto bigint, p_standort bigint, p_was text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select case p_was
           when 'tickets'   then rollen_von(p_konto, p_standort) && array['manager', 'trainer']
           when 'bestellen' then rollen_von(p_konto, p_standort) && array['manager']
           when 'fertig'    then rollen_von(p_konto, p_standort) && array['sportler']   -- ab 21.13.0: eigenes Ticket erledigt/verfallen
           else false end;
$$;

-- Meine Einstellung am gewählten Standort und meine Geräte
create or replace function push_meine() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint := ich_id();
  v_st bigint := akt_standort();
begin
  if v_k is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  return jsonb_build_object(
    'darf_tickets',   coalesce(push_darf(v_k, v_st, 'tickets'), false),
    'darf_bestellen', coalesce(push_darf(v_k, v_st, 'bestellen'), false),
    'darf_fertig',    coalesce(push_darf(v_k, v_st, 'fertig'), false),
    'einstellung', (select jsonb_build_object('uhrzeit', to_char(e.uhrzeit, 'HH24:MI'), 'tage', to_jsonb(e.tage),
                                              'dringend', e.dringend, 'bald', e.bald, 'bestellen', e.bestellen,
                                              'alle_tickets', e.alle_tickets, 'gesendet_am', e.gesendet_am)
                      from push_einstellung e where e.konto_id = v_k and e.standort_id = v_st),
    'geraete', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'endpoint', g.endpoint,
                                                             'angelegt', g.angelegt, 'zugestellt', g.zugestellt, 'fehler', g.fehler)
                                          order by g.angelegt)
                           from push_geraet g where g.konto_id = v_k), '[]'::jsonb));
end $$;

-- Dieses Gerät für Push anmelden (oder Schlüssel erneuern). Gehörte die
-- Adresse vorher einem anderen Konto (gemeinsames Gerät), wechselt sie.
-- Gibt es am Standort noch keine Einstellung, wird die Vorgabe angelegt
-- (nur Werkstatt; Sportler bekommen ab 21.13.0 nur „Ticket fertig“).
create or replace function push_geraet_anmelden(p_endpoint text, p_p256dh text, p_auth text, p_name text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint := ich_id();
  v_st bigint := akt_standort();
  v_id bigint;
begin
  if v_k is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if not (push_darf(v_k, v_st, 'tickets') or push_darf(v_k, v_st, 'fertig')) then
    raise exception 'Benachrichtigungen gibt es für Werkstatt-Manager, Trainer/Mechaniker und Sportler.';
  end if;
  if coalesce(p_endpoint, '') !~ '^https://' then raise exception 'Ungültige Push-Adresse vom Browser'; end if;
  insert into push_geraet (konto_id, endpoint, p256dh, auth, name)
  values (v_k, p_endpoint, p_p256dh, p_auth, coalesce(nullif(left(trim(p_name), 60), ''), 'Gerät'))
  on conflict (endpoint) do update
    set konto_id = excluded.konto_id, p256dh = excluded.p256dh, auth = excluded.auth,
        name = excluded.name, fehler = 0
  returning id into v_id;
  -- höchstens 10 Geräte je Konto: die ältesten fallen heraus
  delete from push_geraet where konto_id = v_k and id in (
    select id from push_geraet where konto_id = v_k order by angelegt desc offset 10);
  if push_darf(v_k, v_st, 'tickets') then
    insert into push_einstellung (konto_id, standort_id, bestellen)
    values (v_k, v_st, push_darf(v_k, v_st, 'bestellen'))
    on conflict do nothing;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- Nachrichten an Sportler (ab 21.13.0): ihr Ticket ist erledigt oder
-- verfallen. Nur Tickets der letzten 3 Tage, deren Fahrer ein aktives Konto
-- mit Sportler-Rolle am Standort und mindestens ein Gerät hat.
create or replace function push_fahrer_faellig()
returns table (ticket_id bigint, art text, problem text, objekt text, konto_id bigint,
               standort_id bigint, standort_name text, mehrere boolean, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select t.id,
         case when t.status = 'erledigt' then 'erledigt' else 'verfallen' end,
         t.problem,
         coalesce(nullif(trim(r.bezeichnung), ''), t.rad_id,
                  (select min(s.typ || coalesce(' · ' || s.marke, '')) from ticket_stueck ts join stueck s on s.nummer = ts.nummer
                    where ts.ticket_id = t.id)),
         k.id, t.standort_id, st.name,
         (select count(distinct kr.standort_id) from konto_rolle kr where kr.konto_id = k.id and kr.rolle = 'sportler') > 1,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = k.id)
    from ticket t
    join konto k on k.sportler_id = t.fahrer_id and k.aktiv
    join standort st on st.id = t.standort_id and st.aktiv
    left join rad r on r.id = t.rad_id
   where t.fahrer_info_am is null
     and ((t.status = 'erledigt' and t.erledigt_am > now() - interval '3 days')
       or (t.verfallen and t.storniert_am > now() - interval '3 days'))
     and push_darf(k.id, t.standort_id, 'fertig')
     and exists (select 1 from push_geraet g where g.konto_id = k.id)
   order by t.id;
$$;

-- Nachricht zu diesem Ticket ist raus (oder soll nicht mehr kommen)
create or replace function push_fahrer_erledigt(p_ticket bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update ticket set fahrer_info_am = now() where id = p_ticket and fahrer_info_am is null;
$$;

-- Rechte: neue Funktionen standardmäßig für niemanden, dann gezielt freigeben
revoke execute on function ticket_bestaetigen(bigint), ticket_zurueckziehen(bigint), tickets_verfallen(boolean),
  push_fahrer_faellig(), push_fahrer_erledigt(bigint) from public, anonymous;
grant execute on function ticket_bestaetigen(bigint), ticket_zurueckziehen(bigint) to anonymous;

commit;
