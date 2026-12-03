import AppKit
import SwiftUI

/// The safe areas on either side describe the physical camera housing in screen coordinates.
struct NotchLayout: Equatable {
    var centerX: CGFloat = 0
    var top: CGFloat = 0
    var cameraWidth: CGFloat = 150
    var stripHeight: CGFloat = 32
    var panelWidth: CGFloat = 600
    var bodyHeight: CGFloat = 350
    var floating = false
    var bounds: CGRect?

    init() {}
    init(screen: CGRect, inset: CGFloat, left: CGRect?, right: CGRect?) {
        self.top = screen.maxY
        self.centerX = screen.midX
        if inset > 0, let left, let right, right.minX > left.maxX {
            self.cameraWidth = right.minX - left.maxX
            self.centerX = (right.minX + left.maxX) / 2
            self.stripHeight = max(28, inset + 2)
        } else {
            self.cameraWidth = 60
            self.stripHeight = 26
        }
        self.panelWidth = min(600, screen.width)
        self.bodyHeight = min(350, max(110, screen.height - stripHeight - 24))
    }

    mutating func configureIsland(in screen:CGRect,at position:[Double]?) {
        floating=true;bounds=screen;cameraWidth=0;stripHeight=28
        let p=position.flatMap{$0.count == 2 && $0.allSatisfy(\.isFinite) ? $0 : nil} ?? [0.5,0.055]
        centerX=screen.minX+screen.width*min(1,max(0,p[0]))
        top=screen.maxY-screen.height*min(1,max(0,p[1]))
    }
    var compactWidth: CGFloat { min(panelWidth, floating ? 112 : cameraWidth + 256) }
    func frame(expanded: Bool) -> CGRect {
        let width = expanded ? panelWidth : compactWidth
        let height = stripHeight + (expanded ? bodyHeight : 0)
        var origin = CGPoint(x:(centerX-width/2).rounded(),y:top-height)
        if floating,let bounds {
            origin.x=min(bounds.maxX-width-4,max(bounds.minX+4,origin.x))
            origin.y=min(bounds.maxY-height-3,max(bounds.minY+4,origin.y))
        }
        return CGRect(origin:origin,size:CGSize(width:width,height:height))
    }
}

/// The two top curves turn outward where the black housing meets the display edge.
struct NotchShape: Shape {
    var bottomRadius: CGFloat = 15
    var floating = false
    func path(in rect: CGRect) -> Path {
        if floating {return Path(roundedRect:rect,cornerRadius:min(bottomRadius,rect.height/2))}
        let lip: CGFloat = 12
        let r = min(bottomRadius, rect.height / 2)
        let w = rect.width
        let h = rect.height
        return Path { p in
            p.move(to: .zero)
            p.addQuadCurve(to: CGPoint(x: lip, y: lip), control: CGPoint(x: lip, y: 0))
            p.addLine(to: CGPoint(x: lip, y: h - r))
            p.addQuadCurve(to: CGPoint(x: lip + r, y: h), control: CGPoint(x: lip, y: h))
            p.addLine(to: CGPoint(x: w - lip - r, y: h))
            p.addQuadCurve(to: CGPoint(x: w - lip, y: h - r), control: CGPoint(x: w - lip, y: h))
            p.addLine(to: CGPoint(x: w - lip, y: lip))
            p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - lip, y: 0))
            p.closeSubpath()
        }
    }
}

