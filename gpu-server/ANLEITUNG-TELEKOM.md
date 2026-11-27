# GPU-Server bei der Telekom (T Cloud Public) einrichten

Stand 27.11.2026. Ziel: ein offenes Sprachmodell auf einem gemieteten GPU-Server in Deutschland (Region EU-DE, Magdeburg/Biere), als Probe für einen späteren eigenen KI-Server.

> **Wichtig:** Registrierung, Zahlungsdaten, Vertragsabschluss und Bestellung machst du selbst. Gib Zugangsdaten, Passwörter oder Zahlungsdaten nie an Claude weiter.
>
> **Datenschutz:** Alles, was Claude Code liest (auch über SSH auf dem Server), geht an die Claude-API. Deshalb auf dem Server und in der App **nur synthetische Testdaten** verwenden, niemals echte Patientendaten.

Bezeichnungen in der Konsole können leicht abweichen. Stellen, die ich nicht sicher prüfen konnte, sind mit ⚠️ markiert.

---

## Schritt 1 · Konto anlegen (ca. 15 Min.)

1. Auf https://www.t-cloud-public.com auf **Registrieren / Jetzt starten** gehen.
2. Konto anlegen, Identität und Zahlungsweg hinterlegen. Das 250-€-Startguthaben wird dabei laut Anbieter gutgeschrieben ⚠️ (Bedingungen auf der Seite lesen).
3. Mit dem neuen Konto in der **Konsole** anmelden (oben rechts die Region **eu-de** auswählen, nicht eu-nl oder eu-ch2).

## Schritt 2 · AV-Vertrag (Auftragsverarbeitung)

1. Die **Ergänzende Vereinbarung zur Auftragsverarbeitung** liegt als PDF auf der GPU-Seite: https://www.t-cloud-public.com/en/solutions/use-cases/high-performance-computing/gpu-server
2. In der Konsole bzw. im Kundenportal nach „Auftragsverarbeitung“ oder „Data Processing“ suchen und abschließen ⚠️ (bei manchen Konten ist sie schon Teil der AGB).
3. Für heute reicht: PDF herunterladen und ablegen. Mit synthetischen Daten ist sie noch nicht zwingend, für die spätere „echte“ Variante aber Pflicht.

## Schritt 3 · GPU-Kontingent anfragen (am besten sofort, kann dauern)

Neue Konten dürfen meist noch keine GPU-Server starten. In der Konsole oben **Service Tickets → Create Ticket** (oder „Support“) öffnen und diesen Text einfügen:

```
Betreff: Kontingenterhöhung GPU-Instanzen p5s in Region eu-de

Guten Tag,

für ein Projekt (Prototyp mit synthetischen Testdaten, keine personenbezogenen
Daten) möchte ich heute ein offenes Sprachmodell auf einer GPU-Instanz testen.

Bitte erhöhen Sie für mein Konto in der Region eu-de das Kontingent wie folgt:
- Flavor: p5s.10xlarge.12 (2x NVIDIA H100), Anzahl: 1
- dazu die nötigen vCPU- und RAM-Kontingente für diesen Flavor
- 1 elastische IP-Adresse (EIP)
- Systemfestplatte bis 500 GB (EVS)

Falls p5s gerade nicht verfügbar ist, wäre alternativ p5s.5xlarge.12 (1x H100)
oder ein p5e-Flavor (H100 NVL) hilfreich.

Die Instanz wird nur stundenweise genutzt und danach gelöscht.
Können Sie mir bitte auch den aktuellen Stundenpreis für p5s.10xlarge.12
bestätigen?

Vielen Dank und freundliche Grüße
[Dein Name]
```

Während du wartest, kannst du mit der App lokal (Ollama) weiterarbeiten. Die Umschaltung ist schon eingebaut.

## Schritt 4 · SSH-Schlüssel anlegen (einmalig, auf deinem Laptop)

Im Terminal auf deinem Laptop:

```
ssh-keygen -t ed25519 -f ~/.ssh/telekom_gpu
```

Ein Passwort für den Schlüssel ist empfohlen. Danach in der Konsole unter **Elastic Cloud Server → Key Pair → Import Key Pair** den Inhalt von `~/.ssh/telekom_gpu.pub` einfügen (nur die `.pub`-Datei, nie die Datei ohne Endung).

