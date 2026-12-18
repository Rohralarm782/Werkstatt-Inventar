-- =====================================================================
--  Werkstatt — Migration auf 22.13.0
--  Konten absichern (Ergebnis der Sicherheitsprüfung vom 18.12.2026):
--  1. E-Mail-Nachweis nur noch mit bestätigter Adresse in Neon Auth
--     (email_nachweis prüft „emailVerified“).
--  2. Sperre nach 5 falschen Passwörtern ansteigend: 1, 5, dann 15 Minuten
--     (Konten mit neuem Passwort). Konten, die noch die alte PIN haben,
--     behalten 15 Minuten / 24 Stunden. Neue Spalte konto.passwort.
--  3. Alte PINs gelten nur noch bis 31.01.2027; danach Anmeldung per
--     E-Mail-Code oder neuem Einladungscode.
--  4. Der E-Mail-Code meldet auch bei gesperrtem Passwort an (wie bisher)
--     und hebt die Sperre auf.
--  5. Gesamt-Admin mit bestätigter E-Mail: auf einem neuen Gerät Passwort
--     UND E-Mail-Code. Bekannte Geräte merkt die Datenbank (neue Tabelle
--     vertrautes_geraet, nur Prüfsummen der Geräteschlüssel).
--  6. Entsperren ohne neues Passwort: konto_entsperren (Gesamt-Admin und
--     Werkstatt-Manager wie bei „neuer Code“). Sperren und Entsperren
--     stehen im Änderungsprotokoll (tabelle „sperre“) und Sperren für
--     Manager in der Glocke.
--  7. Die Rolle authenticated bekommt nichts (siehe Sofortmaßnahme vom
--     18.12.2026, hier für neue Funktionen wiederholt).
--
--  Vorher muss gelaufen sein: db/migration_22.12.0.sql
--  (falls vorhanden auch db/migration_22.12.2.sql – berührt nichts hiervon).
--  Neu: Spalte konto.passwort, Tabelle vertrautes_geraet, Funktionen
--  konto_entsperren (für die App), geraet_vertraut, geraet_merken,
--  sperre_merken, admin_zweiter_schritt (intern).
--  Geändert: email_nachweis, anmelden, anmelden_umstieg, anmelden_email
--  (je ein Parameter mehr, alte Aufrufe gehen weiter), konten_liste,
--  glocke, protokoll_schreiben. Vorhandene Daten bleiben erhalten.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
--  Spalte passwort: true, sobald ein Passwort nach den neuen Regeln
--  gesetzt ist (alles, was seit 22.11.0 neu gesetzt wird, und jede
--  erfolgreiche Anmeldung mit einem regelkonformen Passwort).
-- ---------------------------------------------------------------------
alter table konto add column if not exists passwort boolean not null default false;

create or replace function konto_passwort_merken() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.pin_hash is null then
    new.passwort := false;
  elsif tg_op = 'INSERT' or new.pin_hash is distinct from old.pin_hash then
    new.passwort := true;
  end if;
  return new;
end $$;
drop trigger if exists konto_passwort on konto;
create trigger konto_passwort before insert or update of pin_hash on konto
  for each row execute function konto_passwort_merken();

-- ---------------------------------------------------------------------
--  Bekannte Geräte (nur für den zweiten Schritt des Gesamt-Admins)
-- ---------------------------------------------------------------------
create table if not exists vertrautes_geraet (
  token_hash  text primary key,
  konto_id    bigint not null references konto (id) on delete cascade,
  angelegt    timestamptz not null default now(),
  zuletzt     timestamptz not null default now()
);
create index if not exists vertrautes_geraet_konto on vertrautes_geraet (konto_id);
alter table vertrautes_geraet enable row level security;
revoke all on vertrautes_geraet from public, anonymous, authenticated;

-- Ist eines der mitgeschickten Geräteschlüssel (durch Komma getrennt) für das Konto bekannt?
create or replace function geraet_vertraut(p_konto bigint, p_tokens text) returns boolean
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_h text[];
begin
  if coalesce(p_tokens, '') = '' then return false; end if;
  select array_agg(token_hash(t)) into v_h
    from (select trim(t) as t from unnest(string_to_array(left(p_tokens, 2000), ',')) t limit 20) x where t <> '';
  update vertrautes_geraet set zuletzt = now() where konto_id = p_konto and token_hash = any (coalesce(v_h, '{}'));
  return found;
end $$;

-- Neues Gerät merken (höchstens 10 je Konto, unbenutzte fallen nach 180 Tagen weg)
create or replace function geraet_merken(p_konto bigint) returns text
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  t text := encode(gen_random_bytes(24), 'hex');
begin
  delete from vertrautes_geraet where zuletzt < now() - interval '180 days';
  insert into vertrautes_geraet (token_hash, konto_id) values (token_hash(t), p_konto);
  delete from vertrautes_geraet where konto_id = p_konto and token_hash in (
    select token_hash from vertrautes_geraet where konto_id = p_konto order by zuletzt desc offset 10);
  return t;
