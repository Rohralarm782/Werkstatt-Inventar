-- =====================================================================
--  Werkstatt — Migration auf 22.1.0
--  Einladungs-Links für Sportler (persönlich und Gruppe), Glocke.
--
--  Vorher muss gelaufen sein: db/migration_22.0.0.sql
--  Nur neue bzw. geänderte Datenbankfunktionen, keine neuen Tabellen oder
--  Spalten (die kamen mit 22.0.0).
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → "Refresh schema cache".
--
--  Was passiert:
--  - Persönlicher Link je Sportler (Werkstatt-Manager): 14 Tage gültig,
--    einmal. Wer ihn öffnet, bestätigt seine E-Mail mit Code und hat danach
--    ein Konto, das mit diesem Sportler verknüpft ist. Hat der Sportler schon
--    ein Konto (Name + PIN), bekommt dieses Konto die E-Mail (Umstieg).
--  - Gruppen-Link je Standort (Werkstatt-Manager): Sportler tragen sich
--    selbst ein (Name, E-Mail mit Code). Gibt es den Namen schon ohne Konto,
--    wird der vorhandene Eintrag verknüpft, sonst ein neuer angelegt.
--    Gilt bis 30 Tage nach der letzten Nutzung; „neuer Link“ macht den
--    alten ungültig.
--  - Glocke: neue Beitritte der letzten 30 Tage (aus dem Protokoll).
--  Vorhandene Daten bleiben erhalten.
-- =====================================================================

begin;

insert into app_geheimnis (name, wert) values ('links', encode(gen_random_bytes(32), 'hex'))
  on conflict (name) do nothing;

-- Link-Schlüssel aus der Link-Nummer und einem Geheimnis: lässt sich jederzeit
-- wieder anzeigen, gespeichert wird trotzdem nur die Prüfsumme.
create or replace function link_token(p_id bigint) returns text
language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select substr(translate(encode(hmac('link:' || p_id, (select wert from app_geheimnis where name = 'links'), 'sha256'), 'base64'),
                          '+/=', '-_'), 1, 24);
$$;

-- Gültiger Link zum Schlüssel (oder null)
create or replace function link_finden(p_token text) returns einladungslink
language sql stable security definer set search_path = public, pg_temp as $$
  select l.* from einladungslink l
   where l.token_hash = token_hash(coalesce(p_token, ''))
     and l.widerrufen_am is null
     and (not l.einmalig or l.benutzt_am is null)
     and (l.gueltig_bis is null or l.gueltig_bis > now());
$$;

-- Persönlicher Link für einen Sportler (Werkstatt-Manager)
create or replace function sportler_link(p_sportler bigint) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  s     sportler;
  v_id  bigint;
  v_bis timestamptz := now() + interval '14 days';
begin
  select * into s from sportler where id = p_sportler and standort_id = v_st;
  if s.id is null then raise exception 'Unbekannter Sportler'; end if;
  if s.art <> 'sportler' then raise exception 'Kostenträger bekommen keinen Zugang'; end if;
  if not s.aktiv then raise exception 'Der Sportler ist ausgeblendet – erst wieder einblenden'; end if;
  update einladungslink set widerrufen_am = now()
   where sportler_id = s.id and art = 'persoenlich' and widerrufen_am is null and benutzt_am is null;
  insert into einladungslink (organisation_id, art, token_hash, standort_id, sportler_id, rolle, einmalig, angelegt_von, gueltig_bis)
  values (s.organisation_id, 'persoenlich', 'neu:' || gen_random_uuid(), v_st, s.id, 'sportler', true, ich_id(), v_bis)
  returning id into v_id;
  update einladungslink set token_hash = token_hash(link_token(v_id)) where id = v_id;
  return jsonb_build_object('token', link_token(v_id), 'gueltig_bis', v_bis, 'name', s.name,
                            'hat_konto', exists (select 1 from konto where sportler_id = s.id));
end $$;

