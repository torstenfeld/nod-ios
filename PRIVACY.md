# Datenschutzerklärung Nod iOS

> Gilt für die von Torsten Feld über TestFlight verteilte App. Wer die App selbst baut und verteilt, ist für deren Datenschutz selbst verantwortlich. *English version below.*

_Stand: 05.12.2026 · Verantwortlicher: Torsten Feld, Saarlandstraße 47, 16515 Oranienburg · nodios@faradejo.com_

## Kurzfassung

Nod iOS ist eine App für **deinen eigenen Nod-Server**, einen selbst gehosteten KI-Agenten. Alles, was du in der App schreibst, sagst, teilst oder freigibst, geht ausschließlich an den Server, dessen Adresse du selbst einträgst. Wir sehen diese Inhalte nicht. Die App hat kein eigenes Nutzerkonto, keine Werbung und kein Werbe-Tracking. Ausnahmen sind **Absturz- und Leistungsdaten** (Sentry) und, nur mit deiner Einwilligung, eine **Nutzungsstatistik** (OpenPanel, eigener Server). Beide enthalten keine Inhalte und keine Server-Adresse.

## Deine Inhalte und dein Nod-Server

Nachrichten, Antworten, Freigaben, Anhänge, geteilte Links und Bilder sowie die eingebetteten Nod-Seiten (Apps, Vault, Kanäle) laufen direkt zwischen der App und deinem Nod-Server. Für die Verarbeitung dort ist der Betreiber dieses Servers verantwortlich, also in der Regel du selbst. Die Server-Adresse und dein Zugangstoken speichert die App im Schlüsselbund deines iPhones. Zuletzt geladene Chats und noch nicht gesendete Nachrichten bleiben lokal auf dem Gerät, bis du dich abmeldest oder die App löschst. Öffnest du einen Link oder zeigt eine eingebettete Nod-Seite Inhalte von anderen Anbietern, lädt die App diese direkt von dort; diese Anbieter sehen dann deine IP-Adresse.

## Mikrofon, Spracherkennung und Face ID

Das Mikrofon wird nur im Sprachmodus genutzt. Die Spracherkennung läuft **auf dem Gerät** (Apple-Spracherkennung, nur lokal); Audio wird weder gespeichert noch übertragen. Nur der erkannte Text geht als Nachricht an deinen Nod-Server. Antworten liest die Sprachausgabe deines iPhones vor. Face ID bzw. der Gerätecode schützen den Vault und das Anzeigen des Tokens; die Prüfung übernimmt iOS, die App erhält keine biometrischen Daten.

## Absturz- und Leistungsdaten (Sentry)

Gesendet werden an Sentry (Server in der EU, Frankfurt):

- **Absturz- und Fehlerberichte:** Fehlermeldung, Stack-Trace, Zeitpunkt, auch bei Hängern der App.
- **Ladezeiten:** wie lange Chat, Geplant und eingebettete Seiten zum Laden brauchen, aufgeteilt in Schritte wie „GET /api/tasks“ oder die Seite „/apps“. Ohne Server-Adresse und ohne Inhalte.
- **Geräte- und App-Daten:** App-Version, Gerätemodell, Betriebssystemversion.

Keine Screenshots, keine Bildschirmaufzeichnungen, keine Werbe-ID, kein Name, keine E-Mail, keine Nachrichten. Absturz- und Fehlerberichte werden vor dem Senden von Nutzerkennung und Anfragedaten befreit. Ladezeit-Messungen laufen nicht durch diesen Filter. Die App schreibt in sie nur die Namen der gemessenen Schritte (bei eingebetteten Seiten den festen Seitenpfad wie „/apps“), deren Dauer und ob der Schritt geklappt hat; dazu kommen die oben genannten Geräte- und App-Daten, die das Sentry-SDK jedem Ereignis anhängt. Sitzungsstatistiken mit Installationskennung sind abgeschaltet. Aus der IP-Adresse, über die ein Bericht eingeht, leitet Sentry beim Empfang das **Land und ggf. die Stadt** ab und speichert diese Angabe mit dem Bericht; die App selbst übermittelt weder deine IP-Adresse noch einen Standort.

**Rechtsgrundlage:** berechtigtes Interesse, Art. 6 Abs. 1 lit. f DSGVO (Stabilität, Fehlerbehebung und Geschwindigkeit der App). Absturz- und Leistungsdaten sind voreingestellt an. Du kannst jederzeit widersprechen: unter *Mehr → Datenschutz → Absturz- und Leistungsdaten* ausschalten; danach werden keine Berichte und Messungen mehr gesendet. Berichte, die schon vor dem Ausschalten erfasst wurden, können noch übertragen werden.