end $$;

-- Braucht dieses Konto auf diesem Gerät zusätzlich den E-Mail-Code?
create or replace function admin_zweiter_schritt(p_konto bigint, p_tokens text) returns boolean
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  return exists (select 1 from konto where id = p_konto and gesamt_admin and email is not null and email_bestaetigt_am is not null)
     and not geraet_vertraut(p_konto, p_tokens);
end $$;

-- Sperre ins Änderungsprotokoll (für Glocke und Mehr › Änderungsprotokoll)
create or replace function sperre_merken(p_konto bigint, p_standort bigint, p_bis timestamptz) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  select null, 'Anmeldung', null, st.organisation_id, st.id, 'sperre', p_konto::text, 'aendern',
         jsonb_build_object('gesperrt_bis', null), jsonb_build_object('gesperrt_bis', p_bis), 'lang'
    from standort st where st.id = p_standort;
$$;

-- ---------------------------------------------------------------------
--  1. E-Mail-Nachweis nur mit bestätigter Adresse
-- ---------------------------------------------------------------------
create or replace function email_nachweis(p_token text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail  text;
  v_uid   text;
begin
  if coalesce(p_token, '') = '' or to_regclass('neon_auth.session') is null then return null; end if;
  execute 'select lower(trim(u.email)), u.id::text
             from neon_auth.session s join neon_auth."user" u on u.id = s."userId"
            where s.token = $1 and s."expiresAt" > now() and s."createdAt" > now() - interval ''15 minutes''
              and u."emailVerified" is true'
     into v_mail, v_uid using p_token;
  if v_mail is null then return null; end if;
  execute 'delete from neon_auth.session where token = $1' using p_token;
  return jsonb_build_object('email', v_mail, 'auth_user_id', v_uid);
end $$;

-- ---------------------------------------------------------------------
--  2.–5. Anmelden mit Name/Kachel und Passwort
-- ---------------------------------------------------------------------
drop function if exists anmelden(bigint, text, bigint, text, text, boolean);
create or replace function anmelden(p_standort bigint, p_pin text, p_konto bigint default null, p_name text default null,
                                    p_geraet text default 'handy', p_bleiben boolean default true, p_geraet_token text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  k       konto;
  n       integer;
  v_min   integer;
  v_s     jsonb;
  v_mail  text;
  v_t     text;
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
  v_mail := case when k.email is not null and k.email_bestaetigt_am is not null
                 then ' Mit dem E-Mail-Code (Anmeldung › E-Mail) kommst du trotzdem sofort hinein.' else '' end;
  if k.gesperrt_bis is not null and k.gesperrt_bis > now() then
    return jsonb_build_object('ok', false, 'gesperrt', true, 'fehler',
      'Zu viele Fehlversuche – wieder möglich ab '
      || to_char(k.gesperrt_bis at time zone 'Europe/Berlin',
                 case when k.gesperrt_bis > now() + interval '1 hour' then 'DD.MM. HH24:MI' else 'HH24:MI' end)
      || ' Uhr.' || v_mail || ' Der Werkstatt-Manager kann unter Mehr › Team entsperren.');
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
      -- Mit Passwort: ansteigend 1, 5, 15 Minuten. Alte PIN (leicht zu erraten): 15 Minuten, ab der dritten Sperre 24 Stunden.
      v_min := case when k.passwort then (case when n <= 1 then 1 when n = 2 then 5 else 15 end)
                    else (case when n >= 3 then 1440 else 15 end) end;
      update konto set fehlversuche = 0, gesperrt_bis = now() + make_interval(mins => v_min) where id = k.id;
      perform sperre_merken(k.id, p_standort, now() + make_interval(mins => v_min));
      return jsonb_build_object('ok', false, 'gesperrt', true, 'fehler',
        'Passwort falsch – das Konto ist jetzt ' ||
        case v_min when 1 then '1 Minute' when 1440 then '24 Stunden' else v_min || ' Minuten' end || ' gesperrt.' || v_mail);
    end if;
    return jsonb_build_object('ok', false, 'fehler',
      'Name oder Passwort falsch (noch ' || (5 - n) || case when 5 - n = 1 then ' Versuch).' else ' Versuche).' end);
  end if;
  if nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;
  update konto set fehlversuche = 0 where id = k.id;

  -- Alte PIN nur noch bis 31.01.2027
  if pin_fehler(k.id, p_pin) is not null and now() >= timestamptz '2027-02-01 00:00 Europe/Berlin' then
    return jsonb_build_object('ok', false, 'fehler',
      'Deine alte PIN gilt seit dem 1. Februar 2027 nicht mehr. Bitte mit dem E-Mail-Code anmelden und dabei ein neues Passwort festlegen ' ||
      'oder beim Werkstatt-Manager einen neuen Einladungscode holen.');
  end if;

  -- Gesamt-Admin auf neuem Gerät: zusätzlich E-Mail-Code
  if admin_zweiter_schritt(k.id, p_geraet_token) then
    return jsonb_build_object('ok', false, 'zweiter_schritt', true, 'konto_id', k.id, 'name', k.name, 'mail', k.email);
  end if;

  if pin_fehler(k.id, p_pin) is not null then
    return jsonb_build_object('ok', false, 'umstieg', true, 'konto_id', k.id, 'name', k.name, 'pin_laenge', pin_laenge(k.id));
  end if;

  if not k.passwort then update konto set passwort = true where id = k.id; end if;
  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  if k.gesamt_admin and not geraet_vertraut(k.id, p_geraet_token) then v_t := geraet_merken(k.id); end if;
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id))
         || case when v_t is not null then jsonb_build_object('geraet_token', v_t) else '{}'::jsonb end;
