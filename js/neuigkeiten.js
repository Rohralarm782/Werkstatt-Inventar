/* js/neuigkeiten.js — „Was ist neu?“ (ab 21.4.0)
   Nach einem Update zeigt die App jeder Person einmal, was sich seit ihrem letzten
   Besuch geändert hat, nur die Punkte, die ihre Rolle betreffen. Gemerkt wird je
   Konto auf dem Gerät (localStorage „wNeuGesehen“: { konto_id: Version }).
   Alle Neuigkeiten: unten bei der Versionsnummer → „Was ist neu?“.

   Bei jedem Update mit spürbaren Änderungen oben in NEUIGKEITEN einen Eintrag
   ergänzen: für Nutzer geschrieben (was ändert sich für mich?), ohne Technik.
   art: "neu" | "besser" | "behoben"
   fuer: "alle" | "werkstatt" (Manager, Trainer/Mechaniker) | "manager" | "rechnen"
         (Manager, Geschäftsstelle) | "sportler" | "team" (alle außer Sportlern, ab 21.14.0)
   Reine Technik-Updates brauchen keinen Eintrag; dann erscheint nichts.
   Teil der App, geladen von index.html (Reihenfolge dort beachten). */

const NEUIGKEITEN = [
  { version:"22.19.0", datum:"2026-12-20", titel:"Neue Namen", punkte:[
    { art:"neu", fuer:"team", titel:"„Bedarf“ statt „Material“",
      text:"Der Bereich unten heißt jetzt kurz „Bedarf“, als Überschrift „Werkstattbedarf“: Lager, Bekleidung, Bestellen und Inventur wie bisher." },
    { art:"neu", fuer:"alle", titel:"„Ausrüstung“ statt „Einzelstücke“",
      text:"Nummerierte Teile wie Laufräder oder Rahmen heißen jetzt Ausrüstung bzw. Ausrüstungsteil. Unter Räder & Teile steht dafür „Ausrüstung“." }
  ]},
  { version:"22.18.0", datum:"2026-12-20", titel:"Erste Schritte", punkte:[
    { art:"neu", fuer:"manager", titel:"Einrichtungstour",
      text:"Neue Werkstätten führt die App in sechs Schritten zum Start: Lagerorte, erstes Rad, erstes Einzelstück (z. B. ein Laufrad), Material, Team und erstes Ticket. Den Fortschritt seht ihr oben in den Tickets, alle Schritte unter Mehr › Erste Schritte." },
    { art:"neu", fuer:"alle", titel:"Kurze Einführung für Neue",
      text:"Wer sich zum ersten Mal anmeldet, bekommt drei kurze Hinweise: Sportler, wo sie Probleme melden, Mechaniker, wo Tickets, „Ich“ und der Scanner sind." }
  ]},
  { version:"22.17.0", datum:"2026-12-20", titel:"Mehr beim Verleihen", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Einzelstücke verleihen",
      text:"Laufräder und andere Einzelstücke lassen sich jetzt auch ohne Rad an eine Partner-Werkstatt verleihen: am Stück auf „Verleihen …“. Es bleibt in eurer Liste und ist als verliehen markiert." },
    { art:"neu", fuer:"werkstatt", titel:"Eigene Teile am Leihrad",
      text:"An ein geliehenes Rad könnt ihr eure eigenen Teile bauen, z. B. Laufräder. Bei der Rückgabe kommen sie von selbst zurück in eure Werkstatt." },
    { art:"neu", fuer:"werkstatt", titel:"Ticket an den Eigentümer abgeben",
      text:"Ist an einem geliehenen Rad etwas, das der Eigentümer machen soll, gebt ihr das Ticket im Ticket mit „An … abgeben“ weiter. Dort entsteht ein neues Ticket, eures wird storniert." },
    { art:"neu", fuer:"manager", titel:"Eigentum übertragen",
      text:"Verliehenes kann ganz an den Partner übergehen: am Rad „Eigentum übertragen …“. Nimmt der Partner an, gehört es ihm und bekommt sein Kürzel. Die QR-Etiketten gelten weiter." },
    { art:"neu", fuer:"manager", titel:"Erinnerung an die Rückgabe",
      text:"Mit Benachrichtigungen bekommt ihr zwei Tage vor dem gewünschten Rückgabedatum eines geliehenen Rads einen Hinweis." }
  ]},
  { version:"22.16.0", datum:"2026-12-19", titel:"Einladen und Verleihen per Link", punkte:[
    { art:"neu", fuer:"manager", titel:"Team per Link einladen",
      text:"Unter Mehr › Team › Neues Konto gibt es „Per Link einladen“. Die Person öffnet den Link, gibt Namen und E-Mail ein und ist mit dem Code aus der E-Mail drin. Kein Code-Abtippen mehr." },
    { art:"neu", fuer:"werkstatt", titel:"Verleihen an neue Werkstätten",
      text:"Beim Verleihen gibt es „Andere Werkstatt (per Link)“. Den Link schickst du der anderen Werkstatt; nimmt deren Werkstatt-Manager an, seid ihr Partner und die Räder stehen bei ihr unter „Geliehen“." }
  ]},
  { version:"22.15.0", datum:"2026-12-18", titel:"Tickets an den Zuständigen", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"An den Zuständigen geben",
      text:"Hat ein Rad oder Sportler einen zuständigen Mechaniker, fragt die App beim Anlegen eines Tickets kurz: an ihn geben oder offen lassen. Er muss es erst annehmen, bis dahin bleibt es für alle offen. Auch später im Ticket geht „An jemanden geben“." },
    { art:"neu", fuer:"werkstatt", titel:"Annehmen oder ablehnen",
      text:"Wurde dir ein Ticket angeboten, steht es oben in der Ticketliste und in der Glocke. Annehmen legt es zu dir in Arbeit. Bist du z. B. im Urlaub, lehnst du ab, dann bleibt es offen, und wer gefragt hat, sieht das in der Glocke." }
  ]},
  { version:"22.14.0", datum:"2026-12-18", titel:"Inventur nebenbei, mehrere Räder", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Kurz nachzählen beim Scannen",
      text:"Scannst du einen Artikel, der länger nicht gezählt wurde, fragt die App oben auf der Artikel-Seite kurz nach: „Stimmt“, „Andere Menge“ oder „Später“. So bleibt der Bestand aktuell, ohne große Inventur." },
    { art:"neu", fuer:"manager", titel:"Intervall einstellen",
      text:"Unter Mehr › Inventur nebenbei legst du fest, nach wie vielen Tagen nachgefragt wird (Standard 90 Tage) oder schaltest es aus." },
    { art:"besser", fuer:"werkstatt", titel:"Etiketten bleiben gültig",
      text:"Neue Etiketten für Räder und Teile funktionieren auch dann weiter, wenn du später die Nummer änderst. Schon aufgeklebte Etiketten findet die App ebenfalls nach einer Nummernänderung." },
    { art:"neu", fuer:"werkstatt", titel:"Mehrere Räder auf einmal",
      text:"Unter Räder › „Mehrere auswählen“ kreuzt du Räder an (oder „alle angezeigten“ nach Filter/Suche) und legst dann für alle einen Check an, z. B. vor dem Trainingslager. Jedes Rad bekommt sein eigenes Ticket. Ebenso: verleihen, Zuständigen setzen, Etiketten drucken." }
  ]},
  { version:"22.13.0", datum:"2026-12-18", titel:"Anmeldung sicherer", punkte:[
    { art:"besser", fuer:"alle", titel:"Kürzere Sperre nach falschen Passwörtern",
      text:"Nach 5 falschen Passwörtern ist ein Konto erst 1 Minute gesperrt, beim nächsten Mal 5, danach höchstens 15 Minuten. Mit dem E-Mail-Code kommst du auch während einer Sperre sofort hinein, wenn deine E-Mail hinterlegt ist. Wer noch eine alte PIN hat: Sie gilt nur noch bis 28. Februar 2027 – einfach einmal anmelden und ein Passwort festlegen." },
    { art:"neu", fuer:"manager", titel:"Konten entsperren",
      text:"Unter Mehr › Team steht bei einem gesperrten Konto „Entsperren“. Das Passwort bleibt dabei gültig. Sperren erscheinen außerdem in der Glocke oben und im Änderungsprotokoll." }
  ]},
  { version:"22.12.0", datum:"2026-12-18", titel:"Passwort statt PIN", punkte:[
    { art:"neu", fuer:"alle", titel:"Anmelden mit Passwort",
      text:"Die App nutzt jetzt Passwörter statt PINs aus Ziffern. Wer noch eine PIN hat, tippt sie einfach ins Passwortfeld und legt danach gleich ein neues Passwort fest. Ändern geht jederzeit oben rechts unter deinem Namen › „Passwort ändern“." }
  ]},
  { version:"22.9.0", datum:"2026-12-18", titel:"Demo-Werkstatt", punkte:[
    { art:"neu", fuer:"manager", titel:"Demo zum Ausprobieren",
      text:"Wer die App erst kennenlernen möchte, tippt auf der Anmeldeseite auf „Demo-Werkstatt ansehen“ (oder öffnet den Link mit #demo am Ende). Dort ist alles mit Beispieldaten gefüllt und lässt sich gefahrlos ausprobieren; jede Nacht wird die Demo zurückgesetzt. Mit euren echten Daten hat sie nichts zu tun." }
  ]},
  { version:"22.8.0", datum:"2026-12-16", titel:"Defekt-Anhänger", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Anhänger an defektes Material",
      text:"Wiederverwendbare Anhänger mit QR-Code (z. B. aus dem 3D-Drucker) zeigen, dass etwas defekt ist. Beim neuen Ticket „Defekt-Anhänger“ wählen oder scannen, im Ticket lässt er sich auch nachträglich anhängen. Scannen führt direkt zum Ticket, auch mit der normalen Handykamera. Nach dem Abschließen ist der Anhänger wieder frei." },
    { art:"neu", fuer:"manager", titel:"Anhänger anlegen und drucken",
      text:"Unter Mehr › Defekt-Anhänger legst du Anhänger an und lädst die Druckdatei herunter: 3MF für Bambu Studio (Körper weiß, Code schwarz, beidseitig) oder STL." }
  ]},
  { version:"22.7.0", datum:"2026-12-14", titel:"Nummern je Größe", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Kettenblätter, Ritzel & Co. je Größe nummerieren",
      text:"Eine Kategorie kann ihre Einzelstücke nach einem Merkmal nummerieren, z. B. Kettenblätter nach Zähnezahl: KB-56-01, KB-56-02 … und KB-57-01 … Jede Größe zählt für sich weiter, Nachkäufe schließen direkt an. Die Kategorien Kettenblätter und Ritzel sind schon so eingestellt; für andere Kategorien geht es unter Mehr › Kategorien, Tags & Merkmale › Kategorie › „Nummern der Einzelstücke“ (Werkstatt-Manager)." },
    { art:"neu", fuer:"werkstatt", titel:"Nummer anpassen",
      text:"Passt die Nummer eines Teils nicht zu seiner Größe (z. B. Zähnezahl korrigiert), bietet die App an, es in die richtige Reihe zu setzen. Danach ein neues Etikett drucken." }
  ]},
  { version:"22.6.0", datum:"2026-12-12", titel:"Übergaben mit Teilen", punkte:[
    { art:"besser", fuer:"werkstatt", titel:"Mitgegebene Teile im Blick",
      text:"Teile, die bei einer Ausgabe mitgegeben und bei der Rücknahme nicht zurückgebucht wurden, stehen am Teil und am Rad als „laut Übergabe noch bei …“. Die Rücknahme lässt sich dort auch einzeln festhalten." },
    { art:"neu", fuer:"werkstatt", titel:"Verlauf je Teil",
      text:"Unter „Fotos, Übergaben & Verlauf“ am Einzelstück stehen jetzt alle Übergaben, an denen es beteiligt war (auch mit dem Rad), dazu Änderungen wie Rad, Ort oder Zustand und die Tickets." },
    { art:"besser", fuer:"manager", titel:"Übergaben im Änderungsprotokoll",
      text:"Das Änderungsprotokoll zeigt bei Übergaben, was an wen ausgegeben oder von wem zurückgenommen wurde, mit Zustand, Teilen und Notiz." }
  ]},
  { version:"22.4.0", datum:"2026-12-10", titel:"Neue Werkstätten, Impressum", punkte:[
    { art:"neu", fuer:"alle", titel:"Neue Werkstatt anmelden",
      text:"Andere Vereine und Teams können sich auf der Anmeldeseite unter „Neue Werkstatt anmelden“ selbst anmelden: Name, Kürzel, Kontaktperson und E-Mail-Code. Sie können sofort loslegen und sind danach als Partner für das Verleihen erreichbar." },
    { art:"neu", fuer:"alle", titel:"Impressum",
      text:"Unten auf jeder Seite und unter Mehr › Ich steht jetzt das Impressum neben dem Datenschutz." }
  ]},
  { version:"22.3.0", datum:"2026-12-10", titel:"Partner-Werkstätten, Räder verleihen", punkte:[
    { art:"neu", fuer:"manager", titel:"Partner-Werkstatt verbinden",
      text:"Öffnet der Werkstatt-Manager einer anderen Werkstatt euren Gruppen-Link (oder du deren Link), erscheint „Als Partner verbinden“. Alle Partner stehen unter Mehr › Partner-Werkstätten." },
    { art:"neu", fuer:"werkstatt", titel:"Räder verleihen",
      text:"Auf der Rad-Seite unter „Verleihen …“ bietest du einem Partner ein oder mehrere Räder an, auf Wunsch mit Rückgabedatum. Der Fahrer geht mit. Danach kannst du die Übergabe mit Fotos festhalten." },
    { art:"neu", fuer:"werkstatt", titel:"Geliehene Räder",
      text:"Nimmt eure Werkstatt ein Angebot an, stehen die Räder unter „Geliehen“ mit dem Kürzel des Eigentümers. Tickets legt ihr wie gewohnt an, Fahrer und Daten pflegt der Eigentümer. Rückgabe meldet ein Werkstatt-Manager, der Eigentümer bestätigt den Empfang." },
    { art:"neu", fuer:"manager", titel:"Entscheidungen oben in der Räder-Liste",
      text:"Leihangebote, gemeldete Rückgaben und Fahrerwechsel-Anfragen stehen oben in der Räder-Liste. Reine Hinweise kommen in die Glocke." },
    { art:"neu", fuer:"manager", titel:"Kostenträger mit eigener Werkstatt",
      text:"Ist ein Kostenträger selbst als Werkstatt in der App, verbindest du ihn in seinen Einstellungen mit „mit Partner verbinden“. Seine Räder gehören dann ihm und stehen bei euch als geliehen." }
  ]},
  { version:"22.2.0", datum:"2026-12-09", titel:"Fotos an Rädern, Übergaben", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Fotos an Rad und Teil",
      text:"Auf der Rad-Seite gibt es eine Karte „Fotos“ mit bis zu 3 Bildern, z. B. Rahmennummer oder Zustand. Bei Einzelstücken findest du sie unter „Fotos & Übergaben“." },
    { art:"neu", fuer:"werkstatt", titel:"Übergabe festhalten",
      text:"Stellst du ein Rad auf „beim Sportler“, fragt die App, ob du die Übergabe festhalten willst: Zustand, Notiz, mitgegebene Teile und bis zu 6 Fotos. Bei der Rücknahme siehst du die letzte Ausgabe zum Vergleich. Gespeicherte Protokolle lassen sich nur noch ergänzen." },
    { art:"neu", fuer:"sportler", titel:"Fotos deines Rads",
      text:"Hat die Werkstatt Fotos von deinem Rad gemacht, siehst du sie bei deinem Rad." }
  ]},
  { version:"22.1.0", datum:"2026-12-09", titel:"Links für Sportler, Glocke", punkte:[
    { art:"neu", fuer:"manager", titel:"Sportler per Link einladen",
      text:"Unter Sportler › Einstellungen › „Link schicken“ bekommt jeder Sportler einen persönlichen Link. Damit richtet er den Zugang mit seiner E-Mail selbst ein. Wer schon Name und PIN hat, bekommt so seine E-Mail dazu („Link zum Umstieg“)." },
    { art:"neu", fuer:"manager", titel:"Gruppen-Link",
      text:"Oben auf der Seite Sportler & Kostenträger gibt es einen Gruppen-Link, z. B. für den Gruppenchat. Sportler tragen sich damit selbst ein. Gibt es den Namen schon, wird der vorhandene Eintrag genommen." },
    { art:"neu", fuer:"team", titel:"Glocke oben",
      text:"Neben dem Scan-Knopf zeigt eine Glocke reine Hinweise, z. B. wer sich neu eingetragen hat. Entscheidungen stehen weiter oben in der Liste." }
  ]},
  { version:"22.0.0", datum:"2026-12-09", titel:"Anmelden per E-Mail, Organisationen", punkte:[
    { art:"neu", fuer:"alle", titel:"Anmelden mit E-Mail-Code",
      text:"Hinterlege oben rechts unter deinem Namen deine E-Mail-Adresse. Danach kannst du dich mit einem Code per Mail anmelden, und wenn du die PIN vergisst, setzt du sie mit dem Code einfach neu. Name und PIN funktionieren in der Übergangszeit weiter." },
    { art:"neu", fuer:"manager", titel:"E-Mail im Team eintragen",
      text:"Unter Mehr › Team kannst du bei jeder Person die E-Mail-Adresse vorab eintragen. Die Person meldet sich dann mit einem Code per Mail an; damit ist die Adresse bestätigt." },
    { art:"neu", fuer:"rechnen", titel:"Organisation und Änderungsprotokoll",
      text:"Jeder Standort gehört jetzt zu einer Organisation (z. B. Verein oder Verband). Unter Mehr › Organisation stehen Name, Kürzel, Kontakt und die Organisations-Manager. Unter Mehr › Änderungsprotokoll siehst du, wer wann was geändert hat." },
    { art:"neu", fuer:"werkstatt", titel:"Zuständiger Mechaniker",
      text:"Bei jedem Sportler lässt sich unter Einstellungen festlegen, wer für ihn zuständig ist. Am Rad kannst du unter „bearbeiten“ jemand anderen eintragen, wenn es abweicht." }
  ]},
  { version:"21.14.0", datum:"2026-12-09", titel:"Aufgeräumte Navigation", punkte:[
    { art:"besser", fuer:"werkstatt", titel:"Liste zuerst",
      text:"Material und Räder zeigen oben nur noch Suche, Ort und einen Knopf „Filter“. Filter, Kategorien und Sortierung klappen erst beim Antippen auf. Gewählte Filter stehen als kurze Zeile über der Liste und lassen sich dort zurücksetzen." },
    { art:"neu", fuer:"werkstatt", titel:"Eigene Seite für jeden Artikel",
      text:"Einen Artikel antippen oder scannen öffnet jetzt eine Seite mit Bestand, Verteilung, Bestellung, den letzten Buchungen und allen Aktionen. Zurück geht es mit „← Material“ oder der Zurück-Geste." },
    { art:"besser", fuer:"werkstatt", titel:"Räder nach Typ gruppiert",
      text:"Unter Räder stehen die Räder nach Radtyp, jede Gruppe lässt sich zuklappen. Der gewählte Filter bleibt auf dem Gerät gespeichert, so siehst du beim nächsten Öffnen gleich deine Gruppe." },
    { art:"besser", fuer:"werkstatt", titel:"Etiketten in zwei Schritten",
      text:"Beim Drucken wählst du zuerst, worauf du druckst, mit verständlichen Namen wie „A4-Bogen mit 24 Etiketten“ oder „Schmales Band für Lagerkästen“. Danach folgen Inhalt, Anzahl und Drucken. Die Kopfzeile der Laufradtaschen-Anhänger ist frei einstellbar." },
    { art:"besser", fuer:"team", titel:"Mehr neu sortiert",
      text:"Unter Mehr gibt es jetzt die Gruppen Ich, Personen, Abrechnung, Werkstatt einrichten und Sonstiges. Konten & Rollen heißen jetzt „Team“." },
    { art:"besser", fuer:"werkstatt", titel:"Rennen-Hinweis kürzer",
      text:"Fehlt vor einem Rennen etwas im Koffer, steht das nur noch als eine Zeile oben. Die Koffer stehen als kurze Zeile über der Materialliste." }
  ]},
  { version:"21.13.0", datum:"2026-12-05", titel:"Tickets von Sportlern bestätigen", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Sportler-Tickets erst bestätigen",
      text:"Pro Rad sind höchstens 5 Tickets offen; Sportler melden nur bis 3, die letzten 2 Plätze bleiben euch. Was ein Sportler meldet, steht als „zu bestätigen“ in der Liste. Teile reservieren, mindestens einen Schritt mit Minuten eintragen, dann „Bestätigen“. Erst danach lässt es sich übernehmen und abhaken. Ohne Bestätigung wird das Ticket nach 5 Tagen automatisch storniert. Die Morgen-Nachricht nennt, wie viele noch zu bestätigen sind." },
    { art:"besser", fuer:"sportler", titel:"Mehrere Tickets pro Rad",
      text:"Du kannst jetzt bis zu 3 Probleme pro Rad (bzw. Teil) gleichzeitig melden. Gib dabei immer an, bis wann du es brauchst – frühestens übermorgen." },
    { art:"neu", fuer:"sportler", titel:"Bestätigung durch die Werkstatt",
      text:"Die Werkstatt bestätigt dein Ticket innerhalb von 5 Tagen, sonst verfällt es. Bis dahin kannst du Fotos ergänzen oder es zurückziehen. Danach ist es fest eingeplant und du siehst, welche Teile geplant sind." },
    { art:"neu", fuer:"sportler", titel:"Nachricht, wenn es fertig ist",
      text:"Schalte in der App „Benachrichtigung“ ein, dann bekommst du eine Nachricht aufs Handy, sobald dein Ticket erledigt ist." }
  ]},
  { version:"21.12.0", datum:"2026-12-03", titel:"Planung nach Zeit", punkte:[
    { art:"besser", fuer:"werkstatt", titel:"Kein klein / mittel / groß mehr",
      text:"Tickets werden nur noch nach der Zeit aus den Schritten geplant. Beim Übernehmen und beim neuen Ticket gibt es keine Aufwand-Auswahl mehr. Trag bei den Schritten Minuten ein, dann stimmt die Planung." },
    { art:"besser", fuer:"werkstatt", titel:"Puffer einfacher",
      text:"Puffer = Tage bis „soll fertig“ minus Lieferzeit fehlender Teile. Am Soll-fertig-Tag selbst kann noch gearbeitet werden." },
    { art:"neu", fuer:"werkstatt", titel:"Warnung bei zu vollen Tagen",
      text:"Ist für einen Tag zu viel Arbeit geplant, warnt die App 2 Tage vorher oben in der Ticketliste, auf der Karte und im Ticket – mit Wochentag. Die Tickets bleiben an ihrem Tag." }
  ]},
  { version:"21.11.0", datum:"2026-11-27", titel:"Ein Feld: Zugeordnet an", punkte:[
    { art:"besser", fuer:"werkstatt", titel:"„Am Rad“ und „fest zugeordnet“ zusammengelegt",
      text:"Im Einzelstück gibt es nur noch „Zugeordnet an“: ein Rad (dann gilt dessen Fahrer) oder direkt ein Sportler, z. B. für die Laufradtasche. Wechselt der Fahrer am Rad, wandern die Teile mit. Serien bleiben zusammen, auch wenn die Stücke verschiedenen Sportlern gehören." },
    { art:"besser", fuer:"sportler", titel:"Mein Material",
      text:"Unter „Mein Material“ stehen jetzt auch Teile, die deinem Rad zugeordnet sind, z. B. Lenker und Laufräder." }
  ]},
  { version:"21.10.0", datum:"2026-11-27", titel:"Lagerkasten-Etiketten am Stück", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Alle Etiketten auf ein Bild",
      text:"Mit „Lagerkasten · Band 15 mm“ erzeugt „als Bild“ jetzt ein langes Bild mit allen Etiketten hintereinander und kleinen Schnittstrichen. In der Drucker-App einfügen, einmal drucken und an den Strichen schneiden." },
    { art:"neu", fuer:"werkstatt", titel:"Gesamtlänge",
      text:"Druckliste und Druckdialog zeigen, wie viel Band gebraucht wird (75 mm je Etikett)." }
  ]},
  { version:"21.9.0", datum:"2026-11-27", titel:"Etiketten für Lagerkästen", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Lagerkasten-Etikett 75 × 15 mm",
      text:"Beim Etikettendruck gibt es die Art „Lagerkasten · Band 15 mm“. Der Code steht links, die Bezeichnung groß daneben, bei langen Namen auf zwei Zeilen. Das Etikett passt auf die breiten und die schmalen Kästen. Mit dem QR-Code wird die Schrift am größten." }
  ]},
  { version:"21.8.0", datum:"2026-11-25", titel:"Sitzpositionen", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Sitzposition je Rad",
      text:"Auf der Rad-Seite gibt es „Sitzposition“: Sattelhöhe, Sattelversatz, Lenker und Vorbau in mm, bei einem montierten TT-Lenker auch Spacer, Reichweite E und Erhöhung H. Die Grafik bewegt sich mit den Werten. Jede Speicherung landet im Verlauf." },
    { art:"neu", fuer:"werkstatt", titel:"Hinweis zum Gegenprüfen",
      text:"Änderst du einen Wert am Sattel oder am Lenker, bittet die App, die zugehörigen Werte zu prüfen. Es wird nichts automatisch verschoben." },
    { art:"neu", fuer:"werkstatt", titel:"Laserjig-Haken je Lenker",
      text:"Pro Lenker bzw. Aufsatz lässt sich festhalten, ob die Werte am Laserjig bestätigt sind. Ändern sich die Lenkerwerte, ist der Haken wieder weg. Den Zeitfahraufsatz erkennt die App am Tag „TT-Lenker“, einen eigenen Lenker am Tag „Lenker“." },
    { art:"neu", fuer:"werkstatt", titel:"UCI-Kategorie beim Sportler",
      text:"Unter Mehr → Sportler & Kostenträger lässt sich die UCI-Größenkategorie (1–3) eintragen. Sie steht dann bei der Sitzposition." },
    { art:"neu", fuer:"sportler", titel:"Deine Sitzposition",
      text:"Bei deinem Rad siehst du jetzt die eingetragene Sitzposition. Ändern kann sie dein Trainer." }
  ]},
  { version:"21.7.0", datum:"2026-11-18", titel:"Artikel löschen", punkte:[
    { art:"neu", fuer:"manager", titel:"Falsch angelegte Artikel löschen",
      text:"In „Artikel bearbeiten“ gibt es „Löschen“. Gedacht für Fehleingaben. Wurde ein Artikel schon an Sportler ausgegeben, in einem Ticket verwendet oder abgerechnet, geht nur „inaktiv“." }
  ]},
  { version:"21.6.0", datum:"2026-11-17", titel:"Probleme am eigenen Material melden", punkte:[
    { art:"neu", fuer:"sportler", titel:"Problem melden für dein Material",
      text:"Unter „Mein Material“ kannst du für jedes Teil ein Problem melden und Fotos schicken, genau wie bei deinen Rädern." },
    { art:"neu", fuer:"werkstatt", titel:"Packliste aufräumen",
      text:"In der Koffer-Packliste nimmt ✕ einen Artikel heraus. Das dürfen jetzt auch Trainer und Mechaniker. Liegt davon noch etwas im Koffer, erst mit „Menge…“ zurückbuchen." },
    { art:"besser", fuer:"werkstatt", titel:"Kürzere Nummern auf Etiketten",
      text:"Auf den Etiketten steht die Nummer ohne Standort-Kürzel, z. B. LR-014 statt SN-LR-014. Der Code selbst bleibt gleich." },
    { art:"besser", fuer:"werkstatt", titel:"Tickets für Material eines Sportlers",
      text:"Ein Ticket nur für Teile, die fest einem Sportler gehören, zeigt diesen Sportler als Fahrer." }
  ]},
  { version:"21.5.0", datum:"2026-11-17", titel:"Material fest beim Sportler", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Teile fest einem Sportler zuordnen",
      text:"Im Einzelstück (oder in der Serie) gibt es „Fest zugeordnet an“, z. B. für die Laufräder in der Laufradtasche. Der Name steht auf der Karte und ist in der Suche zu finden." },
    { art:"neu", fuer:"werkstatt", titel:"Name auf dem Etikett",
      text:"Beim Etikettendruck per Häkchen wählen: mit Name und mit Code. Ohne Code stehen nur Nummer und Name groß drauf. Auf dem Laufradtaschen-Tag steht der Name rot unter dem Typ. Bei Rädern ist es der aktuelle Fahrer." },
    { art:"behoben", fuer:"werkstatt", titel:"Koffer-Packliste auf dem Handy",
      text:"Die Packliste passt wieder auf schmale Bildschirme. Die Knöpfe +1, −1 und „Menge…“ stehen dort unter dem Artikel." },
    { art:"neu", fuer:"sportler", titel:"Mein Material",
      text:"Teile, die dir fest zugeordnet sind, z. B. deine Laufräder, siehst du jetzt unter „Mein Material“." }
  ]},
  { version:"21.4.0", datum:"2026-11-17", titel:"Größen für Werkstattmaterial", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Ein Artikel, mehrere Größen",
      text:"Zipper-Beutel, Kabelbinder oder Tape können Größen haben, z. B. 1 L, 3 L, 5 L. Der Bestand wird je Größe geführt. Beim „−“ und beim Einpacken in den Koffer tippst du die Größe an." },
    { art:"neu", fuer:"werkstatt", titel:"Mindestbestand je Größe",
      text:"Im Artikel steht für jede Größe ein eigener Mindestbestand. Die Bestellliste und die Morgen-Nachricht melden dann genau die Größe, die nachgekauft werden muss." },
    { art:"besser", fuer:"werkstatt", titel:"Koffer bleibt einfach",
      text:"In der Packliste steht der Artikel weiter als Ganzes, z. B. „Panzertape 2“. Darunter siehst du, welche Größen gerade im Koffer sind." }
  ]},
  { version:"21.3.0", datum:"2026-11-14", titel:"Sportler und Kostenträger getrennt", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Eigene Liste für Kostenträger",
      text:"Vereine und Verbände stehen unter Mehr → Sportler & Kostenträger in einer eigenen Liste. Bei der Fahrer-Auswahl erscheinen nur noch Sportler." },
    { art:"neu", fuer:"werkstatt", titel:"Eigentümer „Fahrer selbst“",
      text:"Gehört ein Rad dem, der es fährt, gehen neue Tickets automatisch an den aktuellen Fahrer." },
    { art:"neu", fuer:"manager", titel:"Rad-Nummern je Kostenträger",
      text:"Mit einem Kürzel beim Kostenträger bekommen seine neuen Räder eine eigene Nummernreihe, z. B. DAS-BR-01." }
  ]},
  { version:"21.2.0", datum:"2026-10-26", titel:"Schneller und ruhiger", punkte:[
    { art:"besser", fuer:"alle", titel:"Schnellerer Start",
      text:"Die App lädt ihre Daten in einem Schritt und zeigt die erste Seite früher an." },
    { art:"besser", fuer:"werkstatt", titel:"Flüssigere Suche",
      text:"Die Suche ruckelt auch auf älteren Handys nicht mehr beim Tippen." },
    { art:"besser", fuer:"alle", titel:"Schriften in der App",
      text:"Schriften werden nicht mehr bei Google geladen. Das schont den Datenschutz und klappt auch bei schlechtem Netz." }
  ]},
  { version:"21.1.0", datum:"2026-10-26", titel:"Aufgeräumte Tags", punkte:[
    { art:"besser", fuer:"werkstatt", titel:"Disziplin = Radtyp",
      text:"Die Disziplinen folgen den Radtypen des Standorts. Ein Teil ohne Disziplin passt zu allem." },
    { art:"besser", fuer:"werkstatt", titel:"Weniger doppelte Angaben",
      text:"Die Tag-Gruppe „Baugruppe“ entfällt, das sagt schon die Kategorie. Bei Antriebsteilen reicht die Marke." }
  ]},
  { version:"21.0.0", datum:"2026-10-26", titel:"Merkmale und Lagerort am Rad", punkte:[
    { art:"neu", fuer:"werkstatt", titel:"Merkmale",
      text:"Räder und Teile haben Merkmale wie Rahmengröße oder Laufraddimension. Listen lassen sich danach filtern." },
    { art:"neu", fuer:"werkstatt", titel:"Lagerort am Rad",
      text:"Bei jedem Rad steht, in welchem Raum es ist oder ob es beim Sportler ist." },
    { art:"neu", fuer:"manager", titel:"Eigene Einträge am Standort",
      text:"Eigene Radtypen, Merkmale und Tag-Gruppen anlegen und zentrale Vorgaben ausblenden." }
  ]}
];
const NEU_ART = { neu:"Neu", besser:"Verbessert", behoben:"Behoben" };
const NEU_MAX = 4;   // so viele Versionen höchstens im Fenster nach einem Update
// War auf diesem Gerät schon jemand angemeldet, bevor diese Seite geladen wurde?
const NEU_GERAET_BEKANNT = (() => { try{ return !!localStorage.getItem("wSitzungen"); }catch(e){ return false; } })();

