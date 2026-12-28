import CoreLocation
import Foundation

public struct WeatherSnapshot: Equatable, Sendable {
    public let locationName: String
    public let temperatureCelsius: Double
    public let highCelsius: Double
    public let lowCelsius: Double
    public let windKmh: Double
    public let humidityPercent: Int
    public let weatherCode: Int
    public let conditionLabel: String
    public let symbolName: String
    public let updatedAt: Date

    public func formattedTemp(fahrenheit: Bool) -> String {
        let value = fahrenheit ? (temperatureCelsius * 9.0 / 5.0 + 32.0) : temperatureCelsius
        return "\(Int(value.rounded()))°"
    }
}

/// Fetches live weather using CoreLocation or manual city lookup via Open-Meteo.
@MainActor
public final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    public static let shared = WeatherService()

    @Published public private(set) var snapshot: WeatherSnapshot?
    @Published public private(set) var lastError: String?

    private let locationManager = CLLocationManager()
    private var lastCoordinate: CLLocationCoordinate2D?

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    public func refresh(manualCity: String) {
        let trimmed = manualCity.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            Task { await fetchForCity(trimmed) }
            return
        }

        if let coord = lastCoordinate {
            Task { await fetchForecast(lat: coord.latitude, lon: coord.longitude, label: "Current Location") }
            return
        }

        let auth = locationManager.authorizationStatus
        if auth == .authorizedAlways || auth == .authorized {
            locationManager.requestLocation()
        } else {
            // Fallback to Cupertino/local weather if location not granted and no manual city entered
            Task { await fetchForecast(lat: 37.323, lon: -122.032, label: "Local") }
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.lastCoordinate = loc.coordinate
            await self.fetchForecast(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, label: "Current Location")
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.lastError = error.localizedDescription
        }
    }

    private func fetchForCity(_ city: String) async {
        guard let encoded = city.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=1") else {
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(GeocodingResponse.self, from: data)
            if let first = decoded.results?.first {
                await fetchForecast(lat: first.latitude, lon: first.longitude, label: first.name)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func fetchForecast(lat: Double, lon: Double, label: String) async {
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1"
        guard let url = URL(string: urlStr) else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(ForecastResponse.self, from: data)
            let code = decoded.current.weatherCode
            let mapped = Self.mapWMO(code: code)
            snapshot = WeatherSnapshot(
                locationName: label,
                temperatureCelsius: decoded.current.temperature2m,
                highCelsius: decoded.daily?.temperature2mMax.first ?? decoded.current.temperature2m,
                lowCelsius: decoded.daily?.temperature2mMin.first ?? decoded.current.temperature2m,
                windKmh: decoded.current.windSpeed10m,
                humidityPercent: decoded.current.relativeHumidity2m,
                weatherCode: code,
                conditionLabel: mapped.label,
                symbolName: mapped.symbol,
                updatedAt: Date()
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    public static func mapWMO(code: Int) -> (label: String, symbol: String) {
        switch code {
        case 0: return ("Clear", "sun.max.fill")
        case 1, 2: return ("Partly Cloudy", "cloud.sun.fill")
        case 3: return ("Overcast", "cloud.fill")
        case 45, 48: return ("Fog", "cloud.fog.fill")
        case 51...67: return ("Rain", "cloud.rain.fill")
        case 71...77: return ("Snow", "cloud.snow.fill")
        case 80...82: return ("Showers", "cloud.heavyrain.fill")
        case 95...99: return ("Thunderstorm", "cloud.bolt.rain.fill")
        default: return ("Cloudy", "cloud.fill")
        }
    }

    private struct GeocodingResponse: Decodable {
        struct Result: Decodable {
            let name: String
            let latitude: Double
            let longitude: Double
        }
        let results: [Result]?
    }

    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let temperature2m: Double
            let relativeHumidity2m: Int
            let weatherCode: Int
            let windSpeed10m: Double

            enum CodingKeys: String, CodingKey {
                case temperature2m = "temperature_2m"
                case relativeHumidity2m = "relative_humidity_2m"
                case weatherCode = "weather_code"
                case windSpeed10m = "wind_speed_10m"
            }
        }
        struct Daily: Decodable {
            let temperature2mMax: [Double]
            let temperature2mMin: [Double]
            enum CodingKeys: String, CodingKey {
                case temperature2mMax = "temperature_2m_max"
                case temperature2mMin = "temperature_2m_min"
            }
        }
        let current: Current
        let daily: Daily?
    }
}
