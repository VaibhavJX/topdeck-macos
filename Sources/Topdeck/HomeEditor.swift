import SwiftUI

struct HomeEditor: View {
    @ObservedObject var studio: Studio
    let slot: WidgetSlot
    let scenes: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            if scenes {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        ForEach(HomeScene.allCases){scene in
                            let design=scene.design(personal:studio.options.personalHome)
                            Button {studio.select(scene)} label:{
                                VStack(alignment:.leading,spacing:4) {
                                    ZStack {
                                        SceneSurface(style:design.backdrop)
                                        HStack(spacing:3){ForEach(WidgetSlot.allCases){_ in RoundedRectangle(cornerRadius:4).fill(.white.opacity(0.13))}}.padding(4)
                                    }.frame(width:124,height:46).clipShape(RoundedRectangle(cornerRadius:8))
                                    .overlay {RoundedRectangle(cornerRadius:8).strokeBorder(studio.options.scene == scene ? .white : .clear,lineWidth:2)}
                                    Text(scene.rawValue).font(.caption.weight(.semibold))
                                    Text(design.music + " · " + design.center).font(.caption2).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain).accessibilityLabel(scene.rawValue+" scene")
                        }
                    }
                }
            } else {
                Text(slot.rawValue).font(.caption.weight(.semibold))
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:6) {
                        ForEach(slot.variants,id:\.self){variant in
                            Button {studio.customize{$0[slot]=variant}} label:{
                                VStack(spacing:4){
                                    ZStack {
                                        SceneSurface(style:studio.options.home.backdrop)
                                        Image(systemName:symbol(variant)).font(.title3).foregroundStyle(.white)
                                    }.frame(width:87,height:42).clipShape(RoundedRectangle(cornerRadius:8))
                                    .overlay{RoundedRectangle(cornerRadius:8).strokeBorder(studio.options.home[slot]==variant ? .white : .clear,lineWidth:2)}
                                    Text(variant).font(.caption2)
                                }
                            }.buttonStyle(.plain).accessibilityLabel(slot.rawValue+" style "+variant)
                        }
                    }
                }
                Text("Home background").font(.caption.weight(.semibold))
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:7) {ForEach(Backdrop.allCases){background in
                        Button {studio.customize{$0.backdrop=background}} label:{
                            VStack(spacing:4){
                                SceneSurface(style:background).frame(width:94,height:26).clipShape(RoundedRectangle(cornerRadius:7))
                                    .overlay{RoundedRectangle(cornerRadius:7).strokeBorder(studio.options.home.backdrop==background ? .white : .clear,lineWidth:2)}
                                Text(background.rawValue).font(.caption2)
                            }
                        }.buttonStyle(.plain).accessibilityLabel(background.rawValue+" background")
                    }}
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func symbol(_ name:String)->String {
        switch name {
        case "Album","Ambient":return "photo.stack"
        case "Disc","Ring":return "opticaldisc"
        case "Wave","Curve","Forecast":return "waveform.path"
        case "Remote","Elastic · Controls","Player":return "play.circle.fill"
        case "Cassette":return "hifispeaker"
        case "Time","Clock","Blue halo","Analog","Elastic · Time":return "clock"
        case "Lumi","Agent activity":return "sparkles"
        case "Tasks":return "checklist"
        case "Focus":return "timer"
        default:return slot == .weather ? "cloud.sun" : slot == .calendar ? "calendar" : "text.alignleft"
        }
    }
}