struct NotchStrip: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var desk: Desk
    @ObservedObject var dictation: Dictation
    @ObservedObject var agents: Agents
    @ObservedObject var media: Media
    @ObservedObject var today: Today
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var studio = Studio.shared
    var dropping = false

    private var glyph: String {
        if dropping { return "tray.and.arrow.down.fill" }
        if dictation.recording { return "mic.fill" }
        if !studio.options.meeting, !agents.pending.isEmpty { return "terminal.fill" }
        if !studio.options.meeting, let signal = desk.signal { return signal.icon }
        if app.expanded { return app.page.icon }
        if media.playing { return "music.note" }
        return today.timerEnd == nil ? "square.stack.3d.up.fill" : "timer"
    }

    private var color: Color {
        if dropping { return .green }
        if dictation.recording { return .red }
        if !agents.pending.isEmpty { return .orange }
        return theme.accent
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                if !dropping && !dictation.recording && (!app.notch.floating || studio.options.floatingFace) &&
                    (app.page == .chat || !app.expanded && (desk.signal == nil || studio.options.meeting)) {
                    AgentAvatar(face: studio.options.face, waiting: !studio.options.meeting && !agents.pending.isEmpty, active: !studio.options.meeting && !agents.recent.isEmpty)
                        .frame(width: 25, height: 24)
                } else {
                    Image(systemName: glyph)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 21, height: 21)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                }
                if app.expanded {
                    Text(app.page.rawValue).font(.system(size: 12, weight: .semibold))
                } else if dropping {
                    Text("Drop files").font(.caption2.weight(.semibold))
                } else if !studio.options.meeting && !agents.pending.isEmpty {
                    Text("\(agents.pending.count)").font(.caption.bold())
                }
            }
            .frame(maxWidth: .infinity, alignment: app.expanded ? .leading : .center)
            Color.clear.frame(width: app.notch.cameraWidth).accessibilityHidden(true)
            HStack(spacing: 8) {
                if !studio.options.meeting, !(app.notch.floating && !app.expanded), let signal = desk.signal {
                    Text(signal.title).lineLimit(1).font(.caption2)
                } else if media.playing && studio.options.musicWave && !studio.options.meeting {
                    MeterBars(media: media).frame(width: app.notch.floating && !app.expanded ? 28 : 44, height: 15)
                } else if dictation.recording {
                    Image(systemName: "waveform")
                        .foregroundStyle(color)
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
                } else if let end = today.timerEnd {
                    Text(timerInterval: min(Date.now, end)...end, countsDown: true)
                        .font(.caption.monospacedDigit()).fixedSize()
                } else if app.expanded, let battery = desk.battery {
                    Label("\(battery)%", systemImage: desk.charging ? "bolt.fill" : "battery.75percent")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                } else {
                    TimelineView(.everyMinute) { tick in
                        Text(tick.date, format: .dateTime.hour().minute())
                            .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(color)
                    }
                }
                if app.expanded {
                    Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, app.expanded ? 0 : app.notch.floating ? 2 : 7)
            .frame(height: app.expanded ? nil : 19)
            .background(app.expanded ? .clear : color.opacity(0.15), in: Capsule())
            .frame(maxWidth: .infinity, alignment: app.expanded ? .trailing : .center)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, app.expanded ? 30 : app.notch.floating ? 7 : 16)
        .frame(height: app.notch.stripHeight)
        .overlay { lights.allowsHitTesting(false).accessibilityHidden(true) }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var lights: some View {
        if dictation.recording && studio.options.microphoneGlow {
            HaloArt(style: studio.options.signature, color: .purple, thickness: studio.options.thickness * (0.7 + dictation.level * 1.5),
                    reach: studio.options.arm.fraction, velvet: studio.options.velvet, phase: reduceMotion ? 0 : dictation.level, island: app.notch.floating)
        } else if !studio.options.meeting, let end = today.timerEnd, today.timerDuration > 0 && studio.options.timerGauge {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let left = max(0, min(1, end.timeIntervalSince(tick.date) / today.timerDuration))
                RoundedRectangle(cornerRadius: 12).trim(from: 0, to: left)
                    .stroke(.orange.opacity(0.85), lineWidth: 1.7).padding(.horizontal, app.notch.floating ? 2 : 15).padding(.vertical, 2)
            }
        } else if media.playing && !studio.options.meeting {
            if studio.options.musicWave {
                TimelineView(.animation(minimumInterval: 1 / 16, paused: reduceMotion)) { tick in
                    let phase = reduceMotion ? 0 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2
                    let line = HaloArt(style: studio.options.signature, color: theme.accent, thickness: studio.options.thickness,
                                       reach: studio.options.arm.fraction, velvet: studio.options.velvet, phase: phase, island: app.notch.floating)
                    line.opacity(0.55 + 0.2 * sin(phase * 2 * .pi))
                }
            }
            if studio.options.progressOutline && media.duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    let progress = min(1, max(0, media.playbackPosition(at: tick.date) / media.duration))
                    RoundedRectangle(cornerRadius: 12).trim(from: 0, to: progress)
                        .stroke(theme.accent, lineWidth: 1.8).padding(.horizontal, app.notch.floating ? 2 : 15).padding(.vertical, 1)
                }
            }
        }
    }
}
