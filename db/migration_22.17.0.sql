-- =====================================================================
-- Migration 22.17.0 — Verleihen Teil 2
-- Vorher gelaufen sein muss: migration_22.16.1.sql
--
-- Neue Spalten leihe.eigentum_angeboten_am/_von, ticket.abgegeben_an,
-- organisation.admin_info_am; Status 'uebertragen' für Leihen. Neue
-- Funktionen werkstatt_ort, stueck_verliehen, leihe_teile_abbauen,
-- ticket_an_eigentuemer, eigentum_anbieten, eigentum_annehmen,
-- push_leihe_faellig/_erledigt, push_org_neu_faellig/_erledigt.
-- leihe_anbieten bekommt p_stuecke (alte Fassung wird ersetzt);
-- rueckgabe_melden, rueckgabe_bestaetigen, rad_leihe, leihen erweitert.
-- Vorhandene Daten bleiben erhalten.
-- =====================================================================
begin;
-- Einzelstücke ohne Rad verleihen (leihe_teil.stueck_nummer), eigene Teile
-- des Entleihers am Leihrad (gehen bei der Rückgabe in seine Werkstatt
-- zurück), Ticket an den Eigentümer abgeben, Eigentum übertragen
-- (Eigentümer bietet an, Partner nimmt an), Erinnerung an den Rückgabe-
-- wunsch und Hinweis an den Gesamt-Admin bei neuer Werkstatt (Push).

alter table leihe add column eigentum_angeboten_am  timestamptz;   -- Eigentümer bietet an, das Geliehene ganz zu übernehmen
alter table leihe add column eigentum_angeboten_von bigint references konto (id) on delete set null;
alter table leihe drop constraint leihe_status_check;
alter table leihe add constraint leihe_status_check
  check (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet', 'zurueck', 'abgelehnt', 'zurueckgezogen', 'uebertragen'));
alter table ticket add column abgegeben_an bigint references ticket (id) on delete set null;   -- an den Eigentümer abgegeben
alter table organisation add column admin_info_am timestamptz;   -- Push an den Gesamt-Admin (neue Werkstatt) ist raus
update organisation set admin_info_am = now();   -- nur die bestehenden: kein Push für alte Werkstätten

-- Lagerort „Werkstatt“ des Standorts, sonst der erste aktive
create or replace function werkstatt_ort(p_st bigint) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select name from lagerort where standort_id = p_st and name = 'Werkstatt' and aktiv),
                  (select min(name) from lagerort where standort_id = p_st and aktiv), 'Werkstatt');
$$;

