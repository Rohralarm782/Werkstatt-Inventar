-- =====================================================================
--  Werkstatt — Migration auf 22.3.0
--  Partner und Verleihen.
--
--  Vorher muss gelaufen sein: db/migration_22.2.0.sql
--  Keine neuen Tabellen oder Spalten (die kamen mit 22.0.0). Neu bzw.
--  geändert: Datenbankfunktionen, die Rad-Liste v_rad (Spalte leihe
--  angehängt), die Leserechte an Rädern (geliehene Räder sieht der
--  Entleiher) und ticket_anlegen (Tickets an geliehenen Rädern).
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → "Refresh schema cache".
--
--  Was passiert:
--  - Partner: Ein Werkstatt-Manager öffnet den Gruppen-Link einer anderen
--    Organisation und verbindet beide („Als Partner verbinden“).
--  - Verleihen: Räder (auch mehrere) an einen Partner anbieten; der Partner
--    nimmt an und wählt seinen Standort. Rückgabe melden (Entleiher),
--    bestätigen oder zurückholen (Eigentümer). Fahrerwechsel anfragen.
--  - Kostenträger, der selbst Organisation ist: Räder gehen an den Partner
--    über und stehen als Leihe weiter hier.
--  Vorhandene Daten bleiben erhalten.
-- =====================================================================

begin;

-- Partnerschaft je Organisation: Ein Werkstatt-Manager öffnet den
-- Gruppen-Link einer anderen Organisation und verbindet beide. Danach darf
-- die Werkstatt (Manager, Trainer/Mechaniker) Räder an den Partner
-- verleihen (auch mehrere auf einmal). Der Partner nimmt das Angebot an
-- und wählt seinen Standort. Das Rad bleibt Eigentum des Verleihers und
-- erscheint beim Entleiher in der Räder-Liste (nur lesen, Tickets möglich).
-- Rückgabe: Entleiher meldet, Eigentümer bestätigt (oder holt direkt zurück).

-- Ist das Rad gerade an den angemeldeten Standort verliehen?
create or replace function rad_hier_geliehen(p_rad text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from leihe_teil t join leihe l on l.id = t.leihe_id
                  where t.rad_id = p_rad and not t.eigenes_teil and l.status in ('verliehen', 'rueckgabe_gemeldet')
                    and l.entleiher_standort_id = akt_standort());
$$;

-- Laufende Leihe eines Rads aus Sicht der angemeldeten Organisation (oder null)
create or replace function rad_leihe(p_rad text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', l.id, 'status', l.status,
           'richtung', case when l.eigentuemer_org = akt_org() then 'verliehen' else 'geliehen' end,
           'partner', case when l.eigentuemer_org = akt_org() then e.kuerzel else o.kuerzel end,
           'partner_name', case when l.eigentuemer_org = akt_org() then e.name else o.name end,
           'fahrer', s.name, 'wunsch_rueckgabe', l.wunsch_rueckgabe, 'seit', l.verliehen_am)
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

-- Rad-Liste der App: zusätzlich die laufende Leihe (angehängt)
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
       r.organisation_id,
       rad_leihe(r.id) as leihe
from rad r
left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
left join sportler s  on s.id = z.sportler_id;

-- Geliehene Räder sieht die Werkstatt des Entleihers (nur lesen)
drop policy lesen on rad;
create policy lesen on rad for select to anonymous
  using ((standort_id = (select akt_standort())
          and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or mein_rad(id)))
         or ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) and rad_hier_geliehen(id)));

create or replace function ist_partner(p_org bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from partnerschaft
                  where org_a = least(akt_org(), p_org) and org_b = greatest(akt_org(), p_org) and beendet_am is null);
$$;

