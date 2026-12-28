import AppKit
import CoreLocation
import Foundation

public struct HourlyForecastPoint: Equatable, Sendable, Identifiable {
    public var id: String { label }
    public let label: String
    public let temperatureCelsius: Double
    public let conditionLabel: String
    public let symbolName: String
    public let precipitationProbability: Int?

    public init(
        label: String,
        temperatureCelsius: Double,
        conditionLabel: String,
        symbolName: String,
        precipitationProbability: Int? = nil
    ) {
        self.label = label
        self.temperatureCelsius = temperatureCelsius
        self.conditionLabel = conditionLabel
        self.symbolName = symbolName
        self.precipitationProbability = precipitationProbability
    }
}

public struct DailyForecastPoint: Equatable, Sendable, Identifiable {
    public var id: String { label }
    public let label: String
    public let highCelsius: Double
    public let lowCelsius: Double
    public let conditionLabel: String
    public let symbolName: String
    public let precipitationProbability: Int?

    public init(
        label: String,
        highCelsius: Double,
        lowCelsius: Double,
        conditionLabel: String,
        symbolName: String,
        precipitationProbability: Int? = nil
    ) {
        self.label = label
        self.highCelsius = highCelsius
        self.lowCelsius = lowCelsius
        self.conditionLabel = conditionLabel
        self.symbolName = symbolName
        self.precipitationProbability = precipitationProbability
    }
}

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
    public let sourceName: String
    public let feelsLikeCelsius: Double?
    public let activeAlertCount: Int
    public let primaryAlertHeadline: String?
    public let hourlyForecast: [HourlyForecastPoint]
    public let dailyForecast: [DailyForecastPoint]

    public init(
        locationName: String,
        temperatureCelsius: Double,
        highCelsius: Double,
        lowCelsius: Double,
        windKmh: Double,
        humidityPercent: Int,
        weatherCode: Int,
        conditionLabel: String,
        symbolName: String,
        updatedAt: Date,
        sourceName: String = "Open-Meteo",
        feelsLikeCelsius: Double? = nil,
        activeAlertCount: Int = 0,
        primaryAlertHeadline: String? = nil,
        hourlyForecast: [HourlyForecastPoint] = [],
        dailyForecast: [DailyForecastPoint] = []
    ) {
        self.locationName = locationName
        self.temperatureCelsius = temperatureCelsius
        self.highCelsius = highCelsius
        self.lowCelsius = lowCelsius
        self.windKmh = windKmh
        self.humidityPercent = humidityPercent
        self.weatherCode = weatherCode
        self.conditionLabel = conditionLabel
        self.symbolName = symbolName
        self.updatedAt = updatedAt
        self.sourceName = sourceName
        self.feelsLikeCelsius = feelsLikeCelsius
        self.activeAlertCount = activeAlertCount
        self.primaryAlertHeadline = primaryAlertHeadline
        self.hourlyForecast = hourlyForecast
        self.dailyForecast = dailyForecast
    }

    public func formattedTemp(fahrenheit: Bool) -> String {
        Self.formatTemperature(temperatureCelsius, fahrenheit: fahrenheit)
    }

    public static func formatTemperature(_ celsius: Double, fahrenheit: Bool) -> String {
        let value = fahrenheit ? (celsius * 9.0 / 5.0 + 32.0) : celsius
        return "\(Int(value.rounded()))°"
    }
}

public enum DreadcastClientError: Error, LocalizedError, Equatable {
    case helperNotFound
    case cliError(code: String, message: String)
    case unparseableOutput
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .helperNotFound:
            return "Dreadcast helper not installed at /Applications/Dreadcast.app"
        case .cliError(_, let message):
            return message
        case .unparseableOutput:
            return "Could not parse weather output from Dreadcast."
        case .timedOut:
            return "Timed out waiting for Dreadcast IPC response."
        }
    }
}

