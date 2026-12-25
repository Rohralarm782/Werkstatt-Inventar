Werkstatt-Inventar

Live: https://app.teamschrauber.de/

## Aufbau (seit 17.0.0)

| Datei | Inhalt |
|---|---|
| `index.html` | Gerüst, `APP_VERSION`, Einbindung aller Dateien (Reihenfolge wichtig) |
| `css/app.css` | Gestaltung |
| `lib/zxing.min.js` | ZXing (QR/Barcode lesen und QR erzeugen), fest eingebaut, kein CDN; Barcodes (Code 128) erzeugt `js/etiketten.js` selbst |
| `lib/fonts/` | Schriften Inter und Barlow Condensed (woff2, SIL Open Font License), fest eingebaut statt Google Fonts (ab 21.2.0) |
| `js/core.js` | Konfiguration, Zustand, Zugang, Datenbank (rest/rpc), Laden (ab 21.2.0 in einer Anfrage über die Datenbankfunktion `app_daten`), Hilfsfunktionen, Rahmen, Modal |
| `js/tickets.js` | Board, Ticket-Detail, Neues Ticket, Auswahl Rad/Einzelstück, Fotos |
| `js/lager.js` | Lager, Bestellliste, Koffer, Bekleidung, Buchungen ansehen/stornieren |
| `js/etiketten.js` | Etiketten und Druck (QR-Code oder Barcode Code 128; auch als Bild für Etikettendrucker mit Handy-App) |
| `js/inventur.js` | Inventur-Modus |
| `js/inventar.js` | Nummerierte Einzelstücke |
| `js/verwaltung.js` | Verwaltung/Mehr, Lagerorte, Stammdaten-Formulare, Nummern, Rechnung |
| `js/scanner.js` | Scanner |
| `js/aktionen.js` | Klick-Aktionen (`A`) und Eingabe-Aktionen (`C`) |
| `js/konto.js` | Konten, Sitzungen, Rollen, Anmeldung, Standorte, Briefkopf, Sportler-Ansicht |
| `js/merkmale.js` | Vorgaben und eigene Einträge (ab 21.0.0): Radtypen, Tag-Gruppen, Merkmale mit Werten, Lagerort am Rad; Merkmal-Felder und -Filter; Mehr → Kategorien, Tags & Merkmale; Mehr → Vorgaben (Gesamt-Admin) |
| `js/sitzposition.js` | Sitzpositionen je Rad (ab 21.8.0): Grafik, die sich mit den Werten bewegt, Zahlfelder und Schieber, Prüf-Hinweise, Laserjig-Haken je Lenker, Verlauf; Kurzübersicht auf der Rad-Seite, Ansicht für Sportler, UCI-Kategorie beim Sportler |
| `js/masse.js` | Teile nach Maß (ab 22.24.0): „Vorbau 80“ oder „Kettenblatt 56“ im Suchfeld unter Räder & Teile zeigt Räder und freie Teile dieser Größe; Liste „Maße eintragen“ für alle Räder und lose Vorbauten |
| `js/fotos.js` | Fotos an Rädern und Einzelstücken, Übergabeprotokolle (ab 22.2.0): Foto-Karten, Hochladen in den Foto-Speicher (Neon Object Storage) über Links der Datenbank, „Übergabe festhalten“ |
| `js/partner.js` | Partner-Werkstätten und Verleihen (ab 22.3.0): Mehr › Partner-Werkstätten, „Verleihen …“ auf der Rad-Seite, Entscheidungen oben in der Räder-Liste, Kostenträger als Partner |
| `js/anhaenger.js` | Defekt-Anhänger (ab 22.8.0): Anhänger am Ticket, Auswahl beim neuen Ticket, Scannen und Link `?anh=`, Mehr › Etiketten & Anhänger, Druckdatei für den 3D-Drucker (3MF mit zwei Farben für Bambu Studio, STL; QR über ZXing, Netz und ZIP selbst erzeugt) |
| `js/nfc.js` | NFC-Chips (ab 22.23.0): Chip mit dem Link eines Ausrüstungsteils beschreiben (Web NFC, nur Chrome auf Android) und Link `?teil=<uid>` → neues Ticket |
| `js/push.js` | Morgen-Benachrichtigungen: Mehr → Benachrichtigungen, Gerät an-/abmelden, Sprung aus einer Nachricht (ab 20.2.0) |
| `js/neuigkeiten.js` | „Was ist neu?“ (ab 21.4.0): Einträge je Version (`NEUIGKEITEN`) und das Fenster nach einem Update; nur für X.Y.0 oben einen Eintrag ergänzen, Patches zeigen kein Fenster (ab 21.6.2) |
| `js/tour.js` | Einrichtungstour für neue Werkstätten (sechs Schritte, Fortschrittskarte in den Tickets, Mehr › Erste Schritte, Hervorhebung mit Sprechblase) und Mini-Tour für neue Konten; Stand nur im Browser (`wTour`), ab 22.18.0; Umstiegs-Tour für Werkstatt-Rollen, die die App vor dem großen Update benutzt haben, ab 22.28.0 |
| `js/sicherung.js` | Datensicherung (ab 22.22.0): Excel-Datei mit allen Daten des Standorts (selbst geschrieben, ZIP aus `anhaenger.js`), Erinnerung beim Öffnen, Mehr › Datensicherung & Export |
| `js/start.js` | Globale Ereignisse und Programmstart (immer zuletzt laden) |
| `sw.js` | Service Worker, nur für Push-Nachrichten (kein Zwischenspeicher); muss im Hauptverzeichnis liegen |
| `manifest.webmanifest`, `icons/` | Installierbar als App (Home-Bildschirm), App-Icons |
| `funktionen/anmeldemail/` | Neon Function für deutsche Anmelde-Mails (ab 22.20.0): empfängt die Neon-Auth-Webhooks `send.otp`/`send.magic_link`, verschickt über Resend; Einrichtung in der README dort |
| `tools/push-morgen.js` | Morgenlauf: verschickt die Benachrichtigungen mit dem Code der App (läuft in GitHub Actions) |
| `db/schema.sql` | Vollständiges Schema für eine neue Datenbank |
| `db/migration_X.Y.Z.sql` | Änderungen für die bestehende Datenbank, der Reihe nach |
| `updates/vX.Y.Z.md` | Protokoll je Version |
| `.github/workflows/veroeffentlichen.yml` | Veröffentlichung auf GitHub Pages: Live aus `main`, Test aus `test` unter `/test/` (nachts automatisch oder per Knopf) |
| `.github/workflows/test-veroeffentlichen.yml` | Upload auf den Branch `test` → Test sofort neu veröffentlichen (Live bleibt) |
| `.github/workflows/push-morgen.yml` | Benachrichtigungen, alle 30 Minuten von 7 bis 18:30 Uhr (angestoßen von cron-job.org) |

