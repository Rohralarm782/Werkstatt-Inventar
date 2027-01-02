# Version

**1.0.11** — 02.01.2027

Ticket, Feld „Schritt ohne Material“: Der Browser schlägt nicht mehr seine eigenen alten Eingaben vor. Stattdessen kommen häufige Schritte aus allen Standorten, ab 10 Eingaben, der häufigste zuerst. Mit Migration.

Die Versionsnummer steht als `APP_VERSION` in der `index.html` und wird
unten in der App angezeigt. Bei jedem Update dort zusätzlich alle
`?v=…`-Angaben an den eingebundenen Dateien auf die neue Version setzen,
damit Browser keine alten Dateien aus dem Zwischenspeicher mischen.
Bringt eine X.Y.0-Version echte neue Funktionen, die man sonst leicht übersieht,
oben in `js/neuigkeiten.js` einen Eintrag für „Was ist neu?“ ergänzen (für Nutzer
geschrieben, ohne Technik). Keinen Eintrag für Fixes, Patches, Umbenennungen,
Textänderungen, Fristen oder kleine Anpassungen (Vorgabe Hauke 20.12.2026).
Patches (X.Y.Z mit Z > 0) bekommen nie einen Eintrag und lösen kein Fenster aus.

Nach 22.28.3 folgt 1.0.0 (Gang auf die Live-Seite). Die App zählt 1.x bis 13.x
deshalb als neuer als 14.x bis 22.x (`versionVergleich` in `js/neuigkeiten.js`).

Nummernschema (ab 20.1.0 bewusst sparsamer):

- **X.0.0** nur für große Umbauten (z. B. neues Zugriffsmodell, Umbau der
  Dateistruktur).
- **0.X.0** neue Funktionen — auch wenn dafür neue Spalten, Tabellen oder
  Datenbankfunktionen dazukommen.
- **0.0.X** Bugfixes und kleine Anpassungen.

## Verlauf