end $$;

drop function if exists anmelden_umstieg(bigint, text, text, bigint, text, text, boolean);
create or replace function anmelden_umstieg(p_standort bigint, p_pin text, p_neu text, p_konto bigint default null, p_name text default null,
                                            p_geraet text default 'handy', p_bleiben boolean default true, p_geraet_token text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v    jsonb;
  v_k  bigint;
  v_f  text;
  v_s  jsonb;
  v_t  text;
begin
  v := anmelden(p_standort, p_pin, p_konto, p_name, p_geraet, p_bleiben, p_geraet_token);
  if not coalesce((v ->> 'umstieg')::boolean, false) then return v; end if;   -- falsch, gesperrt, zweiter Schritt oder schon gültig
  v_k := (v ->> 'konto_id')::bigint;
  v_f := pin_fehler(v_k, p_neu);
  if v_f is not null then return v || jsonb_build_object('fehler', v_f); end if;
  update konto set pin_hash = crypt(p_neu, gen_salt('bf', 8)), fehlversuche = 0, gesperrt_bis = null where id = v_k;
  delete from sitzung where konto_id = v_k;
  v_s := sitzung_erzeugen(v_k, p_geraet, p_bleiben);
  if exists (select 1 from konto where id = v_k and gesamt_admin) and not geraet_vertraut(v_k, p_geraet_token) then v_t := geraet_merken(v_k); end if;
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(v_k))
         || case when v_t is not null then jsonb_build_object('geraet_token', v_t) else '{}'::jsonb end;
end $$;

-- ---------------------------------------------------------------------
--  Anmelden per E-Mail-Code: hebt eine Sperre auf (sitzung_erzeugen).
--  Gesamt-Admin auf neuem Gerät: zusätzlich das Passwort (p_passwort).
-- ---------------------------------------------------------------------
drop function if exists anmelden_email(text, text, boolean, text);
create or replace function anmelden_email(p_token text, p_geraet text default 'handy', p_bleiben boolean default true, p_pin text default null,
                                          p_geraet_token text default null, p_passwort text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_n  jsonb;
  k    konto;
  v_f  text;
  v_s  jsonb;
  v_t  text;
  v_pw boolean := false;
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
  if admin_zweiter_schritt(k.id, p_geraet_token) then
    v_pw := coalesce(p_passwort, '') <> '' and k.pin_hash is not null and crypt(p_passwort, k.pin_hash) = k.pin_hash;
    if not v_pw then
      if coalesce(p_passwort, '') <> '' then
        update konto set fehlversuche = fehlversuche + 1 where id = k.id;
        return jsonb_build_object('ok', false, 'fehler', 'Passwort falsch.');
      end if;
      return jsonb_build_object('ok', false, 'fehler',
        'Auf einem neuen Gerät meldet sich der Gesamt-Admin mit Passwort und E-Mail-Code an. Bitte zuerst Name und Passwort eingeben. ' ||
        'Passwort vergessen? Auf einem bekannten Gerät mit E-Mail-Code ein neues festlegen, sonst notfall_code im Neon SQL-Editor.');
    end if;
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
  if k.gesamt_admin and not geraet_vertraut(k.id, p_geraet_token) then v_t := geraet_merken(k.id); end if;
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id))
         || case when v_t is not null then jsonb_build_object('geraet_token', v_t) else '{}'::jsonb end;
end $$;

