-- =====================================================================
-- Migration 22.25.0 — Vorbau gehört zum Lenker
-- Vorher gelaufen sein muss: migration_22.24.0.sql
--
-- Die Vorbaulänge steht jetzt je Lenker: am montierten TT-Lenker bzw.
-- nummerierten Lenker am Ausrüstungsteil, für den Standard-Lenker
-- (Sprint/Massenstart) am Rad. Sitzposition, „Maße eintragen“ und Suche
-- benutzen denselben Wert. Neu gefasst: masse_speichern, sitzposition_vorbau.
-- Bisher galt der Wert am Rad für den gerade montierten Lenker; er zieht an
-- das Ausrüstungsteil um. Übrige Daten bleiben unverändert.
-- =====================================================================
begin;

create or replace function masse_speichern(p_raeder jsonb, p_vorbauten jsonb default '[]'::jsonb) returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st    bigint := recht_arbeiten();
  v_z     jsonb;
  v_k     text;
  v_v     jsonb;
  v_n     numeric;
  v_mm    numeric;
  v_mk    jsonb;
  v_m     bigint;
  v_codes text[];
  v_code  text;
  v_stk   text;
  v_zahl  integer := 0;
begin
  if jsonb_typeof(coalesce(p_raeder, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_vorbauten, '[]'::jsonb)) <> 'array' then
    raise exception 'Maße: ungültige Angabe';
  end if;

  for v_z in select value from jsonb_array_elements(coalesce(p_raeder, '[]'::jsonb)) loop
    if jsonb_typeof(v_z -> 'werte') is distinct from 'object' then raise exception 'Maße: Werte fehlen'; end if;
    select merkmale into v_mk from rad where id = v_z ->> 'rad' and standort_id = v_st for update;
    if not found then raise exception 'Unbekanntes Rad: %', v_z ->> 'rad'; end if;
    for v_k, v_v in select key, value from jsonb_each(v_z -> 'werte') loop
      if v_k not in ('Vorbau', 'Vorbau TT', 'Kettenblatt', 'Ritzel') then raise exception 'Unbekanntes Maß: %', v_k; end if;
      select id into v_m from merkmal where standort_id is null and name = replace(v_k, ' TT', '');
      if not found then raise exception 'Das Merkmal „%“ fehlt', v_k; end if;
      if jsonb_typeof(v_v) not in ('number', 'null') then raise exception '%, %: bitte eine Zahl', v_z ->> 'rad', v_k; end if;
      v_n := (v_v #>> '{}')::numeric;   -- leer = Angabe entfernen
      if v_n <> trunc(v_n) then raise exception '%, %: bitte eine ganze Zahl', v_z ->> 'rad', v_k; end if;
      if v_k in ('Vorbau', 'Vorbau TT') and v_n not between 20 and 200 then raise exception '%, %: 20–200 mm', v_z ->> 'rad', v_k; end if;
      if v_k = 'Kettenblatt' and v_n not between 20 and 120 then raise exception '%, Kettenblatt: 20–120 Zähne', v_z ->> 'rad'; end if;
      if v_k = 'Ritzel' and v_n not between 9 and 60 then raise exception '%, Ritzel: 9–60 Zähne', v_z ->> 'rad'; end if;
      if v_k in ('Vorbau', 'Vorbau TT') then
        v_stk := (select s.nummer from stueck s join stueck_tag x on x.nummer = s.nummer join tag t on t.id = x.tag_id
                   where s.rad_id = v_z ->> 'rad' and s.standort_id = v_st
                     and lower(btrim(t.name)) = case v_k when 'Vorbau TT' then 'tt-lenker' else 'lenker' end
                   order by s.nummer limit 1);
        if v_stk is null and v_k = 'Vorbau TT' then raise exception '%: kein TT-Lenker montiert', v_z ->> 'rad'; end if;
        if v_stk is not null then
          update stueck set merkmale = merkmale - v_m::text || case when v_n is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_n)) end
           where nummer = v_stk;
          continue;
        end if;
      end if;
      v_mk := v_mk - v_m::text || case when v_n is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_n)) end;
    end loop;
    update rad set merkmale = v_mk where id = v_z ->> 'rad' and standort_id = v_st;
    v_zahl := v_zahl + 1;
  end loop;

  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  for v_z in select value from jsonb_array_elements(coalesce(p_vorbauten, '[]'::jsonb)) loop
    if jsonb_typeof(v_z -> 'mm') is distinct from 'number' or jsonb_typeof(v_z -> 'anzahl') is distinct from 'number' then
      raise exception 'Lose Vorbauten: Länge und Anzahl angeben';
    end if;
    v_mm := (v_z ->> 'mm')::numeric; v_n := (v_z ->> 'anzahl')::numeric;
    if v_mm <> trunc(v_mm) or v_mm not between 20 and 200 then raise exception 'Vorbau: 20–200 mm'; end if;
    if v_n <> trunc(v_n) or v_n not between 0 and 999 then raise exception 'Vorbau % mm: Anzahl 0 bis 999', trunc(v_mm); end if;
    perform pg_advisory_xact_lock(hashtext('nummernvergabe'));   -- zwei Geräte legen nicht beide „Vorbau 80 mm“ an
    select array_agg(code order by code) into v_codes from artikel
     where standort_id = v_st and aktiv and art = 'Stück' and groessen is null and code_buchstabe(code) = 'C'
       and merkmale -> v_m::text = to_jsonb(trunc(v_mm));
    if cardinality(v_codes) > 1 then
      raise exception 'Vorbau % mm: mehrere Artikel (%) – bitte dort einzeln zählen', trunc(v_mm), array_to_string(v_codes, ', ');
    end if;
    v_code := v_codes[1];
    if v_code is null then
      if v_n = 0 then continue; end if;
      if not exists (select 1 from kategorie where standort_id = v_st and buchstabe = 'C') then
        raise exception 'Die Kategorie C (Cockpit & Vorbau) fehlt';
      end if;
      v_code := artikel_anlegen('C', 1, jsonb_build_object('name', 'Vorbau ' || trunc(v_mm) || ' mm', 'merkmale', jsonb_build_object(v_m::text, trunc(v_mm))));
    end if;
    perform inventur(v_code, 'Werkstatt', v_n);
  end loop;
  return v_zahl;
