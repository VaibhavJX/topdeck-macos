import AppKit
import ImageIO
import SwiftUI

enum NotchEvent {
    case agent(Cue), copy, file(URL?), delivery(URL?), screenshot(URL?), battery(Bool), rain, volume, key(String)
    var color: Color {
        switch self {
        case .agent(.request),.battery(false): return .orange
        case .battery(true): return .red
        case .agent(.finish),.file: return .mint
        case .copy: return .white
        case .screenshot,.delivery,.rain: return .cyan
        default: return .blue
        }
    }
    var isArrival: Bool {if case .delivery=self{return true};if case .screenshot=self{return true};return false}
    var url:URL? {switch self {case .file(let url),.delivery(let url),.screenshot(let url):return url;default:return nil}}
}
@MainActor
final class EffectsController {
    private var panel: NSPanel?
    private var dismiss: DispatchWorkItem?
    private var lastAgent = Date.distantPast
    private(set) var wallpaper = Color.blue
    private var wallpaperURL:URL?
    func sampleWallpaper(on screen:NSScreen) {
        guard let url=NSWorkspace.shared.desktopImageURL(for:screen),url != wallpaperURL else{return}
        wallpaperURL=url
        guard let cg=Self.thumbnail(url,limit:8),let data=NSBitmapImageRep(cgImage:cg).colorAt(x:cg.width/2,y:cg.height/2)?.usingColorSpace(.sRGB) else{return}
        wallpaper=Color(hue:Double(data.hueComponent),saturation:0.55,brightness:0.95)
    }
    static func thumbnail(_ url:URL,limit:Int)->CGImage? {
        guard let image=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary) else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(image,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:limit] as CFDictionary)
    }
    func present(_ event:NotchEvent, options:StudioOptions, screen:NSScreen, layout:NotchLayout, expanded:Bool, preview:Bool=false, onBattery:Bool=false) {
        guard preview || !options.meeting else{return}
        var edge=false
        switch event {
        case .agent:
            if options.waves == .regulated && !preview && Date.now.timeIntervalSince(lastAgent)<(onBattery ? 5 : 2) {return}
            lastAgent = .now;edge=options.waves != .disabled || preview
        case .copy: guard options.copySweep || preview else{return}
        case .file: guard options.fileGlow || preview else{return}
        case .delivery: guard options.airDropPreview || options.screenshotCard || options.fileGlow || preview else{return}
        case .screenshot: guard options.screenshotCard || preview else{return}
        case .battery: guard options.batteryLights || preview else{return}
        case .rain: guard options.rainAlert || preview else{return}
        case .key,.volume:break
        }
        dismiss?.cancel()
        let win=panel ?? NSPanel(contentRect:screen.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel=win
        win.isReleasedWhenClosed=false;win.isOpaque=false;win.backgroundColor = .clear;win.hasShadow=false
        win.ignoresMouseEvents=true;win.hidesOnDeactivate=false;win.isMovable=false
        win.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        win.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+3)
        win.setFrame(screen.frame,display:false)
        let frame=layout.frame(expanded:expanded)
        let x=frame.midX-screen.frame.minX, y=screen.frame.maxY-frame.maxY
        let image=event.url.flatMap{url in Self.thumbnail(url,limit:160).map{NSImage(cgImage:$0,size:.zero)} ?? NSWorkspace.shared.icon(forFile:url.path)}
        let duration=event.isArrival ? 2.25 : 1.4
        win.contentView=NSHostingView(rootView:EventArtwork(event:event,options:options,frame:CGRect(x:x-frame.width/2,y:y,width:frame.width,height:frame.height),
              island:layout.floating,edge:edge,preview:preview,wallpaper:wallpaper,thumbnail:image,start:.now,duration:duration))
        win.orderFrontRegardless()
        let timer=DispatchWorkItem{[weak win] in win?.orderOut(nil);win?.contentView=nil}
        dismiss=timer;DispatchQueue.main.asyncAfter(deadline:.now()+duration,execute:timer)
    }
    func stop(){dismiss?.cancel();panel?.orderOut(nil);panel?.contentView=nil}
}
private struct EventArtwork:View {
    let event:NotchEvent,options:StudioOptions,frame:CGRect,island:Bool,edge:Bool,preview:Bool,wallpaper:Color
    let thumbnail:NSImage?,start:Date,duration:Double
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View {
        GeometryReader {geo in
            TimelineView(.animation(minimumInterval:1/30,paused:reduce)) {tick in
                let t=reduce ? 0.48 : min(1,max(0,tick.date.timeIntervalSince(start)/duration))
                let a=UnitPoint(x:frame.midX/max(1,geo.size.width),y:frame.minY/max(1,geo.size.height))
                ZStack(alignment:.topLeading) {
                    Color.clear
                    if edge && !reduce { WaveArt(motion:options.motion,color:event.color,progress:t,anchor:a) }
                    HaloArt(style:options.signature,color:haloColor,thickness:options.thickness*2,reach:options.arm.fraction,velvet:options.velvet,phase:t,island:island)
                        .frame(width:frame.width,height:max(18,min(54,frame.height))).position(x:frame.midX,y:frame.minY+min(54,frame.height)/2)
                        .opacity(reduce ? 1 : sin(.pi*t))
                    if showArrival {
                        ArrivalArt(motion:arrivalMotion,progress:t,thumbnail:thumbnail,filename:event.url?.lastPathComponent ?? "AirDrop")
                            .frame(width:180,height:135).position(x:frame.midX,y:frame.maxY+65)
                    }
                }
            }
        }.allowsHitTesting(false)
    }
    private var showArrival: Bool {
        switch event {
        case .delivery: return preview || options.airDropPreview || options.screenshotCard
        case .screenshot: return preview || options.screenshotCard
        default: return false
        }
    }
    private var arrivalMotion: DropMotion {
        if case .delivery = event, options.airDropPreview || preview { return options.arrival }
        return .polaroid
    }
    private var haloColor:Color {if case .agent(.start)=event,options.matchWallpaper{return wallpaper};return event.color}
}

