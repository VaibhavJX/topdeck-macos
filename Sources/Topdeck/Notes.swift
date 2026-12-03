import Foundation
import SwiftUI

struct DeskNote: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var body: String
    var modified: Date

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled note" : trimmed
    }
}

@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()

    @Published private(set) var notes: [DeskNote] = []
    @Published private(set) var loadWarning: String?
    @Published private(set) var saveErrors: [UUID: String] = [:]
    private let directory: URL
    private let files = FileManager.default

    init(directory: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = directory ?? support.appendingPathComponent("Topdeck/Notes", isDirectory: true)
        load()
    }

    private func load() {
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                     options: [.skipsHiddenFiles])
            var unreadable = false
            for url in urls where url.pathExtension == "json" {
                do {
                    let note = try JSONDecoder().decode(DeskNote.self, from: Data(contentsOf: url))
                    guard url.lastPathComponent == filename(note.id) else { unreadable = true; continue }
                    notes.append(note)
                } catch { unreadable = true }
            }
            if unreadable { loadWarning = "Some saved notes could not be read." }
        } catch {
            loadWarning = "Couldn’t open the notes folder. " + error.localizedDescription
        }
    }

    func search(_ query: String) -> [DeskNote] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.filter {
            term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) || $0.body.localizedCaseInsensitiveContains(term)
        }.sorted { $0.modified > $1.modified }
    }

    @discardableResult
    func create() -> UUID {
        let note = DeskNote(id: UUID(), title: "", body: "", modified: .now)
        notes.append(note)
        persist(note)
        return note.id
    }

    func set(_ key: WritableKeyPath<DeskNote, String>, to text: String, for id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index][keyPath: key] != text else { return }
        notes[index][keyPath: key] = text
        notes[index].modified = .now
        persist(notes[index])
    }

    func retry(_ id: UUID) {
        if let note = notes.first(where: { $0.id == id }) { persist(note) }
    }

    private func filename(_ id: UUID) -> String { id.uuidString + ".json" }

    private func persist(_ note: DeskNote) {
        do {
            let data = try JSONEncoder().encode(note)
            try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            try data.write(to: directory.appendingPathComponent(filename(note.id)), options: .atomic)
            if saveErrors[note.id] != nil { saveErrors[note.id] = nil }
        } catch {
            saveErrors[note.id] = "Couldn’t save this note. " + error.localizedDescription
        }
    }

    func delete(_ id: UUID) throws {
        let url = directory.appendingPathComponent(filename(id))
        do {
            try files.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // A note whose first save failed exists only in this session.
        }
        notes.removeAll { $0.id == id }
        saveErrors[id] = nil
    }
}

@MainActor
struct NotesPage: View {
    @ObservedObject private var store = NotesStore.shared
    @AppStorage("notes.selectedID") private var selectedID = ""
    @State private var query = ""
    @State private var pendingDeletion: DeskNote?
    @State private var deleteError = ""
    @FocusState private var titleFocused: Bool

    private var selected: DeskNote? { store.notes.first { $0.id.uuidString == selectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let note = selected {
                editor(note)
            } else {
                list
            }
        }
        .confirmationDialog("Delete this note?", isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible, presenting: pendingDeletion) { note in
            Button("Delete", role: .destructive) {
                do {
                    try store.delete(note.id)
                    selectedID = ""
                    deleteError = ""
                } catch { deleteError = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { note in
            Text("“\(note.displayTitle)” will be deleted from this Mac.")
        }
    }

    private var list: some View {
        let results = store.search(query)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search notes", text: $query)
                Button {
                    selectedID = store.create().uuidString
                    titleFocused = true
                } label: { Label("New note", systemImage: "square.and.pencil") }
            }
            if let warning = store.loadWarning {
                Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
            }
            if results.isEmpty {
                Text(store.notes.isEmpty ? "No notes yet." : "No matching notes.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(results) { note in
                Button { selectedID = note.id.uuidString; deleteError = "" } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "note.text").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.displayTitle).font(.callout.weight(.semibold)).lineLimit(1)
                            if let snippet = note.body.split(whereSeparator: \.isNewline).first {
                                Text(String(snippet)).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if store.saveErrors[note.id] != nil {
                            Image(systemName: "exclamationmark.triangle").accessibilityLabel("Unsaved changes")
                        }
                        Text(note.modified, style: .date).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .deckCardSurface()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func editor(_ note: DeskNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { selectedID = ""; deleteError = "" } label: { Label("Notes", systemImage: "chevron.left") }
                Spacer()
                if store.saveErrors[note.id] != nil {
                    Button("Retry save") { store.retry(note.id) }
                }
                Button { pendingDeletion = note } label: { Image(systemName: "trash") }
                    .help("Delete note")
                    .accessibilityLabel("Delete note")
            }
            TextField("Note title", text: binding(\.title, note))
                .textFieldStyle(.plain).font(.title3.weight(.semibold))
                .focused($titleFocused)
            TextEditor(text: binding(\.body, note))
                .font(.body)
                .accessibilityLabel("Note text")
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 122)
                .deckCardSurface()
            if let error = store.saveErrors[note.id] {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption)
            }
            if !deleteError.isEmpty {
                Label(deleteError, systemImage: "exclamationmark.triangle").font(.caption)
            }
        }
    }

    private func binding(_ key: WritableKeyPath<DeskNote, String>, _ note: DeskNote) -> Binding<String> {
        Binding(get: { store.notes.first(where: { $0.id == note.id })?[keyPath: key] ?? "" },
                set: { store.set(key, to: $0, for: note.id) })
    }
}
