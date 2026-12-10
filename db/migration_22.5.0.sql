-- =====================================================================
--  Werkstatt — Migration auf 22.5.0
--  Rechenzeit im Blick, Spendenhinweis.
--
--  Vorher muss gelaufen sein: db/migration_22.4.0.sql
--  Keine neuen Tabellen oder Spalten. Neu: Verbrauch eintragen (Morgenlauf),
--  auswerten (verbrauch_stand), für die App (verbrauch); konto_info liefert
--  spenden_hinweis mit.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 15. Rechenzeit und Spendenhinweis (ab 22.5.0)
-- ---------------------------------------------------------------------
-- Der Morgenlauf (tools/push-morgen.js) holt einmal am Tag den Verbrauch des
-- Neon-Projekts über die Neon-API und trägt ihn hier ein. Gespeichert als
-- JSON in app_geheimnis (Name 'verbrauch'), die App liest ihn nur über
-- verbrauch() bzw. konto_info().
create or replace function verbrauch_faellig() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select (wert::jsonb ->> 'gemessen')::timestamptz < now() - interval '20 hours'
                     from app_geheimnis where name = 'verbrauch'), true);
$$;

-- p: {compute_s, active_s, transfer_bytes, periode_start, periode_ende, limit_cu_h}
create or replace function verbrauch_eintragen(p jsonb) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into app_geheimnis (name, wert)
  values ('verbrauch', (p || jsonb_build_object('gemessen', now(), 'db_bytes', pg_database_size(current_database())))::text)
  on conflict (name) do update set wert = excluded.wert;
$$;

-- Ausgewerteter Stand: Prozent der Monats-Rechenzeit, Hochrechnung aufs
-- Monatsende (ab 20 % des Monats), Hinweis ab 60 % (Stand oder Hochrechnung).
create or replace function verbrauch_stand() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v      jsonb := (select wert::jsonb from app_geheimnis where name = 'verbrauch');
  v_h    numeric;
  v_lim  numeric;
  v_anf  timestamptz;
  v_end  timestamptz;
  v_gem  timestamptz;
  v_ant  numeric;
  v_p    numeric;
  v_hr   numeric;
begin
  if v is null then return null; end if;
  v_h   := coalesce((v ->> 'compute_s')::numeric, 0) / 3600;
  v_lim := coalesce(nullif((v ->> 'limit_cu_h')::numeric, 0), 100);
  v_anf := (v ->> 'periode_start')::timestamptz;
  v_end := (v ->> 'periode_ende')::timestamptz;
  v_gem := (v ->> 'gemessen')::timestamptz;
  v_p   := round(v_h / v_lim * 100, 1);
  if v_anf is not null and v_end > v_anf then
    v_ant := extract(epoch from (v_gem - v_anf)) / extract(epoch from (v_end - v_anf));
    if v_ant >= 0.2 then v_hr := round(v_p / v_ant, 0); end if;
  end if;
  return jsonb_build_object(
    'cu_h', round(v_h, 1), 'limit_cu_h', v_lim, 'prozent', v_p, 'hochrechnung', v_hr,
    'aktiv_h', round(coalesce((v ->> 'active_s')::numeric, 0) / 3600, 1),
    'transfer_gb', round(coalesce((v ->> 'transfer_bytes')::numeric, 0) / 1e9, 2), 'transfer_limit_gb', 5,
    'db_mb', round(coalesce((v ->> 'db_bytes')::numeric, 0) / 1048576, 0), 'db_limit_mb', 1024,
    'periode_start', v_anf, 'periode_ende', v_end, 'gemessen', v_gem,
    'hinweis', coalesce(v_end > now(), false) and greatest(v_p, coalesce(v_hr, 0)) >= 60);
end $$;

-- Für die App: Gesamt-Admin alles samt Aktivität je Organisation (30 Tage,
-- als grober Anteil an der Last); Werkstatt-Manager nur, ob der Hinweis gilt.
create or replace function verbrauch() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v jsonb := verbrauch_stand();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then
    return jsonb_build_object('hinweis', coalesce((v ->> 'hinweis')::boolean, false), 'prozent', v -> 'prozent');
  end if;
  return coalesce(v, '{}'::jsonb) || jsonb_build_object('orgs', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'kuerzel', x.kuerzel, 'tickets', x.t, 'buchungen', x.b,
                                        'anteil', case when x.summe > 0 then round(100.0 * (x.t + x.b) / x.summe, 0) else 0 end)
                     order by x.t + x.b desc)
      from (select y.*, sum(y.t + y.b) over () as summe
              from (select o.name, o.kuerzel,
                           (select count(*) from ticket t join standort st on st.id = t.standort_id
                             where st.organisation_id = o.id and t.angelegt > now() - interval '30 days') as t,
                           (select count(*) from buchung b join standort st on st.id = b.standort_id
                             where st.organisation_id = o.id and b.zeit > now() - interval '30 days') as b
                      from organisation o where o.status <> 'gesperrt') y) x), '[]'::jsonb));
end $$;

-- Was die App über ein Konto wissen muss (ab 22.5.0 mit Spendenhinweis)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           -- Gesamt-Admin: Werkstätten im Probebetrieb (alle bzw. bald nur lesen)
           'orgs_offen', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe') end,
           'orgs_eilig', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe' and angelegt < now() - interval '23 days') end,
           -- ab 22.5.0: Monats-Rechenzeit ab 60 % → Spendenhinweis (die App zeigt ihn nur Managern)
           'spenden_hinweis', coalesce((verbrauch_stand() ->> 'hinweis')::boolean, false),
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

revoke execute on function verbrauch_faellig(), verbrauch_eintragen(jsonb), verbrauch_stand() from public, anonymous;
grant execute on function verbrauch() to anonymous;

commit;
