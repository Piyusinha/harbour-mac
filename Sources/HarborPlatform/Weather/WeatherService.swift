#if os(macOS)
import CoreLocation
import Foundation
import HarborCore

public enum WeatherServiceError: LocalizedError {
    case locationUnavailable
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .locationUnavailable: return "Location unavailable. Set a city in the Weather widget settings."
        case .network(let m): return "Weather unavailable: \(m)"
        }
    }
}

/// Weather from Open-Meteo (free, no API key; https://open-meteo.com).
///
/// Location comes from a configured city (geocoded via Open-Meteo) or, if none
/// is set, a one-shot CoreLocation fix. Results are cached for 15 minutes.
public final class WeatherService: WeatherProviding {
    /// When set, this city is used instead of the Mac's location.
    public var cityOverride: String? {
        didSet { if oldValue != cityOverride { invalidateCache() } }
    }
    public var cacheLifetime: TimeInterval = 15 * 60

    private let session: URLSession
    private let locator: OneShotLocator
    private let lock = NSLock()
    private var cache: [String: WeatherReport] = [:]
    private var geocodeCache: [String: (String, GeoCoordinate)] = [:]
    private var lastPlace: (GeoCoordinate, String)?

    public init(session: URLSession = .shared, cityOverride: String? = nil) {
        self.session = session
        self.cityOverride = cityOverride
        self.locator = OneShotLocator()
    }

    public func invalidateCache() { lock.lock(); cache.removeAll(); lock.unlock() }

    public func currentWeather(unit: TemperatureUnit) async throws -> WeatherReport {
        let city = cityOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "\(unit.rawValue)|\(city ?? "auto")"
        lock.lock()
        if let cached = cache[key], Date().timeIntervalSince(cached.fetchedAt) < cacheLifetime { lock.unlock(); return cached }
        lock.unlock()

        let (name, coordinate) = try await resolvePlace(city: city?.isEmpty == false ? city : nil)
        guard let url = OpenMeteo.forecastURL(for: coordinate, unit: unit) else { throw WeatherServiceError.network("bad URL") }
        let data = try await fetch(url)
        let report = try OpenMeteo.decodeForecast(data, locationName: name, unit: unit)
        lock.lock(); cache[key] = report; lock.unlock()
        return report
    }

    private func resolvePlace(city: String?) async throws -> (String, GeoCoordinate) {
        if let city {
            lock.lock(); let cached = geocodeCache[city.lowercased()]; lock.unlock()
            if let cached { return cached }
            guard let url = OpenMeteo.geocodingURL(city: city) else { throw WeatherServiceError.locationUnavailable }
            let result = try OpenMeteo.decodeGeocoding(try await fetch(url))
            lock.lock(); geocodeCache[city.lowercased()] = (result.name, result.coordinate); lock.unlock()
            return (result.name, result.coordinate)
        }
        guard let location = await locator.requestLocation() else {
            if let last = lastPlace { return (last.1, last.0) }
            throw WeatherServiceError.locationUnavailable
        }
        let coordinate = GeoCoordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let name = await Self.placeName(for: location) ?? "Current Location"
        lastPlace = (coordinate, name)
        return (name, coordinate)
    }

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Harbor (macOS dock)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw WeatherServiceError.network("HTTP \(http.statusCode)")
            }
            return data
        } catch let e as WeatherServiceError {
            throw e
        } catch {
            throw WeatherServiceError.network(error.localizedDescription)
        }
    }

    private static func placeName(for location: CLLocation) async -> String? {
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location)
        return placemarks?.first?.locality ?? placemarks?.first?.name
    }
}

/// Wraps CLLocationManager for a single fix with a timeout.
/// CLLocationManager must be created and used on the main thread.
final class OneShotLocator: NSObject, CLLocationManagerDelegate {
    private var manager: CLLocationManager?
    private var continuations: [CheckedContinuation<CLLocation?, Never>] = []
    private var cached: CLLocation?

    private func setUp() -> CLLocationManager {
        if let manager { return manager }
        let m = CLLocationManager()
        m.desiredAccuracy = kCLLocationAccuracyKilometer
        m.delegate = self
        manager = m
        return m
    }

    func requestLocation(timeout: TimeInterval = 10) async -> CLLocation? {
        if let cached, Date().timeIntervalSince(cached.timestamp) < 30 * 60 { return cached }
        return await withCheckedContinuation { (cont: CheckedContinuation<CLLocation?, Never>) in
            DispatchQueue.main.async {
                let m = self.setUp()
                self.continuations.append(cont)
                switch m.authorizationStatus {
                case .notDetermined:
                    m.requestWhenInUseAuthorization()
                case .denied, .restricted:
                    self.finish(nil); return
                default:
                    break
                }
                m.requestLocation()
                DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(self?.cached) }
            }
        }
    }

    /// Main thread only.
    private func finish(_ location: CLLocation?) {
        let waiting = continuations
        continuations.removeAll()
        waiting.forEach { $0.resume(returning: location) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        DispatchQueue.main.async { self.cached = last; self.finish(last) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.finish(self.cached) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            switch manager.authorizationStatus {
            case .denied, .restricted: self.finish(nil)
            case .notDetermined: break
            default: if !self.continuations.isEmpty { manager.requestLocation() }
            }
        }
    }
}
#endif