/// Pure JSON / status-line parser for `/Applications/Dreadcast.app/Contents/Helpers/dreadcast-mcp`.
public enum DreadcastWeatherParser {
    public static func parse(
        statusData: Data?,
        forecastData: Data? = nil,
        eventsData: Data? = nil,
        statusLine: String? = nil
    ) -> Result<WeatherSnapshot, DreadcastClientError> {
        var rootDict: [String: Any]?
        if let statusData {
            if let unwrapped = unwrapPayload(from: statusData) {
                if let err = extractError(from: unwrapped) {
                    return .failure(err)
                }
                rootDict = unwrapped
            }
        }

        let forecastDict = forecastData.flatMap { unwrapPayload(from: $0) }
        let eventsDict = eventsData.flatMap { unwrapPayload(from: $0) }

        if let rootDict {
            if let snapshot = buildSnapshot(status: rootDict, forecast: forecastDict, events: eventsDict) {
                return .success(snapshot)
            }
        }

        if let statusLine, let parsedLine = parseStatusLine(statusLine) {
            return .success(parsedLine)
        }

        return .failure(.unparseableOutput)
    }

    /// Unwraps raw JSON or MCP-style `{ "result": { "structuredContent": ... } }` / `{ "content": [{"text": "..."}] }`.
    public static func unwrapPayload(from data: Data) -> [String: Any]? {
        guard let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let err = rawObj["error"] as? [String: Any] {
            return ["error": err]
        }
        if let result = rawObj["result"] as? [String: Any] {
            return unwrapPayload(fromDict: result)
        }
        return unwrapPayload(fromDict: rawObj)
    }

    private static func unwrapPayload(fromDict dict: [String: Any]) -> [String: Any] {
        if let structured = dict["structuredContent"] as? [String: Any] {
            return structured
        }
        if let content = dict["content"] as? [[String: Any]],
           let firstText = content.first?["text"] as? String,
           let textData = firstText.data(using: .utf8),
           let inner = try? JSONSerialization.jsonObject(with: textData) as? [String: Any] {
            return inner
        }
        return dict
    }

    private static func extractError(from dict: [String: Any]) -> DreadcastClientError? {
        guard let err = dict["error"] as? [String: Any] else { return nil }
        let code = (err["code"] as? String) ?? "error"
        let msg = (err["message"] as? String) ?? "Dreadcast error"
        return .cliError(code: code, message: msg)
    }