-- ---------------------------------------------------------------------
--  6. Entsperren ohne neues Passwort
-- ---------------------------------------------------------------------
create or replace function konto_entsperren(p_konto bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  k  konto;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  select * into k from konto where id = p_konto;
  if k.id is null then raise exception 'Unbekanntes Konto'; end if;
  if k.gesamt_admin then raise exception 'Den Gesamt-Admin entsperrt der E-Mail-Code (oder notfall_code im Neon SQL-Editor)'; end if;
  if not ist_admin() then perform konto_verwaltbar(p_konto); end if;
  update konto set fehlversuche = 0, gesperrt_bis = null where id = p_konto;
  delete from fehlversuch where art = 'sperre:' || p_konto;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  values (ich_id(), ich_name(), case when ist_admin() then 'admin' else meine_rolle() end, akt_org(), akt_standort(), 'sperre', p_konto::text, 'loeschen',
          jsonb_build_object('gesperrt_bis', k.gesperrt_bis), null, 'lang');
end $$;

-- Konten-Liste: zusätzlich gesperrt_bis
create or replace function konten_liste() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := (select organisation_id from standort where id = v_st);
begin
  return coalesce((
    select jsonb_agg(z order by array_position(array['admin', 'manager', 'trainer', 'geschaeftsstelle', 'sportler'], z ->> 'rolle'),
                                lower(z ->> 'name'))
      from (
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen), 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', k.sportler_id,
                                  'gesperrt', coalesce(k.gesperrt_bis > now(), false),
                                  'gesperrt_bis', case when k.gesperrt_bis > now() then k.gesperrt_bis end,
                                  'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null,
                                  'org_manager', coalesce(m.org_manager, false)) as z
          from konto k
          cross join lateral (select rollen_von(k.id, v_st) as rollen) x
          left join einladung e on e.konto_id = k.id
          left join mitglied m on m.konto_id = k.id and m.organisation_id = v_org
         where not k.gesamt_admin and cardinality(x.rollen) > 0
        union all
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', 'admin', 'rollen', '["admin"]'::jsonb, 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', null, 'gesperrt', coalesce(k.gesperrt_bis > now(), false),
                                  'gesperrt_bis', case when k.gesperrt_bis > now() then k.gesperrt_bis end,
                                  'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'org_manager', false)
          from konto k
          left join einladung e on e.konto_id = k.id
         where k.gesamt_admin
      ) x), '[]'::jsonb);
end $$;

-- Glocke: zusätzlich Sperren der letzten 7 Tage (nur Gesamt-Admin und Werkstatt-Manager)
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

-- Änderungsprotokoll: die neue Spalte passwort nicht mitschreiben (wie pin_hash)
create or replace function protokoll_schreiben()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_alt   jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_neu   jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_z     jsonb := coalesce(v_neu, v_alt);
  v_weg   text[] := array['geaendert_am', 'pin_hash', 'fehlversuche', 'gesperrt_bis', 'zuletzt', 'neu_gesehen', 'logo', 'fuss_logo',
                          'daten', 'vorschau', 'token_hash', 'passwort'];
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
  elsif tg_table_name in ('rad', 'zuordnung', 'leihe', 'leihe_teil', 'fahrerwechsel', 'partnerschaft', 'mitglied', 'konto_rolle', 'konto', 'organisation', 'uebergabe') then v_stufe := 'lang';
  elsif tg_op = 'INSERT' and tg_table_name in ('artikel', 'stueck', 'sportler') then v_stufe := 'lang';
  elsif tg_table_name = 'ticket' and tg_op = 'UPDATE' and (v_neu ->> 'status') = 'erledigt' then v_stufe := 'lang';
  end if;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  values (ich_id(), ich_name(), meine_rolle(), v_org, v_st, tg_table_name, v_obj,
          case tg_op when 'INSERT' then 'anlegen' when 'UPDATE' then 'aendern' else 'loeschen' end,
          nullif(v_vor, '{}'::jsonb), nullif(v_nach, '{}'::jsonb), v_stufe);
  return null;
end $function$;


-- ---------------------------------------------------------------------
--  Rechte: nur gezielt für die App (anonymous), nie für authenticated
-- ---------------------------------------------------------------------
revoke execute on function konto_passwort_merken(), geraet_vertraut(bigint, text), geraet_merken(bigint),
  admin_zweiter_schritt(bigint, text), sperre_merken(bigint, bigint, timestamptz), email_nachweis(text)
  from public, anonymous, authenticated;
revoke execute on function
  anmelden(bigint, text, bigint, text, text, boolean, text),
  anmelden_umstieg(bigint, text, text, bigint, text, text, boolean, text),
  anmelden_email(text, text, boolean, text, text, text),
  konto_entsperren(bigint), konten_liste(), glocke()
  from public, authenticated;
grant execute on function
  anmelden(bigint, text, bigint, text, text, boolean, text),
  anmelden_umstieg(bigint, text, text, bigint, text, text, boolean, text),
  anmelden_email(text, text, boolean, text, text, text),
  konto_entsperren(bigint), konten_liste(), glocke()
  to anonymous;

commit;
