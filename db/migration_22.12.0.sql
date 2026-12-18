-- =====================================================================
--  Werkstatt — Migration auf 22.12.0
--  Umstieg PIN → Passwort direkt bei der Anmeldung: Es gibt nur noch ein
--  Passwortfeld. Wer dort seine alte PIN (oder ein anderes Geheimnis, das
--  nicht mehr den Regeln entspricht) eingibt, wird nicht gleich
--  angemeldet: anmelden antwortet mit umstieg = true, die App fragt nach
--  einem neuen Passwort, und anmelden_umstieg setzt es und meldet an.
--
--  Vorher muss gelaufen sein: db/migration_22.11.0.sql
--  Neu: Funktion anmelden_umstieg (für die App freigegeben).
--  Geändert: anmelden. Keine Tabellen oder Spalten, keine Daten werden
--  verändert.
--
--  ZUERST AUF DEM NEON-BRANCH „test“ AUSFÜHREN, nie direkt in production.
--  Einmal komplett im SQL-Editor von Neon ausführen, danach:
--  Data API → „Refresh schema cache“.
-- =====================================================================
begin;

create or replace function anmelden(p_standort bigint, p_pin text, p_konto bigint default null, p_name text default null,
                                    p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  k       konto;
  n       integer;
  v_s     jsonb;
begin
  if p_konto is not null then
    select * into k from konto where id = p_konto and aktiv;
  else
    select count(*) into n
      from konto x
     where x.aktiv and lower(trim(x.name)) = lower(trim(coalesce(p_name, '')))
       and exists (select 1 from konto_rolle r where r.konto_id = x.id and r.standort_id = p_standort);
    if n > 1 then
      return jsonb_build_object('ok', false, 'fehler', 'Den Namen gibt es mehrfach – bitte den Werkstatt-Manager fragen.');
    end if;
    select * into k
      from konto x
     where x.aktiv and lower(trim(x.name)) = lower(trim(coalesce(p_name, '')))
       and exists (select 1 from konto_rolle r where r.konto_id = x.id and r.standort_id = p_standort);
  end if;

  if k.id is null
     or not exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = p_standort) then
    return jsonb_build_object('ok', false, 'fehler', 'Name oder Passwort falsch.');
  end if;
  if k.gesperrt_bis is not null and k.gesperrt_bis > now() then
    return jsonb_build_object('ok', false, 'fehler',
      'Zu viele Fehlversuche – wieder möglich ab '
      || to_char(k.gesperrt_bis at time zone 'Europe/Berlin',
                 case when k.gesperrt_bis > now() + interval '1 hour' then 'DD.MM. HH24:MI' else 'HH24:MI' end)
      || ' Uhr. Der Werkstatt-Manager kann mit „neuer Code“ sofort entsperren.');
  end if;
  if k.pin_hash is null then
    return jsonb_build_object('ok', false, 'fehler', 'Noch kein Passwort gesetzt – bitte mit dem Einladungscode anmelden.');
  end if;
  if crypt(coalesce(p_pin, ''), k.pin_hash) <> k.pin_hash then
    update konto set fehlversuche = fehlversuche + 1 where id = k.id returning fehlversuche into n;
    if n >= 5 then
      delete from fehlversuch where zeit < now() - interval '1 day';
      insert into fehlversuch (art) values ('sperre:' || k.id);
      select count(*) into n from fehlversuch where art = 'sperre:' || k.id and zeit > now() - interval '24 hours';
      if n >= 3 then
        update konto set fehlversuche = 0, gesperrt_bis = now() + interval '24 hours' where id = k.id;
        return jsonb_build_object('ok', false, 'fehler',
          'Passwort falsch – das Konto ist jetzt 24 Stunden gesperrt. Der Werkstatt-Manager kann mit „neuer Code“ sofort entsperren.');
      end if;
      update konto set fehlversuche = 0, gesperrt_bis = now() + interval '15 minutes' where id = k.id;
      return jsonb_build_object('ok', false, 'fehler', 'Passwort falsch – das Konto ist jetzt 15 Minuten gesperrt.');
    end if;
    return jsonb_build_object('ok', false, 'fehler',
      'Name oder Passwort falsch (noch ' || (5 - n) || case when 5 - n = 1 then ' Versuch).' else ' Versuche).' end);
  end if;
  if nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;

  -- ab 22.12.0: Richtig, aber nach den heutigen Regeln kein gültiges Passwort
  -- (z. B. alte PIN aus Ziffern) → noch keine Sitzung; die App fragt nach einem
  -- neuen Passwort und meldet dann mit anmelden_umstieg an.
  if pin_fehler(k.id, p_pin) is not null then
    update konto set fehlversuche = 0 where id = k.id;
    return jsonb_build_object('ok', false, 'umstieg', true, 'konto_id', k.id, 'name', k.name, 'pin_laenge', pin_laenge(k.id));
  end if;

  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Umstieg auf ein Passwort (ab 22.12.0): bisheriges Geheimnis (z. B. alte PIN)
-- und neues Passwort in einem Schritt. Prüft wie anmelden (Fehlversuche,
-- Sperre), setzt das neue Passwort, meldet andere Geräte ab und gibt eine
-- Sitzung zurück. Ganz oder gar nicht.
create or replace function anmelden_umstieg(p_standort bigint, p_pin text, p_neu text, p_konto bigint default null,
                                            p_name text default null, p_geraet text default 'handy',
                                            p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v    jsonb;
  v_k  bigint;
  v_f  text;
  v_s  jsonb;
begin
  v := anmelden(p_standort, p_pin, p_konto, p_name, p_geraet, p_bleiben);
  if not coalesce((v ->> 'umstieg')::boolean, false) then return v; end if;   -- falsch, gesperrt oder schon gültig
  v_k := (v ->> 'konto_id')::bigint;
  v_f := pin_fehler(v_k, p_neu);
  if v_f is not null then return v || jsonb_build_object('fehler', v_f); end if;
  update konto set pin_hash = crypt(p_neu, gen_salt('bf', 8)), fehlversuche = 0, gesperrt_bis = null where id = v_k;
  delete from sitzung where konto_id = v_k;
  v_s := sitzung_erzeugen(v_k, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(v_k));
end $$;

revoke execute on function anmelden_umstieg(bigint, text, text, bigint, text, text, boolean) from public;
grant execute on function anmelden_umstieg(bigint, text, text, bigint, text, text, boolean) to anonymous;

commit;