struct ClockFace: View {
    let analog: Bool
    var ring = false
    var blue = false
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            if !analog { Text(tick.date,format:.dateTime.hour().minute()).font(.system(size:32,weight:.light,design:.rounded)).monospacedDigit() }
            else {
                Canvas { ctx,s in
                    let side=min(s.width,s.height)-10, center=CGPoint(x:s.width/2,y:s.height/2), r=side/2
                    if blue {ctx.fill(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:side,height:side)),with:.radialGradient(Gradient(colors:[.blue.opacity(0.52),.indigo.opacity(0.10)]),center:center,startRadius:2,endRadius:r))}
                    let components=Calendar.current.dateComponents([.hour,.minute,.second],from:tick.date)
                    func point(_ f:Double,_ length:CGFloat)->CGPoint{CGPoint(x:center.x+sin(f*2 * .pi)*length,y:center.y-cos(f*2 * .pi)*length)}
                    func hand(_ f:Double,_ length:CGFloat,_ color:Color,_ width:CGFloat){var line=Path();line.move(to:center);line.addLine(to:point(f,length));ctx.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round))}
                    for i in 0..<12 {
                        let f=Double(i)/12
                        if i.isMultiple(of:3) {
                            ctx.draw(Text(i==0 ? "12" : String(i)).font(.system(size:10,weight:.semibold)).foregroundStyle(.white),at:point(f,r-7))
                        } else {var line=Path();line.move(to:point(f,r-4));line.addLine(to:point(f,r-1));ctx.stroke(line,with:.color(.white.opacity(0.65)),lineWidth:1)}
                    }
                    if ring {ctx.stroke(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:side,height:side)),with:.color(.orange.opacity(0.65)),lineWidth:2)}
                    let seconds=Double(components.second ?? 0), minutes=Double(components.minute ?? 0)+seconds/60
                    hand((Double((components.hour ?? 0)%12)+minutes/60)/12,r*0.43,.white,2.8)
                    hand(minutes/60,r*0.69,.white,1.6);hand(seconds/60,r*0.73,.orange,0.9)
                }.accessibilityLabel(tick.date.formatted(date:.omitted,time:.shortened))
            }
        }
    }
}
struct TaskWidget: View {
    @ObservedObject var desk: Desk
    let open: ()->Void
    var body: some View {
        Button(action:open){VStack(alignment:.leading){Label("Tasks",systemImage:"checklist").font(.caption);Spacer()
            Text(desk.tasks.first(where:{!$0.done})?.title ?? "No open tasks").font(.callout).lineLimit(2)
            Text("\(desk.tasks.filter{ !$0.done }.count) open").font(.caption2).foregroundStyle(.secondary)
        }.tileContent()}.buttonStyle(.plain).deckCardSurface(cornerRadius:15)
    }
}
struct WeatherWidget: View {
    @ObservedObject var today: Today
    let style:String
    let open:()->Void
    var body: some View {
        Button(action:open) {
            ZStack(alignment:.bottomLeading){
                if style=="Sky" { LinearGradient(colors:[.blue.opacity(0.09),.cyan.opacity(0.26)],startPoint:.topLeading,endPoint:.bottomTrailing) }
                VStack(alignment:.leading,spacing:4) {
                    Text(today.selectedPlace?.name ?? "Weather").font(.caption).lineLimit(1)
                    if let forecast=today.forecast {
                        Text(today.weatherDescription(forecast.current.weather_code)).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        HStack {
                            Text("\(Int(forecast.current.temperature_2m.rounded()))°").font(.system(size:style=="Temperature" ? 38 : 28,weight:.light))
                            Spacer()
                            Image(systemName:Today.symbol(forWeatherCode:forecast.current.weather_code)).symbolRenderingMode(.multicolor)
                        }
                        if style=="Curve" {
                            Canvas {ctx,s in
                                let daily=forecast.daily.temperature_2m_max
                                guard let low=daily.min(),let high=daily.max(),daily.count>1 else{return}
                                var path=Path()
                                for (i,v) in daily.enumerated(){let p=CGPoint(x:s.width*Double(i)/Double(daily.count-1),y:s.height*(1-(v-low)/max(1,high-low)));if i==0 {path.move(to:p)} else {path.addLine(to:p)}}
                                ctx.stroke(path,with:.color(.cyan),lineWidth:2)
                            }.frame(height:12)
                        } else if style=="Forecast" || style=="Sky", let hi=forecast.daily.temperature_2m_max.first,let lo=forecast.daily.temperature_2m_min.first {
                            Text("↑ \(Int(hi.rounded()))°   ↓ \(Int(lo.rounded()))°").font(.caption2)
                        }
                    } else {
                        Spacer();Image(systemName:"cloud.sun.fill").symbolRenderingMode(.multicolor);Text("Choose a city").font(.caption)
                    }
                }.tileContent()
            }.clipShape(RoundedRectangle(cornerRadius:15))
        }.buttonStyle(.plain).deckCardSurface(cornerRadius:15).help("Open weather")
    }
}
struct MusicWidget: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var media: Media
    let style: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        ZStack {
            if ["Album","Ambient"].contains(style) {
                MediaArtwork(media:media).scaledToFill().blur(radius:style=="Ambient" ? 12 : 0).opacity(style=="Album" ? 0.55 : 0.38)
            }
            VStack(alignment:.leading,spacing:5) {
                Button {app.page = .media} label:{
                    VStack(alignment:.leading,spacing:4){
                        Text(style=="Source" ? media.player.rawValue : media.playing ? "Playing" : media.track.isEmpty ? "Now playing" : "Paused")
                            .font(.caption2).foregroundStyle(.secondary)
                        if style == "Disc" || style == "Ring" {
                            HStack {MediaArtwork(media:media).frame(width:40,height:40).clipShape(Circle());trackName}
                        } else if style=="Time" || style=="Elastic · Time" {
                            TimelineView(.periodic(from:.now,by:1)){tick in Text(Duration.seconds(media.playbackPosition(at:tick.date)).formatted(.time(pattern:.minuteSecond))).font(.system(size:32,weight:.bold,design:.rounded)).monospacedDigit()}
                        } else if style=="Cassette" {
                            HStack {Image(systemName:"opticaldisc");Rectangle().frame(height:2);Image(systemName:"opticaldisc")}.padding(5).background(.black.opacity(0.3),in:Capsule())
                        } else {trackName}
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Spacer(minLength:0)
                if style == "Wave" {
                    MeterBars(media:media).frame(height:25)
                } else if ["Remote","Elastic · Controls","Cassette"].contains(style) && !media.track.isEmpty {
                    MediaTransport(media:media,compact:true)
                } else if !media.track.isEmpty {
                    HStack {Text(media.artist).font(.caption2).lineLimit(1);Spacer();Button {media.run(.toggle)} label:{Image(systemName:media.playing ? "pause.fill" : "play.fill")}.buttonStyle(.plain).accessibilityLabel("Toggle playback")}
                } else {Button("Choose a player"){app.page = .media}.font(.caption).buttonStyle(.plain)}
            }.tileContent()
        }.frame(height:110).clipShape(RoundedRectangle(cornerRadius:15)).deckCardSurface(cornerRadius:15)
    }
    private var trackName: some View {
        Text(media.track.isEmpty ? "No playback" : media.track).font(.system(size:style=="Type" || style=="Big" ? 18 : 13,weight:.semibold)).lineLimit(2)
    }
}
struct MeterBars: View {
    @ObservedObject var media: Media
    @ObservedObject private var meter = SystemSpectrum.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        TimelineView(.animation(minimumInterval:1/18,paused:reduce || !media.playing || meter.active)) { tick in
            Canvas {ctx,s in
                let bars=25, spacing=s.width/Double(bars)
                for i in 0..<bars {
                    let level: Double
                    if meter.active {level=meter.bands[min(meter.bands.count-1,i*meter.bands.count/bars)]}
                    else {level = media.playing ? 0.2+0.7*abs(sin(Double(i)*1.63+tick.date.timeIntervalSinceReferenceDate*3)) : 0.18}
                    let h=max(2,s.height*level)
                    ctx.fill(Path(roundedRect:CGRect(x:Double(i)*spacing,y:(s.height-h)/2,width:max(1,spacing*0.55),height:h),cornerRadius:1.5),with:.color(.purple.opacity(0.8)))
                }
            }
        }.accessibilityLabel("Playback waveform")
    }
}
