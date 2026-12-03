import SwiftUI

struct DictatedPassage: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    let text: String
}
final class DictationHistory: ObservableObject {
    @Published private(set) var items: [DictatedPassage] = []
    @Published private(set) var error = ""
    private let url: URL
    private var readable = true
    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Topdeck")
        url = base.appendingPathComponent("Dictations.json")
        if FileManager.default.fileExists(atPath:url.path) {
            do {items=try JSONDecoder().decode([DictatedPassage].self,from:Data(contentsOf:url))}
            catch {readable=false;self.error="The saved dictation file could not be read. New passages are kept in memory."}
        }
    }
    func save(_ body:String) {
        let text=body.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else{return}
        items.insert(DictatedPassage(id:UUID(),date:.now,text:text),at:0)
        persist()
    }
    func remove(_ id:UUID) {items.removeAll{$0.id==id};persist()}
    func search(_ term:String)->[DictatedPassage] {
        let query=term.trimmingCharacters(in:.whitespacesAndNewlines)
        return query.isEmpty ? items : items.filter{$0.text.localizedStandardContains(query)}
    }
    private func persist() {
        guard readable else{return}
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try JSONEncoder().encode(items).write(to:url,options:.atomic)
            error=""
        } catch {self.error="Couldn’t save dictations. \(error.localizedDescription)"}
    }
}
struct DictationsPage: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var history: DictationHistory
    @ObservedObject var dictation: Dictation
    @State private var query = ""
    @State private var deleting: DictatedPassage?
    var body: some View {
        HStack(alignment:.top,spacing:12) {
            VStack(alignment:.leading,spacing:6) {
                Text("Murmure").font(.caption).foregroundStyle(.secondary)
                Text("Dictation history").font(.callout.weight(.medium))
                Spacer()
                Text("\(history.items.count)").font(.system(size:48,weight:.light,design:.rounded))
                Text("Saved on this Mac").font(.caption).foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Button {app.openPreferences(.murmure)} label:{Image(systemName:"gearshape")}.accessibilityLabel("Dictation settings")
                    Spacer()
                    Button {if app.studio.options.dictationEnabled {dictation.toggle()} else {app.openPreferences(.murmure)}} label:{
                        Image(systemName:dictation.recording ? "stop.fill" : "mic.fill")
                    }.accessibilityLabel(dictation.recording ? "Stop dictation" : "Start dictation")
                }
            }.padding(14).frame(width:180,height:235,alignment:.leading).deckCardSurface(cornerRadius:18)
            VStack(alignment:.leading,spacing:9) {
                TextField("Search dictations",text:$query).textFieldStyle(.roundedBorder)
                if !history.error.isEmpty {Text(history.error).font(.caption).foregroundStyle(.orange)}
                if dictation.recording || dictation.preparing || dictation.status != "Ready" {
                    Text(dictation.status).font(.caption).foregroundStyle(.secondary)
                }
                let matches=history.search(query)
                if matches.isEmpty {
                    Spacer()
                    Text(query.isEmpty ? "Your completed dictations will appear here." : "No matching dictations.")
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:7) {
                            ForEach(matches){item in
                                VStack(alignment:.leading,spacing:4) {
                                    HStack {
                                        Text(item.date.formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                                        Spacer()
                                        Button {app.desk.copyText(item.text)} label:{Image(systemName:"doc.on.doc")}.accessibilityLabel("Copy dictation")
                                        Button {deleting=item} label:{Image(systemName:"trash")}.accessibilityLabel("Delete dictation")
                                    }
                                    Text(item.text).font(.callout).textSelection(.enabled)
                                }.padding(8).deckCardSurface()
                            }
                        }
                    }
                }
            }.padding(12).frame(maxWidth:.infinity).frame(height:235).deckCardSurface(cornerRadius:18)
        }
        .confirmationDialog("Delete this dictation?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),presenting:deleting){item in
            Button("Delete dictation",role:.destructive){history.remove(item.id);deleting=nil}
            Button("Cancel",role:.cancel){}
        }
    }
}
