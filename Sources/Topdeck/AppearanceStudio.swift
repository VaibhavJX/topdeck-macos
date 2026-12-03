import SwiftUI

struct AppearanceStudio: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var studio: Studio
    @ObservedObject private var spectrum = SystemSpectrum.shared
    @State private var section = "Cards"
    @State private var confirmReset = false
    @State private var showEntrance = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Appearance category", selection: $section) {
                ForEach(["Cards", "Agents", "Light", "Effects"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            switch section {
            case "Agents": faces
            case "Light": light
            case "Effects": effects
            default: cards
            }
            Button("Reset appearance…") { confirmReset = true }
                .confirmationDialog("Reset your Home, island and appearance settings?", isPresented: $confirmReset) {
                    Button("Reset appearance", role: .destructive) {
                        studio.resetAppearance()
                        UserDefaults.standard.removeObject(forKey: DeckTheme.storageKey)
                        UserDefaults.standard.removeObject(forKey: DeckCardFinish.storageKey)
                    }
                    Button("Cancel", role: .cancel) {}
                }
        }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 14) {
            PrefBox("Placement") {
                tiles(Placement.allCases, selection: $studio.options.placement, columns: 3) { option in
                    ZStack(alignment: .top) {
                        SceneSurface(style: .cobalt)
                        if option == .island {
                            Capsule().fill(.black).frame(width: 51, height: 13).padding(.top, 8)
                        } else {
                            NotchShape(bottomRadius: 7).fill(.black).frame(width: 80, height: 15)
                            if option == .auto {
                                Capsule().fill(.black).frame(width: 32, height: 9).offset(x: 27, y: 24)
                            }
                        }
                    }
                }
                Text("Automatic uses the physical notch when available and a floating island on other displays.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Use Lumi in the floating island", isOn: $studio.options.floatingFace)
                if studio.options.placement != .notch {
                    HStack {
                        Button("Move the island…") { app.beginPositioning() }
                        Button("Reset position") { studio.options.islandPositions = [:] }
                            .disabled(studio.options.islandPositions.isEmpty)
                    }
                }
            }
            PrefBox("Card appearance") {
                tiles(CardLook.allCases, selection: $studio.options.look, columns: 4) { look in
                    ZStack {
                        SceneSurface(style: .cobalt)
                        RoundedRectangle(cornerRadius: look == .dashboard ? 2 : 8)
                            .fill(look == .physical ? Color(white: 0.2) : .white.opacity(look == .liquid ? 0.25 : 0.12))
                            .overlay { RoundedRectangle(cornerRadius: look == .dashboard ? 2 : 8).strokeBorder(.white.opacity(look == .liquid ? 0.8 : 0.3)) }
                            .frame(width: 52, height: 28)
                        Image(systemName: look == .dashboard ? "chart.bar.fill" : "waveform").foregroundStyle(.white)
                    }
                }
                Picker("Home backdrop", selection: Binding(get: { studio.options.home.backdrop }, set: { value in studio.customize { $0.backdrop = value } })) {
                    ForEach(Backdrop.allCases) { Text($0.rawValue).tag($0) }
                }
                Button("Edit Home") { app.preferencesWindow?.orderOut(nil); app.beginHomeEditor() }
            }
            PrefBox("Card details") { AppearanceSettings() }
        }
    }

    private var faces: some View {
        PrefBox("Agent faces") {
            Text("Choose the companion shown in the notch, Home, and Chat.").font(.callout).foregroundStyle(.secondary)
            tiles(AgentFace.allCases, selection: $studio.options.face, columns: 4) { face in
                ZStack {
                    Color(white: 0.075)
                    AgentAvatar(face: face, active: true).padding(5)
                }
            }
        }
    }

    private var light: some View {
        VStack(alignment: .leading, spacing: 14) {
            PrefBox("Light signature") {
                tiles(HaloStyle.allCases, selection: $studio.options.signature, columns: 4, preview: previewLight) { style in
                    ZStack {
                        Color(white: 0.045)
                        HaloArt(style: style, color: .cyan, thickness: studio.options.thickness,
                                reach: studio.options.arm.fraction, velvet: studio.options.velvet, phase: 0.5).padding(5)
                    }
                }
                Picker("Bright backgrounds", selection: $studio.options.velvet) { Text("Neon").tag(false); Text("Velvet").tag(true) }
                    .pickerStyle(.segmented)
                Toggle("Match halo to wallpaper", isOn: $studio.options.matchWallpaper)
                ChoicePicker("Halo arm width", selection: $studio.options.arm)
                HStack {
                    Slider(value: $studio.options.thickness, in: 0.4...2.5, step: 0.05, onEditingChanged: { if !$0 { previewLight() } }) { Text("Thickness") }
                    Text(studio.options.thickness, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 48)
                }
                Button("Preview halo", action: previewLight)
            }
            PrefBox("Screen-edge wave") {
                ChoicePicker("Frequency", selection: $studio.options.waves)
                Text("Regulated spaces out successive changes.").font(.caption).foregroundStyle(.secondary)
            }
            PrefBox("State animations") {
                tiles(StateMotion.allCases, selection: $studio.options.motion, columns: 4, preview: previewLight) { motion in
                    ZStack { Color(white: 0.055); WaveArt(motion: motion, color: .cyan, progress: 0.56) }
                }
                Button("Preview state animation", action: previewLight)
            }
            PrefBox("Entrance animation") {
                DisclosureGroup("Opening the notch", isExpanded: $showEntrance) {
                    Picker("Animation", selection: $studio.options.entrance) {
                        ForEach(["Expand", "Spring", "Fade", "Instant"], id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented)
                }
            }
        }
    }

    private var effects: some View {
        VStack(alignment: .leading, spacing: 14) {
            PrefBox("AirDrop preview") {
                Toggle("Show AirDrop arrivals", isOn: $studio.options.airDropPreview)
                tiles(DropMotion.allCases, selection: $studio.options.arrival, columns: 4, preview: previewDrop) { motion in
                    ZStack { Color(white: 0.06); ArrivalArt(motion: motion, progress: 0.42) }
                }
                Button("Preview AirDrop animation", action: previewDrop)
            }
            PrefBox("Music") {
                Toggle("Music wave", isOn: $studio.options.musicWave)
                Toggle("Progress outline", isOn: $studio.options.progressOutline)
                Toggle("Live audio spectrum", isOn: $studio.options.liveSpectrum)
                Text("The live spectrum measures system audio. macOS may ask for capture access. Audio samples are discarded.")
                    .font(.caption).foregroundStyle(.secondary)
                if studio.options.liveSpectrum {
                    Text(spectrum.status.isEmpty ? "Enable system audio access, then reconnect the meter." : spectrum.status).font(.caption)
                    if !spectrum.active { Button("Reconnect live spectrum") { spectrum.setEnabled(false); spectrum.setEnabled(true) } }
                }
            }
            PrefBox("Screenshots and files") {
                Toggle("Screenshot and received-file cards", isOn: $studio.options.screenshotCard)
                Toggle("Watch Downloads and the screenshot folder", isOn: $studio.options.externalPreviews)
                Toggle("Copy sweep", isOn: $studio.options.copySweep)
                Toggle("File intake glow", isOn: $studio.options.fileGlow)
            }
            PrefBox("Keyboard") {
                Toggle("Caps Lock and Shift lights", isOn: $studio.options.caseLights)
                Toggle("Keyboard shortcut feedback", isOn: Binding(get: { app.desk.shortcutFeedback }, set: { app.desk.shortcutFeedback = $0; app.refreshKeyMonitor() }))
            }
            PrefBox("Battery lights") {
                Toggle("Battery warnings", isOn: $studio.options.batteryLights)
                HStack {
                    Button("Preview low battery") { app.feedback(.battery(false), preview: true) }
                    Button("Preview critical battery") { app.feedback(.battery(true), preview: true) }
                }
            }
            PrefBox("Weather, focus and dictation") {
                Toggle("Incoming rain", isOn: $studio.options.rainAlert)
                Toggle("Timer light gauge", isOn: $studio.options.timerGauge)
                Toggle("Purple microphone light", isOn: $studio.options.microphoneGlow)
            }
        }
    }

    private func previewLight() { app.feedback(.agent(.start), preview: true) }
    private func previewDrop() { app.feedback(.delivery(nil), preview: true) }

    private func tiles<T: NamedChoice, Art: View>(_ items: [T], selection: Binding<T>, columns: Int,
                  preview: (() -> Void)? = nil, @ViewBuilder art: @escaping (T) -> Art) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(items) { item in
                let selected = item == selection.wrappedValue
                Button {
                    selection.wrappedValue = item
                    preview?()
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        art(item).frame(height: 43).clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(item.rawValue).font(.system(size: 10.5, weight: .medium)).lineLimit(2)
                    }
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.accentColor : .primary.opacity(0.10), lineWidth: selected ? 1.5 : 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(item.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
