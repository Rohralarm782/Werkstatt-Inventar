-- =====================================================================
--  Werkstatt — Migration auf 22.7.0
--  Nummern je Merkmalswert, z. B. Kettenblätter je Zähnezahl:
--  SN-KB-56-01, SN-KB-56-02 … und SN-KB-57-01 …
--
--  Vorher muss gelaufen sein: db/migration_22.6.0.sql
--  Neu: Spalten kategorie.nummer_merkmal_id (leer = wie bisher) und
--  vorgabe_kategorie.nummer_merkmal_id, Funktionen
--  nummer_reihe, naechster_code_reihe, naechste_stueck_nummer,
--  stueck_nummer_nachziehen. Geändert: code_buchstabe (erkennt auch
--  SN-KB-56-01), stueck_anlegen (vergibt in der Reihe des Merkmals),
--  standard_kategorien (übernimmt die Einstellung aus der Vorgabe).
--  Neue Vorgaben: Merkmal „Zähnezahl“, Kategorien Kettenblätter (KB) und
--  Ritzel (RZ) an allen Standorten, beide mit Nummer nach Zähnezahl.
--  Vorhandene Daten und Nummern bleiben unverändert.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 17. Nummern je Merkmalswert, z. B. Kettenblätter je Zähnezahl (ab 22.7.0)
-- ---------------------------------------------------------------------
-- Eine Kategorie kann festlegen, dass Einzelstücke ihre Nummer nach einem
-- Merkmal bekommen: SN-KB-56-01, SN-KB-56-02 … und SN-KB-57-01 … Jeder Wert
-- hat seine eigene, fortlaufende Reihe; ein Nachkauf schließt dort an.
-- Leer = wie bisher (SN-KB-101). Setzt der Werkstatt-Manager.
alter table kategorie add column nummer_merkmal_id bigint references merkmal (id) on delete set null;

-- Vorgabe-Kategorien können die Einstellung mitbringen (z. B. Kettenblätter,
-- Ritzel nach Zähnezahl); neue Standorte übernehmen sie, danach entscheidet
-- jeder Standort selbst.
alter table vorgabe_kategorie add column nummer_merkmal_id bigint references merkmal (id) on delete set null;

