-- =====================================================================
--  Werkstatt — Migration auf 22.4.0
--  Neue Werkstätten melden sich selbst an.
--
--  Vorher muss gelaufen sein: db/migration_22.3.0.sql
--  Keine neuen Tabellen oder Spalten. Neu: Anmeldung einer neuen Werkstatt
--  (werkstatt_registrieren), Übersicht und Freigabe für den Gesamt-Admin,
--  Schreibsperre (Trigger je Tabelle) für Werkstätten, die 30 Tage nach der
--  Anmeldung noch nicht freigegeben oder gesperrt sind. konto_info liefert
--  den Status der Organisation mit.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 14. Neue Werkstätten melden sich selbst an (ab 22.4.0)
-- ---------------------------------------------------------------------
-- Probebetrieb: 30 Tage voller Zugriff, danach nur lesen, bis der
-- Gesamt-Admin freigibt. Gesperrt: ebenfalls nur lesen. Gelöscht wird nichts.
create or replace function org_nur_lesen(p_org bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select o.status = 'gesperrt' or (o.status = 'probe' and o.angelegt < now() - interval '30 days')
                     from organisation o where o.id = p_org), false);
$$;

-- Schreibsperre für Werkstätten, die nur lesen dürfen: greift bei jeder
-- Änderung aus der App (Anfrage mit Sitzung und Standort), egal über welche
-- Funktion oder Tabelle. Hintergrundläufe ohne Sitzung sind nicht betroffen.
create or replace function nur_lesen_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is not null and org_nur_lesen(akt_org()) then
    raise exception 'Eure Werkstatt ist noch nicht freigegeben – bis dahin könnt ihr nur lesen.';
  end if;
  return null;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['lagerort', 'sportler', 'kategorie', 'tag', 'artikel', 'rad', 'zuordnung', 'stueck', 'artikel_tag',
                           'stueck_tag', 'sitzposition', 'radtyp', 'tag_gruppe', 'merkmal', 'merkmal_wert', 'merkmal_ziel',
                           'merkmal_pflicht', 'ausblendung', 'ticket', 'ticket_stueck', 'ticket_position', 'rechnung', 'buchung',
                           'koffer_soll', 'termin', 'zaehlung', 'inventur_lauf', 'bestellung', 'einladungslink', 'partnerschaft',
                           'leihe', 'leihe_teil', 'fahrerwechsel', 'uebergabe', 'medium'] loop
    execute format('create trigger %I before insert or update or delete on %I for each statement execute function nur_lesen_pruefen()',
                   t || '_nur_lesen', t);
  end loop;
end $$;

-- Freies Standort-Kürzel (intern, 2–3 Buchstaben) aus dem Organisations-Kürzel
create or replace function standort_kuerzel_frei(p_wunsch text) returns text
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_b  text := regexp_replace(upper(coalesce(p_wunsch, '')), '[^A-Z]', '', 'g');
  v_k  text;
  i    integer;
begin
  if length(v_b) >= 2 then
    v_k := left(v_b, 3);
    if not exists (select 1 from standort where kuerzel = v_k) then return v_k; end if;
    v_k := left(v_b, 2);
    if not exists (select 1 from standort where kuerzel = v_k) then return v_k; end if;
  end if;
  for i in 1 .. 200 loop
    v_k := chr(65 + floor(random() * 26)::int) || chr(65 + floor(random() * 26)::int) || chr(65 + floor(random() * 26)::int);
    if not exists (select 1 from standort where kuerzel = v_k) then return v_k; end if;
  end loop;
  raise exception 'Kein freies Kürzel gefunden';
end $$;

