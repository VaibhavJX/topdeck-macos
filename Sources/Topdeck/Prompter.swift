import AppKit
import SwiftUI

struct ScriptHeading: Identifiable, Equatable {
    let title: String
    let fraction: Double
    var id: Double { fraction }
}
final class Prompter: ObservableObject {
    private let defaults: UserDefaults
    @Published var draft: String {
        didSet { defaults.set(draft,forKey:"prompter.draft"); rewind(); headings = [] }
    }
    @Published var speed: Double { didSet { defaults.set(speed,forKey:"prompter.wpm") } }
    @Published var size: Double { didSet { defaults.set(size,forKey:"prompter.font") } }
    @Published private(set) var headings: [ScriptHeading] = []
    @Published var reading = false
    @Published private(set) var started: Date?
    @Published private(set) var anchor = 0.0
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        draft = defaults.string(forKey:"prompter.draft") ?? ""
        let wpm = defaults.double(forKey:"prompter.wpm")
        let font = defaults.double(forKey:"prompter.font")
        speed = (50...320).contains(wpm) ? wpm : 145
        size = (16...50).contains(font) ? font : 26
    }
    var words: Int { draft.split(whereSeparator:\.isWhitespace).count }
    var minutes: Int { Int(ceil(Double(words)/max(1,speed))) }
    private var duration: Double { max(2,Double(words)/max(1,speed)*60) }
    func progress(at time: Date = .now) -> Double {
        min(1, max(0, anchor + (started.map { time.timeIntervalSince($0)/duration } ?? 0)))
    }
    func play() {
        guard words>0 else { return }
        if progress()>=1 { anchor=0 }
        started = .now
    }
    func pause() { anchor = progress(); started = nil }
    func rewind() { started = nil; anchor = 0 }
    func seek(_ value: Double) { anchor = min(1,max(0,value)); if started != nil { started = .now } }
    func detectHeadings() {
        var offset=0
        var result: [ScriptHeading]=[]
        let count=max(1,draft.count)
        let lines=draft.components(separatedBy:"\n")
        for (i,line) in lines.enumerated() {
            let trimmed=line.trimmingCharacters(in:.whitespaces)
            let isSection = trimmed.hasPrefix("#") || trimmed.hasSuffix(":") ||
                (trimmed.count <= 68 && (i==0 || lines[i-1].trimmingCharacters(in:.whitespaces).isEmpty))
            if !trimmed.isEmpty && isSection {
                let title=trimmed.trimmingCharacters(in:CharacterSet(charactersIn:"# :"))
                if !title.isEmpty { result.append(ScriptHeading(title:title,fraction:Double(offset)/Double(count))) }
            }
            offset+=line.count+1
        }
        headings=result
    }
}
struct PrompterPage: View {
    @ObservedObject var model: Prompter
    @State private var detail = ""
    @State private var clearDraft = false
    @State private var textHeight: CGFloat = 0
    var body: some View {
        HStack(alignment:.top,spacing:12) {
            VStack(alignment:.leading,spacing:7) {
                Label("Teleprompter",systemImage:"text.alignleft").font(.caption).foregroundStyle(.secondary)
                Text(model.reading ? "Reading" : model.words == 0 ? "Paste" : "Ready").font(.callout.weight(.semibold))
                Spacer()
                HStack(alignment:.lastTextBaseline,spacing:3) {
                    Text("\(model.minutes)").font(.system(size:42,weight:.light,design:.rounded))
                    Text("min").foregroundStyle(.secondary)
                }
                Text("\(model.words) \(model.words == 1 ? "word" : "words")").font(.caption).foregroundStyle(.secondary)
            }.padding(14).frame(width:165,height:215,alignment:.leading).deckCardSurface(cornerRadius:18)
            VStack(alignment:.leading,spacing:8) {
                if model.reading { reader } else {
                    ZStack(alignment:.topLeading) {
                        if model.draft.isEmpty {Text("Paste or write your text here.").foregroundStyle(.secondary).padding(.leading,5).allowsHitTesting(false)}
                        TextEditor(text:$model.draft).font(.body).scrollContentBackground(.hidden).accessibilityLabel("Prompter script")
                    }
                    if !detail.isEmpty {Text(detail).font(.caption).foregroundStyle(.secondary)}
                    HStack {
                        Button("Paste") {
                            if let text=NSPasteboard.general.string(forType:.string), !text.isEmpty {
                                model.draft += (model.draft.isEmpty ? "" : "\n") + text
                                detail=""
                            } else {detail="The clipboard has no text."}
                        }
                        if model.words > 0 {
                            Button("Detect headings") {model.detectHeadings(); detail = "\(model.headings.count) section headings found."}
                            Button("Clear") {clearDraft=true}
                        }
                        Spacer()
                        if model.words > 0 { Button("Ready") {model.reading=true;detail=""}.buttonStyle(.borderedProminent) }
                    }.controlSize(.small)
                }
            }.padding(12).frame(maxWidth:.infinity).frame(height:215).deckCardSurface(cornerRadius:18)
        }
        .confirmationDialog("Clear this script?",isPresented:$clearDraft) {
            Button("Clear script",role:.destructive){model.draft="";detail=""}
            Button("Cancel",role:.cancel){}
        }
        .onDisappear {model.pause()}
    }
    private var reader: some View {
        TimelineView(.animation(minimumInterval:1/30,paused:model.started == nil)) { time in
            let p=model.progress(at:time.date)
            VStack(spacing:6) {
                GeometryReader { geo in
                    Text(model.draft).font(.system(size:model.size,weight:.medium)).lineSpacing(4)
                        .frame(width:geo.size.width,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                        .background(GeometryReader { text in Color.clear.preference(key:ReaderHeight.self,value:text.size.height) })
                        .offset(y:-max(0,textHeight-geo.size.height)*p)
                }.clipped().onPreferenceChange(ReaderHeight.self){textHeight=$0}
                Slider(value:Binding(get:{p},set:model.seek),in:0...1).accessibilityLabel("Reading position")
                HStack {
                    Button("Edit"){model.pause();model.reading=false}
                    Button {model.rewind()} label:{Image(systemName:"backward.end.fill")}.accessibilityLabel("Rewind script")
                    Button(model.started == nil ? "Play" : "Pause"){if model.started == nil {model.play()} else {model.pause()}}
                    if !model.headings.isEmpty {
                        Menu("Sections"){ForEach(model.headings){item in Button(item.title){model.seek(item.fraction)}}}
                            .fixedSize()
                    }
                    Spacer()
                    Picker("Speed",selection:Binding(get:{Int(model.speed)},set:{ value in
                        let at=model.progress();model.speed=Double(value);model.seek(at)
                    })){ForEach([80,110,145,170,200,240],id:\.self){Text("\($0) wpm").tag($0)}}.labelsHidden().fixedSize()
                    Stepper("Text size",value:$model.size,in:16...50,step:2).labelsHidden().accessibilityLabel("Text size")
                }.controlSize(.small)
            }.onChange(of:p >= 1){_,ended in if ended {model.pause()} }
        }
    }
}
private struct ReaderHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat,nextValue:()->CGFloat){value=nextValue()}
}
