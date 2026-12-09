-- =====================================================================
--  Werkstatt — Migration auf 22.2.0
--  Fotos an Rädern und Teilen, Übergabeprotokolle.
--
--  Vorher muss gelaufen sein: db/migration_22.1.0.sql
--  Nur neue Datenbankfunktionen, keine neuen Tabellen oder Spalten
--  (medium und uebergabe kamen mit 22.0.0).
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → "Refresh schema cache".
--
--  Danach einmal je Umgebung den Foto-Speicher eintragen (Werte aus
--  Neon › Connect › Storage bzw. Settings › Credentials, Rechte
--  storage:read + storage:write; Bucket „fotos“, privat):
--    select speicher_einrichten('nak_live_…', 'nsk_live_…',
--      'https://<branch>.storage.<…>.aws.neon.tech', 'eu-central-1', 'fotos');
--  Ohne diesen Schritt zeigt die App „Fotos noch nicht eingerichtet“,
--  Übergabeprotokolle funktionieren trotzdem.
--
--  Was passiert:
--  - Bis zu 3 Fotos je Rad bzw. Einzelstück (Werkstatt-Manager,
--    Trainer/Mechaniker). Sehen: Werkstatt, Geschäftsstelle, Sportler bei
--    eigenen Rädern und Teilen.
--  - Übergabeprotokolle (Ausgabe/Rücknahme) mit Zustand, Notiz,
--    mitgegebenen Teilen und bis zu 6 Fotos. Nicht änderbar, nur ergänzbar.
--  - Aufräumen über den Morgenlauf (medien_loeschliste/medien_entfernt).
--  Vorhandene Daten bleiben erhalten.
-- =====================================================================

begin;

-- Die Bilder liegen im privaten Bucket von Neon Object Storage. Die
-- Datenbank prüft, wer was darf, und gibt dafür kurzlebige, selbst
-- signierte Links aus (AWS Signature V4, pgcrypto). Zugangsdaten stehen in
-- app_geheimnis (s3_*), die App kann sie nie lesen.
-- Je Foto zwei Dateien: <schluessel>.jpg (Bild) und <schluessel>_v.jpg (Vorschau).
-- medium.bytes leer = Hochladen noch nicht fertig gemeldet.

-- Einmal je Umgebung im SQL-Editor ausführen (Werte aus Neon › Connect › Storage)
create or replace function speicher_einrichten(p_key text, p_secret text, p_endpoint text,
                                               p_region text default 'eu-central-1', p_bucket text default 'fotos')
returns text
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  if coalesce(p_key, '') = '' or coalesce(p_secret, '') = '' or p_endpoint !~ '^https://[a-z0-9.-]+$' then
    raise exception 'Bitte Schlüssel, geheimen Schlüssel und Endpoint (https://…, ohne / am Ende) angeben';
  end if;
  insert into app_geheimnis (name, wert) values
    ('s3_key', p_key), ('s3_secret', p_secret), ('s3_endpoint', p_endpoint), ('s3_region', p_region), ('s3_bucket', p_bucket)
  on conflict (name) do update set wert = excluded.wert;
  return 'Foto-Speicher eingerichtet: ' || p_endpoint || '/' || p_bucket;
end $$;

create or replace function speicher_bereit() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select count(*) = 5 from app_geheimnis where name in ('s3_key', 's3_secret', 's3_endpoint', 's3_region', 's3_bucket') and wert <> '';
$$;

-- Vorsignierte URL (Query-Signatur, nur Header host signiert, Pfad-Stil).
-- Rein rechnend, damit sie sich mit den Beispielen von AWS prüfen lässt.
create or replace function s3_signieren(p_methode text, p_host text, p_pfad text, p_zeit timestamptz, p_sekunden integer,
                                        p_key text, p_secret text, p_region text) returns text
language plpgsql immutable set search_path = public, extensions, pg_temp as $$
declare
  v_datum  text := to_char(p_zeit at time zone 'UTC', 'YYYYMMDD');
  v_amz    text := to_char(p_zeit at time zone 'UTC', 'YYYYMMDD"T"HH24MISS"Z"');
  v_scope  text := v_datum || '/' || p_region || '/s3/aws4_request';
  v_query  text;
  v_anfr   text;
  v_k      bytea;