    private static func buildSnapshot(
        status: [String: Any],
        forecast: [String: Any]?,
        events: [String: Any]?
    ) -> WeatherSnapshot? {
        let conditions = (status["currentConditions"] as? [String: Any])
            ?? (status["current_conditions"] as? [String: Any])
            ?? (status["conditions"] as? [String: Any])
            ?? (status["current"] as? [String: Any])
            ?? (status["weather"] as? [String: Any])
            ?? status

        let tempUnitHint = stringValue(in: [conditions, status], keys: ["temperature_unit", "temperatureUnit", "unit"]) ?? "C"
        guard let rawTemp = doubleValue(in: [conditions, status], keys: ["temperatureC", "temperature_c", "temp_c", "temperature", "temp"]) else {
            return nil
        }

        let explicitCelsius = doubleValue(in: [conditions, status], keys: ["temperatureC", "temperature_c", "temp_c"]) != nil
        let isF = !explicitCelsius && tempUnitHint.uppercased().contains("F")
        let tempC = isF ? ((rawTemp - 32.0) * 5.0 / 9.0) : rawTemp

        let rawFeels = doubleValue(in: [conditions, status], keys: ["feelsLikeC", "feels_like_c", "feelsLike", "feels_like", "apparentTemperature"])
        let feelsLikeC = rawFeels.map { isF ? (($0 - 32.0) * 5.0 / 9.0) : $0 }

        let humidity = Int((doubleValue(in: [conditions, status], keys: ["humidity", "humidityPercent", "relative_humidity", "relativeHumidity"]) ?? 50).rounded())

        let windUnitHint = stringValue(in: [conditions, status], keys: ["wind_speed_unit", "windSpeedUnit"]) ?? "km/h"
        let rawWind = doubleValue(in: [conditions, status], keys: ["windKmh", "wind_kmh", "windSpeed", "wind_speed", "wind"]) ?? 0
        let windKmh = normalizeWindToKmh(rawWind, unit: windUnitHint)

        let conditionText = stringValue(in: [conditions, status], keys: ["condition", "conditionLabel", "summary", "weather", "description"]) ?? "Clear"
        let symbol = mapConditionToSymbol(conditionText)
        let locationName = extractLocationName(from: status)

        let hourly = parseHourly(forecast: forecast, defaultFahrenheit: isF)
        let daily = parseDaily(forecast: forecast, defaultFahrenheit: isF)

        let rawHigh = doubleValue(in: [conditions, status], keys: ["temperatureMax", "highC", "high"]) ?? daily.first?.highCelsius
        let rawLow = doubleValue(in: [conditions, status], keys: ["temperatureMin", "lowC", "low"]) ?? daily.first?.lowCelsius
        let highC = rawHigh.map { (daily.first != nil && $0 == daily.first?.highCelsius) ? $0 : (isF ? (($0 - 32.0) * 5.0 / 9.0) : $0) } ?? tempC
        let lowC = rawLow.map { (daily.first != nil && $0 == daily.first?.lowCelsius) ? $0 : (isF ? (($0 - 32.0) * 5.0 / 9.0) : $0) } ?? tempC

        let (alertCount, alertHeadline) = extractAlerts(status: status, events: events)

        return WeatherSnapshot(
            locationName: locationName,
            temperatureCelsius: tempC,
            highCelsius: highC,
            lowCelsius: lowC,
            windKmh: windKmh,
            humidityPercent: humidity,
            weatherCode: 0,
            conditionLabel: conditionText,
            symbolName: symbol,
            updatedAt: Date(),
            sourceName: "Dreadcast",
            feelsLikeCelsius: feelsLikeC,
            activeAlertCount: alertCount,
            primaryAlertHeadline: alertHeadline,
            hourlyForecast: hourly,
            dailyForecast: daily
        )
    }

    private static func extractLocationName(from status: [String: Any]) -> String {
        if let loc = status["location"] as? [String: Any],
           let name = stringValue(in: [loc], keys: ["name", "displayName", "locality", "city", "label", "zip"]) {
            return name
        }
        return stringValue(in: [status], keys: ["locationName", "location_name", "city", "place", "location"]) ?? "Dreadcast"
    }

    private static func parseHourly(forecast: [String: Any]?, defaultFahrenheit: Bool) -> [HourlyForecastPoint] {
        guard let forecast,
              let items = (forecast["hourly"] as? [[String: Any]])
                ?? ((forecast["forecast"] as? [String: Any])?["hourly"] as? [[String: Any]]) else {
            return []
        }
        let fHint = stringValue(in: [forecast], keys: ["temperature_unit", "temperatureUnit"])
        let isF = fHint?.uppercased().contains("F") ?? defaultFahrenheit

        return items.prefix(8).enumerated().compactMap { idx, item in
            guard let raw = doubleValue(in: [item], keys: ["temperatureC", "temperature_c", "temperature", "temp"]) else {
                return nil
            }
            let explicitC = item["temperatureC"] != nil || item["temperature_c"] != nil
            let tempC = (!explicitC && isF) ? ((raw - 32.0) * 5.0 / 9.0) : raw
            let label = stringValue(in: [item], keys: ["time", "hour", "label", "timestamp"]) ?? "+\(idx + 1)h"
            let cond = stringValue(in: [item], keys: ["condition", "summary"]) ?? "Forecast"
            let precip = intValue(in: [item], keys: ["precipitationProbability", "precipitation_probability", "precipChance"])
            return HourlyForecastPoint(
                label: shortHourLabel(label),
                temperatureCelsius: tempC,
                conditionLabel: cond,
                symbolName: mapConditionToSymbol(cond),
                precipitationProbability: precip
            )
        }
    }

