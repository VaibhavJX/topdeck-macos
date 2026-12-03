import AppKit
import EventKit
import SwiftUI

struct CalendarPage: View {
    @ObservedObject var today: Today
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "calendar").foregroundStyle(theme.accent)
                Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
                    Text("\(today.events.count) \(today.events.count == 1 ? "event" : "events")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
                if today.events.isEmpty {
                    Label("Your calendar is clear today.", systemImage: "calendar.badge.checkmark")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16).deckCardSurface()
                } else {
                    ForEach(today.events, id: \.self) { event in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(event.isAllDay ? "All day" : event.startDate.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                if !event.isAllDay {
                                    Text(event.endDate, style: .time)
                                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }.frame(minWidth: 53, alignment: .leading)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(event.calendar.cgColor.map { Color(cgColor: $0) } ?? theme.accent)
                                .frame(width: 3, height: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(event.title ?? "Untitled event")
                                    .font(.callout.weight(.semibold)).lineLimit(2)
                                Text(event.calendar.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 3)
                            if let link = Self.meetingLink(in: event) {
                                Link(destination: link) { Label("Join", systemImage: "video") }
                                    .help(link.host ?? "Open meeting")
                                    .accessibilityLabel("Join \(event.title ?? "meeting")")
                            }
                        }
                        .padding(11).deckCardSurface()
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Calendar access").font(.headline)
                    Text(today.agendaStatus).font(.callout).foregroundStyle(.secondary)
                    if EKEventStore.authorizationStatus(for: .event) == .denied ||
                        EKEventStore.authorizationStatus(for: .event) == .restricted {
                        Link("Calendar privacy settings",
                             destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    } else {
                        Button("Connect Calendar") { today.connectCalendar() }.buttonStyle(.borderedProminent)
                    }
                }
                .padding(13).frame(maxWidth: .infinity, alignment: .leading).deckCardSurface()
            }
        }
        .onAppear { today.refreshCalendar() }
    }

    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let meetingDomains = ["meet.google.com", "zoom.us", "zoom.com", "webex.com",
                                         "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft",
                                         "meet.jit.si", "whereby.com", "chime.aws", "facetime.apple.com"]

    private static func meetingLink(in event: EKEvent) -> URL? {
        let details = [event.location, event.notes].compactMap { $0 }.joined(separator: "\n")
        let detected = linkDetector?.matches(in: details, range: NSRange(details.startIndex..., in: details))
            .compactMap(\.url) ?? []
        return ([event.url].compactMap { $0 } + detected).first { url in
            guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
            return meetingDomains.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }
}