final class DeskSounds {
    private var cache:[String:NSSound]=[:]
    private var lastCue=Date.distantPast
    private var lastKey=Date.distantPast
    func cue(_ cue:Cue,options:StudioOptions,preview:Bool=false,style:CueSound?=nil) {
        guard preview || (!options.meeting && options.sounds != .disabled) else{return}
        if !preview && options.sounds == .regulated && Date.now.timeIntervalSince(lastCue)<1.2 {return}
        lastCue = .now
        let selected=style ?? options.cueSounds[cue.rawValue] ?? .classic
        let index=CueSound.allCases.firstIndex(of:selected) ?? 0
        let step=Cue.allCases.firstIndex(of:cue) ?? 0
        play(key:"cue-\(index)-\(step)",volume:options.soundVolume) {
            Self.wave(duration:[0.48,0.13,0.63,0.83][index],frequency:[480,740,390,270][index]*[1.0,1.4,1.18,0.85][step],profile:index,percussive:false)
        }
    }
    func keyboard(_ key:KeySound,options:StudioOptions,preview:Bool=false,release:Bool=false) {
        guard preview || !options.meeting else{return}
        if !preview && Date.now.timeIntervalSince(lastKey)<0.024{return}
        lastKey = .now
        let i=KeySound.allCases.firstIndex(of:key) ?? 0
        play(key:"key-\(i)-\(release)",volume:options.keyVolume){
            Self.wave(duration:[0.055,0.045,0.085,0.12,0.075,0.05,0.07,0.09][i],
                      frequency:[1700,2600,780,1350,530,900,1100,390][i]*(release ? 0.68 : 1),profile:i,percussive:true)
        }
    }
    private func play(key:String,volume:Double,data:()->Data){
        let sound:NSSound
        if let saved=cache[key]{sound=saved}
        else {guard let created=NSSound(data:data()) else{return};cache[key]=created;sound=created}
        if sound.isPlaying{sound.stop()}
        sound.volume=Float(min(1,max(0,volume)));sound.play()
    }
    static func wave(duration:Double,frequency:Double,profile:Int,percussive:Bool)->Data {
        let rate=22_050,count=max(1,Int(duration*Double(rate)))
        var pcm=Data(capacity:count*2),seed:UInt32=71
        func put<T:FixedWidthInteger>(_ value:T,into bytes:inout Data){var n=value.littleEndian;withUnsafeBytes(of:&n){bytes.append(contentsOf:$0)}}
        for i in 0..<count {
            let t=Double(i)/Double(rate),u=t/duration
            seed=seed &* 1664525 &+ 1013904223
            let noise=Double(seed)/Double(UInt32.max)*2-1
            let phase=2*Double.pi*frequency*t
            let tonal=sin(phase*(percussive ? 1 : 1+Double(profile)*u*0.06)) + 0.3*sin(phase*1.5)
            let sample=percussive ? (0.32*tonal+0.5*noise*exp(-u*8))*exp(-u*5.8) :
                tonal*0.45*min(1,t*85)*exp(-u*4)*(0.8+0.2*cos(u*Double(profile+1)*2 * .pi))
            put(Int16(max(-1,min(1,sample))*24000),into:&pcm)
        }
        var data=Data("RIFF".utf8);put(UInt32(36+pcm.count),into:&data);data.append(Data("WAVEfmt ".utf8))
        put(UInt32(16),into:&data);put(UInt16(1),into:&data);put(UInt16(1),into:&data);put(UInt32(rate),into:&data)
        put(UInt32(rate*2),into:&data);put(UInt16(2),into:&data);put(UInt16(16),into:&data);data.append(Data("data".utf8))
        put(UInt32(pcm.count),into:&data);data.append(pcm);return data
    }
}