    private static func parseDaily(forecast: [String: Any]?, defaultFahrenheit: Bool) -> [DailyForecastPoint] {
        guard let forecast,
              let items = (forecast["daily"] as? [[String: Any]])
                ?? ((forecast["forecast"] as? [String: Any])?["daily"] as? [[String: Any]]) else {
            return []
        }
        let fHint = stringValue(in: [forecast], keys: ["temperature_unit", "temperatureUnit"])
        let isF = fHint?.uppercased().contains("F") ?? defaultFahrenheit

        return items.prefix(5).enumerated().compactMap { idx, item in
            guard let rawMax = doubleValue(in: [item], keys: ["temperatureMax", "temperature_max", "high", "max"]),
                  let rawMin = doubleValue(in: [item], keys: ["temperatureMin", "temperature_min", "low", "min"]) else {
                return nil
            }
            let highC = isF ? ((rawMax - 32.0) * 5.0 / 9.0) : rawMax
            let lowC = isF ? ((rawMin - 32.0) * 5.0 / 9.0) : rawMin
            let label = stringValue(in: [item], keys: ["day", "date", "label"]) ?? "Day \(idx + 1)"
            let cond = stringValue(in: [item], keys: ["condition", "summary"]) ?? "Forecast"
            let precip = intValue(in: [item], keys: ["precipitationProbabilityMax", "precipitation_probability_max", "precipChance"])
            return DailyForecastPoint(
                label: label,
                highCelsius: highC,
                lowCelsius: lowC,
                conditionLabel: cond,
                symbolName: mapConditionToSymbol(cond),
                precipitationProbability: precip
            )
        }
    }

    private static func extractAlerts(status: [String: Any], events: [String: Any]?) -> (Int, String?) {
        let arrays: [[[String: Any]]] = [
            (events?["alerts"] as? [[String: Any]]) ?? [],
            (events?["events"] as? [[String: Any]]) ?? [],
            (status["alerts"] as? [[String: Any]]) ?? []
        ]
        for arr in arrays where !arr.isEmpty {
            let headline = stringValue(in: [arr[0]], keys: ["headline", "event", "title", "name"])
            return (arr.count, headline)
        }
        if let counts = status["activeEventCounts"] as? [String: Any] ?? status["event_counts"] as? [String: Any],
           let alertsCount = intValue(in: [counts], keys: ["alerts", "total"]) {
            return (alertsCount, nil)
        }
        return (intValue(in: [status], keys: ["alertCount", "alert_count", "activeAlerts"]) ?? 0, nil)
    }

    /// Parses fallback single-line status text from `dreadcast-mcp --status-line`, e.g. `72°F Partly Cloudy · Naples`.
    public static func parseStatusLine(_ text: String) -> WeatherSnapshot? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("{") else { return nil }

        let pattern = #"(-?\d+(?:\.\d+)?)\s*°\s*([CFcf]?)\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let tempRange = Range(match.range(at: 1), in: trimmed),
              let rawValue = Double(trimmed[tempRange]) else {
            return nil
        }

        let unit: String
        if let unitRange = Range(match.range(at: 2), in: trimmed) {
            unit = String(trimmed[unitRange]).uppercased()
        } else {
            unit = "F"
        }
        let tempC = unit == "C" ? rawValue : ((rawValue - 32.0) * 5.0 / 9.0)