begin
  v_query := 'X-Amz-Algorithm=AWS4-HMAC-SHA256'
          || '&X-Amz-Credential=' || replace(p_key || '/' || v_scope, '/', '%2F')
          || '&X-Amz-Date=' || v_amz
          || '&X-Amz-Expires=' || p_sekunden
          || '&X-Amz-SignedHeaders=host';
  v_anfr := p_methode || E'\n' || p_pfad || E'\n' || v_query || E'\n' || 'host:' || p_host || E'\n' || E'\n' || 'host' || E'\n' || 'UNSIGNED-PAYLOAD';
  v_k := hmac(convert_to(v_datum, 'UTF8'), convert_to('AWS4' || p_secret, 'UTF8'), 'sha256');
  v_k := hmac(convert_to(p_region, 'UTF8'), v_k, 'sha256');
  v_k := hmac(convert_to('s3', 'UTF8'), v_k, 'sha256');
  v_k := hmac(convert_to('aws4_request', 'UTF8'), v_k, 'sha256');
  return v_query || '&X-Amz-Signature=' ||
         encode(hmac(convert_to('AWS4-HMAC-SHA256' || E'\n' || v_amz || E'\n' || v_scope || E'\n' ||
                                encode(sha256(convert_to(v_anfr, 'UTF8')), 'hex'), 'UTF8'), v_k, 'sha256'), 'hex');
end $$;

-- Link für eine Datei im Foto-Bucket
create or replace function s3_url(p_methode text, p_datei text, p_sekunden integer) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_ep   text := (select wert from app_geheimnis where name = 's3_endpoint');
  v_host text := regexp_replace(v_ep, '^https://', '');
  v_pfad text := '/' || (select wert from app_geheimnis where name = 's3_bucket') || '/' || p_datei;
begin
  if not speicher_bereit() then raise exception 'Fotos sind in dieser Umgebung noch nicht eingerichtet'; end if;
  if p_datei !~ '^[A-Za-z0-9/_.-]+$' then raise exception 'Ungültiger Dateiname'; end if;
  return v_ep || v_pfad || '?' || s3_signieren(p_methode, v_host, v_pfad, now(), p_sekunden,
           (select wert from app_geheimnis where name = 's3_key'), (select wert from app_geheimnis where name = 's3_secret'),
           (select wert from app_geheimnis where name = 's3_region'));
end $$;

-- Darf die angemeldete Person die Fotos dieses Ziels sehen (bzw. ändern)?
-- p_ziel: 'rad' | 'stueck' | 'uebergabe'. Liefert die Organisation oder null.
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
     where r.id = p_id and r.standort_id = v_st
       and (v_team or rolle_in('geschaeftsstelle')
            or (v_ich is not null and (r.eigentuemer_id = v_ich or exists (
                  select 1 from zuordnung z where z.rad_id = r.id and z.gueltig_bis is null and z.sportler_id = v_ich))));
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

-- Fotos eines Ziels mit Anzeige-Links (1 Stunde)
create or replace function medien(p_ziel text, p_id text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform medium_ziel(p_ziel, p_id, false);
  if not speicher_bereit() then return jsonb_build_object('bereit', false, 'fotos', '[]'::jsonb); end if;
  return jsonb_build_object('bereit', true, 'fotos', coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'angelegt', m.angelegt, 'von', k.name,
                                        'bild', s3_url('GET', m.schluessel || '.jpg', 3600),
                                        'vorschau', s3_url('GET', m.schluessel || '_v.jpg', 3600)) order by m.id)
      from medium m left join konto k on k.id = m.konto_id
     where m.geloescht_am is null and m.bytes is not null
       and case p_ziel when 'rad' then m.rad_id = p_id
                       when 'stueck' then m.stueck_nummer = p_id
                       else m.uebergabe_id = p_id::bigint end), '[]'::jsonb));
end $$;

