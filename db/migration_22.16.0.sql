-- =====================================================================
-- Migration 22.16.0 — Team-Einladung per Link, Leih-Link für Nicht-Partner
-- Vorher gelaufen sein muss: migration_22.15.0.sql
--
-- Neue Spalte einladungslink.daten, neue Funktionen team_link, leih_link,
-- team_link_einloesen, leih_link_annehmen; link_pruefen kennt jetzt auch
-- Team- und Leih-Links. Vorhandene Daten bleiben unverändert.
-- =====================================================================
begin;

-- Team-Einladung per Link: Die Person öffnet den Link und richtet den
-- Zugang mit der eigenen E-Mail ein (statt Code abzutippen). Einmalig, 7 Tage.
-- Leih-Link: Räder einer Werkstatt anbieten, die noch kein Partner ist.
-- Deren Werkstatt-Manager öffnet den Link, damit sind beide Partner und
-- die Räder gleich bei ihm (einmalig, 14 Tage).
alter table einladungslink add column daten jsonb;   -- Leih-Link: {"raeder": [...], "wunsch": "…", "notiz": "…"}

create or replace function team_link(p_rolle text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_id  bigint;
  v_bis timestamptz := now() + interval '7 days';
begin
  if p_rolle is null or p_rolle not in ('trainer', 'geschaeftsstelle', 'manager') then raise exception 'Unbekannte Rolle'; end if;
  if p_rolle = 'manager' and not ist_admin() then raise exception 'Werkstatt-Manager lädt nur der Gesamt-Admin ein'; end if;
  insert into einladungslink (organisation_id, art, token_hash, standort_id, rolle, einmalig, angelegt_von, gueltig_bis)
  values ((select organisation_id from standort where id = v_st), 'team', 'neu:' || gen_random_uuid(), v_st, p_rolle, true, ich_id(), v_bis)
  returning id into v_id;
  update einladungslink set token_hash = token_hash(link_token(v_id)) where id = v_id;
  return jsonb_build_object('token', link_token(v_id), 'gueltig_bis', v_bis, 'rolle', p_rolle);
end $$;

create or replace function leih_link(p_raeder text[], p_wunsch date default null, p_notiz text default null) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_id  bigint;
  v_x   text;
  v_bis timestamptz := now() + interval '14 days';
begin
  select coalesce(array_agg(distinct x), '{}') into p_raeder from unnest(coalesce(p_raeder, '{}')) x where nullif(trim(x), '') is not null;
  if cardinality(p_raeder) = 0 then raise exception 'Bitte mindestens ein Rad wählen'; end if;
  select string_agg(x, ', ') into v_x from unnest(p_raeder) x
   where not exists (select 1 from rad r where r.id = x and r.standort_id = v_st and r.aktiv);
  if v_x is not null then raise exception 'Unbekanntes oder inaktives Rad: %', v_x; end if;
  select string_agg(t.rad_id, ', ') into v_x from leihe_teil t join leihe l on l.id = t.leihe_id
   where t.rad_id = any (p_raeder) and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet');
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  if p_wunsch is not null and p_wunsch < (now() at time zone 'Europe/Berlin')::date then
    raise exception 'Das Rückgabedatum liegt in der Vergangenheit';
  end if;
  insert into einladungslink (organisation_id, art, token_hash, standort_id, einmalig, angelegt_von, gueltig_bis, daten)
  values ((select organisation_id from standort where id = v_st), 'leih', 'neu:' || gen_random_uuid(), v_st, true, ich_id(), v_bis,
          jsonb_build_object('raeder', to_jsonb(p_raeder), 'wunsch', p_wunsch, 'notiz', nullif(trim(coalesce(p_notiz, '')), '')))
  returning id into v_id;
  update einladungslink set token_hash = token_hash(link_token(v_id)) where id = v_id;
  return jsonb_build_object('token', link_token(v_id), 'gueltig_bis', v_bis);
end $$;

-- Link prüfen: jetzt auch Team- und Leih-Links
create or replace function link_pruefen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  l  einladungslink;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  return jsonb_build_object('ok', true, 'art', l.art, 'rolle', case when l.art = 'team' then l.rolle end,
    'organisation', (select name from organisation where id = l.organisation_id),
    'standort', (select name from standort where id = l.standort_id),
    'name', (select name from sportler where id = l.sportler_id),
    'hat_pin', exists (select 1 from konto where sportler_id = l.sportler_id and pin_hash is not null),
    'raeder', case when l.art = 'leih' then
                (select jsonb_agg(jsonb_build_object('bezeichnung', r.bezeichnung, 'typ', r.typ) order by r.id)
                   from rad r where r.id in (select jsonb_array_elements_text(l.daten -> 'raeder'))) end,
    'wunsch', l.daten ->> 'wunsch', 'notiz', l.daten ->> 'notiz');
end $$;

-- Team-Link einlösen: mit E-Mail-Nachweis (wie beim Gruppen-Link). Gibt es
-- die E-Mail schon, bekommt dieses Konto die Rolle dazu.
create or replace function team_link_einloesen(p_token text, p_auth text, p_name text default null,
                                               p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  l       einladungslink;
  v_n     jsonb;
  v_mail  text;
  k       konto;
  v_name  text := trim(coalesce(p_name, ''));
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null or l.art <> 'team' then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  v_n := email_nachweis(p_auth);
  if v_n is null then
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  v_mail := v_n ->> 'email';
  select * into k from konto where email = v_mail;
  if k.id is not null then
    if k.gesamt_admin then return jsonb_build_object('ok', false, 'fehler', 'Dieses Konto ist schon Gesamt-Admin.'); end if;
  else
    if v_name = '' or length(v_name) > 60 or v_name !~ '\s' then
      return jsonb_build_object('ok', false, 'fehler', 'Bitte Vor- und Nachnamen eingeben.');
    end if;
    if name_vergeben(l.standort_id, v_name) then
      return jsonb_build_object('ok', false, 'fehler', 'Den Namen gibt es hier schon. Bitte mit Zusatz eingeben (z. B. Anfangsbuchstabe).');
    end if;
    insert into konto (name, email, email_bestaetigt_am, auth_user_id) values (v_name, v_mail, now(), v_n ->> 'auth_user_id')
    returning * into k;
  end if;
  update konto set aktiv = true, email_bestaetigt_am = coalesce(email_bestaetigt_am, now()),
                   auth_user_id = coalesce(auth_user_id, v_n ->> 'auth_user_id')
   where id = k.id;
  insert into konto_rolle (konto_id, standort_id, rolle) values (k.id, l.standort_id, l.rolle) on conflict do nothing;
  update einladungslink set benutzt_am = now(), zuletzt_benutzt = now() where id = l.id;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, nachher, stufe)
  values (k.id, k.name, l.rolle, l.organisation_id, l.standort_id, 'beitritt', k.id::text, 'anlegen',
          jsonb_build_object('name', k.name, 'link', 'team', 'neu', false), 'lang');
  return jsonb_build_object('ok', true) || sitzung_erzeugen(k.id, p_geraet, p_bleiben) || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Leih-Link annehmen (Werkstatt-Manager der anderen Organisation): verbindet
-- als Partner und übernimmt die Räder gleich an den gewählten Standort.
create or replace function leih_link_annehmen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  v_org  bigint := akt_org();
  l      einladungslink;
  v_r    text[];
  v_x    text;
  v_id   bigint;
begin
  if zu_viele_versuche() then raise exception 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.'; end if;
  l := link_finden(p_token);
  if l.id is null or l.art <> 'leih' then
    perform fehlversuch_merken('code');
    raise exception 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.';
  end if;
  if l.organisation_id = v_org then raise exception 'Das sind eure eigenen Räder'; end if;
  if (select status from organisation where id = l.organisation_id) = 'gesperrt' then raise exception 'Diese Organisation ist gesperrt'; end if;
  select array_agg(x) into v_r from jsonb_array_elements_text(l.daten -> 'raeder') x;
  select string_agg(x, ', ') into v_x from unnest(v_r) x
   where not exists (select 1 from rad r where r.id = x and r.organisation_id = l.organisation_id and r.aktiv)
      or exists (select 1 from leihe_teil t join leihe e on e.id = t.leihe_id
                  where t.rad_id = x and e.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet'));
  if v_x is not null then raise exception 'Nicht mehr verfügbar: % – bitte einen neuen Link anfordern', v_x; end if;
  if not ist_partner(l.organisation_id) then
    insert into partnerschaft (org_a, org_b, angelegt_von)
    values (least(v_org, l.organisation_id), greatest(v_org, l.organisation_id), ich_id());
  end if;
  insert into leihe (eigentuemer_org, entleiher_org, entleiher_standort_id, fahrer_sportler_id, wunsch_rueckgabe, notiz,
                     angelegt_von, status, verliehen_am)
  values (l.organisation_id, v_org, v_st,
          case when cardinality(v_r) = 1 then (select sportler_id from zuordnung where rad_id = v_r[1] and gueltig_bis is null) end,
          (l.daten ->> 'wunsch')::date, l.daten ->> 'notiz', l.angelegt_von, 'verliehen', now())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select v_id, x from unnest(v_r) x;
  update einladungslink set benutzt_am = now(), zuletzt_benutzt = now(), leihe_id = v_id where id = l.id;
  return jsonb_build_object('ok', true, 'leihe', v_id, 'anzahl', cardinality(v_r),
                            'organisation', (select name from organisation where id = l.organisation_id));
end $$;

revoke execute on function team_link(text), leih_link(text[], date, text), link_pruefen(text),
  team_link_einloesen(text, text, text, text, boolean), leih_link_annehmen(text)
  from public, anonymous, authenticated;
grant execute on function team_link(text), leih_link(text[], date, text), link_pruefen(text),
  team_link_einloesen(text, text, text, text, boolean), leih_link_annehmen(text)
  to anonymous;

commit;
