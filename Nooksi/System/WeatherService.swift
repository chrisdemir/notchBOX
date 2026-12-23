import CoreLocation
import Foundation
import OSLog

struct WeatherSettings: Codable, Equatable, Sendable {
    var isEnabled = true
}

struct WeatherSnapshot: Codable, Equatable, Sendable {
    var temperature: Double
    var code: Int
    var isDay: Bool
    var fetchedAt: Date

    var temperatureText: String { "\(Int(temperature.rounded()))°" }

    /// WMO weather interpretation codes as documented by Open-Meteo.
    var symbol: String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    var description: String {
        switch code {
        case 0: String(localized: "Klar")
        case 1, 2: String(localized: "Leicht bewölkt")
        case 45, 48: String(localized: "Nebel")
        case 51...57: String(localized: "Nieselregen")
        case 61...67, 80...82: String(localized: "Regen")
        case 71...77, 85, 86: String(localized: "Schnee")
        case 95...99: String(localized: "Gewitter")
        default: String(localized: "Bewölkt")
        }
    }
}

enum WeatherAPI {
    /// One decimal is roughly ten kilometres: enough for weather, too coarse
    /// to tell where exactly this Mac is.
    static func url(latitude: Double, longitude: Double) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        func rounded(_ value: Double) -> String {
            String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
        components.queryItems = [
            .init(name: "latitude", value: rounded(latitude)),
            .init(name: "longitude", value: rounded(longitude)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "temperature_unit", value: Locale.current.measurementSystem == .us ? "fahrenheit" : "celsius")
        ]
        return components.url!
    }

    static func decode(_ data: Data, now: Date = Date()) throws -> WeatherSnapshot {
        struct Response: Decodable {
            struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
            let current: Current
        }
        let current = try JSONDecoder().decode(Response.self, from: data).current
        return .init(temperature: current.temperature_2m, code: current.weather_code, isDay: current.is_day == 1, fetchedAt: now)
    }
}

/// Shows the current weather at this Mac's approximate location. Without
/// permission, or without a recent value, `current` is nil and the UI hides it.
@MainActor
final class WeatherService: NSObject, ObservableObject {
    static let refreshInterval: TimeInterval = 1_800
    static let maximumAge: TimeInterval = 3 * 3_600

    @Published private(set) var current: WeatherSnapshot?
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private let defaults: UserDefaults
    private let cacheKey = "weather.current"
    private let logger = Logger(subsystem: "com.chrisdemir.Nooksi", category: "Weather")
    private var manager: CLLocationManager?
    private var ticker: Task<Void, Never>?
    private var fetchTask: Task<Void, Never>?
    private var isEnabled = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }

    func restoreCache() {
        if let data = defaults.data(forKey: cacheKey), let cached = try? JSONDecoder().decode(WeatherSnapshot.self, from: data),
           Date().timeIntervalSince(cached.fetchedAt) < Self.maximumAge { current = cached }
    }

    func configure(enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        guard enabled else {
            stop()
            current = nil
            defaults.removeObject(forKey: cacheKey)
            return
        }
        restoreCache()
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        self.manager = manager
        authorization = manager.authorizationStatus
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                // Short ticks notice waking from sleep; refresh() skips fresh values.
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    func stop() {
        isEnabled = false
        ticker?.cancel()
        fetchTask?.cancel()
        manager?.delegate = nil
        manager = nil
    }

    func requestAccess() {
        guard let manager, manager.authorizationStatus == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    private func refresh() {
        if let current, Date().timeIntervalSince(current.fetchedAt) >= Self.maximumAge { self.current = nil }
        guard let manager, Self.isAuthorized(manager.authorizationStatus) else { return }
        if let current, Date().timeIntervalSince(current.fetchedAt) < Self.refreshInterval { return }
        manager.requestLocation()
    }

    private func fetch(latitude: Double, longitude: Double) {
        fetchTask?.cancel()
        fetchTask = Task { [weak self] in
            do {
                let (data, response) = try await URLSession.shared.data(from: WeatherAPI.url(latitude: latitude, longitude: longitude))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
                let snapshot = try WeatherAPI.decode(data)
                guard !Task.isCancelled, let self, self.isEnabled else { return }
                self.current = snapshot
                self.defaults.set(try? JSONEncoder().encode(snapshot), forKey: self.cacheKey)
            } catch {
                self?.logger.debug("Weather unavailable: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    static func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        status == .authorizedAlways || status == .authorized
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            self.refresh()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in self.fetch(latitude: coordinate.latitude, longitude: coordinate.longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.logger.debug("Location unavailable") }
    }
}
