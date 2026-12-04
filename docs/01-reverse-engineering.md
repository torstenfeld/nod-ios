# Nod: Analyse der Desktop-App (Stand 2026-11-28)

Ziel: eine iOS/Android-App, die mit einem selbst gehosteten Nod-Server spricht (z. B. auf einem VPS, über Tailscale erreichbar).

Analysiert wurde die installierte Windows-Desktop-App, Desktop 0.10.3, Engine 0.1.0, Electron 44.9.3, Build `8494bcf1` vom 2026-11-27.

## Kernaussage

Ein Reverse Engineering im eigentlichen Sinn war nicht nötig. Nod steht unter Apache-2.0 (n8n GmbH, `github.com/n8n-io/nod`), und der Installer bringt den kompletten TypeScript-Quellcode der Engine mit (`resources/engine/src`), dazu die Doku (`resources/engine/docs`). Die Aussagen unten stammen aus dem Quellcode. Was nicht geprüft wurde, steht am Ende im Abschnitt „Nicht geprüft“.

## Architektur

- Electron-Fenster (`resources/app`) mit eigener Engine: Fastify-Server, React-Web-Client unter `dist/web`, Agent-Runtime, pg-boss-Worker und PostgreSQL 17.
- Desktop-Modus (`NOD_DESKTOP=true`): Die Engine lauscht nur auf `127.0.0.1` und auf einem Port, der bei jedem Start neu gewählt wird. Sie verlangt den Header `x-nod-desktop-token` mit einem Token, das ebenfalls bei jedem Start neu entsteht. **Vom Handy aus ist dieser Modus nicht erreichbar.**
- Server-Modus (selbst gehostet, Docker): Ein Server gehört genau einer Person. Er hat ein festes `NOD_AUTH_TOKEN`, und dieses Token gewährt vollen Zugriff. Benutzerkonten oder Mehrbenutzerbetrieb gibt es nicht. **Mit diesem Modus verbindet sich die Mobile App.**
- Es gibt schon Kanäle für Telegram und WhatsApp (`@chat-adapter/*`, Baileys für WhatsApp per QR).

## Authentifizierung (`src/server/access.ts`, `src/server/network.ts`)

Wenn `NOD_AUTH_TOKEN` gesetzt ist, läuft Nod im Server-Modus mit Bearer-Auth:

| Prüfung | Regel | Folge für die App |
|---|---|---|
| Token | `Authorization: Bearer <NOD_AUTH_TOKEN>`, mindestens 43 Zeichen aus `[A-Za-z0-9_-]`, Vergleich in konstanter Zeit | Das Token liegt im iOS Keychain bzw. im Android Keystore. Die App bekommt es per QR-Code oder Einfügen. |
| Host-Header | muss exakt dem Host aus `NOD_PUBLIC_URL` entsprechen, sonst `403 This host is not permitted.` | Die App muss genau die URL aus `NOD_PUBLIC_URL` verwenden (z. B. `https://nod.<tailnet>.ts.net`). Die Tailscale-IP allein reicht nicht. |
| Origin-Header | wird nur geprüft, wenn er mitgeschickt wird, und muss dann `NOD_PUBLIC_URL` entsprechen | Native HTTP-Clients senden keinen Origin-Header. Das ist in Ordnung. |
| `Sec-Fetch-Site: cross-site` | wird abgelehnt | Native Clients senden diesen Header nicht. |
| `NOD_PUBLIC_URL` | muss HTTPS sein, HTTP ist nur für localhost erlaubt | Über Tailscale geht das mit `tailscale serve` (HTTPS mit `*.ts.net`-Zertifikat). Für das Mikrofon in Safari ist HTTPS ohnehin Pflicht. |
| Alternative ohne Bearer | `POST /api/access {key}` setzt das Cookie `nod-access-<port>` (HttpOnly, SameSite=Strict, ca. 400 Tage) | So meldet sich der Browser an. Für die App ist das nicht nötig. |

Rate Limit: Nachrichten über `/api/messages/audio` sind auf 120 pro Minute begrenzt.

## Kern-API für einen Chat- und Voice-Client