Alle Skripte sind normale `<script>`-Dateien ohne Module und ohne
Build-Schritt; sie teilen sich den globalen Bereich wie zuvor die eine
`index.html`. Beim Laden ausgeführter Code darf nur Dinge aus derselben
oder einer früher geladenen Datei verwenden.

## Demo-Werkstatt (seit 1.0.3 unter /demo/)

https://app.teamschrauber.de/demo/ zeigt immer denselben Programmstand wie
Live, aber mit eigener Datenbank: Neon-Projekt „Teamschrauber Demo“, darin
nur Beispieldaten. Die Adresse öffnet sofort die Demo als Werkstatt-Manager,
ohne Anmeldung. Eine Anmeldung in Live bleibt davon unberührt.

**Jede Migration, die in Live läuft, muss auch im Neon-Projekt „Teamschrauber
Demo“ laufen** (danach dort „Refresh schema cache“), bevor der neue Stand
live geht. Demo-Datenbank neu aufsetzen: leeres Neon-Projekt mit Neon Auth
und Data API, dann das Ergebnis von `python3 tools/demo_schema.py
db/schema.sql demo.sql` ausführen.

Beim ersten Besuch eines neuen Tages setzt `demo_zuruecksetzen()` alle
Daten der Demo auf die Beispieldaten zurück (ändern: in `db/schema.sql`
bzw. der neuesten Migration, Funktion `demo_zuruecksetzen`). Von Hand
zurücksetzen: im Neon-Projekt der Demo `select demo_zuruecksetzen();`.
In der Demo gesperrt: Konten, PIN, E-Mail, Einladungen, Partner, Leihen,
Fotos, Push und die Organisation selbst.

## Veröffentlichen (seit 20.0.1)

Ein Upload nach `main` geht **nicht sofort** live. GitHub veröffentlicht den
aktuellen Stand von `main` jede Nacht automatisch (ca. 3:15 Uhr im Sommer,
2:15 Uhr im Winter; kann sich etwas verzögern).

- **Sofort veröffentlichen** (dringende Fehler): im Repo auf **Actions** →
  links **„App veröffentlichen“** → rechts **„Run workflow“** → grüner Knopf.
  Nach 1–2 Minuten ist der neue Stand live.
- Auf die Website kommt nur die App. `db/`, `tools/`, `funktionen/`, `updates/`,
  `README.md` und `VERSION.md` lässt der Workflow weg (ab 1.0.5).
