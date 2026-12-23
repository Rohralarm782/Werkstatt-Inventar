-- =====================================================================
-- Migration 22.24.0 — Teile nach Maß suchen („Vorbau 80“)
-- Vorher gelaufen sein muss: migration_22.22.0.sql
-- (22.23.x hatte keine Migration)
--
-- Neue Vorgabe-Merkmale „Vorbau“ (mm), „Kettenblatt“ und „Ritzel“ an den
-- Rädern, „Vorbau“ auch an Artikeln der Kategorie C. Neue Funktion
-- masse_speichern; neuer Trigger sitzposition_vorbau (Vorbaulänge aus der
-- Sitzposition auch am Rad eintragen). Schon gespeicherte Sitzpositionen
-- werden übernommen. Vorhandene Daten bleiben unverändert. Hat ein Standort
-- schon ein eigenes Merkmal mit einem dieser Namen, geht es in der Vorgabe
-- auf (Angaben ziehen mit).
-- =====================================================================
begin;

-- Maße am Rad für die Suche nach verbauten Teilen (ab 22.24.0); Vorbau auch
-- an Artikeln der Kategorie C (lose Vorbauten)
insert into merkmal (name, typ, einheit, reihenfolge)
  select x.n, 'zahl', x.e, x.r from (values ('Vorbau', 'mm', 8), ('Kettenblatt', null, 9), ('Ritzel', null, 10)) x(n, e, r) where not exists (select 1 from merkmal m where m.standort_id is null and lower(m.name) = lower(x.n))
   order by x.r;
insert into merkmal_ziel (merkmal_id, radtyp_id, reihenfolge)
  select m.id, t.id, m.reihenfolge from merkmal m, radtyp t
   where m.standort_id is null and t.standort_id is null
     and (m.name in ('Vorbau', 'Kettenblatt') or (m.name = 'Ritzel' and t.name = 'Bahn'))
   order by m.reihenfolge, t.reihenfolge
  on conflict do nothing;
insert into merkmal_ziel (merkmal_id, buchstabe, reihenfolge)
  select m.id, 'C', m.reihenfolge from merkmal m where m.standort_id is null and m.name = 'Vorbau'
  on conflict do nothing;

-- ---------------------------------------------------------------------
-- 26. Teile nach Maß: „Vorbau 80“, „Kettenblatt 56“ (ab 22.24.0)
-- ---------------------------------------------------------------------
-- Die Maße stehen als Merkmale am Rad (Vorgaben „Vorbau“, „Kettenblatt“,
-- „Ritzel“); lose Vorbauten sind Artikel der Kategorie C mit dem Merkmal
-- „Vorbau“. Gesucht wird in der App.

-- Mehrere Räder und lose Vorbauten auf einmal eintragen, ganz oder gar nicht.
-- p_raeder:    [{ "rad": "BR-01", "werte": { "Vorbau": 80, "Kettenblatt": null } }]
--              nur geänderte Maße; null entfernt die Angabe.
-- p_vorbauten: [{ "mm": 80, "anzahl": 3 }] gezählt in der Werkstatt; fehlt der
--              Artikel „Vorbau 80 mm“, wird er angelegt. Die Differenz wird
--              wie bei der Inventur gebucht.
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
      if v_k not in ('Vorbau', 'Kettenblatt', 'Ritzel') then raise exception 'Unbekanntes Maß: %', v_k; end if;
      select id into v_m from merkmal where standort_id is null and name = v_k;
      if not found then raise exception 'Das Merkmal „%“ fehlt', v_k; end if;
      if jsonb_typeof(v_v) = 'null' then v_mk := v_mk - v_m::text; continue; end if;
      if jsonb_typeof(v_v) <> 'number' then raise exception '%, %: bitte eine Zahl', v_z ->> 'rad', v_k; end if;
      v_n := (v_v #>> '{}')::numeric;
      if v_n <> trunc(v_n) then raise exception '%, %: bitte eine ganze Zahl', v_z ->> 'rad', v_k; end if;
      if v_k = 'Vorbau' and v_n not between 20 and 200 then raise exception '%, Vorbau: 20–200 mm', v_z ->> 'rad'; end if;
      if v_k = 'Kettenblatt' and v_n not between 20 and 120 then raise exception '%, Kettenblatt: 20–120 Zähne', v_z ->> 'rad'; end if;
      if v_k = 'Ritzel' and v_n not between 9 and 60 then raise exception '%, Ritzel: 9–60 Zähne', v_z ->> 'rad'; end if;
      v_mk := v_mk || jsonb_build_object(v_m::text, trunc(v_n));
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

-- Neuer Vorbau in der Sitzposition → auch am Rad eintragen, damit die Suche
-- ihn findet. Nur für den montierten Lenker (hängt ein TT-Lenker dran, zählt
-- der) und nur, wenn sich die Länge gegenüber der letzten Zeile geändert hat.
-- Klappt das nicht (z. B. Merkmal gehört nicht zum Radtyp), wird die
-- Sitzposition trotzdem gespeichert.
create or replace function sitzposition_vorbau() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_m   bigint;
  v_alt integer;
begin
  if new.vorbau is null then return null; end if;
  if new.art = 'bahn' and exists (select 1 from stueck s join stueck_tag x on x.nummer = s.nummer join tag t on t.id = x.tag_id
                                   where s.rad_id = new.rad_id and lower(btrim(t.name)) = 'tt-lenker') then return null; end if;
  select vorbau into v_alt from sitzposition
   where rad_id = new.rad_id and art = new.art and stueck_nummer is not distinct from new.stueck_nummer and id < new.id
   order by id desc limit 1;
  if v_alt is not distinct from new.vorbau then return null; end if;
  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  if v_m is null then return null; end if;
  begin
    update rad set merkmale = merkmale || jsonb_build_object(v_m::text, new.vorbau) where id = new.rad_id;
  exception when raise_exception then null;
  end;
  return null;
end $$;
create trigger sitzposition_vorbau after insert on sitzposition
  for each row execute function sitzposition_vorbau();

revoke execute on function masse_speichern(jsonb, jsonb), sitzposition_vorbau() from public, anonymous, authenticated;
grant execute on function masse_speichern(jsonb, jsonb) to anonymous;

-- Eigene gleichnamige Merkmale zusammenführen, dann die zuletzt gespeicherte
-- Vorbaulänge des montierten Lenkers an Räder ohne Angabe übernehmen.
do $$
declare
  r   record;
  v_m bigint;
begin
  for r in select id from merkmal where standort_id is null and name in ('Vorbau', 'Kettenblatt', 'Ritzel') loop
    perform vorgabe_zusammenfuehren('merkmal', r.id);
  end loop;
  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  update rad set merkmale = merkmale || jsonb_build_object(v_m::text, z.vorbau)
    from (select distinct on (p.rad_id) p.rad_id, p.vorbau
            from sitzposition p
            left join lateral (select s.nummer from stueck s join stueck_tag x on x.nummer = s.nummer join tag t on t.id = x.tag_id
                                where s.rad_id = p.rad_id and lower(btrim(t.name)) = 'tt-lenker' order by s.nummer limit 1) tt on true
           where p.art = case when tt.nummer is null then 'bahn' else 'tt' end
             and (tt.nummer is null or p.stueck_nummer = tt.nummer)
           order by p.rad_id, p.id desc) z
   where rad.id = z.rad_id and z.vorbau is not null and not rad.merkmale ? v_m::text;
end $$;

commit;
