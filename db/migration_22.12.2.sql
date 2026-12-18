-- =====================================================================
-- Migration 22.12.2 — alte Nummern bleiben scanbar
-- Vorher gelaufen sein muss: migration_22.12.0.sql
-- (dazu die Sofortmaßnahme „authenticated“ vom 18.12.2026, die in Test und
-- production schon ausgeführt ist).
--
-- Ab 22.12.2 trägt der QR-Code von Rädern und Einzelstücken die interne ID
-- (uid). Etiketten, die schon hängen, tragen noch die Nummer. Wird eine
-- Nummer geändert („Nummer ändern“, „Nummer anpassen“), merkt sich die
-- Datenbank die alte Nummer jetzt in code_alt, damit das alte Etikett
-- weiter zum richtigen Rad bzw. Teil führt.
-- Nachgetragen werden Nummernänderungen seit 22.0.0 aus dem Protokoll.
-- Vorhandene Daten bleiben unverändert.
-- =====================================================================
begin;

create or replace function code_alt_merken() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- Feldzugriffe getrennt je Tabelle (PL/pgSQL prüft new.id auch bei „and“)
  if tg_table_name = 'rad' then
    if new.id is distinct from old.id then
      insert into code_alt (code, art, uid, organisation_id)
      values (old.id, 'rad', old.uid, old.organisation_id)
      on conflict (code) do update set art = excluded.art, uid = excluded.uid,
                                       organisation_id = excluded.organisation_id, angelegt = now();
    end if;
  elsif new.nummer is distinct from old.nummer then
    insert into code_alt (code, art, uid, organisation_id)
    values (old.nummer, 'stueck', old.uid, old.organisation_id)
    on conflict (code) do update set art = excluded.art, uid = excluded.uid,
                                     organisation_id = excluded.organisation_id, angelegt = now();
  end if;
  return null;
end $$;
revoke execute on function code_alt_merken() from public, anonymous, authenticated;

drop trigger if exists rad_code_alt on rad;
create trigger rad_code_alt after update of id on rad
  for each row execute function code_alt_merken();
drop trigger if exists stueck_code_alt on stueck;
create trigger stueck_code_alt after update of nummer on stueck
  for each row execute function code_alt_merken();

-- Nachtragen: Nummernänderungen seit 22.0.0 stehen im Protokoll (vorher/nachher).
-- Von der jüngsten zur ältesten, damit auch mehrfach geänderte Nummern auf
-- die interne ID des heutigen Rads bzw. Teils zeigen.
do $$
declare
  p       record;
  v_alt   text;
  v_neu   text;
  v_uid   text;
  v_org   bigint;
begin
  for p in select tabelle, vorher, nachher from protokoll
            where aktion = 'aendern' and tabelle in ('rad', 'stueck')
              and ((tabelle = 'rad' and vorher ? 'id') or (tabelle = 'stueck' and vorher ? 'nummer'))
            order by zeit desc, id desc loop
    v_alt := p.vorher ->> case p.tabelle when 'rad' then 'id' else 'nummer' end;
    v_neu := p.nachher ->> case p.tabelle when 'rad' then 'id' else 'nummer' end;
    if v_alt is null or v_neu is null or v_alt = v_neu then continue; end if;
    v_uid := null; v_org := null;
    if p.tabelle = 'rad' then
      select uid, organisation_id into v_uid, v_org from rad where id = v_neu;
    else
      select uid, organisation_id into v_uid, v_org from stueck where nummer = v_neu;
    end if;
    if v_uid is null then
      select uid, organisation_id into v_uid, v_org from code_alt where code = v_neu;
    end if;
    if v_uid is null then continue; end if;
    insert into code_alt (code, art, uid, organisation_id)
    values (v_alt, p.tabelle, v_uid, v_org)
    on conflict (code) do nothing;
  end loop;
end $$;

commit;