**Empfänger/Auftragsverarbeiter:** Functional Software, Inc. (Sentry), Datenverarbeitung in der EU-Region. **Speicherdauer:** höchstens 90 Tage, danach automatische Löschung.

## Nutzungsstatistik (OpenPanel, selbst gehostet) – nur mit Einwilligung

Wenn du nach dem Anmelden „Erlauben“ wählst oder unter *Mehr → Datenschutz → Nutzungsstatistik* einschaltest, sendet Nod iOS an unseren eigenen OpenPanel-Server:

- **Nutzung:** App-Start, erfolgreiche Anmeldung, gesendete Nachricht (Text oder Sprache, Zahl der Anhänge), beantwortete Freigabe (erteilt/abgelehnt, erfolgreich), Dauer und Zahl der Runden im Sprachmodus, geöffnete App-Links (Sprechen, Chat, Geplant), gewechselte Tabs, endgültig fehlgeschlagenes Senden (Grund: offline, abgelehnt, Server, sonstiges).
- **Technische Daten:** App-Version und Build, Betriebssystemversion, Testumgebung.
- **Ungefährer Standort:** Land, Region und Stadt, die der Server aus deiner IP-Adresse ableitet.
- **Kennung:** eine zufällige Installationskennung, die beim Einwilligen erzeugt wird und deine Ereignisse zusammenfasst. Kein Name, keine E-Mail, keine Werbe-ID, keine Geräte-ID des Herstellers. Keine Nachrichteninhalte, keine Server-Adresse, kein Token.

Die IP-Adresse wird nur zur groben Standortbestimmung verwendet und nicht in der Statistik gespeichert. Davon unabhängig protokolliert der Webserver sie kurzzeitig in technischen Zugriffsprotokollen.

**Hosting- und Netzwerkdienstleister:** Contabo GmbH (Server in der EU); Cloudflare, Inc. (verschlüsselte Übertragung über einen Cloudflare-Tunnel und verschlüsselte Datensicherung in Cloudflare R2; Cloudflare ist unter dem EU-US Data Privacy Framework zertifiziert).

**Rechtsgrundlage:** deine Einwilligung, Art. 6 Abs. 1 lit. a DSGVO und § 25 Abs. 1 TDDDG. **Widerruf** jederzeit unter *Mehr → Datenschutz → Nutzungsstatistik*; ab dann wird nichts mehr gesendet, und die App löscht die Installationskennung sofort. Die Rechtmäßigkeit der bis dahin erfolgten Verarbeitung bleibt unberührt. **Speicherdauer:** spätestens nach 24 Monaten gelöscht.

## Teilen-Erweiterung und Widget

Die Teilen-Erweiterung sendet geteilte Inhalte nur an deinen Nod-Server. Sie nutzt dafür dieselbe Server-Adresse und dasselbe Token wie die App, gemeinsam im Schlüsselbund dieses Geräts gespeichert. Teilen-Erweiterung und Widget senden keine Absturz-, Leistungs- oder Statistikdaten.

## Was nicht passiert

Keine Werbung, keine Weitergabe an Dritte zu Werbezwecken, keine Statistik ohne deine Einwilligung, kein Werbe-Tracking, kein Zugriff auf den Gerätestandort (GPS), keine Kontakte, keine Kamera. Fotos und Dateien nur, wenn du selbst einen Anhang auswählst.

## Deine Rechte

Auskunft, Berichtigung, Löschung, Einschränkung, Widerspruch und Beschwerde bei einer Aufsichtsbehörde. Sentry-Daten enthalten keinen Namen und kein Konto, die Nutzungsstatistik nur einer zufälligen Kennung, die du nicht einsehen kannst; Anfragen können wir deshalb in der Regel nicht zuordnen (Art. 11 DSGVO). Der Widerruf löscht die Kennung auf deinem Gerät; Daten auf dem Server werden spätestens nach 24 Monaten gelöscht. Für deine Anliegen schreib an nodios@faradejo.com.

## Kontakt

Torsten Feld, Saarlandstraße 47, 16515 Oranienburg · nodios@faradejo.com

---

# Privacy Policy Nod iOS

> Applies to the app distributed by Torsten Feld through TestFlight. If you build and distribute the app yourself, you are responsible for its privacy practices.

_As of 5 Dec 2026 · Controller: Torsten Feld, Saarlandstraße 47, 16515 Oranienburg, Germany · nodios@faradejo.com_