-- Werkstatt-Manager verbindet die eigene Organisation über den Gruppen-Link einer anderen
create or replace function partner_verbinden(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  v_org  bigint := akt_org();
  l      einladungslink;
begin
  if zu_viele_versuche() then raise exception 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.'; end if;
  l := link_finden(p_token);
  if l.id is null or l.art <> 'gruppe' then
    perform fehlversuch_merken('code');
    raise exception 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.';
  end if;
  if l.organisation_id = v_org then raise exception 'Das ist der Link deiner eigenen Organisation'; end if;
  if (select status from organisation where id = l.organisation_id) = 'gesperrt' then raise exception 'Diese Organisation ist gesperrt'; end if;
  if not ist_partner(l.organisation_id) then
    insert into partnerschaft (org_a, org_b, angelegt_von)
    values (least(v_org, l.organisation_id), greatest(v_org, l.organisation_id), ich_id());
  end if;
  update einladungslink set zuletzt_benutzt = now(), gueltig_bis = now() + interval '30 days' where id = l.id;
  return jsonb_build_object('ok', true, 'organisation', (select name from organisation where id = l.organisation_id));
end $$;

-- Partner mit Zahl der verliehenen und geliehenen Räder
create or replace function partner_liste() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_org bigint := akt_org();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'kuerzel', o.kuerzel, 'seit', p.seit,
             'verliehen', (select count(*) from leihe_teil t join leihe l on l.id = t.leihe_id
                            where l.eigentuemer_org = v_org and l.entleiher_org = o.id and not t.eigenes_teil
                              and l.status in ('verliehen', 'rueckgabe_gemeldet')),
             'geliehen', (select count(*) from leihe_teil t join leihe l on l.id = t.leihe_id
                           where l.eigentuemer_org = o.id and l.entleiher_org = v_org and not t.eigenes_teil
                             and l.status in ('verliehen', 'rueckgabe_gemeldet')),
             'standorte', (select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name) order by st.name)
                             from standort st where st.organisation_id = v_org and st.aktiv))
           order by o.name)
      from partnerschaft p
      join organisation o on o.id = case when p.org_a = v_org then p.org_b else p.org_a end
     where v_org in (p.org_a, p.org_b) and p.beendet_am is null), '[]'::jsonb);
end $$;

