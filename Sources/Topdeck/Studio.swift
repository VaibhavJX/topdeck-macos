import AppKit
import SwiftUI

protocol NamedChoice: RawRepresentable, CaseIterable, Identifiable, Codable, Hashable where RawValue == String {}
extension NamedChoice { var id: String { rawValue } }

enum Placement: String, NamedChoice { case notch = "Original Notch", island = "Dynamic Island", auto = "Automatic" }
enum CardLook: String, NamedChoice { case glass = "Glass", liquid = "Liquid Glass", physical = "Physical", dashboard = "Dashboard" }
enum AgentFace: String, NamedChoice { case glyphs = "Glyphs", firefly = "Lumi", pixel = "Lumi Pixel", creatures = "Creatures" }
enum HaloStyle: String, NamedChoice { case classic = "Classic halo", pixel = "Pixelated halo", volume = "Volumetric light", rays = "Wet rays", bio = "Bioluminescence", prism = "Crystal prism", nimbus = "Realistic nimbus" }
enum StateMotion: String, NamedChoice { case wave = "Light wave", portal = "Portal", comet = "Comet", aurora = "Aurora" }
enum DropMotion: String, NamedChoice { case wave = "Light wave", polaroid = "Polaroid", blind = "Fabric blind", bungee = "Bungee cord", trapdoor = "Trapdoor", bubble = "Soap bubble", saucer = "Lumi’s saucer" }
enum FeedbackRate: String, NamedChoice { case disabled = "Disabled", regulated = "Regulated", unrestricted = "Unrestricted" }
enum HaloWidth: String, NamedChoice { case narrow = "Narrow", medium = "Medium", wide = "Wide", extra = "Extra wide"
    var fraction: CGFloat { [0.26, 0.40, 0.62, 0.88][Self.allCases.firstIndex(of: self)!] }
}
enum KeySound: String, NamedChoice { case clicky = "Clicky", glacier = "Glacier", marine = "Marine", vintage = "Vintage", biscuit = "Biscotte", hazel = "Noisette", amethyst = "Améthyste", bamboo = "Bambou" }
enum Cue: String, NamedChoice { case start = "Run start", request = "Requests", answer = "Your answer", finish = "Completion" }
enum CueSound: String, NamedChoice { case classic = "Classic", tap = "Tap", game = "Mystery Game", space = "Spaceship Futuristic" }
enum WidgetSlot: String, NamedChoice {
    case music = "Music", center = "Centre", weather = "Weather", calendar = "Calendar"
    var variants: [String] {
        switch self {
        case .music: return ["Player", "Album", "Disc", "Wave", "Song", "Big", "Ring", "Cassette", "Time", "Ambient", "Remote", "Source", "Type", "Elastic · Time", "Elastic · Controls"]
        case .center: return ["Today", "Lumi", "Focus", "Tasks", "Agent activity", "Clock"]
        case .weather: return ["Now", "Sky", "Curve", "Forecast", "Temperature"]
        case .calendar: return ["Up next", "Date", "Ring", "Blue halo", "Analog", "Agenda"]
        }
    }
}
enum Backdrop: String, NamedChoice {
    case dynamic = "Dynamic", single = "One light", album = "Album art", daylight = "Time of day", graphite = "Graphite", mist = "Mist"
    case opal = "Opal", marble = "Marbled ink", sea = "Sea glass", cobalt = "Cobalt", sorbet = "Sorbet", cut = "Cut paper", sumi = "Sumi"
    case terrazzo = "Terrazzo", sunset = "Sunset", lagoon = "Lagoon", facets = "Facets", art = "Op art", sumiInk = "Sumi ink"
    case linen = "Linen", ember = "Embers", hologram = "Hologram", forest = "Forest", wood = "Walnut", mineral = "Mineral"
    case bronze = "Bronze", sun = "Sunroom", verdigris = "Verdigris", porcelain = "Porcelain", textile = "Textile", terracotta = "Terracotta", electric = "Electric"
    var colors: [Color] {
        let rgb: [Int]
        switch self {
        case .dynamic, .album: rgb = [0x12151f,0x685664,0x172330]
        case .single: rgb = [0x080612,0x736b90,0xcbbfb3]
        case .daylight: rgb = Calendar.current.component(.hour, from: .now) < 18 ? [0x204458,0xf0c589,0x6c8291] : [0x090e24,0x514567,0x4d5575]
        case .graphite: rgb = [0x101416,0x4e5755,0x202727]
        case .mist, .porcelain: rgb = [0x60686f,0xc9d7d8,0x888998]
        case .opal, .hologram: rgb = [0x313a4f,0xd8b7d1,0x9ac7d0]
        case .terrazzo: rgb = [0x505267,0xc3a89a,0x748985]
        case .sunset: rgb = [0x573259,0xff9a75,0xefc28c]
        case .lagoon: rgb = [0x123944,0x327778,0x59b4ad]
        case .facets: rgb = [0x313659,0x846ea9,0x61a4b2]
        case .art: rgb = [0x11121c,0xa4a0b8,0x363846]
        case .marble, .mineral: rgb = [0x202c38,0xa79a80,0x40546c]
        case .sea, .verdigris: rgb = [0x154c52,0x62aa99,0x255f66]
        case .cobalt, .electric: rgb = [0x030817,0x112b9a,0x527aff]
        case .sorbet: rgb = [0x65466c,0xfa96ad,0xc4b2f4]
        case .cut, .terracotta: rgb = [0x381e23,0xab5543,0xeeb688]
        case .sumi, .sumiInk: rgb = [0x141316,0x7a7583,0xc6c0c5]
        case .linen, .textile: rgb = [0x413842,0xb1a2a0,0x706066]
        case .ember, .bronze: rgb = [0x1e151d,0xad5737,0xedb967]
        case .forest: rgb = [0x0c241d,0x377864,0x9caa77]
        case .wood, .sun: rgb = [0x382b24,0xb68b5d,0xe3d1a3]
        }
        return rgb.map { Color(red: Double(($0 >> 16) & 255)/255, green: Double(($0 >> 8) & 255)/255, blue: Double($0 & 255)/255) }
    }
}
struct HomeDesign: Codable, Equatable {
    var music = "Player", center = "Today", weather = "Now", calendar = "Up next"
    var backdrop = Backdrop.dynamic
    subscript(_ slot: WidgetSlot) -> String {
        get { switch slot { case .music: return music; case .center: return center; case .weather: return weather; case .calendar: return calendar } }
        set { guard slot.variants.contains(newValue) else { return }; switch slot { case .music: music = newValue; case .center: center = newValue; case .weather: weather = newValue; case .calendar: calendar = newValue } }
    }
}
enum HomeScene: String, NamedChoice {
    case mine = "My Home", opal = "Opal", marble = "Marbled ink", sea = "Sea glass", cobalt = "Cobalt", radio = "Radio", cassette = "Cassette"
    func design(personal: HomeDesign) -> HomeDesign {
        switch self {
        case .mine: return personal
        case .opal: return HomeDesign(music:"Album", center:"Lumi", weather:"Sky", calendar:"Date", backdrop:.opal)
        case .marble: return HomeDesign(music:"Disc", center:"Focus", weather:"Curve", calendar:"Ring", backdrop:.marble)
        case .sea: return HomeDesign(music:"Ambient", center:"Lumi", weather:"Sky", calendar:"Date", backdrop:.sea)
        case .cobalt: return HomeDesign(music:"Wave", center:"Focus", weather:"Sky", calendar:"Blue halo", backdrop:.cobalt)
        case .radio: return HomeDesign(music:"Source", center:"Clock", weather:"Forecast", calendar:"Analog", backdrop:.wood)
        case .cassette: return HomeDesign(music:"Remote", center:"Focus", weather:"Temperature", calendar:"Ring", backdrop:.graphite)
        }
    }
}
struct StudioOptions: Codable, Equatable {
    var placement = Placement.notch, look = CardLook.glass, face = AgentFace.firefly
    var home = HomeDesign(), personalHome = HomeDesign(), scene = HomeScene.mine
    var islandPositions: [String: [Double]] = [:]
    var floatingFace = true
    var signature = HaloStyle.classic, arm = HaloWidth.medium, thickness = 1.0
    var velvet = false, matchWallpaper = true
    var waves = FeedbackRate.regulated, motion = StateMotion.wave, entrance = "Expand"
    var airDropPreview = true, arrival = DropMotion.wave, musicWave = true, progressOutline = true, liveSpectrum = false
    var screenshotCard = true, copySweep = true, fileGlow = true, caseLights = false
    var batteryLights = true, rainAlert = true, timerGauge = true, microphoneGlow = true
    var sounds = FeedbackRate.regulated, cueSounds: [String: CueSound] = [:], soundVolume = 0.45, deviceTicks = false
    var keyboard = KeySound.clicky, keyVolume = 0.35
    var meeting = false, defaultAgent = "Codex", windowTheme = "System", locale = "System"
    var dictationEnabled = true, modifierShortcut = "Control + Option + D", modifierMask: UInt = 0
    var externalPreviews = false, autoUpdates = false, updateFeed = ""
    var agentAlerts = true, showAgentPanel = true
}
final class Studio: ObservableObject {
    static let shared = Studio()
    private static let key = "studio.preferences.v1"
    private let defaults: UserDefaults
    @Published var options: StudioOptions {
        didSet {
            guard oldValue != options else { return }
            if let data = try? JSONEncoder().encode(options) { defaults.set(data, forKey: Self.key) }
            changed?(oldValue, options)
        }
    }
    var changed: ((StudioOptions, StudioOptions) -> Void)?
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var options = StudioOptions()
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
           let base = try? JSONEncoder().encode(options),
           var merged = try? JSONSerialization.jsonObject(with: base) as? [String:Any] {
            merged.merge(saved) { _, user in user }
            if let data = try? JSONSerialization.data(withJSONObject: merged),
               let stored = try? JSONDecoder().decode(StudioOptions.self, from: data) { options = stored }
        }
        self.options = options
    }
    func select(_ scene: HomeScene) {
        var next = options
        next.scene = scene
        next.home = scene.design(personal: next.personalHome)
        options = next
    }
    func customize(_ change: (inout HomeDesign) -> Void) {
        var next = options
        change(&next.home)
        next.personalHome = next.home
        next.scene = .mine
        options = next
    }
    func resetAppearance() {
        let fresh = StudioOptions()
        var next = options
        next.placement = fresh.placement; next.islandPositions = [:]; next.look = fresh.look; next.face = fresh.face
        next.home = fresh.home; next.personalHome = fresh.home; next.scene = fresh.scene; next.floatingFace = fresh.floatingFace
        next.signature = fresh.signature; next.arm = fresh.arm; next.thickness = fresh.thickness; next.velvet = fresh.velvet; next.matchWallpaper = fresh.matchWallpaper
        next.waves = fresh.waves; next.motion = fresh.motion; next.entrance = fresh.entrance
        next.arrival = fresh.arrival; next.airDropPreview = fresh.airDropPreview; next.musicWave = fresh.musicWave
        next.progressOutline = fresh.progressOutline; next.liveSpectrum = false; next.screenshotCard = fresh.screenshotCard
        next.copySweep = fresh.copySweep; next.fileGlow = fresh.fileGlow; next.caseLights = fresh.caseLights
        next.batteryLights = fresh.batteryLights; next.rainAlert = fresh.rainAlert; next.timerGauge = fresh.timerGauge; next.microphoneGlow = fresh.microphoneGlow
        options = next
    }
}
struct SceneSurface: View {
    let style: Backdrop
    var body: some View {
        let colors = style.colors
        Canvas { context, size in
            let rect = CGRect(origin:.zero, size:size)
            context.fill(Path(rect), with:.linearGradient(Gradient(colors: colors),
                         startPoint:.zero, endPoint:CGPoint(x:size.width,y:size.height*1.2)))
            let seed = Double(Backdrop.allCases.firstIndex(of: style) ?? 0)
            for band in 0..<12 {
                let p = Double(band)/12
                var curve = Path()
                for x in stride(from: 0.0, through: 1.025, by: 0.025) {
                    let y = 0.55 + 0.30*sin(4.2*x+seed*0.32+p*2.6) + (p-0.5)*0.72
                    let point = CGPoint(x:x*size.width, y:y*size.height)
                    if x == 0 { curve.move(to:point) } else { curve.addLine(to:point) }
                }
                context.stroke(curve, with:.color(colors[(band+1)%3].opacity(style == .graphite ? 0.08 : 0.16)), lineWidth:max(1,size.height*0.032))
            }
        }.accessibilityHidden(true)
    }
}
