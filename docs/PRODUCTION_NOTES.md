# nooksi 1.0 – Architektur und Abnahme

## Betroffene Komponenten

- `NotchStateReducer` bleibt die einzige Quelle für Overlay-Sichtbarkeit, Drag-Lock, Pin und Schließen.
- `ActivityCenter` besitzt parallele Aktivitäten, Priorisierung, manuelle Auswahl, Timer-Persistenz und den lokalen Verlauf. Kritische Ereignisse dürfen eine manuelle Kartenauswahl übernehmen; normale Ereignisse nicht.
- `ClipboardStore` beobachtet das Pasteboard nur nach Opt-in, filtert vertrauliche Typen, dedupliziert lokal und begrenzt den Verlauf auf 25 Einträge.
- `OverlayCoordinator` besitzt das transparente All-Spaces-Panel in fester Größe und die Displaywahl. Das Fenster wird nie animiert, nur die Form darin.
- `PointerTracker` entscheidet als einzige Stelle, ob der Zeiger auf der Insel ist, und lässt Klicks daneben zu den Apps darunter durch.
- `SystemMediaBridge` liest über den Helfer aus `MediaBridge/` die systemweite Wiedergabe und steuert sie.
- `WeatherService` lädt das Wetter von Open-Meteo mit auf eine Nachkommastelle gerundetem Standort.
- `NotchShape` ist die gemeinsame animierbare Bézier-Form für Idle, Glance und Expanded.
- `AppSettingsStore` speichert ein versioniertes typisiertes Payload pro Mac und Geometrie zusätzlich pro Display. Alte Payloads werden mit sicheren Standardwerten ergänzt.
- `ScreenshotCaptureService`, `SystemActivityMonitor`, `MediaProviderHub` und `ShelfStore` bleiben von der SwiftUI-Oberfläche getrennt.
- `UpdateController` startet Sparkle nur, wenn der Build eine HTTPS-Feed-URL und einen EdDSA-Public-Key enthält; beides setzt `scripts/package-release.sh`. Der Feed ist `appcast.xml` im neuesten GitHub-Release. Im Hintergrund gefundene Updates melden Insel und Menü, weil ein Fenster hinter anderen Apps ohne Dock-Symbol untergeht.

## API-Grenzen

- Dateiablage, File Promises, Quick Look, Share Sheet, Core Audio, IOKit-Akkuinformationen, Screen-Recording-Berechtigung und Login-Start verwenden öffentliche macOS-APIs.
- ActivityKit kann Live Activities von iPhone/iPad in der Mac-Menüleiste darstellen, erlaubt nativen macOS-Apps im aktuellen SDK aber nicht, eigene `Activity`-Instanzen zu starten. Timer werden deshalb über ein dynamisches natives `MenuBarExtra` gespiegelt.
- Interaktive Bereichs- und Fensteraufnahmen werden durch das mit macOS gelieferte `/usr/sbin/screencapture` ausgeführt. Apple stellt für einzelne interaktive Standbilder keine gleichwertige öffentliche Picker-API bereit. Der Aufruf ist in `ScreenshotCaptureService` isoliert und kann später durch ScreenCaptureKit ersetzt werden.
- Globale Medien laufen über das private MediaRemote-Framework. Normale Apps dürfen es seit macOS 15.4 nicht mehr lesen, deshalb lädt `/usr/bin/perl` den Helfer. Ein macOS-Update kann das brechen. Music und Spotify besitzen öffentliche Apple-Event-Fallbacks.
- Änderungen von Lautstärke und Helligkeit zeigt nur macOS an. nooksi beobachtet die Lautstärke allein für den eigenen Regler.
- Apples „Passwörter“ kopiert reinen Text ohne Markierung (geprüft unter macOS 26: `as_writeString:isSensitive:` und `safari_writeString:isSensitive:` setzen nur `public.utf8-plain-text`; `_sourceSigningIdentifier` bleibt leer). `ClipboardStore` merkt sich deshalb, welche Apps seit dem letzten Blick auf das Pasteboard vorne waren.
- Tastaturbeleuchtungswert, Akkus verbundener Geräte sowie Kamera-/Mikrofonnutzung werden nicht behauptet, wenn sie nicht zuverlässig über öffentliche APIs vorliegen. Entsprechende Events bleiben aus.