create or replace function partner_beenden(p_org bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := akt_org();
begin
  if exists (select 1 from leihe where status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')
               and ((eigentuemer_org = v_org and entleiher_org = p_org) or (eigentuemer_org = p_org and entleiher_org = v_org))) then
    raise exception 'Es laufen noch Leihen mit diesem Partner – erst alle Räder zurückgeben';
  end if;
  update partnerschaft set beendet_am = now(), beendet_von = ich_id()
   where org_a = least(v_org, p_org) and org_b = greatest(v_org, p_org) and beendet_am is null;
  if not found then raise exception 'Keine Partnerschaft mit dieser Organisation'; end if;
end $$;

-- Räder an einen Partner verleihen (Werkstatt-Manager, Trainer/Mechaniker). Kein Weiterverleihen:
-- nur Räder des eigenen Standorts. Der Fahrer geht mit (Zuordnung bleibt beim Eigentümer).
create or replace function leihe_anbieten(p_partner bigint, p_raeder text[], p_wunsch date default null, p_notiz text default null)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_org bigint := akt_org();
  v_id  bigint;
  v_x   text;
begin
  if not ist_partner(p_partner) then raise exception 'Keine Partnerschaft mit dieser Organisation'; end if;
  if coalesce(cardinality(p_raeder), 0) = 0 then raise exception 'Bitte mindestens ein Rad wählen'; end if;
  select string_agg(x, ', ') into v_x from unnest(p_raeder) x
   where not exists (select 1 from rad r where r.id = x and r.standort_id = v_st and r.aktiv);
  if v_x is not null then raise exception 'Unbekanntes oder inaktives Rad: %', v_x; end if;
  select string_agg(t.rad_id, ', ') into v_x from leihe_teil t join leihe l on l.id = t.leihe_id
   where t.rad_id = any (p_raeder) and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet');
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  if p_wunsch is not null and p_wunsch < (now() at time zone 'Europe/Berlin')::date then
    raise exception 'Das Rückgabedatum liegt in der Vergangenheit';
  end if;
  insert into leihe (eigentuemer_org, entleiher_org, fahrer_sportler_id, wunsch_rueckgabe, notiz, angelegt_von)
  values (v_org, p_partner,
          case when cardinality(p_raeder) = 1 then (select sportler_id from zuordnung where rad_id = p_raeder[1] and gueltig_bis is null) end,
          p_wunsch, nullif(trim(coalesce(p_notiz, '')), ''), ich_id())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select v_id, x from unnest(p_raeder) x;
  return v_id;
end $$;

-- Entleiher: Angebot annehmen (mit Standort) oder ablehnen (Werkstatt-Manager)
create or replace function leihe_entscheiden(p_leihe bigint, p_annehmen boolean, p_standort bigint default null) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := akt_org();
  v_ziel bigint := coalesce(p_standort, v_st);
begin
  if not exists (select 1 from leihe where id = p_leihe and entleiher_org = v_org and status = 'angeboten') then
    raise exception 'Kein offenes Leihangebot';
  end if;
  if p_annehmen then
    if not exists (select 1 from standort where id = v_ziel and organisation_id = v_org and aktiv) then raise exception 'Unbekannter Standort'; end if;
    update leihe set status = 'verliehen', verliehen_am = now(), entleiher_standort_id = v_ziel where id = p_leihe;
  else
    update leihe set status = 'abgelehnt' where id = p_leihe;
  end if;
end $$;

-- Eigentümer: Angebot zurückziehen, solange es nicht angenommen ist
create or replace function leihe_zurueckziehen(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
begin
  update leihe set status = 'zurueckgezogen' where id = p_leihe and eigentuemer_org = akt_org() and status = 'angeboten';
  if not found then raise exception 'Kein offenes Leihangebot'; end if;
end $$;

-- Entleiher meldet die Rückgabe (Werkstatt-Manager)
create or replace function rueckgabe_melden(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'rueckgabe_gemeldet', rueckgabe_gemeldet_am = now()
   where id = p_leihe and entleiher_org = akt_org() and status = 'verliehen';
  if not found then raise exception 'Keine laufende Leihe'; end if;
end $$;

-- Eigentümer bestätigt den Empfang bzw. holt das Rad direkt zurück (Werkstatt-Manager)
create or replace function rueckgabe_bestaetigen(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'zurueck', zurueck_am = now()
   where id = p_leihe and eigentuemer_org = akt_org() and status in ('verliehen', 'rueckgabe_gemeldet');
  if not found then raise exception 'Keine laufende Leihe'; end if;
  update fahrerwechsel set status = 'abgelehnt', entschieden_von = ich_id(), entschieden_am = now()
   where leihe_id = p_leihe and status = 'offen';
end $$;

-- Entleiher fragt einen Fahrerwechsel an; der Eigentümer entscheidet (Werkstatt-Manager)
create or replace function fahrerwechsel_anfragen(p_leihe bigint, p_rad text, p_notiz text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
begin
  if nullif(trim(coalesce(p_notiz, '')), '') is null then raise exception 'Bitte schreiben, wer das Rad fahren soll'; end if;
  if not exists (select 1 from leihe l join leihe_teil t on t.leihe_id = l.id
                  where l.id = p_leihe and l.entleiher_org = akt_org() and l.status = 'verliehen' and t.rad_id = p_rad) then
    raise exception 'Keine laufende Leihe für dieses Rad';
  end if;
  if exists (select 1 from fahrerwechsel where leihe_id = p_leihe and rad_id = p_rad and status = 'offen') then
    raise exception 'Für dieses Rad ist schon eine Anfrage offen';
  end if;
  insert into fahrerwechsel (leihe_id, rad_id, notiz, angefragt_von) values (p_leihe, p_rad, left(trim(p_notiz), 500), ich_id());
end $$;

create or replace function fahrerwechsel_entscheiden(p_id bigint, p_ja boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update fahrerwechsel f set status = case when p_ja then 'genehmigt' else 'abgelehnt' end, entschieden_von = ich_id(), entschieden_am = now()
    from leihe l
   where f.id = p_id and l.id = f.leihe_id and l.eigentuemer_org = akt_org() and f.status = 'offen';
  if not found then raise exception 'Keine offene Anfrage'; end if;
end $$;

-- Alle Leihen der Organisation (laufend + die letzten abgeschlossenen), aus eigener Sicht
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
             'raeder', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'bezeichnung', r.bezeichnung, 'typ', r.typ, 'fahrer', s.name)
                                                  order by r.id), '[]'::jsonb)
                          from leihe_teil t join rad r on r.id = t.rad_id
                          left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
                          left join sportler s on s.id = z.sportler_id
                         where t.leihe_id = l.id and not t.eigenes_teil),
             -- Eigentümer sieht die Tickets des Entleihers an seinen Rädern im Hintergrund
             'tickets', case when l.eigentuemer_org = v_org and l.status in ('verliehen', 'rueckgabe_gemeldet') then (
                          select coalesce(jsonb_agg(jsonb_build_object('id', tk.id, 'rad_id', tk.rad_id, 'problem', tk.problem,
                                                                       'status', tk.status, 'angelegt', tk.angelegt) order by tk.id), '[]'::jsonb)
                            from ticket tk join leihe_teil t on t.rad_id = tk.rad_id and t.leihe_id = l.id
                           where tk.standort_id = l.entleiher_standort_id and tk.status in ('offen', 'angenommen')) else '[]'::jsonb end,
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

-- Kostenträger, der selbst Organisation in der App ist: seine Räder gehen an den
-- Partner über und stehen als Leihe weiter hier (Werkstatt-Manager).
create or replace function kt_partner_verbinden(p_kt bigint, p_partner bigint) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st    bigint := recht_manager();
  v_org   bigint := akt_org();
  v_ziel  bigint := (select min(id) from standort where organisation_id = p_partner and aktiv);
  v_raed  text[];
  v_id    bigint;
begin
  if not ist_partner(p_partner) then raise exception 'Erst mit der Organisation als Partner verbinden'; end if;
  if v_ziel is null then raise exception 'Die Partner-Organisation hat keinen Standort'; end if;
  if not exists (select 1 from sportler where id = p_kt and standort_id = v_st and art = 'kostentraeger') then
    raise exception 'Unbekannter Kostenträger';
  end if;
  select array_agg(r.id order by r.id) into v_raed from rad r
   where r.eigentuemer_id = p_kt and r.standort_id = v_st and r.aktiv
     and not exists (select 1 from leihe_teil t join leihe l on l.id = t.leihe_id
                      where t.rad_id = r.id and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet'));
  if v_raed is null then raise exception 'Dieser Kostenträger hat keine Räder hier'; end if;
  update rad set standort_id = v_ziel, organisation_id = p_partner, eigentuemer_id = null where id = any (v_raed);
  insert into leihe (eigentuemer_org, entleiher_org, entleiher_standort_id, status, notiz, angelegt_von, verliehen_am)
  values (p_partner, v_org, v_st, 'verliehen', 'Übernommen vom Kostenträger ' || (select name from sportler where id = p_kt), ich_id(), now())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select v_id, x from unnest(v_raed) x;
  return cardinality(v_raed);
end $$;

-- Tickets an geliehenen Rädern (Werkstatt des Entleihers)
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
      from rad where id = v_rad and (standort_id = v_st or (v_rolle = 'werkstatt' and rad_hier_geliehen(id)));
    if not found then raise exception 'Unbekanntes Rad: %', v_rad; end if;
    -- Geliehenes Rad (ab 22.3.0): Fahrer und Kostenträger gehören zum Eigentümer, das Ticket bleibt hier
    if rad_hier_geliehen(v_rad) then v_fahrer := null; v_kt := null; end if;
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

-- Übergabe festhalten, jetzt auch zu einer Leihe (Ausgabe an den Partner bzw. Rücknahme)
drop function uebergabe_anlegen(text, text, text, text, text, text[]);
create or replace function uebergabe_anlegen(p_art text, p_rad text, p_stueck text, p_zustand text, p_notiz text,
                                             p_teile text[] default '{}', p_leihe bigint default null) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  v_org  bigint := (select organisation_id from standort where id = v_st);
  v_sp   bigint;
  v_txt  text := nullif(trim(coalesce(p_notiz, '')), '');
  v_id   bigint;
begin
  if p_art not in ('ausgabe', 'rueckgabe') then raise exception 'Unbekannte Art'; end if;
  if coalesce(p_zustand, '') not in ('ok', 'maengel', 'schaden') then raise exception 'Bitte den Zustand wählen'; end if;
  if (p_rad is null) = (p_stueck is null) then raise exception 'Bitte genau ein Rad oder Teil angeben'; end if;
  if p_leihe is not null and not exists (select 1 from leihe l join leihe_teil t on t.leihe_id = l.id
                                          where l.id = p_leihe and l.eigentuemer_org = v_org and t.rad_id = p_rad) then
    raise exception 'Das Rad gehört nicht zu dieser Leihe';
  end if;
  if p_rad is not null then
    if not exists (select 1 from rad where id = p_rad and standort_id = v_st) then raise exception 'Unbekanntes Rad'; end if;
    select sportler_id into v_sp from zuordnung where rad_id = p_rad and gueltig_bis is null;
  else
    if not exists (select 1 from stueck where nummer = p_stueck and standort_id = v_st) then raise exception 'Unbekanntes Teil'; end if;
    select coalesce(s.sportler_id, z.sportler_id) into v_sp
      from stueck s left join zuordnung z on z.rad_id = s.rad_id and z.gueltig_bis is null where s.nummer = p_stueck;
  end if;
  if array_length(p_teile, 1) > 0 then
    v_txt := concat_ws(E'\n', v_txt, case p_art when 'ausgabe' then 'Mitgegeben: ' else 'Zurückbekommen: ' end || (
      select string_agg(s.nummer || ' ' || s.typ || coalesce(' · ' || s.marke, ''), ', ' order by s.nummer)
        from stueck s where s.nummer = any (p_teile) and s.standort_id = v_st));
  end if;
  if length(v_txt) > 2000 then raise exception 'Notiz zu lang (höchstens 2000 Zeichen)'; end if;
  insert into uebergabe (organisation_id, standort_id, art, rad_id, stueck_nummer, leihe_id, sportler_id, zustand, notiz, konto_id)
  values (v_org, v_st, p_art, p_rad, p_stueck, p_leihe, v_sp, p_zustand, v_txt, ich_id())
  returning id into v_id;
  return v_id;
end $$;

-- Protokolle: der Entleiher sieht die Protokolle seiner Leihen mit
create or replace function uebergaben(p_rad text, p_stueck text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_ok  boolean := speicher_bereit();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', u.id, 'art', u.art, 'zeit', u.zeit, 'zustand', u.zustand, 'notiz', u.notiz, 'leihe_id', u.leihe_id,
             'sportler', s.name, 'von', k.name, 'eigenes', u.konto_id = ich_id() and u.zeit > now() - interval '1 day',
             'fotos', case when v_ok then coalesce((
               select jsonb_agg(jsonb_build_object('id', m.id, 'angelegt', m.angelegt,
                                                   'bild', s3_url('GET', m.schluessel || '.jpg', 3600),
                                                   'vorschau', s3_url('GET', m.schluessel || '_v.jpg', 3600)) order by m.id)
                 from medium m where m.uebergabe_id = u.id and m.geloescht_am is null and m.bytes is not null), '[]'::jsonb)
               else '[]'::jsonb end)
           order by u.zeit desc)
      from (select * from uebergabe x
             where (x.standort_id = v_st
                    or (x.leihe_id is not null and exists (select 1 from leihe l where l.id = x.leihe_id and l.entleiher_org = akt_org())))
               and ((p_rad is not null and x.rad_id = p_rad) or (p_stueck is not null and x.stueck_nummer = p_stueck))
             order by x.zeit desc limit 20) u
      left join sportler s on s.id = u.sportler_id
      left join konto k on k.id = u.konto_id), '[]'::jsonb);
