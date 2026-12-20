# Neon Function „anmeldemail“ (ab 22.20.0)

Verschickt die Mails von Neon Auth (Anmeldecode, E-Mail bestätigen,
Passwort vergessen) mit deutschem Text über Resend.
Absender: `Teamschrauber Werkstatt <noreply@teamschrauber.de>`.

Ablauf: Neon Auth → Webhook `send.otp` / `send.magic_link` → diese Funktion
prüft die Signatur (Ed25519, Schlüssel aus `NEON_AUTH_BASE_URL/.well-known/jwks.json`)
→ baut die Mail → `POST https://api.resend.com/emails`.
Sobald der Webhook aktiv ist, verschickt Neon selbst **keine** Mail mehr.

| Antwort | Bedeutung |
|---|---|
| 200 | verschickt (oder Ereignis braucht keine Mail) |
| 401 | Signatur falsch oder älter als 5 Minuten |
| 400 | Ereignis ohne Code/Adresse |
| 500 | Versand fehlgeschlagen (z. B. Key fehlt) – Neon versucht es bis zu 3-mal |

Ohne Abhängigkeiten und ohne Build: `index.mjs` wird unverändert gezippt.

## Umgebungsvariablen

| Name | Art | Inhalt |
|---|---|---|
| `RESEND_API_KEY` | Secret | API-Key aus Resend (nur „Sending access“ für teamschrauber.de) |
| `MAIL_FROM` | optional | anderer Absender, z. B. `Teamschrauber <noreply@teamschrauber.de>` |
| `NEON_AUTH_BASE_URL` | setzt Neon | nichts tun |

## Bereitstellen / aktualisieren

Branch test: `br-spring-paper-b1sgd4fd`, Projekt `crimson-rice-77131931`, Slug `anmeldemail`.
Adresse: `https://br-spring-paper-b1sgd4fd-anmeldemail.compute.c-5.eu-central-1.aws.neon.tech/`
(GET zeigt „anmeldemail bereit“).

Mit der Neon CLI:

    neon functions deploy anmeldemail --src funktionen/anmeldemail/index.mjs --no-bundle --branch test

Ein neuer Code-Stand behält die gesetzten Umgebungsvariablen.

## Resend-Key eintragen (ohne neuen Code)

Über die Neon-API (Windows-PowerShell, `curl.exe` ist in Windows enthalten).
Neon-API-Key: Neon Console › Account settings › API keys.

1. Datei `env.json` anlegen mit genau diesem Inhalt (Key einsetzen):

       {"RESEND_API_KEY":"re_..."}

2. Im selben Ordner:

       curl.exe -X POST "https://console.neon.tech/api/v2/projects/crimson-rice-77131931/branches/br-spring-paper-b1sgd4fd/functions/anmeldemail/deployments" -H "Authorization: Bearer NEON_API_KEY_HIER" -F "environment=<env.json"

   Antwort mit `"status":"completed"` oder `"pending"` = gut.
3. `env.json` löschen.

Oder mit der CLI: `neon functions deploy anmeldemail --src funktionen/anmeldemail/index.mjs --no-bundle --branch test --env RESEND_API_KEY=re_...`

## Aktivieren / zurück zu Neons Standard-Mails

Aktivieren (erst wenn die Domain in Resend „Verified“ ist und der Key steht):
Neon Console › Projekt „Werkstatt & Lager“ › Branch test › Settings › Better Auth › Webhooks: aktivieren, URL = Adresse oben,
Ereignisse `send.otp` und `send.magic_link`, Timeout 5 s.

Zurück: dort deaktivieren. Dann verschickt Neon wieder selbst
(im Test-Branch über das eingetragene SMTP).

## Für production (beim Gang auf main)

Dieselbe Funktion auf dem production-Branch bereitstellen (eigene Adresse
`https://br-super-truth-b1v7qr5b-anmeldemail…`), Key dort eintragen,
Webhook dort aktivieren.
