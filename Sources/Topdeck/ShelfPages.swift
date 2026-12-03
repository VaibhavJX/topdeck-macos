import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct FilesPage: View {
    @ObservedObject var app: Topdeck
    @ObservedObject var desk: Desk
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if desk.shelf.isEmpty {
                Button(action: app.pickFiles) {
                    VStack(spacing: 9) {
                        Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                            .font(.system(size: 29, weight: .light))
                            .foregroundStyle(theme.accent)
                        Text(targeted ? "Release to add to shelf" : "Drop files here")
                            .font(.headline)
                        Text("Choose files…")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(theme.accent.opacity(0.13), in: Capsule())
                            .foregroundStyle(theme.accent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 132)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add files to shelf")
            } else {
                HStack {
                    Text(desk.shelf.count == 1 ? "1 file" : "\(desk.shelf.count) files")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: app.pickFiles) { Label("Add files…", systemImage: "plus") }
                        .controlSize(.small)
                }
                .padding(.horizontal, 3)
                ForEach(desk.shelf) { item in
                    ShelfFileRow(item: item, desk: desk)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if targeted || desk.shelf.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .fill(theme.accent.opacity(targeted ? 0.15 : 0.035))
            }
        }
        .overlay {
            if targeted || desk.shelf.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(theme.accent.opacity(targeted ? 0.85 : 0.32),
                                  style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [4, 4]))
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { loadFiles($0, into: app) }
    }
}

private struct ShelfFileRow: View {
    let item: ShelfItem
    @ObservedObject var desk: Desk

    var body: some View {
        let available = desk.hasFile(item)
        HStack(spacing: 5) {
            if available {
                fileButton(available: true)
                    .onDrag { NSItemProvider(object: item.url as NSURL) }
            } else {
                fileButton(available: false)
            }
            ShelfAction("folder", label: "Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            .disabled(!available)
            ShelfAction("dot.radiowaves.left.and.right", label: "AirDrop file") { desk.shareFile(item) }
                .disabled(!available)
            ShelfAction("xmark", label: "Remove from shelf") { desk.removeFile(item) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .deckCardSurface()
        .contextMenu {
            Button("Open") { desk.openFile(item) }.disabled(!available)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                .disabled(!available)
            Button("AirDrop…") { desk.shareFile(item) }.disabled(!available)
            Divider()
            Button("Remove from shelf") { desk.removeFile(item) }
        }
    }

    private func fileButton(available: Bool) -> some View {
        Button { desk.openFile(item) } label: {
            HStack(spacing: 9) {
                if available {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                        .resizable().scaledToFit().frame(width: 31, height: 31)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "doc.badge.ellipsis")
                        .foregroundStyle(.secondary)
                        .frame(width: 31, height: 31)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle)
                    Text(available ? detail : "File unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .help(item.url.path)
        .accessibilityLabel("Open \(item.url.lastPathComponent)")
    }

    private var detail: String {
        let folder = item.url.deletingLastPathComponent().lastPathComponent
        let info = try? item.url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        let size = info?.isDirectory == false ? info?.fileSize.map {
            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        } : nil
        return [folder.isEmpty ? nil : folder, size].compactMap { $0 }.joined(separator: " · ")
    }
}

struct ClipboardPage: View {
    @ObservedObject var desk: Desk
    @State private var query = ""
    @State private var filter = "All"
    @State private var searching = false
    @State private var confirmingClear = false
    private var filtered: [ClipboardItem] {
        desk.clipboard.filter { item in
            (filter == "All" || item.kind == filter) &&
            (query.isEmpty || [item.fullText,item.title,item.source].contains { $0.localizedStandardContains(query) })
        }
    }
    var body: some View {
        HStack(alignment:.top,spacing:12) {
            VStack(alignment:.leading,spacing:9) {
                Label("In the clipboard",systemImage:"clipboard").font(.caption).foregroundStyle(.secondary)
                if let item=desk.clipboard.first {
                    if item.kind == "Images" {ClipboardThumbnail(item:item)}
                    ScrollView {Text(item.fullText.isEmpty ? item.title : String(item.fullText.prefix(1200))).lineLimit(6).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
                    Spacer()
                    HStack {
                        Text(item.fullText.isEmpty ? item.kind : "\(item.fullText.count) characters")
                        Spacer()
                        Text(item.date,style:.relative)
                    }.font(.caption2).foregroundStyle(.secondary)
                } else {
                    Spacer()
                    Text(desk.trackClipboard ? "Copy something to begin." : "History paused").font(.callout)
                    if !desk.trackClipboard {Button("Resume history"){desk.trackClipboard=true}}
                }
            }.padding(12).frame(width:200,height:230,alignment:.leading).deckCardSurface(cornerRadius:18)
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:4) {
                    ForEach(["All","Text","Links","Images","Files"],id:\.self){ kind in
                        Button(kind){filter=kind}.buttonStyle(.plain).font(.caption.weight(.medium)).padding(.horizontal,7).padding(.vertical,5)
                            .background(filter==kind ? Color.white.opacity(0.17) : .clear,in:Capsule())
                            .accessibilityAddTraits(filter==kind ? .isSelected : [])
                    }
                    Spacer()
                    ShelfAction("magnifyingglass",label:"Search clipboard"){searching.toggle();if !searching {query=""}}
                    ShelfAction("trash",label:"Clear history"){confirmingClear=true}
                }
                if searching {TextField("Search clipboard",text:$query).textFieldStyle(.roundedBorder)}
                if filtered.isEmpty {
                    Text(desk.clipboard.isEmpty ? "Clipboard history is empty." : "No matching items.").font(.callout).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:7) {
                            ForEach(filtered){item in
                                Button {desk.restore(item)} label:{
                                    VStack(alignment:.leading,spacing:7) {
                                        HStack {
                                            Image(systemName:item.kind == "Links" ? "link" : item.icon)
                                            Spacer()
                                            Text(item.source).lineLimit(1)
                                            Text(item.date,style:.relative).lineLimit(1)
                                        }.font(.caption2).foregroundStyle(.secondary)
                                        Text(item.title).lineLimit(2).font(.callout)
                                    }.padding(9).frame(maxWidth:.infinity,minHeight:68,alignment:.topLeading)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).deckCardSurface(cornerRadius:12).help("Copy to clipboard")
                                .contextMenu {Button("Copy"){desk.restore(item)}; Button("Remove from history"){desk.removeClipboard(item)}}
                            }
                        }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).frame(height:230,alignment:.top)
        }.confirmationDialog("Clear clipboard history?",isPresented:$confirmingClear) {
            Button("Clear history",role:.destructive){desk.clearClipboard();query=""}
            Button("Cancel",role:.cancel){}
        }
    }
}

private struct ClipboardThumbnail: View {
    let item: ClipboardItem
    @State private var thumbnail: CGImage?
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(theme.accent.opacity(0.10))
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2).resizable().scaledToFit().padding(2)
            } else {
                Image(systemName: item.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.accent)
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
        .task(id: item.id) {
            guard let entry = item.entries.first, let bytes = entry[.png] ?? entry[.tiff] else { return }
            let preview = await Task.detached(priority: .utility) {
                guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil as CGImage? }
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                kCGImageSourceThumbnailMaxPixelSize: 72]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            if !Task.isCancelled { thumbnail = preview }
        }
    }
}

private struct ShelfAction: View {
    let icon: String
    let label: String
    let action: () -> Void

    init(_ icon: String, label: String, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 25, height: 25)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}