extension Today {
    static func symbol(forWeatherCode code: Int?) -> String {
        guard let code else { return "cloud.sun.fill" }
        switch code {
        case 0: return "sun.max.fill"
        case 1...3: return "cloud.sun.fill"
        case 45...48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85...86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

struct WeatherPage: View {
    @ObservedObject var today: Today
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @State private var query = ""
    @State private var choosingCity = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let place = today.selectedPlace {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).font(.system(size: 18, weight: .semibold))
                        Text([place.admin1, place.country].compactMap { $0 }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { today.loadWeather(place) } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Refresh forecast").help("Refresh forecast").disabled(today.weatherBusy)
                    Menu {
                        Button("Change city…") { choosingCity = true }
                        Button("Remove saved city") { today.clearWeather(); query = ""; choosingCity = false }
                    } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("City options")
                }
            }

            if today.selectedPlace == nil || choosingCity {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Find a city", text: $query).textFieldStyle(.plain)
                            .onSubmit { if canSearch { today.searchWeather(query) } }
                        Button("Search") { today.searchWeather(query) }.disabled(!canSearch)
                    }
                    if !today.places.isEmpty {
                        ForEach(today.places) { place in
                            Button {
                                today.loadWeather(place)
                                choosingCity = false
                                query = ""
                            } label: {
                                HStack {
                                    Text(place.label).lineLimit(2)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption2)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .padding(12).deckCardSurface()
            }

            if today.weatherBusy {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Loading…").font(.caption) }
            } else if !today.weatherStatus.isEmpty,
                      today.weatherStatus != "Search for a city to load a forecast.",
                      today.weatherStatus != "Choose a location." {
                Text(today.weatherStatus).font(.callout).foregroundStyle(.secondary)
            }

            if let forecast = today.forecast {
                HStack(spacing: 14) {
                    Image(systemName: Today.symbol(forWeatherCode: forecast.current.weather_code))
                        .symbolRenderingMode(.multicolor).font(.system(size: 34))
                    Text("\(Int(forecast.current.temperature_2m.rounded()))°")
                        .font(.system(size: 42, weight: .medium, design: .rounded)).monospacedDigit()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(today.weatherDescription(forecast.current.weather_code)).font(.callout.weight(.semibold))
                        if let updated = today.weatherUpdated {
                            Text("Updated \(updated.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text("°C").font(.caption).foregroundStyle(theme.accent)
                }
                .padding(12).deckCardSurface(cornerRadius: 12)
                dailyForecast(forecast.daily)
            }
            Link("Weather data by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                .font(.caption2).foregroundStyle(.secondary)
        }
        .onAppear { today.refreshWeatherIfStale() }
    }

    private var canSearch: Bool { !today.weatherBusy && query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 }

    private func dailyForecast(_ daily: Today.Forecast.Daily) -> some View {
        let count = [daily.time.count, daily.weather_code.count, daily.temperature_2m_min.count, daily.temperature_2m_max.count].min() ?? 0
        return HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                VStack(spacing: 6) {
                    Text(Self.weekday(daily.time[index])).font(.caption.weight(.semibold))
                    Image(systemName: Today.symbol(forWeatherCode: daily.weather_code[index]))
                        .symbolRenderingMode(.multicolor).font(.system(size: 18))
                    HStack(spacing: 4) {
                        Text("\(Int(daily.temperature_2m_max[index].rounded()))°").fontWeight(.semibold)
                        Text("\(Int(daily.temperature_2m_min[index].rounded()))°").foregroundStyle(.secondary)
                    }.font(.caption)
                }.padding(.vertical, 9).frame(maxWidth: .infinity).deckCardSurface()
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private static func weekday(_ isoDate: String) -> String {
        let components = isoDate.split(separator: "-").compactMap { Int($0) }
        guard components.count == 3, let date = Calendar.current.date(from: DateComponents(
            year: components[0], month: components[1], day: components[2], hour: 12)) else { return isoDate }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
}

struct FocusPage: View {
    @ObservedObject var today: Today
    @ObservedObject var desk: Desk
    @State private var taskText = ""
    @AppStorage("focusDurationMinutes") private var minutes = 25
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "timer").foregroundStyle(theme.accent).font(.title2)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Focus timer").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Group {
                        if let end = today.timerEnd {
                            Text(timerInterval: min(Date.now, end)...end, countsDown: true)
                        } else {
                            Text("\(minutes):00")
                        }
                    }
                    .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                }
                Spacer()
                if today.timerEnd != nil {
                    Button("Cancel timer") { today.cancelTimer() }
                } else {
                    Picker("Duration", selection: $minutes) {
                        ForEach([5, 10, 15, 25, 45, 60], id: \.self) { length in Text("\(length) min").tag(length) }
                    }.labelsHidden().fixedSize()
                    Button("Start") { today.startTimer(minutes: minutes) }
                        .buttonStyle(.borderedProminent).accessibilityLabel("Start focus timer")
                }
            }
            .padding(13).deckCardSurface(cornerRadius: 12)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tasks").font(.headline)
                    Spacer()
                    if !desk.tasks.isEmpty {
                        Text("\(desk.tasks.filter(\.done).count) of \(desk.tasks.count) complete")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    TextField("Add a task", text: $taskText).onSubmit(addTask)
                    Button("Add", action: addTask).disabled(taskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(desk.tasks) { item in
                    HStack(spacing: 8) {
                        Button { desk.toggleTask(item) } label: {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.done ? theme.accent : .secondary)
                        }.buttonStyle(.plain).accessibilityLabel(item.done ? "Mark incomplete" : "Complete task")
                        Text(item.title).font(.callout).strikethrough(item.done)
                            .foregroundStyle(item.done ? .secondary : .primary)
                        Spacer()
                        Button { desk.removeTask(item) } label: { Image(systemName: "xmark").font(.caption) }
                            .buttonStyle(.borderless).help("Delete task").accessibilityLabel("Delete task")
                    }
                }
            }
            .padding(13).deckCardSurface(cornerRadius: 12)
        }
    }

    private func addTask() {
        guard !taskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        desk.addTask(taskText)
        taskText = ""
    }
}
