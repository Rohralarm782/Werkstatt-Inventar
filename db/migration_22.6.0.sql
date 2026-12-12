-- =====================================================================
--  Werkstatt — Migration auf 22.6.0
--  Übergaben mit Teilen, Teile „noch draußen“, Verlauf je Teil.
--
--  Vorher muss gelaufen sein: db/migration_22.5.0.sql
--  Neu: Spalte uebergabe.teile (mitgegebene bzw. zurückbekommene
--  Einzelstücke; vorhandene Protokolle werden aus der Notiz übernommen),
--  Funktionen teile_draussen und stueck_verlauf. Geändert: uebergabe_anlegen,
--  uebergaben (auch Protokolle, in denen das Teil mitgegeben wurde),
--  Änderungsprotokoll (Übergaben 5 Jahre), app_daten (liefert „draussen“).
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

-- ---------------------------------------------------------------------
-- 16. Übergaben mit Teilen, Teile „noch draußen“, Verlauf je Teil (ab 22.6.0)
-- ---------------------------------------------------------------------
-- Mitgegebene bzw. zurückbekommene Einzelstücke stehen jetzt auch als Liste
-- an der Übergabe (vorher nur als Text in der Notiz).
alter table uebergabe add column teile text[] not null default '{}';
create index uebergabe_teile on uebergabe using gin (teile);

-- Vorhandene Protokolle: Teile aus der Notiz („Mitgegeben: …“ bzw. „Zurückbekommen: …“) übernehmen
-- (ohne Eintrag im Änderungsprotokoll)
alter table uebergabe disable trigger uebergabe_protokoll;
update uebergabe u set teile = x.t
  from (select u2.id, array_agg(s.nummer order by s.nummer) as t
          from uebergabe u2
          join stueck s on s.standort_id = u2.standort_id
         where u2.notiz ~ '(Mitgegeben|Zurückbekommen): '
           and position(s.nummer || ' ' in substring(u2.notiz from '(?:Mitgegeben|Zurückbekommen): [^\n]*')) > 0
         group by u2.id) x
 where x.id = u.id;
alter table uebergabe enable trigger uebergabe_protokoll;

-- Teile, die laut Übergabe noch draußen sind: das letzte Protokoll, in dem das
-- Teil vorkommt (selbst oder als mitgegebenes Teil), ist eine Ausgabe.
create or replace function teile_draussen() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('nummer', y.nummer, 'uebergabe_id', y.id, 'seit', y.zeit, 'rad_id', y.rad_id,
                                               'sportler_id', y.sportler_id, 'sportler', sp.name, 'partner', o.kuerzel)
                            order by y.nummer), '[]'::jsonb)
    from (select distinct on (t.nummer) t.nummer, u.id, u.zeit, u.art, u.rad_id, u.sportler_id, u.leihe_id
            from uebergabe u
            cross join lateral (select u.stueck_nummer as nummer where u.stueck_nummer is not null
                                union select unnest(u.teile)) t
           where u.standort_id = akt_standort()
           order by t.nummer, u.zeit desc, u.id desc) y
    join stueck s on s.nummer = y.nummer and s.ort <> 'ausgemustert'
    left join sportler sp on sp.id = y.sportler_id
    left join leihe l on l.id = y.leihe_id
    left join organisation o on o.id = l.entleiher_org
   where y.art = 'ausgabe' and rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle');
$$;

-- Verlauf eines Einzelstücks: Änderungen (Ort, Rad, Zustand, Zuordnung …) und Tickets
create or replace function stueck_verlauf(p_nummer text) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
begin
  if not exists (select 1 from stueck where nummer = p_nummer and standort_id = v_st) then raise exception 'Unbekanntes Teil'; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'zeit' desc) from (
    select jsonb_build_object('art', 'aenderung', 'zeit', p.zeit, 'wer', p.konto_name, 'aktion', p.aktion,
                              'vorher', p.vorher, 'nachher', p.nachher) as x
      from (select * from protokoll where tabelle = 'stueck' and objekt = p_nummer
             order by zeit desc limit 40) p
    union all
    select jsonb_build_object('art', 'ticket', 'zeit', coalesce(t.erledigt_am, t.storniert_am, t.angelegt), 'id', t.id,
                              'problem', t.problem, 'status', t.status, 'wer', coalesce(t.erledigt_von, t.angelegt_von))
      from ticket t join ticket_stueck ts on ts.ticket_id = t.id
     where ts.nummer = p_nummer and t.standort_id = v_st
  ) z), '[]'::jsonb);