-- Ist ein Einzelstück gerade verliehen oder angeboten?
create or replace function stueck_verliehen(p_nummer text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from leihe_teil t join leihe l on l.id = t.leihe_id
                  where t.stueck_nummer = p_nummer and not t.eigenes_teil
                    and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet'));
$$;

-- Verleihen: jetzt auch Einzelstücke (nicht am Rad, nicht ausgemustert, keinem Sportler fest zugeordnet)
drop function leihe_anbieten(bigint, text[], date, text);
create or replace function leihe_anbieten(p_partner bigint, p_raeder text[], p_wunsch date default null, p_notiz text default null,
                                          p_stuecke text[] default null)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_org bigint := akt_org();
  v_r   text[] := coalesce(p_raeder, '{}');
  v_s   text[] := coalesce(p_stuecke, '{}');
  v_id  bigint;
  v_x   text;
begin
  if not ist_partner(p_partner) then raise exception 'Keine Partnerschaft mit dieser Organisation'; end if;
  if cardinality(v_r) + cardinality(v_s) = 0 then raise exception 'Bitte mindestens ein Rad oder Einzelstück wählen'; end if;
  select string_agg(x, ', ') into v_x from unnest(v_r) x
   where not exists (select 1 from rad r where r.id = x and r.standort_id = v_st and r.aktiv);
  if v_x is not null then raise exception 'Unbekanntes oder inaktives Rad: %', v_x; end if;
  select string_agg(t.rad_id, ', ') into v_x from leihe_teil t join leihe l on l.id = t.leihe_id
   where t.rad_id = any (v_r) and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet');
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  select string_agg(x, ', ') into v_x from unnest(v_s) x
   where not exists (select 1 from stueck s where s.nummer = x and s.standort_id = v_st and s.ort <> 'ausgemustert');
  if v_x is not null then raise exception 'Unbekanntes oder ausgemustertes Einzelstück: %', v_x; end if;
  select string_agg(nummer, ', ') into v_x from stueck where nummer = any (v_s) and rad_id is not null;
  if v_x is not null then raise exception 'Erst vom Rad nehmen (oder das Rad verleihen): %', v_x; end if;
  select string_agg(nummer, ', ') into v_x from stueck where nummer = any (v_s) and sportler_id is not null;
  if v_x is not null then raise exception 'Fest einem Sportler zugeordnet: %', v_x; end if;
  select string_agg(x, ', ') into v_x from unnest(v_s) x where stueck_verliehen(x);
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  if p_wunsch is not null and p_wunsch < (now() at time zone 'Europe/Berlin')::date then
    raise exception 'Das Rückgabedatum liegt in der Vergangenheit';
  end if;
  insert into leihe (eigentuemer_org, entleiher_org, fahrer_sportler_id, wunsch_rueckgabe, notiz, angelegt_von)
  values (v_org, p_partner,
          case when cardinality(v_r) = 1 then (select sportler_id from zuordnung where rad_id = v_r[1] and gueltig_bis is null) end,
          p_wunsch, nullif(trim(coalesce(p_notiz, '')), ''), ich_id())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select distinct v_id, x from unnest(v_r) x;
  insert into leihe_teil (leihe_id, stueck_nummer) select distinct v_id, x from unnest(v_s) x;
  return v_id;
end $$;

-- Eigene Teile des Entleihers von den Leihrädern nehmen (zurück in seine Werkstatt)
create or replace function leihe_teile_abbauen(p_leihe bigint) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_n integer;
begin
  update stueck s set rad_id = null, ort = werkstatt_ort(s.standort_id)
    from leihe l, leihe_teil t
   where l.id = p_leihe and t.leihe_id = l.id and not t.eigenes_teil and t.rad_id is not null and s.rad_id = t.rad_id
     and s.standort_id in (select id from standort where organisation_id = l.entleiher_org);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- Entleiher meldet die Rückgabe (Werkstatt-Manager); seine Teile kommen vom Rad
create or replace function rueckgabe_melden(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'rueckgabe_gemeldet', rueckgabe_gemeldet_am = now(), eigentum_angeboten_am = null, eigentum_angeboten_von = null
   where id = p_leihe and entleiher_org = akt_org() and status = 'verliehen';
  if not found then raise exception 'Keine laufende Leihe'; end if;
  perform leihe_teile_abbauen(p_leihe);
end $$;

-- Eigentümer bestätigt den Empfang bzw. holt direkt zurück (Werkstatt-Manager)
create or replace function rueckgabe_bestaetigen(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'zurueck', zurueck_am = now(), eigentum_angeboten_am = null, eigentum_angeboten_von = null
   where id = p_leihe and eigentuemer_org = akt_org() and status in ('verliehen', 'rueckgabe_gemeldet');
  if not found then raise exception 'Keine laufende Leihe'; end if;
  update fahrerwechsel set status = 'abgelehnt', entschieden_von = ich_id(), entschieden_am = now()
   where leihe_id = p_leihe and status = 'offen';
  perform leihe_teile_abbauen(p_leihe);
end $$;

-- Laufende Leihe eines Rads: zusätzlich, ob das Eigentum angeboten ist
create or replace function rad_leihe(p_rad text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', l.id, 'status', l.status,
           'richtung', case when l.eigentuemer_org = akt_org() then 'verliehen' else 'geliehen' end,
           'partner', case when l.eigentuemer_org = akt_org() then e.kuerzel else o.kuerzel end,
           'partner_name', case when l.eigentuemer_org = akt_org() then e.name else o.name end,
           'fahrer', s.name, 'wunsch_rueckgabe', l.wunsch_rueckgabe, 'seit', l.verliehen_am,
           'eigentum_angeboten', l.eigentum_angeboten_am is not null)
    from leihe_teil t
    join leihe l on l.id = t.leihe_id
    join organisation o on o.id = l.eigentuemer_org
    join organisation e on e.id = l.entleiher_org
    left join zuordnung z on z.rad_id = t.rad_id and z.gueltig_bis is null
    left join sportler s on s.id = z.sportler_id
   where t.rad_id = p_rad and not t.eigenes_teil and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')
     and akt_org() in (l.eigentuemer_org, l.entleiher_org)
   order by l.id desc limit 1;
$$;

-- Alle Leihen aus eigener Sicht: dazu Einzelstücke, Eigentums-Angebot und
-- Tickets der jeweils anderen Seite an den Rädern
create or replace function leihen() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_org bigint := akt_org();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', l.id, 'status', l.status, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end,
             'partner_id', p.id, 'partner', p.name, 'kuerzel', p.kuerzel,
             'standort', (select name from standort where id = l.entleiher_standort_id),
             'wunsch_rueckgabe', l.wunsch_rueckgabe, 'notiz', l.notiz, 'angelegt', l.angelegt, 'verliehen_am', l.verliehen_am,
             'rueckgabe_gemeldet_am', l.rueckgabe_gemeldet_am, 'zurueck_am', l.zurueck_am,
             'eigentum_angeboten', l.eigentum_angeboten_am is not null,
             'raeder', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'bezeichnung', r.bezeichnung, 'typ', r.typ, 'fahrer', s.name)
                                                  order by r.id), '[]'::jsonb)
                          from leihe_teil t join rad r on r.id = t.rad_id
                          left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
                          left join sportler s on s.id = z.sportler_id
                         where t.leihe_id = l.id and not t.eigenes_teil),
             'teile', (select coalesce(jsonb_agg(jsonb_build_object('nummer', st.nummer, 'typ', st.typ, 'marke', st.marke, 'detail', st.detail)
                                                 order by st.nummer), '[]'::jsonb)
                         from leihe_teil t join stueck st on st.nummer = t.stueck_nummer
                        where t.leihe_id = l.id and not t.eigenes_teil),
             -- Tickets der anderen Seite an den Rädern (Eigentümer: beim Entleiher; Entleiher: beim Eigentümer)
             'tickets', case when l.status in ('verliehen', 'rueckgabe_gemeldet') then (
                          select coalesce(jsonb_agg(jsonb_build_object('id', tk.id, 'rad_id', tk.rad_id, 'problem', tk.problem,
                                                                       'status', tk.status, 'angelegt', tk.angelegt) order by tk.id), '[]'::jsonb)
                            from ticket tk join leihe_teil t on t.rad_id = tk.rad_id and t.leihe_id = l.id and not t.eigenes_teil
                            join rad r on r.id = t.rad_id
                           where tk.status in ('offen', 'angenommen')
                             and tk.standort_id = case when l.eigentuemer_org = v_org then l.entleiher_standort_id else r.standort_id end)
                        else '[]'::jsonb end,
             'fahrerwechsel', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'rad_id', f.rad_id, 'notiz', f.notiz,
                                                                            'angefragt_am', f.angefragt_am) order by f.id), '[]'::jsonb)
                                 from fahrerwechsel f where f.leihe_id = l.id and f.status = 'offen'))
           order by (l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')) desc, l.id desc)
      from (select * from leihe
             where v_org in (eigentuemer_org, entleiher_org)
               and (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet') or coalesce(zurueck_am, angelegt) > now() - interval '90 days')
               and not (entleiher_org = v_org and status in ('zurueckgezogen'))
             order by id desc limit 100) l
      join organisation p on p.id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end), '[]'::jsonb);