end $$;

-- Vorbau aus der Sitzposition übernehmen, damit es überall dieselbe Länge ist:
-- mit nummeriertem Lenker am Ausrüstungsteil, sonst am Rad (ab 22.25.0; vorher
-- nur am Rad). Leer gespeichert = Angabe weg. Klappt das nicht (z. B. Merkmal
-- gehört nicht zur Kategorie), wird die Sitzposition trotzdem gespeichert.
create or replace function sitzposition_vorbau() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_m bigint;
  v_n jsonb := '{}'::jsonb;
begin
  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  if v_m is null then return null; end if;
  if new.vorbau is not null then v_n := jsonb_build_object(v_m::text, new.vorbau); end if;
  begin
    if new.stueck_nummer is not null then
      update stueck set merkmale = merkmale - v_m::text || v_n
       where nummer = new.stueck_nummer and merkmale is distinct from merkmale - v_m::text || v_n;
    else
      update rad set merkmale = merkmale - v_m::text || v_n
       where id = new.rad_id and merkmale is distinct from merkmale - v_m::text || v_n;
    end if;
  exception when raise_exception then null;
  end;
  return null;
end $$;

-- Vorhandene Angaben umziehen
do $$
declare
  v_m bigint := (select id from merkmal where standort_id is null and name = 'Vorbau');
  r   record;
  v_v integer;
begin
  -- 1. Rad mit montiertem nummerierten Lenker (TT vor Lenker): Angabe ans Teil,
  --    am Rad bleibt die zuletzt gespeicherte Länge des Standard-Lenkers
  for r in select distinct on (s.rad_id) s.rad_id, s.nummer, s.merkmale as smk, d.merkmale -> v_m::text as wert
             from stueck s join stueck_tag x on x.nummer = s.nummer join tag t on t.id = x.tag_id join rad d on d.id = s.rad_id
            where lower(btrim(t.name)) in ('tt-lenker', 'lenker') and d.merkmale ? v_m::text
            order by s.rad_id, (lower(btrim(t.name)) = 'tt-lenker') desc, s.nummer loop
    begin
      if not r.smk ? v_m::text then
        update stueck set merkmale = merkmale || jsonb_build_object(v_m::text, r.wert) where nummer = r.nummer;
      end if;
      v_v := (select p.vorbau from sitzposition p where p.rad_id = r.rad_id and p.stueck_nummer is null order by p.id desc limit 1);
      update rad set merkmale = merkmale - v_m::text || case when v_v is null then '{}'::jsonb else jsonb_build_object(v_m::text, v_v) end where id = r.rad_id;
    exception when raise_exception then null;   -- Merkmal passt nicht zur Kategorie: alles bleibt, wie es war
    end;
  end loop;
  -- 2. Noch ohne Angabe: zuletzt gespeicherte Sitzposition übernehmen
  for r in select distinct on (p.rad_id, p.stueck_nummer) p.rad_id, p.stueck_nummer, p.vorbau from sitzposition p
            order by p.rad_id, p.stueck_nummer, p.id desc loop
    if r.vorbau is null then continue; end if;
    begin
      if r.stueck_nummer is not null then
        update stueck set merkmale = merkmale || jsonb_build_object(v_m::text, r.vorbau) where nummer = r.stueck_nummer and not merkmale ? v_m::text
           and (rad_id is null or rad_id = r.rad_id);
      else
        update rad set merkmale = merkmale || jsonb_build_object(v_m::text, r.vorbau) where id = r.rad_id and not merkmale ? v_m::text;
      end if;
    exception when raise_exception then null;
    end;
  end loop;
end $$;

commit;
