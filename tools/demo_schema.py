"""Macht aus db/schema.sql das Schema für die Demo-Datenbank (Neon-Projekt „Teamschrauber Demo“).
Lässt den ersten echten Standort samt Briefkopf, den Gesamt-Admin und dessen Einrichtungscode weg;
übrig bleibt nur die Demo-Werkstatt mit Beispieldaten.
Aufruf: python3 tools/demo_schema.py db/schema.sql demo.sql"""
import sys
s=open(sys.argv[1],encoding='utf8').read()
i=s.index("insert into standort (name, kuerzel, rg_empfaenger"); j=s.index("-- Demo-Werkstatt mit Beispieldaten, für alle offen")
k=s.index("-- Einrichtungscode für den Gesamt-Admin (gilt 7 Tage, einmal)")
open(sys.argv[2],'w',encoding='utf8').write(s[:i]+s[j:k])
