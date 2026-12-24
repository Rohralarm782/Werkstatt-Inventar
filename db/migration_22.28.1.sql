-- =====================================================================
-- Migration 22.28.1 — Eigene Nummer beim Anlegen, Begriffe in Meldungen
-- Vorher gelaufen sein muss: migration_22.27.0.sql
-- (22.27.1 bis 22.28.0 hatten keine Migration)
--
-- 1. Räder und Ausrüstungsteile mit selbst eingetragener Nummer ließen sich
--    seit 22.0.0 nicht anlegen („Keine Berechtigung“): Die App fügt sie
--    direkt in die Tabelle ein, dabei berechnet die Datenbank die interne ID
--    mit neue_uid(), und dafür fehlte der App das Recht. neue_uid() läuft
--    jetzt mit den Rechten des Besitzers (die Zufallsfunktion von pgcrypto
--    ist für die App gesperrt), liefert nur eine Zufallsnummer und liest
--    keine Daten.
-- 2. Fehlermeldungen: „Ausrüstungsteil“ statt „Einzelstück“ (wie in der App
--    seit 22.19.0) und kein Bezug auf einen Verband.
--    Geändert werden nur diese Texte, Rechte und Abläufe bleiben gleich.
-- Daten werden nicht verändert.
-- =====================================================================
begin;

create or replace function neue_uid() returns text
language sql volatile security definer set search_path = public, extensions, pg_temp as $$
  select upper(encode(gen_random_bytes(5), 'hex'));
$$;
revoke execute on function neue_uid() from public, anonymous, authenticated;
grant execute on function neue_uid() to anonymous;

do $$
declare
  f   record;
  v   text;
  neu text;
begin
  for f in select p.oid from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
              and p.prosrc ~ '(Einzelstück|Vorgabe des Landesverbands)' loop
    v := pg_get_functiondef(f.oid);
    neu := replace(v,   'raise exception ''Unbekanntes Einzelstück:',        'raise exception ''Unbekanntes Ausrüstungsteil:');
    neu := replace(neu, 'Unbekanntes oder ausgemustertes Einzelstück:',      'Unbekanntes oder ausgemustertes Ausrüstungsteil:');
    neu := replace(neu, 'montiertem TT-Lenker (Einzelstück mit Tag',         'montiertem TT-Lenker (Ausrüstungsteil mit Tag');
    neu := replace(neu, 'liegen noch Einzelstücke –',                        'liegen noch Ausrüstungsteile –');
    neu := replace(neu, 'Bitte mindestens ein Rad oder Einzelstück wählen',  'Bitte mindestens ein Rad oder Ausrüstungsteil wählen');
    neu := replace(neu, 'ist eine Vorgabe des Landesverbands –',             'ist eine Vorgabe –');
    if neu <> v then execute neu; end if;
  end loop;
end $$;

commit;
