-- =====================================================================
-- Migration 22.27.0 — Jeder Lenker mit Nummer, Vorbau nur noch am Lenker
-- Vorher gelaufen sein muss: migration_22.25.0.sql
--
-- Das Merkmal „Vorbau“ gibt es nicht mehr am Rad, nur noch an Lenkern und
-- Vorbauten (Kategorie C). Angaben am Rad ziehen an den montierten Lenker um,
-- ohne nummerierten Lenker in die Sitzposition; es geht nichts verloren.
-- Lenker werden am Tag oder am Typ erkannt (neu: lenker_art).
-- masse_speichern legt fehlende Lenker mit Nummer an (neuer Parameter
-- p_lenker). Neu gefasst: sitzposition_speichern, sitzposition_vorbau.
-- =====================================================================
begin;

create or replace function lenker_art(p_nummer text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when t.tt then 'tt' when t.bahn then 'bahn'
              when lower(btrim(s.typ)) ~ '^(tt|zeitfahr)[- ]?(lenker|aufsatz)$' then 'tt'
              when lower(btrim(s.typ)) ~ '^((sprint|massenstart|bahn|renn|standard)[- ]?)?lenker$' then 'bahn' end
    from stueck s
    left join lateral (select bool_or(lower(btrim(g.name)) = 'tt-lenker') tt, bool_or(lower(btrim(g.name)) = 'lenker') bahn
                         from stueck_tag x join tag g on g.id = x.tag_id where x.nummer = s.nummer) t on true
   where s.nummer = p_nummer;
$$;

create or replace function sitzposition_speichern(p_rad text, p_art text, p_stueck text, p_werte jsonb,
                                                  p_jig boolean default false, p_notiz text default null)
returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  v_w    jsonb  := coalesce(p_werte, '{}'::jsonb);
  v_stk  text   := nullif(btrim(coalesce(p_stueck, '')), '');
  v_alt  sitzposition;
  v_neu  sitzposition;
  k      text;
begin
  if jsonb_typeof(v_w) <> 'object' then raise exception 'Werte fehlen'; end if;
  if not exists (select 1 from rad where id = p_rad and standort_id = v_st) then
    raise exception 'Unbekanntes Rad: %', p_rad;
  end if;
  if p_art is null or p_art not in ('bahn', 'tt') then raise exception 'Unbekannte Lenkerart: %', p_art; end if;
  for k in select jsonb_object_keys(v_w) loop
    if k not in ('sattelhoehe', 'sattelversatz', 'lenker_vorne', 'vorbau', 'spacer', 'reichweite', 'erhoehung') then
      raise exception 'Unbekannter Wert: %', k;
    end if;
    if jsonb_typeof(v_w -> k) not in ('number', 'null') then raise exception '%: bitte eine Zahl in mm', k; end if;
  end loop;

  if v_stk is not null then
    if not exists (select 1 from stueck s where s.nummer = v_stk and s.standort_id = v_st and s.rad_id = p_rad) then
      raise exception '% ist nicht an diesem Rad montiert', v_stk;
    end if;
    if lenker_art(v_stk) is distinct from p_art then   -- Tag oder Typ (ab 22.27.0)
      raise exception '% ist kein % (Typ oder Tag am Ausrüstungsteil)', v_stk, case p_art when 'tt' then 'TT-Lenker' else 'Lenker' end;
    end if;
  elsif p_art = 'tt' then
    raise exception 'Zeitfahrwerte nur mit montiertem TT-Lenker (Einzelstück mit Tag „TT-Lenker“)';
  end if;

  v_neu.standort_id   := v_st;
  v_neu.rad_id        := p_rad;
  v_neu.art           := p_art;
  v_neu.stueck_nummer := v_stk;
  v_neu.sattelhoehe   := round((v_w ->> 'sattelhoehe')::numeric);
  v_neu.sattelversatz := round((v_w ->> 'sattelversatz')::numeric);
  v_neu.vorbau        := round((v_w ->> 'vorbau')::numeric);
  if p_art = 'bahn' then
    v_neu.lenker_vorne := round((v_w ->> 'lenker_vorne')::numeric);
  else
    v_neu.spacer     := round((v_w ->> 'spacer')::numeric);
    v_neu.reichweite := round((v_w ->> 'reichweite')::numeric);
    v_neu.erhoehung  := round((v_w ->> 'erhoehung')::numeric);
  end if;
  -- Verständliche Meldungen statt der Tabellenprüfung
  if v_neu.sattelhoehe not between 400 and 1000 then raise exception 'Sattelhöhe SH: 400–1000 mm'; end if;
  if v_neu.sattelversatz not between 0 and 70 then raise exception 'Sattelversatz S: 0–70 mm'; end if;
  if v_neu.lenker_vorne not between 300 and 800 then raise exception 'Lenker vorne L: 300–800 mm'; end if;
  if v_neu.vorbau not between 0 and 200 then raise exception 'Vorbau V: 0–200 mm'; end if;
  if v_neu.spacer not between 0 and 250 then raise exception 'Spacer SP: 0–250 mm'; end if;
  if v_neu.reichweite not between 500 and 1000 then raise exception 'Reichweite E: 500–1000 mm'; end if;
  if v_neu.erhoehung not between -100 and 250 then raise exception 'Erhöhung H: −100–250 mm'; end if;
  v_neu.notiz         := nullif(btrim(coalesce(p_notiz, '')), '');
  v_neu.angelegt_von  := ich_name();

  if coalesce(p_jig, false) then
    select * into v_alt from sitzposition
     where rad_id = p_rad and art = p_art and stueck_nummer is not distinct from v_stk
     order by id desc limit 1;
    if v_alt.jig_am is not null
       and v_alt.lenker_vorne is not distinct from v_neu.lenker_vorne and v_alt.vorbau is not distinct from v_neu.vorbau
       and v_alt.spacer is not distinct from v_neu.spacer and v_alt.reichweite is not distinct from v_neu.reichweite
       and v_alt.erhoehung is not distinct from v_neu.erhoehung then
      v_neu.jig_am := v_alt.jig_am; v_neu.jig_von := v_alt.jig_von;
    else
      v_neu.jig_am := now(); v_neu.jig_von := coalesce(ich_name(), '?');
    end if;
  end if;

  insert into sitzposition (standort_id, rad_id, art, stueck_nummer, sattelhoehe, sattelversatz, lenker_vorne, vorbau,
                            spacer, reichweite, erhoehung, jig_am, jig_von, notiz, angelegt_von)
  values (v_neu.standort_id, v_neu.rad_id, v_neu.art, v_neu.stueck_nummer, v_neu.sattelhoehe, v_neu.sattelversatz,
          v_neu.lenker_vorne, v_neu.vorbau, v_neu.spacer, v_neu.reichweite, v_neu.erhoehung, v_neu.jig_am, v_neu.jig_von,
          v_neu.notiz, v_neu.angelegt_von)
  returning id into v_neu.id;
  return v_neu.id;
end $$;

drop function masse_speichern(jsonb, jsonb);
create or replace function masse_speichern(p_raeder jsonb, p_vorbauten jsonb default '[]'::jsonb, p_lenker jsonb default '[]'::jsonb) returns integer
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
  if jsonb_typeof(coalesce(p_raeder, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_vorbauten, '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p_lenker, '[]'::jsonb)) <> 'array' then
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
      if jsonb_typeof(v_v) not in ('number', 'null') then raise exception '%, %: bitte eine Zahl', v_z ->> 'rad', v_k; end if;
      v_n := (v_v #>> '{}')::numeric;   -- leer = Angabe entfernen
      if v_n <> trunc(v_n) then raise exception '%, %: bitte eine ganze Zahl', v_z ->> 'rad', v_k; end if;
      if v_k = 'Vorbau' and v_n not between 20 and 200 then raise exception '%, Vorbau: 20–200 mm', v_z ->> 'rad'; end if;
      if v_k = 'Kettenblatt' and v_n not between 20 and 120 then raise exception '%, Kettenblatt: 20–120 Zähne', v_z ->> 'rad'; end if;
      if v_k = 'Ritzel' and v_n not between 9 and 60 then raise exception '%, Ritzel: 9–60 Zähne', v_z ->> 'rad'; end if;
      if v_k = 'Vorbau' then
        v_stk := (select nummer from stueck where rad_id = v_z ->> 'rad' and standort_id = v_st and lenker_art(nummer) is not null
                   order by lenker_art(nummer) = 'tt' desc, nummer limit 1);
        if v_stk is not null then
          update stueck set merkmale = merkmale - v_m::text || case when v_n is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_n)) end
           where nummer = v_stk;
        elsif v_n is not null then
          if not exists (select 1 from kategorie where standort_id = v_st and buchstabe = 'C') then raise exception 'Die Kategorie C (Cockpit & Vorbau) fehlt'; end if;
          v_stk := stueck_anlegen('C', 2, jsonb_build_object('merkmale', jsonb_build_object(v_m::text, trunc(v_n)),
                     'typ', (select case typ when 'Bahn' then 'Sprint-Lenker' else 'Lenker' end from rad where id = v_z ->> 'rad')));
          update stueck set rad_id = v_z ->> 'rad', ort = 'am Rad' where nummer = v_stk;
          -- Der bisherige „Standard-Lenker“ der Sitzposition ist dieser Lenker
          update sitzposition set stueck_nummer = v_stk where rad_id = v_z ->> 'rad' and art = 'bahn' and stueck_nummer is null;
        end if;
        continue;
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

  for v_z in select value from jsonb_array_elements(coalesce(p_lenker, '[]'::jsonb)) loop
    if coalesce(jsonb_typeof(v_z -> 'mm'), '') not in ('number', 'null') then raise exception 'Lenker: Vorbau in mm angeben'; end if;
    v_mm := (v_z ->> 'mm')::numeric;
    if v_mm <> trunc(v_mm) or v_mm not between 20 and 200 then raise exception 'Vorbau: 20–200 mm'; end if;
    v_stk := v_z ->> 'nummer';
    if v_stk is null then
      if v_mm is null then raise exception 'Lenker: Vorbau in mm angeben'; end if;
      if not exists (select 1 from kategorie where standort_id = v_st and buchstabe = 'C') then raise exception 'Die Kategorie C (Cockpit & Vorbau) fehlt'; end if;
      perform stueck_anlegen('C', 2, jsonb_build_object('typ', 'Sprint-Lenker', 'merkmale', jsonb_build_object(v_m::text, trunc(v_mm))));
      continue;
    end if;
    if not exists (select 1 from stueck where nummer = v_stk and standort_id = v_st) or lenker_art(v_stk) is null then
      raise exception 'Unbekannter Lenker: %', v_stk;
    end if;
    update stueck set merkmale = merkmale - v_m::text || case when v_mm is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_mm)) end
     where nummer = v_stk;
  end loop;
  return v_zahl;