end $$;

-- Entleiher gibt ein Ticket an einem geliehenen Rad an den Eigentümer ab:
-- dort entsteht ein neues Ticket (bestätigt, beim Zuständigen angefragt,
-- falls es einen gibt), das eigene wird storniert und verweist darauf.
create or replace function ticket_an_eigentuemer(p_ticket bigint) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_arbeiten();
  t        ticket;
  r        rad;
  v_fahrer bigint;
  v_kt     bigint;
  v_zust   bigint;
  v_id     bigint;
  v_wer    text := ich_name();
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.rad_id is null or not rad_hier_geliehen(t.rad_id) then
    raise exception 'Abgeben geht nur bei Tickets an geliehenen Rädern';
  end if;
  select * into r from rad where id = t.rad_id;
  select sportler_id into v_fahrer from zuordnung where rad_id = r.id and gueltig_bis is null;
  v_kt := case when r.eigentuemer_fahrer then v_fahrer else r.eigentuemer_id end;
  -- Zuständig beim Eigentümer: am Rad, sonst beim Fahrer – nur wenn dort Manager/Trainer
  select k.id into v_zust from konto k
   where k.id = coalesce(r.zustaendig_konto_id, (select zustaendig_konto_id from sportler where id = v_fahrer)) and k.aktiv
     and exists (select 1 from konto_rolle kr where kr.konto_id = k.id and kr.standort_id = r.standort_id and kr.rolle in ('manager', 'trainer'));

  insert into ticket (rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, naechstmoeglich, anlass, kostentraeger_id,
                      arbeitsort, standort_id, angelegt_von, bestaetigt_am, bestaetigt_von, angefragt_konto_id, angefragt_am)
  values (t.rad_id, v_fahrer,
          t.problem || E'\n\nAbgegeben von ' || (select name from organisation where id = akt_org()) || ' (T-' || lpad(t.id::text, 4, '0') || ', ' || v_wer || ')',
          t.fahrbereit, t.aufwand, t.soll_fertig, t.naechstmoeglich, t.anlass, v_kt,
          werkstatt_ort(r.standort_id), r.standort_id, v_wer, now(), v_wer,
          v_zust, case when v_zust is not null then now() end)
  returning id into v_id;

  update ticket_position set status = 'storniert' where ticket_id = p_ticket and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = v_wer, abgegeben_an = v_id,
                    angefragt_konto_id = null
   where id = p_ticket;
  perform fotos_aufraeumen();
  return v_id;