end $$;

create or replace function uebergabe_anlegen(p_art text, p_rad text, p_stueck text, p_zustand text, p_notiz text,
                                             p_teile text[] default '{}', p_leihe bigint default null) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  v_org  bigint := (select organisation_id from standort where id = v_st);
  v_sp   bigint;
  v_txt  text := nullif(trim(coalesce(p_notiz, '')), '');
  v_id   bigint;
begin
  if p_art not in ('ausgabe', 'rueckgabe') then raise exception 'Unbekannte Art'; end if;
  if coalesce(p_zustand, '') not in ('ok', 'maengel', 'schaden') then raise exception 'Bitte den Zustand wählen'; end if;
  if (p_rad is null) = (p_stueck is null) then raise exception 'Bitte genau ein Rad oder Teil angeben'; end if;
  if p_leihe is not null and not exists (select 1 from leihe l join leihe_teil t on t.leihe_id = l.id
                                          where l.id = p_leihe and l.eigentuemer_org = v_org and t.rad_id = p_rad) then
    raise exception 'Das Rad gehört nicht zu dieser Leihe';
  end if;
  if p_rad is not null then
    if not exists (select 1 from rad where id = p_rad and standort_id = v_st) then raise exception 'Unbekanntes Rad'; end if;
    select sportler_id into v_sp from zuordnung where rad_id = p_rad and gueltig_bis is null;
  else
    if not exists (select 1 from stueck where nummer = p_stueck and standort_id = v_st) then raise exception 'Unbekanntes Teil'; end if;
    select coalesce(s.sportler_id, z.sportler_id) into v_sp
      from stueck s left join zuordnung z on z.rad_id = s.rad_id and z.gueltig_bis is null where s.nummer = p_stueck;
  end if;
  -- Rücknahme (ab 22.6.0): zurück gibt, wer es bei der letzten Ausgabe bekommen hat
  if p_art = 'rueckgabe' then
    v_sp := coalesce((select u.sportler_id from uebergabe u
                       where u.standort_id = v_st and u.art = 'ausgabe'
                         and ((p_rad is not null and u.rad_id = p_rad)
                              or (p_stueck is not null and (u.stueck_nummer = p_stueck or p_stueck = any (u.teile))))
                       order by u.zeit desc, u.id desc limit 1), v_sp);
  end if;
  if array_length(p_teile, 1) > 0 then
    v_txt := concat_ws(E'\n', v_txt, case p_art when 'ausgabe' then 'Mitgegeben: ' else 'Zurückbekommen: ' end || (
      select string_agg(s.nummer || ' ' || s.typ || coalesce(' · ' || s.marke, ''), ', ' order by s.nummer)
        from stueck s where s.nummer = any (p_teile) and s.standort_id = v_st));
  end if;
  if length(v_txt) > 2000 then raise exception 'Notiz zu lang (höchstens 2000 Zeichen)'; end if;
  insert into uebergabe (organisation_id, standort_id, art, rad_id, stueck_nummer, leihe_id, sportler_id, zustand, notiz, konto_id, teile)
  values (v_org, v_st, p_art, p_rad, p_stueck, p_leihe, v_sp, p_zustand, v_txt, ich_id(),
          coalesce((select array_agg(s.nummer order by s.nummer) from stueck s
                     where s.nummer = any (p_teile) and s.standort_id = v_st and s.nummer is distinct from p_stueck), '{}'))
  returning id into v_id;
  return v_id;
end $$;