/** Versionen vergleichen: <0, 0, >0 */
function versionVergleich(a, b){
  const x = String(a).split(".").map(Number), y = String(b).split(".").map(Number);
  for(let i = 0; i < 3; i++){ const d = (x[i] || 0) - (y[i] || 0); if(d) return d; }
  return 0;
}
/** „Was ist neu?“ gibt es nur für X.Y.0 (ab 21.6.2): Patches (X.Y.Z mit Z > 0) bekommen keinen Eintrag und kein Fenster. */
function neuStufe(v){ const x = String(v).split("."); return (x[0] || 0) + "." + (x[1] || 0) + ".0"; }
function neuIstStufe(v){ return versionVergleich(v, neuStufe(v)) === 0; }
function neuGesehenAlle(){ try{ return JSON.parse(localStorage.getItem("wNeuGesehen") || "{}") || {}; }catch(e){ return {}; } }
function neuKonto(){ const s = aktiveSitzung(); return s ? String(s.konto_id) : ""; }
/** Stand aus der Datenbank (kommt mit app_daten → ich), nur wenn ICH zum aktiven Konto gehört. */
function neuKontoStand(k){ return ICH && String(ICH.konto_id) === k ? (ICH.neu_gesehen || "") : ""; }
function neuSpaeter(a, b){ return !a ? (b || "") : !b ? a : versionVergleich(a, b) >= 0 ? a : b; }
/** Bis zu welcher Version hat dieses Konto „Was ist neu?“ gesehen? (Datenbank oder Browser, der neuere Stand) */
function neuGesehen(k){ return neuSpaeter(neuGesehenAlle()[k], neuKontoStand(k)); }
/** Stand merken: im Browser und am Konto in der Datenbank (nur vorwärts, Fehler still). */
function neuMerken(v){
  const k = neuKonto(); if(!k) return;
  v = v || APP_VERSION;
  const g = neuGesehenAlle();
  if(!g[k] || versionVergleich(g[k], v) < 0){ g[k] = v; try{ localStorage.setItem("wNeuGesehen", JSON.stringify(g)); }catch(e){} }
  const db = neuKontoStand(k);
  if(!ICH || String(ICH.konto_id) !== k || (db && versionVergleich(db, v) >= 0)) return;
  ICH.neu_gesehen = v;
  rpc("neu_gesehen_setzen", { p_version:v }).catch(() => {});   // klappt es nicht, beim nächsten Laden wieder
}
/** Betrifft der Punkt die angemeldete Person? */
function neuFuerMich(p){
  const f = p.fuer || "alle";
  if(f === "alle") return true;
  if(f === "sportler") return rolle() === "sportler";
  if(f === "team") return rolle() !== "sportler";   // alle außer Sportlern (ab 21.14.0)
  return darf(f === "werkstatt" ? "arbeiten" : f);
}
/** Versionen (neueste zuerst) mit den Punkten für diese Person; ab = nur neuer als diese Version. */
function neuVersionen(ab){
  return NEUIGKEITEN.filter(v => neuIstStufe(v.version) && (!ab || versionVergleich(v.version, ab) > 0) && versionVergleich(v.version, APP_VERSION) <= 0)
    .map(v => Object.assign({}, v, { punkte:v.punkte.filter(neuFuerMich) })).filter(v => v.punkte.length);
}
function neuDatum(d){
  const t = new Date(d + "T12:00:00");
  return isNaN(t) ? "" : t.toLocaleDateString("de-DE", { day:"numeric", month:"long", year:"numeric" });
}
function neuVersionHtml(v, mitKopf){
  return '<section class="neu-version">' +
    (mitKopf ? '<div class="neu-vkopf"><span class="neu-vnr">Version ' + esc(v.version) + '</span><span class="neu-vdatum">' + esc(neuDatum(v.datum)) + '</span></div>' : '') +
    '<h4 class="neu-vtitel">' + esc(v.titel) + '</h4><ul class="neu-liste">' +
    v.punkte.map(p => '<li><span class="neu-badge ' + esc(p.art) + '">' + esc(NEU_ART[p.art] || p.art) + '</span>' +
                      '<div><strong>' + esc(p.titel) + '</strong><p>' + esc(p.text) + '</p></div></li>').join("") +
    '</ul></section>';
}
/** Das Fenster. liste: Versionen (neueste zuerst); alle: Gesamtübersicht statt „seit deinem letzten Besuch“. */
function neuFenster(liste, alle){
  const erste = liste[0];
  let h = '<div class="neu-kopf"><div class="neu-oben">' + (alle ? 'Alle Neuigkeiten' : 'Neu in der Werkstatt-App') + '</div>' +
          '<div class="neu-gross">' + (alle ? 'Was ist neu?' : 'Version ' + esc(erste.version)) + '</div>' +
          '<div class="neu-unter">' + (alle ? 'Aktuell: Version ' + esc(APP_VERSION) : esc(neuDatum(erste.datum)) + (liste.length > 1 ? ' · mit den Neuerungen seit deinem letzten Besuch' : '')) + '</div></div>';
  h += '<div class="neu-inhalt">' + (liste.length ? liste.map((v, i) => neuVersionHtml(v, alle || i > 0)).join("") : '<p class="sub">Noch keine Einträge.</p>') + '</div>';
  h += '<div class="neu-fuss">' + (alle ? '' : '<button class="btn small link" data-a="neuAlle">Alle Neuigkeiten</button>') +
       '<span class="sp"></span><button class="btn primary" data-a="' + (alle ? 'neuSchliessen">Schließen' : 'neuGelesen">Alles klar') + '</button></div>';
  $("modal").innerHTML = '<div class="overlay" data-a="modalHintergrund"><div class="sheet neu-sheet" role="dialog" aria-label="Neuigkeiten">' + h + '</div></div>';
}
/** Nach dem Laden: Gibt es für diese Person Ungesehenes? Dann einmal zeigen. */
function neuigkeitenPruefen(){
  const k = neuKonto(); if(!k || !DB) return;
  const ab = neuGesehen(k);
  // Neues Konto (noch nie gesehen): Einrichtungstour bzw. Mini-Tour (ab 22.18.0, js/tour.js)
  if(!ab && typeof tourNeuesKonto === "function" && tourNeuesKonto()){ neuMerken(); return; }
  if(ab && versionVergleich(ab, neuStufe(APP_VERSION)) >= 0){ neuMerken(ab); return; }   // schon gesehen (ggf. Stand ans Konto übertragen)
  if(String($("modal").innerHTML).trim()) return;   // ein anderes Fenster ist offen → beim nächsten Laden
  // Noch kein Stand (weder Konto noch Browser): auf einem neuen Gerät nichts zeigen, sonst nur die aktuelle Version
  const liste = ab ? neuVersionen(ab).slice(0, NEU_MAX)
                   : NEU_GERAET_BEKANNT ? neuVersionen(null).filter(v => v.version === neuStufe(APP_VERSION)) : [];
  if(!liste.length){ neuMerken(); return; }   // nichts, was diese Person betrifft
  neuFenster(liste, false);
  // Für die Nutzungsauswertung: Fenster ging von selbst auf (ab 22.9.2)
  if(typeof nutzMerken === "function") nutzMerken({ a:"neuAuto" });
  neuMerken();
}

/* Aktionsnamen für die Nutzungsauswertung (ab 22.9.2) getrennt:
   neuAuto = Fenster ging nach einem Update von selbst auf (kein Knopf),
   neuGelesen = dort „Alles klar“, neuAlle = dort „Alle Neuigkeiten“,
   neuigkeiten = bewusst unten über „Was ist neu?“ geöffnet,
   neuSchliessen = dieses Fenster mit „Schließen“ zu. */
Object.assign(A, {
  neuigkeiten: () => neuFenster(neuVersionen(null), true),
  neuAlle: () => neuFenster(neuVersionen(null), true),
  neuGelesen: () => modalZu(),
  neuSchliessen: () => modalZu()
});