create or replace function standard_kategorien(p_standort bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into kategorie (standort_id, buchstabe, name, vorgabe, nummer_merkmal_id)
    select p_standort, buchstabe, name, true, nummer_merkmal_id from vorgabe_kategorie
  on conflict do nothing;
$$;

-- Kategorie-Buchstabe aus SN-B-101 → B, ab 22.7.0 auch aus SN-KB-56-01 → KB
create or replace function code_buchstabe(p_code text) returns text
language sql immutable as $$
  select substring(p_code from '^[A-Z]{2,3}-([A-Z]{1,3})-(?:[A-Z0-9]{1,6}-)?[0-9]+$');
$$;

-- Reihe für die Nummer aus den Merkmalen: null, wenn die Kategorie keine
-- Nummer nach Merkmal hat; sonst der Wert in Großbuchstaben ohne Leer- und
-- Sonderzeichen (56 → 56, „53/14“ → 5314), 1 bis 6 Zeichen.
create or replace function nummer_reihe(p_buchstabe text, p_merkmale jsonb) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_mid bigint;
  m     merkmal;
  v_v   jsonb;
  v_t   text;
begin
  select k.nummer_merkmal_id into v_mid from kategorie k
   where k.standort_id = akt_standort() and k.buchstabe = upper(btrim(coalesce(p_buchstabe, '')));
  if v_mid is null then return null; end if;
  select * into m from merkmal where id = v_mid;
  v_v := coalesce(p_merkmale, '{}'::jsonb) -> v_mid::text;
  if v_v is null or jsonb_typeof(v_v) = 'null' then
    raise exception 'Für die Nummer bitte „%“ angeben', m.name;
  end if;
  if m.typ = 'auswahl' then
    select wert into v_t from merkmal_wert where id = (v_v #>> '{}')::bigint and merkmal_id = m.id;
  elsif m.typ = 'janein' then
    raise exception '„%“ (ja/nein) eignet sich nicht für Nummern', m.name;
  else
    v_t := v_v #>> '{}';
  end if;
  v_t := replace(translate(upper(coalesce(v_t, '')), 'ÄÖÜ', 'AOU'), 'ß', 'SS');
  v_t := regexp_replace(v_t, '[^A-Z0-9]', '', 'g');
  if v_t = '' or length(v_t) > 6 then
    raise exception 'Der Wert von „%“ passt nicht in die Nummer (1 bis 6 Buchstaben oder Ziffern)', m.name;
  end if;
  return v_t;
end $$;

-- Nächste Nummer in einer Reihe: <Kürzel>-<Buchstabe>-<Reihe>-<Zahl>, zwei
-- Stellen (ab 100 dreistellig). Höchste vorhandene + 1, Lücken bleiben.
create or replace function naechster_code_reihe(p_buchstabe text, p_reihe text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_k   text := standort_kuerzel();
  v_b   text := upper(btrim(coalesce(p_buchstabe, '')));
  v_p   text;
  v_max integer;
  v_n   integer;
begin
  if v_k is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if v_b !~ '^[A-Z]{1,3}$' then raise exception 'Buchstabe: 1 bis 3 Buchstaben A–Z'; end if;
  if coalesce(p_reihe, '') !~ '^[A-Z0-9]{1,6}$' then raise exception 'Ungültige Reihe: %', p_reihe; end if;
  v_p := v_k || '-' || v_b || '-' || p_reihe || '-';
  select max(substring(c from '-([0-9]+)$')::integer) into v_max
    from (select code as c from artikel union all select nummer from stueck union all select id from rad) x
   where c ~ ('^' || v_p || '[0-9]+$');
  v_n := coalesce(v_max, 0) + 1;
  return v_p || lpad(v_n::text, greatest(2, length(v_n::text)), '0');
end $$;

-- Nächste Nummer für ein neues Einzelstück: mit Nummer nach Merkmal in
-- dessen Reihe, sonst wie bisher (naechster_code). Auch für die Vorschau.
create or replace function naechste_stueck_nummer(p_buchstabe text, p_gruppe integer, p_merkmale jsonb default '{}')
returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_r text := nummer_reihe(p_buchstabe, p_merkmale);
begin
  if v_r is null then return naechster_code(p_buchstabe, p_gruppe); end if;
  return naechster_code_reihe(p_buchstabe, v_r);
end $$;

create or replace function stueck_anlegen(p_buchstabe text, p_gruppe integer, p_daten jsonb)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_nr text;
begin
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  v_nr := naechste_stueck_nummer(p_buchstabe, p_gruppe, coalesce(p_daten -> 'merkmale', '{}'::jsonb));   -- ab 22.7.0
  insert into stueck (nummer, typ, marke, detail, seriennummer, kaufdatum, wert, notiz, standort_id, merkmale, sportler_id)
  values (v_nr,
          p_daten ->> 'typ',
          nullif(p_daten ->> 'marke', ''),
          nullif(p_daten ->> 'detail', ''),
          nullif(p_daten ->> 'seriennummer', ''),
          nullif(p_daten ->> 'kaufdatum', '')::date,
          (p_daten ->> 'wert')::numeric,
          nullif(p_daten ->> 'notiz', ''),
          v_st,
          coalesce(p_daten -> 'merkmale', '{}'::jsonb),
          nullif(p_daten ->> 'sportler_id', '')::bigint);
  insert into stueck_tag (nummer, tag_id)
    select v_nr, t.id from tag t
     where (t.buchstabe = p_buchstabe or t.gruppe <> 'Marke') and t.standort_id = v_st
       and t.id in (select (x #>> '{}')::bigint from jsonb_array_elements(coalesce(p_daten -> 'tags', '[]'::jsonb)) x);
  return v_nr;
end $$;

-- Nummer eines Einzelstücks an sein Merkmal anpassen (z. B. Zähnezahl
-- korrigiert oder Teil von früher): nächste freie Nummer in der passenden
-- Reihe, über nummer_aendern (Rechte und Mitziehen wie dort). Passt die
-- Nummer schon, bleibt sie.
create or replace function stueck_nummer_nachziehen(p_nummer text) returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  s    stueck;
  v_b  text;
  v_r  text;
begin
  select * into s from stueck where nummer = p_nummer and standort_id = v_st;
  if s.nummer is null then raise exception 'Unbekanntes Einzelstück: %', p_nummer; end if;
  v_b := code_buchstabe(s.nummer);
  if v_b is null then raise exception '%: Kategorie nicht aus der Nummer erkennbar – bitte „Nummer ändern“', p_nummer; end if;
  v_r := nummer_reihe(v_b, s.merkmale);
  if v_r is null then raise exception 'Die Kategorie % vergibt keine Nummern nach Merkmal', v_b; end if;
  if s.nummer ~ ('^' || standort_kuerzel() || '-' || v_b || '-' || v_r || '-[0-9]+$') then return s.nummer; end if;
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  return nummer_aendern('stueck', s.nummer, naechster_code_reihe(v_b, v_r));
end $$;

revoke execute on function nummer_reihe(text, jsonb), naechster_code_reihe(text, text) from public, anonymous;
grant execute on function naechste_stueck_nummer(text, integer, jsonb), stueck_nummer_nachziehen(text) to anonymous;


-- Vorgaben für alle Werkstätten (Wunsch Hauke 14.12.2026): Merkmal
-- „Zähnezahl“, Kategorien Kettenblätter (KB) und Ritzel (RZ), beide mit
-- Nummer nach Zähnezahl, an allen vorhandenen Standorten.
insert into merkmal (name, typ, reihenfolge)
  select 'Zähnezahl', 'zahl', 7 where not exists (select 1 from merkmal where standort_id is null and lower(name) = 'zähnezahl');
insert into vorgabe_kategorie (buchstabe, name, nummer_merkmal_id)
  select x.b, x.n, (select id from merkmal where standort_id is null and name = 'Zähnezahl')
    from (values ('KB', 'Kettenblätter'), ('RZ', 'Ritzel')) x(b, n)
  on conflict (buchstabe) do nothing;
insert into merkmal_ziel (merkmal_id, buchstabe, reihenfolge)
  select m.id, x.b, 1 from merkmal m, (values ('KB'), ('RZ')) x(b)
   where m.name = 'Zähnezahl' and m.standort_id is null
  on conflict do nothing;
select set_config('werkstatt.vorgabe', 'ja', true);
insert into kategorie (standort_id, buchstabe, name, vorgabe, nummer_merkmal_id)
  select st.id, v.buchstabe, v.name, true, v.nummer_merkmal_id
    from standort st, vorgabe_kategorie v where v.buchstabe in ('KB', 'RZ')
  on conflict (standort_id, buchstabe) do nothing;
select set_config('werkstatt.vorgabe', '', true);

commit;