| Version | Datum | Kurz |
|---|---|---|
| 1.0.11 | 02.01.2027 | Ticket: Vorschläge im Feld „Schritt ohne Material“ aus den häufigsten Eingaben aller Standorte (ab 10-mal) statt aus dem Browser-Gedächtnis. Mit Migration (neue Funktion haeufige_schritte). |
| 1.0.10 | 01.01.2027 | Bedarf › Lager kompakter: zwei Textzeilen je Artikel, Nummer und Tags nur soweit Platz ist, Koffer-Bestand als kurze Angabe statt Balken, weniger Rand. Ohne Migration. |
| 1.0.9 | 29.12.2026 | Defekt-Anhänger: Knopf „NFC-Chip“ je Anhänger beschreibt den Chip mit dem Link aus dem QR (Web NFC, Chrome auf Android), Hinweis mit kopierbarem Link im Druckbereich. Ohne Migration. |
| 1.0.8 | 29.12.2026 | Anmeldung: klare Meldung, wenn es zu dem Namen oder der E-Mail kein Konto gibt (statt „Name oder Passwort falsch“). |
| 1.0.7 | 29.12.2026 | Anmeldung vereinfacht: ein Formular mit Name oder E-Mail und Passwort statt Standort- und Kontenliste, der Standort wird automatisch gewählt. Enter funktioniert in allen Anmeldeformularen. |
| 1.0.6 | 29.12.2026 | Defekt-Anhänger mit NFC-Aussparung: Funkwellen links und Schriftzug „NFC“ rechts vom Loch, beidseitig, in der Farbe des Codes. Ohne Migration. |
| 1.0.5 | 25.12.2026 | Menü „Mehr“ aufgeräumt (Etiketten & Anhänger, Datensicherung & Export, Impressum & Datenschutz zusammengelegt, Änderungsprotokoll unter Sonstiges, „Erste Schritte“ nur bis die Werkstatt eingerichtet ist), klarere Namen in der Merkmal-Liste, unbenutzten Code entfernt, Startdaten in db/schema.sql ohne Vereins-Briefkopf, Website liefert nur noch die App-Dateien aus. Ohne Migration. |
| 1.0.4 | 25.12.2026 | Neues Ticket: Beschreibung ist freiwillig, sobald ein Arbeitsschritt eingetragen ist. Die Schritte werden dann als Beschreibung gespeichert und ziehen mit, wenn im Ticket Schritte dazukommen oder entfallen. Ohne Migration |
| 1.0.3 | 25.12.2026 | Demo unter /demo/ mit dem Live-Stand und eigenem Neon-Projekt „Teamschrauber Demo“ (vorher /test/#demo in der Test-Datenbank), eigener Browser-Speicher („demo:“), alte Links …#demo leiten um, Demo-Knopf auf der Live-Anmeldeseite, Link …#neu öffnet „Neue Werkstatt anmelden“. Keine Migration in Live |
| 1.0.2 | 25.12.2026 | Sicherheit (externer Bericht, Hauke 25.12.): Content-Security-Policy in index.html (Skripte nur aus eigenen Dateien, Verbindungen nur zu unseren Neon-Adressen), Einbettungsschutz, zwei Inline-onchange ersetzt (data-zeigt), APP_VERSION in index.html als Datenblock. Keine Migration |
| 1.0.1 | 25.12.2026 | Passwort anzeigen: Alle Passwortfelder (Anmelden, neues Passwort festlegen, Einladung, Passwort vergessen, Passwort ändern) haben ein Auge zum Ein- und Ausblenden. Ohne Migration. |
| 1.0.0 | 25.12.2026 | Erste öffentliche Live-Version. Inhalt wie 22.28.3 aus der Testumgebung, dazu alle Migrationen 22.0.0 bis 22.28.1. Ab hier beginnt die Zählung neu. |
| 22.28.3 | 25.12.2026 | Demo-Link (`#demo`): Die Anmeldeseite legt sich beim Öffnen nicht mehr über die Demo-Werkstatt. Ohne Migration. |
| 22.28.2 | 24.12.2026 | Umstiegs-Tour: Text im Hinweis zu NFC geändert („Neben QR- und Barcodes wird auch NFC voll unterstützt“). Ohne Migration. |
| 22.28.1 | 24.12.2026 | Räder und Ausrüstungsteile mit eigener Nummer lassen sich wieder anlegen (Fehler seit 22.0.0). Demo-Werkstatt nur noch in der Testumgebung. Fehlermeldungen sagen „Ausrüstungsteil“. Datenschutztext nennt Resend, neue Adresse in Benachrichtigungen und README. Mit Migration 22.28.1. |
| 22.28.0 | 24.12.2026 | Umstiegs-Tour: Werkstatt-Manager und Trainer/Mechaniker, die die App schon vor dem großen Update benutzt haben, bekommen beim ersten Öffnen einmal 3 bis 4 kurze Hinweise (statt „Was ist neu?“). „Was ist neu?“ zählt nach dem Gang auf 1.0.0 richtig weiter. Ohne Migration. |
| 22.27.6 | 24.12.2026 | Datensicherung: „später“ blendet den Hinweis eine Woche aus statt bis zum nächsten Tag |
| 22.27.5 | 24.12.2026 | Kürzere Seiten: Erklärtexte stehen nicht mehr auf den Seiten, sondern hinter einem kleinen Knopf „Hilfe“ am Seitenende. Köpfe zusammengelegt, Abstände kleiner, „Mehr“ als Kacheln, Schritte und Abschluss im Ticket nach oben. Ohne Migration. |
| 22.27.4 | 24.12.2026 | Handytauglichkeit: Briefkopf und Fotoauswahl der Sportler ragen nicht mehr über den Bildschirm, Knopfreihen brechen um, Meldungen nutzen die ganze Breite, Suchfeld im Bedarf in eigener Zeile, „Maße eintragen“ zeigt Fahrer und Rad ausgeschrieben, größere Tippflächen. Ohne Migration. |
| 22.27.3 | 24.12.2026 | Etikett, NFC-Chip, Nummer ändern und Löschen stehen beim Bearbeiten gesammelt unter „Erweitert“ (Ausrüstungsteil, Rad, Artikel); das Fenster ist auf dem Handy nicht mehr breiter als der Bildschirm. Löschen und Nummer ändern haben eine eigene Abfrage, der Knopf wird erst nach 3 Sekunden aktiv. Ohne Migration. |
| 22.27.2 | 24.12.2026 | Teile am Rad: Antippen öffnet das Teil unter „Räder & Teile“ (mit „← Rad“ zurück). Tauschen nur noch gegen die gleiche Art: Lenker gegen Lenker (auch TT), Laufrad gegen Laufrad usw. Ohne Migration. |
| 22.27.1 | 24.12.2026 | Suche nach Größe verzeiht Tippfehler („Vorabu 80“, „Kettenblat 56“), Satzzeichen und Zentimeter („Vorbau 8 cm“). Ohne Migration. |
| 22.27.0 | 24.12.2026 | Jeder Lenker mit Nummer: Die Vorbaulänge steht nur noch am Lenker, nicht mehr beim Rad. „Maße eintragen“ legt fehlende Lenker beim Speichern mit Nummer an und listet Lenker im Lager. Mit Migration 22.27.0. |
| 22.25.1 | 24.12.2026 | „Was ist neu?“ kompakter (Wunsch Hauke 24.12.): jeder Punkt zeigt zuerst nur Art und Überschrift, die Beschreibung klappt beim Antippen auf (details/summary mit Pfeil, js/neuigkeiten.js neuVersionHtml, css/app.css .neu-punkt). Gilt im Fenster nach einem Update und in „Alle Neuigkeiten“. Ohne Migration |
| 22.25.0 | 24.12.2026 | Vorbau gehört zum Lenker: Sitzposition, „Maße eintragen“ und Suche benutzen dieselbe Länge, getrennt für Sprint/Massenstart und TT-Lenker. Beim Umbau zählt automatisch der montierte Lenker. Mit Migration 22.25.0. |
| 22.24.0 | 23.12.2026 | Teile nach Maß suchen: „Vorbau 80“, „Kettenblatt 56“ oder „Ritzel 14“ im Suchfeld unter Räder & Teile zeigt, an welchen Rädern die Größe verbaut ist und was frei im Lager liegt. Dazu die Liste „Maße eintragen“ für alle Räder und lose Vorbauten. Mit Migration 22.24.0. |
| 22.23.1 | 22.12.2026 | Etiketten als Bild (Wunsch Hauke 22.12.): auf Android neuer Knopf „Speichern“ (direkter Download, Ordner „Download“), „Teilen“ bleibt daneben; Dateinamen mit Zeitstempel. iPhone und PC wie bisher. Nur js/etiketten.js, ohne Migration |
| 22.23.0 | 22.12.2026 | NFC-Chip für Ausrüstungsteile (Wunsch Hauke 22.12., Aufkleber am Schild in der Laufradtasche): neue Datei js/nfc.js; Link `?teil=<uid>` öffnet ein neues Ticket für das Teil (gibt es schon ein offenes, Auswahl), Knopf „NFC-Chip“ unter Details bearbeiten beschreibt den Chip per Web NFC (nur Chrome auf Android, sonst ausgeblendet); keine Migration |
| 22.22.0 | 22.12.2026 | Datensicherung als Excel-Datei je Standort mit einstellbarer Erinnerung für Werkstatt-Manager, Migration 22.22.0 (Testumgebung) |
| 22.21.0 | 22.12.2026 | Defekt-Anhänger: Haken „Mit Aussparung für NFC-Chip“ bei der Druckdatei (Gerät merkt sich Ein/Aus, Chip Ø 10–35 mm, Dicke bis 1,2 mm; Tasche Ø +0,6 mm hinter dem QR-Code, Oberkante 2,2 mm, Pause bei 2,4 mm), Vorschau zeigt die Tasche, Dateiname mit _NFC; keine Migration |
| 22.20.3 | 20.12.2026 | „Was ist neu?“ aufgeräumt (Wunsch Hauke 20.12.): nur noch echte neue Funktionen. Entfernt: Eintrag 22.19.0 (Umbenennung Bedarf/Ausrüstung), 21.2.0 (Tempo, Schriften), 21.1.0 (Tags aufgeräumt) sowie Einzelpunkte zu Sperrzeit/PIN-Frist (22.13.0), Etiketten bleiben gültig (22.14.0), Übergaben im Protokoll (22.6.0), Impressum (22.4.0), Mehr neu sortiert und Rennen-Hinweis (21.14.0), Puffer (21.12.0), kürzere Etikettnummern und Sportler-Material-Tickets (21.6.0), Packliste-Fix (21.5.0). Text 22.18.0 auf neue Namen. Regel in VERSION.md und js/neuigkeiten.js geschärft. Ohne Migration |
| 22.20.2 | 20.12.2026 | Symbol Reiter „Bedarf“ (Wahl Hauke 20.12., Variante T5): geschwungene Fahrradkette (drei Außenlaschen, Innenlaschen, sechs Rollen) statt Paket, passt zu Ersatzteilen und Verbrauchszeug wie Kettenöl. Nur index.html, ohne Migration. Unabhängig von 22.20.1 gebaut (Grundlage 22.20.0) |
| 22.20.0 | 20.12.2026 | Deutsche Anmelde-Mails (Entscheidung Hauke 20.12.): neue Neon Function funktionen/anmeldemail/index.mjs empfängt die Neon-Auth-Webhooks send.otp und send.magic_link, prüft die Signatur (Ed25519, JWKS) und verschickt die Mail mit deutschem Text (Anmelden, E-Mail bestätigen, Passwort vergessen) über Resend, Absender Teamschrauber Werkstatt <noreply@teamschrauber.de>. Im Neon-Branch test bereitgestellt, Webhook noch AUS (wird erst nach verifizierter Domain und eingetragenem RESEND_API_KEY aktiviert). App unverändert, ohne Migration |
| 22.19.1 | 20.12.2026 | Wunsch Hauke 20.12.: Übergangsfrist für alte PINs bis Ende Februar (anmelden lehnt PINs erst ab 01.03.2027 ab, Meldung „seit dem 1. März 2027“); Text im „Was ist neu?“-Eintrag 22.13.0 angepasst. Migration 22.19.1 |
| 22.19.0 | 20.12.2026 | Umbenennung (Entscheidung Hauke 20.12.): Reiter „Material“ → „Bedarf“, Seitenüberschrift und Tour „Werkstattbedarf“ (Zurück-Knopf, Protokoll-Filter, Hinweise „Bedarf → Bekleidung“); „Einzelstücke“ → „Ausrüstung“ als Bereichsname (Räder & Teile, Kategorien, Export, Ticket, Koffer, Sportler „Meine Ausrüstung“), einzelne Teile „Ausrüstungsteil(e)“. Nur Texte der App; Meldungen aus der Datenbank, Code-Namen, Exportdatei-Spalten und Einträge alter Versionen unter „Was ist neu?“ bleiben. Ohne Migration |
| 22.18.0 | 20.12.2026 | Einrichtungstour (Wunsch Hauke 18./20.12., Mockup 19.12.): neue Datei js/tour.js. Nach „Neue Werkstatt anmelden“ Willkommen mit sechs Schritten (Lagerorte prüfen, erstes Rad, Einzelstück z. B. Laufrad, Material, Team, erstes Ticket); Fortschrittskarte oben in den Tickets (ausblendbar), Mehr › Erste Schritte; „Zeigen“ springt zur Stelle und hebt den Knopf mit Sprechblase hervor; Schritte gelten erst als erledigt, wenn es das Angelegte gibt (Lagerorte und Team per „Passt so“), am Ende Fertig-Fenster mit Tipps. Mini-Tour mit drei Hinweisen für neue Konten (noch nie „Was ist neu?“ gesehen): Sportler (Problem melden, Stand, Konto) bzw. Werkstatt (Neues Ticket, „Ich“, Scanner). Stand nur im Browser (localStorage wTour), keine Migration |
| 22.17.0 | 20.12.2026 | Verleihen Teil 2 (Wunsch Hauke 20.12.): Einzelstücke ohne Rad verleihen (leihe_anbieten mit p_stuecke, nur an Partner; „Verleihen …“ am Stück, Hinweis „verliehen an …“ mit Zurückholen); eigene Teile des Entleihers am Leihrad (Karte „Eigene Teile am Rad“, gehen bei Rückgabe melden/bestätigen zurück in seine Werkstatt, leihe_teile_abbauen); Ticket an den Eigentümer abgeben (ticket_an_eigentuemer: neues bestätigtes Ticket beim Eigentümer, Anfrage an dessen Zuständigen, eigenes storniert mit ticket.abgegeben_an); Tickets der Gegenseite in beiden Richtungen sichtbar; Eigentum übertragen (eigentum_anbieten/eigentum_annehmen, Status „uebertragen“, Räder samt Teilen und Einzelstücke wechseln Standort/Organisation und bekommen das neue Kürzel, alte Nummern bleiben über code_alt scanbar, Fahrer wird ausgetragen); Push: Rückgabe-Erinnerung zwei Tage vorher an die Manager des Entleihers (push_leihe_faellig) und neue Werkstatt an den Gesamt-Admin (push_org_neu_faellig). Migration 22.17.0 |
| 22.16.1 | 20.12.2026 | Sicherheit S2 (Wunsch Hauke 20.12.): email_nachweis lehnt Neon-Auth-Nutzer mit Passwort ab (Schutz davor, dass jemand eine fremde Adresse vorab mit Passwort registriert und sich nach deren Bestätigung damit anmeldet); entfernt dabei das Passwort und beendet alle Sitzungen dieses Nutzers, der nächste Code klappt. Neon Auth im Branch test: Google aus, Passwort-Anmeldung nur mit bestätigter E-Mail. Migration 22.16.1 |
| 22.16.0 | 19.12.2026 | Verleihen Teil 1 (Wunsch Hauke 18.12.): Team-Einladung per Link (Mehr › Team › Neues Konto › „Per Link einladen“, eine Rolle, einmalig, 7 Tage; Einlösen mit Name + E-Mail-Code, vorhandenes Konto mit derselben E-Mail bekommt die Rolle dazu; team_link, team_link_einloesen). Leih-Link: im Verleihen-Fenster „Andere Werkstatt (per Link)“ (leih_link, einmalig, 14 Tage); der Werkstatt-Manager der anderen Werkstatt öffnet ihn angemeldet und nimmt an (leih_link_annehmen): Partnerschaft wird angelegt, Leihe gleich „verliehen“ an seinen Standort. link_pruefen kennt Team- und Leih-Links, neue Spalte einladungslink.daten. Migration 22.16.0 |
| 22.15.0 | 18.12.2026 | Zuständige mit Annahme (Wunsch Hauke 18.12.): beim Anlegen eines Tickets ohne „Wer macht es?“ fragt die App, wenn Rad oder Sportler einen Zuständigen hat (nicht man selbst): „An … geben (muss noch annehmen)“ oder „Offen lassen“; im Ticket „An jemanden geben“ (Auswahl Werkstatt-Personen, Zuständiger vorgewählt), „Annehmen“/„Ablehnen“ für den Gefragten, „Zurückziehen“ für andere; Hinweis oben in der Ticketliste, Chip, Filter „Ich“ enthält Anfragen; Glocke „anfrage“/„anfrage_abgelehnt“; Push an den Gefragten im 30-Minuten-Lauf (push_anfrage_faellig). Neue Spalten am Ticket, Funktionen ticket_anfragen, ticket_anfrage_antwort; Übernehmen durch jemand anderen beendet die Anfrage (Trigger ticket_uebernahme). Migration 22.15.0 |
| 22.14.0 | 18.12.2026 | Inventur nebenbei (Wunsch Hauke, Idee Okt.): Scan eines Artikels, der in einem Raum länger als standort.inventur_tage (Standard 90, 0 = aus, Mehr › Inventur nebenbei) nicht gezählt wurde, zeigt auf der Artikel-Seite „Kurz nachzählen?“ mit Stimmt / Andere Menge / Später (7 Tage je Gerät); nie gezählte Artikel zählen als fällig; ohne Koffer, Leistungen, Bekleidung. Mehrfachauswahl in der Radliste: „Mehrere auswählen“ → Check anlegen (je Rad ein Ticket, neue Funktion tickets_fuer_raeder, alles oder nichts), Verleihen (Leih-Fenster mit Vorauswahl), Zuständig (für alle gewählten Räder), Etiketten. Hinweise bei „Nummer ändern“: Rad-/Teil-Etiketten bleiben gültig (seit 22.12.2). Migration 22.14.0 |
| 22.13.0 | 18.12.2026 | Konten absichern (Sicherheitsprüfung 18.12.): email_nachweis nur mit emailVerified; Sperre nach 5 Fehlern bei Passwort-Konten 1/5/15 Min (alte PIN weiter 15 Min/24 h, neue Spalte konto.passwort); alte PINs bis 31.01.2027; Gesamt-Admin mit bestätigter E-Mail auf neuem Gerät Passwort + E-Mail-Code (Tabelle vertrautes_geraet, Geräteschlüssel in wVertraut); konto_entsperren + „Entsperren“ in Team und Standorte; Sperren im Protokoll (tabelle sperre) und in der Glocke; anmelden/anmelden_umstieg/anmelden_email mit neuem Parameter; Startfehler beim Demo-Start behoben; Migration 22.13.0 |
| 22.12.2 | 18.12.2026 | QR-Code mit interner ID (Plan 22.0.0): neue Etiketten für Räder (Link …?rad=<uid>) und Einzelstücke tragen die uid statt der Nummer, Barcode und Schrift bleiben die Nummer; Scanner und Rad-Link übersetzen uid → Nummer (codeVonUid); unbekannte alte Nummer wird über code_alt nachgeschlagen (codeAltSuchen); Datenbank merkt alte Nummern bei jeder Nummernänderung per Trigger code_alt_merken, Änderungen seit 22.0.0 aus dem Protokoll nachgetragen; schema.sql enthält jetzt den Revoke-Block für „authenticated“ aus der Sicherheitsprüfung; Migration 22.12.2 |
| 22.12.1 | 18.12.2026 | Kettenbreite in Kurztexten eindeutig (Wunsch Hauke): Merkmal-Wert bekommt dort den Kurznamen „Kette“ davor (Räderliste, Rad-Chips, Lager, Profil); neue Hilfsfunktion mkKurz/MK_KURZNAME in js/merkmale.js; keine Migration |
| 22.12.0 | 18.12.2026 | Umstieg PIN → Passwort direkt in der Anmeldung (Vorschlag Hauke): nur noch Passwortfeld, keine Zifferntasten; anmelden antwortet bei richtigem, aber nicht mehr regelkonformem Geheimnis (alte PIN) mit umstieg statt Sitzung; neue Funktion anmelden_umstieg setzt das neue Passwort und meldet an (andere Geräte abgemeldet); Umstiegs-Fenster nach der Anmeldung, „Noch mit PIN anmelden“ und Gerätespeicher wPinNutzer aus 22.11.0 entfallen; Migration 22.12.0 |
| 22.11.0 | 18.12.2026 | Passwort ersetzt PIN (Wunsch Hauke): pin_fehler nimmt nur noch Passwörter (mind. 6 Zeichen, Manager/Geschäftsstelle/Admin 8, nicht nur Ziffern/nur Buchstaben); alte PINs gelten weiter; Anmeldung zeigt standardmäßig das Passwortfeld, „Noch mit PIN anmelden“ für alte Konten (Gerät merkt sich PIN-Nutzer in wPinNutzer); nach Anmeldung mit PIN Fenster „Neu: Passwort statt PIN“ (Später / Passwort speichern über pin_aendern); Texte in App und Datenbank (anmelden, pin_aendern, notfall_code, anmelden_email) sagen „Passwort“; Migration 22.11.0 |
| 22.10.0 | 18.12.2026 | Passwort statt PIN möglich (Wunsch Kollege/Hauke): pin_fehler nimmt PIN (Ziffern, Regeln wie bisher) oder Passwort (mind. 8 Zeichen, Manager/Geschäftsstelle/Admin 10, nicht nur Buchstaben, max. 72 Byte), gespeichert wie bisher bcrypt in pin_hash; App: „Mit Passwort anmelden“ im PIN-Schritt (Gerät merkt sich das je Person), Einladungscode/PIN vergessen/PIN ändern mit „Neue PIN oder Passwort“ und Schalter für die Buchstaben-Tastatur; Migration 22.10.0 |
| 22.9.2 | 18.12.2026 | Nutzungsauswertung: „Was ist neu?“ getrennt gezählt – neuAuto (Fenster ging nach Update von selbst auf), neuigkeiten (bewusst unten geöffnet), neuAlle/neuGelesen/neuSchliessen für die Knöpfe; keine Migration |
| 22.9.1 | 18.12.2026 | Neues Ticket (Werkstatt): Vorauswahl „Rad noch fahrbereit?“ = „Ja, fährt“ statt „Nein, steht“ (Wunsch Hauke); keine Migration |
| 22.9.0 | 18.12.2026 | Demo-Werkstatt: Organisation „Demo-Werkstatt“ (Kürzel DEMO, Standort DM) mit Beispieldaten (9 Räder, 17 Artikel, 7 Einzelstücke, 7 Tickets, Koffer mit Rennen, offene Posten, Rechnung), Spalten organisation.demo/demo_stand, Funktionen demo_anmelden (ohne PIN, 12 h), demo_zuruecksetzen (beim ersten Besuch eines neuen Tages), demo_einrichten; Sperren per Trigger (Konten, Rollen, Einladungen, Partner, Leihen, Fotos, Push, Organisation); Demo nicht in der Standort-Auswahl; App: Karte „Demo-Werkstatt ansehen“, Link #demo, Hinweis mit „Verlassen“, Standort des Geräts wird danach wiederhergestellt; Migration 22.9.0 |
| 22.8.0 | 16.12.2026 | Defekt-Anhänger: Tabelle anhaenger je Standort, Spalte ticket.anhaenger (ein Anhänger nur an einem offenen Ticket, frei nach Abschluss/Storno/Verfall), Funktionen anhaenger_anlegen/anhaenger_aktiv/ticket_anhaenger; Feld beim neuen Ticket, Karte im Ticket, Chip auf der Ticketkarte; Scanner und Link …/?anh=SN-07 öffnen das Ticket oder bieten „Neues Ticket mit Anhänger“; Mehr › Defekt-Anhänger mit Druckdatei (3MF zwei Farben / STL), neue Datei js/anhaenger.js; Migration 22.8.0 |
| 22.7.0 | 14.12.2026 | Nummer nach Merkmal je Kategorie (Mehr › Kategorien › „Nummern der Einzelstücke“): eigene fortlaufende Reihe je Wert, z. B. SN-KB-56-01 / SN-KB-57-01; Vorschau im Formular, „Nummer anpassen“ am Einzelstück und nach Änderung des Merkmals; Scanner kennt das Format; Vorgaben Kettenblätter (KB) und Ritzel (RZ) mit Merkmal Zähnezahl; Migration (Spalten kategorie/vorgabe_kategorie.nummer_merkmal_id) |
| 22.6.0 | 12.12.2026 | Übergabe speichert mitgegebene Teile (neue Spalte uebergabe.teile, aus alten Notizen nachgetragen); Teil zeigt „laut Übergabe noch bei …“ mit Rücknahme-Knopf, Rad zeigt „noch nicht zurück“; Rücknahme-Formular listet mitgegebene Teile zuerst; Verlauf je Teil (Änderungen + Tickets); Änderungsprotokoll zeigt Ausgabe/Rücknahme mit Zustand und Teilen, Filter „Räder & Teile“ inkl. Übergaben/Leihen; Migration 22.6.0 |
| 22.5.1 | 12.12.2026 | Eintrag „App unterstützen“ aus „Was ist neu?“ entfernt (Wunsch Hauke); keine Migration |
| 22.5.0 | 10.12.2026 | Morgenlauf holt einmal am Tag den Neon-Verbrauch (Secret NEON_API_KEY); Mehr › Rechenzeit &amp; Speicher für den Gesamt-Admin; Spendenhinweis für Werkstatt-Manager ab 60 % Monats-Rechenzeit (Stand oder Hochrechnung), Mehr › App unterstützen; Migration nur Funktionen |
| 22.4.0 | 10.12.2026 | „Neue Werkstatt anmelden“ auf der Anmeldeseite (Name, Kürzel, Kontaktperson, E-Mail-Code) → eigene Organisation im Probebetrieb; nach 30 Tagen ohne Freigabe nur lesen (Schreibsperre in der Datenbank); Mehr › Werkstätten für den Gesamt-Admin; Impressum; Migration nur Funktionen/Trigger |
| 22.3.0 | 10.12.2026 | Partner-Werkstätten (Verbinden per Gruppen-Link, Mehr › Partner-Werkstätten), Räder verleihen mit Annahme, geliehene Räder mit Eigentümer-Kürzel, Tickets am Leihrad sieht der Eigentümer, Fahrerwechsel-Anfrage, Rückgabe melden/bestätigen, Übergabeprotokoll zur Leihe, Kostenträger → Partner; Migration nur Funktionen/Policy |
| 22.2.2 | 10.12.2026 | Handy: Koffer-Packliste eine Zeile je Artikel, Soll/Menge/Entfernen im Fenster, nichts ragt mehr aus dem Bildschirm; Lager-Liste kompakter (Tags als Text, Bestand und „bestellen“ in einer Zeile); keine Migration |
| 22.2.1 | 10.12.2026 | Ticket zeigt bestellte Teile als „bestellt · kommt ca. …“ statt „Bestellen“; Puffer mit restlicher Lieferzeit ab Bestelltag; keine Migration |
| 22.2.0 | 09.12.2026 | Fotos an Rädern und Einzelstücken (bis 3, im Foto-Speicher Neon Object Storage), Übergabeprotokolle bei Ausgabe/Rücknahme mit Zustand, Notiz, mitgegebenen Teilen und bis 6 Fotos; Aufräumen im Morgenlauf; Migration nur Funktionen |
| 22.1.0 | 09.12.2026 | Persönlicher Link je Sportler (Zugang mit E-Mail einrichten, Umstieg alter Konten), Gruppen-Link je Standort (Sportler tragen sich selbst ein), Glocke oben mit Hinweisen; Migration nur Funktionen |
| 22.0.0 | 09.12.2026 | Organisationen mit Standorten und Organisations-Managern, Konten mit E-Mail (Anmelden und PIN vergessen per Code über Neon Auth, Name + PIN weiter möglich), Änderungsprotokoll, zuständiger Mechaniker an Sportler und Rad, Nutzungsauswertung, neue Tabellen für 22.1–22.4; Migration |
| 21.14.4 | 09.12.2026 | Einstellungen-Fenster (Sportler & Kostenträger) kompakter: links nur der Stand, rechts der Knopf, keine Erklärtexte |
| 21.14.3 | 09.12.2026 | Artikel-Seite: „frei“ rot und rot schraffierter Teil im Balken, wenn bis Mindestbestand + fehlende Koffer-Teile etwas fehlt; Satz „Es fehlen …“ |
| 21.14.2 | 09.12.2026 | Sportler & Kostenträger: Abrechnen, Ausblenden, Sportler/Kostenträger, Zugang (und Nummern) unter „Einstellungen“ je Eintrag; Sportler mit Konto zeigen „hat Zugang“ bzw. „Einladung bis …“; neuer Code nur bewusst über kleinen Link mit Warnung |
| 21.14.1 | 09.12.2026 | Koffer-Warnung oben nur für das nächste Rennen je Koffer (vorher eine Zeile je Rennen) |
| 21.14.0 | 09.12.2026 | Navigation „Liste zuerst“: Artikel-Seite, Suche + Filter-Knopf, Räder nach Typ gruppiert (Filter auf dem Gerät gemerkt), Etiketten-Assistent mit verständlichen Namen, Mehr in Gruppen (Ich, Personen, Abrechnung, Werkstatt einrichten, Sonstiges), Datenschutz-Seite, Verbandsbezüge entfernt; keine Migration |
| 21.13.4 | 09.12.2026 | Testumgebung unter /test/ (Branch `test`, Neon-Branch „test“): eigene Datenbank, eigener Browser-Speicher, kein Push, orange TEST-Markierung; Veröffentlichen baut Live und Test zusammen |
| 21.13.3 | 08.12.2026 | Einzelstück-Zustand „frei“ heißt jetzt „in Ordnung“ (nur Anzeige); Räder in allen Auswahllisten und Ortsangaben einheitlich als „Vorname · Bezeichnung/Typ“ |
| 21.13.2 | 08.12.2026 | Ticket-Beschreibung nachträglich änderbar („ändern“ im Ticket); offene Schritte auf der Ticketkarte und in der Morgen-Benachrichtigung („· offen: Spacer, Mäntel“) (Migration) |
| 21.13.1 | 06.12.2026 | Zurück-Taste/-Geste: schließt zuerst offene Fenster (Kamera aus), dann zurück zur vorigen Ansicht samt Scrollstand; Rückfrage „Ticket verwerfen?“ bei nicht gespeichertem neuen Ticket; Schließen der App nur mit zweitem „Zurück“ innerhalb von 3 s |
| 21.13.0 | 05.12.2026 | Sportler-Tickets: höchstens 5 offene je Rad, Sportler melden bis 3 (je Rad bzw. Teil), Wunschtermin Pflicht (frühestens übermorgen), Werkstatt bestätigt mit Schritt + Zeit (sonst nach 5 Tagen verfallen), Zurückziehen, Fotos nur bis zur Bestätigung, geplante Teile mit Preis, Push „Ticket fertig“ für Sportler (Migration) |
| 21.12.1 | 03.12.2026 | Warnung „Tag zu voll“: Wochentag (Heute/Morgen) statt Datum, eigener Name und 4-h-Grenze nicht mehr angezeigt |
| 21.12.0 | 03.12.2026 | Planung nur nach Zeit: Aufwand-Stufen entfernt, Puffer = Tage bis soll fertig − Beschaffung, Warnung „Tag zu voll“ (> 4 h pro Person) 2 Tage vorher |
| 21.11.3 | 03.12.2026 | Puffer: groß 1 Tag; weitere Tickets je Person, ganz an einem Tag (4 h pro Tag und Person, nie aufgeteilt) |
| 21.11.2 | 03.12.2026 | Puffer: groß 2 statt 5 Tage, Stufe aus Schrittzeiten (≤1 h / ≤2 h), weitere Tickets bis zum selben Termin zählen mit (3 h Werkstatt/Tag) |
| 21.11.1 | 01.12.2026 | Morgen-Benachrichtigung zeigt den Radnamen statt der Radnummer |
| 21.11.0 | 27.11.2026 | Einzelstück: ein Feld „Zugeordnet an“ (Rad oder Sportler, nie beides), Serien ohne Trennung nach Sportler, „Mein Material“ mit Teilen am eigenen Rad (Migration) |
| 21.10.3 | 27.11.2026 | Einzelstück: Hinweis „Montiert am Rad von …“ bei „Fest zugeordnet an“ |
| 21.10.2 | 27.11.2026 | „Fest zugeordnet an“ aus „Serie bearbeiten“ entfernt, nur noch im Einzelstück |
| 21.10.1 | 27.11.2026 | Band-Bilder höchstens 200 mm (Druckergrenze), also 2 Etiketten à 75 mm je Bild |
| 21.10.0 | 27.11.2026 | Band-Vorlage: alle Etiketten am Stück auf einem Bild mit Schnittstrichen (höchstens 20 je Bild); Gesamtlänge in Druckliste und Druckdialog |
| 21.9.0 | 27.11.2026 | Etiketten-Art „Lagerkasten · Band 15 mm“ (75 × 15 mm): Code links, Bezeichnung groß rechts; gilt für alle Etiketten mind. 3× so lang wie hoch |
| 21.8.0 | 25.11.2026 | Sitzpositionen je Rad (Sattel, Lenker, Zeitfahraufsatz) mit Grafik, Prüf-Hinweisen, Laserjig-Haken je Lenker und Verlauf; UCI-Kategorie beim Sportler (Migration) |
| 21.7.3 | 21.11.2026 | Workflows: GitHub-Actions auf aktuelle Versionen (Node 24), App unverändert |
| 21.7.2 | 18.11.2026 | „Was ist neu?“ je Konto statt je Gerät (Migration) |
| 21.7.1 | 18.11.2026 | Löschknopf aus der Artikel-Übersicht entfernt, Löschen nur in „Artikel bearbeiten“ |
| 21.7.0 | 18.11.2026 | Artikel löschen für Fehleingaben (Knopf in der Artikel-Übersicht und im Formular, Migration) |
| 21.6.2 | 17.11.2026 | „Was ist neu?“ nur bei X.Y.0, nicht bei Patches |
| 21.6.1 | 17.11.2026 | Kategorie umbenennen repariert, Scannen ins Ticket nur für buchbare Artikel, Kostenträger-Umwandlung prüft festes Material (Migration) |
| 21.6.0 | 17.11.2026 | Sportler melden Probleme für eigenes Material, Packliste per ✕ aufräumen (auch Trainer), Etiketten ohne Standort-Kürzel (Migration) |
| 21.5.0 | 17.11.2026 | Einzelstücke fest einem Sportler zuordnen, Name/Code wählbar auf Etiketten, Name rot auf Laufradtaschen-Tag, „Mein Material“ für Sportler, Koffer-Packliste mobil (Migration) |
| 21.4.0 | 17.11.2026 | Größen für Werkstattmaterial (Bestand, Entnahme, Einpacken je Größe), Mindestbestand je Größe, „Was ist neu?“ nach Updates (Migration) |
| 21.3.0 | 14.11.2026 | Sportler und Kostenträger getrennt, eigene Rad-Nummern je Kostenträger (SN-DAS-BR-01), Eigentümer „Fahrer selbst“ (Migration) |
| 21.2.0 | 26.10.2026 | Laden in einer Anfrage (app_daten), ZXing defer, Schriften lokal, Suche entprellt, Altlasten raus (Migration) |
| 21.1.1 | 26.10.2026 | Kettenbreite: „schmal 3/32″“ → „schmal“ (Migration) |
| 21.1.0 | 26.10.2026 | Aufräumen: Baugruppe entfällt, Disziplin = Radtyp, Schaltungshersteller nicht bei Antrieb, Typ-Vorschläge (Migration) |
| 21.0.0 | 26.10.2026 | Vorgaben und eigene Einträge (Radtypen, Kategorien, Tag-Gruppen, Merkmale), Lagerort am Rad, Merkmal-Filter (Migration) |
| 20.9.0 | 21.10.2026 | Übergreifende Tags und Marken vielen auf einmal zuordnen |
| 20.8.0 | 21.10.2026 | Übergreifende Tags (Marke, Baugruppe, Disziplin), Feld Marke am Artikel, Filter „Marke & Co.“ (Migration) |
| 20.7.2 | 14.10.2026 | Neues Ticket: Arbeitsaufwand nur einmal, Stufe aus Minuten berechnet |
| 20.7.1 | 09.10.2026 | Rad-Seite zeigt die Notiz des Rads an |
| 20.7.0 | 09.10.2026 | Packungsinhalt: Warenkorb und Bestellliste in ganzen Packungen (Migration) |
| 20.6.1 | 08.10.2026 | Ticket-Übersicht: nur „Alle“/„Ich“, eine Liste, Sortierung nach Termin und Aufwand |
| 20.6.0 | 08.10.2026 | Bestellliste: Sammel-Warenkorb bei Bike-Discount |
| 20.5.0 | 08.10.2026 | Ticket beim Anlegen zuweisen, Benachrichtigungen 07–18 Uhr halbstündlich (cron-job.org), neues App-Symbol, Scanner liest Strichcodes doppelt (Migration) |
| 20.4.0 | 08.10.2026 | Etiketten-Art Laufradtaschen-Tag 80 × 53 mm (A4, Schnittmarken, Nummer ohne Kürzel) |
| 20.3.0 | 08.10.2026 | Barcode ohne Standort-Kürzel (dickere Striche), höhere Striche; Scanner ohne EAN/UPC/Code 39 |
| 20.2.2 | 08.10.2026 | Scanner: Autofokus, 2-fach Zoom mit Umschalter, Abstandshinweis |
| 20.2.1 | 08.10.2026 | Scanner: Barcodes hochkant und bei ausgefranstem Thermodruck lesbar, höhere Kameraauflösung |
| 20.2.0 | 08.10.2026 | Morgen-Benachrichtigungen (Push) mit eigenen Einstellungen je Person, App installierbar (Migration) |
| 20.1.0 | 07.10.2026 | Lieferzeit in Werktagen (Mo–Fr), Standard 3 für neue Artikel, Schwerin-Bestand auf 3 (Migration, nur Daten) |
| 20.0.1 | 07.10.2026 | Nächtliche Veröffentlichung über GitHub Actions, sofort per „Run workflow“ |
| 20.0.0 | 07.10.2026 | Barcode-Etiketten, Etiketten als Bild (Handy-Drucker), Sortierung nach Nummer / letzter Änderung (Migration) |
| 19.1.0 | 07.10.2026 | Standort-Kürzel in Anzeige und Etikettentext ausgeblendet, im QR-Code bleibt es |
| 19.0.1 | 07.10.2026 | Rad-Nummern: Vorschau korrigiert, deutsche Meldung bei fehlender Datenbank-Funktion |
| 19.0.0 | 07.10.2026 | Rad-Nummern-Vorlage je Standort, Nummer ändern, eigene Nummern frei (Migration) |
| 18.0.0 | 07.10.2026 | Mehrere Rollen je Konto, Rollen ändern, Trainer legen Kategorien/Tags an (Migration) |
| 17.1.0 | 06.10.2026 | Artikelformular: Werkstatt / Bekleidung getrennt, Anfangsbestand je Größe |
| 17.0.1 | 06.10.2026 | Lager-Karte kompakter (ein Raum ausgeblendet, Bekleidung raus, keine Erklärtexte) |
| 17.0.0 | 06.10.2026 | index.html aufgeteilt (css/, lib/, js/ nach Bereichen), keine Funktionsänderung |
| 16.0.0 | 06.10.2026 | Bekleidung (Größen, Ausleihe/Rückgabe), Lager-Kacheln, Lagerorte aufgeräumt (enthält die nicht einzeln gelieferte 15.0.1) |
| 15.0.0 | 06.10.2026 | Lagerorte selbst anlegen (Räume, Koffer/Werkzeugkästen), Raum-Filter im Lager |
| 14.3.0 | 06.10.2026 | Neues Ticket aufgeräumt, Räder nach Typ klappbar, allgemeine Tickets ohne Rad |
| 14.2.0 | 06.10.2026 | Höchstens 5 Fotos pro Ticket, Fotos nach 30 Tagen löschen, Sportler: ein offenes Ticket pro Rad |
| 14.1.1 | 06.10.2026 | Anmeldung abgesichert (Sperre, deaktivierte Sportler, Rollenwechsel), Verbrauch nur eigener Standort |
| 14.1.0 | 06.10.2026 | Gesamt-Admin ohne Zugriff auf fremde Standorte, Manager von außen einladen |
| 14.0.0 | 06.10.2026 | Konten (Name + PIN), Rollen, Standorte, Codes mit Standort-Kürzel |
| 13.0.0 | 05.10.2026 | Kategorie-Namen in der Datenbank, Name bei neuer Kategorie |
| 12.0.0 | 05.10.2026 | Mehrere Einzelstücke je Ticket (z. B. Rad + Laufräder) |
| 11.0.0 | 05.10.2026 | Tags statt Unterkategorien (mehrere je Artikel/Teil) |
| 10.1.0 | 05.10.2026 | Werkstattmaterial: eigener Filter im Lager, „−“ = Entnahme |
| 10.0.0 | 05.10.2026 | Unterkategorien, Filter Kategorie → Unterkategorie |
| 9.5.0 | 05.10.2026 | Bestand direkt beim Anlegen eines Artikels |
| 9.4.1 | 05.10.2026 | Einheit als Auswahl (Stück, Paar, ml) |
| 9.4.0 | 05.10.2026 | Koffer: Menge frei eingeben, alles Fehlende auf einmal einpacken |
| 9.3.0 | 05.10.2026 | Koffer als Unterbereiche des Lagers (kein eigener Reiter mehr) |
| 9.2.0 | 04.10.2026 | Rechnung mit Briefkopf, Verwendungszweck und GiroCode |
| 9.1.0 | 04.10.2026 | Ticket-Verlauf (erledigte/stornierte Tickets ansehen) |
| 9.0.0 | 02.10.2026 | Neues Menü, Arbeitsschritte mit Teil-Abschluss, Rad-Seite, Scan überall |
| 8.1.1 | 02.10.2026 | Bugfixes: Doppeltipp, Rad-QR offline, Druckformat, Inventar-Scan u. a. |
| 8.1.0 | 02.10.2026 | Etiketten-Arten (auch rund), Druckliste/Sammel-Druck |
| 8.0.0 | 02.10.2026 | Bestellliste, QR am Rad, Etiketten, Ausgemusterte ausblenden |
| 7.0.0 | 02.10.2026 | Arbeitszeit-Schätzung, Vormerken ohne Vorrat |
| 6.2.1 | 01.10.2026 | Auswahlliste kompakter |
| 6.2.0 | 01.10.2026 | Gemeinsame Auswahlliste Rad/Einzelstück |
| 6.1.0 | 01.10.2026 | Neues Ticket mit Einzelstück, setzt „zu prüfen“ |
| 6.0.0 | 01.10.2026 | Tickets für Einzelstücke, Rad-Marke repariert |
| 5.4.0 | 01.10.2026 | Kaufdatum Monat/Jahr, Kategorien klappbar |
| 5.3.2 | 01.10.2026 | Kaufdatum-Fix, Serie bearbeiten |
| 5.3.1 | 01.10.2026 | Inventar nach Kategorie gegliedert |
| 5.3.0 | 01.10.2026 | Inventur über alle Orte in einem Durchgang |
| 5.2.0 | 01.10.2026 | Inventar: Kategorie-Menü, Serien „4×“, Löschen |
| 5.1.0 | 01.10.2026 | Einzelstücke als Serie anlegen, Feld „Wert“ entfernt |
| 5.0.1 | 01.10.2026 | Nummernvergabe über Kategorie-Auswahl |
| 5.0.0 | 01.10.2026 | Inventur-Modus, automatische Nummern, Marke, Storno, Fotos am Ticket |
| 4.0.2 | 01.10.2026 | Fehlerbehebungen, Offline-Tickets ohne Doppel, engere Zugriffsrechte |
| 4.0.1 | 01.10.2026 | Menü in der Kopfleiste, Unteroptionen klar abgesetzt, „Neu“ unter Tickets |
| 4.0.0 | 30.09.2026 | Kein Login, Namen je Gerät, Bearbeiter an Buchungen/Tickets, Löschschutz |
| 3.0.0 | 30.09.2026 | Neon statt Sheets, Stammdaten in der App, Lager wie früher, Koffer als Überblick |
| 2.0.0 | 30.09.2026 | Tickets, Orte, Koffer, Einzelgut; Arbeitsmappe + Apps Script |
| 1.x | bis 09/2026 | Materialbuchung gegen die alte Lager-Mappe |