## Schritt 5 · Sicherheitsgruppe: nur SSH von deiner IP

1. Deine aktuelle IP herausfinden: https://ifconfig.me aufrufen (Achtung: im Hackathon-WLAN ist das die IP des Veranstaltungsorts).
2. Konsole → **Virtual Private Cloud → Security Group → Create Security Group**, Name z. B. `gutachten-gpu-ssh`.
3. **Alle vorgegebenen Eingangsregeln (Inbound) löschen** und genau eine anlegen:
   - Protokoll: TCP, Port: **22**
   - Quelle: **deine IP mit `/32`**, z. B. `203.0.113.17/32`
4. Ausgangsregeln (Outbound) so lassen, der Server muss das Modell herunterladen können.
5. **Keinen** Port 8000 öffnen. Die KI erreichst du nur über einen SSH-Tunnel (Schritt 8).

Wenn sich deine IP ändert (anderes WLAN), die Regel anpassen.

## Schritt 6 · Server bestellen (löst Kosten aus)

Konsole → **Elastic Cloud Server → Buy ECS / Create**:

| Einstellung | Wert |
|---|---|
| Region / AZ | eu-de, eine AZ, in der p5s angeboten wird |
| Abrechnung | Pay-per-use / Elastic (stündlich) |
| Flavor | **p5s.10xlarge.12** (2× H100) · Schnellstart günstiger: p5s.5xlarge.12 (1× H100) |
| Image | Public Image **Ubuntu 22.04**, wenn angeboten die Variante **mit GPU-Treiber** ⚠️ |
| Systemfestplatte | **300 GB** (für 70B-Modelle; 150 GB reichen für Mistral Small) |
| Netzwerk | Standard-VPC, **Elastic IP: ja** (automatisch zuweisen) |
| Sicherheitsgruppe | nur `gutachten-gpu-ssh` |
| Anmeldung | **Key Pair** aus Schritt 4 (kein Passwort) |

Vor dem Bestellen den angezeigten Stundenpreis prüfen.

## Schritt 7 · Setup-Skript ausführen

Auf deinem Laptop im Repo-Ordner (IP aus der Konsole einsetzen):

```
scp -i ~/.ssh/telekom_gpu gpu-server/setup.sh ubuntu@<SERVER-IP>:~
ssh -i ~/.ssh/telekom_gpu ubuntu@<SERVER-IP>
```

Auf dem Server:

```
sudo bash setup.sh                 # Schnellstart: Mistral Small 24B
sudo MODELL=gross bash setup.sh    # Beste Qualität: 70B-Modell (braucht 2× H100)
```

Das Skript prüft Treiber und GPUs, installiert vLLM, lädt das Modell (10 bis 40 Minuten) und startet die KI als Dienst. Am Ende zeigt es, wie du den **API-Schlüssel** anzeigst (`sudo cat /opt/vllm/api-schluessel`). Den Befehl selbst ausführen und den Schlüssel selbst in deine `.env` eintragen, nicht über Claude.

Der Benutzername kann je nach Image auch `root` statt `ubuntu` sein ⚠️.

## Schritt 8 · App mit dem Server verbinden

Auf deinem Laptop ein zweites Terminal öffnen und den Tunnel starten (das Fenster offen lassen):

```
ssh -i ~/.ssh/telekom_gpu -N -L 8000:127.0.0.1:8000 ubuntu@<SERVER-IP>
```

In der `.env` der App:

```
KI_ZIEL=gpu
GPU_URL=http://127.0.0.1:8000/v1
GPU_MODELL=gutachten-modell
GPU_SCHLUESSEL=<Schlüssel vom Setup-Skript>
```

App starten mit `node --env-file=.env server.js`. Oben in der App siehst du, welche KI aktiv ist, und kannst zwischen „Lokal (Ollama)“ und „GPU-Server“ wechseln.

## Schritt 9 · Kosten stoppen

- **Nach dem Hackathon den Server löschen** (Elastic Cloud Server → Mehr → Delete, dabei Festplatte und Elastic IP mit löschen). Nur „Stoppen“ reicht nicht sicher, Festplatte und IP kosten weiter, GPU-Flavors teils auch ⚠️.
- In der Konsole unter **Billing / Kostencenter** einen Budget-Alarm setzen, z. B. bei 200 €.