end $$;

-- Fotos: Entleiher sieht die Fotos geliehener Räder (nur lesen)
create or replace function medium_ziel(p_ziel text, p_id text, p_schreiben boolean) returns bigint
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := akt_standort();
  v_org  bigint;
  v_ich  bigint := mein_sportler();
  v_team boolean := rolle_in('admin', 'manager', 'trainer');
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if p_schreiben and not v_team then raise exception 'Keine Berechtigung'; end if;
  if p_ziel = 'rad' then
    select st.organisation_id into v_org from rad r join standort st on st.id = r.standort_id
     where r.id = p_id
       and ((r.standort_id = v_st
             and (v_team or rolle_in('geschaeftsstelle')
                  or (v_ich is not null and (r.eigentuemer_id = v_ich or exists (
                        select 1 from zuordnung z where z.rad_id = r.id and z.gueltig_bis is null and z.sportler_id = v_ich)))))
            or (not p_schreiben and (v_team or rolle_in('geschaeftsstelle')) and rad_hier_geliehen(r.id)));
  elsif p_ziel = 'stueck' then
    select st.organisation_id into v_org from stueck s join standort st on st.id = s.standort_id
     where s.nummer = p_id and s.standort_id = v_st
       and (v_team or rolle_in('geschaeftsstelle')
            or (v_ich is not null and (s.sportler_id = v_ich or exists (
                  select 1 from zuordnung z where z.rad_id = s.rad_id and z.gueltig_bis is null and z.sportler_id = v_ich))));
  elsif p_ziel = 'uebergabe' then
    if not (v_team or rolle_in('geschaeftsstelle')) then raise exception 'Keine Berechtigung'; end if;
    select u.organisation_id into v_org from uebergabe u where u.id = p_id::bigint and u.standort_id = v_st;
  else
    raise exception 'Unbekanntes Ziel';
  end if;
  if v_org is null then raise exception 'Nicht gefunden oder keine Berechtigung'; end if;
  return v_org;
