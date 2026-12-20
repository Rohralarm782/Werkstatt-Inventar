-- =====================================================================
-- Migration 22.19.1 — Alte PINs gelten bis 28.02.2027 (statt 31.01.2027)
-- Vorher gelaufen sein muss: migration_22.17.0.sql (22.18.0 und 22.19.0 hatten keine Migration)
--
-- Nur die Funktion anmelden ändert sich (Stichtag und Meldungstext).
-- Keine Tabellen, keine Spalten, Daten bleiben unverändert.
-- =====================================================================
begin;

create or replace function anmelden(p_standort bigint, p_pin text, p_konto bigint default null, p_name text default null,
                                    p_geraet text default 'handy', p_bleiben boolean default true, p_geraet_token text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  k       konto;
  n       integer;
  v_min   integer;
  v_s     jsonb;
  v_mail  text;
  v_t     text;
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
  v_mail := case when k.email is not null and k.email_bestaetigt_am is not null
                 then ' Mit dem E-Mail-Code (Anmeldung › E-Mail) kommst du trotzdem sofort hinein.' else '' end;
  if k.gesperrt_bis is not null and k.gesperrt_bis > now() then
    return jsonb_build_object('ok', false, 'gesperrt', true, 'fehler',
      'Zu viele Fehlversuche – wieder möglich ab '
      || to_char(k.gesperrt_bis at time zone 'Europe/Berlin',
                 case when k.gesperrt_bis > now() + interval '1 hour' then 'DD.MM. HH24:MI' else 'HH24:MI' end)
      || ' Uhr.' || v_mail || ' Der Werkstatt-Manager kann unter Mehr › Team entsperren.');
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
      -- Mit Passwort: ansteigend 1, 5, 15 Minuten. Alte PIN (leicht zu erraten): 15 Minuten, ab der dritten Sperre 24 Stunden.
      v_min := case when k.passwort then (case when n <= 1 then 1 when n = 2 then 5 else 15 end)
                    else (case when n >= 3 then 1440 else 15 end) end;
      update konto set fehlversuche = 0, gesperrt_bis = now() + make_interval(mins => v_min) where id = k.id;
      perform sperre_merken(k.id, p_standort, now() + make_interval(mins => v_min));
      return jsonb_build_object('ok', false, 'gesperrt', true, 'fehler',
        'Passwort falsch – das Konto ist jetzt ' ||
        case v_min when 1 then '1 Minute' when 1440 then '24 Stunden' else v_min || ' Minuten' end || ' gesperrt.' || v_mail);
    end if;
    return jsonb_build_object('ok', false, 'fehler',
      'Name oder Passwort falsch (noch ' || (5 - n) || case when 5 - n = 1 then ' Versuch).' else ' Versuche).' end);
  end if;
  if nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;
  update konto set fehlversuche = 0 where id = k.id;

  -- Alte PIN nur noch bis 28.02.2027 (ab 22.19.1)
  if pin_fehler(k.id, p_pin) is not null and now() >= timestamptz '2027-03-01 00:00 Europe/Berlin' then
    return jsonb_build_object('ok', false, 'fehler',
      'Deine alte PIN gilt seit dem 1. März 2027 nicht mehr. Bitte mit dem E-Mail-Code anmelden und dabei ein neues Passwort festlegen ' ||
      'oder beim Werkstatt-Manager einen neuen Einladungscode holen.');
  end if;

  -- Gesamt-Admin auf neuem Gerät: zusätzlich E-Mail-Code
  if admin_zweiter_schritt(k.id, p_geraet_token) then
    return jsonb_build_object('ok', false, 'zweiter_schritt', true, 'konto_id', k.id, 'name', k.name, 'mail', k.email);
  end if;

  if pin_fehler(k.id, p_pin) is not null then
    return jsonb_build_object('ok', false, 'umstieg', true, 'konto_id', k.id, 'name', k.name, 'pin_laenge', pin_laenge(k.id));
  end if;

  if not k.passwort then update konto set passwort = true where id = k.id; end if;
  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  if k.gesamt_admin and not geraet_vertraut(k.id, p_geraet_token) then v_t := geraet_merken(k.id); end if;
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id))
         || case when v_t is not null then jsonb_build_object('geraet_token', v_t) else '{}'::jsonb end;
end $$;

revoke execute on function anmelden(bigint, text, bigint, text, text, boolean, text) from public, authenticated;
grant execute on function anmelden(bigint, text, bigint, text, text, boolean, text) to anonymous;

commit;
