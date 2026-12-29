-- =====================================================================
-- Migration 1.0.7 — Anmelden mit Name oder E-Mail
-- Vorher gelaufen sein muss: migration_22.28.1.sql
-- (22.28.2 bis 1.0.6 hatten keine Migration)
--
-- Neue Funktion anmelden_kennung. Bestehende Funktionen, Rechte und Daten
-- bleiben unverändert; ältere App-Stände laufen damit weiter.
-- =====================================================================
begin;

-- Anmelden mit Name oder E-Mail (ab 1.0.7), ohne vorher Standort oder Konto zu
-- wählen. Der Standort ergibt sich aus dem Konto: der des Geräts (p_standort),
-- wenn das Konto dort eine Rolle hat, sonst der erste nach Namen.
-- p_nur_standort: nur Konten dieses Standorts (weitere Person am Werkstatt-Laptop).
-- p_neu: neues Passwort beim Umstieg von einer alten PIN.
-- Passwort, Sperren und zweiter Schritt prüft weiter anmelden/anmelden_umstieg.
create or replace function anmelden_kennung(p_kennung text, p_pin text, p_standort bigint default null, p_nur_standort boolean default false,
                                            p_geraet text default 'handy', p_bleiben boolean default true, p_geraet_token text default null,
                                            p_neu text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_ken    text := lower(regexp_replace(trim(coalesce(p_kennung, '')), '\s+', ' ', 'g'));
  v_ids    bigint[];     -- passende Konten, die am Geräte-Standort zuerst
  v_sts    bigint[];     -- dazu der Standort, an dem angemeldet wird
  v_hier   boolean[];    -- Konto hat eine Rolle am Geräte-Standort
  v_ok     integer[];    -- davon mit richtigem Passwort (nur bei gleichem Namen)
  v_r      jsonb;
  v_erg    jsonb;
  i        integer;
begin
  if v_ken = '' then return jsonb_build_object('ok', false, 'fehler', 'Bitte Name oder E-Mail eingeben.'); end if;

  select array_agg(x.id order by x.hier desc, x.id), array_agg(x.st order by x.hier desc, x.id), array_agg(x.hier order by x.hier desc, x.id)
    into v_ids, v_sts, v_hier
    from (select k.id, s.st, s.hier
            from konto k
            cross join lateral (
              select st.id as st, st.id is not distinct from p_standort as hier
                from konto_rolle r join standort st on st.id = r.standort_id and st.aktiv
               where r.konto_id = k.id and (not coalesce(p_nur_standort, false) or st.id = p_standort)
               order by 2 desc, st.name limit 1) s
           where k.aktiv
             and case when position('@' in v_ken) > 0 then k.email = v_ken
                      else lower(regexp_replace(trim(k.name), '\s+', ' ', 'g')) = v_ken end
           order by s.hier desc, k.id limit 20) x;
  if v_ids is null then return jsonb_build_object('ok', false, 'fehler', 'Name oder Passwort falsch.'); end if;

  -- Gleicher Name in mehreren Werkstätten: das Passwort entscheidet.
  if cardinality(v_ids) > 1 then
    select array_agg(g.i order by g.i) into v_ok
      from generate_subscripts(v_ids, 1) g(i) join konto k on k.id = v_ids[g.i]
     where k.pin_hash is not null and (k.gesperrt_bis is null or k.gesperrt_bis <= now())
       and crypt(coalesce(p_pin, ''), k.pin_hash) = k.pin_hash;
    if cardinality(v_ok) > 1 then
      return jsonb_build_object('ok', false, 'fehler', 'Den Namen gibt es mehrfach – bitte mit deiner E-Mail anmelden.');
    end if;
  end if;

  if v_ok is null and cardinality(v_ids) > 1 then
    -- Keins passt: Fehlversuch zählt für die Konten am Geräte-Standort, sonst für alle mit dem Namen.
    for i in 1 .. cardinality(v_ids) loop
      continue when v_hier[1] and not v_hier[i];
      v_r := anmelden(v_sts[i], p_pin, v_ids[i], null, p_geraet, p_bleiben, p_geraet_token);
      v_erg := coalesce(v_erg, v_r);
    end loop;
    return v_erg;
  end if;

  i := coalesce(v_ok[1], 1);
  if p_neu is null then
    v_r := anmelden(v_sts[i], p_pin, v_ids[i], null, p_geraet, p_bleiben, p_geraet_token);
  else
    v_r := anmelden_umstieg(v_sts[i], p_pin, p_neu, v_ids[i], null, p_geraet, p_bleiben, p_geraet_token);
  end if;
  return v_r || jsonb_build_object('standort_id', v_sts[i]);
end $$;
revoke execute on function anmelden_kennung(text, text, bigint, boolean, text, boolean, text, text) from public, anonymous, authenticated;
grant execute on function anmelden_kennung(text, text, bigint, boolean, text, boolean, text, text) to anonymous;

commit;