Nod iOS is an app for **your own Nod server**, a self-hosted AI agent. Everything you write, say, share or approve in the app goes only to the server whose address you enter yourself; we never see this content. The app has no account of its own, no ads and no ad tracking. The exceptions are **crash and performance data** (Sentry) and, only with your consent, **usage statistics** (OpenPanel, our own server). Neither contains content or your server address.

## Your content and your Nod server

Messages, replies, approvals, attachments, shared links and images, and the embedded Nod pages (Apps, Vault, Channels) travel directly between the app and your Nod server. The operator of that server, usually you, is responsible for processing there. The app stores the server address and your access token in your iPhone's keychain. Recently loaded chats and unsent messages stay on the device until you sign out or delete the app. If you open a link, or an embedded Nod page shows content from other providers, the app loads it directly from them, and they see your IP address.

## Microphone, speech recognition and Face ID

The microphone is used only in voice mode. Speech recognition runs **on the device** (Apple speech recognition, local only); audio is neither stored nor transmitted. Only the recognised text is sent as a message to your Nod server. Replies are read out by your iPhone's speech synthesis. Face ID or the device passcode protects the Vault and revealing the token; iOS performs the check and the app receives no biometric data.

## Crash and performance data (Sentry)

- **Crash/error reports:** error message, stack trace, timestamp, including app hangs.
- **Load times:** how long Chat, Scheduled and embedded pages take to load, split into steps such as “GET /api/tasks” or the page “/apps”, without server address or content.
- **Device and app data:** app version, device model, OS version.

No screenshots, no screen recordings, no advertising ID, no name, no email, no messages. Crash and error reports are stripped of user identifiers and request data before sending. Load-time measurements do not pass through this filter: the app gives them only the names of the measured steps (for embedded pages the fixed page path such as “/apps”), their durations and whether each step succeeded, plus the device and app data listed above, which the Sentry SDK attaches to every event. Session statistics with an installation identifier are switched off. From the IP address a report arrives from, Sentry derives the **country and, where possible, the city** on receipt and stores this with the report; the app itself does not send your IP address or any location.

**Legal basis:** legitimate interest, Art. 6(1)(f) GDPR (app stability, bug fixing and speed). On by default; you may object at any time under *More → Privacy → Crash and performance data*, after which no reports or measurements are sent. Reports captured before switching off may still be transmitted. **Recipient/processor:** Functional Software, Inc. (Sentry), EU region. **Retention:** at most 90 days.

## Usage statistics (OpenPanel, self-hosted) – only with your consent

If you choose “Allow” after signing in or switch on *More → Privacy → Usage statistics*, Nod iOS sends to our own OpenPanel server: app start, successful sign-in, message sent (text or voice, number of attachments), approval answered (granted/declined, successful), voice mode duration and number of turns, app links opened (Talk, Chat, Scheduled), tabs viewed, and permanently failed sends (reason: offline, rejected, server, other); app version and build, OS version, test environment; approximate location (country, region, city) derived from your IP address; and a random installation identifier created when you consent. No name, email, advertising ID, manufacturer device ID, message content, server address or token.

The IP address is used only for the approximate location and is not stored in the statistics; the web server logs it briefly in technical access logs. **Hosting and network providers:** Contabo GmbH (EU); Cloudflare, Inc. (encrypted transport via Cloudflare Tunnel and encrypted backups in Cloudflare R2; certified under the EU-US Data Privacy Framework). **Legal basis:** your consent, Art. 6(1)(a) GDPR and § 25(1) TDDDG. **Withdrawal** at any time under *More → Privacy → Usage statistics*; nothing is sent afterwards and the app deletes the installation identifier immediately. **Retention:** deleted after 24 months at the latest.

## Share extension and widget

The share extension sends shared content only to your Nod server. It uses the same server address and token as the app, shared through this device's keychain. Neither the share extension nor the widget sends crash, performance or statistics data.

## What does not happen

No ads, no sharing with third parties for advertising, no statistics without your consent, no ad tracking, no access to device location (GPS), no contacts, no camera. Photos and files only when you pick an attachment yourself.

## Your rights

Access, rectification, erasure, restriction, objection and a complaint to a supervisory authority. Sentry data contains no name and no account; usage statistics are linked only to a random identifier you cannot view, so we usually cannot match requests (Art. 11 GDPR). Withdrawal deletes the identifier on your device; server data is deleted after 24 months at the latest. Contact: nodios@faradejo.com