| Zweck | Endpunkt | Details |
|---|---|---|
| Health | `GET /api/health` | `{ok:true}`. Damit lässt sich die Verbindung beim Einrichten prüfen. |
| Konfiguration | `GET /api/configuration` | `provider`, `model`, `llmReady` und weitere Felder |
| Gesamtzustand | `GET /api/state` | `threadId`, die letzten 150 `messages`, `turns`, `tasks`, `activity`, `pendingAnswerChoiceMessageIds`, `verificationRequests` und `configuration` |
| Ältere Nachrichten | `GET /api/messages?before=&beforeId=&threadId=` | Seiten zu je 60 Nachrichten, mit `hasMore` |
| Suche | `GET /api/messages/search?q=` | |
| Nachricht senden | `POST /api/messages` | JSON: `text`, `attachmentIds[]`, `clientMessageId` (UUID, idempotent), `threadId`, `replyToMessageId`, `questionAnswer`, `approvalAnswer{approvalId,approved}`, `cardChoice` usw. (strikt validiert). Antwort: `{threadId,turnId,messageId}` |
| Sprachnachricht | `POST /api/messages/audio` | multipart mit `file` (`audio/*`, höchstens 25 MB) und `message` (JSON wie oben, `clientMessageId` und `threadId` sind Pflicht). Der Server transkribiert und reicht den Text als User-Nachricht ein. Bei gleichem Fingerprint ist der Aufruf idempotent. |
| Live-Events | `GET /api/events` | SSE (`text/event-stream`). Event-Typen: `refresh` (dann `/api/state` neu laden), `delta` (`threadId`, `turnId`, `text`, `streamId`, `done`; Streaming der Antwort), `activity`, `trace`. Alle 15 s kommt ein Keepalive. |
| Abbrechen | `POST /api/thread/stop` | |
| Auswahlkarten | `POST /api/interactions/:id/select {optionIds[]}` | Rückfragen mit Antwortoptionen |
| Reaktion | `POST /api/messages/:id/reaction {reaction}` | |
| Upload | `POST /api/uploads` (multipart, eine Datei) | liefert ein Artefakt, dessen `id` als `attachmentIds` mitgeht |
| Datei / Audio laden | `GET /api/artifacts/:id` | unterstützt Range-Requests. Hier liegen Bilder, PDFs und die Audio-Antworten. |
| Sprach-Settings | `GET /api/speech`, `PATCH /api/preferences` | `transcription`, `synthesis`, `voices`, `speechVoice`, `speechReply` (`auto`, `voice`, `always` oder `never`) |
| Weitere Bereiche | `/api/tasks`, `/api/schedules`, `/api/memory`, `/api/trust` (Freigaben), `/api/apps`, `/api/models`, `/api/vault`, `/api/channel-settings` | für spätere Ausbaustufen |

Insgesamt gibt es rund 150 Routen. Eine vollständige Liste lässt sich jederzeit so erzeugen: `grep -rhoE "/api/[-A-Za-z0-9_/:.]+" resources/engine/src/server | sort -u`.

## Antwortformat (`src/shared/contracts.ts`)

- `Message`: `id`, `role` (`user` oder `assistant`), `text` (Markdown), `attachments[]` (`Artifact`: `id`, `name`, `mimeType`, `size`, `url`), dazu optional `presentation` (Rich Cards), `answerChoices` und `interaction` (Auswahlkarten), `approval`, `replyTo`, `reactions`, `streamId` und `work` (Verweis auf einen Task oder Schedule).
- `approval` (`MessageApproval`): `id`, `state` (`pending`, `working`, `done`, `declined`, `expired` oder `uncertain`), `title`, `app`, `fields[]` und `body`. **Für eine mobile App ist das zentral**: Bevor Nod etwas in deinem Namen verschickt (etwa eine Mail oder eine Nachricht über einen verbundenen Dienst), fragt es nach einer Freigabe. Die Antwort geht über `POST /api/messages` mit `approvalAnswer {approvalId, approved}` und `replyToMessageId`.
- `presentation` hat 15 Block-Typen: `apps`, `booking`, `bug-report`, `chart`, `compare`, `diagram`, `draft`, `facts`, `flights`, `image`, `items`, `map`, `schedule`, `schedule-run` und `seats`. Das Schema steht in `src/shared/presentation.ts`. Für den Anfang reicht es, eine Auswahl davon zu rendern und für den Rest auf `text` auszuweichen.
- `Turn.status`: `queued`, `running`, `succeeded`, `waiting`, `failed` oder `cancelled`. `Activity` zeigt, woran Nod gerade arbeitet (`doing`: `model` oder `tool`).
- Kanal: Im Code ist für alle Nachrichten aus dem Web-API `channel: 'web'` fest eingetragen, und `delta`-Events gibt es nur für `web`. Eine App, die dieses API nutzt, gilt für den Server also als „web“ und bekommt Streaming. Einen eigenen Kanal „mobile“ gibt es nicht.