        var condition = "Current"
        var location = "Dreadcast"
        if let restRange = Range(match.range(at: 3), in: trimmed) {
            let rest = String(trimmed[restRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = rest.components(separatedBy: "·")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if let first = parts.first { condition = first }
            if parts.count >= 2 { location = parts[1] }
        }

        return WeatherSnapshot(
            locationName: location,
            temperatureCelsius: tempC,
            highCelsius: tempC,
            lowCelsius: tempC,
            windKmh: 0,
            humidityPercent: 0,
            weatherCode: 0,
            conditionLabel: condition,
            symbolName: mapConditionToSymbol(condition),
            updatedAt: Date(),
            sourceName: "Dreadcast"
        )
    }

    public static func mapConditionToSymbol(_ condition: String) -> String {
        let lower = condition.lowercased()
        if lower.contains("thunder") || lower.contains("lightning") || lower.contains("storm") {
            return "cloud.bolt.rain.fill"
        }
        if lower.contains("snow") || lower.contains("blizzard") || lower.contains("sleet") || lower.contains("flur") {
            return "cloud.snow.fill"
        }
        if lower.contains("heavy rain") || lower.contains("downpour") {
            return "cloud.heavyrain.fill"
        }
        if lower.contains("rain") || lower.contains("shower") || lower.contains("drizzle") {
            return "cloud.rain.fill"
        }
        if lower.contains("fog") || lower.contains("mist") || lower.contains("haze") {
            return "cloud.fog.fill"
        }
        if lower.contains("wind") || lower.contains("breez") {
            return "wind"
        }
        if lower.contains("partly") || lower.contains("mostly clear") || lower.contains("few clouds") {
            return "cloud.sun.fill"
        }
        if lower.contains("cloud") || lower.contains("overcast") {
            return "cloud.fill"
        }
        if lower.contains("clear") || lower.contains("sun") {
            return "sun.max.fill"
        }
        return "cloud.sun.fill"
    }

    private static func normalizeWindToKmh(_ value: Double, unit: String) -> Double {
        let lower = unit.lowercased()
        if lower.contains("mph") || lower.contains("mi") {
            return value * 1.60934
        }
        if lower.contains("kt") || lower.contains("knot") {
            return value * 1.852
        }
        if lower.contains("m/s") {
            return value * 3.6
        }
        return value
    }

    private static func shortHourLabel(_ raw: String) -> String {
        if raw.count >= 16, let tIdx = raw.firstIndex(of: "T") {
            let afterT = raw[raw.index(after: tIdx)...]
            return String(afterT.prefix(5))
        }
        return raw
    }

    private static func doubleValue(in dicts: [[String: Any]], keys: [String]) -> Double? {
        for dict in dicts {
            for key in keys {
                if let d = dict[key] as? Double { return d }
                if let i = dict[key] as? Int { return Double(i) }
                if let s = dict[key] as? String, let d = Double(s) { return d }
            }
        }
        return nil
    }

    private static func intValue(in dicts: [[String: Any]], keys: [String]) -> Int? {
        for dict in dicts {
            for key in keys {
                if let i = dict[key] as? Int { return i }
                if let d = dict[key] as? Double { return Int(d.rounded()) }
            }
        }
        return nil
    }

    private static func stringValue(in dicts: [[String: Any]], keys: [String]) -> String? {
        for dict in dicts {
            for key in keys {
                if let s = dict[key] as? String, !s.isEmpty { return s }
            }
        }
        return nil
    }
}

/// Fetches live weather using Dreadcast CLI/API (`dreadcast-mcp`) with Open-Meteo + CoreLocation fallback.
@MainActor
public final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    public static let shared = WeatherService()
    nonisolated public static let defaultDreadcastHelperPath = "/Applications/Dreadcast.app/Contents/Helpers/dreadcast-mcp"

    @Published public private(set) var snapshot: WeatherSnapshot?
    @Published public private(set) var lastError: String?
    @Published public private(set) var dreadcastStatusNote: String?

    private let locationManager = CLLocationManager()
    private var lastCoordinate: CLLocationCoordinate2D?
    private let dreadcastHelperPath: String