end $$;

-- Glocke: zusätzlich neue Partner, angenommene Leihen, zurückgegebene Räder,
-- Wunsch-Rückgabe in den nächsten 7 Tagen (Erinnerung an beide Seiten)
create or replace function glocke() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'zeit' desc) from (
    select jsonb_build_object('zeit', p.zeit, 'art', 'beitritt', 'name', p.nachher ->> 'name', 'link', p.nachher ->> 'link',
                              'neu', coalesce((p.nachher ->> 'neu')::boolean, false), 'sportler_id', p.objekt::bigint) as x
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'beitritt' and zeit > now() - interval '30 days'
             order by zeit desc limit 30) p
    union all
    select jsonb_build_object('zeit', p.seit, 'art', 'partner', 'name', o.name)
      from partnerschaft p join organisation o on o.id = case when p.org_a = v_org then p.org_b else p.org_a end
     where v_org in (p.org_a, p.org_b) and p.beendet_am is null and p.seit > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', l.verliehen_am, 'art', 'leihe_angenommen', 'name', o.name,
                              'anzahl', (select count(*) from leihe_teil t where t.leihe_id = l.id and not t.eigenes_teil))
      from leihe l join organisation o on o.id = l.entleiher_org
     where l.eigentuemer_org = v_org and l.verliehen_am > now() - interval '30 days' and l.status <> 'angeboten'
    union all
    select jsonb_build_object('zeit', l.zurueck_am, 'art', 'leihe_zurueck', 'name', o.name)
      from leihe l join organisation o on o.id = l.eigentuemer_org
     where l.entleiher_org = v_org and l.zurueck_am > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', (l.wunsch_rueckgabe - 7)::timestamptz, 'art', 'leihe_bald', 'name',
                              (select name from organisation where id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end),
                              'datum', l.wunsch_rueckgabe, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end)
      from leihe l
     where v_org in (l.eigentuemer_org, l.entleiher_org) and l.status in ('verliehen', 'rueckgabe_gemeldet')
       and l.wunsch_rueckgabe between (now() at time zone 'Europe/Berlin')::date and (now() at time zone 'Europe/Berlin')::date + 7
  ) y), '[]'::jsonb);
end $$;

grant execute on function rad_hier_geliehen(text), rad_leihe(text), ist_partner(bigint) to anonymous;
grant execute on function partner_verbinden(text), partner_liste(), partner_beenden(bigint),
  leihe_anbieten(bigint, text[], date, text), leihe_entscheiden(bigint, boolean, bigint), leihe_zurueckziehen(bigint),
  rueckgabe_melden(bigint), rueckgabe_bestaetigen(bigint), fahrerwechsel_anfragen(bigint, text, text),
  fahrerwechsel_entscheiden(bigint, boolean), leihen(), kt_partner_verbinden(bigint, bigint),
  uebergabe_anlegen(text, text, text, text, text, text[], bigint) to anonymous;

commit;