## Manuelle Testmatrix

### MacBook mit physischer Notch

- Idle ist genau so hoch wie die Hardware-Aussparung; links und rechts schließen die gewählten Elemente nahtlos an, ohne Inhalt bleibt nichts sichtbar.
- App-Menüs lassen sich nicht verschieben. `AppMenuObserver` liest ihre Position über die Bedienungshilfen (abschaltbar, ab Werk aus), die Insel gibt links Platz frei.
- Vollbild erkennt `FullScreenObserver` an Lage und Größe der sichtbaren Fenster. Neben einer echten Aussparung beginnen Vollbildfenster meist darunter; dort entscheidet die fehlende Menüleiste.
- Symbole der Menüleiste direkt neben der Aussparung und lange App-Menüs mit den Seitenteilen prüfen.
- Hover, Klick, Shortcut und schneller Richtungswechsel ohne 90°-Schulter oder Form-Sprung.
- Medien: Play/Pause mit einem Klick, Zurück/Weiter, Cover/Titel.
- Finder-Dateien und schwebende Screenshot-Miniatur hineinziehen; während des Drags App wechseln und die Zone verlassen.
- Dateien wieder herausziehen; die Notch darf weder umbauen noch hängen bleiben.
- Bereich-, Fenster- und Display-Screenshot testen; Notch darf nicht im Bild erscheinen.
- Systemlautstärke, Mute, internes Audio, Kopfhörer/Bluetooth/USB-Ausgabe wechseln.

### Mac/Display ohne Notch

- Notch-, Insel- und Pill-Form testen.
- Schulterbreite/-tiefe, Radius, Maße und Presets in der Live-Vorschau prüfen.
- Mehrere Displays: automatisch, Hauptdisplay, intern, Mauszeiger und „aktives Display“.

### Künstliche Notch mit 0 Pixel

- Ruhehöhe auf 0 setzen: keine sichtbare Fläche, Aktivierungs- und Drop-Zone bleiben erreichbar.
- Datei aus Finder direkt auf die geschlossene Zone ziehen; die Ablage öffnet einmal in ihrer endgültigen Größe.
- Abbruch stellt Media/Idle wieder her; erfolgreicher Drop bestätigt und kehrt zu Media/Idle zurück.

### Bedienung und Stabilität

- Reduce Motion aktivieren und alle Übergänge wiederholen.
- VoiceOver für Medienbuttons, Screenshot-Aktion, Pin, Navigation und Dateiaktionen prüfen.
- Quick Look mit Leertaste, Finder, Share/AirDrop, Entfernen, fehlende Datei und Neu-Zuordnen testen.
- Einstellungen und Modulreihenfolge ändern, App neu starten und auf einem zweiten Mac getrennte Werte prüfen.
- Timer starten, pausieren, App beenden/öffnen und Sleep/Wake testen; kritisches Timer-Ende muss die vorderste Aktivität werden.
- Clipboard-Opt-in, Deduplizierung, Pinning, 25er-Limit und Passwortmanager-/Concealed-Pasteboard testen.
- Reduce Transparency, Increase Contrast und Reduce Motion prüfen.
- Acht Stunden Idle: CPU durchschnittlich unter 1 %, kein stetiges Speicherwachstum, keine dauerhaft laufende Animation.

## Menu bar spacer

macOS only keeps menu bar items clear of a real camera housing. For the drawn island `MenuBarSpacer` adds an empty status item of nooksi's own, as wide as the island. Its place is set with the undocumented `NSStatusItem Preferred Position <autosaveName>` default of nooksi itself and checked with `CGWindowListCopyWindowInfo`, which needs no permission. Items of other apps are never changed; quitting nooksi restores their places. Items without room on the left are hidden by macOS. Long app menus can still reach under the island from the left. If a macOS update ignores the key, the spacer gives up after eight attempts.

## Living cover

`CoverBackdrop` renders one 64 px blurred copy per title. `LivingCoverBackground` rotates it with Core Animation, only while the overview is open and something plays. Reduce Motion stops the movement; Reduce Transparency and Increase Contrast remove the background.
