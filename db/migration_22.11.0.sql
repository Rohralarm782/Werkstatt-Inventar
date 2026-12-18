-- =====================================================================
--  Werkstatt — Migration auf 22.11.0
--  Passwort ersetzt die PIN: Neu gesetzt werden nur noch Passwörter
--  (Einladungscode, Einladungs-Link, „Passwort vergessen“, „Passwort
--  ändern“). Mindestens 6 Zeichen, bei Werkstatt-Manager, Geschäftsstelle
--  und Gesamt-Admin mindestens 8; nicht nur Ziffern, nicht nur
--  Buchstaben. Vorhandene PINs gelten weiter (die App bietet den Umstieg
--  an). Meldungen sprechen jetzt von „Passwort“.
--
--  Vorher muss gelaufen sein: db/migration_22.10.0.sql
--  Geändert: Funktionen pin_fehler, anmelden, pin_aendern, notfall_code,
--  anmelden_email (nur Texte bzw. Prüfregel). Keine Tabellen oder
--  Spalten, keine Daten werden verändert.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

create or replace function pin_fehler(p_konto bigint, p_pin text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  m integer := case when pin_laenge(p_konto) >= 6 then 8 else 6 end;
  p text    := coalesce(p_pin, '');
begin
  if p = '' then return 'Bitte ein Passwort eingeben.'; end if;
  if p ~ '^[0-9]+$' then
    return 'Bitte ein Passwort mit Buchstaben wählen – eine PIN nur aus Ziffern geht nicht mehr.';
  end if;
  if length(p) < m then return 'Das Passwort braucht mindestens ' || m || ' Zeichen.'; end if;
  if octet_length(p) > 72 then return 'Das Passwort ist zu lang (höchstens 72 Zeichen).'; end if;
  if p ~ '^\s' or p ~ '\s$' then return 'Bitte keine Leerzeichen am Anfang oder Ende.'; end if;
  if p ~ '^(.)\1*$' then return 'Bitte nicht nur ein Zeichen wiederholen.'; end if;
  if p !~ '[0-9]' and p !~ '[^[:alpha:]]' then
    return 'Bitte neben Buchstaben auch eine Zahl oder ein Sonderzeichen verwenden.';
  end if;
  return null;
end $$;

create or replace function anmelden(p_standort bigint, p_pin text, p_konto bigint default null, p_name text default null,
                                    p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  k       konto;
  n       integer;
  v_s     jsonb;
begin
  if p_konto is not null then
    select * into k from konto where id = p_konto and aktiv;
  else
    select count(*) into n
      from konto x
     where x.aktiv and lower(trim(x.name)) = lower(trim(coalesce(p_name, '')))
       and exists (select 1 from konto_rolle r where r.konto_id = x.id and r.standort_id = p_standort);
    if n > 1 then
      return jsonb_build_object('ok', false, 'fehler', 'Den Namen gibt es mehrfach – bitte den Werkstatt-Manager fragen.');
    end if;
    select * into k
      from konto x
     where x.aktiv and lower(trim(x.name)) = lower(trim(coalesce(p_name, '')))
       and exists (select 1 from konto_rolle r where r.konto_id = x.id and r.standort_id = p_standort);
  end if;

  if k.id is null
     or not exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = p_standort) then
    return jsonb_build_object('ok', false, 'fehler', 'Name oder Passwort falsch.');
  end if;
  if k.gesperrt_bis is not null and k.gesperrt_bis > now() then
    return jsonb_build_object('ok', false, 'fehler',
      'Zu viele Fehlversuche – wieder möglich ab '
      || to_char(k.gesperrt_bis at time zone 'Europe/Berlin',
                 case when k.gesperrt_bis > now() + interval '1 hour' then 'DD.MM. HH24:MI' else 'HH24:MI' end)
      || ' Uhr. Der Werkstatt-Manager kann mit „neuer Code“ sofort entsperren.');
  end if;
  if k.pin_hash is null then
    return jsonb_build_object('ok', false, 'fehler', 'Noch kein Passwort gesetzt – bitte mit dem Einladungscode anmelden.');
  end if;
  if crypt(coalesce(p_pin, ''), k.pin_hash) <> k.pin_hash then
    update konto set fehlversuche = fehlversuche + 1 where id = k.id returning fehlversuche into n;
    if n >= 5 then
      delete from fehlversuch where zeit < now() - interval '1 day';
      insert into fehlversuch (art) values ('sperre:' || k.id);
      select count(*) into n from fehlversuch where art = 'sperre:' || k.id and zeit > now() - interval '24 hours';
      if n >= 3 then
        update konto set fehlversuche = 0, gesperrt_bis = now() + interval '24 hours' where id = k.id;
        return jsonb_build_object('ok', false, 'fehler',
          'Passwort falsch – das Konto ist jetzt 24 Stunden gesperrt. Der Werkstatt-Manager kann mit „neuer Code“ sofort entsperren.');
      end if;
      update konto set fehlversuche = 0, gesperrt_bis = now() + interval '15 minutes' where id = k.id;
      return jsonb_build_object('ok', false, 'fehler', 'Passwort falsch – das Konto ist jetzt 15 Minuten gesperrt.');
    end if;
    return jsonb_build_object('ok', false, 'fehler',
      'Name oder Passwort falsch (noch ' || (5 - n) || case when 5 - n = 1 then ' Versuch).' else ' Versuche).' end);
  end if;
  if nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;

  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

create or replace function pin_aendern(p_alt text, p_neu text) returns void
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  k    konto;
  v_f  text;
begin
  select * into k from konto where id = ich_id();
  if k.id is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if k.pin_hash is null or crypt(coalesce(p_alt, ''), k.pin_hash) <> k.pin_hash then
    raise exception 'Bisheriges Passwort bzw. bisherige PIN stimmt nicht';
  end if;
  v_f := pin_fehler(k.id, p_neu);
  if v_f is not null then raise exception '%', v_f; end if;
  update konto set pin_hash = crypt(p_neu, gen_salt('bf', 8)) where id = k.id;
  -- andere Geräte abmelden, dieses bleibt
  delete from sitzung where konto_id = k.id and token_hash <> token_hash(kopfzeile('x-sitzung'));
end $$;

create or replace function notfall_code(p_name text) returns text
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k   bigint;
  n     integer;
  v_e   jsonb;
begin
  select count(*) into n from konto where lower(trim(name)) = lower(trim(p_name));
  if n = 0 then raise exception 'Kein Konto mit dem Namen %', p_name; end if;
  if n > 1 then raise exception 'Den Namen % gibt es mehrfach', p_name; end if;
  select id into v_k from konto where lower(trim(name)) = lower(trim(p_name));
  update konto set pin_hash = null, fehlversuche = 0, gesperrt_bis = null, aktiv = true where id = v_k;
  delete from sitzung where konto_id = v_k;
  v_e := einladung_erzeugen(v_k);
  return 'Code ' || (v_e ->> 'code') || ' für ' || p_name || ' – gültig bis '
         || to_char((v_e ->> 'gueltig_bis')::timestamptz at time zone 'Europe/Berlin', 'DD.MM.YYYY HH24:MI')
         || '. In der App „Code“ wählen und ein Passwort setzen.';
end $$;

create or replace function anmelden_email(p_token text, p_geraet text default 'handy', p_bleiben boolean default true,
                                          p_pin text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_n  jsonb;
  k    konto;
  v_f  text;
  v_s  jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  v_n := email_nachweis(p_token);
  if v_n is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  select * into k from konto where email = v_n ->> 'email';
  if k.id is null then
    return jsonb_build_object('ok', false, 'fehler',
      'Zu dieser E-Mail gibt es noch kein Konto. Melde dich einmal mit Name und Passwort (oder deinem Einladungscode) an und hinterlege sie dann unter deinem Namen oben rechts.');
  end if;
  if not k.aktiv or nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;
  if coalesce(p_pin, '') <> '' then
    v_f := pin_fehler(k.id, p_pin);
    if v_f is not null then return jsonb_build_object('ok', false, 'fehler', v_f); end if;
    update konto set pin_hash = crypt(p_pin, gen_salt('bf', 8)) where id = k.id;
    delete from einladung where konto_id = k.id;
  end if;
  update konto set email_bestaetigt_am = coalesce(email_bestaetigt_am, now()), auth_user_id = v_n ->> 'auth_user_id'
   where id = k.id;
  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

commit;