- **Voraussetzung:** Settings → Pages → Source = „GitHub Actions“.
- **Datenbank-Migrationen** führt weiterhin niemand automatisch aus:
  - Migrationen, die nur etwas hinzufügen (neue Funktionen, Spalten,
    Rechte), können tagsüber vorab in Neon laufen; die alte App läuft weiter,
    nachts kommt das neue Frontend dazu.
  - Migrationen, die etwas umbauen oder entfernen: Migration ausführen und
    direkt danach sofort veröffentlichen.
- Wer die App offen hat, sieht den neuen Stand nach dem Neuladen.

## Testumgebung (seit 21.13.4)

Größere Versionen erst in einer abgeschotteten Kopie ausprobieren:

- **Adresse:** https://app.teamschrauber.de/test/ —
  orange markiert („TESTUMGEBUNG“), als App installiert heißt sie „Werkstatt TEST“.
- **Daten:** Neon-Branch `test` (Kopie von `production`, eigene Data API).
  Die App erkennt am Pfad `/test/`, dass sie diese Datenbank nehmen soll
  (`TEST` in `js/core.js`). Alles, was im Browser gespeichert wird
  (Anmeldung, Zwischenstand, Offline-Warteschlange), bekommt im Test den
  Vorsatz `test:` — Live und Test teilen sich sonst denselben Speicher.
- **Kein Push im Test:** kein Service Worker, kein Abo; im Neon-Branch sind
  die kopierten Push-Geräte gelöscht. Der Morgenlauf arbeitet nur mit `main`
  und `production`.
- **Ablauf:**
  1. Neue Version auf den Branch `test` hochladen (beim Upload „Commit
     directly to the test branch“). Nach 1–2 Minuten ist sie unter `/test/` zu
     sehen; Live bleibt unverändert.
  2. Migration im Neon SQL-Editor ausführen — oben Branch **test** wählen —,
     danach Data API des Branches `test` → „Refresh schema cache“.
  3. Zufrieden: Pull Request `test` → `main` und mergen. Live wird es nachts
     (oder sofort per „Run workflow“); die Migration dann in `production`
     ausführen (Branch **production** wählen).
- **Daten auffrischen:** Neon Console → Branches → `test` → „Reset from
  parent“. Danach im Branch `test` einmal `delete from push_geraet;`
  ausführen und eine Test-Migration erneut einspielen.
- Kleine Fehlerkorrekturen können weiter direkt nach `main`; danach `main`
  in `test` übernehmen (Pull Request `main` → `test`), damit beide gleich bleiben.

## Morgen-Benachrichtigungen (seit 20.2.0)

- Jede Person stellt unter **Mehr → Benachrichtigungen** ein, ob, wann
  (07:00–18:00, volle und halbe Stunden; ab 20.5.0) und an welchen Tagen sie eine Nachricht bekommt und was
  darin steht (dringende Tickets, baldige Tickets, Bestellen). Nur für
  Werkstatt-Manager und Trainer/Mechaniker; Bestellen nur für Werkstatt-Manager.
- Verschickt werden die Nachrichten vom Workflow **„Morgen-Benachrichtigungen“**
  (`tools/push-morgen.js`). Er lädt den App-Code aus `js/` und rechnet damit —
  Änderungen an Puffer oder Bestellliste wirken also automatisch auch dort.
  Er verwendet immer den Stand von `main`, nicht den veröffentlichten.
- Benötigte Secrets (Settings → Secrets and variables → Actions):
  `NEON_DATABASE_URL`, `VAPID_PRIVATE_KEY`. Der öffentliche Schlüssel steht
  in `js/push.js` (`PUSH_PUBLIC_KEY`).
- Test: Actions → „Morgen-Benachrichtigungen“ → „Run workflow“ → bei
  „Test an“ einen Namen eintragen. Die Person bekommt sofort ihre Nachricht.
- iPhone/iPad: nur aus der installierten App (Safari → Teilen → „Zum
  Home-Bildschirm“), ab iOS 16.4; dort einmal neu anmelden.
- Anstoß (seit 20.5.0): cron-job.org ruft alle 30 Minuten von 7:00 bis
  18:30 Uhr die GitHub-API auf (`POST …/actions/workflows/push-morgen.yml/dispatches`,
  Body `{"ref":"main"}`, Fine-grained Token nur für dieses Repo mit
  „Actions: Read and write“). Einen Zeitplan in GitHub gibt es nicht mehr.
  Läuft der Token ab, kommen keine Nachrichten mehr (cron-job.org meldet
  dann Fehler 401).
