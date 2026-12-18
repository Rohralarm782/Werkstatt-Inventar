-- =====================================================================
--  Werkstatt — Migration auf 22.10.0
--  Anmelden mit Passwort: Statt einer PIN aus Ziffern kann jedes Konto
--  auch ein Passwort aus Buchstaben, Zahlen und Sonderzeichen wählen
--  (beim Einladungscode, „PIN ändern“ und „PIN vergessen“ per E-Mail).
--  Passwort: mindestens 8 Zeichen, bei Manager, Geschäftsstelle und
--  Gesamt-Admin mindestens 10, nicht nur Buchstaben. Gespeichert wird es
--  wie die PIN verschlüsselt (bcrypt) in konto.pin_hash; Anmelden,
--  Fehlversuche und Sperre bleiben gleich. Bestehende PINs gelten weiter.
--
--  Vorher muss gelaufen sein: db/migration_22.9.0.sql
--  Geändert: Funktion pin_fehler. Keine Tabellen oder Spalten, keine
--  Daten werden verändert.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- Fehlertext oder null. Ab 22.10.0 PIN (nur Ziffern) oder Passwort
-- (Buchstaben, Zahlen, Sonderzeichen): Passwort mindestens 8 Zeichen,
-- bei Manager, Geschäftsstelle und Gesamt-Admin mindestens 10, und nicht
-- nur aus Buchstaben. Gespeichert wird beides gleich (bcrypt in pin_hash).
create or replace function pin_fehler(p_konto bigint, p_pin text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  n integer := pin_laenge(p_konto);
  m integer := case when pin_laenge(p_konto) >= 6 then 10 else 8 end;
  p text    := coalesce(p_pin, '');
begin
  if p = '' then return 'Bitte eine PIN oder ein Passwort eingeben.'; end if;
  if p ~ '^[0-9]+$' then
    if length(p) < n then return 'Die PIN braucht mindestens ' || n || ' Ziffern.'; end if;
    if length(p) > 12 then return 'Höchstens 12 Ziffern.'; end if;
    if p ~ '^(.)\1*$' then return 'Bitte nicht nur eine Ziffer wiederholen.'; end if;
    if strpos('01234567890123456789', p) > 0 or strpos('98765432109876543210', p) > 0 then
      return 'Bitte keine einfache Zahlenfolge.';
    end if;
    return null;
  end if;
  if length(p) < m then return 'Ein Passwort braucht mindestens ' || m || ' Zeichen.'; end if;
  if octet_length(p) > 72 then return 'Das Passwort ist zu lang (höchstens 72 Zeichen).'; end if;
  if p ~ '^\s' or p ~ '\s$' then return 'Bitte keine Leerzeichen am Anfang oder Ende.'; end if;
  if p ~ '^(.)\1*$' then return 'Bitte nicht nur ein Zeichen wiederholen.'; end if;
  if p !~ '[0-9]' and p !~ '[^[:alpha:]]' then
    return 'Bitte neben Buchstaben auch eine Zahl oder ein Sonderzeichen verwenden.';
  end if;
  return null;
end $$;

commit;