## Voice (Ist-Zustand)

- Eingabe: Der Client nimmt Audio auf (das Web-UI nutzt `MediaRecorder`, `audio/webm` oder `audio/mp4`) und schickt es an `/api/messages/audio`. Der Server transkribiert über OpenAI, OpenRouter, ElevenLabs oder lokal. **Lokal heißt hier „auf dem Server“**: Das Modell läuft über transformers.js im Cache-Ordner `speech` unter `NOD_DATA_ROOT`. Das gilt auch für einen selbst gehosteten Server (`server/composition.ts:378`). Laut `/api/speech` ist dann möglicherweise `transcriptionFormat: 'wav'` nötig.
- Ausgabe (`server/thread.ts:3040ff`): Die Vorlesefunktion setzt `speechReply` so um:
  - `always` liest jede Antwort vor.
  - `voice` liest nur vor, wenn deine Nachricht eine Sprachnachricht war.
  - `auto` überlässt es dem Agenten, ob er das Tool `create_audio` aufruft.
  - `never` erzeugt Audio nur auf ausdrücklichen Wunsch.

  Das Audio kommt als **zusätzliche Assistant-Nachricht mit leerem `text` und einer Audio-Datei als Anhang**. Der Client spielt es über `/api/artifacts/:id` ab. Bei Rückfragen mit Antwortoptionen werden die Optionen mit vorgelesen.
- Das Verfahren ist **rundenbasiert**: Aufnahme, Upload, Transkription, Agent-Turn, TTS-Datei. Ein Realtime- oder Duplex-Stream existiert nicht. Ein Voice-Mode in der App wäre deshalb eine Schleife aus „zuhören, Ende der Rede erkennen, senden, Antwort abspielen, wieder zuhören“. Für einen flüssigen Voice-Mode passt `speechReply: voice`.

## Was es auf dem iPhone heute schon gibt

1. Safari: `https://<NOD_PUBLIC_URL>` öffnen, Token eingeben, dann „Zum Home-Bildschirm“. Das Web-UI hat Voice-Aufnahme eingebaut. Es fehlen ein PWA-Manifest und ein Service Worker, also gibt es weder Push noch Offline-Betrieb.
2. Telegram oder WhatsApp als Kanal. Ob Sprachnachrichten dort durchgereicht werden, wurde nicht geprüft.

## Nicht geprüft

- Analysiert wurde das Desktop-Bundle, kein laufender Server. Ein selbst gehosteter Server kann eine andere Version haben; wie `NOD_PUBLIC_URL` dort gesetzt ist, hängt von der Installation ab.
- Die Renderdetails der 15 Presentation-Typen sind nur aufgelistet, nicht im Detail gelesen.

## Offene Punkte

- Push-Benachrichtigungen: Der Server hat keine APNs/FCM-Anbindung. Eine eigene App bekäme Push nur über einen Fork bzw. PR am Server oder über eine kleine Relay-Komponente.
- Ob `speechReply` auf einem selbst gehosteten Server funktioniert, hängt vom eingerichteten Speech-Provider ab (ElevenLabs- oder OpenAI-Key).
- Rechtliches: Der Code steht unter Apache-2.0. „Nod“ und das Logo gehören n8n. Ein Fremd-Client im App Store sollte deshalb einen eigenen Namen tragen („Client für Nod“).