create or replace function uebergaben(p_rad text, p_stueck text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_ok  boolean := speicher_bereit();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', u.id, 'art', u.art, 'zeit', u.zeit, 'zustand', u.zustand, 'notiz', u.notiz, 'leihe_id', u.leihe_id, 'rad_id', u.rad_id, 'stueck_nummer', u.stueck_nummer, 'teile', to_jsonb(u.teile),
             'sportler', s.name, 'von', k.name, 'eigenes', u.konto_id = ich_id() and u.zeit > now() - interval '1 day',
             'fotos', case when v_ok then coalesce((
               select jsonb_agg(jsonb_build_object('id', m.id, 'angelegt', m.angelegt,
                                                   'bild', s3_url('GET', m.schluessel || '.jpg', 3600),
                                                   'vorschau', s3_url('GET', m.schluessel || '_v.jpg', 3600)) order by m.id)
                 from medium m where m.uebergabe_id = u.id and m.geloescht_am is null and m.bytes is not null), '[]'::jsonb)
               else '[]'::jsonb end)
           order by u.zeit desc)
      from (select * from uebergabe x
             where (x.standort_id = v_st
                    or (x.leihe_id is not null and exists (select 1 from leihe l where l.id = x.leihe_id and l.entleiher_org = akt_org())))
               and ((p_rad is not null and x.rad_id = p_rad)
                    or (p_stueck is not null and (x.stueck_nummer = p_stueck or p_stueck = any (x.teile))))
             order by x.zeit desc limit 20) u
      left join sportler s on s.id = u.sportler_id
      left join konto k on k.id = u.konto_id), '[]'::jsonb);
end $$;

create or replace function protokoll_schreiben() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_alt   jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_neu   jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_z     jsonb := coalesce(v_neu, v_alt);
  v_weg   text[] := array['geaendert_am', 'pin_hash', 'fehlversuche', 'gesperrt_bis', 'zuletzt', 'neu_gesehen', 'logo', 'fuss_logo',
                          'daten', 'vorschau', 'token_hash'];
  v_vor   jsonb := '{}';
  v_nach  jsonb := '{}';
  k       text;
  v_org   bigint;
  v_st    bigint;
  v_stufe text := 'alltag';
  v_obj   text;
begin
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(v_neu) loop
      if k <> all (v_weg) and (v_alt -> k) is distinct from (v_neu -> k) then
        v_vor := v_vor || jsonb_build_object(k, v_alt -> k);
        v_nach := v_nach || jsonb_build_object(k, v_neu -> k);
      end if;
    end loop;
    if v_nach = '{}'::jsonb then return null; end if;
  else
    v_vor := case when tg_op = 'DELETE' then v_alt - v_weg end;
    v_nach := case when tg_op = 'INSERT' then v_neu - v_weg end;
  end if;
  v_st := coalesce(case when v_z ? 'standort_id' then (v_z ->> 'standort_id')::bigint end, akt_standort());
  v_org := coalesce(case when v_z ? 'organisation_id' then (v_z ->> 'organisation_id')::bigint end,
                    case when v_z ? 'eigentuemer_org' then (v_z ->> 'eigentuemer_org')::bigint end,
                    (select organisation_id from standort where id = v_st));
  v_obj := coalesce(v_z ->> 'id', v_z ->> 'code', v_z ->> 'nummer',
                    case when tg_table_name in ('konto_rolle', 'mitglied') then v_z ->> 'konto_id' end);
  if tg_table_name = 'rechnung' then v_stufe := 'rechnung';
  elsif tg_table_name in ('rad', 'zuordnung', 'leihe', 'leihe_teil', 'fahrerwechsel', 'partnerschaft', 'mitglied', 'konto_rolle', 'konto', 'organisation', 'uebergabe') then v_stufe := 'lang';
  elsif tg_op = 'INSERT' and tg_table_name in ('artikel', 'stueck', 'sportler') then v_stufe := 'lang';
  elsif tg_table_name = 'ticket' and tg_op = 'UPDATE' and (v_neu ->> 'status') = 'erledigt' then v_stufe := 'lang';
  end if;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  values (ich_id(), ich_name(), meine_rolle(), v_org, v_st, tg_table_name, v_obj,
          case tg_op when 'INSERT' then 'anlegen' when 'UPDATE' then 'aendern' else 'loeschen' end,
          nullif(v_vor, '{}'::jsonb), nullif(v_nach, '{}'::jsonb), v_stufe);
  return null;
end $$;

