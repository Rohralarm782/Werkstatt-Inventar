-- =====================================================================
--  Werkstatt — Migration auf 21.13.2
--  Ticket-Beschreibung nachträglich ändern
--
--  Vorher muss gelaufen sein: db/migration_21.13.0.sql
--  (21.13.1 hatte keine Migration)
--
--  Einmal komplett im SQL-Editor von Neon ausführen (Run, nicht Explain),
--  danach: Data API → "Refresh schema cache".
--
--  Was passiert:
--  - Die Spalte ticket.problem (Beschreibung) darf über die Data API
--    geändert werden. Wer darf, regelt wie bisher die Regel „aendern“ auf
--    ticket: Gesamt-Admin, Werkstatt-Manager, Trainer/Mechaniker, nur am
--    eigenen Standort und nur bei offenen oder übernommenen Tickets.
--  - Vorhandene Daten bleiben unverändert.
-- =====================================================================

begin;

grant update (problem) on ticket to anonymous;

commit;