-- Gruppen-Link des Standorts anzeigen bzw. neu erzeugen (Werkstatt-Manager)
create or replace function gruppen_link(p_neu boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  l     einladungslink;
begin
  select * into l from einladungslink
   where art = 'gruppe' and standort_id = v_st and widerrufen_am is null and (gueltig_bis is null or gueltig_bis > now())
   order by id desc limit 1;
  if l.id is not null and coalesce(p_neu, false) then
    update einladungslink set widerrufen_am = now() where id = l.id;
    l := null;
  end if;
  if l.id is null then
    insert into einladungslink (organisation_id, art, token_hash, standort_id, rolle, angelegt_von, gueltig_bis)
    values ((select organisation_id from standort where id = v_st), 'gruppe', 'neu:' || gen_random_uuid(), v_st, 'sportler',
            ich_id(), now() + interval '30 days')
    returning * into l;
    update einladungslink set token_hash = token_hash(link_token(l.id)) where id = l.id;
  end if;
  return jsonb_build_object('token', link_token(l.id), 'gueltig_bis', l.gueltig_bis, 'zuletzt_benutzt', l.zuletzt_benutzt,
                            'angelegt', l.angelegt);
end $$;

-- Ohne Anmeldung: wozu gehört der Link?
create or replace function link_pruefen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  l  einladungslink;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null or l.art not in ('persoenlich', 'gruppe') then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  return jsonb_build_object('ok', true, 'art', l.art,
    'organisation', (select name from organisation where id = l.organisation_id),
    'standort', (select name from standort where id = l.standort_id),
    'name', (select name from sportler where id = l.sportler_id),
    'hat_pin', exists (select 1 from konto where sportler_id = l.sportler_id and pin_hash is not null));
end $$;

-- Ohne Anmeldung: Link einlösen mit E-Mail-Nachweis (siehe email_nachweis).
-- Gruppe: p_name nötig. Optional gleich eine PIN.
create or replace function link_einloesen(p_token text, p_auth text, p_name text default null, p_pin text default null,
                                          p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  l       einladungslink;
  v_n     jsonb;
  v_mail  text;
  k       konto;
  km      konto;
  s       sportler;
  v_name  text := trim(coalesce(p_name, ''));
  v_neu   boolean := false;
  v_schon boolean := false;
  v_f     text;
  v_s     jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null or l.art not in ('persoenlich', 'gruppe') then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  if coalesce(p_pin, '') <> '' and length(p_pin) < 4 then
    return jsonb_build_object('ok', false, 'fehler', 'Die PIN braucht mindestens 4 Ziffern.');
  end if;
  v_n := email_nachweis(p_auth);
  if v_n is null then
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  v_mail := v_n ->> 'email';
  select * into km from konto where email = v_mail;

  if l.art = 'persoenlich' then
    select * into s from sportler where id = l.sportler_id;
    if s.id is null or not s.aktiv then
      return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
    end if;
    select * into k from konto where sportler_id = s.id;
    if k.id is not null and km.id is not null and km.id <> k.id then
      return jsonb_build_object('ok', false, 'fehler', 'Diese E-Mail gehört schon zu einem anderen Konto.');
    end if;
  else
    -- Schon Sportler dieser Organisation mit dieser E-Mail: einfach anmelden
    if km.id is not null and exists (select 1 from sportler x where x.id = km.sportler_id and x.organisation_id = l.organisation_id) then
      k := km;
      v_schon := true;
      select * into s from sportler where id = km.sportler_id;
    else
      if v_name = '' or length(v_name) > 60 then
        return jsonb_build_object('ok', false, 'fehler', 'Bitte Vor- und Nachnamen eingeben.');
      end if;
      select * into s from sportler x
       where x.standort_id = l.standort_id and lower(trim(x.name)) = lower(v_name);
      if s.id is not null and (s.art <> 'sportler' or exists (select 1 from konto where sportler_id = s.id)) then
        return jsonb_build_object('ok', false, 'fehler',
          'Den Namen gibt es hier schon mit Zugang. Bitte den Werkstatt-Manager um einen persönlichen Link bitten.');
      end if;
      if s.id is null then
        insert into sportler (name, standort_id) values (v_name, l.standort_id) returning * into s;
        v_neu := true;
      elsif not s.aktiv then
        update sportler set aktiv = true where id = s.id;
      end if;
    end if;
  end if;

  if k.id is null then
    if km.id is not null then
      if km.sportler_id is not null and km.sportler_id <> s.id then
        return jsonb_build_object('ok', false, 'fehler',
          'Dieses Konto ist schon mit einem anderen Sportler verknüpft – bitte den Werkstatt-Manager fragen.');
      end if;
      update konto set sportler_id = s.id where id = km.id;
      k := km;
    else
      insert into konto (name, email, email_bestaetigt_am, auth_user_id, sportler_id)
      values (s.name, v_mail, now(), v_n ->> 'auth_user_id', s.id) returning * into k;
    end if;
  end if;
  update konto set email = v_mail, email_bestaetigt_am = coalesce(email_bestaetigt_am, now()),
                   auth_user_id = v_n ->> 'auth_user_id', aktiv = true
   where id = k.id;
  insert into konto_rolle (konto_id, standort_id, rolle) values (k.id, coalesce(l.standort_id, s.standort_id), 'sportler')
    on conflict do nothing;
  update sportler set konto_id = k.id where id = s.id and konto_id is distinct from k.id;

  if coalesce(p_pin, '') <> '' then
    v_f := pin_fehler(k.id, p_pin);
    if v_f is not null then raise exception '%', v_f; end if;
    update konto set pin_hash = crypt(p_pin, gen_salt('bf', 8)), fehlversuche = 0, gesperrt_bis = null where id = k.id;
  end if;

  if l.art = 'persoenlich' then
    update einladungslink set benutzt_am = now(), zuletzt_benutzt = now() where id = l.id;
    delete from einladung where konto_id = k.id;
  else
    update einladungslink set zuletzt_benutzt = now(), gueltig_bis = now() + interval '30 days' where id = l.id;
  end if;

  if not v_schon then
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, nachher, stufe)
  values (k.id, s.name, 'sportler', l.organisation_id, coalesce(l.standort_id, s.standort_id), 'beitritt', s.id::text, 'anlegen',
          jsonb_build_object('name', s.name, 'link', l.art, 'neu', v_neu), 'lang');
  end if;

  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Glocke: reine Infos für das Team (ab 22.1.0): neue Beitritte der letzten 30 Tage
create or replace function glocke() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if akt_org() is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('zeit', p.zeit, 'art', 'beitritt', 'name', p.nachher ->> 'name', 'link', p.nachher ->> 'link',
                                        'neu', coalesce((p.nachher ->> 'neu')::boolean, false), 'sportler_id', p.objekt::bigint)
                     order by p.zeit desc)
      from (select * from protokoll
             where organisation_id = akt_org() and tabelle = 'beitritt' and zeit > now() - interval '30 days'
             order by zeit desc limit 30) p), '[]'::jsonb);
end $$;

revoke execute on function link_token(bigint), link_finden(text) from public, anonymous;
grant execute on function sportler_link(bigint), gruppen_link(boolean), link_pruefen(text),
  link_einloesen(text, text, text, text, text, boolean), glocke() to anonymous;

commit;
