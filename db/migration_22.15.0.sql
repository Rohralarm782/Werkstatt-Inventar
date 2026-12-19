-- =====================================================================
-- Migration 22.15.0 — Ticket an den Zuständigen geben (mit Annahme)
-- Vorher gelaufen sein muss: migration_22.14.0.sql
--
-- Neue Spalten am Ticket (angefragt_konto_id, angefragt_von, angefragt_am,
-- anfrage_info_am, abgelehnt_von, abgelehnt_am), neue Funktionen
-- ticket_anfragen, ticket_anfrage_antwort, push_anfrage_faellig,
-- push_anfrage_erledigt; ticket_uebernahme und glocke neu.
-- Vorhandene Daten bleiben unverändert.
-- =====================================================================
begin;

-- Ein Ticket kann dem zuständigen Mechaniker angeboten werden. Erst wenn
-- er annimmt, ist es bei ihm in Arbeit (Urlaub u. ä.). Lehnt er ab, bleibt
-- es offen und wer gefragt hat, sieht das in der Glocke.
alter table ticket add column angefragt_konto_id bigint references konto (id) on delete set null;   -- wartet auf seine Annahme
alter table ticket add column angefragt_von      bigint references konto (id) on delete set null;   -- wer gefragt hat
alter table ticket add column angefragt_am       timestamptz;
alter table ticket add column anfrage_info_am    timestamptz;   -- Push an den Gefragten ist raus
alter table ticket add column abgelehnt_von      text;
alter table ticket add column abgelehnt_am       timestamptz;
create index ticket_angefragt on ticket (angefragt_konto_id) where angefragt_konto_id is not null;

-- Übernimmt jemand das Ticket (oder ist es fertig), ist die Anfrage erledigt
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
  -- ab 22.15.0
  if new.status <> 'offen' and new.angefragt_konto_id is not null then
    new.angefragt_konto_id := null;
  end if;
  return new;
end $$;