end $$;

-- Eigentum übertragen: Eigentümer bietet an (oder zieht zurück), der Partner nimmt an.
-- Räder (mit den Teilen daran) und Einzelstücke gehen an den Standort des Entleihers
-- und bekommen dessen Kürzel; die QR-Etiketten (interne ID) gelten weiter.
create or replace function eigentum_anbieten(p_leihe bigint, p_ja boolean default true) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  v_x  text;
begin
  if p_ja then
    select string_agg('T-' || lpad(tk.id::text, 4, '0'), ', ' order by tk.id) into v_x
      from leihe_teil t join rad r on r.id = t.rad_id join ticket tk on tk.rad_id = r.id and tk.standort_id = r.standort_id
     where t.leihe_id = p_leihe and not t.eigenes_teil and tk.status in ('offen', 'angenommen');
    if v_x is not null then raise exception 'Erst die offenen Tickets bei euch abschließen: %', v_x; end if;
  end if;
  update leihe set eigentum_angeboten_am = case when p_ja then now() end, eigentum_angeboten_von = case when p_ja then ich_id() end
   where id = p_leihe and eigentuemer_org = akt_org() and status = 'verliehen';
  if not found then raise exception 'Keine laufende Leihe'; end if;
end $$;

create or replace function eigentum_annehmen(p_leihe bigint, p_annehmen boolean) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  l      leihe;
  v_ziel bigint;
  v_k    text;
  v_x    text;
  v_alt  text;
  v_neu  text;
  v_i    integer;
  v_n    integer := 0;