    public init(dreadcastHelperPath: String = WeatherService.defaultDreadcastHelperPath) {
        self.dreadcastHelperPath = dreadcastHelperPath
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    public var isDreadcastInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: dreadcastHelperPath)
    }

    public func refresh(manualCity: String, provider: WeatherProviderPreference = .auto) {
        let trimmed = manualCity.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            if provider != .openMeteo && isDreadcastInstalled && trimmed.isEmpty {
                switch await fetchFromDreadcast() {
                case .success(let dreadcastSnapshot):
                    self.snapshot = dreadcastSnapshot
                    self.lastError = nil
                    self.dreadcastStatusNote = "Connected to Dreadcast"
                    return
                case .failure(let err):
                    self.dreadcastStatusNote = err.localizedDescription
                    if provider == .dreadcast {
                        self.lastError = err.localizedDescription
                        return
                    }
                }
            }

            if !trimmed.isEmpty {
                await fetchForCity(trimmed)
                return
            }

            if let coord = lastCoordinate {
                await fetchForecast(lat: coord.latitude, lon: coord.longitude, label: "Current Location")
                return
            }

            let auth = locationManager.authorizationStatus
            if auth == .authorizedAlways || auth == .authorized {
                locationManager.requestLocation()
            } else {
                await fetchForecast(lat: 37.323, lon: -122.032, label: "Local")
            }
        }
    }

    public func openDreadcastApp() {
        if isDreadcastInstalled {
            Task.detached { [helperPath = self.dreadcastHelperPath] in
                _ = try? await Self.runCLI(path: helperPath, arguments: ["--call", "open_dreadcast", "{}", "--client", "SidebarLocal"], timeoutSeconds: 4)
            }
        }
        let appURL = URL(fileURLWithPath: "/Applications/Dreadcast.app")
        if FileManager.default.fileExists(atPath: appURL.path) {
            NSWorkspace.shared.open(appURL)
        }
    }

    private func fetchFromDreadcast() async -> Result<WeatherSnapshot, DreadcastClientError> {
        guard isDreadcastInstalled else { return .failure(.helperNotFound) }
        let helper = dreadcastHelperPath

        do {
            let statusData = try await Self.runCLI(
                path: helper,
                arguments: ["--call", "get_status", "{}", "--client", "SidebarLocal"],
                timeoutSeconds: 6
            )
            // Check immediately if status returned an IPC/availability error before firing extra calls
            if let dict = DreadcastWeatherParser.unwrapPayload(from: statusData),
               let err = dict["error"] as? [String: Any] {
                let code = (err["code"] as? String) ?? "error"
                let msg = (err["message"] as? String) ?? "Dreadcast unavailable"
                // Try status-line once if get_status returned an unexpected format
                if code == "unknown_tool" {
                    let lineData = try await Self.runCLI(path: helper, arguments: ["--status-line"], timeoutSeconds: 4)
                    return DreadcastWeatherParser.parse(statusData: nil, statusLine: String(data: lineData, encoding: .utf8))
                }
                return .failure(.cliError(code: code, message: msg))
            }

            async let forecastTask = try? Self.runCLI(
                path: helper,
                arguments: ["--call", "get_forecast", "{\"hours\":12,\"days\":3}", "--client", "SidebarLocal"],
                timeoutSeconds: 6
            )
            async let eventsTask = try? Self.runCLI(
                path: helper,
                arguments: ["--call", "list_events", "{\"kind\":\"alerts\"}", "--client", "SidebarLocal"],
                timeoutSeconds: 6
            )
            let (forecastData, eventsData) = await (forecastTask, eventsTask)
            return DreadcastWeatherParser.parse(statusData: statusData, forecastData: forecastData, eventsData: eventsData)
        } catch let err as DreadcastClientError {
            return .failure(err)
        } catch {
            return .failure(.unparseableOutput)
        }
    }

    nonisolated private static func runCLI(path: String, arguments: [String], timeoutSeconds: TimeInterval) async throws -> Data {
        try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: path)
                    proc.arguments = arguments
                    let stdout = Pipe()
                    let stderr = Pipe()
                    proc.standardOutput = stdout
                    proc.standardError = stderr
                    proc.terminationHandler = { _ in
                        let out = stdout.fileHandleForReading.readDataToEndOfFile()
                        let err = stderr.fileHandleForReading.readDataToEndOfFile()
                        continuation.resume(returning: out.isEmpty ? err : out)
                    }
                    do {
                        try proc.run()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                throw DreadcastClientError.timedOut
            }
            guard let first = try await group.next() else {
                throw DreadcastClientError.timedOut
            }
            group.cancelAll()
            return first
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
                updatedAt: Date(),
                sourceName: "Open-Meteo"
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
