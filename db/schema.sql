-- =====================================================================
--  Werkstatt — Datenbankschema für Neon (Data API + Neon Auth)
--
--  Stand 1.0.7 — für eine NEUE, leere Datenbank.
--  (Bestehende Datenbank: die Migrationen in db/ der Reihe nach verwenden,
--   von 13.x aus db/migration_14.0.0.sql, dann db/migration_14.1.0.sql,
--   dann db/migration_14.1.1.sql, db/migration_14.2.0.sql,
--   db/migration_14.3.0.sql, db/migration_15.0.0.sql, db/migration_16.0.0.sql,
--   db/migration_18.0.0.sql, db/migration_19.0.0.sql,
--   db/migration_20.0.0.sql, db/migration_20.1.0.sql,
--   db/migration_20.2.0.sql, db/migration_20.5.0.sql,
--   db/migration_20.7.0.sql, db/migration_20.8.0.sql,
--   db/migration_21.0.0.sql, db/migration_21.1.0.sql,
--   db/migration_21.1.1.sql, db/migration_21.2.0.sql, db/migration_21.3.0.sql,
--   db/migration_21.4.0.sql, db/migration_21.5.0.sql,
--   db/migration_21.6.0.sql, db/migration_21.6.1.sql,
--   db/migration_21.7.0.sql, db/migration_21.7.2.sql,
--   db/migration_21.8.0.sql, db/migration_21.11.0.sql,
--   db/migration_21.13.0.sql, db/migration_21.13.2.sql und danach alle
--   db/migration_22.*.sql in der Reihenfolge ihrer Nummern (22.9.0 vor 22.10.0),
--   zuletzt db/migration_1.0.7.sql.)
--
--  Einmal komplett im SQL-Editor von Neon ausführen. Ganz unten erscheint
--  der Einrichtungscode für den Gesamt-Admin. Danach:
--  Data API → "Refresh schema cache".
--
--  Zugriff: Die App holt sich bei Neon Auth einen anonymen Schlüssel und
--  schickt bei jeder Anfrage den Sitzungsschlüssel (X-Sitzung) und den
--  Standort (X-Standort) mit. Anmeldung mit Name + PIN über die Funktion
--  anmelden; was jede Rolle darf, steht im Abschnitt Zugriffsregeln.
--  Abschließen, Stornieren und alle Buchungen außer Zugängen nur über die
--  Datenbankfunktionen.
-- =====================================================================

begin;

create extension if not exists pgcrypto;

-- Anmeldung aus 3.0.0 (Neon Auth, Rolle authenticated). Seit 14.0.0 nicht
-- mehr benutzt; bleibt für Altdaten stehen, ist von außen nicht lesbar.
create table trainer (
  user_id    text primary key default (auth.user_id()),
  name       text not null,
  aktiv      boolean not null default false,
  angefragt  timestamptz not null default now()
);

-- Standorte: jeder hat eigene Daten (Lager, Sportler, Räder, Tickets,
-- Rechnungen) und einen eigenen Briefkopf, den die Geschäftsstelle pflegt.
create table standort (
  id                 bigint generated always as identity primary key,
  name               text not null unique check (trim(name) <> ''),
  kuerzel            text not null unique check (kuerzel ~ '^[A-Z]{2,3}$'),   -- vor jedem Code: SN-B-101, SN-BR-01
  aktiv              boolean not null default true,
  angelegt           timestamptz not null default now(),
  rg_empfaenger      text,      -- Zahlungsempfänger / Kontoinhaber (auch Gruß und GiroCode)
  rg_absender        text,      -- Absenderzeile über der Anschrift
  rg_kopf            text,      -- Kontaktblock rechts oben, Zeilen; die erste fett
  rg_fuss            text,      -- Fußzeile: Spalten durch eine Leerzeile getrennt
  rg_text            text,      -- Einleitungssatz über den Posten
  iban               text,
  bic                text,
  bank               text,
  zahlungsziel_tage  integer not null default 14 check (zahlungsziel_tage between 0 and 90),
  logo               text check (logo is null or length(logo) <= 400000),        -- Bild als data:-URL
  fuss_logo          text check (fuss_logo is null or length(fuss_logo) <= 400000),
  -- Rad-Nummern (ab 19.0.0): <Kürzel>-<Vorlage>-<BR|SR|…>-<Zahl>, z. B. XX-HSG-TR-BR-0042;
  -- ohne Vorlage wie bisher SN-BR-01. Setzt der Werkstatt-Manager (rad_nummern_setzen).
  -- Räder von Kostenträgern mit Kürzel: eigene Reihe SN-DAS-BR-01 (ab 21.3.0).
  rad_vorlage  text check (rad_vorlage is null or (rad_vorlage ~ '^[A-Z0-9]+(-[A-Z0-9]+){0,3}$' and length(rad_vorlage) <= 20)),
  rad_stellen  integer not null default 2 check (rad_stellen between 2 and 6)
);

-- Lagerorte je Standort (ab 15.0.0): Räume, Koffer/Werkzeugkästen und
-- (ab 16.0.0) Bekleidungslager — zählt wie ein Raum zum Lager.
-- Der Hauptraum „Werkstatt“ gibt es an jedem Standort genau einmal; er
-- lässt sich nicht umbenennen, deaktivieren oder löschen. Buchungen,
-- Tickets, Packlisten, Termine und Inventur verweisen über (Standort, Name)
-- auf den Ort — ein Umbenennen zieht dadurch überall nach.
create table lagerort (
  id           bigint generated always as identity primary key,
  standort_id  bigint not null references standort (id),
  name         text not null check (name = trim(name) and name <> '' and length(name) <= 40
                                    and name not in ('am Rad', 'ausgemustert', 'alle', 'beim Sportler') and position('|' in name) = 0),
  art          text not null check (art in ('raum', 'koffer', 'bekleidung')),   -- bekleidung ab 16.0.0
  haupt        boolean not null default false,
  aktiv        boolean not null default true,
  reihenfolge  integer not null default 0,
  constraint lagerort_standort_name_key unique (standort_id, name),
  constraint lagerort_haupt_check check (not haupt or (art = 'raum' and aktiv))
);
create unique index lagerort_ein_haupt on lagerort (standort_id) where haupt;

-- ---------------------------------------------------------------------
--  Stammdaten
-- ---------------------------------------------------------------------
-- Namensliste aus 4.0.0–13.0.0 („Wer bist du?“). Seit 14.0.0 nicht mehr
-- benutzt (Konten), bleibt mit ihren Daten stehen.
create table person (
  id     bigint generated always as identity primary key,
  name   text not null unique,
  aktiv  boolean not null default true
);

-- Sportler und Kostenträger (ab 21.3.0 getrennt über art): Kostenträger sind
-- Vereine, Verband, BSP … — sie zahlen (Rad-Eigentümer, Rechnungen), fahren
-- aber nicht und haben keinen Zugang. Mit kuerzel bekommen ihre neuen Räder
-- eine eigene Nummernreihe (SN-DAS-BR-01); setzt der Werkstatt-Manager.
create table sportler (
  id         bigint generated always as identity primary key,
  name       text not null,
  abrechnen  boolean not null default true,   -- z. B. eigener Verein: false
  aktiv      boolean not null default true,
  standort_id  bigint not null references standort (id),
  art        text not null default 'sportler' check (art in ('sportler', 'kostentraeger')),
  kuerzel    text check (kuerzel is null or kuerzel ~ '^[A-Z]{2,4}$'),
  uci_kategorie smallint check (uci_kategorie between 1 and 3),   -- UCI-Größenkategorie, nur zur Info (ab 21.8.0)
  constraint sportler_name_key unique (standort_id, name),
  constraint sportler_kuerzel_nur_kt check (kuerzel is null or art = 'kostentraeger')
);
create unique index sportler_kuerzel_eindeutig on sportler (standort_id, kuerzel) where kuerzel is not null;

-- Kategorien: der Buchstabe im Code und sein Name (O → Orga). Ab 21.0.0
-- gibt es Vorgaben (vorgabe_kategorie), die in jeden Standort übernommen werden.
create table kategorie (
  buchstabe  text not null check (buchstabe ~ '^[A-Z]{1,3}$'),
  name       text not null check (trim(name) <> ''),
  standort_id  bigint not null references standort (id),
  vorgabe    boolean not null default false,   -- zentrale Vorgabe (ab 21.0.0)
  aktiv      boolean not null default true,    -- false = am Standort ausgeblendet
  constraint kategorie_pkey primary key (standort_id, buchstabe),
  constraint kategorie_name_key unique (standort_id, name)
);

-- Tags je Kategorie-Buchstabe (L → Schlauchreifen, Schläuche, …).
-- Die Kategorie selbst ist der Buchstabe im Code; Tags sind nur eine
-- Zuordnung (mehrere je Artikel/Einzelstück möglich, siehe artikel_tag und
-- stueck_tag) — Codes und Etiketten bleiben dabei unverändert.
-- Übergreifende Tags (ab 20.8.0) haben keinen Buchstaben, sondern eine
-- Gruppe: Marke (kommt aus dem Feld „Marke“), Disziplin (= die Radtypen,
-- ab 21.1.0) und eigene Gruppen. Sie passen zu jeder Kategorie, z. B. ein
-- Schlauch (L) mit „Straße“, „Cross“ und „Schwalbe“.
create table tag (
  id          bigint generated always as identity primary key,
  buchstabe   text check (buchstabe ~ '^[A-Z]{1,3}$'),
  name        text not null check (trim(name) <> ''),
  sortierung  integer not null default 0,
  standort_id  bigint not null references standort (id),
  gruppe      text,   -- Tag-Gruppe: Name aus tag_gruppe (ab 21.0.0; Prüfung per Trigger)
  constraint tag_buchstabe_name_key unique (standort_id, buchstabe, name),
  constraint tag_art_check check ((buchstabe is null) <> (gruppe is null))
);
-- Übergreifende Tags: Name je Gruppe nur einmal (Groß-/Kleinschreibung egal)
create unique index tag_gruppe_name_key on tag (standort_id, gruppe, lower(name)) where gruppe is not null;

create table artikel (
  code             text primary key check (code ~ '^[A-Z]{2,3}-[A-Z]+-[0-9]+$'),
  name             text not null,
  einheit          text not null default 'Stück',
  preis            numeric(10,2) not null default 0 check (preis >= 0),
  mindestbestand   numeric not null default 0 check (mindestbestand >= 0),
  lieferzeit_tage  integer not null default 0 check (lieferzeit_tage >= 0),
  art              text not null default 'Stück' check (art in ('Stück', 'Vorrat', 'Pauschale')),
  verbraucht_code  text references artikel (code) on update cascade,
  verbrauch_menge  numeric check (verbrauch_menge is null or verbrauch_menge > 0),
  lieferant        text,
  bestellnummer    text,
  shop_link        text,
  aktiv            boolean not null default true,
  dauer_min        integer check (dauer_min is null or dauer_min >= 0),  -- Arbeitszeit je Stück bzw. Leistung
  standort_id  bigint not null references standort (id),
  groessen  text[] check (groessen is null or cardinality(groessen) between 1 and 40),   -- Größen: Bekleidung (ab 16.0.0), Werkstattmaterial (ab 21.4.0); sonst leer
  geaendert_am  timestamptz not null default now(),  -- letzte Änderung (ab 20.0.0, Trigger geaendert_setzen)
  packungsinhalt  numeric check (packungsinhalt is null or packungsinhalt > 0),  -- Inhalt einer Shop-Packung in der Einheit des Artikels (ab 20.7.0), z. B. 500 bei Bremsöl in ml
  marke  text,   -- Hersteller (ab 20.8.0); setzt den passenden Tag der Gruppe „Marke“
  merkmale jsonb not null default '{}'::jsonb check (jsonb_typeof(merkmale) = 'object'),   -- ab 21.0.0, siehe merkmal
  mindest_groesse jsonb check (mindest_groesse is null or jsonb_typeof(mindest_groesse) = 'object')   -- ab 21.4.0: Mindestbestand je Größe {"3 L": 2}; fehlt eine Größe, gilt mindestbestand
);
create index artikel_standort on artikel (standort_id);

create table rad (
  id              text primary key,
  bezeichnung     text not null,
  typ             text not null default 'Bahn',   -- Name aus radtyp (ab 21.0.0; Prüfung per Trigger)
  rahmennummer    text,
  groesse         text,
  eigentuemer_id  bigint references sportler (id),   -- zugleich Kostenträger für Tickets
  aktiv           boolean not null default true,
  notiz           text,
  marke           text,
  standort_id  bigint not null references standort (id),
  geaendert_am  timestamptz not null default now(),  -- letzte Änderung inkl. Fahrerwechsel (ab 20.0.0)
  ort           text,   -- Raum des Standorts oder 'beim Sportler'; leer = nicht erfasst (ab 21.0.0)
  merkmale      jsonb not null default '{}'::jsonb check (jsonb_typeof(merkmale) = 'object'),   -- ab 21.0.0
  eigentuemer_fahrer boolean not null default false,  -- „Fahrer selbst“: zahlt, wer es fährt (ab 21.3.0)
  constraint rad_eigentuemer_eins check (not (eigentuemer_fahrer and eigentuemer_id is not null))
);

-- Wer fährt welches Rad — mit Verlauf. Pro Rad gibt es höchstens einen
-- aktuellen Fahrer (gueltig_bis leer); das erzwingt der Index darunter.
create table zuordnung (
  id           bigint generated always as identity primary key,
  rad_id       text not null references rad (id) on update cascade,
  sportler_id  bigint not null references sportler (id),
  gueltig_ab   date not null default current_date,
  gueltig_bis  date,
  check (gueltig_bis is null or gueltig_bis >= gueltig_ab)
);
create unique index zuordnung_ein_aktueller_fahrer on zuordnung (rad_id) where gueltig_bis is null;

-- Nummerierte Einzelstücke: Laufräder, Rahmen, Vorbauten, Werkzeug.
create table stueck (
  nummer        text primary key,
  typ           text not null,
  detail        text,
  seriennummer  text,
  kaufdatum     date,
  wert          numeric(10,2),
  ort           text not null default 'Werkstatt',   -- Lagerort des Standorts, 'am Rad' oder 'ausgemustert' (Trigger stueck_ort)
  rad_id        text references rad (id) on update cascade,
  zustand       text not null default 'frei' check (zustand in ('frei', 'zu prüfen', 'defekt')),
  notiz         text,
  marke         text,
  check ((ort = 'am Rad') = (rad_id is not null)),
  standort_id  bigint not null references standort (id),
  geaendert_am  timestamptz not null default now(),  -- letzte Änderung (ab 20.0.0, Trigger geaendert_setzen)
  merkmale      jsonb not null default '{}'::jsonb check (jsonb_typeof(merkmale) = 'object'),   -- ab 21.0.0
  sportler_id   bigint references sportler (id),  -- direkt zugeordneter Sportler, z. B. Laufradtasche (ab 21.5.0; Trigger stueck_sportler)
  -- ab 21.11.0 eine Zuordnung: am Rad (gilt der Fahrer) oder direkt an einen Sportler, nie beides (Trigger stueck_zuordnung)
  constraint stueck_zuordnung_eins check (rad_id is null or sportler_id is null)
);
create index stueck_standort on stueck (standort_id);
create index stueck_sportler on stueck (sportler_id) where sportler_id is not null;

-- Tags der Artikel und Einzelstücke (Tags der eigenen Kategorie und
-- übergreifende Tags; geändert wird über tags_setzen / tag_zuordnen bzw.
-- beim Anlegen, Marke-Tags nur über das Feld „Marke“).
create table artikel_tag (
  code    text   not null references artikel (code) on update cascade on delete cascade,
  tag_id  bigint not null references tag (id) on delete cascade,
  primary key (code, tag_id)
);
create index artikel_tag_tag on artikel_tag (tag_id);

create table stueck_tag (
  nummer  text   not null references stueck (nummer) on update cascade on delete cascade,
  tag_id  bigint not null references tag (id) on delete cascade,
  primary key (nummer, tag_id)
);

-- Sitzpositionen (ab 21.8.0): Journal je Rad — jedes Speichern ist eine neue
-- Zeile, nichts wird überschrieben. Eine Zeile hält den Sattel (gilt fürs Rad)
-- und die Werte des Lenkers, um den es ging:
--   art 'bahn' = normaler Lenker. stueck_nummer leer = Standard-Lenker des Rads;
--                ein montiertes Stück mit Tag „Lenker“ ersetzt ihn.
--   art 'tt'   = Zeitfahraufsatz, immer ein montiertes Stück mit Tag „TT-Lenker“.
-- Maße in mm. Buchstaben in der App: SH, S (UCI), L, V, SP, E (UCI), H (UCI).
-- jig_am/jig_von: am Laserjig bestätigt (gilt für Rad + Lenker).
create table sitzposition (
  id             bigint generated always as identity primary key,
  standort_id    bigint not null references standort (id),
  rad_id         text not null references rad (id) on update cascade,
  art            text not null check (art in ('bahn', 'tt')),
  stueck_nummer  text references stueck (nummer) on update cascade on delete cascade,
  sattelhoehe    integer check (sattelhoehe between 400 and 1000),      -- SH: Tretlagermitte bis Satteloberkante
  sattelversatz  integer check (sattelversatz between 0 and 70),        -- S: Sattelspitze hinter dem Lot durchs Tretlager
  lenker_vorne   integer check (lenker_vorne between 300 and 800),      -- L: Tretlagermitte bis Lenkermitte (nur bahn)
  vorbau         integer check (vorbau between 0 and 200),              -- V: Länge
  spacer         integer check (spacer between 0 and 250),              -- SP: Spacer unter den Armschalen (nur tt)
  reichweite     integer check (reichweite between 500 and 1000),       -- E: Tretlagerachse bis Aufsatzspitze (nur tt)
  erhoehung      integer check (erhoehung between -100 and 250),        -- H: Mitte Armschale bis höchster Punkt (nur tt)
  jig_am         timestamptz,
  jig_von        text,
  notiz          text,
  angelegt       timestamptz not null default now(),
  angelegt_von   text,
  check (art = 'bahn' or stueck_nummer is not null),
  check (art = 'tt' or (spacer is null and reichweite is null and erhoehung is null)),
  check (art = 'bahn' or lenker_vorne is null),
  check ((jig_am is null) = (jig_von is null))
);
create index sitzposition_rad_idx on sitzposition (rad_id, id desc);
create index stueck_tag_tag on stueck_tag (tag_id);

-- ---------------------------------------------------------------------
--  Vorgaben und eigene Einträge (ab 21.0.0). In radtyp, tag_gruppe,
--  merkmal, merkmal_wert und merkmal_ziel heißt standort_id leer:
--  Zentrale Vorgabe, gilt an allen Standorten, ändert nur der
--  Gesamt-Admin. Sonst: eigener Eintrag dieses Standorts (Werkstatt-Manager).
--  Ein Standort kann Vorgaben ausblenden (ausblendung), aber nicht ändern.
--  Kategorien bleiben je Standort (Buchstabe im Code); die Vorgaben dazu
--  stehen in vorgabe_kategorie und werden in jeden Standort übernommen.
-- ---------------------------------------------------------------------
create table vorgabe_kategorie (
  buchstabe  text primary key check (buchstabe ~ '^[A-Z]{1,3}$'),
  name       text not null check (name = btrim(name) and name <> '')
);
create unique index vorgabe_kategorie_name_eindeutig on vorgabe_kategorie (lower(name));

-- Radtypen: Name steht in rad.typ, das Kürzel in der Rad-Nummer (SN-BR-01).
create table radtyp (
  id           bigint generated always as identity primary key,
  standort_id  bigint references standort (id),
  name         text not null check (name = btrim(name) and name <> '' and length(name) <= 30 and position('|' in name) = 0),
  kuerzel      text not null check (kuerzel ~ '^[A-Z]{2,3}$'),
  reihenfolge  integer not null default 0
);
create unique index radtyp_name_eindeutig on radtyp (coalesce(standort_id, 0), lower(name));

-- Gruppen übergreifender Tags (Marke, Disziplin, eigene); tag.gruppe = Name.
create table tag_gruppe (
  id           bigint generated always as identity primary key,
  standort_id  bigint references standort (id),
  name         text not null check (name = btrim(name) and name <> '' and length(name) <= 30 and position('|' in name) = 0),
  reihenfolge  integer not null default 0
);
create unique index tag_gruppe_name_eindeutig on tag_gruppe (coalesce(standort_id, 0), lower(name));

-- Merkmale: Eigenschaften mit genau einem Wert (Rahmengröße 52 cm).
-- Gespeichert in rad/artikel/stueck.merkmale: {"<merkmal.id>": Wert};
-- bei Auswahl ist der Wert die id aus merkmal_wert.
create table merkmal (
  id           bigint generated always as identity primary key,
  standort_id  bigint references standort (id),
  name         text not null check (name = btrim(name) and name <> '' and length(name) <= 40),
  typ          text not null check (typ in ('auswahl', 'zahl', 'text', 'janein')),
  einheit      text check (einheit is null or (einheit = btrim(einheit) and einheit <> '' and length(einheit) <= 10)),
  reihenfolge  integer not null default 0
);
create unique index merkmal_name_eindeutig on merkmal (coalesce(standort_id, 0), lower(name));

-- Werte zur Auswahl; radtyp_id gesetzt = nur bei Rädern dieses Typs (Übersetzung Bahn ≠ Straße).
create table merkmal_wert (
  id           bigint generated always as identity primary key,
  merkmal_id   bigint not null references merkmal (id) on delete cascade,
  standort_id  bigint references standort (id),
  radtyp_id    bigint references radtyp (id) on delete cascade,
  wert         text not null check (wert = btrim(wert) and wert <> '' and length(wert) <= 40),
  reihenfolge  integer not null default 0
);
create unique index merkmal_wert_eindeutig on merkmal_wert (merkmal_id, coalesce(standort_id, 0), coalesce(radtyp_id, 0), lower(wert));

-- Wo ein Merkmal abgefragt wird: bei einem Radtyp oder einer Kategorie (Buchstabe).
create table merkmal_ziel (
  id           bigint generated always as identity primary key,
  merkmal_id   bigint not null references merkmal (id) on delete cascade,
  standort_id  bigint references standort (id),
  radtyp_id    bigint references radtyp (id) on delete cascade,
  buchstabe    text check (buchstabe ~ '^[A-Z]{1,3}$'),
  reihenfolge  integer not null default 0,
  constraint merkmal_ziel_art_check check ((radtyp_id is null) <> (buchstabe is null))
);
create unique index merkmal_ziel_eindeutig on merkmal_ziel (merkmal_id, coalesce(standort_id, 0), coalesce(radtyp_id, 0), coalesce(buchstabe, ''));

-- Pflichtangaben legt jeder Standort selbst fest — auch bei Vorgaben.
create table merkmal_pflicht (
  standort_id  bigint not null references standort (id),
  ziel_id      bigint not null references merkmal_ziel (id) on delete cascade,
  primary key (standort_id, ziel_id)
);

-- Am Standort ausgeblendete Vorgaben (oder eigene Einträge).
create table ausblendung (
  standort_id  bigint not null references standort (id),
  art          text not null check (art in ('radtyp', 'tag_gruppe', 'merkmal_ziel', 'merkmal_wert')),
  objekt_id    bigint not null,
  primary key (standort_id, art, objekt_id)
);

-- ---------------------------------------------------------------------
--  Tickets
-- ---------------------------------------------------------------------
create table ticket (
  id                bigint generated always as identity primary key,
  angelegt          timestamptz not null default now(),
  rad_id            text references rad (id) on update cascade,       -- Rad und/oder Einzelstücke (ticket_stueck); beides leer = allgemeines Ticket
  fahrer_id         bigint references sportler (id),   -- Stand beim Anlegen, bleibt stehen
  problem           text not null,
  fahrbereit        boolean not null default true,
  aufwand           text not null default 'klein' check (aufwand in ('klein', 'mittel', 'groß')),
  soll_fertig       date,
  naechstmoeglich   boolean not null default false,
  anlass            text,
  kostentraeger_id  bigint references sportler (id),
  arbeitsort        text not null default 'Werkstatt',
  status            text not null default 'offen'
                    check (status in ('offen', 'angenommen', 'erledigt', 'storniert')),
  trainer_id        text default (auth.user_id()),
  erledigt_am       timestamptz,
  angelegt_von      text,
  uebernommen_von   text,
  erledigt_von      text,
  client_id         uuid unique,      -- Kennung vom Gerät, verhindert doppelte Tickets
  storniert_am      timestamptz,
  storniert_von     text,
  standort_id  bigint not null references standort (id),
  -- ab 21.13.0: vom Sportler gemeldete Tickets sind zuerst „zu bestätigen“ (bestaetigt_am leer).
  -- Die Werkstatt trägt Schritte mit Zeit (und Teile) ein und bestätigt; sonst verfällt das Ticket nach 5 Tagen.
  bestaetigt_am     timestamptz,
  bestaetigt_von    text,
  verfallen         boolean not null default false,   -- automatisch storniert, weil nicht bestätigt
  fahrer_info_am    timestamptz,                       -- Push an den Sportler (erledigt/verfallen) ist raus
  constraint ticket_arbeitsort_fkey foreign key (standort_id, arbeitsort) references lagerort (standort_id, name) on update cascade
);
create index ticket_standort on ticket (standort_id);

-- Einzelstücke eines Tickets (beliebig viele, z. B. Rad + Laufräder nach
-- einem Sturz). Geändert wird über ticket_anlegen / ticket_stuecke_aendern.
create table ticket_stueck (
  ticket_id  bigint not null references ticket (id) on delete cascade,
  nummer     text   not null references stueck (nummer) on update cascade,
  primary key (ticket_id, nummer)
);
create index ticket_stueck_nummer on ticket_stueck (nummer);

-- Arbeitsschritte eines Tickets: mit Material (code) oder als reiner Text (titel).
-- Jeder Schritt lässt sich einzeln abhaken (position_erledigen).
create table ticket_position (
  id            bigint generated always as identity primary key,
  ticket_id     bigint not null references ticket (id) on delete cascade,
  code          text references artikel (code) on update cascade,
  menge         numeric not null check (menge > 0),
  status        text not null default 'reserviert',
  titel         text,
  dauer_min     integer check (dauer_min is null or dauer_min >= 0),   -- nur für Schritte ohne Material
  erledigt_am   timestamptz,
  erledigt_von  text,
  buchung_id    bigint,                                                -- Entnahme beim Abhaken (Fremdschlüssel unten)
  constraint ticket_position_status_check check (status in ('reserviert', 'gebucht', 'erledigt', 'storniert')),
  constraint ticket_position_material_oder_text check (code is not null or coalesce(trim(titel), '') <> '')
);
create index ticket_position_offen on ticket_position (code) where status = 'reserviert';

-- ---------------------------------------------------------------------
--  Buchungen — das eine Journal, aus dem sich jeder Bestand ergibt.
--  Zugang positiv, Entnahme negativ. Eine Umbuchung sind zwei Zeilen
--  mit derselben "gruppe".
-- ---------------------------------------------------------------------
create table rechnung (
  id           bigint generated always as identity primary key,
  nummer       text not null,
  datum        date not null default current_date,
  sportler_id  bigint not null references sportler (id),
  von          date not null,
  bis          date not null,
  summe        numeric(10,2) not null default 0,
  status       text not null default 'offen' check (status in ('offen', 'bezahlt', 'storniert')),
  storniert_am   timestamptz,
  storniert_von  text,
  storno_grund   text,
  standort_id  bigint not null references standort (id),
  constraint rechnung_nummer_key unique (standort_id, nummer)
);

create table buchung (
  id           bigint generated always as identity primary key,
  zeit         timestamptz not null default now(),
  art          text not null check (art in ('zugang', 'entnahme', 'umbuchung', 'korrektur', 'storno', 'ausleihe', 'rueckgabe')),
  code         text not null references artikel (code) on update cascade,
  menge        numeric not null check (menge <> 0),
  ort          text not null,
  sportler_id  bigint references sportler (id),
  ticket_id    bigint references ticket (id),
  einzelpreis  numeric(10,2),                -- beim Buchen festgeschrieben, nie verlinkt
  abrechnen    boolean not null default false,
  rechnung_id  bigint references rechnung (id),
  gruppe       uuid,
  trainer_id   text default (auth.user_id()),
  notiz        text,
  bearbeiter   text,
  storno_von   bigint unique references buchung (id),  -- Gegenbuchung zu dieser Zeile
  standort_id  bigint not null references standort (id),
  groesse  text check (groesse is null or (groesse = trim(groesse) and groesse <> '' and length(groesse) <= 20)),   -- Bekleidung (ab 16.0.0)
  constraint buchung_ort_fkey foreign key (standort_id, ort) references lagerort (standort_id, name) on update cascade
);
create index buchung_standort on buchung (standort_id);
create index buchung_code_ort on buchung (code, ort);
create index buchung_offen on buchung (sportler_id) where abrechnen and rechnung_id is null;
alter table ticket_position add constraint ticket_position_buchung_id_fkey foreign key (buchung_id) references buchung (id);

-- ---------------------------------------------------------------------
--  Koffer und Termine — nur zur Übersicht und Warnung
-- ---------------------------------------------------------------------
create table koffer_soll (
  code  text not null references artikel (code) on update cascade,
  ort   text not null,                    -- nur Koffer (Trigger koffer_soll_ort)
  soll  numeric not null check (soll >= 0),
  primary key (code, ort),
  standort_id  bigint not null references standort (id),
  constraint koffer_soll_ort_fkey foreign key (standort_id, ort) references lagerort (standort_id, name) on update cascade
);

create table termin (
  id      bigint generated always as identity primary key,
  datum   date not null,
  name    text not null,
  koffer  text,                            -- nur Koffer (Trigger termin_koffer)
  notiz   text,
  standort_id  bigint not null references standort (id),
  constraint termin_koffer_fkey foreign key (standort_id, koffer) references lagerort (standort_id, name) on update cascade
);

-- Inventur: wann wurde was wo zuletzt gezählt
create table zaehlung (
  code         text not null references artikel (code) on update cascade,
  ort          text not null,
  gezaehlt_am  timestamptz not null default now(),
  bearbeiter   text,
  primary key (code, ort),
  standort_id  bigint not null references standort (id),
  constraint zaehlung_ort_fkey foreign key (standort_id, ort) references lagerort (standort_id, name) on update cascade
);

-- Jede übernommene Inventur einmal — die Kennung kommt vom Gerät, damit
-- ein erneutes Senden nach Funkloch nicht doppelt bucht.
create table inventur_lauf (
  id           uuid primary key,
  ort          text not null,
  gebucht      timestamptz not null default now(),
  bearbeiter   text,
  gezaehlt     integer not null,
  korrekturen  integer not null,
  standort_id  bigint not null references standort (id),
  constraint inventur_lauf_ort_fkey foreign key (standort_id, ort) references lagerort (standort_id, name) on update cascade
);
-- Bestellungen: was wurde wann bestellt; ein Zugang schließt offene Bestellungen ab
create table bestellung (
  id           bigint generated always as identity primary key,
  code         text not null references artikel (code) on update cascade,
  menge        numeric not null check (menge > 0),
  bestellt_am  timestamptz not null default now(),
  bearbeiter   text,
  erhalten_am  timestamptz,
  standort_id  bigint not null references standort (id)
);
create index bestellung_offen on bestellung (code) where erhalten_am is null;

-- Fotos am Ticket (verkleinert, als Base64-Text)
create table foto (
  id           bigint generated always as identity primary key,
  ticket_id    bigint not null references ticket (id),
  client_id    uuid unique,
  aufgenommen  timestamptz not null default now(),
  bearbeiter   text,
  mime         text not null default 'image/jpeg' check (mime in ('image/jpeg', 'image/png', 'image/webp')),
  thumb        text not null check (length(thumb) <= 150000),
  bild         text not null check (length(bild) <= 2500000)
);
create index foto_ticket on foto (ticket_id);


-- ---------------------------------------------------------------------
--  Konten und Anmeldung (PIN). Von außen nicht lesbar — nur über die
--  Funktionen anmelden, einladung_einloesen, konten_liste usw.
-- ---------------------------------------------------------------------
create table konto (
  id            bigint generated always as identity primary key,
  name          text not null check (trim(name) <> ''),
  pin_hash      text,                         -- bcrypt; leer = Einladung offen
  fehlversuche  integer not null default 0,
  gesperrt_bis  timestamptz,
  gesamt_admin  boolean not null default false,
  sportler_id   bigint unique references sportler (id),   -- nur Sportler-Konten
  aktiv         boolean not null default true,
  angelegt      timestamptz not null default now(),
  zuletzt       timestamptz,
  neu_gesehen   text                          -- „Was ist neu?“ gesehen bis Version (ab 21.7.2)
);

-- Rollen je Standort: manager | trainer | geschaeftsstelle | sportler.
-- Ab 18.0.0 auch mehrere je Standort (z. B. Trainer + Sportler); die Rechte
-- sind die Summe aller Rollen. Sportler-Rolle nur mit konto.sportler_id.
create table konto_rolle (
  konto_id     bigint not null references konto (id) on delete cascade,
  standort_id  bigint not null references standort (id),
  rolle        text not null check (rolle in ('manager', 'trainer', 'geschaeftsstelle', 'sportler')),
  primary key (konto_id, standort_id, rolle)
);

-- Einladungscode (nur als Prüfsumme gespeichert), 7 Tage gültig, einmal.
create table einladung (
  code_hash     text primary key,
  konto_id      bigint not null unique references konto (id) on delete cascade,
  gueltig_bis   timestamptz not null,
  angelegt      timestamptz not null default now(),
  angelegt_von  text
);

-- Angemeldete Geräte (Schlüssel nur als Prüfsumme gespeichert).
create table sitzung (
  token_hash   text primary key,
  konto_id     bigint not null references konto (id) on delete cascade,
  angelegt     timestamptz not null default now(),
  gueltig_bis  timestamptz not null,
  geraet       text not null default 'handy' check (geraet in ('handy', 'werkstatt', 'push'))   -- push: Morgenlauf, 15 Minuten (ab 20.2.0)
);
create index sitzung_konto on sitzung (konto_id);

-- Fehlgeschlagene Code-Eingaben (Schutz gegen Durchprobieren)
create table fehlversuch (
  id    bigint generated always as identity primary key,
  zeit  timestamptz not null default now(),
  art   text not null
);
create index fehlversuch_zeit on fehlversuch (zeit);

-- Morgen-Benachrichtigungen (ab 20.2.0): Geräte je Konto und Einstellung
-- je Konto und Standort. Nur über die push_*-Funktionen erreichbar.
create table push_geraet (
  id          bigint generated always as identity primary key,
  konto_id    bigint not null references konto (id) on delete cascade,
  endpoint    text not null unique check (endpoint ~ '^https://' and length(endpoint) <= 1000),
  p256dh      text not null check (length(p256dh) between 20 and 200),
  auth        text not null check (length(auth) between 8 and 100),
  name        text not null default 'Gerät' check (trim(name) <> '' and length(name) <= 60),
  angelegt    timestamptz not null default now(),
  zugestellt  timestamptz,                       -- letzte erfolgreiche Zustellung
  fehler      integer not null default 0         -- Fehlschläge in Folge
);
create index push_geraet_konto on push_geraet (konto_id);

create table push_einstellung (
  konto_id      bigint not null references konto (id) on delete cascade,
  standort_id   bigint not null references standort (id),
  uhrzeit       time not null default '07:30'
                constraint push_einstellung_uhrzeit_check   -- 07:00–18:00, volle und halbe Stunden (ab 20.5.0)
                check (uhrzeit between time '07:00' and time '18:00'
                       and extract(minute from uhrzeit)::int % 30 = 0 and extract(second from uhrzeit) = 0),
  tage          integer[] not null default '{1,2,3,4,5}'      -- ISO-Wochentage: 1 = Mo … 7 = So
                check (tage <@ array[1, 2, 3, 4, 5, 6, 7] and cardinality(tage) <= 7),
  dringend      boolean not null default true,     -- „sofort“ und Puffer ≤ 0 Tage
  bald          boolean not null default true,     -- Puffer 1–2 Tage
  bestellen     boolean not null default false,    -- Bestellliste nicht leer (nur Werkstatt-Manager)
  alle_tickets  boolean not null default false,    -- false = meine + noch nicht übernommene
  gesendet_am   date,                              -- Tag (Berlin), für den der Morgenlauf schon gelaufen ist
  geaendert     timestamptz not null default now(),
  primary key (konto_id, standort_id)
);

-- ---------------------------------------------------------------------
--  Sichten (laufen mit den Rechten des Aufrufers → Zugriffsregeln gelten)
-- ---------------------------------------------------------------------
create view v_bestand with (security_invoker = true) as
with b as (
  -- Räume und Bekleidungslager zusammen = Lager („frei“ kommt daraus); Koffer zählen zum Bestand, aber nicht als frei
  select bu.code,
         sum(bu.menge) filter (where l.art in ('raum', 'bekleidung')) as lager,
         sum(bu.menge) filter (where l.art = 'koffer') as koffer
  from buchung bu
  join lagerort l on l.standort_id = bu.standort_id and l.name = bu.ort
  group by bu.code
), r as (
  -- Reservierungen blockieren nur Bestand in Räumen
  select p.code, sum(p.menge) as reserviert
  from ticket_position p
  join ticket t on t.id = p.ticket_id
  join lagerort l on l.standort_id = t.standort_id and l.name = t.arbeitsort
  where p.status = 'reserviert'
    and t.status in ('offen', 'angenommen')
    and l.art = 'raum'
  group by p.code
)
select a.code, a.name, a.einheit, a.art, a.preis, a.mindestbestand, a.lieferzeit_tage, a.aktiv,
       coalesce(b.lager, 0)          as lager,
       coalesce(b.koffer, 0)         as koffer,
       coalesce(b.lager, 0) + coalesce(b.koffer, 0) as gesamt,
       coalesce(r.reserviert, 0)     as reserviert,
       coalesce(b.lager, 0) - coalesce(r.reserviert, 0) as frei,
       case
         when a.art = 'Pauschale' then 'leistung'
         when coalesce(b.lager, 0) - coalesce(r.reserviert, 0) <= 0 then 'leer'
         when coalesce(b.lager, 0) - coalesce(r.reserviert, 0) < a.mindestbestand then 'nachbestellen'
         else 'ok'
       end as status
from artikel a
left join b using (code)
left join r using (code);

-- Bestand je Artikel und Ort (nur Orte, an denen etwas liegt)
create view v_bestand_ort with (security_invoker = true) as
select code, ort, sum(menge) as menge
from buchung
group by code, ort
having sum(menge) <> 0;

-- Bestand je Artikel, Größe und Ort (ab 16.0.0; groesse null = ohne Größe)
create view v_bestand_groesse with (security_invoker = true) as
select code, groesse, ort, sum(menge) as menge
from buchung
group by code, groesse, ort
having sum(menge) <> 0;

-- Ausgeliehene Bekleidung je Sportler: Ausleihen minus Rückgaben, Stornos eingerechnet
create view v_ausgeliehen with (security_invoker = true) as
select b.sportler_id, b.code, b.groesse, -sum(b.menge) as menge,
       max(b.zeit) filter (where b.art = 'ausleihe') as seit
from buchung b
left join buchung o on o.id = b.storno_von
where coalesce(o.art, b.art) in ('ausleihe', 'rueckgabe') and b.sportler_id is not null
group by b.sportler_id, b.code, b.groesse
having sum(b.menge) <> 0;

-- ab 22.0.0 um uid, Zuständige, Eigentümer extern, Organisation ergänzt (Abschnitt Organisationen am Ende)
create view v_rad with (security_invoker = true) as
select r.id, r.bezeichnung, r.typ, r.rahmennummer, r.groesse, r.eigentuemer_id, r.aktiv, r.notiz,
       z.sportler_id as fahrer_id,
       s.name        as fahrer,
       z.gueltig_ab  as fahrer_seit,
       r.marke,
       r.geaendert_am,
       r.ort,
       r.merkmale,
       r.eigentuemer_fahrer
from rad r
left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
left join sportler s  on s.id = z.sportler_id;

create view v_koffer with (security_invoker = true) as
select k.ort, k.code, a.name, a.einheit, k.soll,
       coalesce(i.ist, 0) as ist,
       greatest(k.soll - coalesce(i.ist, 0), 0) as fehlt
from koffer_soll k
join artikel a using (code)
left join lateral (
  select sum(b.menge) as ist from buchung b where b.code = k.code and b.ort = k.ort
) i on true;


-- Offene Posten: abzurechnende Entnahmen ohne Rechnung, nicht storniert
create view v_offene_posten with (security_invoker = true) as
select b.id, b.zeit, b.code, b.menge, b.einzelpreis, b.sportler_id, b.ticket_id, b.notiz, b.bearbeiter
from buchung b
where b.art = 'entnahme' and b.abrechnen and b.rechnung_id is null
  and not exists (select 1 from buchung s where s.storno_von = b.id);

-- Aktueller Stand je Rad, Art und Lenker (ab 21.8.0): die jeweils letzte Zeile.
-- Der Sattel gilt fürs Rad: aktuell ist er in der neuesten Zeile des Rads.
create view v_sitzposition with (security_invoker = true) as
select distinct on (p.rad_id, p.art, coalesce(p.stueck_nummer, '')) p.*
from sitzposition p
order by p.rad_id, p.art, coalesce(p.stueck_nummer, ''), p.id desc;

-- ---------------------------------------------------------------------
--  Funktionen
-- ---------------------------------------------------------------------
-- ---------------------------------------------------------------------
--  Wer fragt? — Sitzung und Standort kommen als Kopfzeilen mit jeder
--  Anfrage (X-Sitzung, X-Standort). Alle Prüfungen stützen sich darauf.
-- ---------------------------------------------------------------------
create or replace function kopfzeile(p_name text) returns text
language sql stable set search_path = public, pg_temp as $$
  select nullif(nullif(current_setting('request.headers', true), '')::json ->> p_name, '');
$$;

create or replace function token_hash(p_token text) returns text
language sql immutable as $$
  select encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
$$;

-- Konto der laufenden Anfrage (gültige Sitzung, aktives Konto) oder null.
create or replace function ich_id() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select s.konto_id
    from sitzung s join konto k on k.id = s.konto_id
   where s.token_hash = token_hash(kopfzeile('x-sitzung'))
     and s.gueltig_bis > now() and k.aktiv;
$$;

create or replace function ich_name() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select name from konto where id = ich_id();
$$;

create or replace function ist_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select gesamt_admin from konto where id = ich_id()), false);
$$;

-- Der Standort aus X-Standort — nur, wenn das Konto dort eine Rolle hat.
-- Auch der Gesamt-Admin kommt nur in Standorte, in denen er eine Rolle hat;
-- die anderen verwaltet er über standorte_verwaltung, ohne ihre Daten zu sehen.
-- ab 22.0.0 neu gefasst (Organisations-Manager), siehe Abschnitt Organisationen am Ende
create or replace function akt_standort() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select st.id
    from standort st
   where st.aktiv
     and st.id = (select case when kopfzeile('x-standort') ~ '^[0-9]{1,18}$' then kopfzeile('x-standort')::bigint end)
     and exists (select 1 from konto_rolle r where r.konto_id = ich_id() and r.standort_id = st.id);
$$;

-- Rollen eines Kontos an einem Standort, die stärkste zuerst
-- (manager, trainer, geschaeftsstelle, sportler); leer = keine.
-- ab 22.0.0 neu gefasst (Organisations-Manager), siehe Abschnitt Organisationen am Ende
create or replace function rollen_von(p_konto bigint, p_standort bigint) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(r.rolle order by array_position(array['manager', 'trainer', 'geschaeftsstelle', 'sportler'], r.rolle)),
                  '{}'::text[])
    from konto_rolle r where r.konto_id = p_konto and r.standort_id = p_standort;
$$;

-- Meine Rollen am gewählten Standort (leer, wenn kein Standort).
create or replace function meine_rollen() returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select case when akt_standort() is null then '{}'::text[] else rollen_von(ich_id(), akt_standort()) end;
$$;

-- Hauptrolle (die stärkste) am gewählten Standort:
-- manager | trainer | geschaeftsstelle | sportler | null
create or replace function meine_rolle() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select (meine_rollen())[1];
$$;

-- Hat das Konto hier mindestens eine dieser Rollen? (Rechte = Summe aller Rollen)
create or replace function rolle_in(variadic p_rollen text[]) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(meine_rollen() && p_rollen, false);
$$;

-- Der Sportler hinter dem Konto, wenn es hier die Rolle Sportler hat (sonst null).
create or replace function mein_sportler() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select k.sportler_id from konto k where k.id = ich_id() and 'sportler' = any (meine_rollen());
$$;

-- „Sein“ Rad: er fährt es gerade oder es gehört ihm.
create or replace function mein_rad(p_rad text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from rad r
     where r.id = p_rad and r.standort_id = akt_standort()
       and (r.eigentuemer_id = mein_sportler()
            or exists (select 1 from zuordnung z
                        where z.rad_id = r.id and z.gueltig_bis is null and z.sportler_id = mein_sportler())));
$$;

-- Rechte in Funktionen: gibt den Standort zurück oder bricht ab.
create or replace function recht(variadic p_rollen text[]) returns bigint
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v bigint;
begin
  if ich_id() is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  v := akt_standort();
  if v is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if not rolle_in(variadic p_rollen) then raise exception 'Keine Berechtigung'; end if;
  return v;
end $$;

create or replace function recht_arbeiten() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select recht('admin', 'manager', 'trainer');
$$;
create or replace function recht_rechnen() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select recht('admin', 'manager', 'geschaeftsstelle');
$$;
create or replace function recht_manager() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select recht('admin', 'manager');
$$;

-- ---------------------------------------------------------------------
--  Codes, PINs, Sitzungen
-- ---------------------------------------------------------------------
-- 8 Zeichen ohne Verwechsler (kein 0/O, 1/I/L), als XXXX-XXXX.
create or replace function neuer_code() returns text
language plpgsql volatile set search_path = public, extensions, pg_temp as $$
declare
  z  text  := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  b  bytea := gen_random_bytes(8);
  c  text  := '';
begin
  for i in 0 .. 7 loop
    c := c || substr(z, (get_byte(b, i) % 31) + 1, 1);
    if i = 3 then c := c || '-'; end if;
  end loop;
  return c;
end $$;

create or replace function code_hash(p_code text) returns text
language sql immutable as $$
  select token_hash(regexp_replace(upper(coalesce(p_code, '')), '[^A-Z0-9]', '', 'g'));
$$;

-- Manager, Geschäftsstelle und Gesamt-Admin: 6 Ziffern, sonst 4.
create or replace function pin_laenge(p_konto bigint) returns integer
language sql stable security definer set search_path = public, pg_temp as $$
  select case when exists (select 1 from konto where id = p_konto and gesamt_admin)
                or exists (select 1 from konto_rolle where konto_id = p_konto and rolle in ('manager', 'geschaeftsstelle'))
              then 6 else 4 end;
$$;

-- Fehlertext oder null. Ab 22.11.0 ersetzt das Passwort die PIN: neu
-- gesetzt werden nur noch Passwörter (mindestens 6 Zeichen, bei Manager,
-- Geschäftsstelle und Gesamt-Admin mindestens 8; nicht nur Ziffern, nicht
-- nur Buchstaben). Alte PINs (bcrypt in pin_hash) gelten weiter, bis die
-- Person umsteigt.
create or replace function pin_fehler(p_konto bigint, p_pin text) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  m integer := case when pin_laenge(p_konto) >= 6 then 8 else 6 end;
  p text    := coalesce(p_pin, '');
begin
  if p = '' then return 'Bitte ein Passwort eingeben.'; end if;
  if p ~ '^[0-9]+$' then
    return 'Bitte ein Passwort mit Buchstaben wählen – eine PIN nur aus Ziffern geht nicht mehr.';
  end if;
  if length(p) < m then return 'Das Passwort braucht mindestens ' || m || ' Zeichen.'; end if;
  if octet_length(p) > 72 then return 'Das Passwort ist zu lang (höchstens 72 Zeichen).'; end if;
  if p ~ '^\s' or p ~ '\s$' then return 'Bitte keine Leerzeichen am Anfang oder Ende.'; end if;
  if p ~ '^(.)\1*$' then return 'Bitte nicht nur ein Zeichen wiederholen.'; end if;
  if p !~ '[0-9]' and p !~ '[^[:alpha:]]' then
    return 'Bitte neben Buchstaben auch eine Zahl oder ein Sonderzeichen verwenden.';
  end if;
  return null;
end $$;

-- Gegen Durchprobieren von Einladungscodes: höchstens 30 Fehlversuche
-- in 10 Minuten — für alle zusammen.
create or replace function zu_viele_versuche() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select count(*) >= 30 from fehlversuch where art = 'code' and zeit > now() - interval '10 minutes';
$$;
create or replace function fehlversuch_merken(p_art text) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  delete from fehlversuch where zeit < now() - interval '1 day';
  insert into fehlversuch (art) values (p_art);
$$;

create or replace function einladung_erzeugen(p_konto bigint) returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_code  text;
  v_bis   timestamptz := now() + interval '7 days';
begin
  delete from einladung where konto_id = p_konto;
  loop
    v_code := neuer_code();
    begin
      insert into einladung (code_hash, konto_id, gueltig_bis, angelegt_von)
      values (code_hash(v_code), p_konto, v_bis, ich_name());
      exit;
    exception when unique_violation then
      -- derselbe Code ist schon vergeben (äußerst selten): neuer Versuch
    end;
  end loop;
  return jsonb_build_object('code', v_code, 'gueltig_bis', v_bis);
end $$;

create or replace function sitzung_erzeugen(p_konto bigint, p_geraet text, p_bleiben boolean) returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  t      text := encode(gen_random_bytes(32), 'hex');
  v_bis  timestamptz;
  v_g    text := case when p_geraet = 'werkstatt' then 'werkstatt' else 'handy' end;
begin
  delete from sitzung where gueltig_bis < now();
  if v_g = 'werkstatt' then
    -- Werkstatt-Laptop: alle werden um 23 Uhr ausgetragen
    v_bis := ((now() at time zone 'Europe/Berlin')::date + time '23:00') at time zone 'Europe/Berlin';
    if v_bis <= now() + interval '10 minutes' then v_bis := v_bis + interval '1 day'; end if;
  elsif coalesce(p_bleiben, true) then
    v_bis := now() + interval '90 days';
  else
    v_bis := now() + interval '12 hours';
  end if;
  insert into sitzung (token_hash, konto_id, gueltig_bis, geraet) values (token_hash(t), p_konto, v_bis, v_g);
  update konto set zuletzt = now(), fehlversuche = 0, gesperrt_bis = null where id = p_konto;
  -- Erfolgreich angemeldet: frühere Sperren zählen nicht mehr
  delete from fehlversuch where art = 'sperre:' || p_konto;
  perform fotos_aufraeumen();
  return jsonb_build_object('token', t, 'gueltig_bis', v_bis);
end $$;

-- Was die App über ein Konto wissen muss
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by st.name)
               from standort st
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

-- Sportler-Konto ohne andere Rolle, dessen Sportler deaktiviert ist:
-- kommt nicht hinein. (Hat es noch eine andere Rolle, darf es weiter.)
create or replace function nur_sportler_deaktiviert(p_konto bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from konto k join sportler sp on sp.id = k.sportler_id
                  where k.id = p_konto and not sp.aktiv)
     and not exists (select 1 from konto_rolle r where r.konto_id = p_konto and r.rolle <> 'sportler');
$$;

-- ---------------------------------------------------------------------
--  Anmelden (ohne Sitzung aufrufbar)
-- ---------------------------------------------------------------------
create or replace function standorte_liste() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'kuerzel', kuerzel) order by name), '[]'::jsonb)
    from standort where aktiv;
$$;

-- Kacheln am Anmeldebildschirm: Manager, Trainer, Geschäftsstelle mit PIN.
-- Sportler stehen nicht in der Liste, sie tippen ihren Namen ein.
create or replace function anmelde_liste(p_standort bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen))
                            order by array_position(array['manager', 'trainer', 'geschaeftsstelle'], x.rollen[1]), lower(k.name)), '[]'::jsonb)
    from konto k
    cross join lateral (select rollen_von(k.id, p_standort) as rollen) x
   where k.aktiv and k.pin_hash is not null and x.rollen && array['manager', 'trainer', 'geschaeftsstelle'];
$$;

-- Fehler kommen als {ok:false, fehler:…} zurück (nicht als Abbruch),
-- damit gezählte Fehlversuche gespeichert bleiben.
-- Sperre: 5 falsche PINs → 15 Minuten; die dritte Sperre innerhalb von
-- 24 Stunden → 24 Stunden (Werkstatt-Manager hebt sie mit „neuer Code“ auf).
-- Sportler-Konten, deren Sportler deaktiviert ist, kommen nicht hinein
-- (außer sie haben noch eine andere Rolle).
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

-- Vor dem PIN-Setzen: zu wem gehört der Code?
create or replace function einladung_pruefen(p_code text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  select e.konto_id into v_k
    from einladung e join konto k on k.id = e.konto_id
   where e.code_hash = code_hash(p_code) and e.gueltig_bis > now() and k.aktiv
     and not nur_sportler_deaktiviert(k.id);
  if v_k is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Code ungültig oder abgelaufen.');
  end if;
  return jsonb_build_object('ok', true, 'name', (select name from konto where id = v_k), 'pin_laenge', pin_laenge(v_k));
end $$;

create or replace function einladung_einloesen(p_code text, p_pin text, p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_k  bigint;
  v_f  text;
  v_s  jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  select e.konto_id into v_k
    from einladung e join konto k on k.id = e.konto_id
   where e.code_hash = code_hash(p_code) and e.gueltig_bis > now() and k.aktiv
     and not nur_sportler_deaktiviert(k.id);
  if v_k is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Code ungültig oder abgelaufen.');
  end if;
  v_f := pin_fehler(v_k, p_pin);
  if v_f is not null then return jsonb_build_object('ok', false, 'fehler', v_f); end if;

  update konto set pin_hash = crypt(p_pin, gen_salt('bf', 8)), fehlversuche = 0, gesperrt_bis = null where id = v_k;
  delete from einladung where konto_id = v_k;
  delete from sitzung where konto_id = v_k;
  v_s := sitzung_erzeugen(v_k, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(v_k));
end $$;

-- Mit Sitzung: wer bin ich, wo bin ich?
create or replace function ich() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when ich_id() is null then null
              else konto_info(ich_id()) || jsonb_build_object('rolle', meine_rolle(), 'rollen', to_jsonb(meine_rollen()),
                                                              'standort_id', akt_standort()) end;
$$;

create or replace function abmelden() returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  delete from sitzung where token_hash = token_hash(kopfzeile('x-sitzung'));
$$;

create or replace function pin_aendern(p_alt text, p_neu text) returns void
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  k    konto;
  v_f  text;
begin
  select * into k from konto where id = ich_id();
  if k.id is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if k.pin_hash is null or crypt(coalesce(p_alt, ''), k.pin_hash) <> k.pin_hash then
    raise exception 'Bisheriges Passwort bzw. bisherige PIN stimmt nicht';
  end if;
  v_f := pin_fehler(k.id, p_neu);
  if v_f is not null then raise exception '%', v_f; end if;
  update konto set pin_hash = crypt(p_neu, gen_salt('bf', 8)) where id = k.id;
  -- andere Geräte abmelden, dieses bleibt
  delete from sitzung where konto_id = k.id and token_hash <> token_hash(kopfzeile('x-sitzung'));
end $$;

-- „Was ist neu?“ gesehen (ab 21.7.2): je Konto, auf allen Geräten gleich.
-- Nur vorwärts: ein Gerät mit älterer App setzt den Stand nicht zurück.
create or replace function neu_gesehen_setzen(p_version text) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update konto set neu_gesehen = p_version
   where id = ich_id()
     and p_version ~ '^\d{1,4}\.\d{1,4}\.\d{1,4}$'
     and (neu_gesehen is null
          or string_to_array(neu_gesehen, '.')::int[] < string_to_array(p_version, '.')::int[]);
$$;

-- ---------------------------------------------------------------------
--  Konten verwalten (Werkstatt-Manager, Gesamt-Admin)
-- ---------------------------------------------------------------------
create or replace function konten_liste() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
begin
  return coalesce((
    select jsonb_agg(z order by array_position(array['admin', 'manager', 'trainer', 'geschaeftsstelle', 'sportler'], z ->> 'rolle'),
                                lower(z ->> 'name'))
      from (
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen), 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', k.sportler_id,
                                  'gesperrt', coalesce(k.gesperrt_bis > now(), false)) as z
          from konto k
          cross join lateral (select rollen_von(k.id, v_st) as rollen) x
          left join einladung e on e.konto_id = k.id
         where not k.gesamt_admin and cardinality(x.rollen) > 0
        union all
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', 'admin', 'rollen', '["admin"]'::jsonb, 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', null, 'gesperrt', coalesce(k.gesperrt_bis > now(), false))
          from konto k
          left join einladung e on e.konto_id = k.id
         where k.gesamt_admin
      ) x), '[]'::jsonb);
end $$;

-- Werkstatt-Personen am gewählten Standort (aktive Konten mit Rolle Manager
-- oder Trainer), nach Name — für „Wer macht es?“ beim neuen Ticket (ab 20.5.0).
-- Nur Namen, für alle mit Werkstatt-Rolle.
create or replace function werkstatt_personen() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := akt_standort();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null or not rolle_in('admin', 'manager', 'trainer') then raise exception 'Keine Berechtigung'; end if;
  return coalesce((
    select jsonb_agg(k.name order by lower(k.name))
      from konto k
     where k.aktiv
       and exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = v_st
                                               and r.rolle in ('manager', 'trainer'))), '[]'::jsonb);
end $$;

-- Alles, was die App nach dem Start und nach jeder Änderung braucht, in einer
-- Anfrage (ab 21.2.0; vorher ~33 einzelne Abfragen). Läuft mit den Rechten
-- des Aufrufers (security invoker): Es gelten dieselben Zeilenrechte wie bei
-- den einzelnen Abfragen. „daten“ nur für Werkstatt-Manager, Trainer und
-- Geschäftsstelle; sonst null (Sportler lädt die App wie bisher einzeln).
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

-- Gibt es den Namen an diesem Standort schon (außer bei p_ausser)?
create or replace function name_vergeben(p_standort bigint, p_name text, p_ausser bigint default null) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from konto k
                  where lower(trim(k.name)) = lower(trim(p_name)) and k.id is distinct from p_ausser
                    and (k.gesamt_admin or exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = p_standort)));
$$;

-- Rollenliste bereinigen: ohne Leere und Doppelte, stärkste zuerst; unbekannte → Abbruch.
create or replace function rollen_normal(p_rollen text[]) returns text[]
language plpgsql immutable set search_path = public, pg_temp as $$
declare
  v  text[];
  x  text;
begin
  select coalesce(array_agg(r order by array_position(array['manager', 'trainer', 'geschaeftsstelle', 'sportler'], r)), '{}')
    into v
    from (select distinct trim(y) as r from unnest(coalesce(p_rollen, '{}')) y where nullif(trim(y), '') is not null) z;
  foreach x in array v loop
    if x not in ('manager', 'trainer', 'geschaeftsstelle', 'sportler') then raise exception 'Unbekannte Rolle: %', x; end if;
  end loop;
  if cardinality(v) = 0 then raise exception 'Mindestens eine Rolle wählen'; end if;
  return v;
end $$;

-- Neues Konto mit einer Rolle (p_rolle) oder mehreren (p_rollen, ab 18.0.0).
-- Mit Rolle Sportler braucht es den Sportler (p_sportler).
create or replace function konto_anlegen(p_name text, p_rolle text, p_sportler bigint default null, p_rollen text[] default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_manager();
  v_name   text   := trim(coalesce(p_name, ''));
  v_rollen text[] := rollen_normal(coalesce(p_rollen, array[p_rolle]));
  v_id     bigint;
begin
  if 'manager' = any (v_rollen) and not ist_admin() then
    raise exception 'Werkstatt-Manager lädt nur der Gesamt-Admin ein';
  end if;
  if 'sportler' = any (v_rollen) then
    if p_sportler is null then raise exception 'Sportler fehlt'; end if;
    if not exists (select 1 from sportler where id = p_sportler and standort_id = v_st) then raise exception 'Unbekannter Sportler'; end if;
    if v_name = '' then select name into v_name from sportler where id = p_sportler and standort_id = v_st; end if;
    if exists (select 1 from konto where sportler_id = p_sportler) then
      raise exception 'Hat schon einen Zugang – dort „neuer Code“ wählen';
    end if;
  else
    p_sportler := null;
  end if;
  if v_name = '' then raise exception 'Name fehlt'; end if;
  if name_vergeben(v_st, v_name) then raise exception 'Den Namen gibt es an diesem Standort schon'; end if;

  insert into konto (name, sportler_id) values (v_name, p_sportler) returning id into v_id;
  insert into konto_rolle (konto_id, standort_id, rolle) select v_id, v_st, unnest(v_rollen);
  return jsonb_build_object('konto_id', v_id, 'name', v_name) || einladung_erzeugen(v_id);
end $$;

-- Prüft, ob der Aufrufer das Konto verwalten darf; gibt dessen Hauptrolle hier zurück.
create or replace function konto_verwaltbar(p_konto bigint) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  k     konto;
  v_r   text[];
begin
  select * into k from konto where id = p_konto;
  if k.id is null then raise exception 'Unbekanntes Konto'; end if;
  if k.gesamt_admin then raise exception 'Den Gesamt-Admin nur über den Neon SQL-Editor (notfall_code)'; end if;
  v_r := rollen_von(p_konto, v_st);
  if cardinality(v_r) = 0 then raise exception 'Das Konto gehört nicht zu diesem Standort'; end if;
  if 'manager' = any (v_r) and not ist_admin() then raise exception 'Einen Werkstatt-Manager verwaltet nur der Gesamt-Admin'; end if;
  return v_r[1];
end $$;

-- PIN vergessen / neu einladen: alte PIN gilt nicht mehr, alle Geräte abgemeldet.
create or replace function konto_neuer_code(p_konto bigint) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform konto_verwaltbar(p_konto);
  update konto set pin_hash = null, fehlversuche = 0, gesperrt_bis = null where id = p_konto;
  delete from sitzung where konto_id = p_konto;
  return jsonb_build_object('konto_id', p_konto, 'name', (select name from konto where id = p_konto)) || einladung_erzeugen(p_konto);
end $$;

-- Rollen eines Kontos an diesem Standort setzen (ab 18.0.0), z. B.
-- {trainer,sportler}. Werkstatt-Manager vergibt und entzieht nur der
-- Gesamt-Admin. Für die Rolle Sportler muss das Konto mit einem Sportler
-- dieses Standorts verknüpft sein (oder p_sportler angeben); ohne die
-- Rolle wird die Verknüpfung gelöst, wenn sie nirgends mehr gebraucht wird.
-- Hat der Sportler schon einen eigenen, deaktivierten Zugang, verliert der
-- die Sportler-Rolle (so lassen sich zwei Konten zusammenführen).
-- Braucht das Konto danach eine längere PIN (Manager, Geschäftsstelle:
-- 6 Ziffern), gilt die alte nicht mehr: Rückgabe ist dann ein neuer
-- Einladungscode, sonst null.
create or replace function konto_rollen(p_konto bigint, p_rollen text[], p_sportler bigint default null) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_manager();
  v_alt    text[];
  v_neu    text[] := rollen_normal(p_rollen);
  v_sp     bigint;
  v_pin    integer;
begin
  perform konto_verwaltbar(p_konto);
  v_alt := rollen_von(p_konto, v_st);
  if ('manager' = any (v_alt)) <> ('manager' = any (v_neu)) and not ist_admin() then
    raise exception 'Werkstatt-Manager ernennt nur der Gesamt-Admin';
  end if;
  select sportler_id into v_sp from konto where id = p_konto;

  if 'sportler' = any (v_neu) then
    if p_sportler is not null and p_sportler is distinct from v_sp then
      if not exists (select 1 from sportler where id = p_sportler and standort_id = v_st) then raise exception 'Unbekannter Sportler'; end if;
      if exists (select 1 from konto where sportler_id = p_sportler and id <> p_konto and aktiv) then
        raise exception 'Der Sportler hat schon einen eigenen Zugang – den erst deaktivieren';
      end if;
      -- ein deaktivierter eigener Zugang gibt den Sportler ab (Konten zusammenführen)
      delete from konto_rolle r using konto k
       where k.sportler_id = p_sportler and k.id <> p_konto and r.konto_id = k.id and r.rolle = 'sportler';
      update konto set sportler_id = null where sportler_id = p_sportler and id <> p_konto;
      if v_sp is not null and exists (select 1 from konto_rolle where konto_id = p_konto and standort_id <> v_st and rolle = 'sportler') then
        raise exception 'Das Konto ist an einem anderen Standort schon mit einem Sportler verknüpft';
      end if;
      v_sp := p_sportler;
    end if;
    if v_sp is null then raise exception 'Für die Rolle Sportler bitte den Sportler wählen'; end if;
    if not exists (select 1 from sportler where id = v_sp and standort_id = v_st) then
      raise exception 'Der verknüpfte Sportler gehört nicht zu diesem Standort';
    end if;
  elsif not exists (select 1 from konto_rolle where konto_id = p_konto and standort_id <> v_st and rolle = 'sportler') then
    v_sp := null;
  end if;

  v_pin := pin_laenge(p_konto);
  update konto set sportler_id = v_sp where id = p_konto and sportler_id is distinct from v_sp;
  delete from konto_rolle where konto_id = p_konto and standort_id = v_st and rolle <> all (v_neu);
  insert into konto_rolle (konto_id, standort_id, rolle) select p_konto, v_st, unnest(v_neu) on conflict do nothing;

  if pin_laenge(p_konto) > v_pin and exists (select 1 from konto where id = p_konto and pin_hash is not null) then
    update konto set pin_hash = null, fehlversuche = 0, gesperrt_bis = null where id = p_konto;
    delete from sitzung where konto_id = p_konto;
    return jsonb_build_object('konto_id', p_konto, 'name', (select name from konto where id = p_konto)) || einladung_erzeugen(p_konto);
  end if;
  return null;
end $$;

-- Name, aktiv ändern. p_rolle (bis 17.x): ersetzt die Werkstatt-Rolle
-- (Manager/Trainer/Geschäftsstelle), eine Sportler-Rolle bleibt; neue
-- App-Stände nehmen konto_rollen. Rückgabe wie konto_rollen.
create or replace function konto_aendern(p_konto bigint, p_name text default null, p_rolle text default null, p_aktiv boolean default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_r   text   := konto_verwaltbar(p_konto);
  v_alt text[] := rollen_von(p_konto, v_st);
  v_neu jsonb;
begin
  if p_name is not null then
    if trim(p_name) = '' then raise exception 'Name fehlt'; end if;
    if name_vergeben(v_st, p_name, p_konto) then raise exception 'Den Namen gibt es an diesem Standort schon'; end if;
    update konto set name = trim(p_name) where id = p_konto;
  end if;
  if p_rolle is not null and p_rolle <> v_r then
    if p_rolle not in ('manager', 'trainer', 'geschaeftsstelle') then
      raise exception 'Diese Rolle lässt sich nicht ändern';
    end if;
    v_neu := konto_rollen(p_konto, array[p_rolle] || case when 'sportler' = any (v_alt) then array['sportler'] else '{}'::text[] end);
  end if;
  if p_aktiv is not null then
    update konto set aktiv = p_aktiv where id = p_konto;
    if not p_aktiv then delete from sitzung where konto_id = p_konto; end if;
  end if;
  return v_neu;
end $$;

-- „Zugang einladen“ auf der Sportler-Seite: neues Konto oder neuer Code.
create or replace function sportler_zugang(p_sportler bigint) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_k   bigint;
begin
  if not exists (select 1 from sportler where id = p_sportler and standort_id = v_st) then raise exception 'Unbekannter Sportler'; end if;
  if not exists (select 1 from sportler where id = p_sportler and aktiv) then
    raise exception 'Der Sportler ist deaktiviert – erst wieder aktivieren';
  end if;
  select id into v_k from konto where sportler_id = p_sportler;
  if v_k is null then return konto_anlegen(null, 'sportler', p_sportler); end if;
  update konto set aktiv = true where id = v_k;
  return konto_neuer_code(v_k);
end $$;

-- ---------------------------------------------------------------------
--  Standorte (Gesamt-Admin)
-- ---------------------------------------------------------------------
create or replace function standard_kategorien(p_standort bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into kategorie (standort_id, buchstabe, name, vorgabe)
    select p_standort, buchstabe, name, true from vorgabe_kategorie
  on conflict do nothing;
$$;

-- Jeder Standort hat den Hauptraum „Werkstatt“ (ab 15.0.0).
create or replace function standard_lagerorte(p_standort bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into lagerort (standort_id, name, art, haupt, reihenfolge)
  values (p_standort, 'Werkstatt', 'raum', true, 0)
  on conflict do nothing;
$$;

create or replace function standort_anlegen(p_name text, p_kuerzel text) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_id bigint;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Standorte legt nur der Gesamt-Admin an'; end if;
  if trim(coalesce(p_name, '')) = '' then raise exception 'Name fehlt'; end if;
  if upper(trim(coalesce(p_kuerzel, ''))) !~ '^[A-Z]{2,3}$' then raise exception 'Kürzel: 2 bis 3 Buchstaben A–Z'; end if;
  if exists (select 1 from standort where kuerzel = upper(trim(p_kuerzel))) then raise exception 'Das Kürzel ist schon vergeben'; end if;
  insert into standort (name, kuerzel) values (trim(p_name), upper(trim(p_kuerzel))) returning id into v_id;
  perform standard_kategorien(v_id);
  perform standard_lagerorte(v_id);
  perform disziplin_abgleich(v_id);
  return v_id;
end $$;

-- Übersicht aller Standorte für den Gesamt-Admin: nur Name, Kürzel und die
-- Werkstatt-Manager — keine Daten der Standorte.
create or replace function standorte_verwaltung() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', st.id, 'name', st.name, 'kuerzel', st.kuerzel, 'angelegt', st.angelegt,
             'meine_rolle', (rollen_von(ich_id(), st.id))[1],
             'manager', coalesce((
               select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'aktiv', k.aktiv,
                                                   'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                                   'zuletzt', k.zuletzt, 'gesperrt', coalesce(k.gesperrt_bis > now(), false))
                                order by lower(k.name))
                 from konto k
                 join konto_rolle r on r.konto_id = k.id and r.standort_id = st.id and r.rolle = 'manager'
                 left join einladung e on e.konto_id = k.id
                where not k.gesamt_admin), '[]'::jsonb))
           order by st.name)
      from standort st where st.aktiv), '[]'::jsonb);
end $$;

-- Gesamt-Admin lädt einen Werkstatt-Manager für einen Standort ein,
-- ohne selbst Zugriff auf den Standort zu haben.
create or replace function standort_manager_einladen(p_standort bigint, p_name text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_name  text := trim(coalesce(p_name, ''));
  v_id    bigint;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  if not exists (select 1 from standort where id = p_standort and aktiv) then raise exception 'Unbekannter Standort'; end if;
  if v_name = '' then raise exception 'Name fehlt'; end if;
  if name_vergeben(p_standort, v_name) then raise exception 'Den Namen gibt es an diesem Standort schon'; end if;
  insert into konto (name) values (v_name) returning id into v_id;
  insert into konto_rolle (konto_id, standort_id, rolle) values (v_id, p_standort, 'manager');
  return jsonb_build_object('konto_id', v_id, 'name', v_name) || einladung_erzeugen(v_id);
end $$;

-- Werkstatt-Manager eines beliebigen Standorts: neuer Code (PIN vergessen)
-- oder (de)aktivieren — nur Gesamt-Admin.
create or replace function manager_pruefen(p_konto bigint) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  if not exists (select 1 from konto k join konto_rolle r on r.konto_id = k.id
                  where k.id = p_konto and r.rolle = 'manager' and not k.gesamt_admin) then
    raise exception 'Kein Werkstatt-Manager';
  end if;
end $$;

create or replace function manager_neuer_code(p_konto bigint) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform manager_pruefen(p_konto);
  update konto set pin_hash = null, fehlversuche = 0, gesperrt_bis = null, aktiv = true where id = p_konto;
  delete from sitzung where konto_id = p_konto;
  return jsonb_build_object('konto_id', p_konto, 'name', (select name from konto where id = p_konto)) || einladung_erzeugen(p_konto);
end $$;

create or replace function manager_aktiv(p_konto bigint, p_aktiv boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform manager_pruefen(p_konto);
  update konto set aktiv = coalesce(p_aktiv, true) where id = p_konto;
  if not coalesce(p_aktiv, true) then delete from sitzung where konto_id = p_konto; end if;
end $$;

-- Nur im Neon SQL-Editor (keine Freigabe für die App): neuer Einladungscode
-- für ein Konto, z. B. wenn der Gesamt-Admin seine PIN vergessen hat.
-- Aufruf: select notfall_code('Hauke');
create or replace function notfall_code(p_name text) returns text
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k   bigint;
  n     integer;
  v_e   jsonb;
begin
  select count(*) into n from konto where lower(trim(name)) = lower(trim(p_name));
  if n = 0 then raise exception 'Kein Konto mit dem Namen %', p_name; end if;
  if n > 1 then raise exception 'Den Namen % gibt es mehrfach', p_name; end if;
  select id into v_k from konto where lower(trim(name)) = lower(trim(p_name));
  update konto set pin_hash = null, fehlversuche = 0, gesperrt_bis = null, aktiv = true where id = v_k;
  delete from sitzung where konto_id = v_k;
  v_e := einladung_erzeugen(v_k);
  return 'Code ' || (v_e ->> 'code') || ' für ' || p_name || ' – gültig bis '
         || to_char((v_e ->> 'gueltig_bis')::timestamptz at time zone 'Europe/Berlin', 'DD.MM.YYYY HH24:MI')
         || '. In der App „Code“ wählen und ein Passwort setzen.';
end $$;

-- ---------------------------------------------------------------------
--  Wer hat es gemacht? — immer das angemeldete Konto, nicht ein Name,
--  den die App mitschickt.
-- ---------------------------------------------------------------------
create or replace function bearbeiter_setzen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.bearbeiter := coalesce(ich_name(), new.bearbeiter);
  return new;
end $$;

create or replace function ticket_uebernahme() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- Vom Sportler gemeldet: erst bestätigen, dann übernehmen (ab 21.13.0)
  if new.status = 'angenommen' and old.status = 'offen' and new.bestaetigt_am is null then
    raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“';
  end if;
  if new.uebernommen_von is distinct from old.uebernommen_von and new.uebernommen_von is not null then
    new.uebernommen_von := coalesce(ich_name(), new.uebernommen_von);
  end if;
  return new;
end $$;

-- Zeit der letzten Änderung setzen (Anlegen und jede echte Änderung; ab 20.0.0).
create or replace function geaendert_setzen() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  -- Update ohne geänderten Wert: Zeit bleibt stehen
  if tg_op = 'UPDATE' and new.geaendert_am is not distinct from old.geaendert_am
     and (to_jsonb(new) - 'geaendert_am') = (to_jsonb(old) - 'geaendert_am') then
    return new;
  end if;
  new.geaendert_am := now();
  return new;
end $$;

-- Preise ändern nur Werkstatt-Manager (und Gesamt-Admin).
create or replace function preis_schutz() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.preis is distinct from old.preis and ich_id() is not null and not rolle_in('admin', 'manager') then
    raise exception 'Preise ändert nur der Werkstatt-Manager';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
--  Funktionen für alles, was in einem Schritt passieren muss.
--  Jede prüft zuerst Anmeldung, Rolle und Standort (recht_…) und sieht
--  nur Daten dieses Standorts. Wer bucht, steht im Konto — der mit-
--  geschickte Name (p_bearbeiter) wird ersetzt.
-- ---------------------------------------------------------------------

-- Material ausgeben — mit oder ohne Ticket. Preis wird festgeschrieben;
-- Pauschalen ziehen zusätzlich ihren hinterlegten Verbrauch ab (nur einen
-- Artikel desselben Standorts).
create or replace function material_ausgeben(
  p_code text, p_menge numeric, p_ort text default 'Werkstatt',
  p_sportler bigint default null, p_ticket bigint default null, p_notiz text default null,
  p_bearbeiter text default null, p_groesse text default null
) returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  a      artikel;
  v_abr  boolean := false;
  v_grp  uuid;
begin
  p_bearbeiter := ich_name();
  if p_menge is null or p_menge <= 0 then raise exception 'Menge muss größer als 0 sein'; end if;
  select * into a from artikel where code = p_code and standort_id = v_st;
  if not found then raise exception 'Unbekannter Artikel: %', p_code; end if;
  perform ort_pruefen(v_st, p_ort);
  -- Größen (ab 21.4.0): bei Artikeln mit Größen muss die Größe dabei sein; die prüft der Trigger groesse_pruefen
  p_groesse := nullif(btrim(p_groesse), '');
  if a.groessen is not null and p_groesse is null then raise exception 'Bitte eine Größe angeben (%)', a.name; end if;
  if p_sportler is not null then
    select abrechnen into v_abr from sportler where id = p_sportler and standort_id = v_st;
    if not found then raise exception 'Unbekannter Sportler'; end if;
  end if;
  if p_ticket is not null and not exists (select 1 from ticket where id = p_ticket and standort_id = v_st) then
    raise exception 'Ticket % nicht gefunden', p_ticket;
  end if;
  if a.art = 'Pauschale' and a.verbraucht_code is not null and a.verbrauch_menge is not null then
    if not exists (select 1 from artikel v where v.code = a.verbraucht_code and v.standort_id = v_st) then
      raise exception 'Der Verbrauch von % (%) gehört nicht zu diesem Standort – bitte am Artikel korrigieren', p_code, a.verbraucht_code;
    end if;
    v_grp := gen_random_uuid();
  end if;

  insert into buchung (art, code, groesse, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen, notiz, bearbeiter, gruppe, standort_id)
  values ('entnahme', p_code, p_groesse, -p_menge, p_ort, p_sportler, p_ticket, a.preis, coalesce(v_abr, false), p_notiz, p_bearbeiter, v_grp, v_st);

  if v_grp is not null then
    insert into buchung (art, code, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen, notiz, bearbeiter, gruppe, standort_id)
    values ('entnahme', a.verbraucht_code, -(a.verbrauch_menge * p_menge), p_ort,
            p_sportler, p_ticket, 0, false, 'Verbrauch aus ' || p_code, p_bearbeiter, v_grp, v_st);
  end if;

  return a.preis * p_menge;
end $$;

-- Material zwischen Lagerorten verschieben (zwei Buchungen).
create or replace function umbuchen(p_code text, p_menge numeric, p_von text, p_nach text,
                                    p_notiz text default null, p_bearbeiter text default null, p_groesse text default null)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  g    uuid   := gen_random_uuid();
  v_gr text[];
begin
  p_bearbeiter := ich_name();
  if p_von = p_nach then raise exception 'Von und nach sind gleich'; end if;
  if p_menge is null or p_menge <= 0 then raise exception 'Menge muss größer als 0 sein'; end if;
  select groessen into v_gr from artikel where code = p_code and standort_id = v_st;
  if not found then raise exception 'Unbekannter Artikel: %', p_code; end if;
  -- Größen (ab 21.4.0): bei Artikeln mit Größen wird je Größe umgebucht
  p_groesse := nullif(btrim(p_groesse), '');
  if v_gr is not null and p_groesse is null then raise exception 'Bitte eine Größe angeben (%)', p_code; end if;
  perform ort_pruefen(v_st, p_von);
  perform ort_pruefen(v_st, p_nach);
  insert into buchung (art, code, groesse, menge, ort, gruppe, notiz, bearbeiter, standort_id) values
    ('umbuchung', p_code, p_groesse, -p_menge, p_von,  g, p_notiz, p_bearbeiter, v_st),
    ('umbuchung', p_code, p_groesse,  p_menge, p_nach, g, p_notiz, p_bearbeiter, v_st);
end $$;

-- Inventur: gezählten Bestand eintragen, die Differenz wird gebucht.
create or replace function inventur(p_code text, p_ort text, p_gezaehlt numeric, p_bearbeiter text default null)
returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st    bigint := recht_arbeiten();
  v_ist   numeric;
  v_diff  numeric;
begin
  p_bearbeiter := ich_name();
  if p_gezaehlt is null or p_gezaehlt < 0 then raise exception 'Gezählte Menge fehlt'; end if;
  if not exists (select 1 from artikel where code = p_code and standort_id = v_st) then raise exception 'Unbekannter Artikel: %', p_code; end if;
  if exists (select 1 from artikel where code = p_code and groessen is not null) then   -- ab 21.4.0
    raise exception 'Artikel mit Größen bitte je Größe zählen (Artikel antippen → Inventur)';
  end if;
  perform ort_pruefen(v_st, p_ort);
  select coalesce(sum(menge), 0) into v_ist from buchung where code = p_code and ort = p_ort and standort_id = v_st;
  v_diff := p_gezaehlt - v_ist;
  if v_diff <> 0 then
    insert into buchung (art, code, menge, ort, notiz, bearbeiter, standort_id)
    values ('korrektur', p_code, v_diff, p_ort, 'Inventur: gezählt ' || p_gezaehlt || ', vorher ' || v_ist, p_bearbeiter, v_st);
  end if;
  insert into zaehlung (code, ort, bearbeiter, standort_id) values (p_code, p_ort, p_bearbeiter, v_st)
  on conflict (code, ort) do update set gezaehlt_am = now(), bearbeiter = excluded.bearbeiter;
  return v_diff;
end $$;

-- Ticket anlegen samt vorgemerktem Material, in einem Schritt. Kommt dieselbe
-- Kennung vom Gerät ein zweites Mal (Nachsenden nach Funkloch), gibt es kein
-- zweites Ticket. Einzelstücke: p_stuecke (Liste) und/oder p_stueck (eines).
-- Sportler dürfen Tickets für ihre eigenen Räder anlegen — ohne Material und
-- Arbeitsschritte, nur in der Werkstatt, mit Wunschtermin (frühestens
-- übermorgen) und nur, solange am Rad bzw. Teil weniger als 3 Tickets offen
-- sind (ab 21.13.0). Insgesamt höchstens 5 offene Tickets je Rad — die
-- letzten 2 Plätze bleiben der Werkstatt. Sportler-Tickets sind zuerst
-- „zu bestätigen“ (bestaetigt_am leer), Tickets der Werkstatt gelten gleich
-- als bestätigt.
-- Ab 20.5.0: p_zuweisen = Name einer Person mit Werkstatt-Rolle (Manager oder
-- Trainer) an diesem Standort — das Ticket ist dann gleich übernommen, mit
-- p_aufwand (klein | mittel | groß). Sportler können nicht zuweisen.
create or replace function ticket_anlegen(
  p_rad text, p_problem text, p_fahrbereit boolean,
  p_soll_fertig date default null, p_naechstmoeglich boolean default false,
  p_anlass text default null, p_arbeitsort text default 'Werkstatt',
  p_positionen jsonb default '[]'::jsonb, p_bearbeiter text default null,
  p_client_id uuid default null, p_stueck text default null, p_stuecke text[] default null,
  p_zuweisen text default null, p_aufwand text default null
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint;
  v_rolle    text;
  v_id       bigint;
  v_rad      text := nullif(trim(coalesce(p_rad, '')), '');
  v_fahrer   bigint;
  v_kt       bigint;
  v_pos      jsonb;
  v_stuecke  text[];
  v_fehlt    text;
  v_raeder   text[];
  v_wer      text;
  v_aufwand  text;
  v_fest     boolean;
  v_voll     text;
  v_frueh    date := (now() at time zone 'Europe/Berlin')::date + 2;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  -- Werkstatt-Rolle geht vor; sonst nur als Sportler (eigene Räder und fest zugeordnetes Material)
  v_rolle := case when rolle_in('admin', 'manager', 'trainer') then 'werkstatt'
                  when mein_sportler() is not null then 'sportler' end;
  if v_rolle is null then raise exception 'Keine Berechtigung'; end if;
  p_bearbeiter := ich_name();

  if p_client_id is not null then
    select id into v_id from ticket where client_id = p_client_id;
    if found then return v_id; end if;
  end if;

  if coalesce(trim(p_problem), '') = '' then raise exception 'Problem fehlt'; end if;

  -- Einzelstücke: beide Angaben zusammen, ohne Leere und Doppelte, Reihenfolge bleibt
  select coalesce(array_agg(n order by i), '{}') into v_stuecke
    from (select n, min(i) as i
            from unnest(coalesce(p_stuecke, '{}') || array[p_stueck]) with ordinality as x(n, i)
           where nullif(trim(n), '') is not null
           group by n) y;

  select string_agg(n, ', ') into v_fehlt
    from unnest(v_stuecke) as n where not exists (select 1 from stueck where nummer = n and standort_id = v_st);
  if v_fehlt is not null then raise exception 'Unbekanntes Ausrüstungsteil: %', v_fehlt; end if;

  -- Sportler meldet für eigenes Material (ab 21.6.0): alle Teile fest ihm zugeordnet
  v_fest := v_rolle = 'sportler' and cardinality(v_stuecke) > 0
            and not exists (select 1 from stueck where nummer = any (v_stuecke) and sportler_id is distinct from mein_sportler());

  -- Ohne Rad: stecken die Teile an genau einem Rad, gilt das Ticket für dieses Rad
  -- (nicht bei eigenem Material eines Sportlers: dann gilt es für die Teile)
  if v_rad is null and cardinality(v_stuecke) > 0 and not v_fest then
    select array_agg(distinct rad_id) into v_raeder from stueck where nummer = any (v_stuecke) and rad_id is not null;
    if cardinality(v_raeder) = 1 then v_rad := v_raeder[1]; end if;
  end if;
  -- Ohne Rad und ohne Einzelstück: allgemeines Ticket (z. B. Werkstatt aufräumen), nicht für Sportler

  if v_rolle = 'sportler' then
    p_positionen := '[]'::jsonb;
    p_arbeitsort := 'Werkstatt';
    p_naechstmoeglich := false;
    -- Wunschtermin (ab 21.13.0): Pflicht, frühestens übermorgen
    if p_soll_fertig is null then raise exception 'Bitte angeben, bis wann du es brauchst'; end if;
    if p_soll_fertig < v_frueh then
      raise exception 'Frühestens bis übermorgen (%) – für Dringendes bitte die Werkstatt direkt ansprechen', to_char(v_frueh, 'DD.MM.');
    end if;
    if v_rad is null and v_fest then
      -- Eigenes Material: nur solange pro Teil weniger als 3 Tickets offen sind (ab 21.13.0; vorher 1)
      perform pg_advisory_xact_lock(hashtext('ticket_sportler_' || mein_sportler()));
      select string_agg(n, ', ' order by n) into v_voll
        from unnest(v_stuecke) as n
       where (select count(*) from ticket t join ticket_stueck ts on ts.ticket_id = t.id
               where ts.nummer = n and t.status in ('offen', 'angenommen')) >= 3;
      if v_voll is not null then
        raise exception 'Für % sind schon 3 Tickets offen – weitere bitte direkt mit der Werkstatt', v_voll;
      end if;
    else
      if v_rad is null or not mein_rad(v_rad) then raise exception 'Tickets nur für die eigenen Räder und das eigene Material'; end if;
      if exists (select 1 from stueck where nummer = any (v_stuecke) and rad_id is distinct from v_rad) then
        raise exception 'Nur Teile, die an deinem Rad sind';
      end if;
      -- Sportler: nur solange am Rad weniger als 3 Tickets offen sind (ab 21.13.0; vorher 1)
      perform pg_advisory_xact_lock(hashtext('ticket_rad_' || v_rad));
      if (select count(*) from ticket where rad_id = v_rad and status in ('offen', 'angenommen')) >= 3 then
        raise exception 'Für dieses Rad sind schon 3 Tickets offen – weitere bitte direkt mit der Werkstatt';
      end if;
    end if;
  elsif v_rad is not null then
    -- Werkstatt: insgesamt höchstens 5 offene Tickets je Rad (ab 21.13.0)
    perform pg_advisory_xact_lock(hashtext('ticket_rad_' || v_rad));
    if (select count(*) from ticket where rad_id = v_rad and status in ('offen', 'angenommen')) >= 5 then
      raise exception 'Für dieses Rad sind schon 5 Tickets offen – erst eins abschließen oder ergänzen';
    end if;
  end if;

  p_arbeitsort := coalesce(nullif(trim(p_arbeitsort), ''), 'Werkstatt');
  perform ort_pruefen(v_st, p_arbeitsort);

  -- Gleich jemandem zuweisen (nur Werkstatt-Rolle, nur an Manager/Trainer hier)
  if v_rolle = 'werkstatt' and nullif(trim(coalesce(p_zuweisen, '')), '') is not null then
    select k.name into v_wer
      from konto k
     where k.aktiv and lower(trim(k.name)) = lower(trim(p_zuweisen))
       and exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = v_st
                                               and r.rolle in ('manager', 'trainer'))
     order by k.id limit 1;
    if v_wer is null then raise exception 'Zuweisen geht nur an Werkstatt-Personen dieses Standorts: %', p_zuweisen; end if;
    v_aufwand := coalesce(nullif(trim(coalesce(p_aufwand, '')), ''), 'klein');
    if v_aufwand not in ('klein', 'mittel', 'groß') then raise exception 'Unbekannter Aufwand: %', p_aufwand; end if;
  end if;

  if v_rad is not null then
    select sportler_id into v_fahrer from zuordnung where rad_id = v_rad and gueltig_bis is null;
    -- Kostenträger: Eigentümer des Rads; „Fahrer selbst“ = wer es gerade fährt (ab 21.3.0)
    select case when eigentuemer_fahrer then v_fahrer else eigentuemer_id end into v_kt
      from rad where id = v_rad and standort_id = v_st;
    if not found then raise exception 'Unbekanntes Rad: %', v_rad; end if;
  elsif cardinality(v_stuecke) > 0 then
    -- Nur Einzelstücke, alle fest bei einem Sportler (ab 21.6.0): er ist der Fahrer des Tickets
    select min(sportler_id) into v_fahrer from stueck where nummer = any (v_stuecke)
    having count(distinct sportler_id) = 1 and count(*) = count(sportler_id);
  end if;

  insert into ticket (rad_id, fahrer_id, problem, fahrbereit, soll_fertig, naechstmoeglich,
                      anlass, kostentraeger_id, arbeitsort, angelegt_von, client_id, standort_id,
                      status, uebernommen_von, aufwand, bestaetigt_am, bestaetigt_von)
  values (v_rad, v_fahrer, trim(p_problem), coalesce(p_fahrbereit, true), p_soll_fertig, coalesce(p_naechstmoeglich, false),
          nullif(trim(p_anlass), ''), v_kt, p_arbeitsort, p_bearbeiter, p_client_id, v_st,
          case when v_wer is null then 'offen' else 'angenommen' end, v_wer, coalesce(v_aufwand, 'klein'),
          case when v_rolle = 'werkstatt' then now() end, case when v_rolle = 'werkstatt' then p_bearbeiter end)
  on conflict (client_id) do nothing
  returning id into v_id;

  -- Gleichzeitig angekommen: das andere hat gewonnen, dessen Ticket gilt.
  if v_id is null then
    select id into v_id from ticket where client_id = p_client_id;
    return v_id;
  end if;

  insert into ticket_stueck (ticket_id, nummer) select v_id, n from unnest(v_stuecke) as n;

  -- Schritte: {"code":"A-104","menge":1} oder {"titel":"Laufrad zentrieren","dauer_min":20}
  for v_pos in select * from jsonb_array_elements(coalesce(p_positionen, '[]'::jsonb)) loop
    if nullif(v_pos ->> 'code', '') is not null
       and not exists (select 1 from artikel where code = v_pos ->> 'code' and standort_id = v_st) then
      raise exception 'Unbekannter Artikel: %', v_pos ->> 'code';
    end if;
    insert into ticket_position (ticket_id, code, titel, menge, dauer_min)
    values (v_id, nullif(v_pos ->> 'code', ''), nullif(trim(v_pos ->> 'titel'), ''),
            coalesce((v_pos ->> 'menge')::numeric, 1), (v_pos ->> 'dauer_min')::integer);
  end loop;

  -- Einzelstücke mit Ticket müssen geprüft werden: „frei“ wird zu „zu prüfen“
  -- („defekt“ bleibt „defekt“).
  update stueck set zustand = 'zu prüfen' where nummer = any (v_stuecke) and zustand = 'frei';

  return v_id;
end $$;

-- Ticket abschließen: alle noch offenen Schritte auf einmal (Material wird zur
-- Entnahme am Arbeitsort). Blockiert, solange ein Teil am Rad oder ein
-- Einzelstück des Tickets "zu prüfen" ist.
create or replace function ticket_abschliessen(p_ticket bigint, p_bearbeiter text default null) returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint := recht_arbeiten();
  t          ticket;
  p          record;
  v_summe    numeric := 0;
  v_offen    text;
  v_buchung  bigint;
begin
  p_bearbeiter := ich_name();
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status in ('erledigt', 'storniert') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.bestaetigt_am is null then raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“'; end if;

  select string_agg(nummer, ', ' order by nummer) into v_offen
    from stueck
   where (rad_id = t.rad_id or nummer in (select nummer from ticket_stueck where ticket_id = p_ticket))
     and zustand = 'zu prüfen';
  if v_offen is not null then raise exception 'Erst prüfen und freigeben: %', v_offen; end if;

  for p in select * from ticket_position
            where ticket_id = p_ticket and status = 'reserviert' order by id for update loop
    if p.code is null then
      update ticket_position set status = 'erledigt', erledigt_am = now(), erledigt_von = p_bearbeiter where id = p.id;
    else
      v_summe := v_summe + material_ausgeben(p.code, p.menge, t.arbeitsort, t.kostentraeger_id, p_ticket, null, p_bearbeiter);
      select max(id) into v_buchung from buchung where ticket_id = p_ticket and code = p.code and art = 'entnahme';
      update ticket_position set status = 'gebucht', erledigt_am = now(), erledigt_von = p_bearbeiter, buchung_id = v_buchung
       where id = p.id;
    end if;
  end loop;

  update ticket set status = 'erledigt', erledigt_am = now(), erledigt_von = p_bearbeiter where id = p_ticket;
  perform fotos_aufraeumen();
  return v_summe;
end $$;

-- Ticket stornieren: Ticket und alle Reservierungen in einem Schritt.
create or replace function ticket_stornieren(p_ticket bigint, p_bearbeiter text default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  t    ticket;
begin
  p_bearbeiter := ich_name();
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status in ('erledigt', 'storniert') then raise exception 'Ticket ist bereits abgeschlossen'; end if;

  update ticket_position set status = 'storniert' where ticket_id = p_ticket and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = p_bearbeiter where id = p_ticket;
  perform fotos_aufraeumen();
end $$;

-- ---------------------------------------------------------------------
--  Vom Sportler gemeldete Tickets (ab 21.13.0)
-- ---------------------------------------------------------------------
-- Bestätigen: mindestens ein offener Schritt mit Arbeitszeit (Teile nach
-- Bedarf) und ein Termin. Erst danach lässt sich das Ticket übernehmen,
-- abhaken und abschließen. Bereits bestätigt: nichts zu tun.
create or replace function ticket_bestaetigen(p_ticket bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  t    ticket;
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.bestaetigt_am is not null then return; end if;
  if not exists (select 1 from ticket_position p
                   left join artikel a on a.code = p.code and a.standort_id = v_st
                  where p.ticket_id = p_ticket and p.status = 'reserviert'
                    and coalesce(case when p.code is null then p.dauer_min else a.dauer_min end, 0) > 0) then
    raise exception 'Erst mindestens einen Schritt mit Arbeitszeit eintragen';
  end if;
  if t.soll_fertig is null and not t.naechstmoeglich then raise exception 'Bitte erst „Soll fertig“ setzen'; end if;
  update ticket set bestaetigt_am = now(), bestaetigt_von = ich_name() where id = p_ticket;
end $$;

-- Zurückziehen durch den Sportler: nur eigene Tickets, solange sie noch
-- nicht bestätigt sind. Wie Stornieren, Reservierungen werden frei.
create or replace function ticket_zurueckziehen(p_ticket bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint;
  t    ticket;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found or mein_sportler() is null
     or not (t.fahrer_id = mein_sportler() or t.kostentraeger_id = mein_sportler()
             or (t.rad_id is not null and mein_rad(t.rad_id))) then
    raise exception 'Ticket % nicht gefunden', p_ticket;
  end if;
  if t.status <> 'offen' or t.bestaetigt_am is not null then
    raise exception 'Die Werkstatt hat das Ticket schon bestätigt – bitte direkt ansprechen';
  end if;
  update ticket_position set status = 'storniert' where ticket_id = p_ticket and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = ich_name() where id = p_ticket;
  perform fotos_aufraeumen();
end $$;

-- Nicht binnen 5 Tagen bestätigte Tickets automatisch stornieren (verfallen).
-- Läuft im Morgenlauf; nur für den Besitzer der Datenbank, nicht für die App.
-- p_nur_zaehlen: nichts ändern, nur sagen, wie viele es wären.
create or replace function tickets_verfallen(p_nur_zaehlen boolean default false) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_ids bigint[];
begin
  select coalesce(array_agg(id order by id), '{}') into v_ids
    from ticket
   where status = 'offen' and bestaetigt_am is null and angelegt < now() - interval '5 days';
  if p_nur_zaehlen or cardinality(v_ids) = 0 then return cardinality(v_ids); end if;
  update ticket_position set status = 'storniert' where ticket_id = any (v_ids) and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = 'nicht bestätigt', verfallen = true
   where id = any (v_ids);
  perform fotos_aufraeumen();
  return cardinality(v_ids);
end $$;

-- ---------------------------------------------------------------------
--  Einzelstücke eines offenen Tickets nachtragen (p_mit) oder
--  herausnehmen (p_ohne). Nachgetragene „freie“ Teile werden „zu prüfen“;
--  ein herausgenommenes Teil, das auf „zu prüfen“ steht und an keinem
--  anderen offenen Ticket hängt, wird wieder „frei“. Ein Ticket ohne Rad
--  darf auch ohne Einzelstück bleiben (allgemeines Ticket, ab 14.3.0).
-- ---------------------------------------------------------------------
create or replace function ticket_stuecke_aendern(p_ticket bigint, p_mit text[] default null, p_ohne text[] default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_arbeiten();
  t        ticket;
  v_fehlt  text;
  v_neu    text[];
  v_weg    text[];
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;

  select string_agg(n, ', ') into v_fehlt
    from unnest(coalesce(p_mit, '{}')) as n where not exists (select 1 from stueck where nummer = n and standort_id = v_st);
  if v_fehlt is not null then raise exception 'Unbekanntes Ausrüstungsteil: %', v_fehlt; end if;

  with neu as (
    insert into ticket_stueck (ticket_id, nummer)
      select p_ticket, n from unnest(coalesce(p_mit, '{}')) as n
       where not (n = any (coalesce(p_ohne, '{}')))
      on conflict do nothing
      returning nummer
  ) select coalesce(array_agg(nummer), '{}') into v_neu from neu;
  update stueck set zustand = 'zu prüfen' where nummer = any (v_neu) and zustand = 'frei';

  with weg as (
    delete from ticket_stueck where ticket_id = p_ticket and nummer = any (coalesce(p_ohne, '{}'))
      returning nummer
  ) select coalesce(array_agg(nummer), '{}') into v_weg from weg;
  update stueck s set zustand = 'frei'
   where s.nummer = any (v_weg) and s.zustand = 'zu prüfen'
     and not exists (select 1 from ticket_stueck ts join ticket x on x.id = ts.ticket_id
                      where ts.nummer = s.nummer and x.status in ('offen', 'angenommen'))
     and not exists (select 1 from ticket x where x.rad_id = s.rad_id and x.status in ('offen', 'angenommen'));

  -- Ab 14.3.0 darf ein Ticket ohne Rad auch ohne Einzelstück bleiben (allgemeines Ticket).
end $$;

-- ---------------------------------------------------------------------
--  Einen Schritt abhaken. Material wird sofort am Arbeitsort an den
--  Kostenträger gebucht; das Ticket bleibt offen. Gibt den Betrag zurück.
-- ---------------------------------------------------------------------
create or replace function position_erledigen(p_position bigint, p_bearbeiter text default null) returns numeric
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint := recht_arbeiten();
  v_tid      bigint;
  t          ticket;
  p          ticket_position;
  v_betrag   numeric := 0;
  v_buchung  bigint;
begin
  p_bearbeiter := ich_name();
  select ticket_id into v_tid from ticket_position where id = p_position;
  if not found then raise exception 'Schritt % nicht gefunden', p_position; end if;
  select * into t from ticket where id = v_tid and standort_id = v_st for update;          -- erst das Ticket, dann der Schritt (wie beim Abschließen)
  if not found then raise exception 'Schritt % nicht gefunden', p_position; end if;
  select * into p from ticket_position where id = p_position for update;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.bestaetigt_am is null then raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“'; end if;
  if p.status <> 'reserviert' then raise exception 'Schritt ist schon erledigt oder freigegeben'; end if;

  if p.code is not null then
    v_betrag := material_ausgeben(p.code, p.menge, t.arbeitsort, t.kostentraeger_id, t.id, null, p_bearbeiter);
    select max(id) into v_buchung from buchung where ticket_id = t.id and code = p.code and art = 'entnahme';
    update ticket_position set status = 'gebucht', erledigt_am = now(), erledigt_von = p_bearbeiter, buchung_id = v_buchung
     where id = p.id;
  else
    update ticket_position set status = 'erledigt', erledigt_am = now(), erledigt_von = p_bearbeiter
     where id = p.id;
  end if;
  return v_betrag;
end $$;

-- ---------------------------------------------------------------------
--  Abgehakten Schritt zurücknehmen (vertippt). Die Buchung wird
--  storniert — nicht möglich, wenn sie schon auf einer Rechnung steht.
-- ---------------------------------------------------------------------
create or replace function position_zuruecknehmen(p_position bigint, p_bearbeiter text default null) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  v_tid  bigint;
  t      ticket;
  p      ticket_position;
begin
  p_bearbeiter := ich_name();
  select ticket_id into v_tid from ticket_position where id = p_position;
  if not found then raise exception 'Schritt % nicht gefunden', p_position; end if;
  select * into t from ticket where id = v_tid and standort_id = v_st for update;
  if not found then raise exception 'Schritt % nicht gefunden', p_position; end if;
  select * into p from ticket_position where id = p_position for update;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if p.status not in ('gebucht', 'erledigt') then raise exception 'Schritt ist nicht abgehakt'; end if;
  if p.status = 'gebucht' and p.buchung_id is null then
    raise exception 'Buchung nicht zuzuordnen — bitte unter Material → Buchungen stornieren';
  end if;

  if p.buchung_id is not null and not exists (select 1 from buchung where storno_von = p.buchung_id) then
    perform buchung_stornieren(p.buchung_id, 'Schritt an T-' || lpad(t.id::text, 4, '0') || ' zurückgenommen', p_bearbeiter);
  end if;
  update ticket_position set status = 'reserviert', erledigt_am = null, erledigt_von = null, buchung_id = null
   where id = p.id;
end $$;

-- Fahrer eines Rads wechseln: alte Zuordnung schließen, neue öffnen.
-- p_sportler = null nimmt das Rad nur aus der Zuordnung.
create or replace function rad_zuordnen(p_rad text, p_sportler bigint) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
begin
  if not exists (select 1 from rad where id = p_rad and standort_id = v_st) then raise exception 'Unbekanntes Rad: %', p_rad; end if;
  if p_sportler is not null and not exists (select 1 from sportler where id = p_sportler and standort_id = v_st) then
    raise exception 'Unbekannter Sportler';
  end if;
  if p_sportler is not null and exists (select 1 from sportler where id = p_sportler and art = 'kostentraeger') then
    raise exception 'Ein Kostenträger kann kein Rad fahren – bitte einen Sportler wählen';
  end if;
  update zuordnung set gueltig_bis = current_date
   where rad_id = p_rad and gueltig_bis is null;
  if p_sportler is not null then
    insert into zuordnung (rad_id, sportler_id) values (p_rad, p_sportler);
  end if;
  update rad set geaendert_am = now() where id = p_rad and standort_id = v_st;
end $$;

-- Sitzposition speichern (ab 21.8.0): legt eine neue Zeile an, ganz oder gar nicht.
-- p_werte: { sattelhoehe, sattelversatz, lenker_vorne, vorbau, spacer, reichweite, erhoehung } in mm (leer = null).
-- p_stueck: montiertes Lenker-Stück (Tag „Lenker“ bzw. „TT-Lenker“); bei bahn leer = Standard-Lenker.
-- p_jig: am Laserjig bestätigt. Bleiben die Lenkerwerte gleich, bleibt Datum und Name
-- der bisherigen Bestätigung stehen; sonst gilt sie ab jetzt.
-- Ist das Ausrüstungsteil ein Lenker? 'tt', 'bahn' (normaler Lenker) oder null.
-- Es zählt der Tag („TT-Lenker“, „Lenker“), sonst der Typ (ab 22.27.0).
create or replace function lenker_art(p_nummer text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when t.tt then 'tt' when t.bahn then 'bahn'
              when lower(btrim(s.typ)) ~ '^(tt|zeitfahr)[- ]?(lenker|aufsatz)$' then 'tt'
              when lower(btrim(s.typ)) ~ '^((sprint|massenstart|bahn|renn|standard)[- ]?)?lenker$' then 'bahn' end
    from stueck s
    left join lateral (select bool_or(lower(btrim(g.name)) = 'tt-lenker') tt, bool_or(lower(btrim(g.name)) = 'lenker') bahn
                         from stueck_tag x join tag g on g.id = x.tag_id where x.nummer = s.nummer) t on true
   where s.nummer = p_nummer;
$$;

create or replace function sitzposition_speichern(p_rad text, p_art text, p_stueck text, p_werte jsonb,
                                                  p_jig boolean default false, p_notiz text default null)
returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  v_w    jsonb  := coalesce(p_werte, '{}'::jsonb);
  v_stk  text   := nullif(btrim(coalesce(p_stueck, '')), '');
  v_alt  sitzposition;
  v_neu  sitzposition;
  k      text;
begin
  if jsonb_typeof(v_w) <> 'object' then raise exception 'Werte fehlen'; end if;
  if not exists (select 1 from rad where id = p_rad and standort_id = v_st) then
    raise exception 'Unbekanntes Rad: %', p_rad;
  end if;
  if p_art is null or p_art not in ('bahn', 'tt') then raise exception 'Unbekannte Lenkerart: %', p_art; end if;
  for k in select jsonb_object_keys(v_w) loop
    if k not in ('sattelhoehe', 'sattelversatz', 'lenker_vorne', 'vorbau', 'spacer', 'reichweite', 'erhoehung') then
      raise exception 'Unbekannter Wert: %', k;
    end if;
    if jsonb_typeof(v_w -> k) not in ('number', 'null') then raise exception '%: bitte eine Zahl in mm', k; end if;
  end loop;

  if v_stk is not null then
    if not exists (select 1 from stueck s where s.nummer = v_stk and s.standort_id = v_st and s.rad_id = p_rad) then
      raise exception '% ist nicht an diesem Rad montiert', v_stk;
    end if;
    if lenker_art(v_stk) is distinct from p_art then   -- Tag oder Typ (ab 22.27.0)
      raise exception '% ist kein % (Typ oder Tag am Ausrüstungsteil)', v_stk, case p_art when 'tt' then 'TT-Lenker' else 'Lenker' end;
    end if;
  elsif p_art = 'tt' then
    raise exception 'Zeitfahrwerte nur mit montiertem TT-Lenker (Ausrüstungsteil mit Tag „TT-Lenker“)';
  end if;

  v_neu.standort_id   := v_st;
  v_neu.rad_id        := p_rad;
  v_neu.art           := p_art;
  v_neu.stueck_nummer := v_stk;
  v_neu.sattelhoehe   := round((v_w ->> 'sattelhoehe')::numeric);
  v_neu.sattelversatz := round((v_w ->> 'sattelversatz')::numeric);
  v_neu.vorbau        := round((v_w ->> 'vorbau')::numeric);
  if p_art = 'bahn' then
    v_neu.lenker_vorne := round((v_w ->> 'lenker_vorne')::numeric);
  else
    v_neu.spacer     := round((v_w ->> 'spacer')::numeric);
    v_neu.reichweite := round((v_w ->> 'reichweite')::numeric);
    v_neu.erhoehung  := round((v_w ->> 'erhoehung')::numeric);
  end if;
  -- Verständliche Meldungen statt der Tabellenprüfung
  if v_neu.sattelhoehe not between 400 and 1000 then raise exception 'Sattelhöhe SH: 400–1000 mm'; end if;
  if v_neu.sattelversatz not between 0 and 70 then raise exception 'Sattelversatz S: 0–70 mm'; end if;
  if v_neu.lenker_vorne not between 300 and 800 then raise exception 'Lenker vorne L: 300–800 mm'; end if;
  if v_neu.vorbau not between 0 and 200 then raise exception 'Vorbau V: 0–200 mm'; end if;
  if v_neu.spacer not between 0 and 250 then raise exception 'Spacer SP: 0–250 mm'; end if;
  if v_neu.reichweite not between 500 and 1000 then raise exception 'Reichweite E: 500–1000 mm'; end if;
  if v_neu.erhoehung not between -100 and 250 then raise exception 'Erhöhung H: −100–250 mm'; end if;
  v_neu.notiz         := nullif(btrim(coalesce(p_notiz, '')), '');
  v_neu.angelegt_von  := ich_name();

  if coalesce(p_jig, false) then
    select * into v_alt from sitzposition
     where rad_id = p_rad and art = p_art and stueck_nummer is not distinct from v_stk
     order by id desc limit 1;
    if v_alt.jig_am is not null
       and v_alt.lenker_vorne is not distinct from v_neu.lenker_vorne and v_alt.vorbau is not distinct from v_neu.vorbau
       and v_alt.spacer is not distinct from v_neu.spacer and v_alt.reichweite is not distinct from v_neu.reichweite
       and v_alt.erhoehung is not distinct from v_neu.erhoehung then
      v_neu.jig_am := v_alt.jig_am; v_neu.jig_von := v_alt.jig_von;
    else
      v_neu.jig_am := now(); v_neu.jig_von := coalesce(ich_name(), '?');
    end if;
  end if;

  insert into sitzposition (standort_id, rad_id, art, stueck_nummer, sattelhoehe, sattelversatz, lenker_vorne, vorbau,
                            spacer, reichweite, erhoehung, jig_am, jig_von, notiz, angelegt_von)
  values (v_neu.standort_id, v_neu.rad_id, v_neu.art, v_neu.stueck_nummer, v_neu.sattelhoehe, v_neu.sattelversatz,
          v_neu.lenker_vorne, v_neu.vorbau, v_neu.spacer, v_neu.reichweite, v_neu.erhoehung, v_neu.jig_am, v_neu.jig_von,
          v_neu.notiz, v_neu.angelegt_von)
  returning id into v_neu.id;
  return v_neu.id;
end $$;

-- Rechnung festschreiben: offene, abzurechnende Entnahmen eines Sportlers
-- im Zeitraum bekommen eine Rechnungsnummer. Datum und Jahr nach deutscher
-- Zeit, Nummer je Standort ohne Doppelvergabe, Summe genau aus den Posten.
create or replace function rechnung_erstellen(p_sportler bigint, p_von date default null, p_bis date default null)
returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_rechnen();
  v_heute  date := (now() at time zone 'Europe/Berlin')::date;
  v_von    date := coalesce(p_von, date '2000-01-01');
  v_bis    date := coalesce(p_bis, (now() at time zone 'Europe/Berlin')::date);
  v_jahr   text := to_char((now() at time zone 'Europe/Berlin')::date, 'YYYY');
  v_id     bigint;
  v_nr     text;
  v_summe  numeric;
begin
  if not exists (select 1 from sportler where id = p_sportler and standort_id = v_st) then raise exception 'Unbekannter Sportler'; end if;
  -- Immer nur eine Rechnung je Standort gleichzeitig, damit keine Nummer doppelt vergeben wird.
  perform pg_advisory_xact_lock(hashtext('rechnung_nummer_' || v_st));

  select 'R-' || v_jahr || '-' || lpad((count(*) + 1)::text, 3, '0') into v_nr
    from rechnung where standort_id = v_st and nummer like 'R-' || v_jahr || '-%';

  insert into rechnung (nummer, datum, sportler_id, von, bis, summe, standort_id)
  values (v_nr, v_heute, p_sportler, v_von, v_bis, 0, v_st)
  returning id into v_id;

  with markiert as (
    update buchung b set rechnung_id = v_id
     where b.sportler_id = p_sportler and b.standort_id = v_st and b.art = 'entnahme' and b.abrechnen and b.rechnung_id is null
       and (b.zeit at time zone 'Europe/Berlin')::date between v_von and v_bis
       and not exists (select 1 from buchung s where s.storno_von = b.id)
    returning -b.menge * b.einzelpreis as betrag
  )
  select coalesce(sum(betrag), 0) into v_summe from markiert;

  if v_summe = 0 then raise exception 'Keine offenen Posten im Zeitraum'; end if;

  update rechnung set summe = v_summe where id = v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
--  Inventur-Modus: eine ganze Zählung in einem Schritt buchen.
--  Gebucht wird je Artikel die Differenz zum Systembestand IM MOMENT
--  DES ZÄHLENS (basis). Buchungen, die während der Inventur passieren,
--  bleiben dadurch erhalten.
--  p_zaehlung: [{"code":"B-120","gezaehlt":4,"basis":5}, …]
-- ---------------------------------------------------------------------
create or replace function inventur_buchen(p_ort text, p_zaehlung jsonb, p_bearbeiter text default null,
                                           p_lauf uuid default null)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_arbeiten();
  v_z      jsonb;
  v_code   text;
  v_g      numeric;
  v_b      numeric;
  v_ort    text := p_ort;
  v_anzahl integer := 0;
begin
  p_bearbeiter := ich_name();
  if p_lauf is not null then
    perform pg_advisory_xact_lock(hashtext(p_lauf::text));
    select korrekturen into v_anzahl from inventur_lauf where id = p_lauf;
    if found then return v_anzahl; end if;     -- schon gebucht
    v_anzahl := 0;
  end if;
  perform ort_pruefen(v_st, v_ort);

  for v_z in select * from jsonb_array_elements(coalesce(p_zaehlung, '[]'::jsonb)) loop
    v_code := v_z ->> 'code';
    v_g    := (v_z ->> 'gezaehlt')::numeric;
    v_b    := coalesce((v_z ->> 'basis')::numeric, 0);
    if v_g is null or v_g < 0 then raise exception 'Ungültige Zählung für %', v_code; end if;
    if not exists (select 1 from artikel where code = v_code and standort_id = v_st) then raise exception 'Unbekannter Artikel: %', v_code; end if;

    if v_g <> v_b then
      insert into buchung (art, code, menge, ort, notiz, bearbeiter, standort_id)
      values ('korrektur', v_code, v_g - v_b, v_ort,
              'Inventur: gezählt ' || v_g || ', System beim Zählen ' || v_b, p_bearbeiter, v_st);
      v_anzahl := v_anzahl + 1;
    end if;
    insert into zaehlung (code, ort, bearbeiter, standort_id) values (v_code, v_ort, p_bearbeiter, v_st)
    on conflict (code, ort) do update set gezaehlt_am = now(), bearbeiter = excluded.bearbeiter;
  end loop;

  if p_lauf is not null then
    insert into inventur_lauf (id, ort, bearbeiter, gezaehlt, korrekturen, standort_id)
    values (p_lauf, v_ort, p_bearbeiter, jsonb_array_length(coalesce(p_zaehlung, '[]'::jsonb)), v_anzahl, v_st);
  end if;
  return v_anzahl;
end $$;

-- ---------------------------------------------------------------------
--  Fehlbuchung stornieren: Gegenbuchung mit Grund. Umbuchungen und
--  Pauschalen mit Verbrauch werden als Ganzes storniert.
-- ---------------------------------------------------------------------
create or replace function buchung_stornieren(p_buchung bigint, p_grund text, p_bearbeiter text default null)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_arbeiten();
  b        buchung;
  z        buchung;
  v_anzahl integer := 0;
begin
  p_bearbeiter := ich_name();
  if coalesce(trim(p_grund), '') = '' then raise exception 'Bitte einen Grund angeben'; end if;
  select * into b from buchung where id = p_buchung and standort_id = v_st for update;
  if not found then raise exception 'Buchung % nicht gefunden', p_buchung; end if;
  if b.art = 'storno' then raise exception 'Eine Storno-Buchung kann nicht storniert werden'; end if;

  for z in
    select * from buchung
     where standort_id = v_st
       and (id = b.id
        or (b.gruppe is not null and gruppe = b.gruppe)
        -- Pauschalen aus der Zeit vor 5.0.0: Verbrauch hat keine Gruppe,
        -- entstand aber in derselben Buchung (gleiche Zeit, gleicher Sportler/Ticket)
        or (b.gruppe is null and b.art = 'entnahme' and art = 'entnahme' and zeit = b.zeit
            and sportler_id is not distinct from b.sportler_id and ticket_id is not distinct from b.ticket_id
            and notiz = 'Verbrauch aus ' || b.code))
     order by id
     for update
  loop
    if z.rechnung_id is not null then
      raise exception 'Steht auf einer Rechnung — erst die Rechnung stornieren';
    end if;
    if exists (select 1 from buchung where storno_von = z.id) then
      raise exception 'Bereits storniert';
    end if;
    if z.art = 'ausleihe' and coalesce((select sum(menge) from v_ausgeliehen
                                         where sportler_id = z.sportler_id and code = z.code
                                           and groesse is not distinct from z.groesse), 0) < -z.menge then
      raise exception 'Von dieser Ausleihe wurde schon etwas zurückgegeben – erst die Rückgabe stornieren';
    end if;
    insert into buchung (art, code, groesse, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen,
                         gruppe, notiz, bearbeiter, storno_von, standort_id)
    values ('storno', z.code, z.groesse, -z.menge, z.ort, z.sportler_id, z.ticket_id, z.einzelpreis, false,
            z.gruppe, 'Storno: ' || trim(p_grund), p_bearbeiter, z.id, v_st);
    v_anzahl := v_anzahl + 1;
  end loop;
  return v_anzahl;
end $$;

-- ---------------------------------------------------------------------
--  Rechnung stornieren: Nummer und Betrag bleiben stehen, die Posten
--  werden wieder offen und erscheinen in der nächsten Rechnung.
-- ---------------------------------------------------------------------
create or replace function rechnung_stornieren(p_rechnung bigint, p_grund text, p_bearbeiter text default null)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_rechnen();
  r    rechnung;
begin
  p_bearbeiter := ich_name();
  if coalesce(trim(p_grund), '') = '' then raise exception 'Bitte einen Grund angeben'; end if;
  select * into r from rechnung where id = p_rechnung and standort_id = v_st for update;
  if not found then raise exception 'Rechnung % nicht gefunden', p_rechnung; end if;
  if r.status = 'storniert' then raise exception 'Rechnung ist bereits storniert'; end if;
  if r.status = 'bezahlt' then raise exception 'Rechnung ist als bezahlt markiert — erst auf „offen“ setzen'; end if;

  update buchung set rechnung_id = null where rechnung_id = p_rechnung;
  update rechnung set status = 'storniert', storniert_am = now(), storniert_von = p_bearbeiter,
                      storno_grund = trim(p_grund)
   where id = p_rechnung;
end $$;

-- ---------------------------------------------------------------------
--  Automatische Nummern
--  Jeder Code beginnt mit dem Kürzel des Standorts: SN-B-101 (Artikel und
--  Einzelstücke teilen sich einen Nummernraum, damit ein Scan eindeutig
--  ist), SN-BR-01 (Räder; ab 19.0.0 mit Vorlage je Standort, z. B.
--  SN-HSG-TR-BR-0042). Buchstabe + Gruppe 1–9 → B-1xx; vergeben wird
--  die höchste vorhandene Nummer + 1 je Standort, Lücken bleiben.
--  Ein Etikett eines anderen Standorts passt nie zu einem Artikel hier.
-- ---------------------------------------------------------------------
create or replace function standort_kuerzel() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select kuerzel from standort where id = akt_standort();
$$;

-- Gehört der Code zum gewählten Standort (richtiges Kürzel)?
create or replace function eigener_code(p_code text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(split_part(p_code, '-', 1) = standort_kuerzel(), false);
$$;

-- Kategorie-Buchstabe aus SN-B-101 → B
create or replace function code_buchstabe(p_code text) returns text
language sql immutable as $$
  select substring(p_code from '^[A-Z]{2,3}-([A-Z]{1,3})-[0-9]+$');
$$;

create or replace function naechster_code(p_buchstabe text, p_gruppe integer)
returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_k    text := standort_kuerzel();
  v_b    text := upper(trim(coalesce(p_buchstabe, '')));
  v_max  integer;
  v_n    integer;
begin
  if v_k is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if v_b !~ '^[A-Z]{1,3}$' then raise exception 'Buchstabe: 1 bis 3 Buchstaben A–Z'; end if;
  if p_gruppe is null or p_gruppe < 1 or p_gruppe > 9 then raise exception 'Gruppe: Ziffer 1 bis 9'; end if;

  select max(substring(c from '-([0-9]{3})$')::integer) into v_max
    from (select code as c from artikel union all select nummer from stueck) x
   where c ~ ('^' || v_k || '-' || v_b || '-' || p_gruppe || '[0-9]{2}$');

  v_n := coalesce(v_max + 1, p_gruppe * 100 + 1);
  if v_n > p_gruppe * 100 + 99 then
    raise exception 'Nummernkreis %-%-%xx ist voll', v_k, v_b, p_gruppe;
  end if;
  return v_k || '-' || v_b || '-' || v_n;
end $$;

create or replace function rad_kuerzel(p_typ text) returns text
language sql stable set search_path = public, pg_temp as $$
  select coalesce((select kuerzel from radtyp
                    where name = p_typ and (standort_id is null or standort_id = akt_standort())
                    order by standort_id nulls first limit 1), 'SO');
$$;

-- Nächste Rad-Nummer. Gehört das Rad einem Kostenträger mit Kürzel, eigene
-- Reihe <Standort>-<Kürzel>-<Typ>-<Zahl> (SN-DAS-BR-01, ab 21.3.0); sonst
-- wie bisher mit der Vorlage des Standorts (SN-HSG-TR-BR-0042) oder ohne (SN-BR-01).
create or replace function naechste_rad_id(p_typ text, p_eigentuemer bigint default null)
returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  st     standort;
  v_kt   text;
  v_k    text;
  v_max  integer;
begin
  select * into st from standort where id = akt_standort();
  if st.id is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if p_eigentuemer is not null then
    select kuerzel into v_kt from sportler
     where id = p_eigentuemer and standort_id = st.id and art = 'kostentraeger';
  end if;
  v_k := st.kuerzel || coalesce('-' || coalesce(v_kt, st.rad_vorlage), '') || '-' || rad_kuerzel(p_typ);
  select max(substring(id from '-([0-9]+)$')::integer) into v_max
    from rad where id ~ ('^' || v_k || '-[0-9]+$');
  return v_k || '-' || lpad((coalesce(v_max, 0) + 1)::text, st.rad_stellen, '0');
end $$;

-- Vorlage und Stellen für Rad-Nummern setzen (Werkstatt-Manager).
create or replace function rad_nummern_setzen(p_vorlage text, p_stellen integer)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  v_v  text   := nullif(upper(regexp_replace(coalesce(p_vorlage, ''), '\s+', '', 'g')), '');
begin
  if v_v is not null and (v_v !~ '^[A-Z0-9]+(-[A-Z0-9]+){0,3}$' or length(v_v) > 20) then
    raise exception 'Vorlage: Buchstaben und Ziffern, Teile mit Bindestrich, z. B. HSG-TR';
  end if;
  if p_stellen is null or p_stellen < 2 or p_stellen > 6 then
    raise exception 'Stellen: 2 bis 6';
  end if;
  if v_v is not null and exists (select 1 from sportler where standort_id = v_st and kuerzel = v_v) then
    raise exception '% ist schon das Kürzel eines Kostenträgers', v_v;
  end if;
  update standort set rad_vorlage = v_v, rad_stellen = p_stellen where id = v_st;
end $$;

create or replace function artikel_anlegen(p_buchstabe text, p_gruppe integer, p_daten jsonb)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_arbeiten();
  v_code text;
begin
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  v_code := naechster_code(p_buchstabe, p_gruppe);
  insert into artikel (code, name, einheit, preis, mindestbestand, lieferzeit_tage, art,
                       verbraucht_code, verbrauch_menge, lieferant, bestellnummer, shop_link, aktiv, dauer_min, standort_id, groessen,
                       packungsinhalt, marke, merkmale, mindest_groesse)
  values (v_code,
          p_daten ->> 'name',
          coalesce(nullif(p_daten ->> 'einheit', ''), 'Stück'),
          coalesce((p_daten ->> 'preis')::numeric, 0),
          coalesce((p_daten ->> 'mindestbestand')::numeric, 0),
          coalesce((p_daten ->> 'lieferzeit_tage')::integer, 0),
          coalesce(p_daten ->> 'art', 'Stück'),
          nullif(p_daten ->> 'verbraucht_code', ''),
          (p_daten ->> 'verbrauch_menge')::numeric,
          nullif(p_daten ->> 'lieferant', ''),
          nullif(p_daten ->> 'bestellnummer', ''),
          nullif(p_daten ->> 'shop_link', ''),
          coalesce((p_daten ->> 'aktiv')::boolean, true),
          (p_daten ->> 'dauer_min')::integer,
          v_st,
          case when jsonb_typeof(p_daten -> 'groessen') = 'array' and jsonb_array_length(p_daten -> 'groessen') > 0
               then array(select jsonb_array_elements_text(p_daten -> 'groessen')) end,
          (p_daten ->> 'packungsinhalt')::numeric,
          nullif(btrim(p_daten ->> 'marke'), ''),
          coalesce(p_daten -> 'merkmale', '{}'::jsonb),
          case when jsonb_typeof(p_daten -> 'mindest_groesse') = 'object' then p_daten -> 'mindest_groesse' end);
  insert into artikel_tag (code, tag_id)
    select v_code, t.id from tag t
     where (t.buchstabe = p_buchstabe or t.gruppe <> 'Marke') and t.standort_id = v_st
       and t.id in (select (x #>> '{}')::bigint from jsonb_array_elements(coalesce(p_daten -> 'tags', '[]'::jsonb)) x);
  return v_code;
end $$;

create or replace function stueck_anlegen(p_buchstabe text, p_gruppe integer, p_daten jsonb)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_nr text;
begin
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  v_nr := naechster_code(p_buchstabe, p_gruppe);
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

-- ---------------------------------------------------------------------
--  Serie von Einzelstücken anlegen: mehrere gleiche Teile in einem
--  Schritt, mit aufeinanderfolgenden Nummern. Alles oder nichts.
-- ---------------------------------------------------------------------
create or replace function stueck_serie_anlegen(p_buchstabe text, p_gruppe integer, p_daten jsonb, p_anzahl integer)
returns text[]
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_nummern text[] := '{}';
begin
  perform recht_arbeiten();
  if p_anzahl is null or p_anzahl < 1 or p_anzahl > 50 then
    raise exception 'Anzahl: 1 bis 50';
  end if;
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  for i in 1 .. p_anzahl loop
    v_nummern := v_nummern || stueck_anlegen(p_buchstabe, p_gruppe, p_daten);
  end loop;
  return v_nummern;
end $$;

-- Tags setzen (ganz oder gar nicht): Tags der eigenen Kategorie und
-- übergreifende Tags (Disziplin, eigene Gruppen). Marke-Tags bleiben, wie sie sind —
-- die setzt das Feld „Marke“ (marke_tag_abgleich).
create or replace function tags_setzen(p_art text, p_schluessel text[], p_tags bigint[])
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
begin
  if p_art = 'artikel' then
    delete from artikel_tag x using tag t
     where x.code = any (p_schluessel) and t.id = x.tag_id and t.gruppe is distinct from 'Marke'
       and x.code in (select code from artikel where standort_id = v_st);
    insert into artikel_tag (code, tag_id)
      select a.code, t.id from artikel a join tag t
        on (t.buchstabe = code_buchstabe(a.code) or t.gruppe <> 'Marke') and t.standort_id = v_st
       where a.code = any (p_schluessel) and a.standort_id = v_st and t.id = any (coalesce(p_tags, '{}'))
      on conflict do nothing;
  elsif p_art = 'stueck' then
    delete from stueck_tag x using tag t
     where x.nummer = any (p_schluessel) and t.id = x.tag_id and t.gruppe is distinct from 'Marke'
       and x.nummer in (select nummer from stueck where standort_id = v_st);
    insert into stueck_tag (nummer, tag_id)
      select s.nummer, t.id from stueck s join tag t
        on (t.buchstabe = code_buchstabe(s.nummer) or t.gruppe <> 'Marke') and t.standort_id = v_st
       where s.nummer = any (p_schluessel) and s.standort_id = v_st and t.id = any (coalesce(p_tags, '{}'))
      on conflict do nothing;
  else
    raise exception 'Unbekannte Art: %', p_art;
  end if;
end $$;

create or replace function tag_zuordnen(p_tag bigint, p_art text, p_mit text[], p_ohne text[])
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  t    tag;
begin
  select * into t from tag where id = p_tag and standort_id = v_st;
  if not found then raise exception 'Unbekannter Tag: %', p_tag; end if;
  if t.gruppe = 'Marke' then raise exception 'Marken werden über das Feld „Marke“ gesetzt'; end if;
  if p_art = 'artikel' then
    delete from artikel_tag where tag_id = p_tag and code = any (coalesce(p_ohne, '{}'));
    insert into artikel_tag (code, tag_id)
      select a.code, p_tag from artikel a
       where a.code = any (coalesce(p_mit, '{}')) and a.standort_id = v_st
         and (t.gruppe is not null or code_buchstabe(a.code) = t.buchstabe)
      on conflict do nothing;
  elsif p_art = 'stueck' then
    delete from stueck_tag where tag_id = p_tag and nummer = any (coalesce(p_ohne, '{}'));
    insert into stueck_tag (nummer, tag_id)
      select s.nummer, p_tag from stueck s
       where s.nummer = any (coalesce(p_mit, '{}')) and s.standort_id = v_st
         and (t.gruppe is not null or code_buchstabe(s.nummer) = t.buchstabe)
      on conflict do nothing;
  else
    raise exception 'Unbekannte Art: %', p_art;
  end if;
end $$;

-- ---------------------------------------------------------------------
--  Marke ↔ Tag (ab 20.8.0). Das Feld „Marke“ an Artikel und Einzelstück
--  setzt den übergreifenden Tag der Gruppe „Marke“ mit gleichem Namen
--  (Groß-/Kleinschreibung und Leerzeichen am Rand egal; fehlt er, wird er
--  angelegt). Ein anderer Marke-Tag fällt dabei weg, leeres Feld = keiner.
-- ---------------------------------------------------------------------
create or replace function marke_tag_abgleich() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text := nullif(btrim(new.marke), '');
  v_tag  bigint;
begin
  if v_name is not null then
    select id into v_tag from tag
     where standort_id = new.standort_id and gruppe = 'Marke' and lower(name) = lower(v_name);
    if v_tag is null then
      insert into tag (gruppe, name, standort_id) values ('Marke', v_name, new.standort_id)
      on conflict (standort_id, gruppe, lower(name)) where gruppe is not null do nothing
      returning id into v_tag;
      if v_tag is null then
        select id into v_tag from tag
         where standort_id = new.standort_id and gruppe = 'Marke' and lower(name) = lower(v_name);
      end if;
    end if;
  end if;
  if tg_table_name = 'artikel' then
    delete from artikel_tag x using tag t
     where x.code = new.code and t.id = x.tag_id and t.gruppe = 'Marke' and t.id is distinct from v_tag;
    if v_tag is not null then
      insert into artikel_tag (code, tag_id) values (new.code, v_tag) on conflict do nothing;
    end if;
  else
    delete from stueck_tag x using tag t
     where x.nummer = new.nummer and t.id = x.tag_id and t.gruppe = 'Marke' and t.id is distinct from v_tag;
    if v_tag is not null then
      insert into stueck_tag (nummer, tag_id) values (new.nummer, v_tag) on conflict do nothing;
    end if;
  end if;
  return null;
end $$;

-- Marke-Tag umbenannt: das Feld „Marke“ der Artikel und Einzelstücke zieht mit.
create or replace function marke_tag_umbenannt() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update artikel set marke = new.name
   where standort_id = new.standort_id and lower(btrim(marke)) = lower(old.name);
  update stueck set marke = new.name
   where standort_id = new.standort_id and lower(btrim(marke)) = lower(old.name);
  return null;
end $$;

-- Ein Marke-Tag, der noch an Artikeln oder Einzelstücken steht, lässt sich
-- nicht löschen (sonst passten Feld und Tag nicht mehr zusammen).
create or replace function marke_tag_loeschen_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from artikel_tag where tag_id = old.id)
     or exists (select 1 from stueck_tag where tag_id = old.id) then
    raise exception 'Die Marke „%“ ist noch eingetragen – erst dort ändern oder mit einer anderen Marke zusammenführen', old.name;
  end if;
  return old;
end $$;

-- Marke umbenennen oder mit einer vorhandenen zusammenführen (Werkstatt-Manager).
-- Gibt es den neuen Namen schon als Marke, wandern alle Artikel und
-- Einzelstücke dorthin und der alte Tag verschwindet.
create or replace function marke_umbenennen(p_tag bigint, p_name text)
returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  v_name text   := nullif(btrim(p_name), '');
  t      tag;
  v_ziel tag;
begin
  select * into t from tag where id = p_tag and standort_id = v_st and gruppe = 'Marke';
  if not found then raise exception 'Unbekannte Marke: %', p_tag; end if;
  if v_name is null then raise exception 'Name fehlt'; end if;
  select * into v_ziel from tag
   where standort_id = v_st and gruppe = 'Marke' and lower(name) = lower(v_name) and id <> p_tag;
  if not found then
    update tag set name = v_name where id = p_tag;   -- Trigger zieht die Felder nach
    return p_tag;
  end if;
  update artikel set marke = v_ziel.name where standort_id = v_st and lower(btrim(marke)) = lower(t.name);
  update stueck  set marke = v_ziel.name where standort_id = v_st and lower(btrim(marke)) = lower(t.name);
  delete from artikel_tag where tag_id = p_tag;
  delete from stueck_tag where tag_id = p_tag;
  delete from tag where id = p_tag;
  return v_ziel.id;
end $$;

create or replace function rad_anlegen(p_daten jsonb)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_id  text;
  v_typ text := coalesce(nullif(p_daten ->> 'typ', ''), 'Bahn');
  v_ei  bigint := (p_daten ->> 'eigentuemer_id')::bigint;
begin
  if v_ei is not null and not exists (select 1 from sportler where id = v_ei and standort_id = v_st) then
    raise exception 'Unbekannter Kostenträger';
  end if;
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  v_id := naechste_rad_id(v_typ, v_ei);
  insert into rad (id, bezeichnung, typ, marke, rahmennummer, groesse, eigentuemer_id, eigentuemer_fahrer, aktiv, notiz, standort_id, ort, merkmale)
  values (v_id,
          p_daten ->> 'bezeichnung',
          v_typ,
          nullif(p_daten ->> 'marke', ''),
          nullif(p_daten ->> 'rahmennummer', ''),
          nullif(p_daten ->> 'groesse', ''),
          v_ei,
          v_ei is null and coalesce((p_daten ->> 'eigentuemer_fahrer')::boolean, false),
          coalesce((p_daten ->> 'aktiv')::boolean, true),
          nullif(p_daten ->> 'notiz', ''),
          v_st,
          nullif(p_daten ->> 'ort', ''),
          coalesce(p_daten -> 'merkmale', '{}'::jsonb));
  return v_id;
end $$;

-- ---------------------------------------------------------------------
--  Nummern ändern — nur über nummer_aendern (setzt die Freigabe für
--  diese eine Transaktion).
-- ---------------------------------------------------------------------
create or replace function nummer_schutz() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if coalesce(current_setting('werkstatt.nummer_aendern', true), '') <> 'ja' then
    raise exception 'Nummern lassen sich nur über „Nummer ändern“ ändern';
  end if;
  return new;
end $$;

-- p_art: 'artikel' | 'stueck' | 'rad'. Gibt die neue Nummer zurück.
create or replace function nummer_aendern(p_art text, p_alt text, p_neu text)
returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint  := recht_arbeiten();
  v_mgr boolean := rolle_in('admin', 'manager');
  v_neu text    := upper(regexp_replace(coalesce(p_neu, ''), '\s+', '', 'g'));
begin
  if v_neu = '' then raise exception 'Neue Nummer fehlt'; end if;
  if v_neu = p_alt then return v_neu; end if;
  if v_neu !~ '^[A-Z0-9]+(-[A-Z0-9]+)*$' or length(v_neu) > 40 then
    raise exception 'Nummer: nur Buchstaben, Ziffern und Bindestriche';
  end if;
  if not eigener_code(v_neu) then
    raise exception 'Die Nummer muss mit dem Kürzel des Standorts beginnen (%-…)', standort_kuerzel();
  end if;
  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  -- Ein Scan muss eindeutig bleiben: Nummer über alle Arten und Standorte frei
  if exists (select 1 from artikel where code = v_neu) or exists (select 1 from stueck where nummer = v_neu)
     or exists (select 1 from rad where id = v_neu) then
    raise exception '% ist schon vergeben', v_neu;
  end if;
  perform set_config('werkstatt.nummer_aendern', 'ja', true);

  if p_art = 'artikel' then
    if not exists (select 1 from artikel where code = p_alt and standort_id = v_st) then raise exception 'Unbekannter Artikel: %', p_alt; end if;
    if v_neu !~ '^[A-Z]{2,3}-[A-Z]+-[0-9]+$' then raise exception 'Artikel-Code im Format %-B-120', standort_kuerzel(); end if;
    if not v_mgr and exists (select 1 from buchung where code = p_alt) then
      raise exception '% hat schon Buchungen – die Nummer ändert dann nur der Werkstatt-Manager', p_alt;
    end if;
    update artikel set code = v_neu where code = p_alt and standort_id = v_st;
    -- Tags gehören zur Kategorie (Buchstabe im Code); bei neuem Buchstaben fallen sie weg.
    -- Übergreifende Tags (ohne Buchstaben) bleiben.
    delete from artikel_tag x using tag t
     where x.code = v_neu and t.id = x.tag_id and t.buchstabe is not null and t.buchstabe is distinct from code_buchstabe(v_neu);
  elsif p_art = 'stueck' then
    if not exists (select 1 from stueck where nummer = p_alt and standort_id = v_st) then raise exception 'Unbekanntes Ausrüstungsteil: %', p_alt; end if;
    if not v_mgr and exists (select 1 from ticket_stueck ts join ticket t on t.id = ts.ticket_id
                              where ts.nummer = p_alt and t.status not in ('offen', 'angenommen')) then
      raise exception '% steht schon in abgeschlossenen Tickets – die Nummer ändert dann nur der Werkstatt-Manager', p_alt;
    end if;
    update stueck set nummer = v_neu where nummer = p_alt and standort_id = v_st;
    delete from stueck_tag x using tag t
     where x.nummer = v_neu and t.id = x.tag_id and t.buchstabe is not null and t.buchstabe is distinct from code_buchstabe(v_neu);
  elsif p_art = 'rad' then
    if not exists (select 1 from rad where id = p_alt and standort_id = v_st) then raise exception 'Unbekanntes Rad: %', p_alt; end if;
    if not v_mgr and exists (select 1 from ticket where rad_id = p_alt and status not in ('offen', 'angenommen')) then
      raise exception '% steht schon in abgeschlossenen Tickets – die Nummer ändert dann nur der Werkstatt-Manager', p_alt;
    end if;
    update rad set id = v_neu where id = p_alt and standort_id = v_st;
  else
    raise exception 'Unbekannte Art: %', p_art;
  end if;

  perform set_config('werkstatt.nummer_aendern', '', true);
  return v_neu;
end $$;

-- ---------------------------------------------------------------------
--  Fotos von Tickets, die seit mehr als 30 Tagen erledigt oder storniert
--  sind, löschen. Läuft nebenbei bei jeder Anmeldung und beim Abschließen
--  oder Stornieren eines Tickets (kein Zeitplaner nötig). Nur intern.
-- ---------------------------------------------------------------------
create or replace function fotos_aufraeumen() returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  n integer;
begin
  delete from foto f
   using ticket t
   where t.id = f.ticket_id
     and ((t.status = 'erledigt'  and coalesce(t.erledigt_am, t.angelegt) < now() - interval '30 days')
       or (t.status = 'storniert' and coalesce(t.storniert_am, t.erledigt_am, t.angelegt) < now() - interval '30 days'));
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------
--  Foto hochladen — mit Kennung vom Gerät, kommt nur einmal an.
--  Sportler: nur an Tickets für ihre Räder und (ab 21.13.0) nur, solange
--  das Ticket noch nicht bestätigt ist. Höchstens 5 Fotos pro Ticket.
-- ---------------------------------------------------------------------
create or replace function foto_hochladen(p_ticket bigint, p_thumb text, p_bild text, p_mime text default 'image/jpeg',
                                          p_bearbeiter text default null, p_client_id uuid default null)
returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint;
  v_id  bigint;
  t     ticket;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  p_bearbeiter := ich_name();
  if p_client_id is not null then
    select id into v_id from foto where client_id = p_client_id;
    if found then return v_id; end if;
  end if;
  select * into t from ticket where id = p_ticket and standort_id = v_st and status <> 'storniert' for update;
  if not found then raise exception 'Ticket % nicht gefunden oder storniert', p_ticket; end if;
  if not rolle_in('admin', 'manager', 'trainer')
     and not (mein_sportler() is not null and (t.fahrer_id = mein_sportler() or t.kostentraeger_id = mein_sportler()
                                               or (t.rad_id is not null and mein_rad(t.rad_id)))) then
    raise exception 'Keine Berechtigung';
  end if;
  if not rolle_in('admin', 'manager', 'trainer') and (t.bestaetigt_am is not null or t.status <> 'offen') then
    raise exception 'Die Werkstatt hat das Ticket schon bestätigt – Fotos bitte direkt zeigen';
  end if;
  if (select count(*) from foto where ticket_id = p_ticket) >= 5 then
    raise exception 'Höchstens 5 Fotos pro Ticket – erst ein Foto löschen';
  end if;
  insert into foto (ticket_id, client_id, bearbeiter, mime, thumb, bild)
  values (p_ticket, p_client_id, p_bearbeiter, coalesce(p_mime, 'image/jpeg'), p_thumb, p_bild)
  on conflict (client_id) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from foto where client_id = p_client_id;
  end if;
  return v_id;
end $$;

-- Ein Zugang schließt offene Bestellungen des Artikels ab.
create or replace function bestellung_erhalten() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update bestellung set erhalten_am = now() where code = new.code and erhalten_am is null;
  return null;
end $$;

-- Verbrauch einer Pauschale: nur ein Artikel desselben Standorts.
create or replace function verbrauch_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.verbraucht_code is not null
     and (tg_op = 'INSERT' or new.verbraucht_code is distinct from old.verbraucht_code
          or new.standort_id is distinct from old.standort_id)
     and not exists (select 1 from artikel v where v.code = new.verbraucht_code and v.standort_id = new.standort_id) then
    raise exception 'Unbekannter Verbrauchsartikel: %', new.verbraucht_code;
  end if;
  return new;
end $$;

-- Sportler / Kostenträger (ab 21.3.0): Kürzel nur für Kostenträger und nur
-- vom Werkstatt-Manager; wer fährt oder einen Zugang hat, bleibt Sportler.
create or replace function sportler_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_alt text := case when tg_op = 'UPDATE' then old.kuerzel end;
  v_fest text;
begin
  new.kuerzel := nullif(upper(regexp_replace(coalesce(new.kuerzel, ''), '\s+', '', 'g')), '');
  if new.kuerzel is distinct from v_alt then
    if ich_id() is not null and not rolle_in('admin', 'manager') then
      raise exception 'Das Kürzel für die Rad-Nummern setzt nur der Werkstatt-Manager';
    end if;
    if new.kuerzel is not null then
      if new.art <> 'kostentraeger' then raise exception 'Ein Kürzel für Rad-Nummern gibt es nur bei Kostenträgern'; end if;
      if new.kuerzel !~ '^[A-Z]{2,4}$' then raise exception 'Kürzel: 2 bis 4 Buchstaben, z. B. DAS'; end if;
      if exists (select 1 from sportler where standort_id = new.standort_id and kuerzel = new.kuerzel and id is distinct from new.id) then
        raise exception 'Das Kürzel % hat schon ein anderer Kostenträger', new.kuerzel;
      end if;
      if exists (select 1 from standort where id = new.standort_id and rad_vorlage = new.kuerzel) then
        raise exception 'Das Kürzel % ist schon der feste Teil eurer eigenen Rad-Nummern', new.kuerzel;
      end if;
    end if;
  end if;
  if tg_op = 'UPDATE' and new.art = 'kostentraeger' and old.art <> 'kostentraeger' then
    if exists (select 1 from zuordnung where sportler_id = new.id and gueltig_bis is null) then
      raise exception '% fährt gerade ein Rad – erst dort den Fahrer ändern', new.name;
    end if;
    if exists (select 1 from konto where sportler_id = new.id) then
      raise exception '% hat einen Sportler-Zugang und bleibt deshalb Sportler', new.name;
    end if;
    -- Fest zugeordnetes Material (ab 21.6.1): erst dort die Zuordnung ändern
    select string_agg(nummer, ', ' order by nummer) into v_fest from stueck where sportler_id = new.id;
    if v_fest is not null then
      raise exception '% hat fest zugeordnetes Material (%) – erst dort „Fest zugeordnet an“ ändern', new.name, v_fest;
    end if;
  end if;
  if new.art = 'sportler' and new.kuerzel is not null then
    raise exception 'Erst das Kürzel für die Rad-Nummern entfernen';
  end if;
  return new;
end $$;

-- Ein Sportler-Zugang gehört zu einem Sportler, nicht zu einem Kostenträger.
create or replace function konto_sportler_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.sportler_id is not null and exists (select 1 from sportler where id = new.sportler_id and art = 'kostentraeger') then
    raise exception 'Kostenträger bekommen keinen Sportler-Zugang';
  end if;
  return new;
end $$;

-- Sportler umbenannt → Anmeldename seines Kontos folgt.
-- Sportler deaktiviert → seine Geräte werden abgemeldet.
create or replace function sportler_konto_abgleich() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint;
begin
  select id into v_k from konto where sportler_id = new.id;
  if v_k is null then return null; end if;
  if new.name is distinct from old.name then
    if name_vergeben(new.standort_id, new.name, v_k) then
      raise exception 'Den Namen % hat schon ein Konto an diesem Standort – bitte etwas anders schreiben', new.name;
    end if;
    update konto set name = trim(new.name) where id = v_k;
  end if;
  if old.aktiv and not new.aktiv then
    delete from sitzung where konto_id = v_k;
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------------
--  Lagerorte (ab 15.0.0): anlegen, ändern, löschen, sortieren — nur
--  Werkstatt-Manager. Buchen geht nur auf aktive Orte (ort_pruefen).
-- ---------------------------------------------------------------------
create or replace function ort_pruefen(p_st bigint, p_ort text) returns void
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_aktiv boolean;
begin
  select aktiv into v_aktiv from lagerort where standort_id = p_st and name = p_ort;
  if not found then raise exception 'Unbekannter Lagerort: %', coalesce(p_ort, '–'); end if;
  if not v_aktiv then raise exception 'Der Lagerort % ist deaktiviert', p_ort; end if;
end $$;

create or replace function lagerort_name_pruefen(p_st bigint, p_name text, p_ohne bigint) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v text := trim(coalesce(p_name, ''));
begin
  if v = '' then raise exception 'Name fehlt'; end if;
  if length(v) > 40 then raise exception 'Name zu lang (höchstens 40 Zeichen)'; end if;
  if v in ('am Rad', 'ausgemustert', 'alle', 'beim Sportler') or position('|' in v) > 0 then
    raise exception 'Diesen Namen bitte nicht verwenden: %', v;
  end if;
  if exists (select 1 from lagerort where standort_id = p_st and lower(name) = lower(v) and id is distinct from p_ohne) then
    raise exception 'Den Lagerort % gibt es schon', v;
  end if;
  return v;
end $$;

create or replace function lagerort_anlegen(p_name text, p_art text) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  v_name text;
  v_id   bigint;
begin
  if p_art is null or p_art not in ('raum', 'koffer', 'bekleidung') then raise exception 'Art fehlt: Raum, Koffer oder Bekleidung'; end if;
  v_name := lagerort_name_pruefen(v_st, p_name, null);
  insert into lagerort (standort_id, name, art, reihenfolge)
  values (v_st, v_name, p_art, coalesce((select max(reihenfolge) from lagerort where standort_id = v_st), 0) + 1)
  returning id into v_id;
  return v_id;
end $$;

-- Name, Art und aktiv ändern (leere Angaben bleiben, wie sie sind).
create or replace function lagerort_aendern(p_id bigint, p_name text default null, p_art text default null,
                                            p_aktiv boolean default null) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  l      lagerort;
  v_name text;
begin
  select * into l from lagerort where id = p_id and standort_id = v_st for update;
  if not found then raise exception 'Lagerort nicht gefunden'; end if;
  if nullif(trim(coalesce(p_name, '')), '') is not null then v_name := lagerort_name_pruefen(v_st, p_name, l.id); end if;

  if l.haupt and ((v_name is not null and v_name <> l.name) or (p_art is not null and p_art <> l.art) or p_aktiv is false) then
    raise exception '% ist der Hauptraum und lässt sich nicht umbenennen, umstellen oder deaktivieren', l.name;
  end if;

  if p_art is not null and p_art <> l.art then
    if p_art not in ('raum', 'koffer', 'bekleidung') then raise exception 'Art: Raum, Koffer oder Bekleidung'; end if;
    if l.art = 'koffer' and (exists (select 1 from koffer_soll where standort_id = v_st and ort = l.name)
                           or exists (select 1 from termin where standort_id = v_st and koffer = l.name)) then
      raise exception 'Erst Packliste und Termine von % entfernen, dann umstellen', l.name;
    end if;
    if l.art = 'raum' and exists (select 1 from rad where standort_id = v_st and ort = l.name) then
      raise exception 'In % stehen noch Räder – erst einen anderen Ort wählen', l.name;
    end if;
    update lagerort set art = p_art where id = l.id;
  end if;

  if p_aktiv is false and l.aktiv then
    if exists (select 1 from buchung where standort_id = v_st and ort = l.name group by code having sum(menge) <> 0) then
      raise exception 'In % liegt noch Material – erst umbuchen oder per Inventur auf 0 setzen', l.name;
    end if;
    if exists (select 1 from stueck where standort_id = v_st and ort = l.name) then
      raise exception 'In % liegen noch Ausrüstungsteile – erst einen anderen Ort wählen', l.name;
    end if;
    if exists (select 1 from rad where standort_id = v_st and ort = l.name) then
      raise exception 'In % stehen noch Räder – erst einen anderen Ort wählen', l.name;
    end if;
    if exists (select 1 from ticket where standort_id = v_st and arbeitsort = l.name and status in ('offen', 'angenommen')) then
      raise exception 'Offene Tickets werden in % bearbeitet – erst abschließen oder Arbeitsort ändern', l.name;
    end if;
    update lagerort set aktiv = false where id = l.id;
  elsif p_aktiv is true and not l.aktiv then
    update lagerort set aktiv = true where id = l.id;
  end if;

  if v_name is not null and v_name <> l.name then
    update lagerort set name = v_name where id = l.id;          -- Buchungen, Tickets, Packlisten … ziehen nach
    update stueck set ort = v_name where standort_id = v_st and ort = l.name;
    update rad set ort = v_name where standort_id = v_st and ort = l.name;
  end if;
end $$;

-- Löschen nur, solange der Ort nie benutzt wurde; sonst deaktivieren.
create or replace function lagerort_loeschen(p_id bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  l    lagerort;
begin
  select * into l from lagerort where id = p_id and standort_id = v_st for update;
  if not found then raise exception 'Lagerort nicht gefunden'; end if;
  if l.haupt then raise exception '% ist der Hauptraum und lässt sich nicht löschen', l.name; end if;
  if exists (select 1 from stueck where standort_id = v_st and ort = l.name) then
    raise exception 'In % liegen noch Ausrüstungsteile – erst einen anderen Ort wählen', l.name;
  end if;
  if exists (select 1 from rad where standort_id = v_st and ort = l.name) then
    raise exception 'In % stehen noch Räder – erst einen anderen Ort wählen', l.name;
  end if;
  begin
    delete from koffer_soll where standort_id = v_st and ort = l.name;
    update termin set koffer = null where standort_id = v_st and koffer = l.name;
    delete from lagerort where id = l.id;
  exception when foreign_key_violation then
    raise exception '% wurde schon benutzt (Buchungen, Tickets oder Inventur) – bitte deaktivieren statt löschen', l.name;
  end;
end $$;

-- Reihenfolge der Anzeige: Liste der Kennungen von oben nach unten.
create or replace function lagerorte_sortieren(p_ids bigint[]) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update lagerort l set reihenfolge = x.i
    from unnest(coalesce(p_ids, '{}')) with ordinality as x(id, i)
   where l.id = x.id and l.standort_id = v_st;
end $$;

-- Packlisten und Termine nur für Koffer.
create or replace function koffer_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_ort text;
begin
  if tg_table_name = 'termin' then v_ort := new.koffer; else v_ort := new.ort; end if;
  if v_ort is not null
     and not exists (select 1 from lagerort where standort_id = new.standort_id and name = v_ort and art = 'koffer') then
    raise exception '% ist kein Koffer', v_ort;
  end if;
  return new;
end $$;

-- Einzelstücke liegen an einem Lagerort des Standorts, am Rad oder sind ausgemustert.
-- Fest zugeordnet (ab 21.5.0): nur Sportler desselben Standorts, keine Kostenträger.
create or replace function stueck_sportler_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.sportler_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.sportler_id is not distinct from old.sportler_id and new.standort_id = old.standort_id then return new; end if;
  if not exists (select 1 from sportler where id = new.sportler_id and standort_id = new.standort_id and art = 'sportler') then
    raise exception 'Fest zuordnen geht nur an einen Sportler dieses Standorts (kein Kostenträger)';
  end if;
  return new;
end $$;

-- Ab 21.11.0: Wird ein Stück an ein Rad gehängt, entfällt die direkte
-- Zuordnung an einen Sportler — ab dann gilt der Fahrer des Rads.
create or replace function stueck_zuordnung_eins() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if new.rad_id is not null and (tg_op = 'INSERT' or new.rad_id is distinct from old.rad_id) then
    new.sportler_id := null;
  end if;
  return new;
end $$;

create or replace function stueck_ort_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.ort in ('am Rad', 'ausgemustert') then return new; end if;
  if tg_op = 'UPDATE' and new.ort = old.ort and new.standort_id = old.standort_id then return new; end if;
  if not exists (select 1 from lagerort where standort_id = new.standort_id and name = new.ort and aktiv) then
    raise exception 'Unbekannter oder deaktivierter Lagerort: %', new.ort;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
--  Bekleidung (ab 16.0.0): Bestand je Größe, Ausleihe an Sportler und
--  Rückgabe. Wird nie abgerechnet.
-- ---------------------------------------------------------------------
-- Größe beim Buchen prüfen: nur Größen des Artikels; bei Artikeln mit
-- Größen brauchen Zugang, Ausleihe und Rückgabe eine Größe.
create or replace function groesse_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_gr text[];
begin
  select groessen into v_gr from artikel where code = new.code;
  if new.groesse is not null and new.art not in ('storno', 'korrektur')
     and (v_gr is null or not (new.groesse = any (v_gr))) then
    raise exception 'Größe % gibt es bei % nicht', new.groesse, new.code;
  end if;
  if new.groesse is null and v_gr is not null and new.art in ('zugang', 'ausleihe', 'rueckgabe') then
    raise exception 'Bitte eine Größe angeben (%)', new.code;
  end if;
  if new.art in ('ausleihe', 'rueckgabe') and new.sportler_id is null then
    raise exception 'Sportler fehlt';
  end if;
  return new;
end $$;

-- Mehrere Teile an einen Sportler ausleihen (eine Gruppe → zusammen stornierbar).
-- p_posten: [{"code": "...", "groesse": "M", "menge": 1}, …]
create or replace function kleidung_ausleihen(p_sportler bigint, p_ort text, p_posten jsonb, p_notiz text default null)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_grp uuid   := gen_random_uuid();
  v_p   jsonb;
  v_m   numeric;
  v_n   integer := 0;
begin
  perform ort_pruefen(v_st, p_ort);
  if not exists (select 1 from sportler where id = p_sportler and standort_id = v_st and aktiv) then
    raise exception 'Unbekannter Sportler';
  end if;
  for v_p in select * from jsonb_array_elements(coalesce(p_posten, '[]'::jsonb)) loop
    v_m := (v_p ->> 'menge')::numeric;
    if v_m is null or v_m <= 0 then raise exception 'Menge fehlt'; end if;
    if not exists (select 1 from artikel where code = v_p ->> 'code' and standort_id = v_st) then
      raise exception 'Unbekannter Artikel: %', v_p ->> 'code';
    end if;
    insert into buchung (art, code, groesse, menge, ort, sportler_id, abrechnen, gruppe, notiz, bearbeiter, standort_id)
    values ('ausleihe', v_p ->> 'code', nullif(v_p ->> 'groesse', ''), -v_m, p_ort, p_sportler, false, v_grp,
            nullif(trim(p_notiz), ''), ich_name(), v_st);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Keine Teile gewählt'; end if;
  return v_n;
end $$;

-- Rückgabe in einen Lagerort; höchstens so viel, wie der Sportler hat.
create or replace function kleidung_rueckgabe(p_sportler bigint, p_ort text, p_posten jsonb, p_notiz text default null)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_grp uuid   := gen_random_uuid();
  v_p   jsonb;
  v_m   numeric;
  v_hat numeric;
  v_gr  text;
  v_n   integer := 0;
begin
  perform ort_pruefen(v_st, p_ort);
  if not exists (select 1 from sportler where id = p_sportler and standort_id = v_st) then raise exception 'Unbekannter Sportler'; end if;
  for v_p in select * from jsonb_array_elements(coalesce(p_posten, '[]'::jsonb)) loop
    v_m  := (v_p ->> 'menge')::numeric;
    v_gr := nullif(v_p ->> 'groesse', '');
    if v_m is null or v_m <= 0 then raise exception 'Menge fehlt'; end if;
    select coalesce(sum(menge), 0) into v_hat from v_ausgeliehen
     where sportler_id = p_sportler and code = v_p ->> 'code' and groesse is not distinct from v_gr;
    if v_m > v_hat then
      raise exception 'Zurück % % %, ausgeliehen sind nur %', v_m, v_p ->> 'code', coalesce(v_gr, ''), v_hat;
    end if;
    insert into buchung (art, code, groesse, menge, ort, sportler_id, abrechnen, gruppe, notiz, bearbeiter, standort_id)
    values ('rueckgabe', v_p ->> 'code', v_gr, v_m, p_ort, p_sportler, false, v_grp, nullif(trim(p_notiz), ''), ich_name(), v_st);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Keine Teile gewählt'; end if;
  return v_n;
end $$;

-- Zählen je Größe an einem Ort; die Differenz wird je Größe korrigiert.
-- p_zaehlung: [{"groesse": "M", "gezaehlt": 3}, …] (groesse null = ohne Größe)
create or replace function kleidung_zaehlen(p_code text, p_ort text, p_zaehlung jsonb)
returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_z   jsonb;
  v_gr  text;
  v_g   numeric;
  v_ist numeric;
  v_n   integer := 0;
begin
  if not exists (select 1 from artikel where code = p_code and standort_id = v_st) then raise exception 'Unbekannter Artikel: %', p_code; end if;
  perform ort_pruefen(v_st, p_ort);
  for v_z in select * from jsonb_array_elements(coalesce(p_zaehlung, '[]'::jsonb)) loop
    v_gr := nullif(v_z ->> 'groesse', '');
    v_g  := (v_z ->> 'gezaehlt')::numeric;
    if v_g is null or v_g < 0 then raise exception 'Ungültige Zählung für Größe %', coalesce(v_gr, '–'); end if;
    select coalesce(sum(menge), 0) into v_ist from buchung
     where code = p_code and ort = p_ort and groesse is not distinct from v_gr and standort_id = v_st;
    if v_g <> v_ist then
      insert into buchung (art, code, groesse, menge, ort, notiz, bearbeiter, standort_id)
      values ('korrektur', p_code, v_gr, v_g - v_ist, p_ort,
              'Inventur' || coalesce(' ' || v_gr, '') || ': gezählt ' || v_g || ', vorher ' || v_ist, ich_name(), v_st);
      v_n := v_n + 1;
    end if;
  end loop;
  insert into zaehlung (code, ort, bearbeiter, standort_id) values (p_code, p_ort, ich_name(), v_st)
  on conflict (code, ort) do update set gezaehlt_am = now(), bearbeiter = excluded.bearbeiter;
  return v_n;
end $$;

-- ---------------------------------------------------------------------
--  Vorgaben und eigene Einträge (ab 21.0.0): Prüfungen, Verwaltung,
--  Gesamt-Admin
-- ---------------------------------------------------------------------
-- Wer darf hier ändern? Vorgabe: nur der Gesamt-Admin (Ergebnis leer);
-- sonst Werkstatt-Manager des gewählten Standorts (Ergebnis = Standort).
create or replace function vorgabe_bereich(p_vorgabe boolean) returns bigint
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if coalesce(p_vorgabe, false) then
    if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
    if not ist_admin() then raise exception 'Vorgaben ändert nur der Gesamt-Admin'; end if;
    return null;
  end if;
  return recht_manager();
end $$;

-- Läuft gerade eine Änderung an den Vorgaben (Umbenennen, Zusammenführen)?
-- Dann prüfen die Trigger an rad, tag und kategorie nicht nach.
create or replace function vorgabe_laeuft() returns boolean
language sql stable set search_path = public, pg_temp as $$
  select coalesce(current_setting('werkstatt.vorgabe', true), '') = 'ja';
$$;

-- Räder stehen in einem Raum des Standorts oder beim Sportler (leer = nicht erfasst).
create or replace function rad_ort_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.ort is null or new.ort = 'beim Sportler' then return new; end if;
  if tg_op = 'UPDATE' and new.ort is not distinct from old.ort and new.standort_id = old.standort_id then return new; end if;
  if not exists (select 1 from lagerort where standort_id = new.standort_id and name = new.ort and art = 'raum' and aktiv) then
    raise exception 'Räder stehen in einem Raum des Standorts oder beim Sportler – unbekannt: %', new.ort;
  end if;
  return new;
end $$;

-- Radtyp muss es am Standort geben (Vorgabe oder eigener) und nicht ausgeblendet sein.
create or replace function rad_typ_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if vorgabe_laeuft() then return new; end if;
  if tg_op = 'UPDATE' and new.typ = old.typ and new.standort_id = old.standort_id then return new; end if;
  if not exists (select 1 from radtyp t
                  where t.name = new.typ and (t.standort_id is null or t.standort_id = new.standort_id)
                    and not exists (select 1 from ausblendung a where a.standort_id = new.standort_id and a.art = 'radtyp' and a.objekt_id = t.id)) then
    raise exception 'Unbekannter oder ausgeblendeter Radtyp: %', new.typ;
  end if;
  return new;
end $$;

-- Übergreifende Tags gehören zu einer Tag-Gruppe des Standorts (Vorgabe oder eigene).
create or replace function tag_gruppe_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.gruppe is null or vorgabe_laeuft() then return new; end if;
  if tg_op = 'UPDATE' and new.gruppe is not distinct from old.gruppe and new.standort_id = old.standort_id
     and new.name = old.name then return new; end if;
  if not exists (select 1 from tag_gruppe g where g.name = new.gruppe and (g.standort_id is null or g.standort_id = new.standort_id)) then
    raise exception 'Unbekannte Tag-Gruppe: %', new.gruppe;
  end if;
  -- Disziplinen sind die Radtypen (ab 21.1.0): anlegen und umbenennen nur dort
  if new.gruppe = 'Disziplin' then
    if tg_op = 'UPDATE' and old.gruppe = 'Disziplin' and new.name <> old.name then
      raise exception 'Disziplinen heißen wie die Radtypen – bitte den Radtyp umbenennen';
    end if;
    if not exists (select 1 from radtyp t
                    where lower(t.name) = lower(new.name) and lower(t.name) <> 'sonstiges'
                      and (t.standort_id is null or t.standort_id = new.standort_id)) then
      raise exception 'Disziplinen sind die Radtypen – „%“ ist keiner. Neue Disziplin: eigenen Radtyp anlegen', new.name;
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
--  Disziplin = Radtyp (ab 21.1.0). Die Tags der Gruppe „Disziplin“ führt
--  die Datenbank selbst: je Standort ein Tag je Radtyp (Vorgabe oder
--  eigener), außer „Sonstiges“. Umbenennen und Löschen eines Radtyps ziehen
--  mit. Ein Teil darf mehrere Disziplinen haben; keine heißt „passt zu allem“.
-- ---------------------------------------------------------------------
create or replace function disziplin_abgleich(p_standort bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_vorher text := coalesce(current_setting('werkstatt.vorgabe', true), '');
begin
  perform set_config('werkstatt.vorgabe', 'ja', true);
  insert into tag (standort_id, gruppe, name)
    select distinct on (s.id, lower(t.name)) s.id, 'Disziplin', t.name
      from standort s join radtyp t on t.standort_id is null or t.standort_id = s.id
     where (p_standort is null or s.id = p_standort) and lower(t.name) <> 'sonstiges'
     order by s.id, lower(t.name), t.standort_id nulls first
  on conflict (standort_id, gruppe, lower(name)) where gruppe is not null
  do update set name = excluded.name where tag.name <> excluded.name;
  perform set_config('werkstatt.vorgabe', v_vorher, true);
end $$;

-- Radtyp umbenannt: Disziplin-Tags ziehen mit. Gibt es den neuen Namen am
-- Standort schon als Disziplin, wandern die Zuordnungen dorthin.
create or replace function disziplin_umbenennen(p_standort bigint, p_alt text, p_neu text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_vorher text := coalesce(current_setting('werkstatt.vorgabe', true), '');
  r      tag;
  v_ziel bigint;
begin
  perform set_config('werkstatt.vorgabe', 'ja', true);
  for r in select * from tag where gruppe = 'Disziplin' and lower(name) = lower(p_alt)
            and (p_standort is null or standort_id = p_standort) loop
    select id into v_ziel from tag where gruppe = 'Disziplin' and standort_id = r.standort_id and lower(name) = lower(p_neu) and id <> r.id;
    if v_ziel is null then
      update tag set name = p_neu where id = r.id;
    else
      insert into artikel_tag (code, tag_id) select code, v_ziel from artikel_tag where tag_id = r.id on conflict do nothing;
      insert into stueck_tag (nummer, tag_id) select nummer, v_ziel from stueck_tag where tag_id = r.id on conflict do nothing;
      delete from tag where id = r.id;
    end if;
  end loop;
  perform set_config('werkstatt.vorgabe', v_vorher, true);
end $$;

-- Disziplin-Tags löscht nur die Datenbank (mit dem Radtyp).
create or replace function disziplin_loeschen_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if vorgabe_laeuft() then return old; end if;
  raise exception 'Disziplinen sind die Radtypen – „%“ verschwindet mit dem Radtyp', old.name;
end $$;

-- Vorgabe-Kategorien: Name und Buchstabe ändert nur der Gesamt-Admin
-- (über vorgabe_kategorie_speichern). Ausblenden (aktiv) darf der Standort.
create or replace function kategorie_vorgabe_schutz() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if vorgabe_laeuft() then return new; end if;
  if tg_op = 'INSERT' then
    new.vorgabe := exists (select 1 from vorgabe_kategorie v where v.buchstabe = new.buchstabe);
    if new.vorgabe then select v.name into new.name from vorgabe_kategorie v where v.buchstabe = new.buchstabe; end if;
    return new;
  end if;
  if old.vorgabe and (new.name is distinct from old.name or new.buchstabe is distinct from old.buchstabe or not new.vorgabe) then
    raise exception 'Kategorie % ist eine Vorgabe – den Namen ändert nur der Gesamt-Admin', old.buchstabe;
  end if;
  if new.vorgabe and not old.vorgabe then raise exception 'Keine Berechtigung'; end if;
  return new;
end $$;

-- Merkmale an Rad, Artikel und Einzelstück prüfen: nur Merkmale, die zum
-- Radtyp bzw. zur Kategorie passen, nur gültige Werte; Pflichtangaben des
-- Standorts müssen da sein. Geprüft wird nur, was sich ändert.
create or replace function merkmale_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_neu  jsonb := to_jsonb(new);
  v_alt  jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) -> 'merkmale' else '{}'::jsonb end;
  v_st   bigint := new.standort_id;
  v_typ  bigint;
  v_b    text;
  v_wo   text;
  v_k    text;
  v_v    jsonb;
  m      merkmal;
  v_name text;
begin
  if vorgabe_laeuft() then return new; end if;
  new.merkmale := jsonb_strip_nulls(coalesce(new.merkmale, '{}'::jsonb));
  if jsonb_typeof(new.merkmale) <> 'object' then raise exception 'Merkmale: ungültige Angabe'; end if;
  if tg_table_name = 'rad' then
    if tg_op = 'UPDATE' and new.merkmale = v_alt and v_neu ->> 'typ' = to_jsonb(old) ->> 'typ' then return new; end if;
    select id into v_typ from radtyp where name = v_neu ->> 'typ' and (standort_id is null or standort_id = v_st);
    v_wo := 'Radtyp ' || (v_neu ->> 'typ');
  else
    if tg_op = 'UPDATE' and new.merkmale = v_alt then return new; end if;
    v_b := code_buchstabe(coalesce(v_neu ->> 'code', v_neu ->> 'nummer'));
    v_wo := 'Kategorie ' || coalesce(v_b, '–');
  end if;

  for v_k, v_v in select key, value from jsonb_each(new.merkmale) loop
    if v_alt -> v_k is not distinct from v_v then continue; end if;   -- unverändert
    if v_k !~ '^[0-9]{1,18}$' then raise exception 'Merkmale: ungültiger Schlüssel %', v_k; end if;
    select * into m from merkmal where id = v_k::bigint and (standort_id is null or standort_id = v_st);
    if not found then raise exception 'Unbekanntes Merkmal: %', v_k; end if;
    if not exists (select 1 from merkmal_ziel z
                    where z.merkmal_id = m.id and (z.standort_id is null or z.standort_id = v_st)
                      and (z.radtyp_id = v_typ or z.buchstabe = v_b)) then
      raise exception 'Das Merkmal „%“ gehört nicht zu %', m.name, v_wo;
    end if;
    if m.typ = 'auswahl' then
      if jsonb_typeof(v_v) <> 'number' or (v_v #>> '{}') !~ '^[0-9]{1,18}$'
         or not exists (select 1 from merkmal_wert w
                         where w.id = (v_v #>> '{}')::bigint and w.merkmal_id = m.id
                           and (w.standort_id is null or w.standort_id = v_st)
                           and (w.radtyp_id is null or w.radtyp_id = v_typ)
                           and not exists (select 1 from ausblendung a where a.standort_id = v_st and a.art = 'merkmal_wert' and a.objekt_id = w.id)) then
        raise exception 'Ungültiger Wert für „%“', m.name;
      end if;
    elsif m.typ = 'zahl' then
      if jsonb_typeof(v_v) <> 'number' then raise exception '„%“: bitte eine Zahl', m.name; end if;
    elsif m.typ = 'janein' then
      if jsonb_typeof(v_v) <> 'boolean' then raise exception '„%“: ja oder nein', m.name; end if;
    else
      if jsonb_typeof(v_v) <> 'string' or btrim(v_v #>> '{}') = '' or length(v_v #>> '{}') > 200 then
        raise exception '„%“: Text mit 1 bis 200 Zeichen', m.name;
      end if;
    end if;
  end loop;

  select string_agg(mm.name, ', ' order by mm.name) into v_name
    from merkmal_pflicht p
    join merkmal_ziel z on z.id = p.ziel_id
    join merkmal mm on mm.id = z.merkmal_id
   where p.standort_id = v_st
     and (z.radtyp_id = v_typ or z.buchstabe = v_b)
     and not exists (select 1 from ausblendung a where a.standort_id = v_st and a.art = 'merkmal_ziel' and a.objekt_id = z.id)
     and not new.merkmale ? z.merkmal_id::text;
  if v_name is not null then raise exception 'Pflichtangabe fehlt: %', v_name; end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
--  Zusammenführen: Eigene Einträge eines Standorts, die wie eine Vorgabe
--  heißen, gehen in der Vorgabe auf. Angaben an Rädern, Artikeln und
--  Einzelstücken ziehen mit. Nur intern (vorgabe_laeuft ist gesetzt).
-- ---------------------------------------------------------------------
-- Angaben mit Wert p_alt (eigener Wert eines Standorts) auf p_neu umhängen, p_alt löschen.
create or replace function wert_ersetzen(p_alt bigint, p_neu bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  w merkmal_wert;
  k text;
begin
  select * into w from merkmal_wert where id = p_alt;
  if not found or w.standort_id is null then return; end if;
  k := w.merkmal_id::text;
  update rad     set merkmale = jsonb_set(merkmale, array[k], to_jsonb(p_neu)) where standort_id = w.standort_id and merkmale -> k = to_jsonb(w.id);
  update artikel set merkmale = jsonb_set(merkmale, array[k], to_jsonb(p_neu)) where standort_id = w.standort_id and merkmale -> k = to_jsonb(w.id);
  update stueck  set merkmale = jsonb_set(merkmale, array[k], to_jsonb(p_neu)) where standort_id = w.standort_id and merkmale -> k = to_jsonb(w.id);
  delete from ausblendung where art = 'merkmal_wert' and objekt_id = w.id;
  delete from merkmal_wert where id = w.id;
end $$;

-- Eigener Wert w wird durch einen gleichnamigen Wert y ersetzt (Vorgabe oder
-- schon vorhandener eigener Wert desselben Standorts), falls es den gibt.
create or replace function wert_doppelt_aufloesen(p_wert bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  w merkmal_wert;
  v_y bigint;
begin
  select * into w from merkmal_wert where id = p_wert;
  if not found or w.standort_id is null then return; end if;
  select x.id into v_y from merkmal_wert x
   where x.id <> w.id and x.merkmal_id = w.merkmal_id and x.radtyp_id is not distinct from w.radtyp_id
     and lower(x.wert) = lower(w.wert) and (x.standort_id is null or x.standort_id = w.standort_id)
   order by x.standort_id nulls first, x.id limit 1;
  if v_y is not null then perform wert_ersetzen(w.id, v_y); end if;
end $$;

-- Eigene Zuordnung z entfällt, wenn es dieselbe schon gibt (Vorgabe oder
-- eigene); die Pflicht-Einstellung geht auf die verbleibende über.
create or replace function ziel_doppelt_aufloesen(p_ziel bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  z merkmal_ziel;
  y merkmal_ziel;
begin
  select * into z from merkmal_ziel where id = p_ziel;
  if not found or z.standort_id is null then return; end if;
  select * into y from merkmal_ziel x
   where x.id <> z.id and x.merkmal_id = z.merkmal_id and x.radtyp_id is not distinct from z.radtyp_id
     and x.buchstabe is not distinct from z.buchstabe and (x.standort_id is null or x.standort_id = z.standort_id)
   order by x.standort_id nulls first, x.id limit 1;
  if not found then return; end if;
  insert into merkmal_pflicht (standort_id, ziel_id)
    select p.standort_id, y.id from merkmal_pflicht p where p.ziel_id = z.id
  on conflict do nothing;
  delete from ausblendung where art = 'merkmal_ziel' and objekt_id = z.id;
  delete from merkmal_ziel where id = z.id;
end $$;

create or replace function vorgabe_zusammenfuehren(p_art text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  r  record;
  z  record;
  rt radtyp;
  tg tag_gruppe;
  m  merkmal;
  w  merkmal_wert;
  zz merkmal_ziel;
begin
  perform set_config('werkstatt.vorgabe', 'ja', true);
  if p_art = 'radtyp' then
    select * into rt from radtyp where id = p_id and standort_id is null;
    for r in select * from radtyp where standort_id is not null and lower(name) = lower(rt.name) loop
      update rad set typ = rt.name where standort_id = r.standort_id and typ = r.name;
      -- Zuordnungen: auf die Vorgabe umhängen; gibt es sie dort schon, entfällt die eigene
      for zz in select * from merkmal_ziel where radtyp_id = r.id loop
        if exists (select 1 from merkmal_ziel x where x.merkmal_id = zz.merkmal_id and x.radtyp_id = rt.id and x.standort_id = zz.standort_id) then
          insert into merkmal_pflicht (standort_id, ziel_id)
            select p.standort_id, x.id from merkmal_pflicht p, merkmal_ziel x
             where p.ziel_id = zz.id and x.merkmal_id = zz.merkmal_id and x.radtyp_id = rt.id and x.standort_id = zz.standort_id
          on conflict do nothing;
          delete from ausblendung where art = 'merkmal_ziel' and objekt_id = zz.id;
          delete from merkmal_ziel where id = zz.id;
        else
          update merkmal_ziel set radtyp_id = rt.id where id = zz.id;
          perform ziel_doppelt_aufloesen(zz.id);
        end if;
      end loop;
      -- Werte, die nur bei diesem Radtyp gelten
      for w in select * from merkmal_wert where radtyp_id = r.id loop
        select x.id into z from merkmal_wert x
         where x.merkmal_id = w.merkmal_id and x.radtyp_id = rt.id and x.standort_id = w.standort_id and lower(x.wert) = lower(w.wert);
        if found then
          perform wert_ersetzen(w.id, z.id);
        else
          update merkmal_wert set radtyp_id = rt.id where id = w.id;
          perform wert_doppelt_aufloesen(w.id);
        end if;
      end loop;
      delete from ausblendung where art = 'radtyp' and objekt_id = r.id;
      delete from radtyp where id = r.id;
    end loop;

  elsif p_art = 'tag_gruppe' then
    select * into tg from tag_gruppe where id = p_id and standort_id is null;
    for r in select * from tag_gruppe where standort_id is not null and lower(name) = lower(tg.name) loop
      update tag set gruppe = tg.name where standort_id = r.standort_id and gruppe = r.name;
      delete from ausblendung where art = 'tag_gruppe' and objekt_id = r.id;
      delete from tag_gruppe where id = r.id;
    end loop;

  elsif p_art = 'merkmal' then
    select * into m from merkmal where id = p_id and standort_id is null;
    for r in select * from merkmal where standort_id is not null and lower(name) = lower(m.name) loop
      if r.typ <> m.typ then
        raise exception 'Das Merkmal „%“ ist in % vom Typ %, die Vorgabe vom Typ % – erst angleichen',
          r.name, (select name from standort where id = r.standort_id), r.typ, m.typ;
      end if;
      update rad    set merkmale = (merkmale - r.id::text) || jsonb_build_object(m.id::text, merkmale -> r.id::text)
       where standort_id = r.standort_id and merkmale ? r.id::text;
      update artikel set merkmale = (merkmale - r.id::text) || jsonb_build_object(m.id::text, merkmale -> r.id::text)
       where standort_id = r.standort_id and merkmale ? r.id::text;
      update stueck set merkmale = (merkmale - r.id::text) || jsonb_build_object(m.id::text, merkmale -> r.id::text)
       where standort_id = r.standort_id and merkmale ? r.id::text;
      update merkmal_wert set merkmal_id = m.id where merkmal_id = r.id;
      for z in select id from merkmal_wert where merkmal_id = m.id and standort_id = r.standort_id loop
        perform wert_doppelt_aufloesen(z.id);
      end loop;
      for z in select * from merkmal_ziel where merkmal_id = r.id loop
        if exists (select 1 from merkmal_ziel x
                    where x.merkmal_id = m.id and x.radtyp_id is not distinct from z.radtyp_id and x.buchstabe is not distinct from z.buchstabe
                      and (x.standort_id is null or x.standort_id = z.standort_id)) then
          insert into merkmal_pflicht (standort_id, ziel_id)
            select p.standort_id, x.id from merkmal_pflicht p, merkmal_ziel x
             where p.ziel_id = z.id and x.merkmal_id = m.id and x.radtyp_id is not distinct from z.radtyp_id
               and x.buchstabe is not distinct from z.buchstabe and (x.standort_id is null or x.standort_id = z.standort_id)
          on conflict do nothing;
          delete from ausblendung where art = 'merkmal_ziel' and objekt_id = z.id;
          delete from merkmal_ziel where id = z.id;
        else
          update merkmal_ziel set merkmal_id = m.id where id = z.id;
        end if;
      end loop;
      delete from merkmal where id = r.id;
    end loop;

  elsif p_art = 'merkmal_wert' then
    select * into w from merkmal_wert where id = p_id and standort_id is null;
    for z in select id from merkmal_wert
              where standort_id is not null and merkmal_id = w.merkmal_id and radtyp_id is not distinct from w.radtyp_id
                and lower(wert) = lower(w.wert) loop
      perform wert_doppelt_aufloesen(z.id);
    end loop;

  elsif p_art = 'merkmal_ziel' then
    select * into zz from merkmal_ziel where id = p_id and standort_id is null;
    for z in select id from merkmal_ziel
              where standort_id is not null and merkmal_id = zz.merkmal_id and radtyp_id is not distinct from zz.radtyp_id
                and buchstabe is not distinct from zz.buchstabe loop
      perform ziel_doppelt_aufloesen(z.id);
    end loop;
  end if;
  perform set_config('werkstatt.vorgabe', '', true);
end $$;

-- ---------------------------------------------------------------------
--  Verwaltung: Radtypen, Tag-Gruppen, Merkmale, Werte, Zuordnungen.
--  p_vorgabe = true: Vorgabe für alle Standorte (nur Gesamt-Admin);
--  sonst eigener Eintrag des gewählten Standorts (Werkstatt-Manager).
--  Geändert werden nur Einträge der eigenen Ebene. Heißt eine neue oder
--  umbenannte Vorgabe wie ein eigener Eintrag eines Standorts, gehen die
--  eigenen Einträge in ihr auf (vorgabe_zusammenfuehren).
-- ---------------------------------------------------------------------
create or replace function radtyp_speichern(p_id bigint, p_name text, p_kuerzel text, p_vorgabe boolean default false)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := vorgabe_bereich(p_vorgabe);
  v_name text := btrim(coalesce(p_name, ''));
  v_k    text := upper(btrim(coalesce(p_kuerzel, '')));
  t      radtyp;
  v_id   bigint;
begin
  if v_name = '' or length(v_name) > 30 or position('|' in v_name) > 0 then raise exception 'Name: 1 bis 30 Zeichen, ohne |'; end if;
  if v_k !~ '^[A-Z]{2,3}$' then raise exception 'Kürzel: 2 bis 3 Buchstaben A–Z'; end if;
  if exists (select 1 from radtyp where lower(name) = lower(v_name) and id is distinct from p_id
               and (standort_id is null or standort_id is not distinct from v_st)) then
    raise exception 'Den Radtyp % gibt es schon', v_name;
  end if;
  if exists (select 1 from radtyp where kuerzel = v_k and id is distinct from p_id
               and (standort_id is null or standort_id is not distinct from v_st
                    or (v_st is null and lower(name) <> lower(v_name)))) then
    raise exception 'Das Kürzel % ist schon vergeben', v_k;
  end if;
  if p_id is null then
    insert into radtyp (standort_id, name, kuerzel, reihenfolge)
    values (v_st, v_name, v_k, coalesce((select max(reihenfolge) from radtyp where standort_id is not distinct from v_st), 0) + 1)
    returning id into v_id;
  else
    select * into t from radtyp where id = p_id and standort_id is not distinct from v_st for update;
    if not found then raise exception 'Radtyp nicht gefunden oder nicht änderbar'; end if;
    update radtyp set name = v_name, kuerzel = v_k where id = t.id;
    if v_name <> t.name then
      perform set_config('werkstatt.vorgabe', 'ja', true);
      update rad set typ = v_name where typ = t.name and (v_st is null or standort_id = v_st);
      perform set_config('werkstatt.vorgabe', '', true);
      perform disziplin_umbenennen(v_st, t.name, v_name);
    end if;
    v_id := t.id;
  end if;
  if v_st is null then perform vorgabe_zusammenfuehren('radtyp', v_id); end if;
  perform disziplin_abgleich(v_st);
  return v_id;
end $$;

create or replace function tag_gruppe_speichern(p_id bigint, p_name text, p_vorgabe boolean default false)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := vorgabe_bereich(p_vorgabe);
  v_name text := btrim(coalesce(p_name, ''));
  g      tag_gruppe;
  v_id   bigint;
begin
  if v_name = '' or length(v_name) > 30 or position('|' in v_name) > 0 then raise exception 'Name: 1 bis 30 Zeichen, ohne |'; end if;
  if exists (select 1 from tag_gruppe where lower(name) = lower(v_name) and id is distinct from p_id
               and (standort_id is null or standort_id is not distinct from v_st)) then
    raise exception 'Die Tag-Gruppe % gibt es schon', v_name;
  end if;
  if p_id is null then
    insert into tag_gruppe (standort_id, name, reihenfolge)
    values (v_st, v_name, coalesce((select max(reihenfolge) from tag_gruppe where standort_id is not distinct from v_st), 0) + 1)
    returning id into v_id;
  else
    select * into g from tag_gruppe where id = p_id and standort_id is not distinct from v_st for update;
    if not found then raise exception 'Tag-Gruppe nicht gefunden oder nicht änderbar'; end if;
    if g.name = 'Marke' and g.standort_id is null and v_name <> g.name then
      raise exception 'Die Gruppe Marke gehört zum Feld „Marke“ und behält ihren Namen';
    end if;
    if g.name = 'Disziplin' and g.standort_id is null and v_name <> g.name then
      raise exception 'Die Gruppe Disziplin gehört zu den Radtypen und behält ihren Namen';
    end if;
    update tag_gruppe set name = v_name where id = g.id;
    if v_name <> g.name then
      perform set_config('werkstatt.vorgabe', 'ja', true);
      update tag set gruppe = v_name where gruppe = g.name and (v_st is null or standort_id = v_st);
      perform set_config('werkstatt.vorgabe', '', true);
    end if;
    v_id := g.id;
  end if;
  if v_st is null then perform vorgabe_zusammenfuehren('tag_gruppe', v_id); end if;
  return v_id;
end $$;

create or replace function merkmal_speichern(p_id bigint, p_name text, p_typ text, p_einheit text, p_vorgabe boolean default false)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := vorgabe_bereich(p_vorgabe);
  v_name text := btrim(coalesce(p_name, ''));
  v_e    text := nullif(btrim(coalesce(p_einheit, '')), '');
  m      merkmal;
  v_id   bigint;
begin
  if v_name = '' or length(v_name) > 40 then raise exception 'Name: 1 bis 40 Zeichen'; end if;
  if p_typ is null or p_typ not in ('auswahl', 'zahl', 'text', 'janein') then raise exception 'Typ: Auswahl, Zahl, Text oder Ja/Nein'; end if;
  if v_e is not null and length(v_e) > 10 then raise exception 'Einheit: höchstens 10 Zeichen'; end if;
  if exists (select 1 from merkmal where lower(name) = lower(v_name) and id is distinct from p_id
               and (standort_id is null or standort_id is not distinct from v_st)) then
    raise exception 'Das Merkmal % gibt es schon', v_name;
  end if;
  if p_id is null then
    insert into merkmal (standort_id, name, typ, einheit, reihenfolge)
    values (v_st, v_name, p_typ, v_e, coalesce((select max(reihenfolge) from merkmal where standort_id is not distinct from v_st), 0) + 1)
    returning id into v_id;
  else
    select * into m from merkmal where id = p_id and standort_id is not distinct from v_st for update;
    if not found then raise exception 'Merkmal nicht gefunden oder nicht änderbar'; end if;
    if p_typ <> m.typ then
      if exists (select 1 from rad where merkmale ? m.id::text) or exists (select 1 from artikel where merkmale ? m.id::text)
         or exists (select 1 from stueck where merkmale ? m.id::text) then
        raise exception 'Der Typ lässt sich nicht mehr ändern – „%“ ist schon eingetragen', m.name;
      end if;
      delete from merkmal_wert where merkmal_id = m.id;
    end if;
    update merkmal set name = v_name, typ = p_typ, einheit = v_e where id = m.id;
    v_id := m.id;
  end if;
  if v_st is null then perform vorgabe_zusammenfuehren('merkmal', v_id); end if;
  return v_id;
end $$;

create or replace function merkmal_wert_speichern(p_id bigint, p_merkmal bigint, p_radtyp bigint, p_wert text, p_vorgabe boolean default false)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := vorgabe_bereich(p_vorgabe);
  v_w    text := btrim(coalesce(p_wert, ''));
  w      merkmal_wert;
  m      merkmal;
  v_id   bigint;
begin
  if v_w = '' or length(v_w) > 40 then raise exception 'Wert: 1 bis 40 Zeichen'; end if;
  if p_id is not null then
    select * into w from merkmal_wert where id = p_id and standort_id is not distinct from v_st for update;
    if not found then raise exception 'Wert nicht gefunden oder nicht änderbar'; end if;
  end if;
  select * into m from merkmal
   where id = coalesce(w.merkmal_id, p_merkmal) and (standort_id is null or standort_id is not distinct from v_st);
  if not found then raise exception 'Unbekanntes Merkmal'; end if;
  if m.typ <> 'auswahl' then raise exception '„%“ hat keine Werte zur Auswahl', m.name; end if;
  if v_st is null and m.standort_id is not null then raise exception 'Vorgabe-Werte nur bei Vorgabe-Merkmalen'; end if;
  if p_id is null and p_radtyp is not null
     and not exists (select 1 from radtyp where id = p_radtyp and (standort_id is null or standort_id is not distinct from v_st)) then
    raise exception 'Unbekannter Radtyp';
  end if;
  if exists (select 1 from merkmal_wert x
              where x.merkmal_id = m.id and x.id is distinct from p_id
                and x.radtyp_id is not distinct from (case when p_id is null then p_radtyp else w.radtyp_id end)
                and lower(x.wert) = lower(v_w) and (x.standort_id is null or x.standort_id is not distinct from v_st)) then
    raise exception 'Den Wert % gibt es schon', v_w;
  end if;
  if p_id is null then
    insert into merkmal_wert (merkmal_id, standort_id, radtyp_id, wert, reihenfolge)
    values (m.id, v_st, p_radtyp, v_w, coalesce((select max(reihenfolge) from merkmal_wert where merkmal_id = m.id), 0) + 1)
    returning id into v_id;
  else
    update merkmal_wert set wert = v_w where id = w.id;
    v_id := w.id;
  end if;
  if v_st is null then perform vorgabe_zusammenfuehren('merkmal_wert', v_id); end if;
  return v_id;
end $$;

-- Merkmal bei einem Radtyp bzw. einer Kategorie abfragen (p_an) oder nicht mehr.
-- Angaben, die schon eingetragen sind, bleiben beim Entfernen erhalten.
create or replace function merkmal_ziel_setzen(p_merkmal bigint, p_radtyp bigint, p_buchstabe text, p_an boolean, p_vorgabe boolean default false)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := vorgabe_bereich(p_vorgabe);
  v_b  text := nullif(upper(btrim(coalesce(p_buchstabe, ''))), '');
  v_id bigint;
begin
  if (p_radtyp is null) = (v_b is null) then raise exception 'Radtyp oder Kategorie angeben'; end if;
  if not exists (select 1 from merkmal where id = p_merkmal and (standort_id is null or standort_id is not distinct from v_st)) then
    raise exception 'Unbekanntes Merkmal';
  end if;
  if p_radtyp is not null and not exists (select 1 from radtyp where id = p_radtyp and (standort_id is null or standort_id is not distinct from v_st)) then
    raise exception 'Unbekannter Radtyp';
  end if;
  if v_b is not null and v_st is null and not exists (select 1 from vorgabe_kategorie where buchstabe = v_b) then
    raise exception 'Kategorie % ist keine Vorgabe', v_b;
  end if;
  if v_b is not null and v_st is not null and not exists (select 1 from kategorie where standort_id = v_st and buchstabe = v_b) then
    raise exception 'Unbekannte Kategorie: %', v_b;
  end if;
  if coalesce(p_an, true) then
    select id into v_id from merkmal_ziel
     where merkmal_id = p_merkmal and radtyp_id is not distinct from p_radtyp and buchstabe is not distinct from v_b
       and (standort_id is null or standort_id is not distinct from v_st)
     order by standort_id nulls first limit 1;
    if v_id is not null then return v_id; end if;
    insert into merkmal_ziel (merkmal_id, standort_id, radtyp_id, buchstabe, reihenfolge)
    values (p_merkmal, v_st, p_radtyp, v_b,
            coalesce((select max(reihenfolge) from merkmal_ziel where radtyp_id is not distinct from p_radtyp and buchstabe is not distinct from v_b), 0) + 1)
    returning id into v_id;
    if v_st is null then perform vorgabe_zusammenfuehren('merkmal_ziel', v_id); end if;
    return v_id;
  end if;
  delete from merkmal_ziel
   where merkmal_id = p_merkmal and radtyp_id is not distinct from p_radtyp and buchstabe is not distinct from v_b
     and standort_id is not distinct from v_st
  returning id into v_id;
  if v_id is null then raise exception 'Zuordnung nicht gefunden oder nicht änderbar'; end if;
  delete from ausblendung where art = 'merkmal_ziel' and objekt_id = v_id;
  return v_id;
end $$;

-- Pflichtangabe am Standort an/aus (auch bei Vorgaben).
create or replace function merkmal_pflicht_setzen(p_ziel bigint, p_an boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  if not exists (select 1 from merkmal_ziel where id = p_ziel and (standort_id is null or standort_id = v_st)) then
    raise exception 'Zuordnung nicht gefunden';
  end if;
  if coalesce(p_an, false) then
    insert into merkmal_pflicht (standort_id, ziel_id) values (v_st, p_ziel) on conflict do nothing;
  else
    delete from merkmal_pflicht where standort_id = v_st and ziel_id = p_ziel;
  end if;
end $$;

-- Am Standort aus- bzw. wieder einblenden: Radtyp, Tag-Gruppe, Merkmal bei
-- einem Radtyp/einer Kategorie (merkmal_ziel) oder Wert.
create or replace function ausblenden(p_art text, p_id bigint, p_aus boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  v_ok boolean;
begin
  v_ok := case p_art
    when 'radtyp'       then exists (select 1 from radtyp where id = p_id and (standort_id is null or standort_id = v_st))
    when 'tag_gruppe'   then exists (select 1 from tag_gruppe where id = p_id and (standort_id is null or standort_id = v_st))
    when 'merkmal_ziel' then exists (select 1 from merkmal_ziel where id = p_id and (standort_id is null or standort_id = v_st))
    when 'merkmal_wert' then exists (select 1 from merkmal_wert where id = p_id and (standort_id is null or standort_id = v_st))
    else false end;
  if not v_ok then raise exception 'Nicht gefunden'; end if;
  if p_art = 'tag_gruppe' and exists (select 1 from tag_gruppe where id = p_id and name = 'Marke' and standort_id is null) then
    raise exception 'Die Gruppe Marke lässt sich nicht ausblenden';
  end if;
  if coalesce(p_aus, true) then
    insert into ausblendung (standort_id, art, objekt_id) values (v_st, p_art, p_id) on conflict do nothing;
  else
    delete from ausblendung where standort_id = v_st and art = p_art and objekt_id = p_id;
  end if;
end $$;

-- Löschen, solange nichts mehr daran hängt; sonst ausblenden.
create or replace function eintrag_loeschen(p_art text, p_id bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint;
  v_von bigint;
  v_n   integer;
  v_name text;
begin
  if p_art = 'radtyp' then select standort_id, name into v_von, v_name from radtyp where id = p_id;
  elsif p_art = 'tag_gruppe' then select standort_id, name into v_von, v_name from tag_gruppe where id = p_id;
  elsif p_art = 'merkmal' then select standort_id, name into v_von, v_name from merkmal where id = p_id;
  elsif p_art = 'merkmal_wert' then select standort_id, wert into v_von, v_name from merkmal_wert where id = p_id;
  else raise exception 'Unbekannte Art: %', p_art;
  end if;
  if v_name is null then raise exception 'Nicht gefunden'; end if;
  v_st := vorgabe_bereich(v_von is null);
  if v_von is distinct from v_st then raise exception 'Nicht gefunden oder nicht änderbar'; end if;

  if p_art = 'radtyp' then
    select count(*) into v_n from rad where typ = v_name and (v_st is null or standort_id = v_st);
    if v_n > 0 then raise exception 'Radtyp % hat noch % Räder – ausblenden statt löschen', v_name, v_n; end if;
    delete from ausblendung a using merkmal_ziel z where a.art = 'merkmal_ziel' and a.objekt_id = z.id and z.radtyp_id = p_id;
    delete from ausblendung a using merkmal_wert w where a.art = 'merkmal_wert' and a.objekt_id = w.id and w.radtyp_id = p_id;
    delete from ausblendung where art = 'radtyp' and objekt_id = p_id;
    delete from radtyp where id = p_id;
    -- Disziplin-Tag fällt mit weg (Teile verlieren nur diesen Tag)
    perform set_config('werkstatt.vorgabe', 'ja', true);
    delete from tag where gruppe = 'Disziplin' and lower(name) = lower(v_name) and (v_st is null or standort_id = v_st);
    perform set_config('werkstatt.vorgabe', '', true);
  elsif p_art = 'tag_gruppe' then
    if v_st is null and v_name = 'Marke' then raise exception 'Die Gruppe Marke gehört zum Feld „Marke“'; end if;
    if v_st is null and v_name = 'Disziplin' then raise exception 'Die Gruppe Disziplin gehört zu den Radtypen'; end if;
    select count(*) into v_n from tag where gruppe = v_name and (v_st is null or standort_id = v_st);
    if v_n > 0 then raise exception 'In der Gruppe % stehen noch % Tags – erst die Tags löschen', v_name, v_n; end if;
    delete from ausblendung where art = 'tag_gruppe' and objekt_id = p_id;
    delete from tag_gruppe where id = p_id;
  elsif p_art = 'merkmal' then
    select (select count(*) from rad where merkmale ? p_id::text) + (select count(*) from artikel where merkmale ? p_id::text)
         + (select count(*) from stueck where merkmale ? p_id::text) into v_n;
    if v_n > 0 then raise exception '„%“ ist noch % mal eingetragen – erst dort entfernen oder ausblenden', v_name, v_n; end if;
    delete from ausblendung a using merkmal_ziel z where a.art = 'merkmal_ziel' and a.objekt_id = z.id and z.merkmal_id = p_id;
    delete from ausblendung a using merkmal_wert w where a.art = 'merkmal_wert' and a.objekt_id = w.id and w.merkmal_id = p_id;
    delete from merkmal where id = p_id;
  else
    select (select count(*) from rad r, merkmal_wert w where w.id = p_id and r.merkmale -> w.merkmal_id::text = to_jsonb(p_id))
         + (select count(*) from artikel r, merkmal_wert w where w.id = p_id and r.merkmale -> w.merkmal_id::text = to_jsonb(p_id))
         + (select count(*) from stueck r, merkmal_wert w where w.id = p_id and r.merkmale -> w.merkmal_id::text = to_jsonb(p_id)) into v_n;
    if v_n > 0 then raise exception '„%“ ist noch % mal eingetragen – ausblenden statt löschen', v_name, v_n; end if;
    delete from ausblendung where art = 'merkmal_wert' and objekt_id = p_id;
    delete from merkmal_wert where id = p_id;
  end if;
end $$;

-- Artikel endgültig löschen (ab 21.7.0) — für Fehleingaben, nur Manager.
-- Geht nur, solange der Artikel nichts mit Sportlern, Tickets oder
-- Rechnungen zu tun hatte und keine Pauschale ihn verbraucht. Seine reinen
-- Lagerbuchungen (Zugang, Umbuchung, Inventur, Storno), Zählungen,
-- Bestellungen, Packlisten-Zeilen und Tags gehen mit.
create or replace function artikel_loeschen(p_code text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  a    artikel;
  v_n  integer;
  v_x  text;
begin
  select * into a from artikel where code = p_code and standort_id = v_st for update;
  if not found then raise exception 'Artikel nicht gefunden'; end if;
  select count(*) into v_n from ticket_position where code = a.code;
  if v_n > 0 then
    raise exception '% steht in % Ticket-Schritt(en) – bitte auf inaktiv setzen statt löschen', a.code, v_n;
  end if;
  select count(*) into v_n from buchung
   where code = a.code and (sportler_id is not null or ticket_id is not null or rechnung_id is not null or abrechnen);
  if v_n > 0 then
    raise exception '% wurde schon an Sportler ausgegeben, verliehen oder abgerechnet (% Buchungen) – bitte auf inaktiv setzen statt löschen', a.code, v_n;
  end if;
  select string_agg(code, ', ' order by code) into v_x from artikel where verbraucht_code = a.code and code <> a.code;
  if v_x is not null then
    raise exception '% wird von der Pauschale % verbraucht – dort erst „Verbraucht dabei“ leeren', a.code, v_x;
  end if;
  delete from koffer_soll where code = a.code;
  delete from zaehlung    where code = a.code;
  delete from bestellung  where code = a.code;
  delete from buchung     where code = a.code;   -- Storno-Paare in einem Schritt, damit storno_von nicht stört
  delete from artikel     where code = a.code;   -- artikel_tag geht per on delete cascade mit
end $$;

-- ---------------------------------------------------------------------
--  Gesamt-Admin: Vorgabe-Kategorien, Übersicht und Übernahme
-- ---------------------------------------------------------------------
-- Vorgabe-Kategorie anlegen oder umbenennen — gilt sofort an allen
-- Standorten. Ein Standort, an dem der Buchstabe schon eine andere eigene
-- Kategorie ist, muss erst klären (sonst stünden seine Codes plötzlich
-- unter einem anderen Namen).
create or replace function vorgabe_kategorie_speichern(p_buchstabe text, p_name text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_b    text := upper(btrim(coalesce(p_buchstabe, '')));
  v_name text := btrim(coalesce(p_name, ''));
  v_alt  text;
  s      record;
begin
  perform vorgabe_bereich(true);
  if v_b !~ '^[A-Z]{1,3}$' then raise exception 'Buchstabe: 1 bis 3 Buchstaben A–Z'; end if;
  if v_name = '' then raise exception 'Name fehlt'; end if;
  if exists (select 1 from vorgabe_kategorie where lower(name) = lower(v_name) and buchstabe <> v_b) then
    raise exception 'Die Kategorie % gibt es schon', v_name;
  end if;
  select name into v_alt from vorgabe_kategorie where buchstabe = v_b;
  for s in select st.name as standort, k.name as kat from kategorie k join standort st on st.id = k.standort_id
            where (k.buchstabe = v_b and not k.vorgabe and lower(k.name) <> lower(v_name))
               or (k.buchstabe <> v_b and lower(k.name) = lower(v_name)) loop
    raise exception 'In % gibt es schon die Kategorie „%“ – dort erst klären', s.standort, s.kat;
  end loop;
  insert into vorgabe_kategorie (buchstabe, name) values (v_b, v_name)
  on conflict (buchstabe) do update set name = excluded.name;
  perform set_config('werkstatt.vorgabe', 'ja', true);
  insert into kategorie (standort_id, buchstabe, name, vorgabe)
    select st.id, v_b, v_name, true from standort st
  on conflict (standort_id, buchstabe) do update set name = excluded.name, vorgabe = true;
  perform set_config('werkstatt.vorgabe', '', true);
end $$;

-- Vorgabe-Kategorie aufheben: an den Standorten bleibt sie als eigene stehen.
create or replace function vorgabe_kategorie_loeschen(p_buchstabe text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform vorgabe_bereich(true);
  if not exists (select 1 from vorgabe_kategorie where buchstabe = p_buchstabe) then raise exception 'Nicht gefunden'; end if;
  if exists (select 1 from merkmal_ziel where buchstabe = p_buchstabe and standort_id is null) then
    raise exception 'Erst die Vorgabe-Merkmale dieser Kategorie entfernen';
  end if;
  delete from vorgabe_kategorie where buchstabe = p_buchstabe;
  perform set_config('werkstatt.vorgabe', 'ja', true);
  update kategorie set vorgabe = false where buchstabe = p_buchstabe;
  perform set_config('werkstatt.vorgabe', '', true);
end $$;

-- Eigenen Eintrag eines Standorts zur Vorgabe machen; gleichnamige eigene
-- Einträge aller Standorte gehen darin auf. p_art: radtyp, tag_gruppe,
-- merkmal, merkmal_wert, kategorie (dann p_id leer und p_buchstabe gesetzt).
create or replace function als_vorgabe_uebernehmen(p_art text, p_id bigint, p_buchstabe text default null) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_id bigint;
  rt   radtyp;
  tg   tag_gruppe;
  m    merkmal;
  w    merkmal_wert;
  k    kategorie;
begin
  perform vorgabe_bereich(true);
  if p_art = 'kategorie' then
    select * into k from kategorie where buchstabe = upper(p_buchstabe) and not vorgabe order by standort_id limit 1;
    if not found then raise exception 'Nicht gefunden'; end if;
    perform vorgabe_kategorie_speichern(k.buchstabe, k.name);
    return null;
  elsif p_art = 'radtyp' then
    select * into rt from radtyp where id = p_id and standort_id is not null;
    if not found then raise exception 'Nicht gefunden'; end if;
    select id into v_id from radtyp where standort_id is null and lower(name) = lower(rt.name);
    if v_id is null then
      if exists (select 1 from radtyp where standort_id is null and kuerzel = rt.kuerzel) then
        raise exception 'Das Kürzel % hat schon ein anderer Vorgabe-Radtyp – erst am Standort ändern', rt.kuerzel;
      end if;
      insert into radtyp (name, kuerzel, reihenfolge)
      values (rt.name, rt.kuerzel, coalesce((select max(reihenfolge) from radtyp where standort_id is null), 0) + 1)
      returning id into v_id;
    end if;
  elsif p_art = 'tag_gruppe' then
    select * into tg from tag_gruppe where id = p_id and standort_id is not null;
    if not found then raise exception 'Nicht gefunden'; end if;
    select id into v_id from tag_gruppe where standort_id is null and lower(name) = lower(tg.name);
    if v_id is null then
      insert into tag_gruppe (name, reihenfolge)
      values (tg.name, coalesce((select max(reihenfolge) from tag_gruppe where standort_id is null), 0) + 1)
      returning id into v_id;
    end if;
  elsif p_art = 'merkmal' then
    select * into m from merkmal where id = p_id and standort_id is not null;
    if not found then raise exception 'Nicht gefunden'; end if;
    select id into v_id from merkmal where standort_id is null and lower(name) = lower(m.name);
    if v_id is null then
      insert into merkmal (name, typ, einheit, reihenfolge)
      values (m.name, m.typ, m.einheit, coalesce((select max(reihenfolge) from merkmal where standort_id is null), 0) + 1)
      returning id into v_id;
    end if;
  elsif p_art = 'merkmal_wert' then
    select * into w from merkmal_wert where id = p_id and standort_id is not null;
    if not found then raise exception 'Nicht gefunden'; end if;
    if exists (select 1 from merkmal where id = w.merkmal_id and standort_id is not null) then
      raise exception 'Erst das Merkmal als Vorgabe übernehmen';
    end if;
    if w.radtyp_id is not null and exists (select 1 from radtyp where id = w.radtyp_id and standort_id is not null) then
      raise exception 'Erst den Radtyp als Vorgabe übernehmen';
    end if;
    select id into v_id from merkmal_wert
     where standort_id is null and merkmal_id = w.merkmal_id and radtyp_id is not distinct from w.radtyp_id and lower(wert) = lower(w.wert);
    if v_id is null then
      insert into merkmal_wert (merkmal_id, radtyp_id, wert, reihenfolge)
      values (w.merkmal_id, w.radtyp_id, w.wert, coalesce((select max(reihenfolge) from merkmal_wert where merkmal_id = w.merkmal_id), 0) + 1)
      returning id into v_id;
    end if;
  else
    raise exception 'Unbekannte Art: %', p_art;
  end if;
  perform vorgabe_zusammenfuehren(p_art, v_id);
  if p_art = 'radtyp' then perform disziplin_abgleich(null); end if;
  return v_id;
end $$;

-- Übersicht für den Gesamt-Admin: alle Vorgaben, wie viele Standorte sie
-- nutzen bzw. ausgeblendet haben, und Vorschläge (eigene Einträge der
-- Standorte). Keine Daten der Standorte außer Namen und Anzahlen.
create or replace function vorgaben() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v jsonb;
begin
  perform vorgabe_bereich(true);
  with nutzung as (
    select standort_id, key::bigint as merkmal_id, value from rad, jsonb_each(merkmale)
    union all select standort_id, key::bigint, value from artikel, jsonb_each(merkmale)
    union all select standort_id, key::bigint, value from stueck, jsonb_each(merkmale)
  )
  select jsonb_build_object(
    'standorte', (select count(*) from standort where aktiv),
    'radtypen', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kuerzel', t.kuerzel,
                   'genutzt', (select count(distinct r.standort_id) from rad r where r.typ = t.name),
                   'aus', (select count(*) from ausblendung a where a.art = 'radtyp' and a.objekt_id = t.id))
                 order by t.reihenfolge, t.name) from radtyp t where t.standort_id is null), '[]'),
    'kategorien', coalesce((select jsonb_agg(jsonb_build_object('buchstabe', k.buchstabe, 'name', k.name,
                   'aus', (select count(*) from kategorie x where x.buchstabe = k.buchstabe and x.vorgabe and not x.aktiv))
                 order by k.buchstabe) from vorgabe_kategorie k), '[]'),
    'gruppen', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name,
                   'genutzt', (select count(distinct x.standort_id) from tag x where x.gruppe = g.name),
                   'aus', (select count(*) from ausblendung a where a.art = 'tag_gruppe' and a.objekt_id = g.id))
                 order by g.reihenfolge, g.name) from tag_gruppe g where g.standort_id is null), '[]'),
    'merkmale', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'typ', m.typ, 'einheit', m.einheit,
                   'genutzt', (select count(distinct n.standort_id) from nutzung n where n.merkmal_id = m.id))
                 order by m.reihenfolge, m.name) from merkmal m where m.standort_id is null), '[]'),
    'werte', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'merkmal_id', w.merkmal_id, 'radtyp_id', w.radtyp_id, 'wert', w.wert,
                   'genutzt', (select count(distinct n.standort_id) from nutzung n where n.merkmal_id = w.merkmal_id and n.value = to_jsonb(w.id)),
                   'aus', (select count(*) from ausblendung a where a.art = 'merkmal_wert' and a.objekt_id = w.id))
                 order by w.reihenfolge, w.id) from merkmal_wert w where w.standort_id is null), '[]'),
    'ziele', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'merkmal_id', z.merkmal_id, 'radtyp_id', z.radtyp_id, 'buchstabe', z.buchstabe,
                   'pflicht', (select count(*) from merkmal_pflicht p where p.ziel_id = z.id),
                   'aus', (select count(*) from ausblendung a where a.art = 'merkmal_ziel' and a.objekt_id = z.id))
                 order by z.reihenfolge, z.id) from merkmal_ziel z where z.standort_id is null), '[]'),
    'vorschlaege', coalesce((select jsonb_agg(x order by x ->> 'art', x ->> 'name') from (
        select jsonb_build_object('art', 'radtyp', 'id', min(t.id), 'name', min(t.name), 'zusatz', min(t.kuerzel),
                                  'standorte', jsonb_agg(distinct s.name)) as x
          from radtyp t join standort s on s.id = t.standort_id group by lower(t.name)
        union all
        select jsonb_build_object('art', 'kategorie', 'buchstabe', k.buchstabe, 'name', min(k.name), 'zusatz', k.buchstabe,
                                  'standorte', jsonb_agg(distinct s.name))
          from kategorie k join standort s on s.id = k.standort_id where not k.vorgabe group by k.buchstabe, lower(k.name)
        union all
        select jsonb_build_object('art', 'tag_gruppe', 'id', min(g.id), 'name', min(g.name), 'standorte', jsonb_agg(distinct s.name))
          from tag_gruppe g join standort s on s.id = g.standort_id group by lower(g.name)
        union all
        select jsonb_build_object('art', 'merkmal', 'id', min(m.id), 'name', min(m.name), 'zusatz', min(m.typ), 'standorte', jsonb_agg(distinct s.name))
          from merkmal m join standort s on s.id = m.standort_id group by lower(m.name)
        union all
        select jsonb_build_object('art', 'merkmal_wert', 'id', min(w.id), 'name', min(w.wert),
                                  'zusatz', min(m.name) || coalesce(' · ' || min(t.name), ''), 'standorte', jsonb_agg(distinct s.name))
          from merkmal_wert w join merkmal m on m.id = w.merkmal_id and m.standort_id is null
          join standort s on s.id = w.standort_id left join radtyp t on t.id = w.radtyp_id
         group by w.merkmal_id, w.radtyp_id, lower(w.wert)
      ) q), '[]')
  ) into v;
  return v;
end $$;

-- Neue Zeilen gehören zum gewählten Standort (Kopfzeile X-Standort).
alter table sportler alter column standort_id set default akt_standort();
alter table kategorie alter column standort_id set default akt_standort();
alter table tag alter column standort_id set default akt_standort();
alter table artikel alter column standort_id set default akt_standort();
alter table rad alter column standort_id set default akt_standort();
alter table stueck alter column standort_id set default akt_standort();
alter table ticket alter column standort_id set default akt_standort();
alter table rechnung alter column standort_id set default akt_standort();
alter table buchung alter column standort_id set default akt_standort();
alter table koffer_soll alter column standort_id set default akt_standort();
alter table termin alter column standort_id set default akt_standort();
alter table zaehlung alter column standort_id set default akt_standort();
alter table inventur_lauf alter column standort_id set default akt_standort();
alter table bestellung alter column standort_id set default akt_standort();

-- Trigger
create trigger zugang_schliesst_bestellung
  after insert on buchung
  for each row when (new.art = 'zugang')
  execute function bestellung_erhalten();

create trigger buchung_bearbeiter    before insert on buchung    for each row execute function bearbeiter_setzen();
create trigger bestellung_bearbeiter before insert on bestellung for each row execute function bearbeiter_setzen();
create trigger ticket_uebernahme     before update on ticket     for each row execute function ticket_uebernahme();
create trigger artikel_preis         before update on artikel    for each row execute function preis_schutz();
create trigger artikel_verbrauch     before insert or update on artikel for each row execute function verbrauch_pruefen();
create trigger sportler_konto        after update on sportler    for each row execute function sportler_konto_abgleich();
create trigger sportler_pruefen      before insert or update on sportler for each row execute function sportler_pruefen();   -- ab 21.3.0
create trigger konto_sportler        before insert or update of sportler_id on konto for each row execute function konto_sportler_pruefen();
create trigger koffer_soll_ort       before insert or update on koffer_soll for each row execute function koffer_pruefen();
create trigger termin_koffer         before insert or update on termin      for each row execute function koffer_pruefen();
create trigger buchung_groesse       before insert on buchung    for each row execute function groesse_pruefen();
create trigger stueck_ort            before insert or update of ort, standort_id on stueck for each row execute function stueck_ort_pruefen();
create trigger stueck_sportler before insert or update of sportler_id, standort_id on stueck
  for each row execute function stueck_sportler_pruefen();
create trigger stueck_zuordnung before insert or update of rad_id on stueck
  for each row execute function stueck_zuordnung_eins();   -- ab 21.11.0
create trigger artikel_nummer before update of code on artikel
  for each row when (new.code is distinct from old.code) execute function nummer_schutz();
create trigger stueck_nummer before update of nummer on stueck
  for each row when (new.nummer is distinct from old.nummer) execute function nummer_schutz();
create trigger rad_nummer before update of id on rad
  for each row when (new.id is distinct from old.id) execute function nummer_schutz();
create trigger zz_artikel_geaendert before insert or update on artikel for each row execute function geaendert_setzen();
-- Marke ↔ Tag (ab 20.8.0)
create trigger artikel_marke after insert or update of marke on artikel
  for each row execute function marke_tag_abgleich();
create trigger stueck_marke after insert or update of marke, standort_id on stueck
  for each row execute function marke_tag_abgleich();
create trigger tag_marke_umbenannt after update of name on tag
  for each row when (old.gruppe = 'Marke' and new.name is distinct from old.name)
  execute function marke_tag_umbenannt();
create trigger tag_marke_loeschen before delete on tag
  for each row when (old.gruppe = 'Marke') execute function marke_tag_loeschen_pruefen();
create trigger zz_rad_geaendert     before insert or update on rad     for each row execute function geaendert_setzen();
create trigger zz_stueck_geaendert  before insert or update on stueck  for each row execute function geaendert_setzen();
-- Vorgaben, Merkmale, Lagerort am Rad (ab 21.0.0)
create trigger rad_ort before insert or update of ort, standort_id on rad
  for each row execute function rad_ort_pruefen();
create trigger rad_typ before insert or update of typ, standort_id on rad
  for each row execute function rad_typ_pruefen();
create trigger rad_merkmale before insert or update of merkmale, typ on rad
  for each row execute function merkmale_pruefen();
create trigger artikel_merkmale before insert or update of merkmale on artikel
  for each row execute function merkmale_pruefen();
create trigger stueck_merkmale before insert or update of merkmale on stueck
  for each row execute function merkmale_pruefen();
create trigger tag_gruppe before insert or update of gruppe, standort_id, name on tag
  for each row execute function tag_gruppe_pruefen();
create trigger tag_disziplin_loeschen before delete on tag
  for each row when (old.gruppe = 'Disziplin') execute function disziplin_loeschen_pruefen();
create trigger kategorie_vorgabe before insert or update on kategorie
  for each row execute function kategorie_vorgabe_schutz();

-- ---------------------------------------------------------------------
--  Morgen-Benachrichtigungen (ab 20.2.0): Funktionen für die App
-- ---------------------------------------------------------------------
-- Darf das Konto an diesem Standort Ticket- bzw. Bestell-Nachrichten bekommen?
create or replace function push_darf(p_konto bigint, p_standort bigint, p_was text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select case p_was
           when 'tickets'   then rollen_von(p_konto, p_standort) && array['manager', 'trainer']
           when 'bestellen' then rollen_von(p_konto, p_standort) && array['manager']
           when 'fertig'    then rollen_von(p_konto, p_standort) && array['sportler']   -- ab 21.13.0: eigenes Ticket erledigt/verfallen
           else false end;
$$;

-- Meine Einstellung am gewählten Standort und meine Geräte
create or replace function push_meine() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint := ich_id();
  v_st bigint := akt_standort();
begin
  if v_k is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  return jsonb_build_object(
    'darf_tickets',   coalesce(push_darf(v_k, v_st, 'tickets'), false),
    'darf_bestellen', coalesce(push_darf(v_k, v_st, 'bestellen'), false),
    'darf_fertig',    coalesce(push_darf(v_k, v_st, 'fertig'), false),
    'einstellung', (select jsonb_build_object('uhrzeit', to_char(e.uhrzeit, 'HH24:MI'), 'tage', to_jsonb(e.tage),
                                              'dringend', e.dringend, 'bald', e.bald, 'bestellen', e.bestellen,
                                              'alle_tickets', e.alle_tickets, 'gesendet_am', e.gesendet_am)
                      from push_einstellung e where e.konto_id = v_k and e.standort_id = v_st),
    'geraete', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'endpoint', g.endpoint,
                                                             'angelegt', g.angelegt, 'zugestellt', g.zugestellt, 'fehler', g.fehler)
                                          order by g.angelegt)
                           from push_geraet g where g.konto_id = v_k), '[]'::jsonb));
end $$;

-- Dieses Gerät für Push anmelden (oder Schlüssel erneuern). Gehörte die
-- Adresse vorher einem anderen Konto (gemeinsames Gerät), wechselt sie.
-- Gibt es am Standort noch keine Einstellung, wird die Vorgabe angelegt
-- (nur Werkstatt; Sportler bekommen ab 21.13.0 nur „Ticket fertig“).
create or replace function push_geraet_anmelden(p_endpoint text, p_p256dh text, p_auth text, p_name text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint := ich_id();
  v_st bigint := akt_standort();
  v_id bigint;
begin
  if v_k is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if not (push_darf(v_k, v_st, 'tickets') or push_darf(v_k, v_st, 'fertig')) then
    raise exception 'Benachrichtigungen gibt es für Werkstatt-Manager, Trainer/Mechaniker und Sportler.';
  end if;
  if coalesce(p_endpoint, '') !~ '^https://' then raise exception 'Ungültige Push-Adresse vom Browser'; end if;
  insert into push_geraet (konto_id, endpoint, p256dh, auth, name)
  values (v_k, p_endpoint, p_p256dh, p_auth, coalesce(nullif(left(trim(p_name), 60), ''), 'Gerät'))
  on conflict (endpoint) do update
    set konto_id = excluded.konto_id, p256dh = excluded.p256dh, auth = excluded.auth,
        name = excluded.name, fehler = 0
  returning id into v_id;
  -- höchstens 10 Geräte je Konto: die ältesten fallen heraus
  delete from push_geraet where konto_id = v_k and id in (
    select id from push_geraet where konto_id = v_k order by angelegt desc offset 10);
  if push_darf(v_k, v_st, 'tickets') then
    insert into push_einstellung (konto_id, standort_id, bestellen)
    values (v_k, v_st, push_darf(v_k, v_st, 'bestellen'))
    on conflict do nothing;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- Ein eigenes Gerät abmelden: über die ID (Liste) oder die Adresse (dieses Gerät)
create or replace function push_geraet_entfernen(p_id bigint default null, p_endpoint text default null) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k bigint := ich_id();
begin
  if v_k is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  delete from push_geraet
   where konto_id = v_k and (id = p_id or endpoint = p_endpoint);
end $$;

-- Einstellung am gewählten Standort speichern
create or replace function push_einstellung_setzen(p_uhrzeit text, p_tage integer[], p_dringend boolean, p_bald boolean,
                                                   p_bestellen boolean, p_alle_tickets boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint := ich_id();
  v_st bigint := akt_standort();
  v_t  time;
  v_tage integer[];
begin
  if v_k is null then
    raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000';
  end if;
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if not push_darf(v_k, v_st, 'tickets') then
    raise exception 'Benachrichtigungen gibt es für Werkstatt-Manager und Trainer/Mechaniker.';
  end if;
  if coalesce(p_bestellen, false) and not push_darf(v_k, v_st, 'bestellen') then
    raise exception '„Bestellen“ können nur Werkstatt-Manager abonnieren.';
  end if;
  if coalesce(p_uhrzeit, '') !~ '^([01][0-9]|2[0-3]):(00|30)$' then
    raise exception 'Uhrzeit bitte zur vollen oder halben Stunde (z. B. 07:30). Bitte die App neu laden.';
  end if;
  v_t := p_uhrzeit::time;
  if v_t < time '07:00' or v_t > time '18:00' then
    raise exception 'Uhrzeit bitte zwischen 07:00 und 18:00.';
  end if;
  if exists (select 1 from unnest(coalesce(p_tage, '{}')) d where d is null or d not between 1 and 7) then
    raise exception 'Ungültiger Wochentag';
  end if;
  select coalesce(array_agg(distinct d order by d), '{}') into v_tage from unnest(coalesce(p_tage, '{}')) d;
  insert into push_einstellung (konto_id, standort_id, uhrzeit, tage, dringend, bald, bestellen, alle_tickets)
  values (v_k, v_st, v_t, v_tage, coalesce(p_dringend, false), coalesce(p_bald, false),
          coalesce(p_bestellen, false), coalesce(p_alle_tickets, false))
  on conflict (konto_id, standort_id) do update
    set uhrzeit = excluded.uhrzeit, tage = excluded.tage, dringend = excluded.dringend, bald = excluded.bald,
        bestellen = excluded.bestellen, alle_tickets = excluded.alle_tickets, geaendert = now();
end $$;

-- ---------------------------------------------------------------------
--  Funktionen für den Morgenlauf (.github/workflows/push-morgen.yml)
--  Nur für den Besitzer der Datenbank (Neon-Verbindung), nicht für die App.
-- ---------------------------------------------------------------------
-- Wer ist jetzt dran? Uhrzeit erreicht, heute ein gewählter Tag, heute
-- noch nicht gelaufen, mindestens ein Gerät und eine erlaubte Kategorie.
-- p_jetzt nur zum Testen; sonst gilt die aktuelle Zeit in Berlin.
create or replace function push_faellig(p_jetzt timestamp default null)
returns table (konto_id bigint, konto_name text, standort_id bigint, standort_name text, mehrere boolean,
               dringend boolean, bald boolean, bestellen boolean, alle_tickets boolean, tag date, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  with jetzt as (select coalesce(p_jetzt, (now() at time zone 'Europe/Berlin')::timestamp(0)) as t),
  e as (
    select e.*, k.name as k_name, st.name as st_name,
           e.dringend and push_darf(e.konto_id, e.standort_id, 'tickets')   as d_ok,
           e.bald and push_darf(e.konto_id, e.standort_id, 'tickets')       as b_ok,
           e.bestellen and push_darf(e.konto_id, e.standort_id, 'bestellen') as be_ok
      from push_einstellung e
      join konto k on k.id = e.konto_id and k.aktiv
      join standort st on st.id = e.standort_id and st.aktiv
  ),
  aktiv as (select * from e where (d_ok or b_ok or be_ok)
                              and exists (select 1 from push_geraet g where g.konto_id = e.konto_id))
  select a.konto_id, a.k_name, a.standort_id, a.st_name,
         (select count(*) from aktiv x where x.konto_id = a.konto_id) > 1,
         a.d_ok, a.b_ok, a.be_ok, a.alle_tickets, j.t::date,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = a.konto_id)
    from aktiv a, jetzt j
   where extract(isodow from j.t)::int = any (a.tage)
     and a.uhrzeit <= j.t::time
     and (a.gesendet_am is null or a.gesendet_am < j.t::date)
   order by a.konto_id, a.standort_id;
$$;

-- Kurze Sitzung (15 Minuten) für den Morgenlauf; gibt den Schlüssel zurück.
create or replace function push_sitzung(p_konto bigint) returns text
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  t text := encode(gen_random_bytes(32), 'hex');
begin
  insert into sitzung (token_hash, konto_id, gueltig_bis, geraet)
  values (token_hash(t), p_konto, now() + interval '15 minutes', 'push');
  return t;
end $$;

-- Für diesen Tag erledigt (auch wenn nichts anstand: dann kommt heute nichts mehr)
create or replace function push_erledigt(p_konto bigint, p_standort bigint, p_tag date) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update push_einstellung set gesendet_am = p_tag where konto_id = p_konto and standort_id = p_standort;
$$;

-- Ergebnis einer Zustellung: ok, oder Gerät abgemeldet (weg) → löschen,
-- sonst Fehler zählen (nach 10 Fehlschlägen in Folge wird das Gerät gelöscht).
create or replace function push_zugestellt(p_geraet bigint, p_ok boolean, p_weg boolean default false) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  if p_ok then
    update push_geraet set zugestellt = now(), fehler = 0 where id = p_geraet;
  elsif p_weg then
    delete from push_geraet where id = p_geraet;
  else
    update push_geraet set fehler = fehler + 1 where id = p_geraet;
    delete from push_geraet where id = p_geraet and fehler >= 10;
  end if;
end $$;

-- Nachrichten an Sportler (ab 21.13.0): ihr Ticket ist erledigt oder
-- verfallen. Nur Tickets der letzten 3 Tage, deren Fahrer ein aktives Konto
-- mit Sportler-Rolle am Standort und mindestens ein Gerät hat.
create or replace function push_fahrer_faellig()
returns table (ticket_id bigint, art text, problem text, objekt text, konto_id bigint,
               standort_id bigint, standort_name text, mehrere boolean, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select t.id,
         case when t.status = 'erledigt' then 'erledigt' else 'verfallen' end,
         t.problem,
         coalesce(nullif(trim(r.bezeichnung), ''), t.rad_id,
                  (select min(s.typ || coalesce(' · ' || s.marke, '')) from ticket_stueck ts join stueck s on s.nummer = ts.nummer
                    where ts.ticket_id = t.id)),
         k.id, t.standort_id, st.name,
         (select count(distinct kr.standort_id) from konto_rolle kr where kr.konto_id = k.id and kr.rolle = 'sportler') > 1,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = k.id)
    from ticket t
    join konto k on k.sportler_id = t.fahrer_id and k.aktiv
    join standort st on st.id = t.standort_id and st.aktiv
    left join rad r on r.id = t.rad_id
   where t.fahrer_info_am is null
     and ((t.status = 'erledigt' and t.erledigt_am > now() - interval '3 days')
       or (t.verfallen and t.storniert_am > now() - interval '3 days'))
     and push_darf(k.id, t.standort_id, 'fertig')
     and exists (select 1 from push_geraet g where g.konto_id = k.id)
   order by t.id;
$$;

-- Nachricht zu diesem Ticket ist raus (oder soll nicht mehr kommen)
create or replace function push_fahrer_erledigt(p_ticket bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update ticket set fahrer_info_am = now() where id = p_ticket and fahrer_info_am is null;
$$;

-- Sitzungen des Morgenlaufs wieder entfernen
create or replace function push_aufraeumen() returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  n integer;
begin
  delete from sitzung where geraet = 'push';
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------
--  Zugriffsregeln
--  Die App holt sich bei Neon Auth einen anonymen Schlüssel (Rolle
--  anonymous). Was damit erlaubt ist, hängt an der Sitzung (X-Sitzung)
--  und am Standort (X-Standort):
--    S  = Zeile gehört zum gewählten Standort
--    P  = Personal: admin, manager, trainer, geschaeftsstelle (alles lesen)
--    W  = Werkstatt: admin, manager, trainer (buchen, Tickets, Stammdaten,
--         ab 18.0.0 auch neue Kategorien und Tags anlegen)
--    M  = Manager: admin, manager (löschen, Kategorien/Tags umbenennen, Preise)
--    R  = Rechnungen: admin, manager, geschaeftsstelle
--  Ein Konto kann mehrere Rollen haben (ab 18.0.0); es darf, was
--  eine seiner Rollen darf.
--  Sportler sehen nur, was ihnen zugeordnet ist (ihre Räder, fest
--  zugeordnete Einzelstücke, Tickets,
--  Rechnungen, Buchungen) und die Artikel- und Kategorienamen.
--  Buchungen außer Zugängen, Abschließen, Stornieren, Rechnungen und
--  Konten laufen ausschließlich über die Datenbankfunktionen.
-- ---------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['standort', 'konto', 'konto_rolle', 'einladung', 'sitzung', 'fehlversuch', 'person', 'trainer',
                           'sportler', 'kategorie', 'tag', 'artikel', 'artikel_tag', 'rad', 'zuordnung', 'stueck', 'stueck_tag',
                           'ticket', 'ticket_stueck', 'ticket_position', 'buchung', 'rechnung', 'koffer_soll', 'termin',
                           'zaehlung', 'inventur_lauf', 'foto', 'bestellung', 'lagerort', 'push_geraet', 'push_einstellung',
                           'vorgabe_kategorie', 'radtyp', 'tag_gruppe', 'merkmal', 'merkmal_wert', 'merkmal_ziel',
                           'merkmal_pflicht', 'ausblendung', 'sitzposition'] loop
    execute format('alter table %I enable row level security', t);
  end loop;
end $$;

create policy lesen on standort for select to anonymous
  using (id = (select akt_standort()));
create policy briefkopf on standort for update to anonymous
  using (id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'geschaeftsstelle')))
  with check (id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'geschaeftsstelle')));

create policy lesen on sportler for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or id = (select mein_sportler())));
create policy anlegen on sportler for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));
create policy aendern on sportler for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));

create policy lesen on kategorie for select to anonymous
  using (standort_id = (select akt_standort()));
create policy anlegen on kategorie for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));
create policy aendern on kategorie for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')));

create policy lesen on tag for select to anonymous
  using (standort_id = (select akt_standort()));
create policy anlegen on tag for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));
create policy aendern on tag for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')));
create policy loeschen on tag for delete to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')));

-- Vorgaben (standort_id leer) und eigene Einträge des gewählten Standorts.
-- Geändert wird nur über die Datenbankfunktionen.
create policy lesen on radtyp for select to anonymous
  using (standort_id = (select akt_standort()) or (standort_id is null and (select akt_standort()) is not null));
create policy lesen on tag_gruppe for select to anonymous
  using (standort_id = (select akt_standort()) or (standort_id is null and (select akt_standort()) is not null));
create policy lesen on merkmal for select to anonymous
  using (standort_id = (select akt_standort()) or (standort_id is null and (select akt_standort()) is not null));
create policy lesen on merkmal_wert for select to anonymous
  using (standort_id = (select akt_standort()) or (standort_id is null and (select akt_standort()) is not null));
create policy lesen on merkmal_ziel for select to anonymous
  using (standort_id = (select akt_standort()) or (standort_id is null and (select akt_standort()) is not null));
create policy lesen on merkmal_pflicht for select to anonymous
  using (standort_id = (select akt_standort()));
create policy lesen on ausblendung for select to anonymous
  using (standort_id = (select akt_standort()));

create policy lesen on artikel for select to anonymous
  using (standort_id = (select akt_standort()));
create policy anlegen on artikel for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and eigener_code(code));
create policy aendern on artikel for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and eigener_code(code));

create policy lesen on artikel_tag for select to anonymous
  using (exists (select 1 from artikel a where a.code = artikel_tag.code));
create policy lesen on stueck_tag for select to anonymous
  using (exists (select 1 from stueck s where s.nummer = stueck_tag.nummer));

create policy lesen on rad for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or mein_rad(id)));
create policy anlegen on rad for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and eigener_code(id)
              and (eigentuemer_id is null or exists (select 1 from sportler s where s.id = rad.eigentuemer_id)));
create policy aendern on rad for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and eigener_code(id)
              and (eigentuemer_id is null or exists (select 1 from sportler s where s.id = rad.eigentuemer_id)));

create policy lesen on zuordnung for select to anonymous
  using (exists (select 1 from rad r where r.id = zuordnung.rad_id));

create policy lesen on stueck for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle'))
              or (rad_id is not null and mein_rad(rad_id))
              or (sportler_id is not null and sportler_id = (select mein_sportler()))));
create policy anlegen on stueck for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and eigener_code(nummer)
              and (rad_id is null or exists (select 1 from rad r where r.id = stueck.rad_id)));
create policy aendern on stueck for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and eigener_code(nummer)
              and (rad_id is null or exists (select 1 from rad r where r.id = stueck.rad_id)));
create policy loeschen on stueck for delete to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')));

-- Tickets: nur offene/angenommene ändern; abschließen und stornieren gehen
-- ausschließlich über die Funktionen.
-- Sitzpositionen (ab 21.8.0): lesen wie das Rad (Sportler nur ihr eigenes),
-- schreiben nur über sitzposition_speichern.
create policy lesen on sitzposition for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or mein_rad(rad_id)));

create policy lesen on ticket for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle'))
              or fahrer_id = (select mein_sportler()) or kostentraeger_id = (select mein_sportler())
              or (rad_id is not null and mein_rad(rad_id))));
create policy aendern on ticket for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer'))
         and status in ('offen', 'angenommen'))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer'))
              and status in ('offen', 'angenommen')
              and (kostentraeger_id is null or exists (select 1 from sportler s where s.id = ticket.kostentraeger_id))
              and exists (select 1 from lagerort l where l.standort_id = ticket.standort_id and l.name = ticket.arbeitsort and l.aktiv));

create policy lesen on ticket_stueck for select to anonymous
  using (exists (select 1 from ticket t where t.id = ticket_stueck.ticket_id));

-- Reservierungen: nur an offenen Tickets, nur Menge ändern und freigeben.
create policy lesen on ticket_position for select to anonymous
  using (exists (select 1 from ticket t where t.id = ticket_position.ticket_id));
create policy vormerken on ticket_position for insert to anonymous
  with check ((select rolle_in('admin', 'manager', 'trainer')) and status = 'reserviert'
              and exists (select 1 from ticket t where t.id = ticket_position.ticket_id and t.status in ('offen', 'angenommen'))
              and (code is null or exists (select 1 from artikel a where a.code = ticket_position.code)));
create policy aendern on ticket_position for update to anonymous
  using ((select rolle_in('admin', 'manager', 'trainer')) and status = 'reserviert'
         and exists (select 1 from ticket t where t.id = ticket_position.ticket_id and t.status in ('offen', 'angenommen')))
  with check ((select rolle_in('admin', 'manager', 'trainer')) and status in ('reserviert', 'storniert')
              and exists (select 1 from ticket t where t.id = ticket_position.ticket_id and t.status in ('offen', 'angenommen')));

-- Rechnungen: nur zwischen offen und bezahlt wechseln; stornieren nur über die Funktion.
create policy lesen on rechnung for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or sportler_id = (select mein_sportler())));
create policy aendern on rechnung for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'geschaeftsstelle'))
         and status in ('offen', 'bezahlt'))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'geschaeftsstelle'))
              and status in ('offen', 'bezahlt'));

-- Journal: lesen; von außen nur Zugänge mit positiver Menge.
create policy lesen on buchung for select to anonymous
  using (standort_id = (select akt_standort())
         and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or sportler_id = (select mein_sportler())));
create policy zugang on buchung for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer'))
              and art = 'zugang' and menge > 0
              and exists (select 1 from artikel a where a.code = buchung.code)
              and exists (select 1 from lagerort l where l.standort_id = buchung.standort_id and l.name = buchung.ort and l.aktiv));

-- Lagerorte lesen alle am Standort; geändert wird nur über die Funktionen.
create policy lesen on lagerort for select to anonymous
  using (standort_id = (select akt_standort()));

create policy lesen on koffer_soll for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy anlegen on koffer_soll for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer'))
              and exists (select 1 from artikel a where a.code = koffer_soll.code));
create policy aendern on koffer_soll for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));
create policy loeschen on koffer_soll for delete to anonymous   -- ab 21.6.0 auch Trainer/Mechaniker
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));

create policy lesen on termin for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy anlegen on termin for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));
create policy aendern on termin for update to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')))
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')));
create policy loeschen on termin for delete to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager')));

-- Zählstand lesen; geschrieben wird er nur von den Inventur-Funktionen.
create policy lesen on zaehlung for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on inventur_lauf for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));

-- Bestellungen: lesen, als bestellt markieren, offene zurücknehmen.
create policy lesen on bestellung for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy bestellen on bestellung for insert to anonymous
  with check (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer'))
              and erhalten_am is null and exists (select 1 from artikel a where a.code = bestellung.code));
create policy zuruecknehmen on bestellung for delete to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer')) and erhalten_am is null);

-- Fotos: lesen wie das Ticket; hochladen über foto_hochladen; löschen
-- (nur Manager) an offenen Tickets.
create policy lesen on foto for select to anonymous
  using (exists (select 1 from ticket t where t.id = foto.ticket_id));
create policy loeschen on foto for delete to anonymous
  using ((select rolle_in('admin', 'manager'))
         and exists (select 1 from ticket t where t.id = foto.ticket_id and t.status in ('offen', 'angenommen')));

-- ---------------------------------------------------------------------
--  Rechte der Rolle anonymous
--  Konten, Sitzungen, Einladungen, Namensliste (person), Push-Geräte und
--  -Einstellungen und die alte Tabelle trainer sind von außen nicht lesbar.
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anonymous;
grant usage on schema public to anonymous;
grant select on standort, sportler, kategorie, tag, artikel, artikel_tag, rad, zuordnung, stueck, stueck_tag,
                ticket, ticket_stueck, ticket_position, rechnung, buchung, koffer_soll, termin, zaehlung,
                inventur_lauf, bestellung, foto, lagerort, v_bestand, v_bestand_ort, v_bestand_groesse, v_ausgeliehen, v_rad, v_koffer, v_offene_posten,
                radtyp, tag_gruppe, merkmal, merkmal_wert, merkmal_ziel, merkmal_pflicht, ausblendung,
                sitzposition, v_sitzposition to anonymous;
grant update (name, rg_empfaenger, rg_absender, rg_kopf, rg_fuss, rg_text, iban, bic, bank,
              zahlungsziel_tage, logo, fuss_logo) on standort to anonymous;
grant insert on stueck, termin, koffer_soll, sportler, rad, artikel, tag, kategorie to anonymous;
grant insert (art, code, menge, ort, notiz, bearbeiter, groesse) on buchung to anonymous;
grant insert (ticket_id, code, menge, titel, dauer_min) on ticket_position to anonymous;
grant insert (code, menge, bearbeiter) on bestellung to anonymous;
grant update on stueck, koffer_soll, sportler, rad, artikel, tag, kategorie to anonymous;
grant update (problem, soll_fertig, naechstmoeglich, anlass, aufwand, fahrbereit, arbeitsort,
              kostentraeger_id, status, uebernommen_von) on ticket to anonymous;
grant update (menge, status, titel, dauer_min) on ticket_position to anonymous;
grant update (status) on rechnung to anonymous;
grant delete on termin, koffer_soll, foto, stueck, bestellung, tag to anonymous;
revoke all on all sequences in schema public from anonymous;
grant usage, select on all sequences in schema public to anonymous;
revoke all on sequence push_geraet_id_seq from anonymous;   -- nur über push_geraet_anmelden

revoke execute on all functions in schema public from public, anonymous;
grant execute on function
  -- Hilfen, die die Zugriffsregeln und Spaltenvorgaben aufrufen
  kopfzeile(text), token_hash(text), ich_id(), ich_name(), ist_admin(), akt_standort(), meine_rolle(), meine_rollen(),
  rolle_in(text[]), mein_sportler(), mein_rad(text), standort_kuerzel(), eigener_code(text), code_buchstabe(text),
  -- Anmelden und Konto
  standorte_liste(), anmelde_liste(bigint),
  anmelden(bigint, text, bigint, text, text, boolean),
  anmelden_umstieg(bigint, text, text, bigint, text, text, boolean),   -- ab 22.12.0
  einladung_pruefen(text), einladung_einloesen(text, text, text, boolean),
  ich(), abmelden(), pin_aendern(text, text), neu_gesehen_setzen(text),
  konten_liste(), konto_anlegen(text, text, bigint, text[]), konto_neuer_code(bigint),
  konto_aendern(bigint, text, text, boolean), konto_rollen(bigint, text[], bigint), sportler_zugang(bigint), standort_anlegen(text, text),
  standorte_verwaltung(), standort_manager_einladen(bigint, text), manager_neuer_code(bigint), manager_aktiv(bigint, boolean),
  -- Werkstatt
  rad_zuordnen(text, bigint), sitzposition_speichern(text, text, text, jsonb, boolean, text),
  material_ausgeben(text, numeric, text, bigint, bigint, text, text, text),
  umbuchen(text, numeric, text, text, text, text, text),
  inventur(text, text, numeric, text),
  inventur_buchen(text, jsonb, text, uuid),
  ticket_anlegen(text, text, boolean, date, boolean, text, text, jsonb, text, uuid, text, text[], text, text),
  werkstatt_personen(),
  app_daten(),
  ticket_abschliessen(bigint, text),
  ticket_stuecke_aendern(bigint, text[], text[]),
  ticket_stornieren(bigint, text),
  ticket_bestaetigen(bigint), ticket_zurueckziehen(bigint),   -- ab 21.13.0
  position_erledigen(bigint, text),
  position_zuruecknehmen(bigint, text),
  rechnung_erstellen(bigint, date, date),
  rechnung_stornieren(bigint, text, text),
  buchung_stornieren(bigint, text, text),
  naechster_code(text, integer),
  rad_kuerzel(text),
  naechste_rad_id(text, bigint),
  artikel_anlegen(text, integer, jsonb),
  stueck_anlegen(text, integer, jsonb),
  stueck_serie_anlegen(text, integer, jsonb, integer),
  tags_setzen(text, text[], bigint[]),
  tag_zuordnen(bigint, text, text[], text[]),
  marke_umbenennen(bigint, text),
  rad_anlegen(jsonb),
  rad_nummern_setzen(text, integer),
  nummer_aendern(text, text, text),
  foto_hochladen(bigint, text, text, text, text, uuid),
  lagerort_anlegen(text, text),
  lagerort_aendern(bigint, text, text, boolean),
  lagerort_loeschen(bigint),
  artikel_loeschen(text),   -- ab 21.7.0
  lagerorte_sortieren(bigint[]),
  kleidung_ausleihen(bigint, text, jsonb, text),
  kleidung_rueckgabe(bigint, text, jsonb, text),
  kleidung_zaehlen(text, text, jsonb),
  -- Morgen-Benachrichtigungen (ab 20.2.0); push_faellig, push_sitzung,
  -- push_erledigt, push_zugestellt, push_aufraeumen, push_fahrer_faellig,
  -- push_fahrer_erledigt und tickets_verfallen nur für den Morgenlauf
  push_meine(), push_geraet_anmelden(text, text, text, text), push_geraet_entfernen(bigint, text),
  push_einstellung_setzen(text, integer[], boolean, boolean, boolean, boolean),
  -- Vorgaben und eigene Einträge (ab 21.0.0)
  radtyp_speichern(bigint, text, text, boolean), tag_gruppe_speichern(bigint, text, boolean),
  merkmal_speichern(bigint, text, text, text, boolean), merkmal_wert_speichern(bigint, bigint, bigint, text, boolean),
  merkmal_ziel_setzen(bigint, bigint, text, boolean, boolean), merkmal_pflicht_setzen(bigint, boolean),
  ausblenden(text, bigint, boolean), eintrag_loeschen(text, bigint),
  vorgabe_kategorie_speichern(text, text), vorgabe_kategorie_loeschen(text),
  als_vorgabe_uebernehmen(text, bigint, text), vorgaben()
to anonymous;

-- =====================================================================
--  Organisationen, Mitgliedschaften, Konten mit E-Mail, Links, Partner,
--  Leihe, Fotos/Übergaben, Protokoll, Nutzungsauswertung (ab 22.0.0)
--  Gleicher Inhalt wie db/migration_22.0.0.sql; bei einer neuen, leeren
--  Datenbank laufen die Übernahme-Schritte (insert … select, update) ins Leere.
--  rollen_von, akt_standort und v_rad werden hier neu gefasst.
-- =====================================================================

-- ---------------------------------------------------------------------
--  1. Organisation
-- ---------------------------------------------------------------------
create table organisation (
  id            bigint generated always as identity primary key,
  name          text not null unique check (trim(name) <> '' and length(name) <= 80),
  kuerzel       text not null unique check (kuerzel ~ '^[A-Z0-9]{2,4}$'),   -- selbst gewählt, nur an Geliehenem sichtbar
  kontakt_name  text,
  kontakt_mail  text check (kontakt_mail is null or kontakt_mail ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  status        text not null default 'probe' check (status in ('probe', 'aktiv', 'gesperrt')),   -- probe = Selbstregistrierung, Freigabe nach 30 Tagen
  freigabe_am   timestamptz,
  angelegt      timestamptz not null default now()
);

alter table standort add column organisation_id bigint references organisation (id);

insert into organisation (name, kuerzel, status, freigabe_am)
select st.name, st.kuerzel,
       'aktiv', now()
  from standort st order by st.id;
update standort st set organisation_id = o.id
  from organisation o
 where o.kuerzel = st.kuerzel;
alter table standort alter column organisation_id set not null;
create index standort_organisation on standort (organisation_id);

-- Neuer Standort ohne Organisation (standort_anlegen): eigene Organisation mit Name und Kürzel
create or replace function standort_organisation() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.organisation_id is null then
    insert into organisation (name, kuerzel, status, freigabe_am)
    values (new.name, new.kuerzel, 'aktiv', now())
    returning id into new.organisation_id;
  end if;
  return new;
end $$;
create trigger standort_organisation before insert on standort for each row execute function standort_organisation();

-- Organisation des gewählten Standorts (null, wenn kein Standort)
create or replace function akt_org() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select st.organisation_id from standort st where st.id = akt_standort();
$$;

-- ---------------------------------------------------------------------
--  2. Mitgliedschaften
-- ---------------------------------------------------------------------
create table mitglied (
  konto_id          bigint not null references konto (id) on delete cascade,
  organisation_id   bigint not null references organisation (id),
  org_manager       boolean not null default false,   -- Rechte eines Werkstatt-Managers an allen Standorten der Organisation
  heimat            boolean not null default false,   -- Heimat-Organisation der Person (genau eine)
  heimat_standort_id bigint references standort (id),
  seit              timestamptz not null default now(),
  primary key (konto_id, organisation_id)
);
create unique index mitglied_eine_heimat on mitglied (konto_id) where heimat;
create index mitglied_organisation on mitglied (organisation_id);

insert into mitglied (konto_id, organisation_id, org_manager, heimat_standort_id)
select r.konto_id, st.organisation_id, bool_or(r.rolle = 'manager'),
       (array_agg(r.standort_id order by r.standort_id))[1]
  from konto_rolle r join standort st on st.id = r.standort_id
 group by r.konto_id, st.organisation_id;
-- Heimat: die Organisation mit der stärksten Rolle, bei Gleichstand die älteste
update mitglied m set heimat = true
  from (select distinct on (r.konto_id) r.konto_id, st.organisation_id
          from konto_rolle r join standort st on st.id = r.standort_id
         order by r.konto_id, array_position(array['manager', 'trainer', 'geschaeftsstelle', 'sportler'], r.rolle), st.id) h
 where m.konto_id = h.konto_id and m.organisation_id = h.organisation_id;

-- Bekommt jemand eine Rolle an einem Standort, ist er Mitglied der Organisation
create or replace function mitglied_aus_rolle() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_org bigint;
begin
  select organisation_id into v_org from standort where id = new.standort_id;
  insert into mitglied (konto_id, organisation_id, heimat, heimat_standort_id)
  values (new.konto_id, v_org, not exists (select 1 from mitglied where konto_id = new.konto_id and heimat), new.standort_id)
  on conflict (konto_id, organisation_id) do nothing;
  return null;
end $$;
create trigger konto_rolle_mitglied after insert on konto_rolle for each row execute function mitglied_aus_rolle();

-- Rollen eines Kontos an einem Standort: Organisations-Manager zählen überall in ihrer Organisation als Manager
create or replace function rollen_von(p_konto bigint, p_standort bigint) returns text[]
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(x.rolle order by array_position(array['manager', 'trainer', 'geschaeftsstelle', 'sportler'], x.rolle)),
                  '{}'::text[])
    from (select r.rolle from konto_rolle r where r.konto_id = p_konto and r.standort_id = p_standort
          union
          select 'manager' from mitglied m join standort st on st.organisation_id = m.organisation_id
           where m.konto_id = p_konto and st.id = p_standort and m.org_manager) x;
$$;

create or replace function akt_standort() returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select st.id
    from standort st
   where st.aktiv
     and st.id = (select case when kopfzeile('x-standort') ~ '^[0-9]{1,18}$' then kopfzeile('x-standort')::bigint end)
     and (exists (select 1 from konto_rolle r where r.konto_id = ich_id() and r.standort_id = st.id)
          or exists (select 1 from mitglied m where m.konto_id = ich_id() and m.organisation_id = st.organisation_id and m.org_manager));
$$;

-- ---------------------------------------------------------------------
--  3. Organisation an Katalog, Sportlern, Rädern, Teilen, Rechnungen
-- ---------------------------------------------------------------------
create or replace function org_setzen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.organisation_id is null and new.standort_id is not null then
    select organisation_id into new.organisation_id from standort where id = new.standort_id;
  end if;
  return new;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['sportler', 'kategorie', 'tag', 'tag_gruppe', 'radtyp', 'merkmal', 'merkmal_wert', 'merkmal_ziel',
                           'merkmal_pflicht', 'ausblendung', 'artikel', 'rad', 'stueck', 'rechnung'] loop
    execute format('alter table %I add column organisation_id bigint references organisation (id)', t);
    execute format('update %I x set organisation_id = st.organisation_id from standort st where st.id = x.standort_id', t);
    execute format('create index %I on %I (organisation_id)', t || '_organisation', t);
    execute format('create trigger %I before insert on %I for each row execute function org_setzen()', t || '_org', t);
  end loop;
end $$;
-- Diese Zeilen haben immer einen Standort, also auch eine Organisation (Vorgaben ohne Standort bleiben ohne)
alter table sportler alter column organisation_id set not null;
alter table artikel  alter column organisation_id set not null;
alter table rad      alter column organisation_id set not null;
alter table stueck   alter column organisation_id set not null;
alter table rechnung alter column organisation_id set not null;
alter table kategorie alter column organisation_id set not null;
alter table tag      alter column organisation_id set not null;

-- ---------------------------------------------------------------------
--  4. Konten mit E-Mail, Sportler ↔ Konto, Zuständige, interne IDs
-- ---------------------------------------------------------------------
alter table konto add column email text check (email is null or (email = lower(trim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'));
alter table konto add column email_bestaetigt_am timestamptz;
alter table konto add column auth_user_id text;   -- Benutzer in Neon Auth (nach der ersten Anmeldung per E-Mail)
create unique index konto_email on konto (email);
create unique index konto_auth_user on konto (auth_user_id);

alter table sportler add column konto_id bigint references konto (id) on delete set null;
alter table sportler add column zustaendig_konto_id bigint references konto (id) on delete set null;   -- zuständiger Mechaniker
update sportler s set konto_id = k.id from konto k where k.sportler_id = s.id;
create unique index sportler_konto_org on sportler (organisation_id, konto_id);

-- Kurze, zufällige interne ID (steht künftig im QR-Code; die Nummer bleibt sichtbar)
create or replace function neue_uid() returns text
language sql volatile security definer set search_path = public, extensions, pg_temp as $$
  select upper(encode(gen_random_bytes(5), 'hex'));
$$;

alter table rad add column uid text not null default neue_uid();
alter table rad add column zustaendig_konto_id bigint references konto (id) on delete set null;   -- abweichend vom Sportler
alter table rad add column eigentuemer_extern text check (eigentuemer_extern is null or (trim(eigentuemer_extern) <> '' and length(eigentuemer_extern) <= 80));
create unique index rad_uid on rad (uid);
alter table stueck add column uid text not null default neue_uid();
create unique index stueck_uid on stueck (uid);

-- Rad-Liste der App mit den neuen Spalten (angehängt, Reihenfolge der alten bleibt)
create or replace view v_rad with (security_invoker = true) as
select r.id, r.bezeichnung, r.typ, r.rahmennummer, r.groesse, r.eigentuemer_id, r.aktiv, r.notiz,
       z.sportler_id as fahrer_id,
       s.name        as fahrer,
       z.gueltig_ab  as fahrer_seit,
       r.marke,
       r.geaendert_am,
       r.ort,
       r.merkmale,
       r.eigentuemer_fahrer,
       r.uid,
       r.zustaendig_konto_id,
       r.eigentuemer_extern,
       r.organisation_id
from rad r
left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
left join sportler s  on s.id = z.sportler_id;

-- Alte Codes (SN-BR-01, SN-L-301 …) → interne ID, damit alte Etiketten weiter scannen
create table code_alt (
  code             text primary key,
  art              text not null check (art in ('rad', 'stueck')),
  uid              text not null,
  organisation_id  bigint not null references organisation (id),
  angelegt         timestamptz not null default now()
);
insert into code_alt (code, art, uid, organisation_id) select id, 'rad', uid, organisation_id from rad;
insert into code_alt (code, art, uid, organisation_id) select nummer, 'stueck', uid, organisation_id from stueck;

-- ---------------------------------------------------------------------
--  5. Links, Partner, Leihe, Fahrerwechsel, Fotos, Übergaben
-- ---------------------------------------------------------------------
-- Einladungs-Links (22.1): Gruppe (Sportler einer Organisation), persönlich
-- (für einen angelegten Sportler), Team (Rolle) und Leih-Link (Partner + Räder)
create table einladungslink (
  id               bigint generated always as identity primary key,
  organisation_id  bigint not null references organisation (id),
  art              text not null check (art in ('gruppe', 'persoenlich', 'team', 'leih')),
  token_hash       text not null unique,            -- nur die Prüfsumme
  standort_id      bigint references standort (id),
  sportler_id      bigint references sportler (id) on delete cascade,
  rolle            text check (rolle is null or rolle in ('manager', 'trainer', 'geschaeftsstelle', 'sportler', 'org_manager')),
  leihe_id         bigint,                          -- Verweis unten nach Anlage von leihe
  einmalig         boolean not null default false,
  angelegt_von     bigint references konto (id) on delete set null,
  angelegt         timestamptz not null default now(),
  zuletzt_benutzt  timestamptz,
  gueltig_bis      timestamptz,                     -- Gruppen-Link: 30 Tage nach letzter Nutzung
  benutzt_am       timestamptz,
  widerrufen_am    timestamptz
);
create index einladungslink_org on einladungslink (organisation_id);

create table partnerschaft (
  id           bigint generated always as identity primary key,
  org_a        bigint not null references organisation (id),
  org_b        bigint not null references organisation (id),
  seit         timestamptz not null default now(),
  angelegt_von bigint references konto (id) on delete set null,
  beendet_am   timestamptz,
  beendet_von  bigint references konto (id) on delete set null,
  check (org_a < org_b)
);
create unique index partnerschaft_aktiv on partnerschaft (org_a, org_b) where beendet_am is null;

create table leihe (
  id                     bigint generated always as identity primary key,
  eigentuemer_org        bigint not null references organisation (id),
  entleiher_org          bigint not null references organisation (id),
  entleiher_standort_id  bigint references standort (id),          -- wo das Rad beim Entleiher steht
  fahrer_sportler_id     bigint references sportler (id) on delete set null,
  wunsch_rueckgabe       date,
  status                 text not null default 'angeboten'
                           check (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet', 'zurueck', 'abgelehnt', 'zurueckgezogen')),
  notiz                  text,
  angelegt_von           bigint references konto (id) on delete set null,
  angelegt               timestamptz not null default now(),
  verliehen_am           timestamptz,
  rueckgabe_gemeldet_am  timestamptz,
  zurueck_am             timestamptz,
  erinnert_am            timestamptz,
  check (eigentuemer_org <> entleiher_org)
);
create index leihe_eigentuemer on leihe (eigentuemer_org);
create index leihe_entleiher on leihe (entleiher_org);
alter table einladungslink add constraint einladungslink_leihe_fkey foreign key (leihe_id) references leihe (id) on delete cascade;

create table leihe_teil (
  id             bigint generated always as identity primary key,
  leihe_id       bigint not null references leihe (id) on delete cascade,
  rad_id         text references rad (id) on update cascade,
  stueck_nummer  text references stueck (nummer) on update cascade,
  eigenes_teil   boolean not null default false,   -- Teil des Entleihers, virtuell ans Leihrad gebaut
  check ((rad_id is null) <> (stueck_nummer is null))
);
create unique index leihe_teil_rad on leihe_teil (leihe_id, rad_id) where rad_id is not null;
create unique index leihe_teil_stueck on leihe_teil (leihe_id, stueck_nummer) where stueck_nummer is not null;

create table fahrerwechsel (
  id               bigint generated always as identity primary key,
  leihe_id         bigint not null references leihe (id) on delete cascade,
  rad_id           text not null references rad (id) on update cascade,
  neuer_sportler_id bigint references sportler (id) on delete set null,
  notiz            text,
  status           text not null default 'offen' check (status in ('offen', 'genehmigt', 'abgelehnt')),
  angefragt_von    bigint references konto (id) on delete set null,
  angefragt_am     timestamptz not null default now(),
  entschieden_von  bigint references konto (id) on delete set null,
  entschieden_am   timestamptz
);
create index fahrerwechsel_leihe on fahrerwechsel (leihe_id);

-- Übergabeprotokolle (22.2): Ausgabe/Rückgabe eines Rads oder Teils, auch bei Leihen
create table uebergabe (
  id               bigint generated always as identity primary key,
  organisation_id  bigint not null references organisation (id),
  standort_id      bigint references standort (id),
  art              text not null check (art in ('ausgabe', 'rueckgabe')),
  rad_id           text references rad (id) on update cascade,
  stueck_nummer    text references stueck (nummer) on update cascade,
  leihe_id         bigint references leihe (id) on delete set null,
  sportler_id      bigint references sportler (id) on delete set null,
  zustand          text,
  notiz            text,
  konto_id         bigint references konto (id) on delete set null,
  zeit             timestamptz not null default now(),
  check (rad_id is not null or stueck_nummer is not null)
);
create index uebergabe_org on uebergabe (organisation_id);
create index uebergabe_rad on uebergabe (rad_id);

-- Fotos an Rädern, Teilen und Übergaben (22.2). Die Datei liegt im privaten
-- Bucket von Neon Object Storage; hier nur Schlüssel und Angaben.
-- Höchstens 3 je Rad bzw. Teil, 6 je Übergabe (Trigger medium_grenze).
create table medium (
  id               bigint generated always as identity primary key,
  organisation_id  bigint not null references organisation (id),
  rad_id           text references rad (id) on update cascade on delete cascade,
  stueck_nummer    text references stueck (nummer) on update cascade on delete cascade,
  uebergabe_id     bigint references uebergabe (id) on delete cascade,
  schluessel       text not null unique check (schluessel ~ '^[A-Za-z0-9/_.-]{8,200}$'),
  mime             text not null default 'image/jpeg' check (mime in ('image/jpeg', 'image/webp', 'image/png')),
  bytes            integer check (bytes is null or bytes between 1 and 5000000),
  breite           integer,
  hoehe            integer,
  konto_id         bigint references konto (id) on delete set null,
  angelegt         timestamptz not null default now(),
  geloescht_am     timestamptz,   -- Datei wird danach vom Morgenlauf entfernt
  check (num_nonnulls(rad_id, stueck_nummer, uebergabe_id) = 1)
);
create index medium_rad on medium (rad_id) where geloescht_am is null;
create index medium_stueck on medium (stueck_nummer) where geloescht_am is null;
create index medium_uebergabe on medium (uebergabe_id) where geloescht_am is null;

create or replace function medium_grenze() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.rad_id is not null and (select count(*) from medium where rad_id = new.rad_id and geloescht_am is null) >= 3 then
    raise exception 'Höchstens 3 Fotos je Rad';
  elsif new.stueck_nummer is not null and (select count(*) from medium where stueck_nummer = new.stueck_nummer and geloescht_am is null) >= 3 then
    raise exception 'Höchstens 3 Fotos je Teil';
  elsif new.uebergabe_id is not null and (select count(*) from medium where uebergabe_id = new.uebergabe_id and geloescht_am is null) >= 6 then
    raise exception 'Höchstens 6 Fotos je Übergabe';
  end if;
  return new;
end $$;
create trigger medium_grenze before insert on medium for each row execute function medium_grenze();

-- ---------------------------------------------------------------------
--  6. Protokoll (schreibt die Datenbank selbst, per Trigger)
--  Stufen: alltag (24 Monate), lang (5 Jahre: Räder, Leihen, Fahrerwechsel,
--  Rollen, neu angelegtes Material, erledigte Tickets), rechnung (10 Jahre).
-- ---------------------------------------------------------------------
create table protokoll (
  id               bigint generated always as identity primary key,
  zeit             timestamptz not null default now(),
  konto_id         bigint references konto (id) on delete set null,
  konto_name       text,
  rolle            text,
  organisation_id  bigint references organisation (id),
  standort_id      bigint references standort (id) on delete set null,
  tabelle          text not null,
  objekt           text,
  aktion           text not null check (aktion in ('anlegen', 'aendern', 'loeschen')),
  vorher           jsonb,
  nachher          jsonb,
  stufe            text not null default 'alltag' check (stufe in ('alltag', 'lang', 'rechnung'))
);
create index protokoll_org_zeit on protokoll (organisation_id, zeit desc);
create index protokoll_objekt on protokoll (tabelle, objekt);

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
  elsif tg_table_name in ('rad', 'zuordnung', 'leihe', 'leihe_teil', 'fahrerwechsel', 'partnerschaft', 'mitglied', 'konto_rolle', 'konto', 'organisation') then v_stufe := 'lang';
  elsif tg_op = 'INSERT' and tg_table_name in ('artikel', 'stueck', 'sportler') then v_stufe := 'lang';
  elsif tg_table_name = 'ticket' and tg_op = 'UPDATE' and (v_neu ->> 'status') = 'erledigt' then v_stufe := 'lang';
  end if;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  values (ich_id(), ich_name(), meine_rolle(), v_org, v_st, tg_table_name, v_obj,
          case tg_op when 'INSERT' then 'anlegen' when 'UPDATE' then 'aendern' else 'loeschen' end,
          nullif(v_vor, '{}'::jsonb), nullif(v_nach, '{}'::jsonb), v_stufe);
  return null;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['rad', 'stueck', 'sportler', 'artikel', 'zuordnung', 'ticket', 'rechnung', 'buchung', 'lagerort',
                           'konto', 'konto_rolle', 'mitglied', 'organisation', 'leihe', 'leihe_teil', 'fahrerwechsel',
                           'partnerschaft', 'uebergabe', 'kategorie', 'tag', 'termin', 'koffer_soll'] loop
    execute format('create trigger %I after insert or update or delete on %I for each row execute function protokoll_schreiben()',
                   t || '_protokoll', t);
  end loop;
end $$;

-- Alte Einträge löschen (läuft mit nutzung_melden mit, höchstens einmal am Tag)
create or replace function protokoll_aufraeumen() returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  delete from protokoll
   where (stufe = 'alltag' and zeit < now() - interval '24 months')
      or (stufe = 'lang' and zeit < now() - interval '5 years')
      or (stufe = 'rechnung' and zeit < now() - interval '10 years');
$$;

-- ---------------------------------------------------------------------
--  7. Nutzungsauswertung
-- ---------------------------------------------------------------------
create table app_geheimnis (
  name  text primary key,
  wert  text not null
);
insert into app_geheimnis (name, wert) values ('nutzung', encode(gen_random_bytes(32), 'hex'));

create table nutzung_ereignis (
  id           bigint generated always as identity primary key,
  zeit         timestamptz not null,
  nutzer       text not null,         -- pseudonyme Kennung, z. B. N-7f3a91c2 (aus Konto + Geheimnis)
  sitzung      text,                  -- zufällige Kennung je App-Öffnung
  rolle        text,
  standort_id  bigint references standort (id) on delete set null,
  ansicht      text,
  aktion       text,
  suche        boolean not null default false,
  fehler       text,
  app_version  text
);
create index nutzung_zeit on nutzung_ereignis (zeit);

-- p_ereignisse: [{ "t": ISO-Zeit, "s": Sitzung, "v": Ansicht, "a": Aktion, "q": Suche ja/nein, "f": Fehler }]
-- Keine Texte aus Eingaben, keine IDs von Artikeln, Rädern oder Sportlern.
create or replace function nutzung_melden(p_ereignisse jsonb, p_version text default null) returns integer
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_k    bigint := ich_id();
  v_n    text;
  n      integer;
begin
  if v_k is null or jsonb_typeof(p_ereignisse) <> 'array' then return 0; end if;
  v_n := 'N-' || substr(encode(hmac(v_k::text, (select wert from app_geheimnis where name = 'nutzung'), 'sha256'), 'hex'), 1, 8);
  insert into nutzung_ereignis (zeit, nutzer, sitzung, rolle, standort_id, ansicht, aktion, suche, fehler, app_version)
  select least(greatest(coalesce((e ->> 't')::timestamptz, now()), now() - interval '2 days'), now()),
         v_n, left(e ->> 's', 20), meine_rolle(), akt_standort(),
         left(e ->> 'v', 40), left(e ->> 'a', 40), coalesce((e ->> 'q')::boolean, false), left(e ->> 'f', 120), left(p_version, 20)
    from (select e from jsonb_array_elements(p_ereignisse) e limit 300) x;
  get diagnostics n = row_count;
  -- Aufräumen: Nutzung nach 180 Tagen, Protokoll nach Stufe (höchstens einmal am Tag)
  if not exists (select 1 from app_geheimnis where name = 'aufgeraeumt' and wert = current_date::text) then
    delete from nutzung_ereignis where zeit < now() - interval '180 days';
    perform protokoll_aufraeumen();
    insert into app_geheimnis (name, wert) values ('aufgeraeumt', current_date::text)
      on conflict (name) do update set wert = excluded.wert;
  end if;
  return n;
end $$;

-- ---------------------------------------------------------------------
--  8. Zugriff: Zeilenschutz für die neuen Tabellen
--  Gelesen wird nur die eigene Organisation; geschrieben wird nur über
--  Datenbankfunktionen (kommen mit 22.1–22.4).
-- ---------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['organisation', 'mitglied', 'code_alt', 'einladungslink', 'partnerschaft', 'leihe', 'leihe_teil',
                           'fahrerwechsel', 'uebergabe', 'medium', 'protokoll', 'app_geheimnis', 'nutzung_ereignis'] loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anonymous', t);
  end loop;
end $$;

grant select on organisation, mitglied, code_alt, partnerschaft, leihe, leihe_teil, fahrerwechsel, uebergabe, medium, protokoll to anonymous;

create policy lesen on organisation for select to anonymous
  using (id = (select akt_org())
         or exists (select 1 from partnerschaft p where p.beendet_am is null
                       and (select akt_org()) in (p.org_a, p.org_b) and organisation.id in (p.org_a, p.org_b)));
create policy lesen on mitglied for select to anonymous
  using (organisation_id = (select akt_org()) and ((select rolle_in('admin', 'manager')) or konto_id = (select ich_id())));
create policy lesen on code_alt for select to anonymous
  using (organisation_id = (select akt_org()));
create policy lesen on partnerschaft for select to anonymous
  using ((select akt_org()) in (org_a, org_b) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on leihe for select to anonymous
  using ((select akt_org()) in (eigentuemer_org, entleiher_org) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on leihe_teil for select to anonymous
  using (exists (select 1 from leihe l where l.id = leihe_teil.leihe_id));
create policy lesen on fahrerwechsel for select to anonymous
  using (exists (select 1 from leihe l where l.id = fahrerwechsel.leihe_id));
create policy lesen on uebergabe for select to anonymous
  using (organisation_id = (select akt_org()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on medium for select to anonymous
  using (organisation_id = (select akt_org()) and geloescht_am is null
         and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
create policy lesen on protokoll for select to anonymous
  using (organisation_id = (select akt_org()) and (select rolle_in('admin', 'manager', 'geschaeftsstelle')));

-- Funktionen: nur, was die App aufrufen soll
revoke execute on function standort_organisation(), mitglied_aus_rolle(), org_setzen(), medium_grenze(), protokoll_schreiben(),
  protokoll_aufraeumen(), neue_uid() from public, anonymous;
-- Die App legt Räder und Teile mit eigener Nummer direkt an; die Vorgabe der
-- Spalte uid braucht dafür dieses Recht (ab 22.28.1)
grant execute on function neue_uid() to anonymous;
grant execute on function akt_org(), nutzung_melden(jsonb, text) to anonymous;


-- ---------------------------------------------------------------------
--  9. Anmeldung per E-Mail (Teil B)
--  Die App meldet sich bei Neon Auth mit E-Mail + Einmalcode an und gibt
--  den Sitzungs-Schlüssel von Neon Auth hierher. Die Datenbank prüft ihn in
--  neon_auth.session (höchstens 15 Minuten alt) und beendet die
--  Neon-Auth-Sitzung gleich wieder; weiter gilt die eigene Sitzung der App.
--  Name + PIN funktioniert in der Übergangszeit weiter.
-- ---------------------------------------------------------------------
create or replace function email_nachweis(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_mail  text;
  v_uid   text;
begin
  if coalesce(p_token, '') = '' or to_regclass('neon_auth.session') is null then return null; end if;
  execute 'select lower(trim(u.email)), u.id::text
             from neon_auth.session s join neon_auth."user" u on u.id = s."userId"
            where s.token = $1 and s."expiresAt" > now() and s."createdAt" > now() - interval ''15 minutes'''
     into v_mail, v_uid using p_token;
  if v_mail is null then return null; end if;
  execute 'delete from neon_auth.session where token = $1' using p_token;
  return jsonb_build_object('email', v_mail, 'auth_user_id', v_uid);
end $$;

-- Was die App über ein Konto wissen muss (ab 22.0.0 mit E-Mail und Organisationen)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'organisation_id', st.organisation_id, 'organisation', o.name,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by o.name, st.name)
               from standort st
               join organisation o on o.id = st.organisation_id
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

-- Anmelden mit E-Mail-Nachweis. Optional gleich eine neue PIN setzen (PIN vergessen).
create or replace function anmelden_email(p_token text, p_geraet text default 'handy', p_bleiben boolean default true,
                                          p_pin text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_n  jsonb;
  k    konto;
  v_f  text;
  v_s  jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  v_n := email_nachweis(p_token);
  if v_n is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  select * into k from konto where email = v_n ->> 'email';
  if k.id is null then
    return jsonb_build_object('ok', false, 'fehler',
      'Zu dieser E-Mail gibt es noch kein Konto. Melde dich einmal mit Name und Passwort (oder deinem Einladungscode) an und hinterlege sie dann unter deinem Namen oben rechts.');
  end if;
  if not k.aktiv or nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;
  if coalesce(p_pin, '') <> '' then
    v_f := pin_fehler(k.id, p_pin);
    if v_f is not null then return jsonb_build_object('ok', false, 'fehler', v_f); end if;
    update konto set pin_hash = crypt(p_pin, gen_salt('bf', 8)) where id = k.id;
    delete from einladung where konto_id = k.id;
  end if;
  update konto set email_bestaetigt_am = coalesce(email_bestaetigt_am, now()), auth_user_id = v_n ->> 'auth_user_id'
   where id = k.id;
  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Angemeldet: eigene E-Mail hinterlegen bzw. ändern (mit Nachweis)
create or replace function email_bestaetigen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_k  bigint := ich_id();
  v_n  jsonb;
begin
  if v_k is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_n := email_nachweis(p_token);
  if v_n is null then return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.'); end if;
  if exists (select 1 from konto where email = v_n ->> 'email' and id <> v_k) then
    return jsonb_build_object('ok', false, 'fehler', 'Diese E-Mail gehört schon zu einem anderen Konto.');
  end if;
  update konto set email = v_n ->> 'email', email_bestaetigt_am = now(), auth_user_id = v_n ->> 'auth_user_id' where id = v_k;
  return jsonb_build_object('ok', true, 'email', v_n ->> 'email');
end $$;

-- Werkstatt-Manager trägt die E-Mail einer Person vorab ein (unbestätigt);
-- bestätigt ist sie, sobald sich die Person einmal mit Code anmeldet.
create or replace function konto_email_setzen(p_konto bigint, p_email text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_m  text := nullif(lower(trim(coalesce(p_email, ''))), '');
begin
  perform konto_verwaltbar(p_konto);
  if v_m is not null and v_m !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Bitte eine gültige E-Mail-Adresse eingeben'; end if;
  if v_m is not null and exists (select 1 from konto where email = v_m and id <> p_konto) then
    raise exception 'Diese E-Mail gehört schon zu einem anderen Konto';
  end if;
  update konto set email = v_m,
                   email_bestaetigt_am = case when email is not distinct from v_m then email_bestaetigt_am end
   where id = p_konto;
end $$;

-- Konten-Liste für Werkstatt-Manager (ab 22.0.0 mit E-Mail und Organisations-Manager)
create or replace function konten_liste() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := (select organisation_id from standort where id = v_st);
begin
  return coalesce((
    select jsonb_agg(z order by array_position(array['admin', 'manager', 'trainer', 'geschaeftsstelle', 'sportler'], z ->> 'rolle'),
                                lower(z ->> 'name'))
      from (
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen), 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', k.sportler_id,
                                  'gesperrt', coalesce(k.gesperrt_bis > now(), false),
                                  'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null,
                                  'org_manager', coalesce(m.org_manager, false)) as z
          from konto k
          cross join lateral (select rollen_von(k.id, v_st) as rollen) x
          left join einladung e on e.konto_id = k.id
          left join mitglied m on m.konto_id = k.id and m.organisation_id = v_org
         where not k.gesamt_admin and cardinality(x.rollen) > 0
        union all
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', 'admin', 'rollen', '["admin"]'::jsonb, 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', null, 'gesperrt', coalesce(k.gesperrt_bis > now(), false),
                                  'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'org_manager', false)
          from konto k
          left join einladung e on e.konto_id = k.id
         where k.gesamt_admin
      ) x), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
-- 10. Organisation, Zuständige (Teil C)
-- ---------------------------------------------------------------------
-- Organisations-Manager der gewählten Organisation (oder Gesamt-Admin)
create or replace function ist_org_manager() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select ist_admin() or exists (select 1 from mitglied m where m.konto_id = ich_id() and m.organisation_id = akt_org() and m.org_manager);
$$;

-- Angaben zur eigenen Organisation: Name, Kürzel, Kontakt, Standorte;
-- Mitglieder nur für Manager.
create or replace function org_info() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
  v_man boolean;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then raise exception 'Keine Berechtigung'; end if;
  v_man := rolle_in('admin', 'manager');
  return (
    select jsonb_build_object(
             'id', o.id, 'name', o.name, 'kuerzel', o.kuerzel, 'kontakt_name', o.kontakt_name, 'kontakt_mail', o.kontakt_mail,
             'status', o.status, 'angelegt', o.angelegt, 'darf_aendern', ist_org_manager(),
             'standorte', coalesce((select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name) order by st.name)
                                      from standort st where st.organisation_id = o.id and st.aktiv), '[]'::jsonb),
             'mitglieder', case when v_man then coalesce((
               select jsonb_agg(jsonb_build_object('konto_id', k.id, 'name', k.name, 'org_manager', m.org_manager, 'heimat', m.heimat,
                                                   'heimat_standort', hs.name, 'aktiv', k.aktiv,
                                                   'rollen', coalesce((select jsonb_agg(distinct r.rolle) from konto_rolle r
                                                                         join standort st on st.id = r.standort_id
                                                                        where r.konto_id = k.id and st.organisation_id = o.id), '[]'::jsonb))
                                order by m.org_manager desc, lower(k.name))
                 from mitglied m join konto k on k.id = m.konto_id
                 left join standort hs on hs.id = m.heimat_standort_id
                where m.organisation_id = o.id and not k.gesamt_admin
                  and exists (select 1 from konto_rolle r join standort st on st.id = r.standort_id
                               where r.konto_id = k.id and st.organisation_id = o.id and r.rolle <> 'sportler')), '[]'::jsonb) end)
      from organisation o where o.id = v_org);
end $$;

-- Name, Kürzel und Kontakt ändern (nur Organisations-Manager)
create or replace function org_aendern(p_name text, p_kuerzel text, p_kontakt_name text, p_kontakt_mail text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
  v_kz  text := upper(trim(coalesce(p_kuerzel, '')));
  v_m   text := nullif(lower(trim(coalesce(p_kontakt_mail, ''))), '');
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not ist_org_manager() then raise exception 'Nur Organisations-Manager können das ändern'; end if;
  if trim(coalesce(p_name, '')) = '' then raise exception 'Name fehlt'; end if;
  if v_kz !~ '^[A-Z0-9]{2,4}$' then raise exception 'Kürzel: 2–4 Buchstaben oder Ziffern'; end if;
  if exists (select 1 from organisation where kuerzel = v_kz and id <> v_org) then raise exception 'Das Kürzel % hat schon eine andere Organisation', v_kz; end if;
  if exists (select 1 from organisation where lower(name) = lower(trim(p_name)) and id <> v_org) then raise exception 'Den Namen hat schon eine andere Organisation'; end if;
  if v_m is not null and v_m !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Bitte eine gültige E-Mail-Adresse eingeben'; end if;
  update organisation set name = trim(p_name), kuerzel = v_kz, kontakt_name = nullif(trim(coalesce(p_kontakt_name, '')), ''),
                          kontakt_mail = v_m
   where id = v_org;
end $$;

-- Organisations-Manager ernennen oder abgeben (nur Organisations-Manager; der letzte bleibt)
create or replace function org_manager_setzen(p_konto bigint, p_ja boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not ist_org_manager() then raise exception 'Nur Organisations-Manager können das ändern'; end if;
  if not exists (select 1 from mitglied m join konto k on k.id = m.konto_id
                  where m.konto_id = p_konto and m.organisation_id = v_org and k.aktiv) then
    raise exception 'Die Person gehört nicht zu dieser Organisation';
  end if;
  if p_ja and not exists (select 1 from konto_rolle r join standort st on st.id = r.standort_id
                           where r.konto_id = p_konto and st.organisation_id = v_org and r.rolle in ('manager', 'trainer', 'geschaeftsstelle')) then
    raise exception 'Sportler können keine Organisations-Manager werden';
  end if;
  if not p_ja and not exists (select 1 from mitglied where organisation_id = v_org and org_manager and konto_id <> p_konto) then
    raise exception 'Es muss mindestens einen Organisations-Manager geben';
  end if;
  update mitglied set org_manager = p_ja where konto_id = p_konto and organisation_id = v_org;
end $$;

-- Werkstatt-Personen mit ID (für „zuständig“ an Sportler und Rad)
create or replace function werkstatt_konten() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := akt_standort();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then raise exception 'Keine Berechtigung'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name) order by lower(k.name))
      from konto k
     where k.aktiv and rollen_von(k.id, v_st) && array['manager', 'trainer']), '[]'::jsonb);
end $$;

revoke execute on function email_nachweis(text), konto_info(bigint) from public, anonymous;
grant execute on function anmelden_email(text, text, boolean, text), email_bestaetigen(text),
  konto_email_setzen(bigint, text), konten_liste(), ist_org_manager(), org_info(), org_aendern(text, text, text, text),
  org_manager_setzen(bigint, boolean), werkstatt_konten() to anonymous;

-- ---------------------------------------------------------------------
-- 11. Einladungs-Links für Sportler und Glocke (ab 22.1.0)
-- ---------------------------------------------------------------------

insert into app_geheimnis (name, wert) values ('links', encode(gen_random_bytes(32), 'hex'))
  on conflict (name) do nothing;

-- Link-Schlüssel aus der Link-Nummer und einem Geheimnis: lässt sich jederzeit
-- wieder anzeigen, gespeichert wird trotzdem nur die Prüfsumme.
create or replace function link_token(p_id bigint) returns text
language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select substr(translate(encode(hmac('link:' || p_id, (select wert from app_geheimnis where name = 'links'), 'sha256'), 'base64'),
                          '+/=', '-_'), 1, 24);
$$;

-- Gültiger Link zum Schlüssel (oder null)
create or replace function link_finden(p_token text) returns einladungslink
language sql stable security definer set search_path = public, pg_temp as $$
  select l.* from einladungslink l
   where l.token_hash = token_hash(coalesce(p_token, ''))
     and l.widerrufen_am is null
     and (not l.einmalig or l.benutzt_am is null)
     and (l.gueltig_bis is null or l.gueltig_bis > now());
$$;

-- Persönlicher Link für einen Sportler (Werkstatt-Manager)
create or replace function sportler_link(p_sportler bigint) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  s     sportler;
  v_id  bigint;
  v_bis timestamptz := now() + interval '14 days';
begin
  select * into s from sportler where id = p_sportler and standort_id = v_st;
  if s.id is null then raise exception 'Unbekannter Sportler'; end if;
  if s.art <> 'sportler' then raise exception 'Kostenträger bekommen keinen Zugang'; end if;
  if not s.aktiv then raise exception 'Der Sportler ist ausgeblendet – erst wieder einblenden'; end if;
  update einladungslink set widerrufen_am = now()
   where sportler_id = s.id and art = 'persoenlich' and widerrufen_am is null and benutzt_am is null;
  insert into einladungslink (organisation_id, art, token_hash, standort_id, sportler_id, rolle, einmalig, angelegt_von, gueltig_bis)
  values (s.organisation_id, 'persoenlich', 'neu:' || gen_random_uuid(), v_st, s.id, 'sportler', true, ich_id(), v_bis)
  returning id into v_id;
  update einladungslink set token_hash = token_hash(link_token(v_id)) where id = v_id;
  return jsonb_build_object('token', link_token(v_id), 'gueltig_bis', v_bis, 'name', s.name,
                            'hat_konto', exists (select 1 from konto where sportler_id = s.id));
end $$;

-- Gruppen-Link des Standorts anzeigen bzw. neu erzeugen (Werkstatt-Manager)
create or replace function gruppen_link(p_neu boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  l     einladungslink;
begin
  select * into l from einladungslink
   where art = 'gruppe' and standort_id = v_st and widerrufen_am is null and (gueltig_bis is null or gueltig_bis > now())
   order by id desc limit 1;
  if l.id is not null and coalesce(p_neu, false) then
    update einladungslink set widerrufen_am = now() where id = l.id;
    l := null;
  end if;
  if l.id is null then
    insert into einladungslink (organisation_id, art, token_hash, standort_id, rolle, angelegt_von, gueltig_bis)
    values ((select organisation_id from standort where id = v_st), 'gruppe', 'neu:' || gen_random_uuid(), v_st, 'sportler',
            ich_id(), now() + interval '30 days')
    returning * into l;
    update einladungslink set token_hash = token_hash(link_token(l.id)) where id = l.id;
  end if;
  return jsonb_build_object('token', link_token(l.id), 'gueltig_bis', l.gueltig_bis, 'zuletzt_benutzt', l.zuletzt_benutzt,
                            'angelegt', l.angelegt);
end $$;

-- Ohne Anmeldung: wozu gehört der Link?
create or replace function link_pruefen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  l  einladungslink;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null or l.art not in ('persoenlich', 'gruppe') then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  return jsonb_build_object('ok', true, 'art', l.art,
    'organisation', (select name from organisation where id = l.organisation_id),
    'standort', (select name from standort where id = l.standort_id),
    'name', (select name from sportler where id = l.sportler_id),
    'hat_pin', exists (select 1 from konto where sportler_id = l.sportler_id and pin_hash is not null));
end $$;

-- Ohne Anmeldung: Link einlösen mit E-Mail-Nachweis (siehe email_nachweis).
-- Gruppe: p_name nötig. Optional gleich eine PIN.
create or replace function link_einloesen(p_token text, p_auth text, p_name text default null, p_pin text default null,
                                          p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  l       einladungslink;
  v_n     jsonb;
  v_mail  text;
  k       konto;
  km      konto;
  s       sportler;
  v_name  text := trim(coalesce(p_name, ''));
  v_neu   boolean := false;
  v_schon boolean := false;
  v_f     text;
  v_s     jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null or l.art not in ('persoenlich', 'gruppe') then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  if coalesce(p_pin, '') <> '' and length(p_pin) < 4 then
    return jsonb_build_object('ok', false, 'fehler', 'Die PIN braucht mindestens 4 Ziffern.');
  end if;
  v_n := email_nachweis(p_auth);
  if v_n is null then
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  v_mail := v_n ->> 'email';
  select * into km from konto where email = v_mail;

  if l.art = 'persoenlich' then
    select * into s from sportler where id = l.sportler_id;
    if s.id is null or not s.aktiv then
      return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
    end if;
    select * into k from konto where sportler_id = s.id;
    if k.id is not null and km.id is not null and km.id <> k.id then
      return jsonb_build_object('ok', false, 'fehler', 'Diese E-Mail gehört schon zu einem anderen Konto.');
    end if;
  else
    -- Schon Sportler dieser Organisation mit dieser E-Mail: einfach anmelden
    if km.id is not null and exists (select 1 from sportler x where x.id = km.sportler_id and x.organisation_id = l.organisation_id) then
      k := km;
      v_schon := true;
      select * into s from sportler where id = km.sportler_id;
    else
      if v_name = '' or length(v_name) > 60 then
        return jsonb_build_object('ok', false, 'fehler', 'Bitte Vor- und Nachnamen eingeben.');
      end if;
      select * into s from sportler x
       where x.standort_id = l.standort_id and lower(trim(x.name)) = lower(v_name);
      if s.id is not null and (s.art <> 'sportler' or exists (select 1 from konto where sportler_id = s.id)) then
        return jsonb_build_object('ok', false, 'fehler',
          'Den Namen gibt es hier schon mit Zugang. Bitte den Werkstatt-Manager um einen persönlichen Link bitten.');
      end if;
      if s.id is null then
        insert into sportler (name, standort_id) values (v_name, l.standort_id) returning * into s;
        v_neu := true;
      elsif not s.aktiv then
        update sportler set aktiv = true where id = s.id;
      end if;
    end if;
  end if;

  if k.id is null then
    if km.id is not null then
      if km.sportler_id is not null and km.sportler_id <> s.id then
        return jsonb_build_object('ok', false, 'fehler',
          'Dieses Konto ist schon mit einem anderen Sportler verknüpft – bitte den Werkstatt-Manager fragen.');
      end if;
      update konto set sportler_id = s.id where id = km.id;
      k := km;
    else
      insert into konto (name, email, email_bestaetigt_am, auth_user_id, sportler_id)
      values (s.name, v_mail, now(), v_n ->> 'auth_user_id', s.id) returning * into k;
    end if;
  end if;
  update konto set email = v_mail, email_bestaetigt_am = coalesce(email_bestaetigt_am, now()),
                   auth_user_id = v_n ->> 'auth_user_id', aktiv = true
   where id = k.id;
  insert into konto_rolle (konto_id, standort_id, rolle) values (k.id, coalesce(l.standort_id, s.standort_id), 'sportler')
    on conflict do nothing;
  update sportler set konto_id = k.id where id = s.id and konto_id is distinct from k.id;

  if coalesce(p_pin, '') <> '' then
    v_f := pin_fehler(k.id, p_pin);
    if v_f is not null then raise exception '%', v_f; end if;
    update konto set pin_hash = crypt(p_pin, gen_salt('bf', 8)), fehlversuche = 0, gesperrt_bis = null where id = k.id;
  end if;

  if l.art = 'persoenlich' then
    update einladungslink set benutzt_am = now(), zuletzt_benutzt = now() where id = l.id;
    delete from einladung where konto_id = k.id;
  else
    update einladungslink set zuletzt_benutzt = now(), gueltig_bis = now() + interval '30 days' where id = l.id;
  end if;

  if not v_schon then
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, nachher, stufe)
  values (k.id, s.name, 'sportler', l.organisation_id, coalesce(l.standort_id, s.standort_id), 'beitritt', s.id::text, 'anlegen',
          jsonb_build_object('name', s.name, 'link', l.art, 'neu', v_neu), 'lang');
  end if;

  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Glocke: reine Infos für das Team (ab 22.1.0): neue Beitritte der letzten 30 Tage
create or replace function glocke() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if akt_org() is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('zeit', p.zeit, 'art', 'beitritt', 'name', p.nachher ->> 'name', 'link', p.nachher ->> 'link',
                                        'neu', coalesce((p.nachher ->> 'neu')::boolean, false), 'sportler_id', p.objekt::bigint)
                     order by p.zeit desc)
      from (select * from protokoll
             where organisation_id = akt_org() and tabelle = 'beitritt' and zeit > now() - interval '30 days'
             order by zeit desc limit 30) p), '[]'::jsonb);
end $$;

revoke execute on function link_token(bigint), link_finden(text) from public, anonymous;
grant execute on function sportler_link(bigint), gruppen_link(boolean), link_pruefen(text),
  link_einloesen(text, text, text, text, text, boolean), glocke() to anonymous;


-- ---------------------------------------------------------------------
-- 12. Fotos an Rädern und Teilen, Übergabeprotokolle (ab 22.2.0)
-- ---------------------------------------------------------------------
-- Die Bilder liegen im privaten Bucket von Neon Object Storage. Die
-- Datenbank prüft, wer was darf, und gibt dafür kurzlebige, selbst
-- signierte Links aus (AWS Signature V4, pgcrypto). Zugangsdaten stehen in
-- app_geheimnis (s3_*), die App kann sie nie lesen.
-- Je Foto zwei Dateien: <schluessel>.jpg (Bild) und <schluessel>_v.jpg (Vorschau).
-- medium.bytes leer = Hochladen noch nicht fertig gemeldet.

-- Einmal je Umgebung im SQL-Editor ausführen (Werte aus Neon › Connect › Storage)
create or replace function speicher_einrichten(p_key text, p_secret text, p_endpoint text,
                                               p_region text default 'eu-central-1', p_bucket text default 'fotos')
returns text
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  if coalesce(p_key, '') = '' or coalesce(p_secret, '') = '' or p_endpoint !~ '^https://[a-z0-9.-]+$' then
    raise exception 'Bitte Schlüssel, geheimen Schlüssel und Endpoint (https://…, ohne / am Ende) angeben';
  end if;
  insert into app_geheimnis (name, wert) values
    ('s3_key', p_key), ('s3_secret', p_secret), ('s3_endpoint', p_endpoint), ('s3_region', p_region), ('s3_bucket', p_bucket)
  on conflict (name) do update set wert = excluded.wert;
  return 'Foto-Speicher eingerichtet: ' || p_endpoint || '/' || p_bucket;
end $$;

create or replace function speicher_bereit() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select count(*) = 5 from app_geheimnis where name in ('s3_key', 's3_secret', 's3_endpoint', 's3_region', 's3_bucket') and wert <> '';
$$;

-- Vorsignierte URL (Query-Signatur, nur Header host signiert, Pfad-Stil).
-- Rein rechnend, damit sie sich mit den Beispielen von AWS prüfen lässt.
create or replace function s3_signieren(p_methode text, p_host text, p_pfad text, p_zeit timestamptz, p_sekunden integer,
                                        p_key text, p_secret text, p_region text) returns text
language plpgsql immutable set search_path = public, extensions, pg_temp as $$
declare
  v_datum  text := to_char(p_zeit at time zone 'UTC', 'YYYYMMDD');
  v_amz    text := to_char(p_zeit at time zone 'UTC', 'YYYYMMDD"T"HH24MISS"Z"');
  v_scope  text := v_datum || '/' || p_region || '/s3/aws4_request';
  v_query  text;
  v_anfr   text;
  v_k      bytea;
begin
  v_query := 'X-Amz-Algorithm=AWS4-HMAC-SHA256'
          || '&X-Amz-Credential=' || replace(p_key || '/' || v_scope, '/', '%2F')
          || '&X-Amz-Date=' || v_amz
          || '&X-Amz-Expires=' || p_sekunden
          || '&X-Amz-SignedHeaders=host';
  v_anfr := p_methode || E'\n' || p_pfad || E'\n' || v_query || E'\n' || 'host:' || p_host || E'\n' || E'\n' || 'host' || E'\n' || 'UNSIGNED-PAYLOAD';
  v_k := hmac(convert_to(v_datum, 'UTF8'), convert_to('AWS4' || p_secret, 'UTF8'), 'sha256');
  v_k := hmac(convert_to(p_region, 'UTF8'), v_k, 'sha256');
  v_k := hmac(convert_to('s3', 'UTF8'), v_k, 'sha256');
  v_k := hmac(convert_to('aws4_request', 'UTF8'), v_k, 'sha256');
  return v_query || '&X-Amz-Signature=' ||
         encode(hmac(convert_to('AWS4-HMAC-SHA256' || E'\n' || v_amz || E'\n' || v_scope || E'\n' ||
                                encode(sha256(convert_to(v_anfr, 'UTF8')), 'hex'), 'UTF8'), v_k, 'sha256'), 'hex');
end $$;

-- Link für eine Datei im Foto-Bucket
create or replace function s3_url(p_methode text, p_datei text, p_sekunden integer) returns text
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_ep   text := (select wert from app_geheimnis where name = 's3_endpoint');
  v_host text := regexp_replace(v_ep, '^https://', '');
  v_pfad text := '/' || (select wert from app_geheimnis where name = 's3_bucket') || '/' || p_datei;
begin
  if not speicher_bereit() then raise exception 'Fotos sind in dieser Umgebung noch nicht eingerichtet'; end if;
  if p_datei !~ '^[A-Za-z0-9/_.-]+$' then raise exception 'Ungültiger Dateiname'; end if;
  return v_ep || v_pfad || '?' || s3_signieren(p_methode, v_host, v_pfad, now(), p_sekunden,
           (select wert from app_geheimnis where name = 's3_key'), (select wert from app_geheimnis where name = 's3_secret'),
           (select wert from app_geheimnis where name = 's3_region'));
end $$;

-- Darf die angemeldete Person die Fotos dieses Ziels sehen (bzw. ändern)?
-- p_ziel: 'rad' | 'stueck' | 'uebergabe'. Liefert die Organisation oder null.
create or replace function medium_ziel(p_ziel text, p_id text, p_schreiben boolean) returns bigint
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := akt_standort();
  v_org  bigint;
  v_ich  bigint := mein_sportler();
  v_team boolean := rolle_in('admin', 'manager', 'trainer');
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if p_schreiben and not v_team then raise exception 'Keine Berechtigung'; end if;
  if p_ziel = 'rad' then
    select st.organisation_id into v_org from rad r join standort st on st.id = r.standort_id
     where r.id = p_id and r.standort_id = v_st
       and (v_team or rolle_in('geschaeftsstelle')
            or (v_ich is not null and (r.eigentuemer_id = v_ich or exists (
                  select 1 from zuordnung z where z.rad_id = r.id and z.gueltig_bis is null and z.sportler_id = v_ich))));
  elsif p_ziel = 'stueck' then
    select st.organisation_id into v_org from stueck s join standort st on st.id = s.standort_id
     where s.nummer = p_id and s.standort_id = v_st
       and (v_team or rolle_in('geschaeftsstelle')
            or (v_ich is not null and (s.sportler_id = v_ich or exists (
                  select 1 from zuordnung z where z.rad_id = s.rad_id and z.gueltig_bis is null and z.sportler_id = v_ich))));
  elsif p_ziel = 'uebergabe' then
    if not (v_team or rolle_in('geschaeftsstelle')) then raise exception 'Keine Berechtigung'; end if;
    select u.organisation_id into v_org from uebergabe u where u.id = p_id::bigint and u.standort_id = v_st;
  else
    raise exception 'Unbekanntes Ziel';
  end if;
  if v_org is null then raise exception 'Nicht gefunden oder keine Berechtigung'; end if;
  return v_org;
end $$;

-- Fotos eines Ziels mit Anzeige-Links (1 Stunde)
create or replace function medien(p_ziel text, p_id text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform medium_ziel(p_ziel, p_id, false);
  if not speicher_bereit() then return jsonb_build_object('bereit', false, 'fotos', '[]'::jsonb); end if;
  return jsonb_build_object('bereit', true, 'fotos', coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'angelegt', m.angelegt, 'von', k.name,
                                        'bild', s3_url('GET', m.schluessel || '.jpg', 3600),
                                        'vorschau', s3_url('GET', m.schluessel || '_v.jpg', 3600)) order by m.id)
      from medium m left join konto k on k.id = m.konto_id
     where m.geloescht_am is null and m.bytes is not null
       and case p_ziel when 'rad' then m.rad_id = p_id
                       when 'stueck' then m.stueck_nummer = p_id
                       else m.uebergabe_id = p_id::bigint end), '[]'::jsonb));
end $$;

-- Neues Foto anmelden: gibt zwei Upload-Links (10 Minuten) zurück.
-- An Übergaben nur durch die Person, die sie angelegt hat, am selben Tag.
create or replace function foto_anlegen(p_ziel text, p_id text, p_breite integer default null, p_hoehe integer default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org  bigint := medium_ziel(p_ziel, p_id, true);
  v_id   bigint;
  v_key  text := 'o' || v_org || '/' || replace(gen_random_uuid()::text, '-', '');
begin
  if not speicher_bereit() then raise exception 'Fotos sind in dieser Umgebung noch nicht eingerichtet'; end if;
  if p_ziel = 'uebergabe' and not exists (select 1 from uebergabe where id = p_id::bigint and konto_id = ich_id()
                                                                    and zeit > now() - interval '1 day') then
    raise exception 'Fotos lassen sich nur am selben Tag und nur von der Person ergänzen, die das Protokoll angelegt hat';
  end if;
  -- nie fertig gemeldete Uploads dieser Person räumen, damit sie nicht die Grenze blockieren
  update medium set geloescht_am = now()
   where konto_id = ich_id() and bytes is null and geloescht_am is null and angelegt < now() - interval '15 minutes';
  insert into medium (organisation_id, rad_id, stueck_nummer, uebergabe_id, schluessel, breite, hoehe, konto_id)
  values (v_org, case when p_ziel = 'rad' then p_id end, case when p_ziel = 'stueck' then p_id end,
          case when p_ziel = 'uebergabe' then p_id::bigint end, v_key, p_breite, p_hoehe, ich_id())
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'bild', s3_url('PUT', v_key || '.jpg', 600), 'vorschau', s3_url('PUT', v_key || '_v.jpg', 600));
end $$;

create or replace function foto_fertig(p_id bigint, p_bytes integer) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  update medium set bytes = greatest(1, least(coalesce(p_bytes, 1), 5000000))
   where id = p_id and konto_id = ich_id() and bytes is null and geloescht_am is null;
  if not found then raise exception 'Foto nicht gefunden'; end if;
end $$;

-- Foto löschen (nur markieren; die Dateien entfernt der Morgenlauf).
-- Fotos in Übergabeprotokollen sind Nachweis: nur die anlegende Person am selben Tag.
create or replace function foto_loeschen(p_id bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  m medium;
begin
  select * into m from medium where id = p_id and geloescht_am is null;
  if m.id is null then raise exception 'Foto nicht gefunden'; end if;
  if m.uebergabe_id is not null then
    perform medium_ziel('uebergabe', m.uebergabe_id::text, true);
    if m.konto_id is distinct from ich_id() or m.angelegt < now() - interval '1 day' then
      raise exception 'Fotos im Übergabeprotokoll bleiben als Nachweis erhalten';
    end if;
  else
    perform medium_ziel(case when m.rad_id is not null then 'rad' else 'stueck' end, coalesce(m.rad_id, m.stueck_nummer), true);
  end if;
  update medium set geloescht_am = now() where id = p_id;
end $$;

-- Übergabe festhalten (Ausgabe an den Sportler oder Rücknahme)
create or replace function uebergabe_anlegen(p_art text, p_rad text, p_stueck text, p_zustand text, p_notiz text,
                                             p_teile text[] default '{}') returns bigint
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
  if p_rad is not null then
    if not exists (select 1 from rad where id = p_rad and standort_id = v_st) then raise exception 'Unbekanntes Rad'; end if;
    select sportler_id into v_sp from zuordnung where rad_id = p_rad and gueltig_bis is null;
  else
    if not exists (select 1 from stueck where nummer = p_stueck and standort_id = v_st) then raise exception 'Unbekanntes Teil'; end if;
    select coalesce(s.sportler_id, z.sportler_id) into v_sp
      from stueck s left join zuordnung z on z.rad_id = s.rad_id and z.gueltig_bis is null where s.nummer = p_stueck;
  end if;
  if array_length(p_teile, 1) > 0 then
    v_txt := concat_ws(E'\n', v_txt, case p_art when 'ausgabe' then 'Mitgegeben: ' else 'Zurückbekommen: ' end || (
      select string_agg(s.nummer || ' ' || s.typ || coalesce(' · ' || s.marke, ''), ', ' order by s.nummer)
        from stueck s where s.nummer = any (p_teile) and s.standort_id = v_st));
  end if;
  if length(v_txt) > 2000 then raise exception 'Notiz zu lang (höchstens 2000 Zeichen)'; end if;
  insert into uebergabe (organisation_id, standort_id, art, rad_id, stueck_nummer, sportler_id, zustand, notiz, konto_id)
  values (v_org, v_st, p_art, p_rad, p_stueck, v_sp, p_zustand, v_txt, ich_id())
  returning id into v_id;
  return v_id;
end $$;

-- Gespeicherte Protokolle werden nicht geändert, nur ergänzt
create or replace function uebergabe_ergaenzen(p_id bigint, p_text text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_t  text := nullif(trim(coalesce(p_text, '')), '');
begin
  if v_t is null then raise exception 'Bitte einen Text eingeben'; end if;
  update uebergabe
     set notiz = left(concat_ws(E'\n', notiz, 'Ergänzt ' || to_char(now() at time zone 'Europe/Berlin', 'DD.MM.YYYY') || ' ('
                      || (select name from konto where id = ich_id()) || '): ' || v_t), 4000)
   where id = p_id and standort_id = v_st;
  if not found then raise exception 'Protokoll nicht gefunden'; end if;
end $$;

-- Protokolle eines Rads oder Teils, neueste zuerst, mit Fotos (Werkstatt und Geschäftsstelle)
create or replace function uebergaben(p_rad text, p_stueck text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_ok  boolean := speicher_bereit();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', u.id, 'art', u.art, 'zeit', u.zeit, 'zustand', u.zustand, 'notiz', u.notiz,
             'sportler', s.name, 'von', k.name, 'eigenes', u.konto_id = ich_id() and u.zeit > now() - interval '1 day',
             'fotos', case when v_ok then coalesce((
               select jsonb_agg(jsonb_build_object('id', m.id, 'angelegt', m.angelegt,
                                                   'bild', s3_url('GET', m.schluessel || '.jpg', 3600),
                                                   'vorschau', s3_url('GET', m.schluessel || '_v.jpg', 3600)) order by m.id)
                 from medium m where m.uebergabe_id = u.id and m.geloescht_am is null and m.bytes is not null), '[]'::jsonb)
               else '[]'::jsonb end)
           order by u.zeit desc)
      from (select * from uebergabe
             where standort_id = v_st
               and ((p_rad is not null and rad_id = p_rad) or (p_stueck is not null and stueck_nummer = p_stueck))
             order by zeit desc limit 20) u
      left join sportler s on s.id = u.sportler_id
      left join konto k on k.id = u.konto_id), '[]'::jsonb);
end $$;

-- Aufräumen und Löschliste für den Morgenlauf (läuft mit dem Besitzer der Datenbank)
-- Markiert: nie fertig gemeldete Uploads (1 Tag), Fotos inaktiver Räder bzw.
-- ausgemusterter Teile nach 12 Monaten, Protokollfotos nach 12 Monaten außer
-- denen der jeweils letzten Ausgabe und Rücknahme. Gibt Lösch-Links (15 Min) zurück.
create or replace function medien_loeschliste(p_max integer default 200) returns table (id bigint, bild text, vorschau text)
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  update medium m set geloescht_am = now() where m.geloescht_am is null and m.bytes is null and m.angelegt < now() - interval '1 day';
  update medium m set geloescht_am = now() from rad r
   where m.rad_id = r.id and m.geloescht_am is null and not r.aktiv and r.geaendert_am < now() - interval '12 months';
  update medium m set geloescht_am = now() from stueck s
   where m.stueck_nummer = s.nummer and m.geloescht_am is null and s.ort = 'ausgemustert' and s.geaendert_am < now() - interval '12 months';
  update medium m set geloescht_am = now() from uebergabe u
   where m.uebergabe_id = u.id and m.geloescht_am is null and u.zeit < now() - interval '12 months'
     and u.id <> all (select distinct on (coalesce(x.rad_id, x.stueck_nummer), x.art) x.id from uebergabe x
                       where coalesce(x.rad_id, x.stueck_nummer) = coalesce(u.rad_id, u.stueck_nummer)
                       order by coalesce(x.rad_id, x.stueck_nummer), x.art, x.zeit desc);
  if not speicher_bereit() then return; end if;
  return query
    select m.id, s3_url('DELETE', m.schluessel || '.jpg', 900), s3_url('DELETE', m.schluessel || '_v.jpg', 900)
      from medium m where m.geloescht_am is not null order by m.id limit p_max;
end $$;

-- Nach erfolgreichem Löschen im Bucket: Zeilen entfernen
create or replace function medien_entfernt(p_ids bigint[]) returns integer
language sql volatile security definer set search_path = public, pg_temp as $$
  with d as (delete from medium where id = any (p_ids) and geloescht_am is not null returning 1) select count(*)::integer from d;
$$;

revoke execute on function speicher_einrichten(text, text, text, text, text), speicher_bereit(),
  s3_signieren(text, text, text, timestamptz, integer, text, text, text), s3_url(text, text, integer),
  medium_ziel(text, text, boolean), medien_loeschliste(integer), medien_entfernt(bigint[]) from public, anonymous;
grant execute on function medien(text, text), foto_anlegen(text, text, integer, integer), foto_fertig(bigint, integer),
  foto_loeschen(bigint), uebergabe_anlegen(text, text, text, text, text, text[]), uebergabe_ergaenzen(bigint, text),
  uebergaben(text, text) to anonymous;

-- ---------------------------------------------------------------------
-- 13. Partner und Verleihen (ab 22.3.0)
-- ---------------------------------------------------------------------
-- Partnerschaft je Organisation: Ein Werkstatt-Manager öffnet den
-- Gruppen-Link einer anderen Organisation und verbindet beide. Danach darf
-- die Werkstatt (Manager, Trainer/Mechaniker) Räder an den Partner
-- verleihen (auch mehrere auf einmal). Der Partner nimmt das Angebot an
-- und wählt seinen Standort. Das Rad bleibt Eigentum des Verleihers und
-- erscheint beim Entleiher in der Räder-Liste (nur lesen, Tickets möglich).
-- Rückgabe: Entleiher meldet, Eigentümer bestätigt (oder holt direkt zurück).

-- Ist das Rad gerade an den angemeldeten Standort verliehen?
create or replace function rad_hier_geliehen(p_rad text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from leihe_teil t join leihe l on l.id = t.leihe_id
                  where t.rad_id = p_rad and not t.eigenes_teil and l.status in ('verliehen', 'rueckgabe_gemeldet')
                    and l.entleiher_standort_id = akt_standort());
$$;

-- Laufende Leihe eines Rads aus Sicht der angemeldeten Organisation (oder null)
create or replace function rad_leihe(p_rad text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', l.id, 'status', l.status,
           'richtung', case when l.eigentuemer_org = akt_org() then 'verliehen' else 'geliehen' end,
           'partner', case when l.eigentuemer_org = akt_org() then e.kuerzel else o.kuerzel end,
           'partner_name', case when l.eigentuemer_org = akt_org() then e.name else o.name end,
           'fahrer', s.name, 'wunsch_rueckgabe', l.wunsch_rueckgabe, 'seit', l.verliehen_am)
    from leihe_teil t
    join leihe l on l.id = t.leihe_id
    join organisation o on o.id = l.eigentuemer_org
    join organisation e on e.id = l.entleiher_org
    left join zuordnung z on z.rad_id = t.rad_id and z.gueltig_bis is null
    left join sportler s on s.id = z.sportler_id
   where t.rad_id = p_rad and not t.eigenes_teil and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')
     and akt_org() in (l.eigentuemer_org, l.entleiher_org)
   order by l.id desc limit 1;
$$;

-- Rad-Liste der App: zusätzlich die laufende Leihe (angehängt)
create or replace view v_rad with (security_invoker = true) as
select r.id, r.bezeichnung, r.typ, r.rahmennummer, r.groesse, r.eigentuemer_id, r.aktiv, r.notiz,
       z.sportler_id as fahrer_id,
       s.name        as fahrer,
       z.gueltig_ab  as fahrer_seit,
       r.marke,
       r.geaendert_am,
       r.ort,
       r.merkmale,
       r.eigentuemer_fahrer,
       r.uid,
       r.zustaendig_konto_id,
       r.eigentuemer_extern,
       r.organisation_id,
       rad_leihe(r.id) as leihe
from rad r
left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
left join sportler s  on s.id = z.sportler_id;

-- Geliehene Räder sieht die Werkstatt des Entleihers (nur lesen)
drop policy lesen on rad;
create policy lesen on rad for select to anonymous
  using ((standort_id = (select akt_standort())
          and ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) or mein_rad(id)))
         or ((select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')) and rad_hier_geliehen(id)));

create or replace function ist_partner(p_org bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from partnerschaft
                  where org_a = least(akt_org(), p_org) and org_b = greatest(akt_org(), p_org) and beendet_am is null);
$$;

-- Werkstatt-Manager verbindet die eigene Organisation über den Gruppen-Link einer anderen
create or replace function partner_verbinden(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  v_org  bigint := akt_org();
  l      einladungslink;
begin
  if zu_viele_versuche() then raise exception 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.'; end if;
  l := link_finden(p_token);
  if l.id is null or l.art <> 'gruppe' then
    perform fehlversuch_merken('code');
    raise exception 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.';
  end if;
  if l.organisation_id = v_org then raise exception 'Das ist der Link deiner eigenen Organisation'; end if;
  if (select status from organisation where id = l.organisation_id) = 'gesperrt' then raise exception 'Diese Organisation ist gesperrt'; end if;
  if not ist_partner(l.organisation_id) then
    insert into partnerschaft (org_a, org_b, angelegt_von)
    values (least(v_org, l.organisation_id), greatest(v_org, l.organisation_id), ich_id());
  end if;
  update einladungslink set zuletzt_benutzt = now(), gueltig_bis = now() + interval '30 days' where id = l.id;
  return jsonb_build_object('ok', true, 'organisation', (select name from organisation where id = l.organisation_id));
end $$;

-- Partner mit Zahl der verliehenen und geliehenen Räder
create or replace function partner_liste() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_org bigint := akt_org();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'kuerzel', o.kuerzel, 'seit', p.seit,
             'verliehen', (select count(*) from leihe_teil t join leihe l on l.id = t.leihe_id
                            where l.eigentuemer_org = v_org and l.entleiher_org = o.id and not t.eigenes_teil
                              and l.status in ('verliehen', 'rueckgabe_gemeldet')),
             'geliehen', (select count(*) from leihe_teil t join leihe l on l.id = t.leihe_id
                           where l.eigentuemer_org = o.id and l.entleiher_org = v_org and not t.eigenes_teil
                             and l.status in ('verliehen', 'rueckgabe_gemeldet')),
             'standorte', (select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name) order by st.name)
                             from standort st where st.organisation_id = v_org and st.aktiv))
           order by o.name)
      from partnerschaft p
      join organisation o on o.id = case when p.org_a = v_org then p.org_b else p.org_a end
     where v_org in (p.org_a, p.org_b) and p.beendet_am is null), '[]'::jsonb);
end $$;

create or replace function partner_beenden(p_org bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := akt_org();
begin
  if exists (select 1 from leihe where status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')
               and ((eigentuemer_org = v_org and entleiher_org = p_org) or (eigentuemer_org = p_org and entleiher_org = v_org))) then
    raise exception 'Es laufen noch Leihen mit diesem Partner – erst alle Räder zurückgeben';
  end if;
  update partnerschaft set beendet_am = now(), beendet_von = ich_id()
   where org_a = least(v_org, p_org) and org_b = greatest(v_org, p_org) and beendet_am is null;
  if not found then raise exception 'Keine Partnerschaft mit dieser Organisation'; end if;
end $$;

-- Räder an einen Partner verleihen (Werkstatt-Manager, Trainer/Mechaniker). Kein Weiterverleihen:
-- nur Räder des eigenen Standorts. Der Fahrer geht mit (Zuordnung bleibt beim Eigentümer).
create or replace function leihe_anbieten(p_partner bigint, p_raeder text[], p_wunsch date default null, p_notiz text default null)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_org bigint := akt_org();
  v_id  bigint;
  v_x   text;
begin
  if not ist_partner(p_partner) then raise exception 'Keine Partnerschaft mit dieser Organisation'; end if;
  if coalesce(cardinality(p_raeder), 0) = 0 then raise exception 'Bitte mindestens ein Rad wählen'; end if;
  select string_agg(x, ', ') into v_x from unnest(p_raeder) x
   where not exists (select 1 from rad r where r.id = x and r.standort_id = v_st and r.aktiv);
  if v_x is not null then raise exception 'Unbekanntes oder inaktives Rad: %', v_x; end if;
  select string_agg(t.rad_id, ', ') into v_x from leihe_teil t join leihe l on l.id = t.leihe_id
   where t.rad_id = any (p_raeder) and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet');
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  if p_wunsch is not null and p_wunsch < (now() at time zone 'Europe/Berlin')::date then
    raise exception 'Das Rückgabedatum liegt in der Vergangenheit';
  end if;
  insert into leihe (eigentuemer_org, entleiher_org, fahrer_sportler_id, wunsch_rueckgabe, notiz, angelegt_von)
  values (v_org, p_partner,
          case when cardinality(p_raeder) = 1 then (select sportler_id from zuordnung where rad_id = p_raeder[1] and gueltig_bis is null) end,
          p_wunsch, nullif(trim(coalesce(p_notiz, '')), ''), ich_id())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select v_id, x from unnest(p_raeder) x;
  return v_id;
end $$;

-- Entleiher: Angebot annehmen (mit Standort) oder ablehnen (Werkstatt-Manager)
create or replace function leihe_entscheiden(p_leihe bigint, p_annehmen boolean, p_standort bigint default null) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := akt_org();
  v_ziel bigint := coalesce(p_standort, v_st);
begin
  if not exists (select 1 from leihe where id = p_leihe and entleiher_org = v_org and status = 'angeboten') then
    raise exception 'Kein offenes Leihangebot';
  end if;
  if p_annehmen then
    if not exists (select 1 from standort where id = v_ziel and organisation_id = v_org and aktiv) then raise exception 'Unbekannter Standort'; end if;
    update leihe set status = 'verliehen', verliehen_am = now(), entleiher_standort_id = v_ziel where id = p_leihe;
  else
    update leihe set status = 'abgelehnt' where id = p_leihe;
  end if;
end $$;

-- Eigentümer: Angebot zurückziehen, solange es nicht angenommen ist
create or replace function leihe_zurueckziehen(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
begin
  update leihe set status = 'zurueckgezogen' where id = p_leihe and eigentuemer_org = akt_org() and status = 'angeboten';
  if not found then raise exception 'Kein offenes Leihangebot'; end if;
end $$;

-- Entleiher meldet die Rückgabe (Werkstatt-Manager)
create or replace function rueckgabe_melden(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'rueckgabe_gemeldet', rueckgabe_gemeldet_am = now()
   where id = p_leihe and entleiher_org = akt_org() and status = 'verliehen';
  if not found then raise exception 'Keine laufende Leihe'; end if;
end $$;

-- Eigentümer bestätigt den Empfang bzw. holt das Rad direkt zurück (Werkstatt-Manager)
create or replace function rueckgabe_bestaetigen(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'zurueck', zurueck_am = now()
   where id = p_leihe and eigentuemer_org = akt_org() and status in ('verliehen', 'rueckgabe_gemeldet');
  if not found then raise exception 'Keine laufende Leihe'; end if;
  update fahrerwechsel set status = 'abgelehnt', entschieden_von = ich_id(), entschieden_am = now()
   where leihe_id = p_leihe and status = 'offen';
end $$;

-- Entleiher fragt einen Fahrerwechsel an; der Eigentümer entscheidet (Werkstatt-Manager)
create or replace function fahrerwechsel_anfragen(p_leihe bigint, p_rad text, p_notiz text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
begin
  if nullif(trim(coalesce(p_notiz, '')), '') is null then raise exception 'Bitte schreiben, wer das Rad fahren soll'; end if;
  if not exists (select 1 from leihe l join leihe_teil t on t.leihe_id = l.id
                  where l.id = p_leihe and l.entleiher_org = akt_org() and l.status = 'verliehen' and t.rad_id = p_rad) then
    raise exception 'Keine laufende Leihe für dieses Rad';
  end if;
  if exists (select 1 from fahrerwechsel where leihe_id = p_leihe and rad_id = p_rad and status = 'offen') then
    raise exception 'Für dieses Rad ist schon eine Anfrage offen';
  end if;
  insert into fahrerwechsel (leihe_id, rad_id, notiz, angefragt_von) values (p_leihe, p_rad, left(trim(p_notiz), 500), ich_id());
end $$;

create or replace function fahrerwechsel_entscheiden(p_id bigint, p_ja boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update fahrerwechsel f set status = case when p_ja then 'genehmigt' else 'abgelehnt' end, entschieden_von = ich_id(), entschieden_am = now()
    from leihe l
   where f.id = p_id and l.id = f.leihe_id and l.eigentuemer_org = akt_org() and f.status = 'offen';
  if not found then raise exception 'Keine offene Anfrage'; end if;
end $$;

-- Alle Leihen der Organisation (laufend + die letzten abgeschlossenen), aus eigener Sicht
create or replace function leihen() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_org bigint := akt_org();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', l.id, 'status', l.status, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end,
             'partner_id', p.id, 'partner', p.name, 'kuerzel', p.kuerzel,
             'standort', (select name from standort where id = l.entleiher_standort_id),
             'wunsch_rueckgabe', l.wunsch_rueckgabe, 'notiz', l.notiz, 'angelegt', l.angelegt, 'verliehen_am', l.verliehen_am,
             'rueckgabe_gemeldet_am', l.rueckgabe_gemeldet_am, 'zurueck_am', l.zurueck_am,
             'raeder', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'bezeichnung', r.bezeichnung, 'typ', r.typ, 'fahrer', s.name)
                                                  order by r.id), '[]'::jsonb)
                          from leihe_teil t join rad r on r.id = t.rad_id
                          left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
                          left join sportler s on s.id = z.sportler_id
                         where t.leihe_id = l.id and not t.eigenes_teil),
             -- Eigentümer sieht die Tickets des Entleihers an seinen Rädern im Hintergrund
             'tickets', case when l.eigentuemer_org = v_org and l.status in ('verliehen', 'rueckgabe_gemeldet') then (
                          select coalesce(jsonb_agg(jsonb_build_object('id', tk.id, 'rad_id', tk.rad_id, 'problem', tk.problem,
                                                                       'status', tk.status, 'angelegt', tk.angelegt) order by tk.id), '[]'::jsonb)
                            from ticket tk join leihe_teil t on t.rad_id = tk.rad_id and t.leihe_id = l.id
                           where tk.standort_id = l.entleiher_standort_id and tk.status in ('offen', 'angenommen')) else '[]'::jsonb end,
             'fahrerwechsel', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'rad_id', f.rad_id, 'notiz', f.notiz,
                                                                            'angefragt_am', f.angefragt_am) order by f.id), '[]'::jsonb)
                                 from fahrerwechsel f where f.leihe_id = l.id and f.status = 'offen'))
           order by (l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')) desc, l.id desc)
      from (select * from leihe
             where v_org in (eigentuemer_org, entleiher_org)
               and (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet') or coalesce(zurueck_am, angelegt) > now() - interval '90 days')
               and not (entleiher_org = v_org and status in ('zurueckgezogen'))
             order by id desc limit 100) l
      join organisation p on p.id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end), '[]'::jsonb);
end $$;

-- Kostenträger, der selbst Organisation in der App ist: seine Räder gehen an den
-- Partner über und stehen als Leihe weiter hier (Werkstatt-Manager).
create or replace function kt_partner_verbinden(p_kt bigint, p_partner bigint) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st    bigint := recht_manager();
  v_org   bigint := akt_org();
  v_ziel  bigint := (select min(id) from standort where organisation_id = p_partner and aktiv);
  v_raed  text[];
  v_id    bigint;
begin
  if not ist_partner(p_partner) then raise exception 'Erst mit der Organisation als Partner verbinden'; end if;
  if v_ziel is null then raise exception 'Die Partner-Organisation hat keinen Standort'; end if;
  if not exists (select 1 from sportler where id = p_kt and standort_id = v_st and art = 'kostentraeger') then
    raise exception 'Unbekannter Kostenträger';
  end if;
  select array_agg(r.id order by r.id) into v_raed from rad r
   where r.eigentuemer_id = p_kt and r.standort_id = v_st and r.aktiv
     and not exists (select 1 from leihe_teil t join leihe l on l.id = t.leihe_id
                      where t.rad_id = r.id and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet'));
  if v_raed is null then raise exception 'Dieser Kostenträger hat keine Räder hier'; end if;
  update rad set standort_id = v_ziel, organisation_id = p_partner, eigentuemer_id = null where id = any (v_raed);
  insert into leihe (eigentuemer_org, entleiher_org, entleiher_standort_id, status, notiz, angelegt_von, verliehen_am)
  values (p_partner, v_org, v_st, 'verliehen', 'Übernommen vom Kostenträger ' || (select name from sportler where id = p_kt), ich_id(), now())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select v_id, x from unnest(v_raed) x;
  return cardinality(v_raed);
end $$;

-- Tickets an geliehenen Rädern (Werkstatt des Entleihers)
create or replace function ticket_anlegen(
  p_rad text, p_problem text, p_fahrbereit boolean,
  p_soll_fertig date default null, p_naechstmoeglich boolean default false,
  p_anlass text default null, p_arbeitsort text default 'Werkstatt',
  p_positionen jsonb default '[]'::jsonb, p_bearbeiter text default null,
  p_client_id uuid default null, p_stueck text default null, p_stuecke text[] default null,
  p_zuweisen text default null, p_aufwand text default null
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st       bigint;
  v_rolle    text;
  v_id       bigint;
  v_rad      text := nullif(trim(coalesce(p_rad, '')), '');
  v_fahrer   bigint;
  v_kt       bigint;
  v_pos      jsonb;
  v_stuecke  text[];
  v_fehlt    text;
  v_raeder   text[];
  v_wer      text;
  v_aufwand  text;
  v_fest     boolean;
  v_voll     text;
  v_frueh    date := (now() at time zone 'Europe/Berlin')::date + 2;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  v_st := akt_standort();
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  -- Werkstatt-Rolle geht vor; sonst nur als Sportler (eigene Räder und fest zugeordnetes Material)
  v_rolle := case when rolle_in('admin', 'manager', 'trainer') then 'werkstatt'
                  when mein_sportler() is not null then 'sportler' end;
  if v_rolle is null then raise exception 'Keine Berechtigung'; end if;
  p_bearbeiter := ich_name();

  if p_client_id is not null then
    select id into v_id from ticket where client_id = p_client_id;
    if found then return v_id; end if;
  end if;

  if coalesce(trim(p_problem), '') = '' then raise exception 'Problem fehlt'; end if;

  -- Einzelstücke: beide Angaben zusammen, ohne Leere und Doppelte, Reihenfolge bleibt
  select coalesce(array_agg(n order by i), '{}') into v_stuecke
    from (select n, min(i) as i
            from unnest(coalesce(p_stuecke, '{}') || array[p_stueck]) with ordinality as x(n, i)
           where nullif(trim(n), '') is not null
           group by n) y;

  select string_agg(n, ', ') into v_fehlt
    from unnest(v_stuecke) as n where not exists (select 1 from stueck where nummer = n and standort_id = v_st);
  if v_fehlt is not null then raise exception 'Unbekanntes Ausrüstungsteil: %', v_fehlt; end if;

  -- Sportler meldet für eigenes Material (ab 21.6.0): alle Teile fest ihm zugeordnet
  v_fest := v_rolle = 'sportler' and cardinality(v_stuecke) > 0
            and not exists (select 1 from stueck where nummer = any (v_stuecke) and sportler_id is distinct from mein_sportler());

  -- Ohne Rad: stecken die Teile an genau einem Rad, gilt das Ticket für dieses Rad
  -- (nicht bei eigenem Material eines Sportlers: dann gilt es für die Teile)
  if v_rad is null and cardinality(v_stuecke) > 0 and not v_fest then
    select array_agg(distinct rad_id) into v_raeder from stueck where nummer = any (v_stuecke) and rad_id is not null;
    if cardinality(v_raeder) = 1 then v_rad := v_raeder[1]; end if;
  end if;
  -- Ohne Rad und ohne Einzelstück: allgemeines Ticket (z. B. Werkstatt aufräumen), nicht für Sportler

  if v_rolle = 'sportler' then
    p_positionen := '[]'::jsonb;
    p_arbeitsort := 'Werkstatt';
    p_naechstmoeglich := false;
    -- Wunschtermin (ab 21.13.0): Pflicht, frühestens übermorgen
    if p_soll_fertig is null then raise exception 'Bitte angeben, bis wann du es brauchst'; end if;
    if p_soll_fertig < v_frueh then
      raise exception 'Frühestens bis übermorgen (%) – für Dringendes bitte die Werkstatt direkt ansprechen', to_char(v_frueh, 'DD.MM.');
    end if;
    if v_rad is null and v_fest then
      -- Eigenes Material: nur solange pro Teil weniger als 3 Tickets offen sind (ab 21.13.0; vorher 1)
      perform pg_advisory_xact_lock(hashtext('ticket_sportler_' || mein_sportler()));
      select string_agg(n, ', ' order by n) into v_voll
        from unnest(v_stuecke) as n
       where (select count(*) from ticket t join ticket_stueck ts on ts.ticket_id = t.id
               where ts.nummer = n and t.status in ('offen', 'angenommen')) >= 3;
      if v_voll is not null then
        raise exception 'Für % sind schon 3 Tickets offen – weitere bitte direkt mit der Werkstatt', v_voll;
      end if;
    else
      if v_rad is null or not mein_rad(v_rad) then raise exception 'Tickets nur für die eigenen Räder und das eigene Material'; end if;
      if exists (select 1 from stueck where nummer = any (v_stuecke) and rad_id is distinct from v_rad) then
        raise exception 'Nur Teile, die an deinem Rad sind';
      end if;
      -- Sportler: nur solange am Rad weniger als 3 Tickets offen sind (ab 21.13.0; vorher 1)
      perform pg_advisory_xact_lock(hashtext('ticket_rad_' || v_rad));
      if (select count(*) from ticket where rad_id = v_rad and status in ('offen', 'angenommen')) >= 3 then
        raise exception 'Für dieses Rad sind schon 3 Tickets offen – weitere bitte direkt mit der Werkstatt';
      end if;
    end if;
  elsif v_rad is not null then
    -- Werkstatt: insgesamt höchstens 5 offene Tickets je Rad (ab 21.13.0)
    perform pg_advisory_xact_lock(hashtext('ticket_rad_' || v_rad));
    if (select count(*) from ticket where rad_id = v_rad and status in ('offen', 'angenommen')) >= 5 then
      raise exception 'Für dieses Rad sind schon 5 Tickets offen – erst eins abschließen oder ergänzen';
    end if;
  end if;

  p_arbeitsort := coalesce(nullif(trim(p_arbeitsort), ''), 'Werkstatt');
  perform ort_pruefen(v_st, p_arbeitsort);

  -- Gleich jemandem zuweisen (nur Werkstatt-Rolle, nur an Manager/Trainer hier)
  if v_rolle = 'werkstatt' and nullif(trim(coalesce(p_zuweisen, '')), '') is not null then
    select k.name into v_wer
      from konto k
     where k.aktiv and lower(trim(k.name)) = lower(trim(p_zuweisen))
       and exists (select 1 from konto_rolle r where r.konto_id = k.id and r.standort_id = v_st
                                               and r.rolle in ('manager', 'trainer'))
     order by k.id limit 1;
    if v_wer is null then raise exception 'Zuweisen geht nur an Werkstatt-Personen dieses Standorts: %', p_zuweisen; end if;
    v_aufwand := coalesce(nullif(trim(coalesce(p_aufwand, '')), ''), 'klein');
    if v_aufwand not in ('klein', 'mittel', 'groß') then raise exception 'Unbekannter Aufwand: %', p_aufwand; end if;
  end if;

  if v_rad is not null then
    select sportler_id into v_fahrer from zuordnung where rad_id = v_rad and gueltig_bis is null;
    -- Kostenträger: Eigentümer des Rads; „Fahrer selbst“ = wer es gerade fährt (ab 21.3.0)
    select case when eigentuemer_fahrer then v_fahrer else eigentuemer_id end into v_kt
      from rad where id = v_rad and (standort_id = v_st or (v_rolle = 'werkstatt' and rad_hier_geliehen(id)));
    if not found then raise exception 'Unbekanntes Rad: %', v_rad; end if;
    -- Geliehenes Rad (ab 22.3.0): Fahrer und Kostenträger gehören zum Eigentümer, das Ticket bleibt hier
    if rad_hier_geliehen(v_rad) then v_fahrer := null; v_kt := null; end if;
  elsif cardinality(v_stuecke) > 0 then
    -- Nur Einzelstücke, alle fest bei einem Sportler (ab 21.6.0): er ist der Fahrer des Tickets
    select min(sportler_id) into v_fahrer from stueck where nummer = any (v_stuecke)
    having count(distinct sportler_id) = 1 and count(*) = count(sportler_id);
  end if;

  insert into ticket (rad_id, fahrer_id, problem, fahrbereit, soll_fertig, naechstmoeglich,
                      anlass, kostentraeger_id, arbeitsort, angelegt_von, client_id, standort_id,
                      status, uebernommen_von, aufwand, bestaetigt_am, bestaetigt_von)
  values (v_rad, v_fahrer, trim(p_problem), coalesce(p_fahrbereit, true), p_soll_fertig, coalesce(p_naechstmoeglich, false),
          nullif(trim(p_anlass), ''), v_kt, p_arbeitsort, p_bearbeiter, p_client_id, v_st,
          case when v_wer is null then 'offen' else 'angenommen' end, v_wer, coalesce(v_aufwand, 'klein'),
          case when v_rolle = 'werkstatt' then now() end, case when v_rolle = 'werkstatt' then p_bearbeiter end)
  on conflict (client_id) do nothing
  returning id into v_id;

  -- Gleichzeitig angekommen: das andere hat gewonnen, dessen Ticket gilt.
  if v_id is null then
    select id into v_id from ticket where client_id = p_client_id;
    return v_id;
  end if;

  insert into ticket_stueck (ticket_id, nummer) select v_id, n from unnest(v_stuecke) as n;

  -- Schritte: {"code":"A-104","menge":1} oder {"titel":"Laufrad zentrieren","dauer_min":20}
  for v_pos in select * from jsonb_array_elements(coalesce(p_positionen, '[]'::jsonb)) loop
    if nullif(v_pos ->> 'code', '') is not null
       and not exists (select 1 from artikel where code = v_pos ->> 'code' and standort_id = v_st) then
      raise exception 'Unbekannter Artikel: %', v_pos ->> 'code';
    end if;
    insert into ticket_position (ticket_id, code, titel, menge, dauer_min)
    values (v_id, nullif(v_pos ->> 'code', ''), nullif(trim(v_pos ->> 'titel'), ''),
            coalesce((v_pos ->> 'menge')::numeric, 1), (v_pos ->> 'dauer_min')::integer);
  end loop;

  -- Einzelstücke mit Ticket müssen geprüft werden: „frei“ wird zu „zu prüfen“
  -- („defekt“ bleibt „defekt“).
  update stueck set zustand = 'zu prüfen' where nummer = any (v_stuecke) and zustand = 'frei';

  return v_id;
end $$;

-- Übergabe festhalten, jetzt auch zu einer Leihe (Ausgabe an den Partner bzw. Rücknahme)
drop function uebergabe_anlegen(text, text, text, text, text, text[]);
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
  if array_length(p_teile, 1) > 0 then
    v_txt := concat_ws(E'\n', v_txt, case p_art when 'ausgabe' then 'Mitgegeben: ' else 'Zurückbekommen: ' end || (
      select string_agg(s.nummer || ' ' || s.typ || coalesce(' · ' || s.marke, ''), ', ' order by s.nummer)
        from stueck s where s.nummer = any (p_teile) and s.standort_id = v_st));
  end if;
  if length(v_txt) > 2000 then raise exception 'Notiz zu lang (höchstens 2000 Zeichen)'; end if;
  insert into uebergabe (organisation_id, standort_id, art, rad_id, stueck_nummer, leihe_id, sportler_id, zustand, notiz, konto_id)
  values (v_org, v_st, p_art, p_rad, p_stueck, p_leihe, v_sp, p_zustand, v_txt, ich_id())
  returning id into v_id;
  return v_id;
end $$;

-- Protokolle: der Entleiher sieht die Protokolle seiner Leihen mit
create or replace function uebergaben(p_rad text, p_stueck text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_ok  boolean := speicher_bereit();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', u.id, 'art', u.art, 'zeit', u.zeit, 'zustand', u.zustand, 'notiz', u.notiz, 'leihe_id', u.leihe_id,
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
               and ((p_rad is not null and x.rad_id = p_rad) or (p_stueck is not null and x.stueck_nummer = p_stueck))
             order by x.zeit desc limit 20) u
      left join sportler s on s.id = u.sportler_id
      left join konto k on k.id = u.konto_id), '[]'::jsonb);
end $$;

-- Fotos: Entleiher sieht die Fotos geliehener Räder (nur lesen)
create or replace function medium_ziel(p_ziel text, p_id text, p_schreiben boolean) returns bigint
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := akt_standort();
  v_org  bigint;
  v_ich  bigint := mein_sportler();
  v_team boolean := rolle_in('admin', 'manager', 'trainer');
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null then raise exception 'Kein Zugriff auf diesen Standort'; end if;
  if p_schreiben and not v_team then raise exception 'Keine Berechtigung'; end if;
  if p_ziel = 'rad' then
    select st.organisation_id into v_org from rad r join standort st on st.id = r.standort_id
     where r.id = p_id
       and ((r.standort_id = v_st
             and (v_team or rolle_in('geschaeftsstelle')
                  or (v_ich is not null and (r.eigentuemer_id = v_ich or exists (
                        select 1 from zuordnung z where z.rad_id = r.id and z.gueltig_bis is null and z.sportler_id = v_ich)))))
            or (not p_schreiben and (v_team or rolle_in('geschaeftsstelle')) and rad_hier_geliehen(r.id)));
  elsif p_ziel = 'stueck' then
    select st.organisation_id into v_org from stueck s join standort st on st.id = s.standort_id
     where s.nummer = p_id and s.standort_id = v_st
       and (v_team or rolle_in('geschaeftsstelle')
            or (v_ich is not null and (s.sportler_id = v_ich or exists (
                  select 1 from zuordnung z where z.rad_id = s.rad_id and z.gueltig_bis is null and z.sportler_id = v_ich))));
  elsif p_ziel = 'uebergabe' then
    if not (v_team or rolle_in('geschaeftsstelle')) then raise exception 'Keine Berechtigung'; end if;
    select u.organisation_id into v_org from uebergabe u where u.id = p_id::bigint and u.standort_id = v_st;
  else
    raise exception 'Unbekanntes Ziel';
  end if;
  if v_org is null then raise exception 'Nicht gefunden oder keine Berechtigung'; end if;
  return v_org;
end $$;

-- Glocke: zusätzlich neue Partner, angenommene Leihen, zurückgegebene Räder,
-- Wunsch-Rückgabe in den nächsten 7 Tagen (Erinnerung an beide Seiten)
create or replace function glocke() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'zeit' desc) from (
    select jsonb_build_object('zeit', p.zeit, 'art', 'beitritt', 'name', p.nachher ->> 'name', 'link', p.nachher ->> 'link',
                              'neu', coalesce((p.nachher ->> 'neu')::boolean, false), 'sportler_id', p.objekt::bigint) as x
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'beitritt' and zeit > now() - interval '30 days'
             order by zeit desc limit 30) p
    union all
    select jsonb_build_object('zeit', p.seit, 'art', 'partner', 'name', o.name)
      from partnerschaft p join organisation o on o.id = case when p.org_a = v_org then p.org_b else p.org_a end
     where v_org in (p.org_a, p.org_b) and p.beendet_am is null and p.seit > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', l.verliehen_am, 'art', 'leihe_angenommen', 'name', o.name,
                              'anzahl', (select count(*) from leihe_teil t where t.leihe_id = l.id and not t.eigenes_teil))
      from leihe l join organisation o on o.id = l.entleiher_org
     where l.eigentuemer_org = v_org and l.verliehen_am > now() - interval '30 days' and l.status <> 'angeboten'
    union all
    select jsonb_build_object('zeit', l.zurueck_am, 'art', 'leihe_zurueck', 'name', o.name)
      from leihe l join organisation o on o.id = l.eigentuemer_org
     where l.entleiher_org = v_org and l.zurueck_am > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', (l.wunsch_rueckgabe - 7)::timestamptz, 'art', 'leihe_bald', 'name',
                              (select name from organisation where id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end),
                              'datum', l.wunsch_rueckgabe, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end)
      from leihe l
     where v_org in (l.eigentuemer_org, l.entleiher_org) and l.status in ('verliehen', 'rueckgabe_gemeldet')
       and l.wunsch_rueckgabe between (now() at time zone 'Europe/Berlin')::date and (now() at time zone 'Europe/Berlin')::date + 7
  ) y), '[]'::jsonb);
end $$;

grant execute on function rad_hier_geliehen(text), rad_leihe(text), ist_partner(bigint) to anonymous;
grant execute on function partner_verbinden(text), partner_liste(), partner_beenden(bigint),
  leihe_anbieten(bigint, text[], date, text), leihe_entscheiden(bigint, boolean, bigint), leihe_zurueckziehen(bigint),
  rueckgabe_melden(bigint), rueckgabe_bestaetigen(bigint), fahrerwechsel_anfragen(bigint, text, text),
  fahrerwechsel_entscheiden(bigint, boolean), leihen(), kt_partner_verbinden(bigint, bigint),
  uebergabe_anlegen(text, text, text, text, text, text[], bigint) to anonymous;

-- ---------------------------------------------------------------------
-- 14. Neue Werkstätten melden sich selbst an (ab 22.4.0)
-- ---------------------------------------------------------------------
-- Probebetrieb: 30 Tage voller Zugriff, danach nur lesen, bis der
-- Gesamt-Admin freigibt. Gesperrt: ebenfalls nur lesen. Gelöscht wird nichts.
create or replace function org_nur_lesen(p_org bigint) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select o.status = 'gesperrt' or (o.status = 'probe' and o.angelegt < now() - interval '30 days')
                     from organisation o where o.id = p_org), false);
$$;

-- Schreibsperre für Werkstätten, die nur lesen dürfen: greift bei jeder
-- Änderung aus der App (Anfrage mit Sitzung und Standort), egal über welche
-- Funktion oder Tabelle. Hintergrundläufe ohne Sitzung sind nicht betroffen.
create or replace function nur_lesen_pruefen() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is not null and org_nur_lesen(akt_org()) then
    raise exception 'Eure Werkstatt ist noch nicht freigegeben – bis dahin könnt ihr nur lesen.';
  end if;
  return null;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['lagerort', 'sportler', 'kategorie', 'tag', 'artikel', 'rad', 'zuordnung', 'stueck', 'artikel_tag',
                           'stueck_tag', 'sitzposition', 'radtyp', 'tag_gruppe', 'merkmal', 'merkmal_wert', 'merkmal_ziel',
                           'merkmal_pflicht', 'ausblendung', 'ticket', 'ticket_stueck', 'ticket_position', 'rechnung', 'buchung',
                           'koffer_soll', 'termin', 'zaehlung', 'inventur_lauf', 'bestellung', 'einladungslink', 'partnerschaft',
                           'leihe', 'leihe_teil', 'fahrerwechsel', 'uebergabe', 'medium'] loop
    execute format('create trigger %I before insert or update or delete on %I for each statement execute function nur_lesen_pruefen()',
                   t || '_nur_lesen', t);
  end loop;
end $$;

-- Freies Standort-Kürzel (intern, 2–3 Buchstaben) aus dem Organisations-Kürzel
create or replace function standort_kuerzel_frei(p_wunsch text) returns text
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_b  text := regexp_replace(upper(coalesce(p_wunsch, '')), '[^A-Z]', '', 'g');
  v_k  text;
  i    integer;
begin
  if length(v_b) >= 2 then
    v_k := left(v_b, 3);
    if not exists (select 1 from standort where kuerzel = v_k) then return v_k; end if;
    v_k := left(v_b, 2);
    if not exists (select 1 from standort where kuerzel = v_k) then return v_k; end if;
  end if;
  for i in 1 .. 200 loop
    v_k := chr(65 + floor(random() * 26)::int) || chr(65 + floor(random() * 26)::int) || chr(65 + floor(random() * 26)::int);
    if not exists (select 1 from standort where kuerzel = v_k) then return v_k; end if;
  end loop;
  raise exception 'Kein freies Kürzel gefunden';
end $$;

-- Neue Werkstatt anmelden: Nachweis der E-Mail (Code von Neon Auth), dann
-- Organisation (Probebetrieb), ein Standort und das Konto als Organisations-Manager.
-- Gibt eine Sitzung zurück wie anmelden_email.
create or replace function werkstatt_registrieren(p_auth text, p_org text, p_kuerzel text, p_name text,
                                                  p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_org   text := regexp_replace(trim(coalesce(p_org, '')), '\s+', ' ', 'g');
  v_kz    text := upper(trim(coalesce(p_kuerzel, '')));
  v_name  text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_n     jsonb;
  v_mail  text;
  v_oid   bigint;
  v_st    bigint;
  v_stn   text;
  k       konto;
  v_s     jsonb;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  if v_org = '' or length(v_org) > 80 then return jsonb_build_object('ok', false, 'fehler', 'Bitte den Namen der Werkstatt bzw. des Vereins eingeben (höchstens 80 Zeichen).'); end if;
  if v_kz !~ '^[A-Z0-9]{2,4}$' then return jsonb_build_object('ok', false, 'fehler', 'Kürzel: 2–4 Buchstaben oder Ziffern, z. B. RSV.'); end if;
  if exists (select 1 from organisation where kuerzel = v_kz) then return jsonb_build_object('ok', false, 'fehler', 'Das Kürzel ' || v_kz || ' ist schon vergeben – bitte ein anderes wählen.'); end if;
  if exists (select 1 from organisation where lower(name) = lower(v_org)) then
    return jsonb_build_object('ok', false, 'fehler', 'Eine Werkstatt mit diesem Namen gibt es schon. Bitte dort um eine Einladung bitten.');
  end if;
  -- Schutz vor massenhaften Anmeldungen
  if (select count(*) from organisation where status = 'probe' and angelegt > now() - interval '1 day') >= 5 then
    return jsonb_build_object('ok', false, 'fehler', 'Heute haben sich schon viele Werkstätten angemeldet – bitte morgen noch einmal versuchen.');
  end if;
  v_n := email_nachweis(p_auth);
  if v_n is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  v_mail := v_n ->> 'email';
  select * into k from konto where email = v_mail;
  if k.id is not null and (not k.aktiv or k.gesamt_admin) then
    return jsonb_build_object('ok', false, 'fehler', 'Mit dieser E-Mail geht das nicht – bitte eine andere verwenden.');
  end if;
  if k.id is null and (v_name !~ '\S+\s+\S+' or length(v_name) > 60) then
    return jsonb_build_object('ok', false, 'fehler', 'Bitte Vor- und Nachnamen eingeben.');
  end if;
  if k.id is not null and (select count(*) from mitglied where konto_id = k.id and org_manager
                             and organisation_id in (select id from organisation where status = 'probe')) >= 1 then
    return jsonb_build_object('ok', false, 'fehler', 'Du hast schon eine Werkstatt im Probebetrieb angemeldet.');
  end if;

  insert into organisation (name, kuerzel, kontakt_name, kontakt_mail, status)
  values (v_org, v_kz, coalesce(nullif(v_name, ''), k.name), v_mail, 'probe') returning id into v_oid;
  v_stn := v_org;
  if exists (select 1 from standort where lower(name) = lower(v_stn)) then v_stn := left(v_org, 70) || ' (' || v_kz || ')'; end if;
  insert into standort (name, kuerzel, organisation_id) values (v_stn, standort_kuerzel_frei(v_kz), v_oid) returning id into v_st;
  perform standard_kategorien(v_st);
  perform standard_lagerorte(v_st);
  perform disziplin_abgleich(v_st);

  if k.id is null then
    insert into konto (name, email, email_bestaetigt_am, auth_user_id)
    values (v_name, v_mail, now(), v_n ->> 'auth_user_id') returning * into k;
  else
    update konto set email_bestaetigt_am = coalesce(email_bestaetigt_am, now()), auth_user_id = v_n ->> 'auth_user_id' where id = k.id;
  end if;
  insert into konto_rolle (konto_id, standort_id, rolle) values (k.id, v_st, 'manager') on conflict do nothing;
  update mitglied set org_manager = true where konto_id = k.id and organisation_id = v_oid;

  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, nachher, stufe)
  values (k.id, k.name, 'manager', v_oid, v_st, 'organisation', v_oid::text, 'anlegen',
          jsonb_build_object('name', v_org, 'kuerzel', v_kz, 'kontakt_mail', v_mail, 'selbst', true), 'lang');

  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  return jsonb_build_object('ok', true, 'standort_id', v_st, 'standort', v_stn) || v_s || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Gesamt-Admin: alle Organisationen mit Status, ohne deren Daten
create or replace function orgs_verwaltung() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', o.id, 'name', o.name, 'kuerzel', o.kuerzel, 'status', o.status, 'angelegt', o.angelegt,
             'freigabe_am', o.freigabe_am, 'kontakt_name', o.kontakt_name, 'kontakt_mail', o.kontakt_mail,
             'nur_lesen', org_nur_lesen(o.id),
             'standorte', (select coalesce(jsonb_agg(st.name order by st.name), '[]'::jsonb) from standort st where st.organisation_id = o.id and st.aktiv),
             'konten', (select count(*) from mitglied m join konto k on k.id = m.konto_id where m.organisation_id = o.id and k.aktiv),
             'raeder', (select count(*) from rad r join standort st on st.id = r.standort_id where st.organisation_id = o.id and r.aktiv),
             'tickets_30', (select count(*) from ticket t join standort st on st.id = t.standort_id
                             where st.organisation_id = o.id and t.angelegt > now() - interval '30 days'),
             'zuletzt', (select max(k.zuletzt) from mitglied m join konto k on k.id = m.konto_id where m.organisation_id = o.id))
           order by array_position(array['probe', 'gesperrt', 'aktiv'], o.status), o.angelegt desc)
      from organisation o), '[]'::jsonb);
end $$;

-- Gesamt-Admin: Organisation freigeben, sperren oder zurück in den Probebetrieb
create or replace function org_status_setzen(p_org bigint, p_status text) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then raise exception 'Nur für den Gesamt-Admin'; end if;
  if p_status not in ('aktiv', 'gesperrt', 'probe') then raise exception 'Unbekannter Status'; end if;
  update organisation set status = p_status,
                          freigabe_am = case when p_status = 'aktiv' then now() else freigabe_am end,
                          angelegt = case when p_status = 'probe' then now() else angelegt end
   where id = p_org;
  if not found then raise exception 'Unbekannte Organisation'; end if;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, tabelle, objekt, aktion, nachher, stufe)
  values (ich_id(), ich_name(), 'admin', p_org, 'organisation', p_org::text, 'aendern', jsonb_build_object('status', p_status), 'lang');
end $$;

-- Was die App über ein Konto wissen muss (ab 22.4.0 mit Status der Organisation)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           -- Gesamt-Admin: Werkstätten im Probebetrieb (alle bzw. bald nur lesen)
           'orgs_offen', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe') end,
           'orgs_eilig', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe' and angelegt < now() - interval '23 days') end,
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'organisation_id', st.organisation_id, 'organisation', o.name,
                                                 'org_status', o.status, 'nur_lesen', org_nur_lesen(o.id),
                                                 'probe_bis', case when o.status = 'probe' then o.angelegt + interval '30 days' end,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by o.name, st.name)
               from standort st
               join organisation o on o.id = st.organisation_id
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

revoke execute on function nur_lesen_pruefen(), standort_kuerzel_frei(text) from public, anonymous;
grant execute on function werkstatt_registrieren(text, text, text, text, text, boolean),
  orgs_verwaltung(), org_status_setzen(bigint, text) to anonymous;

-- ---------------------------------------------------------------------
-- 15. Rechenzeit und Spendenhinweis (ab 22.5.0)
-- ---------------------------------------------------------------------
-- Der Morgenlauf (tools/push-morgen.js) holt einmal am Tag den Verbrauch des
-- Neon-Projekts über die Neon-API und trägt ihn hier ein. Gespeichert als
-- JSON in app_geheimnis (Name 'verbrauch'), die App liest ihn nur über
-- verbrauch() bzw. konto_info().
create or replace function verbrauch_faellig() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select (wert::jsonb ->> 'gemessen')::timestamptz < now() - interval '20 hours'
                     from app_geheimnis where name = 'verbrauch'), true);
$$;

-- p: {compute_s, active_s, transfer_bytes, periode_start, periode_ende, limit_cu_h}
create or replace function verbrauch_eintragen(p jsonb) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into app_geheimnis (name, wert)
  values ('verbrauch', (p || jsonb_build_object('gemessen', now(), 'db_bytes', pg_database_size(current_database())))::text)
  on conflict (name) do update set wert = excluded.wert;
$$;

-- Ausgewerteter Stand: Prozent der Monats-Rechenzeit, Hochrechnung aufs
-- Monatsende (ab 20 % des Monats), Hinweis ab 60 % (Stand oder Hochrechnung).
create or replace function verbrauch_stand() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v      jsonb := (select wert::jsonb from app_geheimnis where name = 'verbrauch');
  v_h    numeric;
  v_lim  numeric;
  v_anf  timestamptz;
  v_end  timestamptz;
  v_gem  timestamptz;
  v_ant  numeric;
  v_p    numeric;
  v_hr   numeric;
begin
  if v is null then return null; end if;
  v_h   := coalesce((v ->> 'compute_s')::numeric, 0) / 3600;
  v_lim := coalesce(nullif((v ->> 'limit_cu_h')::numeric, 0), 100);
  v_anf := (v ->> 'periode_start')::timestamptz;
  v_end := (v ->> 'periode_ende')::timestamptz;
  v_gem := (v ->> 'gemessen')::timestamptz;
  v_p   := round(v_h / v_lim * 100, 1);
  if v_anf is not null and v_end > v_anf then
    v_ant := extract(epoch from (v_gem - v_anf)) / extract(epoch from (v_end - v_anf));
    if v_ant >= 0.2 then v_hr := round(v_p / v_ant, 0); end if;
  end if;
  return jsonb_build_object(
    'cu_h', round(v_h, 1), 'limit_cu_h', v_lim, 'prozent', v_p, 'hochrechnung', v_hr,
    'aktiv_h', round(coalesce((v ->> 'active_s')::numeric, 0) / 3600, 1),
    'transfer_gb', round(coalesce((v ->> 'transfer_bytes')::numeric, 0) / 1e9, 2), 'transfer_limit_gb', 5,
    'db_mb', round(coalesce((v ->> 'db_bytes')::numeric, 0) / 1048576, 0), 'db_limit_mb', 1024,
    'periode_start', v_anf, 'periode_ende', v_end, 'gemessen', v_gem,
    'hinweis', coalesce(v_end > now(), false) and greatest(v_p, coalesce(v_hr, 0)) >= 60);
end $$;

-- Für die App: Gesamt-Admin alles samt Aktivität je Organisation (30 Tage,
-- als grober Anteil an der Last); Werkstatt-Manager nur, ob der Hinweis gilt.
create or replace function verbrauch() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v jsonb := verbrauch_stand();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not ist_admin() then
    return jsonb_build_object('hinweis', coalesce((v ->> 'hinweis')::boolean, false), 'prozent', v -> 'prozent');
  end if;
  return coalesce(v, '{}'::jsonb) || jsonb_build_object('orgs', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'kuerzel', x.kuerzel, 'tickets', x.t, 'buchungen', x.b,
                                        'anteil', case when x.summe > 0 then round(100.0 * (x.t + x.b) / x.summe, 0) else 0 end)
                     order by x.t + x.b desc)
      from (select y.*, sum(y.t + y.b) over () as summe
              from (select o.name, o.kuerzel,
                           (select count(*) from ticket t join standort st on st.id = t.standort_id
                             where st.organisation_id = o.id and t.angelegt > now() - interval '30 days') as t,
                           (select count(*) from buchung b join standort st on st.id = b.standort_id
                             where st.organisation_id = o.id and b.zeit > now() - interval '30 days') as b
                      from organisation o where o.status <> 'gesperrt') y) x), '[]'::jsonb));
end $$;

-- Was die App über ein Konto wissen muss (ab 22.5.0 mit Spendenhinweis)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           -- Gesamt-Admin: Werkstätten im Probebetrieb (alle bzw. bald nur lesen)
           'orgs_offen', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe') end,
           'orgs_eilig', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe' and angelegt < now() - interval '23 days') end,
           -- ab 22.5.0: Monats-Rechenzeit ab 60 % → Spendenhinweis (die App zeigt ihn nur Managern)
           'spenden_hinweis', coalesce((verbrauch_stand() ->> 'hinweis')::boolean, false),
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'organisation_id', st.organisation_id, 'organisation', o.name,
                                                 'org_status', o.status, 'nur_lesen', org_nur_lesen(o.id),
                                                 'probe_bis', case when o.status = 'probe' then o.angelegt + interval '30 days' end,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by o.name, st.name)
               from standort st
               join organisation o on o.id = st.organisation_id
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

revoke execute on function verbrauch_faellig(), verbrauch_eintragen(jsonb), verbrauch_stand() from public, anonymous;
grant execute on function verbrauch() to anonymous;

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
  if s.nummer is null then raise exception 'Unbekanntes Ausrüstungsteil: %', p_nummer; end if;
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

-- ---------------------------------------------------------------------
-- 18. Defekt-Anhänger (ab 22.8.0)
-- ---------------------------------------------------------------------
-- Wiederverwendbare Anhänger (z. B. im 3D-Druck) mit QR-Code, die an
-- defektes Material gehängt werden. Jeder Standort hat seine eigene Reihe
-- 1, 2, 3 …; auf dem Anhänger steht ein Link …/?anh=SN-07.
-- Ein Anhänger ist belegt, solange sein Ticket offen oder in Arbeit ist;
-- Abschließen, Stornieren und Verfallen geben ihn von selbst wieder frei.
-- Die Nummer bleibt am alten Ticket stehen (Verlauf).
create table anhaenger (
  standort_id  bigint  not null references standort (id),
  nummer       integer not null check (nummer between 1 and 999),
  aktiv        boolean not null default true,       -- verloren/kaputt: ausblenden, Nummer wird nicht neu vergeben
  angelegt     timestamptz not null default now(),
  primary key (standort_id, nummer)
);

alter table ticket add column anhaenger integer;
alter table ticket add constraint ticket_anhaenger_fkey
  foreign key (standort_id, anhaenger) references anhaenger (standort_id, nummer);
-- Ein Anhänger hängt höchstens an einem offenen Ticket
create unique index ticket_anhaenger_belegt on ticket (standort_id, anhaenger)
  where anhaenger is not null and status in ('offen', 'angenommen');

alter table anhaenger enable row level security;
create policy lesen on anhaenger for select to anonymous
  using (standort_id = (select akt_standort()) and (select rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle')));
grant select on anhaenger to anonymous;
create trigger anhaenger_nur_lesen before insert or update or delete on anhaenger
  for each statement execute function nur_lesen_pruefen();

-- Neue Anhänger anlegen (Werkstatt-Manager): die nächsten p_anzahl Nummern.
-- Gibt die neuen Nummern zurück.
create or replace function anhaenger_anlegen(p_anzahl integer) returns integer[]
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_ab  integer;
  v_neu integer[];
begin
  if p_anzahl is null or p_anzahl < 1 or p_anzahl > 50 then raise exception 'Bitte 1 bis 50 Anhänger auf einmal anlegen'; end if;
  perform pg_advisory_xact_lock(hashtext('anhaenger'), v_st::integer);
  select coalesce(max(nummer), 0) into v_ab from anhaenger where standort_id = v_st;
  if v_ab + p_anzahl > 999 then raise exception 'Höchstens 999 Anhänger je Standort'; end if;
  insert into anhaenger (standort_id, nummer)
    select v_st, g from generate_series(v_ab + 1, v_ab + p_anzahl) g;
  select array_agg(g order by g) into v_neu from generate_series(v_ab + 1, v_ab + p_anzahl) g;
  return v_neu;
end $$;

-- Anhänger aus- oder wieder einblenden (Werkstatt-Manager). Ein belegter
-- Anhänger lässt sich nicht ausblenden.
create or replace function anhaenger_aktiv(p_nummer integer, p_aktiv boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  v_t  bigint;
begin
  if not exists (select 1 from anhaenger where standort_id = v_st and nummer = p_nummer) then
    raise exception 'Anhänger % gibt es nicht', p_nummer;
  end if;
  if not coalesce(p_aktiv, true) then
    select id into v_t from ticket where standort_id = v_st and anhaenger = p_nummer and status in ('offen', 'angenommen');
    if v_t is not null then raise exception 'Anhänger % hängt noch an Ticket #% – erst dort abnehmen', p_nummer, v_t; end if;
  end if;
  update anhaenger set aktiv = coalesce(p_aktiv, true) where standort_id = v_st and nummer = p_nummer;
end $$;

-- Anhänger an ein offenes Ticket hängen, wechseln oder abnehmen (p_nummer leer).
create or replace function ticket_anhaenger(p_ticket bigint, p_nummer integer) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  t    ticket;
  v_t  bigint;
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if p_nummer is not null then
    if not exists (select 1 from anhaenger where standort_id = v_st and nummer = p_nummer and aktiv) then
      raise exception 'Anhänger % gibt es hier nicht (oder er ist ausgeblendet)', p_nummer;
    end if;
    perform pg_advisory_xact_lock(hashtext('anhaenger'), v_st::integer);
    select id into v_t from ticket
     where standort_id = v_st and anhaenger = p_nummer and status in ('offen', 'angenommen') and id <> p_ticket;
    if v_t is not null then raise exception 'Anhänger % hängt schon an Ticket #%', p_nummer, v_t; end if;
  end if;
  if t.anhaenger is not distinct from p_nummer then return; end if;
  update ticket set anhaenger = p_nummer where id = p_ticket;
end $$;

grant execute on function anhaenger_anlegen(integer), anhaenger_aktiv(integer, boolean), ticket_anhaenger(bigint, integer) to anonymous;

-- Laden: dazu die Anhänger des Standorts (ab 22.8.0)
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
                       'rad_vorlage', x.rad_vorlage, 'rad_stellen', x.rad_stellen,
                       'inventur_tage', x.inventur_tage)), '[]') from standort x),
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
    'sitzpos',      (select coalesce(jsonb_agg(to_jsonb(x) order by x.rad_id, x.id), '[]') from v_sitzposition x),
    'anhaenger',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.nummer), '[]') from anhaenger x)   -- ab 22.8.0
  );
  return jsonb_build_object('ich', v_ich, 'daten', v_a || v_b);
end $$;

-- ---------------------------------------------------------------------
-- 19. Demo-Werkstatt (ab 22.9.0)
-- ---------------------------------------------------------------------
-- Eine Organisation mit demo = true ist für alle offen: demo_anmelden gibt
-- ohne PIN eine Sitzung als Werkstatt-Manager. Beim ersten Besuch eines
-- neuen Tages (Berliner Zeit) setzt demo_zuruecksetzen alle Daten der
-- Demo auf den Ausgangsstand zurück. Was Besucher dauerhaft verändern
-- oder nach außen tragen könnten (Konten, PIN, E-Mail, Einladungen,
-- Partner, Fotos, Push, Organisation), sperren Trigger.
alter table organisation add column demo boolean not null default false;
alter table organisation add column demo_stand timestamptz;   -- letztes Zurücksetzen der Demo

-- Gehört die angemeldete Person zu einer Demo-Organisation?
create or replace function demo_sitzung() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select ich_id() is not null
     and exists (select 1 from mitglied m join organisation o on o.id = m.organisation_id
                  where m.konto_id = ich_id() and o.demo);
$$;

-- Sperre für Demo-Besucher (je Anweisung)
create or replace function demo_schutz() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(current_setting('werkstatt.demo_reset', true), '') <> 'ja' and demo_sitzung() then
    raise exception 'In der Demo-Werkstatt nicht möglich – dafür bitte eine eigene Werkstatt anmelden.';
  end if;
  return null;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['konto_rolle', 'mitglied', 'einladung', 'einladungslink', 'partnerschaft', 'leihe',
                           'push_geraet', 'medium', 'foto', 'organisation'] loop
    execute format('create trigger %I before insert or update or delete on %I for each statement execute function demo_schutz()',
                   t || '_demo', t);
  end loop;
end $$;
create trigger standort_demo before insert or delete on standort for each statement execute function demo_schutz();

-- Konten: Besucher dürfen keine anlegen, löschen oder Name, PIN, E-Mail usw.
-- ändern. Erlaubt bleibt, was die App nebenbei setzt (zuletzt, neu_gesehen).
create or replace function demo_konto_schutz() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if coalesce(current_setting('werkstatt.demo_reset', true), '') = 'ja' or not demo_sitzung() then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op <> 'UPDATE'
     or new.name is distinct from old.name or new.pin_hash is distinct from old.pin_hash
     or new.email is distinct from old.email or new.email_bestaetigt_am is distinct from old.email_bestaetigt_am
     or new.auth_user_id is distinct from old.auth_user_id or new.aktiv is distinct from old.aktiv
     or new.gesamt_admin is distinct from old.gesamt_admin or new.sportler_id is distinct from old.sportler_id then
    raise exception 'In der Demo-Werkstatt nicht möglich – dafür bitte eine eigene Werkstatt anmelden.';
  end if;
  return new;
end $$;
create trigger konto_demo before insert or update or delete on konto for each row execute function demo_konto_schutz();

-- Beim Anmelden: Demo-Standorte stehen nicht in der Standort-Auswahl
create or replace function standorte_liste() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel) order by st.name), '[]'::jsonb)
    from standort st join organisation o on o.id = st.organisation_id
   where st.aktiv and not o.demo;
$$;

-- Was die App über ein Konto wissen muss (ab 22.9.0 mit demo)
create or replace function konto_info(p_konto bigint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
           'konto_id', k.id, 'name', k.name, 'gesamt_admin', k.gesamt_admin, 'sportler_id', k.sportler_id,
           'pin_laenge', pin_laenge(k.id), 'neu_gesehen', k.neu_gesehen,
           'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'pin_gesetzt', k.pin_hash is not null,
           -- Gesamt-Admin: Werkstätten im Probebetrieb (alle bzw. bald nur lesen)
           'orgs_offen', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe') end,
           'orgs_eilig', case when k.gesamt_admin then (select count(*) from organisation where status = 'probe' and angelegt < now() - interval '23 days') end,
           -- ab 22.5.0: Monats-Rechenzeit ab 60 % → Spendenhinweis (die App zeigt ihn nur Managern)
           'spenden_hinweis', coalesce((verbrauch_stand() ->> 'hinweis')::boolean, false),
           -- ab 22.9.0: Konto der Demo-Werkstatt
           'demo', exists (select 1 from mitglied m join organisation o on o.id = m.organisation_id
                            where m.konto_id = k.id and o.demo),
           'standorte', coalesce((
             select jsonb_agg(jsonb_build_object('id', st.id, 'name', st.name, 'kuerzel', st.kuerzel,
                                                 'organisation_id', st.organisation_id, 'organisation', o.name,
                                                 'org_status', o.status, 'nur_lesen', org_nur_lesen(o.id),
                                                 'probe_bis', case when o.status = 'probe' then o.angelegt + interval '30 days' end,
                                                 'demo', o.demo,
                                                 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen)) order by o.name, st.name)
               from standort st
               join organisation o on o.id = st.organisation_id
               cross join lateral (select rollen_von(k.id, st.id) as rollen) x
              where st.aktiv and cardinality(x.rollen) > 0), '[]'::jsonb))
    from konto k where k.id = p_konto;
$$;

-- Demo-Daten auf den Ausgangsstand setzen: alles am Demo-Standort löschen
-- und die Beispieldaten neu anlegen. Konten der Demo bleiben bestehen.
-- Datumsangaben sind relativ zu heute, damit die Demo immer „frisch“ aussieht.
create or replace function demo_zuruecksetzen() returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org   bigint;
  v_st    bigint;
  v_kz    text;
  v_mgr   text;
  v_mia   text;
  v_jonas text;
  k_mia   bigint;
  k_jonas bigint;
  v_heute date := (now() at time zone 'Europe/Berlin')::date;
  s       jsonb := '{}';   -- Sportler: Name → id
  r       record;
  t       bigint;
  b       bigint;
  g       uuid;
  v_rg    bigint;
  v_kopf  text := current_setting('request.headers', true);
begin
  select id into v_org from organisation where demo order by id limit 1 for update;
  if v_org is null then raise exception 'Keine Demo-Werkstatt eingerichtet'; end if;
  select id, kuerzel into v_st, v_kz from standort where organisation_id = v_org order by id limit 1;

  -- Ohne Sitzung arbeiten: Bearbeiter und Protokoll nicht dem Besucher zuschreiben
  perform set_config('request.headers', '{}', true);
  perform set_config('werkstatt.demo_reset', 'ja', true);
  perform set_config('werkstatt.vorgabe', 'ja', true);

  -- 1. Alles löschen, was Besucher angelegt oder verändert haben könnten
  delete from medium where organisation_id = v_org;
  delete from uebergabe where organisation_id = v_org;
  delete from fahrerwechsel where leihe_id in (select id from leihe where eigentuemer_org = v_org or entleiher_org = v_org);
  delete from leihe_teil where leihe_id in (select id from leihe where eigentuemer_org = v_org or entleiher_org = v_org);
  delete from einladungslink where organisation_id = v_org;
  delete from leihe where eigentuemer_org = v_org or entleiher_org = v_org;
  delete from partnerschaft where org_a = v_org or org_b = v_org;
  delete from foto where ticket_id in (select id from ticket where standort_id = v_st);
  delete from ticket_position where ticket_id in (select id from ticket where standort_id = v_st);
  delete from ticket_stueck where ticket_id in (select id from ticket where standort_id = v_st);
  delete from buchung where standort_id = v_st;
  delete from rechnung where standort_id = v_st;
  delete from ticket where standort_id = v_st;
  delete from anhaenger where standort_id = v_st;
  delete from bestellung where standort_id = v_st;
  delete from koffer_soll where standort_id = v_st;
  delete from termin where standort_id = v_st;
  delete from zaehlung where standort_id = v_st;
  delete from inventur_lauf where standort_id = v_st;
  delete from sitzposition where standort_id = v_st;
  delete from zuordnung where rad_id in (select id from rad where standort_id = v_st);
  delete from stueck_tag where nummer in (select nummer from stueck where standort_id = v_st);
  delete from artikel_tag where code in (select code from artikel where standort_id = v_st);
  delete from stueck where standort_id = v_st;
  delete from rad where standort_id = v_st;
  delete from artikel where standort_id = v_st;
  delete from code_alt where organisation_id = v_org;
  delete from sportler where standort_id = v_st;
  delete from ausblendung where standort_id = v_st or organisation_id = v_org;
  delete from merkmal_pflicht where standort_id = v_st;
  delete from merkmal_ziel where standort_id = v_st;
  delete from merkmal_wert where standort_id = v_st;
  delete from kategorie where standort_id = v_st;
  delete from merkmal where standort_id = v_st;
  delete from radtyp where standort_id = v_st;
  delete from tag where standort_id = v_st;
  delete from tag_gruppe where standort_id = v_st;
  delete from push_einstellung where standort_id = v_st;
  delete from lagerort where standort_id = v_st;

  -- Standort und Konten auf den Ausgangsstand
  update standort set name = 'Demo-Werkstatt', aktiv = true, rad_vorlage = null, rad_stellen = 2, zahlungsziel_tage = 14,
                      rg_empfaenger = 'Demo-Werkstatt (Beispiel)',
                      rg_absender = 'Demo-Werkstatt · Musterstraße 1 · 12345 Musterstadt',
                      rg_kopf = E'Demo-Werkstatt\nMusterstraße 1 · 12345 Musterstadt\nwerkstatt@example.org',
                      rg_fuss = E'Demo-Werkstatt\nBeispieldaten – keine echte Rechnung',
                      rg_text = 'Für Werkstattleistungen und Material berechnen wir:',
                      iban = null, bic = null, bank = null, logo = null, fuss_logo = null
   where id = v_st;
  update organisation set name = 'Demo-Werkstatt', status = 'aktiv', freigabe_am = coalesce(freigabe_am, now()) where id = v_org;
  delete from sitzung where gueltig_bis < now();
  update konto set fehlversuche = 0, gesperrt_bis = null, neu_gesehen = '999.0.0'
   where id in (select konto_id from mitglied where organisation_id = v_org);

  select k.name into v_mgr from mitglied m join konto k on k.id = m.konto_id
   where m.organisation_id = v_org and m.org_manager order by k.id limit 1;
  select k.id, k.name into k_mia, v_mia from konto k join konto_rolle kr on kr.konto_id = k.id
   where kr.standort_id = v_st and kr.rolle = 'trainer' order by k.id limit 1;
  select k.id, k.name into k_jonas, v_jonas from konto k join konto_rolle kr on kr.konto_id = k.id
   where kr.standort_id = v_st and kr.rolle = 'trainer' and k.id <> k_mia order by k.id limit 1;
  v_mgr := coalesce(v_mgr, 'Demo');
  v_mia := coalesce(v_mia, v_mgr);
  v_jonas := coalesce(v_jonas, v_mia);

  -- 2. Grundausstattung wie bei einer neuen Werkstatt
  perform standard_kategorien(v_st);
  perform standard_lagerorte(v_st);
  perform disziplin_abgleich(v_st);
  insert into lagerort (standort_id, name, art, reihenfolge) values
    (v_st, 'Keller', 'raum', 1), (v_st, 'Koffer Bahn', 'koffer', 2), (v_st, 'Koffer Straße', 'koffer', 3);
  insert into tag (standort_id, buchstabe, name) values
    (v_st, 'A', 'Ketten'), (v_st, 'A', 'Kassetten'), (v_st, 'B', 'Bremsbeläge'), (v_st, 'L', 'Schläuche'),
    (v_st, 'L', 'Reifen'), (v_st, 'L', 'Laufräder'), (v_st, 'W', 'Pflege');

  -- 3. Sportler und Kostenträger (ausgedachte Namen)
  insert into sportler (standort_id, name, art, kuerzel, abrechnen) values (v_st, 'Verein', 'kostentraeger', 'VER', false);
  for r in select * from (values ('Lena Brandt', 1), ('Tim Kowalski', 1), ('Sophie Neumann', 2), ('Ben Hartmann', 2),
                                 ('Emma Vogt', 2), ('Paul Schröder', 2), ('Mila Krüger', 1), ('Finn Lorenz', 1)) x(n, wer) loop
    insert into sportler (standort_id, name, zustaendig_konto_id)
    values (v_st, r.n, case when r.wer = 1 then k_mia else k_jonas end) returning id into t;
    s := s || jsonb_build_object(r.n, t);
  end loop;
  s := s || jsonb_build_object('Verein', (select id from sportler where standort_id = v_st and name = 'Verein'));

  -- 4. Räder mit Fahrer
  for r in select * from (values
      ('BR-01', 'Bahnrad Lena',      'Bahn',       'Look',     'Werkstatt',     'Verein', false, 'Lena Brandt'),
      ('BR-02', 'Bahnrad Tim',       'Bahn',       'Look',     'Werkstatt',     'Verein', false, 'Tim Kowalski'),
      ('BR-03', 'Bahnrad Mila',      'Bahn',       'Dolan',    'Werkstatt',     'Verein', false, 'Mila Krüger'),
      ('BR-04', 'Bahnrad Ersatz',    'Bahn',       'Dolan',    'Keller',        'Verein', false, null),
      ('SR-01', 'Straßenrad Sophie', 'Straße',     'Canyon',   'beim Sportler', 'Verein', false, 'Sophie Neumann'),
      ('SR-02', 'Straßenrad Ben',    'Straße',     'Rose',     'beim Sportler', null,     true,  'Ben Hartmann'),
      ('SR-03', 'Straßenrad Finn',   'Straße',     'Canyon',   'Werkstatt',     'Verein', false, 'Finn Lorenz'),
      ('ZF-01', 'Zeitfahrrad Emma',  'Zeitfahren', 'Cervélo',  'Werkstatt',     'Verein', false, 'Emma Vogt'),
      ('CX-01', 'Crosser Paul',      'Cross',      'Stevens',  'beim Sportler', 'Verein', false, 'Paul Schröder')
    ) x(nr, bez, typ, marke, ort, eig, selbst, fahrer) loop
    insert into rad (id, bezeichnung, typ, marke, ort, eigentuemer_id, eigentuemer_fahrer, standort_id)
    values (v_kz || '-' || r.nr, r.bez, r.typ, r.marke, r.ort, (s ->> r.eig)::bigint, r.selbst, v_st);
    if r.fahrer is not null then
      insert into zuordnung (rad_id, sportler_id, gueltig_ab) values (v_kz || '-' || r.nr, (s ->> r.fahrer)::bigint, v_heute - 120);
    end if;
  end loop;

  -- 5. Artikel (Verbrauchsmaterial, Vorräte, Pauschalen)
  insert into artikel (code, name, einheit, preis, mindestbestand, art, marke, lieferant, dauer_min, standort_id) values
    (v_kz || '-A-101', 'Kette 11-fach',             'Stück', 24.90,  3, 'Stück',    'Shimano',     'Radteile-Versand', 10, v_st),
    (v_kz || '-A-102', 'Kette 12-fach',             'Stück', 34.90,  2, 'Stück',    'Sram',        'Radteile-Versand', 10, v_st),
    (v_kz || '-A-103', 'Kassette 11-fach 11-28',    'Stück', 49.90,  1, 'Stück',    'Shimano',     'Radteile-Versand', 15, v_st),
    (v_kz || '-A-104', 'Pedalplatten Look Kéo',     'Paar',  17.90,  2, 'Stück',    'Look',        'Radteile-Versand', null, v_st),
    (v_kz || '-A-105', 'Kettenblattschraube',       'Stück',  0.80, 10, 'Stück',    null,          null,               null, v_st),
    (v_kz || '-B-101', 'Bremsbeläge Scheibe',       'Paar',  14.50,  4, 'Stück',    'Shimano',     'Radteile-Versand', 10, v_st),
    (v_kz || '-B-102', 'Bremsbeläge Felge',         'Paar',   9.90,  2, 'Stück',    'Shimano',     'Radteile-Versand', 10, v_st),
    (v_kz || '-B-501', 'Mineralöl Bremse',          'ml',     0.00, 250, 'Vorrat',  'Shimano',     'Radteile-Versand', null, v_st),
    (v_kz || '-C-101', 'Lenkerband',                'Paar',  19.90,  3, 'Stück',    null,          'Radteile-Versand', 15, v_st),
    (v_kz || '-L-101', 'Schlauch 700x25',           'Stück',  5.90,  6, 'Stück',    'Schwalbe',    'Radteile-Versand', 10, v_st),
    (v_kz || '-L-102', 'Reifen 700x25',             'Stück', 49.90,  2, 'Stück',    'Continental', 'Radteile-Versand', 15, v_st),
    (v_kz || '-L-103', 'Bahn-Schlauchreifen',       'Stück', 89.00,  2, 'Stück',    'Vittoria',    null,               90, v_st),
    (v_kz || '-W-101', 'Kettenöl',                  'Stück',  0.00,  2, 'Stück',    null,          'Baumarkt',         null, v_st),
    (v_kz || '-W-102', 'Bremsenreiniger',           'Stück',  0.00,  2, 'Stück',    null,          'Baumarkt',         null, v_st),
    (v_kz || '-W-103', 'Montagepaste',              'Stück',  0.00,  1, 'Stück',    null,          null,               null, v_st);
  insert into artikel (code, name, einheit, preis, art, verbraucht_code, verbrauch_menge, dauer_min, standort_id) values
    (v_kz || '-B-901', 'Bremse entlüften',          'Stück', 10.00, 'Pauschale', v_kz || '-B-501', 100, 25, v_st),
    (v_kz || '-W-901', 'Inspektion',                'Stück', 25.00, 'Pauschale', null,             null, 45, v_st);
  insert into artikel_tag (code, tag_id)
    select a.code, tg.id from artikel a join tag tg on tg.standort_id = v_st and tg.gruppe is null
     where a.standort_id = v_st and (a.code, tg.name) in ((v_kz || '-A-101', 'Ketten'), (v_kz || '-A-102', 'Ketten'), (v_kz || '-A-103', 'Kassetten'),
                                                         (v_kz || '-B-101', 'Bremsbeläge'), (v_kz || '-B-102', 'Bremsbeläge'),
                                                         (v_kz || '-L-101', 'Schläuche'), (v_kz || '-L-102', 'Reifen'), (v_kz || '-L-103', 'Reifen'),
                                                         (v_kz || '-W-101', 'Pflege'), (v_kz || '-W-102', 'Pflege'));

  -- Zugänge vor einigen Wochen (Bestand ergibt sich aus dem Journal)
  insert into buchung (zeit, art, code, menge, ort, einzelpreis, bearbeiter, notiz, standort_id)
  select now() - (x.tage || ' days')::interval, 'zugang', v_kz || '-' || x.c, x.m, x.o, a.preis, v_mgr, 'Lieferung', v_st
    from (values ('A-101', 5, 'Werkstatt', 40), ('A-102', 2, 'Werkstatt', 40), ('A-103', 2, 'Werkstatt', 40),
                 ('A-104', 1, 'Werkstatt', 40), ('A-105', 30, 'Werkstatt', 60), ('B-101', 4, 'Werkstatt', 40),
                 ('B-102', 3, 'Werkstatt', 40), ('B-501', 500, 'Werkstatt', 60), ('C-101', 4, 'Werkstatt', 40),
                 ('L-101', 10, 'Werkstatt', 40), ('L-102', 4, 'Werkstatt', 40), ('L-103', 3, 'Keller', 60),
                 ('W-101', 3, 'Werkstatt', 60), ('W-102', 2, 'Werkstatt', 60), ('W-103', 1, 'Werkstatt', 60),
                 ('L-101', 3, 'Koffer Bahn', 30), ('A-105', 6, 'Koffer Bahn', 30), ('L-101', 4, 'Koffer Straße', 30),
                 ('B-101', 1, 'Koffer Straße', 30)) x(c, m, o, tage)
    join artikel a on a.code = v_kz || '-' || x.c;

  -- Koffer: Soll und nächstes Rennen (Koffer Bahn ist nicht komplett)
  insert into koffer_soll (code, ort, soll, standort_id) values
    (v_kz || '-L-101', 'Koffer Bahn', 4, v_st), (v_kz || '-A-105', 'Koffer Bahn', 6, v_st), (v_kz || '-L-103', 'Koffer Bahn', 1, v_st),
    (v_kz || '-L-101', 'Koffer Straße', 4, v_st), (v_kz || '-B-101', 'Koffer Straße', 1, v_st);
  insert into termin (datum, name, koffer, standort_id) values
    (v_heute + 4, 'Bahn-Meeting (Beispiel)', 'Koffer Bahn', v_st),
    (v_heute + 25, 'Straßenrennen (Beispiel)', 'Koffer Straße', v_st);

  -- Offene Bestellung
  insert into bestellung (code, menge, bestellt_am, bearbeiter, standort_id)
  values (v_kz || '-A-102', 2, now() - interval '3 days', v_mgr, v_st);

  -- 6. Einzelstücke (Laufräder, Lenker, Powermeter)
  insert into stueck (nummer, typ, detail, marke, ort, rad_id, zustand, wert, kaufdatum, standort_id) values
    (v_kz || '-L-201', 'Laufrad', 'Scheibe hinten',   'Mavic',          'am Rad',    v_kz || '-BR-01', 'frei',      900, v_heute - 400, v_st),
    (v_kz || '-L-202', 'Laufrad', 'Speiche vorne',    'Mavic',          'am Rad',    v_kz || '-BR-01', 'frei',      450, v_heute - 400, v_st),
    (v_kz || '-L-203', 'Laufrad', 'Speiche vorne',    'Mavic',          'Werkstatt', null,             'defekt',    450, v_heute - 400, v_st),
    (v_kz || '-L-204', 'Laufrad', 'Scheibe hinten',   'FFWD',           'Werkstatt', null,             'frei',      950, v_heute - 200, v_st),
    (v_kz || '-L-205', 'Laufrad', 'Ersatz vorne',     'Vision',         'Koffer Bahn', null,           'frei',      300, v_heute - 200, v_st),
    (v_kz || '-C-201', 'Lenker',  'Aero-Aufsatz',     'Profile Design', 'Werkstatt', null,             'zu prüfen', 180, v_heute - 300, v_st),
    (v_kz || '-A-201', 'Powermeter', 'Kurbel 170 mm', 'Shimano',        'am Rad',    v_kz || '-SR-01', 'frei',      600, v_heute - 150, v_st);

  -- 7. Defekt-Anhänger
  insert into anhaenger (standort_id, nummer) select v_st, n from generate_series(1, 6) n;

  -- 8. Tickets
  -- offen: Kette springt (Bahnrad Lena), Kette reserviert
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, kostentraeger_id, arbeitsort,
                      status, angelegt_von, bestaetigt_am, bestaetigt_von, standort_id)
  values (now() - interval '1 day', v_kz || '-BR-01', (s ->> 'Lena Brandt')::bigint, 'Kette springt unter Last, wohl gelängt', true, 'klein',
          v_heute + 2, (s ->> 'Verein')::bigint, 'Werkstatt', 'offen', v_mia, now() - interval '1 day', v_mia, v_st)
  returning id into t;
  insert into ticket_position (ticket_id, code, menge) values (t, v_kz || '-A-101', 1);

  -- in Arbeit: Bremse schleift (Straßenrad Sophie), Beläge + Entlüften
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, kostentraeger_id, arbeitsort,
                      status, angelegt_von, uebernommen_von, bestaetigt_am, bestaetigt_von, standort_id)
  values (now() - interval '2 days', v_kz || '-SR-01', (s ->> 'Sophie Neumann')::bigint, 'Bremse vorne schleift, Beläge fast runter', true, 'mittel',
          v_heute + 1, (s ->> 'Verein')::bigint, 'Werkstatt', 'angenommen', v_jonas, v_jonas, now() - interval '2 days', v_jonas, v_st)
  returning id into t;
  insert into ticket_position (ticket_id, code, menge) values (t, v_kz || '-B-101', 1), (t, v_kz || '-B-901', 1);

  -- offen, vor dem Rennen: Lenkerband (Zeitfahrrad Emma)
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, anlass, kostentraeger_id, arbeitsort,
                      status, angelegt_von, bestaetigt_am, bestaetigt_von, standort_id)
  values (now() - interval '5 hours', v_kz || '-ZF-01', (s ->> 'Emma Vogt')::bigint, 'Lenkerband rechts eingerissen', true, 'klein',
          v_heute + 4, 'Bahn-Meeting', (s ->> 'Verein')::bigint, 'Werkstatt', 'offen', v_mgr, now() - interval '5 hours', v_mgr, v_st)
  returning id into t;
  insert into ticket_position (ticket_id, code, menge) values (t, v_kz || '-C-101', 1);

  -- offen, nicht fahrbereit: Laufrad mit Höhenschlag, Defekt-Anhänger 1
  insert into ticket (angelegt, problem, fahrbereit, aufwand, naechstmoeglich, arbeitsort, status, angelegt_von,
                      bestaetigt_am, bestaetigt_von, standort_id, anhaenger)
  values (now() - interval '3 days', 'Höhenschlag nach Sturz, Speiche gerissen', false, 'mittel', true, 'Werkstatt', 'offen', v_mia,
          now() - interval '3 days', v_mia, v_st, 1)
  returning id into t;
  insert into ticket_stueck (ticket_id, nummer) values (t, v_kz || '-L-203');
  insert into ticket_position (ticket_id, titel, menge, dauer_min) values (t, 'Speiche tauschen und zentrieren', 1, 40);

  -- vom Sportler gemeldet, noch nicht bestätigt: Schaltung (Crosser Paul)
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, soll_fertig, kostentraeger_id, arbeitsort, status, angelegt_von, standort_id)
  values (now() - interval '6 hours', v_kz || '-CX-01', (s ->> 'Paul Schröder')::bigint, 'Schaltung springt hinten auf den großen Ritzeln', true,
          v_heute + 5, (s ->> 'Verein')::bigint, 'Werkstatt', 'offen', 'Paul Schröder', v_st);

  -- erledigt (privates Rad, Ben zahlt selbst): Reifen + Schlauch → offene Posten für eine Rechnung
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, kostentraeger_id, arbeitsort, status,
                      angelegt_von, uebernommen_von, bestaetigt_am, bestaetigt_von, erledigt_am, erledigt_von, standort_id)
  values (now() - interval '6 days', v_kz || '-SR-02', (s ->> 'Ben Hartmann')::bigint, 'Platten hinten, Reifen abgefahren', true, 'klein',
          (s ->> 'Ben Hartmann')::bigint, 'Werkstatt', 'erledigt', v_jonas, v_jonas, now() - interval '6 days', v_jonas,
          now() - interval '5 days', v_jonas, v_st)
  returning id into t;
  for r in select * from (values ('L-102', 1), ('L-101', 1)) x(c, m) loop
    insert into buchung (zeit, art, code, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen, bearbeiter, standort_id)
    select now() - interval '5 days', 'entnahme', a.code, -r.m, 'Werkstatt', (s ->> 'Ben Hartmann')::bigint, t, a.preis, true, v_jonas, v_st
      from artikel a where a.code = v_kz || '-' || r.c
    returning id into b;
    insert into ticket_position (ticket_id, code, menge, status, erledigt_am, erledigt_von, buchung_id)
    values (t, v_kz || '-' || r.c, r.m, 'gebucht', now() - interval '5 days', v_jonas, b);
  end loop;

  -- erledigt (Vereinsrad): Inspektion Bahnrad Tim mit Kette
  insert into ticket (angelegt, rad_id, fahrer_id, problem, fahrbereit, aufwand, kostentraeger_id, arbeitsort, status,
                      angelegt_von, uebernommen_von, bestaetigt_am, bestaetigt_von, erledigt_am, erledigt_von, standort_id)
  values (now() - interval '12 days', v_kz || '-BR-02', (s ->> 'Tim Kowalski')::bigint, 'Inspektion vor der Saison', true, 'mittel',
          (s ->> 'Verein')::bigint, 'Werkstatt', 'erledigt', v_mia, v_mia, now() - interval '12 days', v_mia,
          now() - interval '10 days', v_mia, v_st)
  returning id into t;
  g := gen_random_uuid();
  for r in select * from (values ('W-901', 1), ('A-101', 1)) x(c, m) loop
    insert into buchung (zeit, art, code, menge, ort, sportler_id, ticket_id, einzelpreis, abrechnen, bearbeiter, standort_id)
    select now() - interval '10 days', 'entnahme', a.code, -r.m, 'Werkstatt', (s ->> 'Verein')::bigint, t, a.preis, false, v_mia, v_st
      from artikel a where a.code = v_kz || '-' || r.c
    returning id into b;
    insert into ticket_position (ticket_id, code, menge, status, erledigt_am, erledigt_von, buchung_id)
    values (t, v_kz || '-' || r.c, r.m, 'gebucht', now() - interval '10 days', v_mia, b);
  end loop;

  -- Material direkt an Sportler ausgegeben (abzurechnen)
  insert into buchung (zeit, art, code, menge, ort, sportler_id, einzelpreis, abrechnen, bearbeiter, standort_id)
  select now() - x.vor, 'entnahme', a.code, -x.m, 'Werkstatt', (s ->> x.wer)::bigint, a.preis, true, x.von, v_st
    from (values ('A-104', 1, 'Lena Brandt', interval '8 days', v_mia), ('L-101', 2, 'Tim Kowalski', interval '4 days', v_mia),
                 ('L-101', 1, 'Finn Lorenz', interval '2 days', v_jonas)) x(c, m, wer, vor, von)
    join artikel a on a.code = v_kz || '-' || x.c;

  -- Eine schon bezahlte Rechnung aus dem Vormonat (Sophie)
  insert into buchung (zeit, art, code, menge, ort, sportler_id, einzelpreis, abrechnen, bearbeiter, standort_id)
  select now() - interval '35 days', 'entnahme', a.code, -1, 'Werkstatt', (s ->> 'Sophie Neumann')::bigint, a.preis, true, v_jonas, v_st
    from artikel a where a.code in (v_kz || '-C-101', v_kz || '-B-102');
  insert into rechnung (nummer, datum, sportler_id, von, bis, summe, status, standort_id)
  select 'R-' || to_char(v_heute - 30, 'YYYY') || '-001', v_heute - 30, (s ->> 'Sophie Neumann')::bigint, v_heute - 60, v_heute - 31,
         sum(-b2.menge * b2.einzelpreis), 'bezahlt', v_st
    from buchung b2 where b2.standort_id = v_st and b2.sportler_id = (s ->> 'Sophie Neumann')::bigint and b2.abrechnen
  returning id into v_rg;
  update buchung set rechnung_id = v_rg
   where standort_id = v_st and sportler_id = (s ->> 'Sophie Neumann')::bigint and abrechnen and rechnung_id is null;

  -- Bestand Mineralöl: einmal entlüftet (Verbrauch aus der Pauschale)
  insert into buchung (zeit, art, code, menge, ort, einzelpreis, abrechnen, notiz, bearbeiter, gruppe, standort_id)
  values (now() - interval '20 days', 'entnahme', v_kz || '-B-501', -100, 'Werkstatt', 0, false, 'Verbrauch aus ' || v_kz || '-B-901', v_mia, g, v_st);

  -- 9. Protokoll der Demo leeren (die Einträge vom Zurücksetzen braucht niemand)
  delete from protokoll where organisation_id = v_org or standort_id = v_st;

  update organisation set demo_stand = now() where id = v_org;
  perform set_config('werkstatt.vorgabe', '', true);
  perform set_config('werkstatt.demo_reset', '', true);
  perform set_config('request.headers', coalesce(v_kopf, ''), true);
end $$;

-- Demo-Werkstatt einmalig einrichten (Organisation, Standort, Konten ohne PIN)
create or replace function demo_einrichten() returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_org  bigint;
  v_st   bigint;
  v_k    bigint;
  r      record;
begin
  select id into v_org from organisation where demo order by id limit 1;
  if v_org is not null then return v_org; end if;
  perform set_config('werkstatt.demo_reset', 'ja', true);

  insert into organisation (name, kuerzel, kontakt_name, status, freigabe_am, demo)
  values ('Demo-Werkstatt', case when exists (select 1 from organisation where kuerzel = 'DEMO') then 'DEM' || floor(random() * 10)::int else 'DEMO' end,
          'Demo', 'aktiv', now(), true)
  returning id into v_org;
  insert into standort (name, kuerzel, organisation_id) values ('Demo-Werkstatt', standort_kuerzel_frei('DM'), v_org) returning id into v_st;

  for r in select * from (values ('Alex (Demo)', 'manager', 1), ('Mia Becker', 'trainer', 2), ('Jonas Weber', 'trainer', 3),
                                 ('Kim Schulz', 'geschaeftsstelle', 4)) x(n, rolle, i) order by i loop
    insert into konto (name, neu_gesehen) values (r.n, '999.0.0') returning id into v_k;
    insert into konto_rolle (konto_id, standort_id, rolle) values (v_k, v_st, r.rolle);
    if r.rolle = 'manager' then update mitglied set org_manager = true where konto_id = v_k and organisation_id = v_org; end if;
  end loop;

  perform set_config('werkstatt.demo_reset', '', true);
  perform demo_zuruecksetzen();
  return v_org;
end $$;

-- „Demo ansehen“: Sitzung als Werkstatt-Manager der Demo, ohne PIN
-- (12 Stunden). Beim ersten Besuch eines neuen Tages wird zurückgesetzt.
create or replace function demo_anmelden(p_geraet text default 'handy') returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  o     organisation;
  v_st  bigint;
  v_stn text;
  v_k   bigint;
  v_s   jsonb;
begin
  -- Zeile sperren: kommen zwei Besucher gleichzeitig, setzt nur der erste zurück
  select * into o from organisation where demo order by id limit 1 for update;
  if o.id is null then return jsonb_build_object('ok', false, 'fehler', 'Die Demo ist gerade nicht verfügbar.'); end if;
  if o.demo_stand is null or (o.demo_stand at time zone 'Europe/Berlin')::date < (now() at time zone 'Europe/Berlin')::date then
    perform demo_zuruecksetzen();
  end if;
  select id, name into v_st, v_stn from standort where organisation_id = o.id and aktiv order by id limit 1;
  select m.konto_id into v_k from mitglied m join konto k on k.id = m.konto_id
   where m.organisation_id = o.id and m.org_manager and k.aktiv order by m.konto_id limit 1;
  if v_st is null or v_k is null then return jsonb_build_object('ok', false, 'fehler', 'Die Demo ist gerade nicht verfügbar.'); end if;
  -- Zur Sicherheit: höchstens 500 Demo-Sitzungen, die ältesten fallen weg
  delete from sitzung where konto_id = v_k and token_hash in (
    select token_hash from sitzung where konto_id = v_k order by gueltig_bis desc offset 499);
  v_s := sitzung_erzeugen(v_k, 'handy', false);
  return jsonb_build_object('ok', true, 'standort_id', v_st, 'standort', v_stn) || v_s || jsonb_build_object('konto', konto_info(v_k));
end $$;

revoke execute on function demo_sitzung(), demo_schutz(), demo_konto_schutz(), demo_zuruecksetzen(), demo_einrichten()
  from public, anonymous;
grant execute on function demo_anmelden(text) to anonymous;

-- =====================================================================
--  Konten absichern (ab 22.13.0)
--  Gleicher Inhalt wie db/migration_22.13.0.sql: bestätigte E-Mail,
--  ansteigende Sperre, Frist für alte PINs, zweiter Schritt für den
--  Gesamt-Admin auf neuen Geräten, Entsperren, Sperren in der Glocke.
--  anmelden, anmelden_umstieg und anmelden_email werden hier mit je einem
--  Parameter mehr neu angelegt (die alten Fassungen oben fallen weg).
-- =====================================================================
-- ---------------------------------------------------------------------
--  Spalte passwort: true, sobald ein Passwort nach den neuen Regeln
--  gesetzt ist (alles, was seit 22.11.0 neu gesetzt wird, und jede
--  erfolgreiche Anmeldung mit einem regelkonformen Passwort).
-- ---------------------------------------------------------------------
alter table konto add column passwort boolean not null default false;

create or replace function konto_passwort_merken() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.pin_hash is null then
    new.passwort := false;
  elsif tg_op = 'INSERT' or new.pin_hash is distinct from old.pin_hash then
    new.passwort := true;
  end if;
  return new;
end $$;
drop trigger if exists konto_passwort on konto;
create trigger konto_passwort before insert or update of pin_hash on konto
  for each row execute function konto_passwort_merken();

-- ---------------------------------------------------------------------
--  Bekannte Geräte (nur für den zweiten Schritt des Gesamt-Admins)
-- ---------------------------------------------------------------------
create table vertrautes_geraet (
  token_hash  text primary key,
  konto_id    bigint not null references konto (id) on delete cascade,
  angelegt    timestamptz not null default now(),
  zuletzt     timestamptz not null default now()
);
create index vertrautes_geraet_konto on vertrautes_geraet (konto_id);
alter table vertrautes_geraet enable row level security;
revoke all on vertrautes_geraet from public, anonymous, authenticated;

-- Ist eines der mitgeschickten Geräteschlüssel (durch Komma getrennt) für das Konto bekannt?
create or replace function geraet_vertraut(p_konto bigint, p_tokens text) returns boolean
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_h text[];
begin
  if coalesce(p_tokens, '') = '' then return false; end if;
  select array_agg(token_hash(t)) into v_h
    from (select trim(t) as t from unnest(string_to_array(left(p_tokens, 2000), ',')) t limit 20) x where t <> '';
  update vertrautes_geraet set zuletzt = now() where konto_id = p_konto and token_hash = any (coalesce(v_h, '{}'));
  return found;
end $$;

-- Neues Gerät merken (höchstens 10 je Konto, unbenutzte fallen nach 180 Tagen weg)
create or replace function geraet_merken(p_konto bigint) returns text
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  t text := encode(gen_random_bytes(24), 'hex');
begin
  delete from vertrautes_geraet where zuletzt < now() - interval '180 days';
  insert into vertrautes_geraet (token_hash, konto_id) values (token_hash(t), p_konto);
  delete from vertrautes_geraet where konto_id = p_konto and token_hash in (
    select token_hash from vertrautes_geraet where konto_id = p_konto order by zuletzt desc offset 10);
  return t;
end $$;

-- Braucht dieses Konto auf diesem Gerät zusätzlich den E-Mail-Code?
create or replace function admin_zweiter_schritt(p_konto bigint, p_tokens text) returns boolean
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  return exists (select 1 from konto where id = p_konto and gesamt_admin and email is not null and email_bestaetigt_am is not null)
     and not geraet_vertraut(p_konto, p_tokens);
end $$;

-- Sperre ins Änderungsprotokoll (für Glocke und Mehr › Änderungsprotokoll)
create or replace function sperre_merken(p_konto bigint, p_standort bigint, p_bis timestamptz) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  select null, 'Anmeldung', null, st.organisation_id, st.id, 'sperre', p_konto::text, 'aendern',
         jsonb_build_object('gesperrt_bis', null), jsonb_build_object('gesperrt_bis', p_bis), 'lang'
    from standort st where st.id = p_standort;
$$;

-- ---------------------------------------------------------------------
--  1. E-Mail-Nachweis nur mit bestätigter Adresse und ohne Neon-Auth-Passwort (ab 22.16.1)
-- ---------------------------------------------------------------------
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

-- ---------------------------------------------------------------------
--  2.–5. Anmelden mit Name/Kachel und Passwort
-- ---------------------------------------------------------------------
drop function if exists anmelden(bigint, text, bigint, text, text, boolean);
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

drop function if exists anmelden_umstieg(bigint, text, text, bigint, text, text, boolean);
create or replace function anmelden_umstieg(p_standort bigint, p_pin text, p_neu text, p_konto bigint default null, p_name text default null,
                                            p_geraet text default 'handy', p_bleiben boolean default true, p_geraet_token text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v    jsonb;
  v_k  bigint;
  v_f  text;
  v_s  jsonb;
  v_t  text;
begin
  v := anmelden(p_standort, p_pin, p_konto, p_name, p_geraet, p_bleiben, p_geraet_token);
  if not coalesce((v ->> 'umstieg')::boolean, false) then return v; end if;   -- falsch, gesperrt, zweiter Schritt oder schon gültig
  v_k := (v ->> 'konto_id')::bigint;
  v_f := pin_fehler(v_k, p_neu);
  if v_f is not null then return v || jsonb_build_object('fehler', v_f); end if;
  update konto set pin_hash = crypt(p_neu, gen_salt('bf', 8)), fehlversuche = 0, gesperrt_bis = null where id = v_k;
  delete from sitzung where konto_id = v_k;
  v_s := sitzung_erzeugen(v_k, p_geraet, p_bleiben);
  if exists (select 1 from konto where id = v_k and gesamt_admin) and not geraet_vertraut(v_k, p_geraet_token) then v_t := geraet_merken(v_k); end if;
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(v_k))
         || case when v_t is not null then jsonb_build_object('geraet_token', v_t) else '{}'::jsonb end;
end $$;

-- ---------------------------------------------------------------------
--  Anmelden per E-Mail-Code: hebt eine Sperre auf (sitzung_erzeugen).
--  Gesamt-Admin auf neuem Gerät: zusätzlich das Passwort (p_passwort).
-- ---------------------------------------------------------------------
drop function if exists anmelden_email(text, text, boolean, text);
create or replace function anmelden_email(p_token text, p_geraet text default 'handy', p_bleiben boolean default true, p_pin text default null,
                                          p_geraet_token text default null, p_passwort text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_n  jsonb;
  k    konto;
  v_f  text;
  v_s  jsonb;
  v_t  text;
  v_pw boolean := false;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  v_n := email_nachweis(p_token);
  if v_n is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  select * into k from konto where email = v_n ->> 'email';
  if k.id is null then
    return jsonb_build_object('ok', false, 'fehler',
      'Zu dieser E-Mail gibt es noch kein Konto. Melde dich einmal mit Name und Passwort (oder deinem Einladungscode) an und hinterlege sie dann unter deinem Namen oben rechts.');
  end if;
  if not k.aktiv or nur_sportler_deaktiviert(k.id) then
    return jsonb_build_object('ok', false, 'fehler', 'Der Zugang ist deaktiviert – bitte den Werkstatt-Manager fragen.');
  end if;
  if admin_zweiter_schritt(k.id, p_geraet_token) then
    v_pw := coalesce(p_passwort, '') <> '' and k.pin_hash is not null and crypt(p_passwort, k.pin_hash) = k.pin_hash;
    if not v_pw then
      if coalesce(p_passwort, '') <> '' then
        update konto set fehlversuche = fehlversuche + 1 where id = k.id;
        return jsonb_build_object('ok', false, 'fehler', 'Passwort falsch.');
      end if;
      return jsonb_build_object('ok', false, 'fehler',
        'Auf einem neuen Gerät meldet sich der Gesamt-Admin mit Passwort und E-Mail-Code an. Bitte zuerst Name und Passwort eingeben. ' ||
        'Passwort vergessen? Auf einem bekannten Gerät mit E-Mail-Code ein neues festlegen, sonst notfall_code im Neon SQL-Editor.');
    end if;
  end if;
  if coalesce(p_pin, '') <> '' then
    v_f := pin_fehler(k.id, p_pin);
    if v_f is not null then return jsonb_build_object('ok', false, 'fehler', v_f); end if;
    update konto set pin_hash = crypt(p_pin, gen_salt('bf', 8)) where id = k.id;
    delete from einladung where konto_id = k.id;
  end if;
  update konto set email_bestaetigt_am = coalesce(email_bestaetigt_am, now()), auth_user_id = v_n ->> 'auth_user_id'
   where id = k.id;
  v_s := sitzung_erzeugen(k.id, p_geraet, p_bleiben);
  if k.gesamt_admin and not geraet_vertraut(k.id, p_geraet_token) then v_t := geraet_merken(k.id); end if;
  return jsonb_build_object('ok', true) || v_s || jsonb_build_object('konto', konto_info(k.id))
         || case when v_t is not null then jsonb_build_object('geraet_token', v_t) else '{}'::jsonb end;
end $$;

-- ---------------------------------------------------------------------
--  6. Entsperren ohne neues Passwort
-- ---------------------------------------------------------------------
create or replace function konto_entsperren(p_konto bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  k  konto;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  select * into k from konto where id = p_konto;
  if k.id is null then raise exception 'Unbekanntes Konto'; end if;
  if k.gesamt_admin then raise exception 'Den Gesamt-Admin entsperrt der E-Mail-Code (oder notfall_code im Neon SQL-Editor)'; end if;
  if not ist_admin() then perform konto_verwaltbar(p_konto); end if;
  update konto set fehlversuche = 0, gesperrt_bis = null where id = p_konto;
  delete from fehlversuch where art = 'sperre:' || p_konto;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, vorher, nachher, stufe)
  values (ich_id(), ich_name(), case when ist_admin() then 'admin' else meine_rolle() end, akt_org(), akt_standort(), 'sperre', p_konto::text, 'loeschen',
          jsonb_build_object('gesperrt_bis', k.gesperrt_bis), null, 'lang');
end $$;

-- Konten-Liste: zusätzlich gesperrt_bis
create or replace function konten_liste() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_org bigint := (select organisation_id from standort where id = v_st);
begin
  return coalesce((
    select jsonb_agg(z order by array_position(array['admin', 'manager', 'trainer', 'geschaeftsstelle', 'sportler'], z ->> 'rolle'),
                                lower(z ->> 'name'))
      from (
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', x.rollen[1], 'rollen', to_jsonb(x.rollen), 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', k.sportler_id,
                                  'gesperrt', coalesce(k.gesperrt_bis > now(), false),
                                  'gesperrt_bis', case when k.gesperrt_bis > now() then k.gesperrt_bis end,
                                  'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null,
                                  'org_manager', coalesce(m.org_manager, false)) as z
          from konto k
          cross join lateral (select rollen_von(k.id, v_st) as rollen) x
          left join einladung e on e.konto_id = k.id
          left join mitglied m on m.konto_id = k.id and m.organisation_id = v_org
         where not k.gesamt_admin and cardinality(x.rollen) > 0
        union all
        select jsonb_build_object('id', k.id, 'name', k.name, 'rolle', 'admin', 'rollen', '["admin"]'::jsonb, 'aktiv', k.aktiv,
                                  'pin_gesetzt', k.pin_hash is not null, 'einladung_bis', e.gueltig_bis,
                                  'zuletzt', k.zuletzt, 'sportler_id', null, 'gesperrt', coalesce(k.gesperrt_bis > now(), false),
                                  'gesperrt_bis', case when k.gesperrt_bis > now() then k.gesperrt_bis end,
                                  'email', k.email, 'email_bestaetigt', k.email_bestaetigt_am is not null, 'org_manager', false)
          from konto k
          left join einladung e on e.konto_id = k.id
         where k.gesamt_admin
      ) x), '[]'::jsonb);
end $$;

-- Glocke: zusätzlich Sperren der letzten 7 Tage (nur Gesamt-Admin und Werkstatt-Manager)
create or replace function glocke() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'zeit' desc) from (
    select jsonb_build_object('zeit', p.zeit, 'art', 'beitritt', 'name', p.nachher ->> 'name', 'link', p.nachher ->> 'link',
                              'neu', coalesce((p.nachher ->> 'neu')::boolean, false), 'sportler_id', p.objekt::bigint) as x
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'beitritt' and zeit > now() - interval '30 days'
             order by zeit desc limit 30) p
    union all
    select jsonb_build_object('zeit', p.zeit, 'art', 'gesperrt', 'name', k.name, 'bis', p.nachher ->> 'gesperrt_bis', 'konto_id', k.id)
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'sperre' and aktion = 'aendern' and zeit > now() - interval '7 days'
             order by zeit desc limit 20) p
      join konto k on k.id = p.objekt::bigint
     where rolle_in('admin', 'manager')
    union all
    select jsonb_build_object('zeit', p.seit, 'art', 'partner', 'name', o.name)
      from partnerschaft p join organisation o on o.id = case when p.org_a = v_org then p.org_b else p.org_a end
     where v_org in (p.org_a, p.org_b) and p.beendet_am is null and p.seit > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', l.verliehen_am, 'art', 'leihe_angenommen', 'name', o.name,
                              'anzahl', (select count(*) from leihe_teil t where t.leihe_id = l.id and not t.eigenes_teil))
      from leihe l join organisation o on o.id = l.entleiher_org
     where l.eigentuemer_org = v_org and l.verliehen_am > now() - interval '30 days' and l.status <> 'angeboten'
    union all
    select jsonb_build_object('zeit', l.zurueck_am, 'art', 'leihe_zurueck', 'name', o.name)
      from leihe l join organisation o on o.id = l.eigentuemer_org
     where l.entleiher_org = v_org and l.zurueck_am > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', (l.wunsch_rueckgabe - 7)::timestamptz, 'art', 'leihe_bald', 'name',
                              (select name from organisation where id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end),
                              'datum', l.wunsch_rueckgabe, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end)
      from leihe l
     where v_org in (l.eigentuemer_org, l.entleiher_org) and l.status in ('verliehen', 'rueckgabe_gemeldet')
       and l.wunsch_rueckgabe between (now() at time zone 'Europe/Berlin')::date and (now() at time zone 'Europe/Berlin')::date + 7
  ) y), '[]'::jsonb);
end $$;

-- Änderungsprotokoll: die neue Spalte passwort nicht mitschreiben (wie pin_hash)
create or replace function protokoll_schreiben()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_alt   jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_neu   jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_z     jsonb := coalesce(v_neu, v_alt);
  v_weg   text[] := array['geaendert_am', 'pin_hash', 'fehlversuche', 'gesperrt_bis', 'zuletzt', 'neu_gesehen', 'logo', 'fuss_logo',
                          'daten', 'vorschau', 'token_hash', 'passwort'];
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
end $function$;


-- ---------------------------------------------------------------------
--  Rechte: nur gezielt für die App (anonymous), nie für authenticated
-- ---------------------------------------------------------------------
revoke execute on function konto_passwort_merken(), geraet_vertraut(bigint, text), geraet_merken(bigint),
  admin_zweiter_schritt(bigint, text), sperre_merken(bigint, bigint, timestamptz), email_nachweis(text)
  from public, anonymous, authenticated;
revoke execute on function
  anmelden(bigint, text, bigint, text, text, boolean, text),
  anmelden_umstieg(bigint, text, text, bigint, text, text, boolean, text),
  anmelden_email(text, text, boolean, text, text, text),
  konto_entsperren(bigint), konten_liste(), glocke()
  from public, authenticated;
grant execute on function
  anmelden(bigint, text, bigint, text, text, boolean, text),
  anmelden_umstieg(bigint, text, text, bigint, text, text, boolean, text),
  anmelden_email(text, text, boolean, text, text, text),
  konto_entsperren(bigint), konten_liste(), glocke()
  to anonymous;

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

-- ---------------------------------------------------------------------
-- 20. Alte Nummern bleiben scanbar (ab 22.12.2)
-- ---------------------------------------------------------------------
-- Der QR-Code trägt die interne ID (uid). Wird eine Nummer geändert, merkt
-- sich code_alt die alte Nummer, damit ältere Etiketten weiter passen.
create or replace function code_alt_merken() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- Feldzugriffe getrennt je Tabelle (PL/pgSQL prüft new.id auch bei „and“)
  if tg_table_name = 'rad' then
    if new.id is distinct from old.id then
      insert into code_alt (code, art, uid, organisation_id)
      values (old.id, 'rad', old.uid, old.organisation_id)
      on conflict (code) do update set art = excluded.art, uid = excluded.uid,
                                       organisation_id = excluded.organisation_id, angelegt = now();
    end if;
  elsif new.nummer is distinct from old.nummer then
    insert into code_alt (code, art, uid, organisation_id)
    values (old.nummer, 'stueck', old.uid, old.organisation_id)
    on conflict (code) do update set art = excluded.art, uid = excluded.uid,
                                     organisation_id = excluded.organisation_id, angelegt = now();
  end if;
  return null;
end $$;
revoke execute on function code_alt_merken() from public, anonymous, authenticated;

drop trigger if exists rad_code_alt on rad;
create trigger rad_code_alt after update of id on rad
  for each row execute function code_alt_merken();
drop trigger if exists stueck_code_alt on stueck;
create trigger stueck_code_alt after update of nummer on stueck
  for each row execute function code_alt_merken();


-- ---------------------------------------------------------------------
-- 21. Inventur nebenbei, Check für mehrere Räder (ab 22.14.0)
-- ---------------------------------------------------------------------
-- Beim Scannen eines Artikels fragt die App nach, wenn er in einem Raum
-- länger als inventur_tage nicht gezählt wurde (0 = aus). Gezählt wird
-- über die vorhandene Funktion inventur(); hier nur die Einstellung.
alter table standort add column inventur_tage integer not null default 90 check (inventur_tage between 0 and 730);

create or replace function inventur_intervall_setzen(p_tage integer)
returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  if p_tage is null or p_tage < 0 or p_tage > 730 then raise exception 'Intervall: 0 (aus) bis 730 Tage'; end if;
  update standort set inventur_tage = p_tage where id = v_st;
end $$;
revoke execute on function inventur_intervall_setzen(integer) from public, anonymous, authenticated;
grant execute on function inventur_intervall_setzen(integer) to anonymous;

-- Check für mehrere Räder auf einmal (ab 22.14.0): je Rad ein Ticket mit
-- demselben Text, alles oder nichts. p_client_id macht den Aufruf
-- wiederholbar (je Rad eine abgeleitete Kennung).
create or replace function tickets_fuer_raeder(p_raeder text[], p_problem text, p_fahrbereit boolean default true,
                                               p_soll_fertig date default null, p_client_id uuid default null)
returns bigint[]
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_r   text;
  v_ids bigint[] := '{}';
  v_n   integer;
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if not rolle_in('admin', 'manager', 'trainer') then raise exception 'Keine Berechtigung'; end if;
  select count(distinct r) into v_n from unnest(coalesce(p_raeder, '{}')) r where nullif(trim(r), '') is not null;
  if v_n = 0 then raise exception 'Keine Räder gewählt'; end if;
  if v_n > 150 then raise exception 'Höchstens 150 Räder auf einmal'; end if;
  for v_r in select distinct r from unnest(p_raeder) r where nullif(trim(r), '') is not null order by 1 loop
    v_ids := v_ids || ticket_anlegen(v_r, p_problem, coalesce(p_fahrbereit, true), p_soll_fertig, false, null, 'Werkstatt',
                                     '[]'::jsonb, null,
                                     case when p_client_id is null then null else md5(p_client_id::text || '|' || v_r)::uuid end);
  end loop;
  return v_ids;
end $$;
revoke execute on function tickets_fuer_raeder(text[], text, boolean, date, uuid) from public, anonymous, authenticated;
grant execute on function tickets_fuer_raeder(text[], text, boolean, date, uuid) to anonymous;

-- ---------------------------------------------------------------------
-- 22. Ticket an den Zuständigen geben, mit Annahme (ab 22.15.0)
-- ---------------------------------------------------------------------
-- Ein Ticket kann dem zuständigen Mechaniker angeboten werden. Erst wenn
-- er annimmt, ist es bei ihm in Arbeit (Urlaub u. ä.). Lehnt er ab, bleibt
-- es offen und wer gefragt hat, sieht das in der Glocke.
alter table ticket add column angefragt_konto_id bigint references konto (id) on delete set null;   -- wartet auf seine Annahme
alter table ticket add column angefragt_von      bigint references konto (id) on delete set null;   -- wer gefragt hat
alter table ticket add column angefragt_am       timestamptz;
alter table ticket add column anfrage_info_am    timestamptz;   -- Push an den Gefragten ist raus
alter table ticket add column abgelehnt_von      text;
alter table ticket add column abgelehnt_am       timestamptz;
create index ticket_angefragt on ticket (angefragt_konto_id) where angefragt_konto_id is not null;

-- Übernimmt jemand das Ticket (oder ist es fertig), ist die Anfrage erledigt
create or replace function ticket_uebernahme() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- Vom Sportler gemeldet: erst bestätigen, dann übernehmen (ab 21.13.0)
  if new.status = 'angenommen' and old.status = 'offen' and new.bestaetigt_am is null then
    raise exception 'Erst bestätigen: Schritte mit Arbeitszeit eintragen, dann „Bestätigen“';
  end if;
  if new.uebernommen_von is distinct from old.uebernommen_von and new.uebernommen_von is not null then
    new.uebernommen_von := coalesce(ich_name(), new.uebernommen_von);
  end if;
  -- ab 22.15.0
  if new.status <> 'offen' and new.angefragt_konto_id is not null then
    new.angefragt_konto_id := null;
  end if;
  return new;
end $$;

-- Ticket dem Mechaniker anbieten (Manager/Trainer dieses Standorts).
-- Fragt man sich selbst, ist es gleich bei einem in Arbeit.
create or replace function ticket_anfragen(p_ticket bigint, p_konto bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_t  ticket;
begin
  select * into v_t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Unbekanntes Ticket'; end if;
  if v_t.status <> 'offen' then raise exception 'Das Ticket ist schon in Arbeit oder abgeschlossen'; end if;
  if v_t.bestaetigt_am is null then raise exception 'Erst bestätigen, dann weitergeben'; end if;
  if not exists (select 1 from konto k where k.id = p_konto and k.aktiv and rollen_von(k.id, v_st) && array['manager', 'trainer']) then
    raise exception 'Nur an Werkstatt-Personen dieses Standorts';
  end if;
  if p_konto = ich_id() then
    update ticket set status = 'angenommen', uebernommen_von = ich_name(), angefragt_konto_id = null where id = p_ticket;
    return;
  end if;
  update ticket set angefragt_konto_id = p_konto, angefragt_von = ich_id(), angefragt_am = now(),
                    anfrage_info_am = null, abgelehnt_von = null, abgelehnt_am = null
   where id = p_ticket;
end $$;

-- Antwort des Gefragten: annehmen (in Arbeit bei ihm) oder ablehnen (bleibt offen).
-- Andere aus der Werkstatt können die Anfrage nur zurückziehen (p_annehmen = false).
create or replace function ticket_anfrage_antwort(p_ticket bigint, p_annehmen boolean) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_arbeiten();
  v_t  ticket;
begin
  select * into v_t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Unbekanntes Ticket'; end if;
  if v_t.angefragt_konto_id is null or v_t.status <> 'offen' then raise exception 'Keine offene Anfrage zu diesem Ticket'; end if;
  if coalesce(p_annehmen, false) then
    if v_t.angefragt_konto_id <> ich_id() then raise exception 'Annehmen kann nur, wer gefragt wurde'; end if;
    update ticket set status = 'angenommen', uebernommen_von = ich_name(), angefragt_konto_id = null where id = p_ticket;
  elsif v_t.angefragt_konto_id = ich_id() then
    update ticket set angefragt_konto_id = null, abgelehnt_von = ich_name(), abgelehnt_am = now() where id = p_ticket;
  else
    update ticket set angefragt_konto_id = null where id = p_ticket;   -- zurückgezogen
  end if;
end $$;

-- Push an den Gefragten (Lauf alle 30 Minuten, nur neue Anfragen der letzten 3 Tage)
create or replace function push_anfrage_faellig()
returns table (ticket_id bigint, problem text, objekt text, von text, konto_id bigint,
               standort_id bigint, standort_name text, mehrere boolean, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select t.id, t.problem,
         coalesce(nullif(trim(r.bezeichnung), ''), t.rad_id,
                  (select min(s.typ || coalesce(' · ' || s.marke, '')) from ticket_stueck ts join stueck s on s.nummer = ts.nummer
                    where ts.ticket_id = t.id)),
         (select name from konto where id = t.angefragt_von),
         k.id, t.standort_id, st.name,
         (select count(distinct kr.standort_id) from konto_rolle kr where kr.konto_id = k.id and kr.rolle in ('manager', 'trainer')) > 1,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = k.id)
    from ticket t
    join konto k on k.id = t.angefragt_konto_id and k.aktiv
    join standort st on st.id = t.standort_id and st.aktiv
    left join rad r on r.id = t.rad_id
   where t.status = 'offen' and t.anfrage_info_am is null and t.angefragt_am > now() - interval '3 days'
     and push_darf(k.id, t.standort_id, 'tickets')
     and exists (select 1 from push_geraet g where g.konto_id = k.id)
   order by t.id;
$$;
create or replace function push_anfrage_erledigt(p_ticket bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update ticket set anfrage_info_am = now() where id = p_ticket and anfrage_info_am is null;
$$;

-- Glocke: neue Arten „anfrage“ (an mich) und „anfrage_abgelehnt“ (meine Anfrage)
create or replace function glocke() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_org bigint := akt_org();
begin
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_org is null or not rolle_in('admin', 'manager', 'trainer', 'geschaeftsstelle') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'zeit' desc) from (
    select jsonb_build_object('zeit', p.zeit, 'art', 'beitritt', 'name', p.nachher ->> 'name', 'link', p.nachher ->> 'link',
                              'neu', coalesce((p.nachher ->> 'neu')::boolean, false), 'sportler_id', p.objekt::bigint) as x
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'beitritt' and zeit > now() - interval '30 days'
             order by zeit desc limit 30) p
    union all
    select jsonb_build_object('zeit', p.zeit, 'art', 'gesperrt', 'name', k.name, 'bis', p.nachher ->> 'gesperrt_bis', 'konto_id', k.id)
      from (select * from protokoll
             where organisation_id = v_org and tabelle = 'sperre' and aktion = 'aendern' and zeit > now() - interval '7 days'
             order by zeit desc limit 20) p
      join konto k on k.id = p.objekt::bigint
     where rolle_in('admin', 'manager')
    union all
    -- An mich angefragte Tickets (ab 22.15.0): warten auf meine Annahme
    select jsonb_build_object('zeit', t.angefragt_am, 'art', 'anfrage', 'ticket', t.id, 'problem', t.problem,
                              'name', (select name from konto where id = t.angefragt_von), 'objekt', coalesce(r.bezeichnung, t.rad_id))
      from ticket t left join rad r on r.id = t.rad_id
     where t.angefragt_konto_id = ich_id() and t.status = 'offen' and t.standort_id = akt_standort()
    union all
    -- Meine Anfrage wurde abgelehnt (7 Tage, solange das Ticket offen ist)
    select jsonb_build_object('zeit', t.abgelehnt_am, 'art', 'anfrage_abgelehnt', 'ticket', t.id, 'problem', t.problem,
                              'name', t.abgelehnt_von, 'objekt', coalesce(r.bezeichnung, t.rad_id))
      from ticket t left join rad r on r.id = t.rad_id
     where t.angefragt_von = ich_id() and t.angefragt_konto_id is null and t.abgelehnt_am > now() - interval '7 days'
       and t.status = 'offen' and t.standort_id = akt_standort()
    union all
    select jsonb_build_object('zeit', p.seit, 'art', 'partner', 'name', o.name)
      from partnerschaft p join organisation o on o.id = case when p.org_a = v_org then p.org_b else p.org_a end
     where v_org in (p.org_a, p.org_b) and p.beendet_am is null and p.seit > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', l.verliehen_am, 'art', 'leihe_angenommen', 'name', o.name,
                              'anzahl', (select count(*) from leihe_teil t where t.leihe_id = l.id and not t.eigenes_teil))
      from leihe l join organisation o on o.id = l.entleiher_org
     where l.eigentuemer_org = v_org and l.verliehen_am > now() - interval '30 days' and l.status <> 'angeboten'
    union all
    select jsonb_build_object('zeit', l.zurueck_am, 'art', 'leihe_zurueck', 'name', o.name)
      from leihe l join organisation o on o.id = l.eigentuemer_org
     where l.entleiher_org = v_org and l.zurueck_am > now() - interval '30 days'
    union all
    select jsonb_build_object('zeit', (l.wunsch_rueckgabe - 7)::timestamptz, 'art', 'leihe_bald', 'name',
                              (select name from organisation where id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end),
                              'datum', l.wunsch_rueckgabe, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end)
      from leihe l
     where v_org in (l.eigentuemer_org, l.entleiher_org) and l.status in ('verliehen', 'rueckgabe_gemeldet')
       and l.wunsch_rueckgabe between (now() at time zone 'Europe/Berlin')::date and (now() at time zone 'Europe/Berlin')::date + 7
  ) y), '[]'::jsonb);
end $$;

revoke execute on function ticket_anfragen(bigint, bigint), ticket_anfrage_antwort(bigint, boolean), glocke()
  from public, anonymous, authenticated;
grant execute on function ticket_anfragen(bigint, bigint), ticket_anfrage_antwort(bigint, boolean), glocke() to anonymous;
-- nur für den Benachrichtigungs-Lauf (Datenbank-Eigentümer)
revoke execute on function push_anfrage_faellig(), push_anfrage_erledigt(bigint) from public, anonymous, authenticated;

-- ---------------------------------------------------------------------
-- 23. Team-Einladung per Link, Leih-Link für Nicht-Partner (ab 22.16.0)
-- ---------------------------------------------------------------------
-- Team-Einladung per Link: Die Person öffnet den Link und richtet den
-- Zugang mit der eigenen E-Mail ein (statt Code abzutippen). Einmalig, 7 Tage.
-- Leih-Link: Räder einer Werkstatt anbieten, die noch kein Partner ist.
-- Deren Werkstatt-Manager öffnet den Link, damit sind beide Partner und
-- die Räder gleich bei ihm (einmalig, 14 Tage).
alter table einladungslink add column daten jsonb;   -- Leih-Link: {"raeder": [...], "wunsch": "…", "notiz": "…"}

create or replace function team_link(p_rolle text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_manager();
  v_id  bigint;
  v_bis timestamptz := now() + interval '7 days';
begin
  if p_rolle is null or p_rolle not in ('trainer', 'geschaeftsstelle', 'manager') then raise exception 'Unbekannte Rolle'; end if;
  if p_rolle = 'manager' and not ist_admin() then raise exception 'Werkstatt-Manager lädt nur der Gesamt-Admin ein'; end if;
  insert into einladungslink (organisation_id, art, token_hash, standort_id, rolle, einmalig, angelegt_von, gueltig_bis)
  values ((select organisation_id from standort where id = v_st), 'team', 'neu:' || gen_random_uuid(), v_st, p_rolle, true, ich_id(), v_bis)
  returning id into v_id;
  update einladungslink set token_hash = token_hash(link_token(v_id)) where id = v_id;
  return jsonb_build_object('token', link_token(v_id), 'gueltig_bis', v_bis, 'rolle', p_rolle);
end $$;

create or replace function leih_link(p_raeder text[], p_wunsch date default null, p_notiz text default null) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_id  bigint;
  v_x   text;
  v_bis timestamptz := now() + interval '14 days';
begin
  select coalesce(array_agg(distinct x), '{}') into p_raeder from unnest(coalesce(p_raeder, '{}')) x where nullif(trim(x), '') is not null;
  if cardinality(p_raeder) = 0 then raise exception 'Bitte mindestens ein Rad wählen'; end if;
  select string_agg(x, ', ') into v_x from unnest(p_raeder) x
   where not exists (select 1 from rad r where r.id = x and r.standort_id = v_st and r.aktiv);
  if v_x is not null then raise exception 'Unbekanntes oder inaktives Rad: %', v_x; end if;
  select string_agg(t.rad_id, ', ') into v_x from leihe_teil t join leihe l on l.id = t.leihe_id
   where t.rad_id = any (p_raeder) and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet');
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  if p_wunsch is not null and p_wunsch < (now() at time zone 'Europe/Berlin')::date then
    raise exception 'Das Rückgabedatum liegt in der Vergangenheit';
  end if;
  insert into einladungslink (organisation_id, art, token_hash, standort_id, einmalig, angelegt_von, gueltig_bis, daten)
  values ((select organisation_id from standort where id = v_st), 'leih', 'neu:' || gen_random_uuid(), v_st, true, ich_id(), v_bis,
          jsonb_build_object('raeder', to_jsonb(p_raeder), 'wunsch', p_wunsch, 'notiz', nullif(trim(coalesce(p_notiz, '')), '')))
  returning id into v_id;
  update einladungslink set token_hash = token_hash(link_token(v_id)) where id = v_id;
  return jsonb_build_object('token', link_token(v_id), 'gueltig_bis', v_bis);
end $$;

-- Link prüfen: jetzt auch Team- und Leih-Links
create or replace function link_pruefen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  l  einladungslink;
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  return jsonb_build_object('ok', true, 'art', l.art, 'rolle', case when l.art = 'team' then l.rolle end,
    'organisation', (select name from organisation where id = l.organisation_id),
    'standort', (select name from standort where id = l.standort_id),
    'name', (select name from sportler where id = l.sportler_id),
    'hat_pin', exists (select 1 from konto where sportler_id = l.sportler_id and pin_hash is not null),
    'raeder', case when l.art = 'leih' then
                (select jsonb_agg(jsonb_build_object('bezeichnung', r.bezeichnung, 'typ', r.typ) order by r.id)
                   from rad r where r.id in (select jsonb_array_elements_text(l.daten -> 'raeder'))) end,
    'wunsch', l.daten ->> 'wunsch', 'notiz', l.daten ->> 'notiz');
end $$;

-- Team-Link einlösen: mit E-Mail-Nachweis (wie beim Gruppen-Link). Gibt es
-- die E-Mail schon, bekommt dieses Konto die Rolle dazu.
create or replace function team_link_einloesen(p_token text, p_auth text, p_name text default null,
                                               p_geraet text default 'handy', p_bleiben boolean default true)
returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  l       einladungslink;
  v_n     jsonb;
  v_mail  text;
  k       konto;
  v_name  text := trim(coalesce(p_name, ''));
begin
  if zu_viele_versuche() then
    return jsonb_build_object('ok', false, 'fehler', 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.');
  end if;
  l := link_finden(p_token);
  if l.id is null or l.art <> 'team' then
    perform fehlversuch_merken('code');
    return jsonb_build_object('ok', false, 'fehler', 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.');
  end if;
  v_n := email_nachweis(p_auth);
  if v_n is null then
    return jsonb_build_object('ok', false, 'fehler', 'Der Code ist abgelaufen – bitte einen neuen anfordern.');
  end if;
  v_mail := v_n ->> 'email';
  select * into k from konto where email = v_mail;
  if k.id is not null then
    if k.gesamt_admin then return jsonb_build_object('ok', false, 'fehler', 'Dieses Konto ist schon Gesamt-Admin.'); end if;
  else
    if v_name = '' or length(v_name) > 60 or v_name !~ '\s' then
      return jsonb_build_object('ok', false, 'fehler', 'Bitte Vor- und Nachnamen eingeben.');
    end if;
    if name_vergeben(l.standort_id, v_name) then
      return jsonb_build_object('ok', false, 'fehler', 'Den Namen gibt es hier schon. Bitte mit Zusatz eingeben (z. B. Anfangsbuchstabe).');
    end if;
    insert into konto (name, email, email_bestaetigt_am, auth_user_id) values (v_name, v_mail, now(), v_n ->> 'auth_user_id')
    returning * into k;
  end if;
  update konto set aktiv = true, email_bestaetigt_am = coalesce(email_bestaetigt_am, now()),
                   auth_user_id = coalesce(auth_user_id, v_n ->> 'auth_user_id')
   where id = k.id;
  insert into konto_rolle (konto_id, standort_id, rolle) values (k.id, l.standort_id, l.rolle) on conflict do nothing;
  update einladungslink set benutzt_am = now(), zuletzt_benutzt = now() where id = l.id;
  insert into protokoll (konto_id, konto_name, rolle, organisation_id, standort_id, tabelle, objekt, aktion, nachher, stufe)
  values (k.id, k.name, l.rolle, l.organisation_id, l.standort_id, 'beitritt', k.id::text, 'anlegen',
          jsonb_build_object('name', k.name, 'link', 'team', 'neu', false), 'lang');
  return jsonb_build_object('ok', true) || sitzung_erzeugen(k.id, p_geraet, p_bleiben) || jsonb_build_object('konto', konto_info(k.id));
end $$;

-- Leih-Link annehmen (Werkstatt-Manager der anderen Organisation): verbindet
-- als Partner und übernimmt die Räder gleich an den gewählten Standort.
create or replace function leih_link_annehmen(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  v_org  bigint := akt_org();
  l      einladungslink;
  v_r    text[];
  v_x    text;
  v_id   bigint;
begin
  if zu_viele_versuche() then raise exception 'Zu viele Versuche – bitte in ein paar Minuten noch einmal.'; end if;
  l := link_finden(p_token);
  if l.id is null or l.art <> 'leih' then
    perform fehlversuch_merken('code');
    raise exception 'Der Link ist abgelaufen oder ungültig – bitte einen neuen anfordern.';
  end if;
  if l.organisation_id = v_org then raise exception 'Das sind eure eigenen Räder'; end if;
  if (select status from organisation where id = l.organisation_id) = 'gesperrt' then raise exception 'Diese Organisation ist gesperrt'; end if;
  select array_agg(x) into v_r from jsonb_array_elements_text(l.daten -> 'raeder') x;
  select string_agg(x, ', ') into v_x from unnest(v_r) x
   where not exists (select 1 from rad r where r.id = x and r.organisation_id = l.organisation_id and r.aktiv)
      or exists (select 1 from leihe_teil t join leihe e on e.id = t.leihe_id
                  where t.rad_id = x and e.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet'));
  if v_x is not null then raise exception 'Nicht mehr verfügbar: % – bitte einen neuen Link anfordern', v_x; end if;
  if not ist_partner(l.organisation_id) then
    insert into partnerschaft (org_a, org_b, angelegt_von)
    values (least(v_org, l.organisation_id), greatest(v_org, l.organisation_id), ich_id());
  end if;
  insert into leihe (eigentuemer_org, entleiher_org, entleiher_standort_id, fahrer_sportler_id, wunsch_rueckgabe, notiz,
                     angelegt_von, status, verliehen_am)
  values (l.organisation_id, v_org, v_st,
          case when cardinality(v_r) = 1 then (select sportler_id from zuordnung where rad_id = v_r[1] and gueltig_bis is null) end,
          (l.daten ->> 'wunsch')::date, l.daten ->> 'notiz', l.angelegt_von, 'verliehen', now())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select v_id, x from unnest(v_r) x;
  update einladungslink set benutzt_am = now(), zuletzt_benutzt = now(), leihe_id = v_id where id = l.id;
  return jsonb_build_object('ok', true, 'leihe', v_id, 'anzahl', cardinality(v_r),
                            'organisation', (select name from organisation where id = l.organisation_id));
end $$;

revoke execute on function team_link(text), leih_link(text[], date, text), link_pruefen(text),
  team_link_einloesen(text, text, text, text, boolean), leih_link_annehmen(text)
  from public, anonymous, authenticated;
grant execute on function team_link(text), leih_link(text[], date, text), link_pruefen(text),
  team_link_einloesen(text, text, text, text, boolean), leih_link_annehmen(text)
  to anonymous;

-- ---------------------------------------------------------------------
-- 24. Verleihen Teil 2 (ab 22.17.0)
-- ---------------------------------------------------------------------
-- Einzelstücke ohne Rad verleihen (leihe_teil.stueck_nummer), eigene Teile
-- des Entleihers am Leihrad (gehen bei der Rückgabe in seine Werkstatt
-- zurück), Ticket an den Eigentümer abgeben, Eigentum übertragen
-- (Eigentümer bietet an, Partner nimmt an), Erinnerung an den Rückgabe-
-- wunsch und Hinweis an den Gesamt-Admin bei neuer Werkstatt (Push).

alter table leihe add column eigentum_angeboten_am  timestamptz;   -- Eigentümer bietet an, das Geliehene ganz zu übernehmen
alter table leihe add column eigentum_angeboten_von bigint references konto (id) on delete set null;
alter table leihe drop constraint leihe_status_check;
alter table leihe add constraint leihe_status_check
  check (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet', 'zurueck', 'abgelehnt', 'zurueckgezogen', 'uebertragen'));
alter table ticket add column abgegeben_an bigint references ticket (id) on delete set null;   -- an den Eigentümer abgegeben
alter table organisation add column admin_info_am timestamptz;   -- Push an den Gesamt-Admin (neue Werkstatt) ist raus

-- Lagerort „Werkstatt“ des Standorts, sonst der erste aktive
create or replace function werkstatt_ort(p_st bigint) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select name from lagerort where standort_id = p_st and name = 'Werkstatt' and aktiv),
                  (select min(name) from lagerort where standort_id = p_st and aktiv), 'Werkstatt');
$$;

-- Ist ein Einzelstück gerade verliehen oder angeboten?
create or replace function stueck_verliehen(p_nummer text) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from leihe_teil t join leihe l on l.id = t.leihe_id
                  where t.stueck_nummer = p_nummer and not t.eigenes_teil
                    and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet'));
$$;

-- Verleihen: jetzt auch Einzelstücke (nicht am Rad, nicht ausgemustert, keinem Sportler fest zugeordnet)
drop function leihe_anbieten(bigint, text[], date, text);
create or replace function leihe_anbieten(p_partner bigint, p_raeder text[], p_wunsch date default null, p_notiz text default null,
                                          p_stuecke text[] default null)
returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht_arbeiten();
  v_org bigint := akt_org();
  v_r   text[] := coalesce(p_raeder, '{}');
  v_s   text[] := coalesce(p_stuecke, '{}');
  v_id  bigint;
  v_x   text;
begin
  if not ist_partner(p_partner) then raise exception 'Keine Partnerschaft mit dieser Organisation'; end if;
  if cardinality(v_r) + cardinality(v_s) = 0 then raise exception 'Bitte mindestens ein Rad oder Ausrüstungsteil wählen'; end if;
  select string_agg(x, ', ') into v_x from unnest(v_r) x
   where not exists (select 1 from rad r where r.id = x and r.standort_id = v_st and r.aktiv);
  if v_x is not null then raise exception 'Unbekanntes oder inaktives Rad: %', v_x; end if;
  select string_agg(t.rad_id, ', ') into v_x from leihe_teil t join leihe l on l.id = t.leihe_id
   where t.rad_id = any (v_r) and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet');
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  select string_agg(x, ', ') into v_x from unnest(v_s) x
   where not exists (select 1 from stueck s where s.nummer = x and s.standort_id = v_st and s.ort <> 'ausgemustert');
  if v_x is not null then raise exception 'Unbekanntes oder ausgemustertes Ausrüstungsteil: %', v_x; end if;
  select string_agg(nummer, ', ') into v_x from stueck where nummer = any (v_s) and rad_id is not null;
  if v_x is not null then raise exception 'Erst vom Rad nehmen (oder das Rad verleihen): %', v_x; end if;
  select string_agg(nummer, ', ') into v_x from stueck where nummer = any (v_s) and sportler_id is not null;
  if v_x is not null then raise exception 'Fest einem Sportler zugeordnet: %', v_x; end if;
  select string_agg(x, ', ') into v_x from unnest(v_s) x where stueck_verliehen(x);
  if v_x is not null then raise exception 'Schon verliehen oder angeboten: %', v_x; end if;
  if p_wunsch is not null and p_wunsch < (now() at time zone 'Europe/Berlin')::date then
    raise exception 'Das Rückgabedatum liegt in der Vergangenheit';
  end if;
  insert into leihe (eigentuemer_org, entleiher_org, fahrer_sportler_id, wunsch_rueckgabe, notiz, angelegt_von)
  values (v_org, p_partner,
          case when cardinality(v_r) = 1 then (select sportler_id from zuordnung where rad_id = v_r[1] and gueltig_bis is null) end,
          p_wunsch, nullif(trim(coalesce(p_notiz, '')), ''), ich_id())
  returning id into v_id;
  insert into leihe_teil (leihe_id, rad_id) select distinct v_id, x from unnest(v_r) x;
  insert into leihe_teil (leihe_id, stueck_nummer) select distinct v_id, x from unnest(v_s) x;
  return v_id;
end $$;

-- Eigene Teile des Entleihers von den Leihrädern nehmen (zurück in seine Werkstatt)
create or replace function leihe_teile_abbauen(p_leihe bigint) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_n integer;
begin
  update stueck s set rad_id = null, ort = werkstatt_ort(s.standort_id)
    from leihe l, leihe_teil t
   where l.id = p_leihe and t.leihe_id = l.id and not t.eigenes_teil and t.rad_id is not null and s.rad_id = t.rad_id
     and s.standort_id in (select id from standort where organisation_id = l.entleiher_org);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- Entleiher meldet die Rückgabe (Werkstatt-Manager); seine Teile kommen vom Rad
create or replace function rueckgabe_melden(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'rueckgabe_gemeldet', rueckgabe_gemeldet_am = now(), eigentum_angeboten_am = null, eigentum_angeboten_von = null
   where id = p_leihe and entleiher_org = akt_org() and status = 'verliehen';
  if not found then raise exception 'Keine laufende Leihe'; end if;
  perform leihe_teile_abbauen(p_leihe);
end $$;

-- Eigentümer bestätigt den Empfang bzw. holt direkt zurück (Werkstatt-Manager)
create or replace function rueckgabe_bestaetigen(p_leihe bigint) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  update leihe set status = 'zurueck', zurueck_am = now(), eigentum_angeboten_am = null, eigentum_angeboten_von = null
   where id = p_leihe and eigentuemer_org = akt_org() and status in ('verliehen', 'rueckgabe_gemeldet');
  if not found then raise exception 'Keine laufende Leihe'; end if;
  update fahrerwechsel set status = 'abgelehnt', entschieden_von = ich_id(), entschieden_am = now()
   where leihe_id = p_leihe and status = 'offen';
  perform leihe_teile_abbauen(p_leihe);
end $$;

-- Laufende Leihe eines Rads: zusätzlich, ob das Eigentum angeboten ist
create or replace function rad_leihe(p_rad text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('id', l.id, 'status', l.status,
           'richtung', case when l.eigentuemer_org = akt_org() then 'verliehen' else 'geliehen' end,
           'partner', case when l.eigentuemer_org = akt_org() then e.kuerzel else o.kuerzel end,
           'partner_name', case when l.eigentuemer_org = akt_org() then e.name else o.name end,
           'fahrer', s.name, 'wunsch_rueckgabe', l.wunsch_rueckgabe, 'seit', l.verliehen_am,
           'eigentum_angeboten', l.eigentum_angeboten_am is not null)
    from leihe_teil t
    join leihe l on l.id = t.leihe_id
    join organisation o on o.id = l.eigentuemer_org
    join organisation e on e.id = l.entleiher_org
    left join zuordnung z on z.rad_id = t.rad_id and z.gueltig_bis is null
    left join sportler s on s.id = z.sportler_id
   where t.rad_id = p_rad and not t.eigenes_teil and l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')
     and akt_org() in (l.eigentuemer_org, l.entleiher_org)
   order by l.id desc limit 1;
$$;

-- Alle Leihen aus eigener Sicht: dazu Einzelstücke, Eigentums-Angebot und
-- Tickets der jeweils anderen Seite an den Rädern
create or replace function leihen() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st  bigint := recht('admin', 'manager', 'trainer', 'geschaeftsstelle');
  v_org bigint := akt_org();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', l.id, 'status', l.status, 'richtung', case when l.eigentuemer_org = v_org then 'verliehen' else 'geliehen' end,
             'partner_id', p.id, 'partner', p.name, 'kuerzel', p.kuerzel,
             'standort', (select name from standort where id = l.entleiher_standort_id),
             'wunsch_rueckgabe', l.wunsch_rueckgabe, 'notiz', l.notiz, 'angelegt', l.angelegt, 'verliehen_am', l.verliehen_am,
             'rueckgabe_gemeldet_am', l.rueckgabe_gemeldet_am, 'zurueck_am', l.zurueck_am,
             'eigentum_angeboten', l.eigentum_angeboten_am is not null,
             'raeder', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'bezeichnung', r.bezeichnung, 'typ', r.typ, 'fahrer', s.name)
                                                  order by r.id), '[]'::jsonb)
                          from leihe_teil t join rad r on r.id = t.rad_id
                          left join zuordnung z on z.rad_id = r.id and z.gueltig_bis is null
                          left join sportler s on s.id = z.sportler_id
                         where t.leihe_id = l.id and not t.eigenes_teil),
             'teile', (select coalesce(jsonb_agg(jsonb_build_object('nummer', st.nummer, 'typ', st.typ, 'marke', st.marke, 'detail', st.detail)
                                                 order by st.nummer), '[]'::jsonb)
                         from leihe_teil t join stueck st on st.nummer = t.stueck_nummer
                        where t.leihe_id = l.id and not t.eigenes_teil),
             -- Tickets der anderen Seite an den Rädern (Eigentümer: beim Entleiher; Entleiher: beim Eigentümer)
             'tickets', case when l.status in ('verliehen', 'rueckgabe_gemeldet') then (
                          select coalesce(jsonb_agg(jsonb_build_object('id', tk.id, 'rad_id', tk.rad_id, 'problem', tk.problem,
                                                                       'status', tk.status, 'angelegt', tk.angelegt) order by tk.id), '[]'::jsonb)
                            from ticket tk join leihe_teil t on t.rad_id = tk.rad_id and t.leihe_id = l.id and not t.eigenes_teil
                            join rad r on r.id = t.rad_id
                           where tk.status in ('offen', 'angenommen')
                             and tk.standort_id = case when l.eigentuemer_org = v_org then l.entleiher_standort_id else r.standort_id end)
                        else '[]'::jsonb end,
             'fahrerwechsel', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'rad_id', f.rad_id, 'notiz', f.notiz,
                                                                            'angefragt_am', f.angefragt_am) order by f.id), '[]'::jsonb)
                                 from fahrerwechsel f where f.leihe_id = l.id and f.status = 'offen'))
           order by (l.status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet')) desc, l.id desc)
      from (select * from leihe
             where v_org in (eigentuemer_org, entleiher_org)
               and (status in ('angeboten', 'verliehen', 'rueckgabe_gemeldet') or coalesce(zurueck_am, angelegt) > now() - interval '90 days')
               and not (entleiher_org = v_org and status in ('zurueckgezogen'))
             order by id desc limit 100) l
      join organisation p on p.id = case when l.eigentuemer_org = v_org then l.entleiher_org else l.eigentuemer_org end), '[]'::jsonb);
end $$;

-- Entleiher gibt ein Ticket an einem geliehenen Rad an den Eigentümer ab:
-- dort entsteht ein neues Ticket (bestätigt, beim Zuständigen angefragt,
-- falls es einen gibt), das eigene wird storniert und verweist darauf.
create or replace function ticket_an_eigentuemer(p_ticket bigint) returns bigint
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := recht_arbeiten();
  t        ticket;
  r        rad;
  v_fahrer bigint;
  v_kt     bigint;
  v_zust   bigint;
  v_id     bigint;
  v_wer    text := ich_name();
begin
  select * into t from ticket where id = p_ticket and standort_id = v_st for update;
  if not found then raise exception 'Ticket % nicht gefunden', p_ticket; end if;
  if t.status not in ('offen', 'angenommen') then raise exception 'Ticket ist bereits abgeschlossen'; end if;
  if t.rad_id is null or not rad_hier_geliehen(t.rad_id) then
    raise exception 'Abgeben geht nur bei Tickets an geliehenen Rädern';
  end if;
  select * into r from rad where id = t.rad_id;
  select sportler_id into v_fahrer from zuordnung where rad_id = r.id and gueltig_bis is null;
  v_kt := case when r.eigentuemer_fahrer then v_fahrer else r.eigentuemer_id end;
  -- Zuständig beim Eigentümer: am Rad, sonst beim Fahrer – nur wenn dort Manager/Trainer
  select k.id into v_zust from konto k
   where k.id = coalesce(r.zustaendig_konto_id, (select zustaendig_konto_id from sportler where id = v_fahrer)) and k.aktiv
     and exists (select 1 from konto_rolle kr where kr.konto_id = k.id and kr.standort_id = r.standort_id and kr.rolle in ('manager', 'trainer'));

  insert into ticket (rad_id, fahrer_id, problem, fahrbereit, aufwand, soll_fertig, naechstmoeglich, anlass, kostentraeger_id,
                      arbeitsort, standort_id, angelegt_von, bestaetigt_am, bestaetigt_von, angefragt_konto_id, angefragt_am)
  values (t.rad_id, v_fahrer,
          t.problem || E'\n\nAbgegeben von ' || (select name from organisation where id = akt_org()) || ' (T-' || lpad(t.id::text, 4, '0') || ', ' || v_wer || ')',
          t.fahrbereit, t.aufwand, t.soll_fertig, t.naechstmoeglich, t.anlass, v_kt,
          werkstatt_ort(r.standort_id), r.standort_id, v_wer, now(), v_wer,
          v_zust, case when v_zust is not null then now() end)
  returning id into v_id;

  update ticket_position set status = 'storniert' where ticket_id = p_ticket and status = 'reserviert';
  update ticket set status = 'storniert', storniert_am = now(), storniert_von = v_wer, abgegeben_an = v_id,
                    angefragt_konto_id = null
   where id = p_ticket;
  perform fotos_aufraeumen();
  return v_id;
end $$;

-- Eigentum übertragen: Eigentümer bietet an (oder zieht zurück), der Partner nimmt an.
-- Räder (mit den Teilen daran) und Einzelstücke gehen an den Standort des Entleihers
-- und bekommen dessen Kürzel; die QR-Etiketten (interne ID) gelten weiter.
create or replace function eigentum_anbieten(p_leihe bigint, p_ja boolean default true) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
  v_x  text;
begin
  if p_ja then
    select string_agg('T-' || lpad(tk.id::text, 4, '0'), ', ' order by tk.id) into v_x
      from leihe_teil t join rad r on r.id = t.rad_id join ticket tk on tk.rad_id = r.id and tk.standort_id = r.standort_id
     where t.leihe_id = p_leihe and not t.eigenes_teil and tk.status in ('offen', 'angenommen');
    if v_x is not null then raise exception 'Erst die offenen Tickets bei euch abschließen: %', v_x; end if;
  end if;
  update leihe set eigentum_angeboten_am = case when p_ja then now() end, eigentum_angeboten_von = case when p_ja then ich_id() end
   where id = p_leihe and eigentuemer_org = akt_org() and status = 'verliehen';
  if not found then raise exception 'Keine laufende Leihe'; end if;
end $$;

create or replace function eigentum_annehmen(p_leihe bigint, p_annehmen boolean) returns integer
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st   bigint := recht_manager();
  l      leihe;
  v_ziel bigint;
  v_k    text;
  v_x    text;
  v_alt  text;
  v_neu  text;
  v_i    integer;
  v_n    integer := 0;
begin
  select * into l from leihe where id = p_leihe and entleiher_org = akt_org() and status = 'verliehen'
                                and eigentum_angeboten_am is not null for update;
  if not found then raise exception 'Kein offenes Angebot'; end if;
  if not p_annehmen then
    update leihe set eigentum_angeboten_am = null, eigentum_angeboten_von = null where id = p_leihe;
    return 0;
  end if;
  v_ziel := l.entleiher_standort_id;
  v_k := (select kuerzel from standort where id = v_ziel);
  select string_agg('T-' || lpad(tk.id::text, 4, '0'), ', ' order by tk.id) into v_x
    from leihe_teil t join rad r on r.id = t.rad_id join ticket tk on tk.rad_id = r.id and tk.standort_id = r.standort_id
   where t.leihe_id = p_leihe and not t.eigenes_teil and tk.status in ('offen', 'angenommen');
  if v_x is not null then raise exception 'Beim Eigentümer sind noch Tickets offen: %', v_x; end if;

  perform pg_advisory_xact_lock(hashtext('nummernvergabe'));
  perform set_config('werkstatt.nummer_aendern', 'ja', true);
  -- Fahrer gehört zum Eigentümer: Zuordnung endet
  update zuordnung set gueltig_bis = greatest(gueltig_ab, current_date)
   where gueltig_bis is null and rad_id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  -- Teile des Eigentümers an den Rädern und die verliehenen Einzelstücke wechseln den Standort
  update stueck set standort_id = v_ziel
   where standort_id <> v_ziel and rad_id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  update stueck set standort_id = v_ziel, ort = werkstatt_ort(v_ziel)
   where nummer in (select stueck_nummer from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  update rad set standort_id = v_ziel, organisation_id = l.entleiher_org, eigentuemer_id = null, eigentuemer_fahrer = false,
                 zustaendig_konto_id = null, ort = null
   where id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil);
  get diagnostics v_n = row_count;
  v_n := v_n + (select count(*) from leihe_teil where leihe_id = p_leihe and not eigenes_teil and stueck_nummer is not null);

  -- Nummern auf das eigene Kürzel umstellen (SN-BR-01 → PH-BR-01), alte bleiben scanbar
  for v_alt in select x from (
      select rad_id as x from leihe_teil where leihe_id = p_leihe and not eigenes_teil and rad_id is not null
      union select nummer from stueck where standort_id = v_ziel
                                        and (nummer in (select stueck_nummer from leihe_teil where leihe_id = p_leihe and not eigenes_teil)
                                             or rad_id in (select rad_id from leihe_teil where leihe_id = p_leihe and not eigenes_teil))) y
     where split_part(x, '-', 1) <> v_k loop
    v_neu := v_k || substr(v_alt, length(split_part(v_alt, '-', 1)) + 1);
    v_i := 1;
    while exists (select 1 from artikel where code = v_neu) or exists (select 1 from stueck where nummer = v_neu)
          or exists (select 1 from rad where id = v_neu) loop
      v_i := v_i + 1;
      v_neu := v_k || substr(v_alt, length(split_part(v_alt, '-', 1)) + 1) || '-' || v_i;
    end loop;
    update rad set id = v_neu where id = v_alt;
    update stueck set nummer = v_neu where nummer = v_alt;
  end loop;

  update leihe set status = 'uebertragen', zurueck_am = now() where id = p_leihe;
  update fahrerwechsel set status = 'abgelehnt', entschieden_von = ich_id(), entschieden_am = now()
   where leihe_id = p_leihe and status = 'offen';
  return v_n;
end $$;

-- Morgenlauf: Erinnerung an den Entleiher (Werkstatt-Manager), zwei Tage vor dem Rückgabewunsch, einmal je Leihe
create or replace function push_leihe_faellig()
returns table (leihe_id bigint, partner text, was text, wunsch date, konto_id bigint,
               standort_id bigint, standort_name text, mehrere boolean, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select l.id, o.name,
         (select string_agg(x, ', ' order by x) from (
            select coalesce(nullif(trim(r.bezeichnung), ''), r.id) as x from leihe_teil t join rad r on r.id = t.rad_id
             where t.leihe_id = l.id and not t.eigenes_teil
            union all
            select s.typ || coalesce(' · ' || s.marke, '') from leihe_teil t join stueck s on s.nummer = t.stueck_nummer
             where t.leihe_id = l.id and not t.eigenes_teil) y),
         l.wunsch_rueckgabe, k.id, st.id, st.name,
         (select count(distinct kr2.standort_id) from konto_rolle kr2 where kr2.konto_id = k.id and kr2.rolle in ('manager', 'trainer')) > 1,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g where g.konto_id = k.id)
    from leihe l
    join organisation o on o.id = l.eigentuemer_org
    join standort st on st.id = l.entleiher_standort_id and st.aktiv
    join konto_rolle kr on kr.standort_id = st.id and kr.rolle = 'manager'
    join konto k on k.id = kr.konto_id and k.aktiv
   where l.status = 'verliehen' and l.erinnert_am is null and l.wunsch_rueckgabe is not null
     and l.wunsch_rueckgabe between (now() at time zone 'Europe/Berlin')::date - 7 and (now() at time zone 'Europe/Berlin')::date + 2
     and exists (select 1 from push_geraet g where g.konto_id = k.id)
   order by l.id, k.id;
$$;
create or replace function push_leihe_erledigt(p_leihe bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update leihe set erinnert_am = now() where id = p_leihe and erinnert_am is null;
$$;

-- Morgenlauf: neue Werkstatt (Selbstregistrierung) an alle Gesamt-Admins, einmal je Organisation
create or replace function push_org_neu_faellig()
returns table (organisation_id bigint, name text, kuerzel text, kontakt_name text, geraete jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select o.id, o.name, o.kuerzel, o.kontakt_name,
         (select jsonb_agg(jsonb_build_object('id', g.id, 'endpoint', g.endpoint, 'p256dh', g.p256dh, 'auth', g.auth))
            from push_geraet g join konto k on k.id = g.konto_id and k.aktiv and k.gesamt_admin)
    from organisation o
   where o.admin_info_am is null and not o.demo and o.angelegt > now() - interval '3 days'
     and exists (select 1 from push_geraet g join konto k on k.id = g.konto_id and k.aktiv and k.gesamt_admin)
   order by o.id;
$$;
create or replace function push_org_neu_erledigt(p_org bigint) returns void
language sql volatile security definer set search_path = public, pg_temp as $$
  update organisation set admin_info_am = now() where id = p_org and admin_info_am is null;
$$;

-- Rechte (Regel ab 22.13.0): nichts für public/authenticated; App nur als anonymous.
-- Die Push-Funktionen und die Hilfsfunktionen bekommen kein Recht (nur Morgenlauf bzw. intern).
revoke execute on function werkstatt_ort(bigint), stueck_verliehen(text),
  leihe_anbieten(bigint, text[], date, text, text[]), leihe_teile_abbauen(bigint),
  rueckgabe_melden(bigint), rueckgabe_bestaetigen(bigint), rad_leihe(text), leihen(),
  ticket_an_eigentuemer(bigint), eigentum_anbieten(bigint, boolean), eigentum_annehmen(bigint, boolean),
  push_leihe_faellig(), push_leihe_erledigt(bigint), push_org_neu_faellig(), push_org_neu_erledigt(bigint)
  from public, anonymous, authenticated;
grant execute on function leihe_anbieten(bigint, text[], date, text, text[]), rueckgabe_melden(bigint),
  rueckgabe_bestaetigen(bigint), rad_leihe(text), leihen(), ticket_an_eigentuemer(bigint),
  eigentum_anbieten(bigint, boolean), eigentum_annehmen(bigint, boolean) to anonymous;

-- ---------------------------------------------------------------------
-- 25. Datensicherung zum Herunterladen mit Erinnerung (ab 22.22.0)
-- ---------------------------------------------------------------------
-- Sicherung zum Herunterladen: Die App baut aus sicherung_daten() eine
-- Excel-Datei. Gemerkt wird je Standort nur, wann und von wem zuletzt
-- gesichert wurde. Wie oft erinnert wird, stellt jeder Manager für sich
-- ein (Wochen, 0 = nie, ohne Zeile: 2). Erinnert wird nur, wenn sich seit
-- der letzten Sicherung etwas geändert hat.
create table sicherung_stand (
  standort_id    bigint primary key references standort (id) on delete cascade,
  gesichert_am   timestamptz not null,                                  -- Stand der Daten in der Datei
  konto_id       bigint references konto (id) on delete set null,
  gesichert_von  text
);
create table sicherung_einstellung (
  konto_id  bigint primary key references konto (id) on delete cascade,
  wochen    integer not null default 2 check (wochen >= 0)              -- 0 = nie erinnern
);
alter table sicherung_stand enable row level security;
alter table sicherung_einstellung enable row level security;
revoke all on sicherung_stand, sicherung_einstellung from public, anonymous, authenticated;

-- Für den Hinweis in der App: nur für Manager des gewählten Standorts, sonst null.
create or replace function sicherung_info() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_st     bigint := akt_standort();
  v_org    bigint := akt_org();
  v_w      integer;
  s        sicherung_stand;
  v_basis  timestamptz;
  v_neu    boolean := false;
  v_alt    boolean := false;
begin
  if v_st is null or not rolle_in('manager') then return null; end if;
  select wochen into v_w from sicherung_einstellung where konto_id = ich_id();
  v_w := coalesce(v_w, 2);
  select * into s from sicherung_stand where standort_id = v_st;
  -- Noch nie gesichert: ab der ersten Buchung bzw. dem ersten Protokoll-Eintrag zählen
  v_basis := coalesce(s.gesichert_am,
    least((select min(b.zeit) from buchung b where b.standort_id = v_st),
          (select p.zeit from protokoll p where p.organisation_id = v_org and p.standort_id = v_st order by p.zeit limit 1)));
  if v_w > 0 and v_basis is not null then
    v_alt := (now() at time zone 'Europe/Berlin')::date - (v_basis at time zone 'Europe/Berlin')::date >= v_w::bigint * 7;
  end if;
  if v_alt then
    v_neu := s.gesichert_am is null
      or exists (select 1 from protokoll p
                  where p.organisation_id = v_org and p.zeit > s.gesichert_am and p.standort_id = v_st
                    and p.tabelle not in ('konto', 'konto_rolle', 'mitglied', 'organisation'))
      -- diese Tabellen führt das Protokoll nicht
      or exists (select 1 from bestellung b where b.standort_id = v_st and (b.bestellt_am > s.gesichert_am or b.erhalten_am > s.gesichert_am))
      or exists (select 1 from zaehlung z where z.standort_id = v_st and z.gezaehlt_am > s.gesichert_am)
      or exists (select 1 from sitzposition x where x.standort_id = v_st and (x.angelegt > s.gesichert_am or x.jig_am > s.gesichert_am))
      or exists (select 1 from ticket_position p join ticket t on t.id = p.ticket_id
                  where t.standort_id = v_st and p.erledigt_am > s.gesichert_am);
  end if;
  return jsonb_build_object('gesichert_am', s.gesichert_am, 'gesichert_von', s.gesichert_von, 'wochen', v_w,
                            'faellig', v_alt and v_neu);
end $$;

-- ich() liefert den Stand der Sicherung mit (nur für Manager)
create or replace function ich() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when ich_id() is null then null
              else konto_info(ich_id()) || jsonb_build_object('rolle', meine_rolle(), 'rollen', to_jsonb(meine_rollen()),
                                                              'standort_id', akt_standort(), 'sicherung', sicherung_info()) end;
$$;

create or replace function sicherung_einstellen(p_wochen integer) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform recht_manager();
  if demo_sitzung() then raise exception 'In der Demo-Werkstatt nicht möglich – dafür bitte eine eigene Werkstatt anmelden.'; end if;
  if p_wochen is null or p_wochen < 0 then raise exception 'Bitte eine Zahl ab 1 eintragen'; end if;
  insert into sicherung_einstellung (konto_id, wochen) values (ich_id(), p_wochen)
    on conflict (konto_id) do update set wochen = excluded.wochen;
end $$;

-- Nach dem Speichern der Datei. p_zeit = „zeit“ aus sicherung_daten: Was danach
-- geändert wurde, steht nicht in der Datei und zählt für die nächste Erinnerung.
create or replace function sicherung_erledigt(p_zeit timestamptz) returns void
language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  v_st bigint := recht_manager();
begin
  if demo_sitzung() then return; end if;
  if p_zeit is null or p_zeit > now() or p_zeit < now() - interval '1 day' then raise exception 'Die Sicherung ist zu alt – bitte neu erstellen.'; end if;
  insert into sicherung_stand (standort_id, gesichert_am, konto_id, gesichert_von)
  values (v_st, p_zeit, ich_id(), ich_name())
  on conflict (standort_id) do update
    set gesichert_am = excluded.gesichert_am, konto_id = excluded.konto_id, gesichert_von = excluded.gesichert_von
    where sicherung_stand.gesichert_am <= excluded.gesichert_am;
end $$;

-- Alle Daten des gewählten Standorts, ohne Fotos, Konten und Zugänge.
-- security invoker: Der Zeilenschutz gilt zusätzlich zum Filter auf den
-- Standort (geliehene Räder anderer Werkstätten gehören nicht hinein).
create or replace function sicherung_daten() returns jsonb
language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  v_st   bigint := akt_standort();
  v_org  bigint := akt_org();
  v_a    jsonb;
  v_b    jsonb;
begin
  -- recht_manager() darf die App nicht aufrufen, daher hier direkt geprüft
  if ich_id() is null then raise exception 'Nicht angemeldet – bitte neu anmelden' using errcode = '28000'; end if;
  if v_st is null or not rolle_in('manager') then raise exception 'Keine Berechtigung'; end if;
  v_a := jsonb_build_object(
    'zeit',            now(),
    'standort',        (select jsonb_agg(to_jsonb(x) - 'logo' - 'fuss_logo') from standort x where x.id = v_st),
    'lagerort',        (select jsonb_agg(to_jsonb(x) order by x.reihenfolge, x.name) from lagerort x where x.standort_id = v_st),
    'sportler',        (select jsonb_agg(to_jsonb(x) order by x.name) from sportler x where x.standort_id = v_st),
    'personen',        werkstatt_personen(),
    'kategorie',       (select jsonb_agg(to_jsonb(x) order by x.buchstabe) from kategorie x where x.standort_id = v_st),
    'tag',             (select jsonb_agg(to_jsonb(x) order by x.id) from tag x where x.standort_id = v_st),
    'artikel',         (select jsonb_agg(to_jsonb(x) order by x.code) from artikel x where x.standort_id = v_st),
    'artikel_tag',     (select jsonb_agg(to_jsonb(x) order by x.code, x.tag_id) from artikel_tag x join artikel a on a.code = x.code where a.standort_id = v_st),
    'bestand',         (select jsonb_agg(to_jsonb(x) order by x.code) from v_bestand x join artikel a on a.code = x.code where a.standort_id = v_st),
    'bestand_ort',     (select jsonb_agg(to_jsonb(x) order by x.code, x.ort) from v_bestand_ort x join artikel a on a.code = x.code where a.standort_id = v_st),
    'rad',             (select jsonb_agg(to_jsonb(x) order by x.id) from rad x where x.standort_id = v_st),
    'zuordnung',       (select jsonb_agg(to_jsonb(x) order by x.id) from zuordnung x join rad r on r.id = x.rad_id where r.standort_id = v_st),
    'stueck',          (select jsonb_agg(to_jsonb(x) order by x.nummer) from stueck x where x.standort_id = v_st),
    'stueck_tag',      (select jsonb_agg(to_jsonb(x) order by x.nummer, x.tag_id) from stueck_tag x join stueck s on s.nummer = x.nummer where s.standort_id = v_st),
    'sitzposition',    (select jsonb_agg(to_jsonb(x) order by x.rad_id, x.id) from sitzposition x where x.standort_id = v_st),
    'ticket',          (select jsonb_agg(to_jsonb(x) order by x.id) from ticket x where x.standort_id = v_st),
    'ticket_stueck',   (select jsonb_agg(to_jsonb(x) order by x.ticket_id, x.nummer) from ticket_stueck x join ticket t on t.id = x.ticket_id where t.standort_id = v_st),
    'ticket_position', (select jsonb_agg(to_jsonb(x) order by x.id) from ticket_position x join ticket t on t.id = x.ticket_id where t.standort_id = v_st),
    'buchung',         (select jsonb_agg(to_jsonb(x) order by x.id) from buchung x where x.standort_id = v_st),
    'rechnung',        (select jsonb_agg(to_jsonb(x) order by x.id) from rechnung x where x.standort_id = v_st),
    'bestellung',      (select jsonb_agg(to_jsonb(x) order by x.id) from bestellung x where x.standort_id = v_st));
  v_b := jsonb_build_object(
    'koffer_soll',     (select jsonb_agg(to_jsonb(x) order by x.ort, x.code) from koffer_soll x where x.standort_id = v_st),
    'termin',          (select jsonb_agg(to_jsonb(x) order by x.datum, x.id) from termin x where x.standort_id = v_st),
    'zaehlung',        (select jsonb_agg(to_jsonb(x) order by x.code, x.ort) from zaehlung x where x.standort_id = v_st),
    'inventur_lauf',   (select jsonb_agg(to_jsonb(x) order by x.gebucht) from inventur_lauf x where x.standort_id = v_st),
    'anhaenger',       (select jsonb_agg(to_jsonb(x) order by x.nummer) from anhaenger x where x.standort_id = v_st),
    'uebergabe',       (select jsonb_agg(to_jsonb(x) order by x.id) from uebergabe x where x.standort_id = v_st),
    -- Leihen nur mit Rädern und Teilen dieses Standorts
    'leihe',           (select jsonb_agg(to_jsonb(x) order by x.id) from leihe x where x.eigentuemer_org = v_org and exists (
                          select 1 from leihe_teil t left join rad r on r.id = t.rad_id left join stueck s on s.nummer = t.stueck_nummer
                           where t.leihe_id = x.id and v_st in (r.standort_id, s.standort_id))),
    'leihe_teil',      (select jsonb_agg(to_jsonb(x) order by x.id) from leihe_teil x join leihe l on l.id = x.leihe_id
                          left join rad r on r.id = x.rad_id left join stueck s on s.nummer = x.stueck_nummer
                         where l.eigentuemer_org = v_org and v_st in (r.standort_id, s.standort_id)),
    'radtyp',          (select jsonb_agg(to_jsonb(x) order by x.id) from radtyp x),
    'tag_gruppe',      (select jsonb_agg(to_jsonb(x) order by x.id) from tag_gruppe x),
    'merkmal',         (select jsonb_agg(to_jsonb(x) order by x.id) from merkmal x),
    'merkmal_wert',    (select jsonb_agg(to_jsonb(x) order by x.id) from merkmal_wert x),
    'merkmal_ziel',    (select jsonb_agg(to_jsonb(x) order by x.id) from merkmal_ziel x),
    'merkmal_pflicht', (select jsonb_agg(to_jsonb(x) order by x.ziel_id) from merkmal_pflicht x where x.standort_id = v_st),
    'ausblendung',     (select jsonb_agg(to_jsonb(x) order by x.art, x.objekt_id) from ausblendung x where x.standort_id = v_st),
    'code_alt',        (select jsonb_agg(to_jsonb(x) order by x.code) from code_alt x where x.organisation_id = v_org
                          and (exists (select 1 from rad r where r.uid = x.uid and r.standort_id = v_st)
                               or exists (select 1 from stueck s where s.uid = x.uid and s.standort_id = v_st))));
  return v_a || v_b;
end $$;

revoke execute on function sicherung_info(), ich(), sicherung_einstellen(integer), sicherung_erledigt(timestamptz), sicherung_daten()
  from public, anonymous, authenticated;
grant execute on function ich(), sicherung_einstellen(integer), sicherung_erledigt(timestamptz), sicherung_daten() to anonymous;

-- ---------------------------------------------------------------------
-- 26. Teile nach Maß: „Vorbau 80“, „Kettenblatt 56“ (ab 22.24.0)
-- ---------------------------------------------------------------------
-- Die Maße stehen als Merkmale am Rad (Vorgaben „Vorbau“, „Kettenblatt“,
-- „Ritzel“); lose Vorbauten sind Artikel der Kategorie C mit dem Merkmal
-- „Vorbau“. Gesucht wird in der App.
-- Der Vorbau gehört zum Lenker: Jeder Lenker ist ein Ausrüstungsteil mit
-- Nummer und trägt seine Länge selbst (ab 22.27.0), sie zieht beim Umbau mit.
-- Hat ein Rad noch keinen nummerierten Lenker, steht die Länge nur in der
-- Sitzposition.

-- Mehrere Räder und lose Vorbauten auf einmal eintragen, ganz oder gar nicht.
-- p_raeder:    [{ "rad": "BR-01", "werte": { "Vorbau": 80, "Kettenblatt": null } }]
--              nur geänderte Maße; null entfernt die Angabe. „Vorbau“ gilt für den
--              montierten Lenker (TT vor normal); ist noch keiner erfasst, wird er
--              mit Nummer angelegt und montiert.
-- p_vorbauten: [{ "mm": 80, "anzahl": 3 }] gezählt in der Werkstatt; fehlt der
--              Artikel „Vorbau 80 mm“, wird er angelegt. Die Differenz wird
--              wie bei der Inventur gebucht.
-- p_lenker:    [{ "nummer": "SN-C-207", "mm": 80 }] Lenker, die an keinem Rad
--              sind (mm null entfernt die Angabe); ohne Nummer: neuer Lenker.
create or replace function masse_speichern(p_raeder jsonb, p_vorbauten jsonb default '[]'::jsonb, p_lenker jsonb default '[]'::jsonb) returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_st    bigint := recht_arbeiten();
  v_z     jsonb;
  v_k     text;
  v_v     jsonb;
  v_n     numeric;
  v_mm    numeric;
  v_mk    jsonb;
  v_m     bigint;
  v_codes text[];
  v_code  text;
  v_stk   text;
  v_zahl  integer := 0;
begin
  if jsonb_typeof(coalesce(p_raeder, '[]'::jsonb)) <> 'array' or jsonb_typeof(coalesce(p_vorbauten, '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p_lenker, '[]'::jsonb)) <> 'array' then
    raise exception 'Maße: ungültige Angabe';
  end if;

  for v_z in select value from jsonb_array_elements(coalesce(p_raeder, '[]'::jsonb)) loop
    if jsonb_typeof(v_z -> 'werte') is distinct from 'object' then raise exception 'Maße: Werte fehlen'; end if;
    select merkmale into v_mk from rad where id = v_z ->> 'rad' and standort_id = v_st for update;
    if not found then raise exception 'Unbekanntes Rad: %', v_z ->> 'rad'; end if;
    for v_k, v_v in select key, value from jsonb_each(v_z -> 'werte') loop
      if v_k not in ('Vorbau', 'Kettenblatt', 'Ritzel') then raise exception 'Unbekanntes Maß: %', v_k; end if;
      select id into v_m from merkmal where standort_id is null and name = v_k;
      if not found then raise exception 'Das Merkmal „%“ fehlt', v_k; end if;
      if jsonb_typeof(v_v) not in ('number', 'null') then raise exception '%, %: bitte eine Zahl', v_z ->> 'rad', v_k; end if;
      v_n := (v_v #>> '{}')::numeric;   -- leer = Angabe entfernen
      if v_n <> trunc(v_n) then raise exception '%, %: bitte eine ganze Zahl', v_z ->> 'rad', v_k; end if;
      if v_k = 'Vorbau' and v_n not between 20 and 200 then raise exception '%, Vorbau: 20–200 mm', v_z ->> 'rad'; end if;
      if v_k = 'Kettenblatt' and v_n not between 20 and 120 then raise exception '%, Kettenblatt: 20–120 Zähne', v_z ->> 'rad'; end if;
      if v_k = 'Ritzel' and v_n not between 9 and 60 then raise exception '%, Ritzel: 9–60 Zähne', v_z ->> 'rad'; end if;
      if v_k = 'Vorbau' then
        v_stk := (select nummer from stueck where rad_id = v_z ->> 'rad' and standort_id = v_st and lenker_art(nummer) is not null
                   order by lenker_art(nummer) = 'tt' desc, nummer limit 1);
        if v_stk is not null then
          update stueck set merkmale = merkmale - v_m::text || case when v_n is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_n)) end
           where nummer = v_stk;
        elsif v_n is not null then
          if not exists (select 1 from kategorie where standort_id = v_st and buchstabe = 'C') then raise exception 'Die Kategorie C (Cockpit & Vorbau) fehlt'; end if;
          v_stk := stueck_anlegen('C', 2, jsonb_build_object('merkmale', jsonb_build_object(v_m::text, trunc(v_n)),
                     'typ', (select case typ when 'Bahn' then 'Sprint-Lenker' else 'Lenker' end from rad where id = v_z ->> 'rad')));
          update stueck set rad_id = v_z ->> 'rad', ort = 'am Rad' where nummer = v_stk;
          -- Der bisherige „Standard-Lenker“ der Sitzposition ist dieser Lenker
          update sitzposition set stueck_nummer = v_stk where rad_id = v_z ->> 'rad' and art = 'bahn' and stueck_nummer is null;
        end if;
        continue;
      end if;
      v_mk := v_mk - v_m::text || case when v_n is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_n)) end;
    end loop;
    update rad set merkmale = v_mk where id = v_z ->> 'rad' and standort_id = v_st;
    v_zahl := v_zahl + 1;
  end loop;

  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  for v_z in select value from jsonb_array_elements(coalesce(p_vorbauten, '[]'::jsonb)) loop
    if jsonb_typeof(v_z -> 'mm') is distinct from 'number' or jsonb_typeof(v_z -> 'anzahl') is distinct from 'number' then
      raise exception 'Lose Vorbauten: Länge und Anzahl angeben';
    end if;
    v_mm := (v_z ->> 'mm')::numeric; v_n := (v_z ->> 'anzahl')::numeric;
    if v_mm <> trunc(v_mm) or v_mm not between 20 and 200 then raise exception 'Vorbau: 20–200 mm'; end if;
    if v_n <> trunc(v_n) or v_n not between 0 and 999 then raise exception 'Vorbau % mm: Anzahl 0 bis 999', trunc(v_mm); end if;
    perform pg_advisory_xact_lock(hashtext('nummernvergabe'));   -- zwei Geräte legen nicht beide „Vorbau 80 mm“ an
    select array_agg(code order by code) into v_codes from artikel
     where standort_id = v_st and aktiv and art = 'Stück' and groessen is null and code_buchstabe(code) = 'C'
       and merkmale -> v_m::text = to_jsonb(trunc(v_mm));
    if cardinality(v_codes) > 1 then
      raise exception 'Vorbau % mm: mehrere Artikel (%) – bitte dort einzeln zählen', trunc(v_mm), array_to_string(v_codes, ', ');
    end if;
    v_code := v_codes[1];
    if v_code is null then
      if v_n = 0 then continue; end if;
      if not exists (select 1 from kategorie where standort_id = v_st and buchstabe = 'C') then
        raise exception 'Die Kategorie C (Cockpit & Vorbau) fehlt';
      end if;
      v_code := artikel_anlegen('C', 1, jsonb_build_object('name', 'Vorbau ' || trunc(v_mm) || ' mm', 'merkmale', jsonb_build_object(v_m::text, trunc(v_mm))));
    end if;
    perform inventur(v_code, 'Werkstatt', v_n);
  end loop;

  for v_z in select value from jsonb_array_elements(coalesce(p_lenker, '[]'::jsonb)) loop
    if coalesce(jsonb_typeof(v_z -> 'mm'), '') not in ('number', 'null') then raise exception 'Lenker: Vorbau in mm angeben'; end if;
    v_mm := (v_z ->> 'mm')::numeric;
    if v_mm <> trunc(v_mm) or v_mm not between 20 and 200 then raise exception 'Vorbau: 20–200 mm'; end if;
    v_stk := v_z ->> 'nummer';
    if v_stk is null then
      if v_mm is null then raise exception 'Lenker: Vorbau in mm angeben'; end if;
      if not exists (select 1 from kategorie where standort_id = v_st and buchstabe = 'C') then raise exception 'Die Kategorie C (Cockpit & Vorbau) fehlt'; end if;
      perform stueck_anlegen('C', 2, jsonb_build_object('typ', 'Sprint-Lenker', 'merkmale', jsonb_build_object(v_m::text, trunc(v_mm))));
      continue;
    end if;
    if not exists (select 1 from stueck where nummer = v_stk and standort_id = v_st) or lenker_art(v_stk) is null then
      raise exception 'Unbekannter Lenker: %', v_stk;
    end if;
    update stueck set merkmale = merkmale - v_m::text || case when v_mm is null then '{}'::jsonb else jsonb_build_object(v_m::text, trunc(v_mm)) end
     where nummer = v_stk;
  end loop;
  return v_zahl;
end $$;

-- Vorbau aus der Sitzposition am nummerierten Lenker eintragen, damit es überall
-- dieselbe Länge ist (ab 22.27.0 nur dort). Leer gespeichert = Angabe weg. Klappt
-- das nicht (z. B. Merkmal gehört nicht zur Kategorie), wird die Sitzposition
-- trotzdem gespeichert.
create or replace function sitzposition_vorbau() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_m bigint;
  v_n jsonb := '{}'::jsonb;
begin
  select id into v_m from merkmal where standort_id is null and name = 'Vorbau';
  if v_m is null or new.stueck_nummer is null then return null; end if;
  if new.vorbau is not null then v_n := jsonb_build_object(v_m::text, new.vorbau); end if;
  begin
    update stueck set merkmale = merkmale - v_m::text || v_n
     where nummer = new.stueck_nummer and merkmale is distinct from merkmale - v_m::text || v_n;
  exception when raise_exception then null;
  end;
  return null;
end $$;
create trigger sitzposition_vorbau after insert on sitzposition
  for each row execute function sitzposition_vorbau();

revoke execute on function masse_speichern(jsonb, jsonb, jsonb), sitzposition_vorbau(), lenker_art(text) from public, anonymous, authenticated;
grant execute on function masse_speichern(jsonb, jsonb, jsonb) to anonymous;

-- ---------------------------------------------------------------------
--  Startdaten
-- ---------------------------------------------------------------------
-- Vorgaben für alle Standorte (ab 21.0.0)
insert into vorgabe_kategorie (buchstabe, name) values
  ('A', 'Antrieb'), ('B', 'Bremse'), ('C', 'Cockpit & Vorbau'), ('L', 'Laufrad & Reifen'), ('R', 'Rahmen'), ('W', 'Werkstattmaterial');
insert into radtyp (name, kuerzel, reihenfolge) values
  ('Bahn', 'BR', 1), ('Straße', 'SR', 2), ('Zeitfahren', 'ZF', 3), ('Cross', 'CX', 4), ('Sonstiges', 'SO', 5);
insert into tag_gruppe (name, reihenfolge) values ('Marke', 1), ('Disziplin', 2);

insert into merkmal (name, typ, reihenfolge) values
  ('Rahmengröße', 'auswahl', 1), ('Laufraddimension', 'auswahl', 2), ('Schaltungshersteller', 'auswahl', 3),
  ('Fachzahl', 'auswahl', 4), ('Kettenbreite', 'auswahl', 5), ('Übersetzung', 'auswahl', 6);

insert into merkmal_wert (merkmal_id, wert, reihenfolge)
  select m.id, g || ' cm', g from merkmal m, generate_series(44, 58) g where m.name = 'Rahmengröße' and m.standort_id is null;
insert into merkmal_wert (merkmal_id, wert, reihenfolge)
  select m.id, x.w, x.i from merkmal m, (values ('Shimano', 1), ('SRAM', 2), ('Campagnolo', 3)) x(w, i)
   where m.name = 'Schaltungshersteller' and m.standort_id is null;
insert into merkmal_wert (merkmal_id, wert, reihenfolge)
  select m.id, x.w, x.i from merkmal m, (values ('9-fach', 1), ('10-fach', 2), ('11-fach', 3), ('12-fach', 4)) x(w, i)
   where m.name = 'Fachzahl' and m.standort_id is null;
insert into merkmal_wert (merkmal_id, wert, reihenfolge)
  select m.id, x.w, x.i from merkmal m, (values ('breit 1/8″', 1), ('schmal', 2)) x(w, i)
   where m.name = 'Kettenbreite' and m.standort_id is null;
insert into merkmal_wert (merkmal_id, radtyp_id, wert, reihenfolge)
  select m.id, t.id, x.w, x.i from merkmal m, radtyp t,
         (values ('Bahn', 'U11/U13', 1), ('Bahn', 'U15w', 2), ('Bahn', 'U15m', 3), ('Bahn', 'U17w', 4), ('Bahn', 'U17m', 5),
                 ('Straße', 'U11/U13', 1), ('Straße', 'U15', 2), ('Straße', 'U17', 3)) x(typ, w, i)
   where m.name = 'Übersetzung' and m.standort_id is null and t.name = x.typ and t.standort_id is null;

insert into merkmal_ziel (merkmal_id, radtyp_id, reihenfolge)
  select m.id, t.id, m.reihenfolge from merkmal m, radtyp t,
         (values ('Rahmengröße', 'Bahn'), ('Rahmengröße', 'Straße'), ('Rahmengröße', 'Zeitfahren'), ('Rahmengröße', 'Cross'), ('Rahmengröße', 'Sonstiges'),
                 ('Laufraddimension', 'Bahn'), ('Laufraddimension', 'Straße'), ('Laufraddimension', 'Zeitfahren'), ('Laufraddimension', 'Cross'), ('Laufraddimension', 'Sonstiges'),
                 ('Schaltungshersteller', 'Straße'), ('Schaltungshersteller', 'Zeitfahren'), ('Schaltungshersteller', 'Cross'),
                 ('Fachzahl', 'Straße'), ('Fachzahl', 'Zeitfahren'), ('Fachzahl', 'Cross'),
                 ('Kettenbreite', 'Bahn'),
                 ('Übersetzung', 'Bahn'), ('Übersetzung', 'Straße')) x(m, t)
   where m.name = x.m and m.standort_id is null and t.name = x.t and t.standort_id is null;
insert into merkmal_ziel (merkmal_id, buchstabe, reihenfolge)
  select m.id, x.b, m.reihenfolge from merkmal m,
         (values ('Laufraddimension', 'L'), ('Fachzahl', 'A'), ('Kettenbreite', 'A')) x(m, b)
   where m.name = x.m and m.standort_id is null;

-- Kettenblätter und Ritzel: Nummer je Zähnezahl (SN-KB-56-01, ab 22.7.0)
insert into merkmal (name, typ, reihenfolge) values ('Zähnezahl', 'zahl', 7);
insert into vorgabe_kategorie (buchstabe, name, nummer_merkmal_id)
  select x.b, x.n, (select id from merkmal where standort_id is null and name = 'Zähnezahl')
    from (values ('KB', 'Kettenblätter'), ('RZ', 'Ritzel')) x(b, n);
insert into merkmal_ziel (merkmal_id, buchstabe, reihenfolge)
  select m.id, x.b, 1 from merkmal m, (values ('KB'), ('RZ')) x(b)
   where m.name = 'Zähnezahl' and m.standort_id is null;

-- Maße am Rad für die Suche nach verbauten Teilen (ab 22.24.0); Vorbau auch
-- an Artikeln der Kategorie C (lose Vorbauten)
insert into merkmal (name, typ, einheit, reihenfolge)
  select x.n, 'zahl', x.e, x.r from (values ('Vorbau', 'mm', 8), ('Kettenblatt', null, 9), ('Ritzel', null, 10)) x(n, e, r)
   order by x.r;
insert into merkmal_ziel (merkmal_id, radtyp_id, reihenfolge)
  select m.id, t.id, m.reihenfolge from merkmal m, radtyp t
   where m.standort_id is null and t.standort_id is null
     and (m.name = 'Kettenblatt' or (m.name = 'Ritzel' and t.name = 'Bahn'))
   order by m.reihenfolge, t.reihenfolge;
insert into merkmal_ziel (merkmal_id, buchstabe, reihenfolge)
  select m.id, 'C', m.reihenfolge from merkmal m where m.standort_id is null and m.name = 'Vorbau';

-- ---------------------------------------------------------------------
-- 27. Häufige Arbeitsschritte vorschlagen (ab 1.0.11)
-- ---------------------------------------------------------------------
-- Häufige Arbeitsschritte ohne Material (ab 1.0.11): Vorschläge fürs Ticket, der häufigste zuerst.
-- Gezählt wird über alle Standorte, Groß-/Kleinschreibung und doppelte Leerzeichen sind egal;
-- wieder entfernte Schritte zählen nicht. Vorgeschlagen wird erst ab 10 Eingaben.
-- Schutz zwischen Werkstätten: Was nur eine fremde Werkstatt eingibt, erscheint hier nicht
-- (es könnten Namen darin stehen), und fremde Werkstätten zählen erst nach ihrer Freigabe.
create or replace function haeufige_schritte() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(z.text order by z.anzahl desc, z.text), '[]'::jsonb)
    from (select mode() within group (order by x.text) as text, count(*) as anzahl
            from (select regexp_replace(trim(p.titel), '\s+', ' ', 'g') as text, st.organisation_id as org
                    from ticket_position p
                    join ticket t on t.id = p.ticket_id
                    join standort st on st.id = t.standort_id
                    join organisation o on o.id = st.organisation_id
                   where p.code is null and p.status <> 'storniert' and length(p.titel) <= 80
                     and (o.status = 'aktiv' or o.id = akt_org())) x
           where rolle_in('manager', 'trainer')
           group by lower(x.text)
          having count(*) >= 10 and (bool_or(x.org = akt_org()) or count(distinct x.org) >= 2)
           order by count(*) desc, 1
           limit 30) z;
$$;
revoke execute on function haeufige_schritte() from public, anonymous, authenticated;
grant execute on function haeufige_schritte() to anonymous;

-- Erster Standort. Name, Briefkopf, Logo und Bank trägt man danach in der App ein
-- (Mehr → Briefkopf & Bank).
insert into standort (name, kuerzel) values ('Werkstatt', 'WS');
select standard_kategorien(id) from standort where name = 'Werkstatt';
select standard_lagerorte(id) from standort where name = 'Werkstatt';
select disziplin_abgleich(id) from standort where name = 'Werkstatt';

-- Gesamt-Admin (alle Standorte) und Werkstatt-Manager am ersten Standort.
-- Den Einrichtungscode erzeugt die Zeile ganz unten (nach commit).
insert into konto (name, gesamt_admin) values ('Hauke', true);
insert into konto_rolle (konto_id, standort_id, rolle)
  select k.id, s.id, 'manager' from konto k, standort s where k.name = 'Hauke' and s.name = 'Werkstatt';
-- Der erste Manager ist Organisations-Manager (ab 22.0.0; die Mitgliedschaft legt der Trigger an)
update mitglied set org_manager = true where konto_id = (select id from konto where name = 'Hauke');

-- Demo-Werkstatt mit Beispieldaten, für alle offen (ab 22.9.0)
select demo_einrichten();


-- ---------------------------------------------------------------------
--  Rolle „authenticated“ (Neon Auth) darf nichts (Sicherheitsprüfung
--  18.12.2026). Die App nutzt nur „anonymous“ + X-Sitzung.
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    revoke all on all tables    in schema public from authenticated;
    revoke all on all sequences in schema public from authenticated;
    revoke execute on all functions in schema public from authenticated;
    revoke usage on schema public from authenticated;
    if exists (select 1 from pg_roles where rolname = 'neondb_owner') then
      alter default privileges for role neondb_owner in schema public revoke all on tables    from authenticated;
      alter default privileges for role neondb_owner in schema public revoke all on sequences from authenticated;
      alter default privileges for role neondb_owner in schema public revoke execute on functions from authenticated;
    end if;
  end if;
end $$;

commit;

-- Einrichtungscode für den Gesamt-Admin (gilt 7 Tage, einmal).
-- In der App „Code“ wählen und ein Passwort (mindestens 8 Zeichen) setzen.
select notfall_code('Hauke') as einrichtungscode;
