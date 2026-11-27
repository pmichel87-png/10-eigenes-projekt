# 10 · Eigenes Projekt

> Prototyp für den AKKI Hackathon 2026. Nur Testdaten, kein Medizinprodukt, kein Ersatz für ärztliche Beurteilung.

**Bereich:** [eintragen]

**Idee:** [In einem Satz: Was soll die App können?]

Dieses Repository ist eine leere Vorlage für ein eigenes Thema. Aufbau und Regeln entsprechen den Use Cases 01 bis 09. Die Platzhalter in eckigen Klammern füllt ihr in Block 2 des Spickzettels aus, am besten gemeinsam mit eurem Coding-Agenten.

## Warum
[Welches Problem aus dem klinischen Alltag löst ihr?]

## Was am Ende stehen soll
- [Funktion 1]
- [Funktion 2]
- [Funktion 3]

**Erfolgskriterium:** [Woran erkennt ihr am Ende, dass es funktioniert?]

## So startet ihr
1. Oben auf **Code → Download ZIP** klicken und entpacken.
2. Im entpackten Ordner ein Terminal öffnen und `claude` eingeben (bei Codex: `codex`).
3. `SPICKZETTEL.md` öffnen und mit Block 1 beginnen.
4. Zwischenstände hochladen: siehe `GITHUB_ANLEITUNG.md`.

## Was in diesem Repo liegt
| Datei | Wofür |
|---|---|
| `SPICKZETTEL.md` | Umsetzungsplan für 8 Stunden, Block für Block, mit Platzhaltern für euer Thema |
| `CLAUDE.md`, `AGENTS.md` | Dieselben Regeln für den Coding-Agenten (Claude Code liest die erste, Codex die zweite Datei) |
| `GITHUB_ANLEITUNG.md` | Eure Arbeit auf GitHub bringen, ohne Git-Kenntnisse |
| `daten/` | Leer, für eure Testdaten |
| `daten/QUELLEN.md` | Vorlage zum Eintragen eurer Datenquellen, mit Tipps zur Suche |

## Stolpersteine
- Das Thema klein halten: Eine Funktion, die am Ende sicher läuft, ist mehr wert als drei halbe
- Nur öffentliche oder synthetische Daten verwenden, niemals echte Patientendaten
- Die medizinischen Vorgaben in Block 2 sind die eigentliche ärztliche Kernarbeit

## Für Erfahrene
- Technik und Modell frei wählen, die Regeln in `CLAUDE.md` gelten trotzdem
- Zwei Modelle auf denselben Testfällen vergleichen

## KI umschalten: lokal, GPU-Server oder OVH AI Endpoints
Die App spricht wahlweise mit Ollama auf dem eigenen Laptop, mit einem gemieteten GPU-Server (Telekom oder OVH) oder mit OVH AI Endpoints (fertige offene Modelle bei OVH in Frankreich, Abrechnung pro Text). Alle nutzen dieselbe OpenAI-kompatible Schnittstelle.
1. `.env.example` zu `.env` kopieren und Werte eintragen (`KI_ZIEL=lokal`, `gpu` oder `ovh`). Für OVH den Zugangsschlüssel im OVH-Kundencenter unter Public Cloud > AI Endpoints selbst erzeugen und als `OVH_SCHLUESSEL` eintragen.
2. Starten: `node --env-file=.env server.js`, dann http://localhost:3000 öffnen. Oben auf der Seite lässt sich die KI auch umschalten.
3. GPU-Server einrichten: `gpu-server/ANLEITUNG-TELEKOM.md` und `gpu-server/setup.sh` (bei OVH als Startskript: `gpu-server/ovh-userdata.sh`).
4. Systemprompt: `prompt/system.md` (vom Medizin-Team wortgetreu aus `spec.md` übernehmen).