end $$;

create or replace function sitzposition_vorbau() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_m bigint;
  v_n jsonb := '{}'::jsonb;
begin
  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  if v_m is null or new.stueck_nummer is null then return null; end if;
  if new.vorbau is not null then v_n := jsonb_build_object(v_m::text, new.vorbau); end if;
  begin
    update stueck set merkmale = merkmale - v_m::text || v_n
     where nummer = new.stueck_nummer and merkmale is distinct from merkmale - v_m::text || v_n;
  exception when raise_exception then null;
  end;
  return null;
end $$;

revoke execute on function masse_speichern(jsonb, jsonb, jsonb), sitzposition_vorbau(), lenker_art(text) from public, anonymous, authenticated;
grant execute on function masse_speichern(jsonb, jsonb, jsonb) to anonymous;

do $$
declare
  v_m bigint := (select id from merkmal where standort_id is null and name = 'Vorbau');
  r   record;
  v_a sitzposition;
begin
  -- Montierte normale Lenker, die jetzt am Typ erkannt werden: Einstellungen des „Standard-Lenkers“ gehören zu ihnen
  update sitzposition p set stueck_nummer = z.nummer
    from (select distinct on (rad_id) rad_id, nummer from stueck where rad_id is not null and lenker_art(nummer) = 'bahn' order by rad_id, nummer) z
   where p.rad_id = z.rad_id and p.art = 'bahn' and p.stueck_nummer is null
     and not exists (select 1 from sitzposition q where q.stueck_nummer = z.nummer);
  perform set_config('werkstatt.vorgabe', 'ja', true);   -- keine Prüfung auf Pflichtangaben beim Umzug
  for r in select d.id, d.standort_id, (d.merkmale ->> v_m::text)::numeric::integer as mm,
                  (select s.nummer from stueck s where s.rad_id = d.id and lenker_art(s.nummer) = 'bahn' order by s.nummer limit 1) as stk
             from rad d where d.merkmale ? v_m::text loop
    if r.stk is not null then
      update stueck set merkmale = merkmale || jsonb_build_object(v_m::text, r.mm) where nummer = r.stk and not merkmale ? v_m::text;
    else
      v_a := null;
      select * into v_a from sitzposition where rad_id = r.id and art = 'bahn' and stueck_nummer is null order by id desc limit 1;
      if v_a.vorbau is distinct from r.mm then
        insert into sitzposition (standort_id, rad_id, art, lenker_vorne, vorbau, sattelhoehe, sattelversatz, notiz, angelegt_von)
          select r.standort_id, r.id, 'bahn', v_a.lenker_vorne, r.mm, q.sattelhoehe, q.sattelversatz, 'Vorbau vom Rad übernommen', 'Umstellung'
            from (select 1) e left join lateral (select sattelhoehe, sattelversatz from sitzposition where rad_id = r.id order by id desc limit 1) q on true;
      end if;
    end if;
    update rad set merkmale = merkmale - v_m::text where id = r.id;
  end loop;
  perform set_config('werkstatt.vorgabe', '', true);
  delete from ausblendung where art = 'merkmal_ziel' and objekt_id in (select id from merkmal_ziel where merkmal_id = v_m and radtyp_id is not null);
end $$;
select set_config('werkstatt.vorgabe', 'ja', true);
delete from merkmal_ziel z using merkmal m where m.id = z.merkmal_id and m.standort_id is null and m.name = 'Vorbau' and z.radtyp_id is not null;
select set_config('werkstatt.vorgabe', '', true);

commit;
