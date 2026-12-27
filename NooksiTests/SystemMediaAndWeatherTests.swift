import Foundation
import Testing
@testable import Nooksi

struct SystemMediaAndWeatherTests {
    private func message(_ json: String) throws -> SystemMediaMessage {
        try JSONDecoder().decode(SystemMediaMessage.self, from: Data(json.utf8))
    }

    @Test func bridgeMessageBecomesASnapshot() throws {
        let message = try message(#"{"title":"Video","artist":"Kanal","Duration":120,"ElapsedTime":30,"PlaybackRate":1,"timestamp":1000,"playing":true,"bundle":"com.apple.WebKit.GPU","parent":"com.apple.Safari","artworkKey":"a"}"#)
        let snapshot = SystemMediaBridge.snapshot(from: message, artwork: ("a", Data([1])))
        #expect(snapshot.title == "Video")
        #expect(snapshot.source == "Safari")
        #expect(snapshot.isPlaying)
        #expect(snapshot.artworkData == Data([1]))
        #expect(snapshot.elapsed(at: Date(timeIntervalSince1970: 1_010)) == 40)
        #expect(snapshot.elapsed(at: Date(timeIntervalSince1970: 9_000)) == 120)
        #expect(snapshot.capabilities.contains([.playPause, .seek, .next, .previous]))
    }

    @Test func coverOfThePreviousTitleIsNeverShown() throws {
        let message = try message(#"{"title":"Neu","artworkKey":"b"}"#)
        #expect(SystemMediaBridge.snapshot(from: message, artwork: ("a", Data([1]))).artworkData == nil)
    }

    @Test func emptyMessageMeansNothingPlays() throws {
        #expect(SystemMediaBridge.snapshot(from: try message(#"{"empty":true}"#)).title.isEmpty)
    }

    @Test func browserProfilesAndHelpersHaveReadableNames() {
        #expect(MediaSourceNames.name(for: "com.google.Chrome") == "Chrome")
        #expect(MediaSourceNames.name(for: "com.google.Chrome.helper") == "Chrome")
        #expect(MediaSourceNames.name(for: "org.mozilla.firefox") == "Firefox")
        #expect(MediaSourceNames.name(for: "") == "")
    }

    @Test func playersOnlyFillInWhenTheSystemKnowsNothingBetter() {
        let playing = MediaSnapshot(title: "A", isPlaying: true), paused = MediaSnapshot(title: "B")
        #expect(MediaProviderHub.bridgedProvider(system: playing, player: playing) == .primary)
        #expect(MediaProviderHub.bridgedProvider(system: paused, player: paused) == .primary)
        #expect(MediaProviderHub.bridgedProvider(system: paused, player: playing) == .fallback)
        #expect(MediaProviderHub.bridgedProvider(system: .empty, player: paused) == .fallback)
    }

    @Test func idleIslandPrefersMediaThenAgendaThenClock() {
        let now = Date()
        let event = CalendarEventSnapshot(id: "1", calendarID: "c", calendarName: "", color: [], title: "Termin", start: now.addingTimeInterval(600), end: now.addingTimeInterval(1_200), isAllDay: false, meetingURL: nil)
        let paused = MediaSnapshot(title: "Song")
        func resolve(_ media: MediaSnapshot, since: Date?, _ events: [CalendarEventSnapshot]) -> AmbientNotchContent? {
            AmbientNotchResolver.resolve(mode: .smart, hasPhysicalNotch: false, media: media, mediaPausedSince: since, events: events, enabledModules: NotchModule.allCases, now: now)
        }
        #expect(resolve(paused, since: now.addingTimeInterval(-10), [event]) == .media(paused))
        #expect(resolve(paused, since: now.addingTimeInterval(-400), [event]) == .agenda(event))
        #expect(resolve(.empty, since: nil, []) == .clock)
    }

    @Test func aTimerWaitsOnlyForMusicThatPlays() {
        let now = Date()
        let event = CalendarEventSnapshot(id: "1", calendarID: "c", calendarName: "", color: [], title: "Termin", start: now.addingTimeInterval(600), end: now.addingTimeInterval(1_200), isAllDay: false, meetingURL: nil)
        let timer = ActivityDescriptor(id: "t", kind: .timer, priority: .userAction, title: "Timer", subtitle: "", symbol: "timer",
                                       timer: .init(originalDuration: 60, remainingDuration: 60, deadline: now.addingTimeInterval(60)))
        var playing = MediaSnapshot(title: "Song"); playing.isPlaying = true
        func resolve(_ mode: AmbientNotchMode, _ media: MediaSnapshot, _ events: [CalendarEventSnapshot] = []) -> AmbientNotchContent? {
            AmbientNotchResolver.resolve(mode: mode, hasPhysicalNotch: false, media: media, mediaPausedSince: media.isPlaying ? nil : now, timer: timer, events: events, enabledModules: NotchModule.allCases, now: now)
        }
        #expect(resolve(.smart, playing, [event]) == .media(playing))
        #expect(resolve(.smart, MediaSnapshot(title: "Song"), [event]) == .timer(timer))
        #expect(resolve(.media, .empty) == .timer(timer))
        #expect(resolve(.agenda, playing, [event]) == .agenda(event))
        #expect(resolve(.agenda, playing) == .timer(timer))
        #expect(resolve(.off, .empty) == nil)
    }

    @Test func weatherRequestOnlyContainsACoarseLocation() throws {
        let url = WeatherAPI.url(latitude: 52.520008, longitude: -13.404954).absoluteString
        #expect(url.contains("latitude=52.5&"))
        #expect(url.contains("longitude=-13.4&"))
        #expect(!url.contains("52.52"))
    }

    @Test func weatherResponseIsDecoded() throws {
        let data = Data(#"{"latitude":52.5,"current_units":{"temperature_2m":"°C"},"current":{"time":"2026-12-23T22:00","interval":900,"temperature_2m":-0.4,"weather_code":71,"is_day":0}}"#.utf8)
        let weather = try WeatherAPI.decode(data)
        #expect(weather.temperatureText == "0°")
        #expect(weather.symbol == "cloud.snow.fill")
        #expect(!weather.isDay)
        #expect(throws: (any Error).self) { try WeatherAPI.decode(Data(#"{"error":true}"#.utf8)) }
    }

    @Test func countdownStaysShortAndUnambiguous() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = calendar.date(from: .init(year: 2026, month: 12, day: 23, hour: 10))!
        func event(_ minutes: Double, link: Bool = true) -> CalendarEventSnapshot {
            let start = now.addingTimeInterval(minutes * 60)
            return .init(id: "1", calendarID: "c", calendarName: "", color: [], title: "T", start: start, end: start.addingTimeInterval(1_800), isAllDay: false, meetingURL: link ? URL(string: "https://meet.google.com/x") : nil)
        }
        #expect(AgendaLogic.countdown(to: event(12), now: now, calendar: calendar).contains("12"))
        #expect(AgendaLogic.countdown(to: event(-5), now: now, calendar: calendar) == String(localized: "Jetzt"))
        #expect(AgendaLogic.countdown(to: event(24 * 60), now: now, calendar: calendar) != AgendaLogic.countdown(to: event(120), now: now, calendar: calendar))
        #expect(AgendaLogic.joinURL(for: event(10), now: now) != nil)
        #expect(AgendaLogic.joinURL(for: event(60), now: now) == nil)
        #expect(AgendaLogic.joinURL(for: event(10, link: false), now: now) == nil)
    }
}
