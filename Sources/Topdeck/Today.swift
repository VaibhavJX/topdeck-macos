import AppKit
import EventKit

final class Today: ObservableObject {
    struct Forecast: Codable {
        struct Current: Codable {
            let temperature_2m: Double
            let weather_code: Int
        }
        struct Daily: Codable {
            let time: [String]
            let weather_code: [Int]
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
        }
        let current: Current
        let daily: Daily
        struct Hourly: Codable {
            let time: [String]
            let precipitation_probability: [Int?]
            let weather_code: [Int?]
        }
        var hourly: Hourly?
        var timezone: String?

        func rainOnset(after now: Date) -> Date? {
            func rainy(_ code: Int) -> Bool {
                (51...67).contains(code) || (80...82).contains(code) || (95...99).contains(code)
            }
            guard !rainy(current.weather_code), let hourly, let timezone,
                  let zone = TimeZone(identifier: timezone) else { return nil }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            for (stamp, weather) in zip(hourly.time, zip(hourly.precipitation_probability, hourly.weather_code)) {
                guard let date = formatter.date(from: stamp), date > now else { continue }
                if date.timeIntervalSince(now) > 3 * 3600 { break }
                if let chance = weather.0, chance >= 50, let code = weather.1, rainy(code) { return date }
            }
            return nil
        }
    }

    struct Place: Codable, Identifiable {
        let id: Int
        let name: String
        let admin1: String?
        let country: String?
        let latitude: Double
        let longitude: Double
        var label: String { [name, admin1, country].compactMap { $0 }.joined(separator: ", ") }
    }

    private struct SavedWeather: Codable {
        let place: Place
        let forecast: Forecast?
        let updated: Date?
    }

