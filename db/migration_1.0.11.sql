-- =====================================================================
-- Migration 1.0.11 — Häufige Arbeitsschritte vorschlagen
-- Vorher gelaufen sein muss: migration_1.0.7.sql
-- (1.0.8 bis 1.0.10 hatten keine Migration)
--
-- Neue Funktion haeufige_schritte. Bestehende Funktionen, Rechte und Daten
-- bleiben unverändert; ältere App-Stände laufen damit weiter.
-- =====================================================================
begin;

-- Häufige Arbeitsschritte ohne Material (ab 1.0.11): Vorschläge fürs Ticket, der häufigste zuerst.
-- Gezählt wird über alle Standorte, Groß-/Kleinschreibung und doppelte Leerzeichen sind egal;
-- wieder entfernte Schritte zählen nicht. Vorgeschlagen wird erst ab 10 Eingaben.
-- Schutz zwischen Werkstätten: Was nur eine fremde Werkstatt eingibt, erscheint hier nicht
-- (es könnten Namen darin stehen), und fremde Werkstätten zählen erst nach ihrer Freigabe.
create or replace function haeufige_schritte() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(z.text order by z.anzahl desc, z.text), '[]'::jsonb)
    from (select mode() within group (order by x.text) as text, count(*) as anzahl
            from (select regexp_replace(trim(p.titel), '\s+', ' ', 'g') as text, st.organisation_id as org
                    from ticket_position p
                    join ticket t on t.id = p.ticket_id
                    join standort st on st.id = t.standort_id
                    join organisation o on o.id = st.organisation_id
                   where p.code is null and p.status <> 'storniert' and length(p.titel) <= 80
                     and (o.status = 'aktiv' or o.id = akt_org())) x
           where rolle_in('manager', 'trainer')
           group by lower(x.text)
          having count(*) >= 10 and (bool_or(x.org = akt_org()) or count(distinct x.org) >= 2)
           order by count(*) desc, 1
           limit 30) z;
$$;
revoke execute on function haeufige_schritte() from public, anonymous, authenticated;
grant execute on function haeufige_schritte() to anonymous;

commit;