-- Ticket dem Mechaniker anbieten (Manager/Trainer dieses Standorts).
-- Fragt man sich selbst, ist es gleich bei einem in Arbeit.
create or replace function ticket_anfragen(p_ticket bigint, p_konto bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_t  ticket;
begin
  select * into v_t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Unbekanntes Ticket'; end if;
  if v_t.status <> 'offen' then raise exception 'Das Ticket ist schon in Arbeit oder abgeschlossen'; end if;
  if v_t.bestaetigt_am is null then raise exception 'Erst bestätigen, dann weitergeben'; end if;
  if not exists (select 1 from konto k where k.id = p_konto and k.aktiv and rollen_von(k.id, v_st) && array['manager', 'trainer']) then
    raise exception 'Nur an Werkstatt-Personen dieses Standorts';
  end if;
  if p_konto = ich_id() then
    update ticket set status = 'angenommen', uebernommen_von = ich_name(), angefragt_konto_id = null where id = p_ticket;
    return;
  end if;
  update ticket set angefragt_konto_id = p_konto, angefragt_von = ich_id(), angefragt_am = now(),
                    anfrage_info_am = null, abgelehnt_von = null, abgelehnt_am = null
   where id = p_ticket;
end $$;

-- Antwort des Gefragten: annehmen (in Arbeit bei ihm) oder ablehnen (bleibt offen).
-- Andere aus der Werkstatt können die Anfrage nur zurückziehen (p_annehmen = false).
create or replace function ticket_anfrage_antwort(p_ticket bigint, p_annehmen boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_t  ticket;
begin
  select * into v_t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Unbekanntes Ticket'; end if;
  if v_t.angefragt_konto_id is null or v_t.status <> 'offen' then raise exception 'Keine offene Anfrage zu diesem Ticket'; end if;
  if coalesce(p_annehmen, false) then
    if v_t.angefragt_konto_id <> ich_id() then raise exception 'Annehmen kann nur, wer gefragt wurde'; end if;
    update ticket set status = 'angenommen', uebernommen_von = ich_name(), angefragt_konto_id = null where id = p_ticket;
  elsif v_t.angefragt_konto_id = ich_id() then
    update ticket set angefragt_konto_id = null, abgelehnt_von = ich_name(), abgelehnt_am = now() where id = p_ticket;
  else
    update ticket set angefragt_konto_id = null where id = p_ticket;   -- zurückgezogen
  end if;
end $$;

-- Push an den Gefragten (Lauf alle 30 Minuten, nur neue Anfragen der letzten 3 Tage)
create or replace function push_anfrage_faellig()
returns table (ticket_id bigint, problem text, objekt text, von text, konto_id bigint,
               standort_id bigint, standort_name text, mehrere boolean, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select t.id, t.problem,
         coalesce(nullif(trim(r.bezeichnung), ''), t.rad_id,
                  (select min(s.typ || coalesce(' · ' || s.marke, '')) from ticket_stueck ts join stueck s on s.nummer = ts.nummer
                    where ts.ticket_id = t.id)),
         (select name from konto where id = t.angefragt_von),
         k.id, t.standort_id, st.name,
         (select count(distinct kr.standort_id) from konto_rolle kr where kr.konto_id = k.id and kr.rolle in ('manager', 'trainer')) > 1,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = k.id)
    from ticket t
    join konto k on k.id = t.angefragt_konto_id and k.aktiv
    join standort st on st.id = t.standort_id and st.aktiv
    left join rad r on r.id = t.rad_id
   where t.status = 'offen' and t.anfrage_info_am is null and t.angefragt_am > now() - interval '3 days'
     and push_darf(k.id, t.standort_id, 'tickets')
     and exists (select 1 from push_geraet g where g.konto_id = k.id)
   order by t.id;
$$;
create or replace function push_anfrage_erledigt(p_ticket bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update ticket set anfrage_info_am = now() where id = p_ticket and anfrage_info_am is null;
$$;

-- Glocke: neue Arten „anfrage“ (an mich) und „anfrage_abgelehnt“ (meine Anfrage)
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
    select jsonb_build_object('zeit', p.zeit, 'art', 'gesperrt', 'name', k.name, 'bis', p.nachher ->> 'gesperrt_bis', 'konto_id', k.id)
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'sperre' and aktion = 'aendern' and zeit > now() - interval '7 days'
             order by zeit desc limit 20) p
      join konto k on k.id = p.objekt::bigint
     where rolle_in('admin', 'manager')
    union all
    -- An mich angefragte Tickets (ab 22.15.0): warten auf meine Annahme
    select jsonb_build_object('zeit', t.angefragt_am, 'art', 'anfrage', 'ticket', t.id, 'problem', t.problem,
                              'name', (select name from konto where id = t.angefragt_von), 'objekt', coalesce(r.bezeichnung, t.rad_id))
      from ticket t left join rad r on r.id = t.rad_id
     where t.angefragt_konto_id = ich_id() and t.status = 'offen' and t.standort_id = akt_standort()
    union all
    -- Meine Anfrage wurde abgelehnt (7 Tage, solange das Ticket offen ist)
    select jsonb_build_object('zeit', t.abgelehnt_am, 'art', 'anfrage_abgelehnt', 'ticket', t.id, 'problem', t.problem,
                              'name', t.abgelehnt_von, 'objekt', coalesce(r.bezeichnung, t.rad_id))
      from ticket t left join rad r on r.id = t.rad_id
     where t.angefragt_von = ich_id() and t.angefragt_konto_id is null and t.abgelehnt_am > now() - interval '7 days'
       and t.status = 'offen' and t.standort_id = akt_standort()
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

revoke execute on function ticket_anfragen(bigint, bigint), ticket_anfrage_antwort(bigint, boolean), glocke()
  from public, anonymous, authenticated;
grant execute on function ticket_anfragen(bigint, bigint), ticket_anfrage_antwort(bigint, boolean), glocke() to anonymous;
-- nur für den Benachrichtigungs-Lauf (Datenbank-Eigentümer)
revoke execute on function push_anfrage_faellig(), push_anfrage_erledigt(bigint) from public, anonymous, authenticated;

commit;