    private static let weatherKey = "weather.selectedForecast"
    private let defaults: UserDefaults
    private var lastForecastAttempt = Date.distantPast
    private struct SearchResults: Decodable { let results: [Place]? }

    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var reminders: [EKReminder] = []
    @Published private(set) var agendaStatus = "Connect Calendar to see today's events."
    @Published private(set) var reminderStatus = "Connect Reminders to work with your lists."
    @Published private(set) var forecast: Forecast?
    @Published private(set) var places: [Place] = []
    @Published private(set) var selectedPlace: Place?
    @Published private(set) var weatherUpdated: Date?
    var placeName: String { selectedPlace?.label ?? "" }
    @Published private(set) var weatherStatus = "Search for a city to load a forecast."
    @Published private(set) var weatherBusy = false
    @Published private(set) var timerEnd: Date? = nil
    private(set) var timerDuration: TimeInterval = 0
    private var lastRainOnset: Date?
    var onRain: ((Date) -> Void)?
    private let store = EKEventStore()
    private var weatherTask: URLSessionDataTask?
    private var weatherRequestID = UUID()
    private var observer: NSObjectProtocol?
    private var dayObserver: NSObjectProtocol?
    private var finishTimer: DispatchWorkItem?
    var onTimerDone: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.weatherKey),
           let saved = try? JSONDecoder().decode(SavedWeather.self, from: data) {
            selectedPlace = saved.place
            forecast = saved.forecast
            weatherUpdated = saved.updated
            weatherStatus = ""
        }
        dayObserver = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) {
            [weak self] _ in self?.refreshCalendar()
        }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) {
            [weak self] _ in self?.refreshAgenda()
        }
        refreshAgenda()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
        weatherTask?.cancel()
    }

    func connectCalendar() {
        store.requestFullAccessToEvents { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.agendaStatus = error?.localizedDescription ?? (granted ? "" : "Allow Calendar access in System Settings.")
                if granted { self?.refreshAgenda() }
            }
        }
    }

    func connectReminders() {
        store.requestFullAccessToReminders { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.reminderStatus = error?.localizedDescription ?? (granted ? "" : "Allow Reminders access in System Settings.")
                if granted { self?.refreshAgenda() }
            }
        }
    }

    func refreshCalendar() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            events = []
            agendaStatus = "Connect Calendar to see today's events."
            return
        }
        let start = Calendar.current.startOfDay(for: .now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        agendaStatus = events.isEmpty ? "No events today." : ""
    }

    private func refreshAgenda() {
        refreshCalendar()
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
            store.fetchReminders(matching: store.predicateForIncompleteReminders(
                withDueDateStarting: nil, ending: nil, calendars: nil)) { [weak self] results in
                DispatchQueue.main.async {
                    self?.reminders = Array((results ?? []).prefix(30))
                    self?.reminderStatus = results?.isEmpty != false ? "No open reminders." : ""
                }
            }
        }
    }

    func complete(_ reminder: EKReminder) {
        reminder.isCompleted = true
        do { try store.save(reminder, commit: true); refreshAgenda() }
        catch { reminder.isCompleted = false; reminderStatus = error.localizedDescription }
    }

    func addReminder(_ title: String) -> Bool {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess,
              let calendar = store.defaultCalendarForNewReminders() else {
            reminderStatus = "Connect Reminders and choose a default list in Reminders."
            return false
        }
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        let reminder = EKReminder(eventStore: store)
        reminder.title = value
        reminder.calendar = calendar
        do {
            try store.save(reminder, commit: true)
            refreshAgenda()
            return true
        } catch {
            reminderStatus = error.localizedDescription
            return false
        }
    }

    func searchWeather(_ text: String) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else { weatherStatus = "Enter at least two letters."; return }
        places = []
        load("geocoding-api.open-meteo.com", "/v1/search", ["name": name, "count": "6", "language": "en"],
             as: SearchResults.self) { [weak self] result in
            self?.places = result.results ?? []
            self?.weatherStatus = result.results?.isEmpty == false ? "Choose a location." : "No matching cities."
        }
    }

    func refreshWeatherIfStale() {
        let now = Date.now
        guard let selectedPlace, !weatherBusy, places.isEmpty,
              now.timeIntervalSince(weatherUpdated ?? .distantPast) > 1800,
              now.timeIntervalSince(lastForecastAttempt) > 300 else { return }
        loadWeather(selectedPlace)
    }

    private func persistWeather() {
        guard let selectedPlace else { return }
        let saved = SavedWeather(place: selectedPlace, forecast: forecast, updated: weatherUpdated)
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.weatherKey) }
    }

    func clearWeather() {
        weatherTask?.cancel()
        weatherRequestID = UUID()
        weatherBusy = false
        forecast = nil
        selectedPlace = nil
        places = []
        weatherUpdated = nil
        lastRainOnset = nil
        weatherStatus = "Search for a city to load a forecast."
        defaults.removeObject(forKey: Self.weatherKey)
    }

    func loadWeather(_ place: Place) {
        places = []
        if selectedPlace?.id != place.id {
            forecast = nil
            weatherUpdated = nil
            lastRainOnset = nil
        }
        selectedPlace = place
        lastForecastAttempt = .now
        persistWeather()
        load("api.open-meteo.com", "/v1/forecast", [
            "latitude": String(place.latitude), "longitude": String(place.longitude),
            "current": "temperature_2m,weather_code", "timezone": "auto",
            "hourly": "precipitation_probability,weather_code",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min", "forecast_days": "4"
        ], as: Forecast.self) { [weak self] result in
            guard let self else { return }
            forecast = result
            weatherUpdated = .now
            weatherStatus = ""
            persistWeather()
            if let onset = result.rainOnset(after: .now), onset != lastRainOnset {
                lastRainOnset = onset
                onRain?(onset)
            }
        }
    }

    private func load<T: Decodable>(_ host: String, _ path: String, _ query: [String: String],
                                    as _: T.Type, accept: @escaping (T) -> Void) {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { return }
        weatherBusy = true
        weatherStatus = ""
        weatherTask?.cancel()
        let id = UUID()
        weatherRequestID = id
        weatherTask = URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 12)) { [weak self] data, response, _ in
            let result = data.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
            let status = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self, self.weatherRequestID == id else { return }
                self.weatherBusy = false
                if status == 200, let result { accept(result) }
                else { self.weatherStatus = "Weather is unavailable. Check your connection and try again." }
            }
        }
        weatherTask?.resume()
    }

    func weatherDescription(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1...3: return "Cloudy"
        case 45...48: return "Fog"
        case 51...67, 80...82: return "Rain"
        case 71...77, 85...86: return "Snow"
        case 95...99: return "Thunderstorms"
        default: return "Conditions unavailable"
        }
    }

    func startTimer(minutes: Int) {
        cancelTimer()
        guard (1...720).contains(minutes) else { return }
        let duration = TimeInterval(minutes * 60)
        timerDuration = duration
        timerEnd = Date.now.addingTimeInterval(duration)
        let work = DispatchWorkItem { [weak self] in
            self?.timerEnd = nil
            NSSound.beep()
            self?.onTimerDone?()
        }
        finishTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func cancelTimer() {
        finishTimer?.cancel()
        finishTimer = nil
        timerEnd = nil
        timerDuration = 0
    }
}
