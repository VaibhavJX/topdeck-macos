import EventKit
import SwiftUI

struct HomePage: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var media: Media
    @ObservedObject var today: Today
    @ObservedObject var agents: Agents
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @AppStorage("focusDurationMinutes") private var minutes = 25

    @ObservedObject var studio: Studio
    @State private var selected = WidgetSlot.music
    @State private var browseScenes = true

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if app.editingHome {
                HStack {
                    Text("Edit Home").font(.headline)
                    Spacer()
                    Picker("Editor",selection:$browseScenes) {
                        Text("Scenes").tag(true); Text("Customize").tag(false)
                    }.pickerStyle(.segmented).frame(width:166).labelsHidden()
                    Button("Done"){app.editingHome=false}
                }
            }
            let count = app.notch.panelWidth >= 650 ? 4 : 2
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:count),spacing:8) {
                ForEach(WidgetSlot.allCases){slot in
                    ZStack {
                        widget(slot)
                            .allowsHitTesting(!app.editingHome)
                        if app.editingHome {
                            Button {selected=slot;browseScenes=false} label: {
                                RoundedRectangle(cornerRadius:15)
                                    .strokeBorder(selected==slot ? .white : Color.white.opacity(0.12),lineWidth:selected==slot ? 2 : 1)
                                    .background(Color.black.opacity(selected==slot ? 0.04 : 0.30),in:RoundedRectangle(cornerRadius:15))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel("Customize " + slot.rawValue)
                        }
                    }
                }
            }
            if app.editingHome {
                HomeEditor(studio:studio,slot:selected,scenes:browseScenes)
            }
        }.onAppear {today.refreshWeatherIfStale()}
    }

    @ViewBuilder private func widget(_ slot:WidgetSlot)->some View {
        let style=studio.options.home[slot]
        switch slot {
        case .music:
            Group {
                if style == "Player" {playback} else {MusicWidget(app:app,media:media,style:style)}
            }.overlay {if studio.options.progressOutline && media.duration>0 {
                TimelineView(.periodic(from:.now,by:1)){tick in
                    RoundedRectangle(cornerRadius:15).trim(from:0,to:CGFloat(media.playbackPosition(at:tick.date)/media.duration))
                        .stroke(theme.accent.opacity(0.8),lineWidth:1.4)
                }.allowsHitTesting(false)
            }}
        case .center:
            if style == "Lumi" || style == "Agent activity" {
                Button {app.page = .chat} label:{
                    HStack {
                        VStack(alignment:.leading,spacing:7) {
                            Text("Today").font(.caption).foregroundStyle(.secondary)
                            Text(agents.pending.isEmpty ? (agents.recent.first.map(agents.eventLabel) ?? "Nothing running") : "Review request")
                                .font(.callout.weight(.semibold)).lineLimit(3)
                        }
                        Spacer()
                        AgentAvatar(face:studio.options.face,waiting:!agents.pending.isEmpty,active:!agents.recent.isEmpty).frame(width:50,height:50)
                    }.tileContent()
                }.buttonStyle(.plain).deckCardSurface(cornerRadius:15)
            } else if style == "Clock" {
                Button {app.page = .focus} label:{ClockFace(analog:false).tileContent()}.buttonStyle(.plain).deckCardSurface(cornerRadius:15)
            } else if style == "Tasks" {
                TaskWidget(desk:app.desk){app.page = .focus}
            } else if style == "Today", let event = agents.pending.first ?? agents.recent.first,
                      event.isApproval || agents.enabled && Date.now.timeIntervalSince(event.created)<300 {
                agentTile(event,needsReply:event.isApproval)
            } else {focus}
        case .weather:
            if style == "Now" {weather} else {WeatherWidget(today:today,style:style){app.page = .weather}}
        case .calendar:
            if ["Blue halo","Analog","Ring"].contains(style) {
                Button {app.page = .calendar} label:{ClockFace(analog:true,ring:style=="Ring",blue:style=="Blue halo")
                    .frame(maxWidth:.infinity).frame(height:110).contentShape(Rectangle())}.buttonStyle(.plain).deckCardSurface(cornerRadius:15).accessibilityLabel("Clock · Open calendar")
            } else if style == "Date" {
                Button {app.page = .calendar} label:{
                    VStack(alignment:.leading){Text(Date.now,format:.dateTime.weekday(.wide)).font(.caption); Spacer();Text(Date.now,format:.dateTime.day()).font(.system(size:47,weight:.light,design:.rounded));Text(Date.now,format:.dateTime.month(.wide)).font(.caption)}
                        .tileContent()
                }.buttonStyle(.plain).deckCardSurface(cornerRadius:15)
            } else {calendar}
        }
    }
    private var playback: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { app.page = .media } label: {
                HStack(spacing: 8) {
                    MediaArtwork(media: media).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(media.track.isEmpty ? "Now playing" : media.track)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(2)
                        Text(media.track.isEmpty ? "No playback" : (media.artist.isEmpty ? media.player.rawValue : media.artist))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Open media controls")
            Spacer(minLength: 0)
            if media.duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    ProgressView(value: media.playbackPosition(at: time.date), total: media.duration)
                        .progressViewStyle(.linear).tint(.white.opacity(0.85))
                }
            }
            if media.track.isEmpty {
                Button { app.page = .media } label: {
                    HStack { Text("Choose a player"); Spacer(); Image(systemName: "arrow.up.right") }
                        .font(.caption.weight(.semibold)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {
                MediaTransport(media: media, compact: true)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 110)
        .background {
            LinearGradient(colors: [theme.accent.opacity(0.21), .clear],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
                .clipShape(RoundedRectangle(cornerRadius: 15))
        }
        .deckCardSurface(cornerRadius: 15)
    }

    private var focus: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button { app.page = .focus } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Focus", systemImage: "timer").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Group {
                        if let end = today.timerEnd { Text(timerInterval: min(Date.now, end)...end, countsDown: true) }
                        else { Text("\(minutes):00") }
                    }
                    .font(.system(size: 29, weight: .light, design: .rounded)).monospacedDigit().lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open focus timer")
            Spacer(minLength: 0)
            Button {
                if today.timerEnd == nil { today.startTimer(minutes: minutes) } else { today.cancelTimer() }
            } label: {
                Label(today.timerEnd == nil ? "Start timer" : "Cancel timer",
                      systemImage: today.timerEnd == nil ? "play.fill" : "stop.fill")
                    .font(.caption.weight(.medium)).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 110)
        .deckCardSurface(cornerRadius: 15)
    }

    private func agentTile(_ event: AgentEvent, needsReply: Bool) -> some View {
        Button { app.page = .agents } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label("Agents", systemImage: "terminal").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(event.provider).font(.system(size: 21, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Text(needsReply ? "Review request" : agents.eventLabel(event)).font(.caption.weight(.medium))
                    .lineLimit(2).foregroundStyle(needsReply ? .orange : theme.accent)
            }.tileContent()
        }.buttonStyle(.plain).deckCardSurface(cornerRadius: 15).help("Open agent activity")
    }

    private var weather: some View {
        Button { app.page = .weather } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(today.selectedPlace?.name ?? "Weather").lineLimit(1)
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Image(systemName: Today.symbol(forWeatherCode: today.forecast?.current.weather_code))
                        .symbolRenderingMode(.multicolor).font(.system(size: 20))
                }
                if let current = today.forecast?.current {
                    Text("\(Int(current.temperature_2m.rounded()))°")
                        .font(.system(size: 31, weight: .light, design: .rounded))
                    Spacer(minLength: 0)
                    Text(today.weatherDescription(current.weather_code)).font(.caption).foregroundStyle(.secondary)
                } else {
                    Spacer(minLength: 0)
                    Text(today.selectedPlace == nil ? "Choose a city" : "View forecast")
                        .font(.callout.weight(.medium)).lineLimit(2)
                }
            }.tileContent()
        }.buttonStyle(.plain).deckCardSurface(cornerRadius: 15).help("Open weather")
    }

    private var calendar: some View {
        TimelineView(.everyMinute) { tick in
            let date = tick.date
            let event = today.events.first { !$0.isAllDay && $0.endDate > date }
                ?? today.events.first { $0.isAllDay && $0.endDate > date }
            Button { app.page = .calendar } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(event == nil ? date.formatted(.dateTime.weekday(.wide)) : "Up next")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
                            .frame(width: 18, height: 18)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    Group {
                        if let event {
                            Text(event.isAllDay ? "All day" : event.startDate.formatted(date: .omitted, time: .shortened))
                        } else {
                            Text(date, format: .dateTime.month(.abbreviated).day())
                        }
                    }
                    .font(.system(size: 25, weight: .light, design: .rounded)).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Text(event?.title ?? (EKEventStore.authorizationStatus(for: .event) == .fullAccess ? "No more events" : "Connect calendar"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }.tileContent()
            }.buttonStyle(.plain).deckCardSurface(cornerRadius: 15).help("Open calendar")
        }
    }
}

extension View {
    func tileContent() -> some View {
        padding(11).frame(maxWidth: .infinity, alignment: .leading).frame(height: 110).contentShape(Rectangle())
    }
}

struct MediaArtwork: View {
    @ObservedObject var media: Media
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight

    var body: some View {
        Group {
            if let url = media.artworkURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { record }
                }
            } else { record }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
    }

    private var record: some View {
        ZStack {
            LinearGradient(colors: [theme.accent.opacity(0.65), theme.accent.opacity(0.17)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                Circle().fill(AngularGradient(colors: [.black, Color(white: 0.24), .black, Color(white: 0.17), .black], center: .center))
                ForEach([0.87, 0.75, 0.63], id: \.self) { size in
                    Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.5).scaleEffect(size)
                }
                Circle().fill(theme.accent).scaleEffect(0.36)
                Circle().fill(.black).scaleEffect(0.08)
            }.padding(3)
        }
    }
}