begin
  select * into l from leihe where id = p_leihe and entleiher_org = akt_org() and status = 'verliehen'
                                and eigentum_angeboten_am is not null for update;
  if not found then raise exception 'Kein offenes Angebot'; end if;
  if not p_annehmen then
    update leihe set eigentum_angeboten_am = null, eigentum_angeboten_von = null where id = p_leihe;
    return 0;
  end if;
  v_ziel := l.entleiher_standort_id;
  v_k := (select kuerzel from standort where id = v_ziel);
  select string_agg('T-' || lpad(tk.id::text, 4, '0'), ', ' order by tk.id) into v_x
    from leihe_teil t join rad r on r.id = t.rad_id join ticket tk on tk.rad_id = r.id and tk.standort_id = r.standort_id
   where t.leihe_id = p_leihe and not t.eigenes_teil and tk.status in ('offen', 'angenommen');
  if v_x is not null then raise exception 'Beim Eigentümer sind noch Tickets offen: %', v_x; end if;

  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  perform set_config('werkstatt.nummer_aendern', 'ja', true);
  -- Fahrer gehört zum Eigentümer: Zuordnung endet
  update zuordnung set gueltig_bis = greatest(gueltig_ab, current_date)
   where gueltig_bis is null and rad_id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  -- Teile des Eigentümers an den Rädern und die verliehenen Einzelstücke wechseln den Standort
  update stueck set standort_id = v_ziel
   where standort_id <> v_ziel and rad_id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  update stueck set standort_id = v_ziel, ort = werkstatt_ort(v_ziel)
   where nummer in (select stueck_nummer from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  update rad set standort_id = v_ziel, organisation_id = l.entleiher_org, eigentuemer_id = null, eigentuemer_fahrer = false,
                 zustaendig_konto_id = null, ort = null
   where id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  get diagnostics v_n = row_count;
  v_n := v_n + (select count(*) from leihe_teil where leihe_id = p_leihe and not eigenes_teil and stueck_nummer is not null);

  -- Nummern auf das eigene Kürzel umstellen (SN-BR-01 → PH-BR-01), alte bleiben scanbar
  for v_alt in select x from (
      select rad_id as x from leihe_teil where leihe_id = p_leihe and not eigenes_teil and rad_id is not null
      union select nummer from stueck where standort_id = v_ziel
                                        and (nummer in (select stueck_nummer from leihe_teil where leihe_id = p_leihe and not eigenes_teil)
                                             or rad_id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil))) y
     where split_part(x, '-', 1) <> v_k loop
    v_neu := v_k || substr(v_alt, length(split_part(v_alt, '-', 1)) + 1);
    v_i := 1;
    while exists (select 1 from artikel where code = v_neu) or exists (select 1 from stueck where nummer = v_neu)
          or exists (select 1 from rad where id = v_neu) loop
      v_i := v_i + 1;
      v_neu := v_k || substr(v_alt, length(split_part(v_alt, '-', 1)) + 1) || '-' || v_i;
    end loop;
    update rad set id = v_neu where id = v_alt;
    update stueck set nummer = v_neu where nummer = v_alt;
  end loop;

  update leihe set status = 'uebertragen', zurueck_am = now() where id = p_leihe;
  update fahrerwechsel set status = 'abgelehnt', entschieden_von = ich_id(), entschieden_am = now()
   where leihe_id = p_leihe and status = 'offen';
  return v_n;
end $$;

