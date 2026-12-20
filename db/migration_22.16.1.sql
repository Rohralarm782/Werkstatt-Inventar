-- =====================================================================
-- Migration 22.16.1 — E-Mail-Nachweis: vorab angelegte Neon-Auth-Konten abwehren
-- Vorher gelaufen sein muss: migration_22.16.0.sql
--
-- Nur die Funktion email_nachweis ändert sich. Keine Tabellen, keine Spalten.
-- Hat der Neon-Auth-Nutzer ein Passwort (die App setzt dort nie eins), wird
-- das Passwort entfernt, alle seine Neon-Auth-Sitzungen werden beendet und
-- der Nachweis einmal abgelehnt. Der nächste E-Mail-Code funktioniert.
-- =====================================================================
begin;

create or replace function email_nachweis(p_token text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_mail  text;
  v_uid   text;
  v_pw    boolean;
begin
  if coalesce(p_token, '') = '' or to_regclass('neon_auth.session') is null then return null; end if;
  execute 'select lower(trim(u.email)), u.id::text,
                  exists (select 1 from neon_auth.account a where a."userId" = u.id and a.password is not null)
             from neon_auth.session s join neon_auth."user" u on u.id = s."userId"
            where s.token = $1 and s."expiresAt" > now() and s."createdAt" > now() - interval ''15 minutes''
              and u."emailVerified" is true'
     into v_mail, v_uid, v_pw using p_token;
  if v_mail is null then return null; end if;
  if v_pw then
    -- Die App nutzt bei Neon Auth nie ein Passwort. Ein Passwort heißt: Jemand hat
    -- sich mit dieser Adresse registriert, bevor sie bestätigt war, und könnte sich
    -- nach der Bestätigung damit anmelden. Passwort entfernen, alle Sitzungen dieses
    -- Nutzers beenden und diesen Nachweis ablehnen; der nächste Code klappt dann.
    execute 'update neon_auth.account set password = null where "userId"::text = $1 and password is not null' using v_uid;
    execute 'delete from neon_auth.session where "userId"::text = $1' using v_uid;
    return null;
  end if;
  execute 'delete from neon_auth.session where token = $1' using p_token;
  return jsonb_build_object('email', v_mail, 'auth_user_id', v_uid);
end $$;

revoke execute on function email_nachweis(text) from public, anonymous, authenticated;

commit;