create or replace function app_daten() returns jsonb
language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  v_ich  jsonb := ich();
  v_t    bigint[];
  v_a    jsonb;
  v_b    jsonb;
begin
  if v_ich is null or coalesce(v_ich ->> 'rolle', '') not in ('manager', 'trainer', 'geschaeftsstelle') then
    return jsonb_build_object('ich', v_ich, 'daten', null);
  end if;
  select coalesce(array_agg(t.id), '{}') into v_t from ticket t where t.status in ('offen', 'angenommen');
  v_a := jsonb_build_object(
    'bestand',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.code), '[]') from v_bestand x),
    'artikel',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.code), '[]') from artikel x),
    'raeder',       (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from v_rad x),
    'sportler',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.name), '[]') from sportler x),
    'stueck',       (select coalesce(jsonb_agg(to_jsonb(x) order by x.nummer), '[]') from stueck x),
    'tickets',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from ticket x where x.id = any (v_t)),
    'positionen',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from ticket_position x
                      where x.ticket_id = any (v_t) and x.status <> 'storniert'),
    'ticket_stueck',(select coalesce(jsonb_agg(to_jsonb(x)), '[]') from ticket_stueck x where x.ticket_id = any (v_t)),
    'koffer',       (select coalesce(jsonb_agg(to_jsonb(x) order by x.ort, x.code), '[]') from v_koffer x),
    'termine',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.datum), '[]') from termin x
                      where x.datum >= (now() at time zone 'Europe/Berlin')::date),
    'standort',     (select coalesce(jsonb_agg(jsonb_build_object(
                       'id', x.id, 'name', x.name, 'kuerzel', x.kuerzel, 'aktiv', x.aktiv, 'rg_empfaenger', x.rg_empfaenger,
                       'rg_absender', x.rg_absender, 'rg_kopf', x.rg_kopf, 'rg_fuss', x.rg_fuss, 'rg_text', x.rg_text,
                       'iban', x.iban, 'bic', x.bic, 'bank', x.bank, 'zahlungsziel_tage', x.zahlungsziel_tage,
                       'rad_vorlage', x.rad_vorlage, 'rad_stellen', x.rad_stellen)), '[]') from standort x),
    'rechnungen',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc), '[]')
                       from (select * from rechnung order by id desc limit 100) x),
    'offene_posten',(select coalesce(jsonb_agg(to_jsonb(x) order by x.zeit), '[]') from v_offene_posten x),
    'zaehlung',     (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from zaehlung x),
    'bestellungen', (select coalesce(jsonb_agg(to_jsonb(x) order by x.bestellt_am), '[]') from bestellung x where x.erhalten_am is null)
  );
  v_b := jsonb_build_object(
    'draussen',     teile_draussen(),   -- ab 22.6.0: Teile, die laut Übergabe noch bei jemandem sind
    'tags',         (select coalesce(jsonb_agg(to_jsonb(x) order by x.buchstabe, x.sortierung, x.name), '[]') from tag x),
    'artikel_tag',  (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from artikel_tag x),
    'stueck_tag',   (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from stueck_tag x),
    'kategorien',   (select coalesce(jsonb_agg(to_jsonb(x) order by x.buchstabe), '[]') from kategorie x),
    'lagerorte',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from lagerort x),
    'bestand_ort',  (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from v_bestand_ort x),
    'bestand_groesse', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from v_bestand_groesse x),
    'ausgeliehen',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.seit desc), '[]') from v_ausgeliehen x),
    'personen',     case when rolle_in('manager', 'trainer') then werkstatt_personen() end,
    'radtypen',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from radtyp x),
    'gruppen',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from tag_gruppe x),
    'merkmale',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name), '[]') from merkmal x),
    'werte',        (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.id), '[]') from merkmal_wert x),
    'ziele',        (select coalesce(jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.id), '[]') from merkmal_ziel x),
    'pflicht',      (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from merkmal_pflicht x),
    'aus',          (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from ausblendung x),
    'sitzpos',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.rad_id, x.id), '[]') from v_sitzposition x)
  );
  return jsonb_build_object('ich', v_ich, 'daten', v_a || v_b);
end $$;

grant execute on function teile_draussen(), stueck_verlauf(text) to anonymous;

commit;