-- Neues Foto anmelden: gibt zwei Upload-Links (10 Minuten) zurück.
-- An Übergaben nur durch die Person, die sie angelegt hat, am selben Tag.
create or replace function foto_anlegen(p_ziel text, p_id text, p_breite integer default null, p_hoehe integer default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org  bigint := medium_ziel(p_ziel, p_id, true);
  v_id   bigint;
  v_key  text := 'o' || v_org || '/' || replace(gen_random_uuid()::text, '-', '');
begin
  if not speicher_bereit() then raise exception 'Fotos sind in dieser Umgebung noch nicht eingerichtet'; end if;
  if p_ziel = 'uebergabe' and not exists (select 1 from uebergabe where id = p_id::bigint and konto_id = ich_id()
                                                                    and zeit > now() - interval '1 day') then
    raise exception 'Fotos lassen sich nur am selben Tag und nur von der Person ergänzen, die das Protokoll angelegt hat';
  end if;
  -- nie fertig gemeldete Uploads dieser Person räumen, damit sie nicht die Grenze blockieren
  update medium set geloescht_am = now()
   where konto_id = ich_id() and bytes is null and geloescht_am is null and angelegt < now() - interval '15 minutes';
  insert into medium (organisation_id, rad_id, stueck_nummer, uebergabe_id, schluessel, breite, hoehe, konto_id)
  values (v_org, case when p_ziel = 'rad' then p_id end, case when p_ziel = 'stueck' then p_id end,
          case when p_ziel = 'uebergabe' then p_id::bigint end, v_key, p_breite, p_hoehe, ich_id())
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'bild', s3_url('PUT', v_key || '.jpg', 600), 'vorschau', s3_url('PUT', v_key || '_v.jpg', 600));
end $$;

create or replace function foto_fertig(p_id bigint, p_bytes integer) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  update medium set bytes = greatest(1, least(coalesce(p_bytes, 1), 5000000))
   where id = p_id and konto_id = ich_id() and bytes is null and geloescht_am is null;
  if not found then raise exception 'Foto nicht gefunden'; end if;
end $$;

-- Foto löschen (nur markieren; die Dateien entfernt der Morgenlauf).
-- Fotos in Übergabeprotokollen sind Nachweis: nur die anlegende Person am selben Tag.
create or replace function foto_loeschen(p_id bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  m medium;
begin
  select * into m from medium where id = p_id and geloescht_am is null;
  if m.id is null then raise exception 'Foto nicht gefunden'; end if;
  if m.uebergabe_id is not null then
    perform medium_ziel('uebergabe', m.uebergabe_id::text, true);
    if m.konto_id is distinct from ich_id() or m.angelegt < now() - interval '1 day' then
      raise exception 'Fotos im Übergabeprotokoll bleiben als Nachweis erhalten';
    end if;
  else
    perform medium_ziel(case when m.rad_id is not null then 'rad' else 'stueck' end, coalesce(m.rad_id, m.stueck_nummer), true);
  end if;
  update medium set geloescht_am = now() where id = p_id;
end $$;

-- Übergabe festhalten (Ausgabe an den Sportler oder Rücknahme)
create or replace function uebergabe_anlegen(p_art text, p_rad text, p_stueck text, p_zustand text, p_notiz text,
                                             p_teile text[] default '{}') returns bigint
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
  insert into uebergabe (organisation_id, standort_id, art, rad_id, stueck_nummer, sportler_id, zustand, notiz, konto_id)
  values (v_org, v_st, p_art, p_rad, p_stueck, v_sp, p_zustand, v_txt, ich_id())
  returning id into v_id;
  return v_id;
end $$;

-- Gespeicherte Protokolle werden nicht geändert, nur ergänzt
create or replace function uebergabe_ergaenzen(p_id bigint, p_text text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_t  text := nullif(trim(coalesce(p_text, '')), '');
begin
  if v_t is null then raise exception 'Bitte einen Text eingeben'; end if;
  update uebergabe
     set notiz = left(concat_ws(E'\n', notiz, 'Ergänzt ' || to_char(now() at time zone 'Europe/Berlin', 'DD.MM.YYYY') || ' ('
                      || (select name from konto where id = ich_id()) || '): ' || v_t), 4000)
   where id = p_id and standort_id = v_st;
  if not found then raise exception 'Protokoll nicht gefunden'; end if;
end $$;

-- Protokolle eines Rads oder Teils, neueste zuerst, mit Fotos (Werkstatt und Geschäftsstelle)
create or replace function uebergaben(p_rad text, p_stueck text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_ok  boolean := speicher_bereit();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', u.id, 'art', u.art, 'zeit', u.zeit, 'zustand', u.zustand, 'notiz', u.notiz,
             'sportler', s.name, 'von', k.name, 'eigenes', u.konto_id = ich_id() and u.zeit > now() - interval '1 day',
             'fotos', case when v_ok then coalesce((
               select jsonb_agg(jsonb_build_object('id', m.id, 'angelegt', m.angelegt,
                                                   'bild', s3_url('GET', m.schluessel || '.jpg', 3600),
                                                   'vorschau', s3_url('GET', m.schluessel || '_v.jpg', 3600)) order by m.id)
                 from medium m where m.uebergabe_id = u.id and m.geloescht_am is null and m.bytes is not null), '[]'::jsonb)
               else '[]'::jsonb end)
           order by u.zeit desc)
      from (select * from uebergabe
             where standort_id = v_st
               and ((p_rad is not null and rad_id = p_rad) or (p_stueck is not null and stueck_nummer = p_stueck))
             order by zeit desc limit 20) u
      left join sportler s on s.id = u.sportler_id
      left join konto k on k.id = u.konto_id), '[]'::jsonb);