-- Neue Werkstatt anmelden: Nachweis der E-Mail (Code von Neon Auth), dann
-- Organisation (Probebetrieb), ein Standort und das Konto als Organisations-Manager.
-- Gibt eine Sitzung zurück wie anmelden_email.
create or replace function werkstatt_registrieren(p_auth text, p_org text, p_kuerzel text, p_name text,
                                                  p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_org   text := regexp_replace(trim(coalesce(p_org, '')), '\s+', ' ', 'g');
  v_kz    text := upper(trim(coalesce(p_kuerzel, '')));
  v_name  text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_n     jsonb;
  v_mail  text;
  v_oid   bigint;
  v_st    bigint;
  v_stn   text;
  k       konto;
  v_s     jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  if v_org = '' or length(v_org) > 80 then return jsonb_build_object('ok', false, 'fehler', 'Bitte den Namen der Werkstatt bzw. des Vereins eingeben (höchstens 80 Zeichen).'); end if;
  if v_kz !~ '^[A-Z0-9]{2,4}$' then return jsonb_build_object('ok', false, 'fehler', 'Kürzel: 2–4 Buchstaben oder Ziffern, z. B. RSV.'); end if;
  if exists (select 1 from organisation where kuerzel = v_kz) then return jsonb_build_object('ok', false, 'fehler', 'Das Kürzel ' || v_kz || ' ist schon vergeben – bitte ein anderes wählen.'); end if;
  if exists (select 1 from organisation where lower(name) = lower(v_org)) then
    return jsonb_build_object('ok', false, 'fehler', 'Eine Werkstatt mit diesem Namen gibt es schon. Bitte dort um eine Einladung bitten.');
  end if;
  -- Schutz vor massenhaften Anmeldungen
  if (select count(*) from organisation where status = 'probe' and angelegt > now() - interval '1 day') >= 5 then
    return jsonb_build_object('ok', false, 'fehler', 'Heute haben sich schon viele Werkstätten angemeldet – bitte morgen noch einmal versuchen.');
  end if;
  v_n := email_nachweis(p_auth);
  if v_n is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  v_mail := v_n ->> 'email';
  select * into k from konto where email = v_mail;
  if k.id is not null and (not k.aktiv or k.gesamt_admin) then
    return jsonb_build_object('ok', false, 'fehler', 'Mit dieser E-Mail geht das nicht – bitte eine andere verwenden.');
  end if;
  if k.id is null and (v_name !~ '\S+\s+\S+' or length(v_name) > 60) then
    return jsonb_build_object('ok', false, 'fehler', 'Bitte Vor- und Nachnamen eingeben.');
  end if;
  if k.id is not null and (select count(*) from mitglied where konto_id = k.id and org_manager
                             and organisation_id in (select id from organisation where status = 'probe')) >= 1 then
    return jsonb_build_object('ok', false, 'fehler', 'Du hast schon eine Werkstatt im Probebetrieb angemeldet.');
  end if;

  insert into organisation (name, kuerzel, kontakt_name, kontakt_mail, status)
  values (v_org, v_kz, coalesce(nullif(v_name, ''), k.name), v_mail, 'probe') returning id into v_oid;
  v_stn := v_org;
  if exists (select 1 from standort where lower(name) = lower(v_stn)) then v_stn := left(v_org, 70) || ' (' || v_kz || ')'; end if;
  insert into standort (name, kuerzel, organisation_id) values (v_stn, standort_kuerzel_frei(v_kz), v_oid) returning id into v_st;
  perform standard_kategorien(v_st);
  perform standard_lagerorte(v_st);
  perform disziplin_abgleich(v_st);

  if k.id is null then
    insert into konto (name, email, email_bestaetigt_am, auth_user_id)
    values (v_name, v_mail, now(), v_n ->> 'auth_user_id') returning * into k;
  else
    update konto set email_bestaetigt_am = coalesce(email_bestaetigt_am, now()), auth_user_id = v_n ->> 'auth_user_id' where id = k.id;
  end if;
  insert into konto_rolle (konto_id, standort_id, rolle) values (k.id, v_st, 'manager') on conflict do nothing;
  update mitglied set org_manager = true where konto_id = k.id and organisation_id = v_oid;

  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, nachher, stufe)
  values (k.id, k.name, 'manager', v_oid, v_st, 'organisation', v_oid::text, 'anlegen',
          jsonb_build_object('name', v_org, 'kuerzel', v_kz, 'kontakt_mail', v_mail, 'selbst', true), 'lang');

  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true, 'standort_id', v_st, 'standort', v_stn) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Gesamt-Admin: alle Organisationen mit Status, ohne deren Daten
create or replace function orgs_verwaltung() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', o.id, 'name', o.name, 'kuerzel', o.kuerzel, 'status', o.status, 'angelegt', o.angelegt,
             'freigabe_am', o.freigabe_am, 'kontakt_name', o.kontakt_name, 'kontakt_mail', o.kontakt_mail,
             'nur_lesen', org_nur_lesen(o.id),
             'standorte', (select coalesce(jsonb_agg(st.name order by st.name), '[]'::jsonb) from standort st where st.organisation_id = o.id and st.aktiv),
             'konten', (select count(*) from mitglied m join konto k on k.id = m.konto_id where m.organisation_id = o.id and k.aktiv),
             'raeder', (select count(*) from rad r join standort st on st.id = r.standort_id where st.organisation_id = o.id and r.aktiv),
             'tickets_30', (select count(*) from ticket t join standort st on st.id = t.standort_id
                             where st.organisation_id = o.id and t.angelegt > now() - interval '30 days'),
             'zuletzt', (select max(k.zuletzt) from mitglied m join konto k on k.id = m.konto_id where m.organisation_id = o.id))
           order by array_position(array['probe', 'gesperrt', 'aktiv'], o.status), o.angelegt desc)
      from organisation o), '[]'::jsonb);
end $$;

-- Gesamt-Admin: Organisation freigeben, sperren oder zurück in den Probebetrieb
create or replace function org_status_setzen(p_org bigint, p_status text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  if p_status not in ('aktiv', 'gesperrt', 'probe') then raise exception 'Unbekannter Status'; end if;
  update organisation set status = p_status,
                          freigabe_am = case when p_status = 'aktiv' then now() else freigabe_am end,
                          angelegt = case when p_status = 'probe' then now() else angelegt end
   where id = p_org;
  if not found then raise exception 'Unbekannte Organisation'; end if;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, tabelle, objekt, aktion, nachher, stufe)
  values (ich_id(), ich_name(), 'admin', p_org, 'organisation', p_org::text, 'aendern', jsonb_build_object('status', p_status), 'lang');
end $$;

-- Was die App über ein Konto wissen muss (ab 22.4.0 mit Status der Organisation)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           -- Gesamt-Admin: Werkstätten im Probebetrieb (alle bzw. bald nur lesen)
           'orgs_offen', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe') end,
           'orgs_eilig', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe' and angelegt < now() - interval '23 days') end,
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'organisation_id', st.organisation_id, 'organisation', o.name,
                                                 'org_status', o.status, 'nur_lesen', org_nur_lesen(o.id),
                                                 'probe_bis', case when o.status = 'probe' then o.angelegt + interval '30 days' end,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by o.name, st.name)
               from standort st
               join organisation o on o.id = st.organisation_id
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

revoke execute on function nur_lesen_pruefen(), standort_kuerzel_frei(text) from public, anonymous;
grant execute on function werkstatt_registrieren(text, text, text, text, text, boolean),
  orgs_verwaltung(), org_status_setzen(bigint, text) to anonymous;

commit;
