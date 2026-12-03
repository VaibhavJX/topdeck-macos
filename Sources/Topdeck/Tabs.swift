import SwiftUI

final class NotchTabs: ObservableObject {
    private static let key = "notchTabOrder"
    private static let initial: [Page] = [.today, .chat, .dictations, .clipboard, .prompter]
    private let defaults: UserDefaults

    @Published private(set) var visible: [Page] {
        didSet { defaults.set(visible.map(\.rawValue), forKey: Self.key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let stored = defaults.stringArray(forKey: Self.key) else {
            visible = Self.initial
            return
        }
        if stored == ["Home","Media","Files","Voice","Agents"] && !defaults.bool(forKey:"tabs.videoLayoutMigrated") {
            visible=Self.initial
            defaults.set(visible.map(\.rawValue),forKey:Self.key)
            defaults.set(true,forKey:"tabs.videoLayoutMigrated")
            return
        }
        var pages: [Page] = [.today]
        for name in stored {
            if let page = Page(rawValue: name), page != .settings, !pages.contains(page) {
                pages.append(page)
            }
        }
        visible = pages
    }

    var available: [Page] {
        Page.allCases.filter { $0 != .settings && !visible.contains($0) }
    }

    func add(_ page: Page) {
        guard visible.count < 9, available.contains(page) else { return }
        visible.append(page)
    }

    func remove(_ page: Page) {
        guard page != .today else { return }
        visible.removeAll { $0 == page }
    }

    func move(_ page: Page, by offset: Int) {
        guard let index = visible.firstIndex(of: page), index > 0,
              offset == -1 || offset == 1 else { return }
        let destination = index + offset
        guard destination > 0, destination < visible.count else { return }
        visible.swapAt(index, destination)
    }
}

struct TabSettings: View {
    @ObservedObject var tabs: NotchTabs

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Notch tabs").font(.headline)
            ForEach(tabs.visible) { page in
                HStack(spacing: 8) {
                    Label(page.rawValue, systemImage: page.icon)
                    Spacer()
                    if page != .today {
                        icon("arrow.up", "Move \(page.rawValue) earlier") { tabs.move(page, by: -1) }
                            .disabled(tabs.visible.dropFirst().first == page)
                        icon("arrow.down", "Move \(page.rawValue) later") { tabs.move(page, by: 1) }
                            .disabled(tabs.visible.last == page)
                        icon("minus.circle", "Remove \(page.rawValue) from bar") { tabs.remove(page) }
                    }
                }.frame(minHeight: 23)
            }
            if !tabs.available.isEmpty {
                Menu {
                    ForEach(tabs.available) { page in
                        Button { tabs.add(page) } label: { Label(page.rawValue, systemImage: page.icon) }
                    }
                } label: {
                    Label("Add a tab", systemImage: "plus")
                }
                .fixedSize()
            }
        }
    }

    private func icon(_ symbol: String, _ description: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 22, height: 20)
        }
        .buttonStyle(.borderless)
        .help(description)
        .accessibilityLabel(description)
    }
}