end $$;

-- Aufräumen und Löschliste für den Morgenlauf (läuft mit dem Besitzer der Datenbank)
-- Markiert: nie fertig gemeldete Uploads (1 Tag), Fotos inaktiver Räder bzw.
-- ausgemusterter Teile nach 12 Monaten, Protokollfotos nach 12 Monaten außer
-- denen der jeweils letzten Ausgabe und Rücknahme. Gibt Lösch-Links (15 Min) zurück.
create or replace function medien_loeschliste(p_max integer default 200) returns table (id bigint, bild text, vorschau text)
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  update medium m set geloescht_am = now() where m.geloescht_am is null and m.bytes is null and m.angelegt < now() - interval '1 day';
  update medium m set geloescht_am = now() from rad r
   where m.rad_id = r.id and m.geloescht_am is null and not r.aktiv and r.geaendert_am < now() - interval '12 months';
  update medium m set geloescht_am = now() from stueck s
   where m.stueck_nummer = s.nummer and m.geloescht_am is null and s.ort = 'ausgemustert' and s.geaendert_am < now() - interval '12 months';
  update medium m set geloescht_am = now() from uebergabe u
   where m.uebergabe_id = u.id and m.geloescht_am is null and u.zeit < now() - interval '12 months'
     and u.id <> all (select distinct on (coalesce(x.rad_id, x.stueck_nummer), x.art) x.id from uebergabe x
                       where coalesce(x.rad_id, x.stueck_nummer) = coalesce(u.rad_id, u.stueck_nummer)
                       order by coalesce(x.rad_id, x.stueck_nummer), x.art, x.zeit desc);
  if not speicher_bereit() then return; end if;
  return query
    select m.id, s3_url('DELETE', m.schluessel || '.jpg', 900), s3_url('DELETE', m.schluessel || '_v.jpg', 900)
      from medium m where m.geloescht_am is not null order by m.id limit p_max;
end $$;

-- Nach erfolgreichem Löschen im Bucket: Zeilen entfernen
create or replace function medien_entfernt(p_ids bigint[]) returns integer
language sql volatile security definer set search_path = public, pg_temp as $$
  with d as (delete from medium where id = any (p_ids) and geloescht_am is not null returning 1) select count(*)::integer from d;
$$;

revoke execute on function speicher_einrichten(text, text, text, text, text), speicher_bereit(),
  s3_signieren(text, text, text, timestamptz, integer, text, text, text), s3_url(text, text, integer),
  medium_ziel(text, text, boolean), medien_loeschliste(integer), medien_entfernt(bigint[]) from public, anonymous;
grant execute on function medien(text, text), foto_anlegen(text, text, integer, integer), foto_fertig(bigint, integer),
  foto_loeschen(bigint), uebergabe_anlegen(text, text, text, text, text, text[]), uebergabe_ergaenzen(bigint, text),
  uebergaben(text, text) to anonymous;

commit;