-- Morgenlauf: Erinnerung an den Entleiher (Werkstatt-Manager), zwei Tage vor dem Rückgabewunsch, einmal je Leihe
create or replace function push_leihe_faellig()
returns table (leihe_id bigint, partner text, was text, wunsch date, konto_id bigint,
               standort_id bigint, standort_name text, mehrere boolean, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select l.id, o.name,
         (select string_agg(x, ', ' order by x) from (
            select coalesce(nullif(trim(r.bezeichnung), ''), r.id) as x from leihe_teil t join rad r on r.id = t.rad_id
             where t.leihe_id = l.id and not t.eigenes_teil
            union all
            select s.typ || coalesce(' · ' || s.marke, '') from leihe_teil t join stueck s on s.nummer = t.stueck_nummer
             where t.leihe_id = l.id and not t.eigenes_teil) y),
         l.wunsch_rueckgabe, k.id, st.id, st.name,
         (select count(distinct kr2.standort_id) from konto_rolle kr2 where kr2.konto_id = k.id and kr2.rolle in ('manager', 'trainer')) > 1,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = k.id)
    from leihe l
    join organisation o on o.id = l.eigentuemer_org
    join standort st on st.id = l.entleiher_standort_id and st.aktiv
    join konto_rolle kr on kr.standort_id = st.id and kr.rolle = 'manager'
    join konto k on k.id = kr.konto_id and k.aktiv
   where l.status = 'verliehen' and l.erinnert_am is null and l.wunsch_rueckgabe is not null
     and l.wunsch_rueckgabe between (now() at time zone 'Europe/Berlin')::date - 7 and (now() at time zone 'Europe/Berlin')::date + 2
     and exists (select 1 from push_geraet g where g.konto_id = k.id)
   order by l.id, k.id;
$$;
create or replace function push_leihe_erledigt(p_leihe bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update leihe set erinnert_am = now() where id = p_leihe and erinnert_am is null;
$$;

-- Morgenlauf: neue Werkstatt (Selbstregistrierung) an alle Gesamt-Admins, einmal je Organisation
create or replace function push_org_neu_faellig()
returns table (organisation_id bigint, name text, kuerzel text, kontakt_name text, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select o.id, o.name, o.kuerzel, o.kontakt_name,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g join konto k on k.id = g.konto_id and k.aktiv and k.gesamt_admin)
    from organisation o
   where o.admin_info_am is null and not o.demo and o.angelegt > now() - interval '3 days'
     and exists (select 1 from push_geraet g join konto k on k.id = g.konto_id and k.aktiv and k.gesamt_admin)
   order by o.id;
$$;
create or replace function push_org_neu_erledigt(p_org bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update organisation set admin_info_am = now() where id = p_org and admin_info_am is null;
$$;

-- Rechte (Regel ab 22.13.0): nichts für public/authenticated; App nur als anonymous.
-- Die Push-Funktionen und die Hilfsfunktionen bekommen kein Recht (nur Morgenlauf bzw. intern).
revoke execute on function werkstatt_ort(bigint), stueck_verliehen(text),
  leihe_anbieten(bigint, text[], date, text, text[]), leihe_teile_abbauen(bigint),
  rueckgabe_melden(bigint), rueckgabe_bestaetigen(bigint), rad_leihe(text), leihen(),
  ticket_an_eigentuemer(bigint), eigentum_anbieten(bigint, boolean), eigentum_annehmen(bigint, boolean),
  push_leihe_faellig(), push_leihe_erledigt(bigint), push_org_neu_faellig(), push_org_neu_erledigt(bigint)
  from public, anonymous, authenticated;
grant execute on function leihe_anbieten(bigint, text[], date, text, text[]), rueckgabe_melden(bigint),
  rueckgabe_bestaetigen(bigint), rad_leihe(text), leihen(), ticket_an_eigentuemer(bigint),
  eigentum_anbieten(bigint, boolean), eigentum_annehmen(bigint, boolean) to anonymous;

commit;
