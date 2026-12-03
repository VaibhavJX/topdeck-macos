import AppKit
import ApplicationServices
import SwiftUI

enum DictationShortcutMode: String, CaseIterable {
    case hold
    case toggle
}

struct DictationField {
    let element: AXUIElement
    let pid: pid_t
    let selection: CFTypeRef?

    static func capture() -> DictationField? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              let focused = focusedField(in: pid),
              (attribute(kAXSubroleAttribute, on: focused) as? String) != (kAXSecureTextFieldSubrole as String)
        else { return nil }
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(focused, kAXSelectedTextAttribute as CFString, &settable) == .success,
              settable.boolValue else { return nil }
        return DictationField(element: focused, pid: pid, selection: attribute(kAXSelectedTextRangeAttribute, on: focused))
    }

    func insert(_ text: String) -> Bool {
        guard !text.isEmpty, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let current = Self.focusedField(in: pid), CFEqual(current, element) else { return false }
        if let selection {
            guard let currentSelection = Self.attribute(kAXSelectedTextRangeAttribute, on: current),
                  CFEqual(selection, currentSelection) else { return false }
        }
        return AXUIElementSetAttributeValue(current, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }

    private static func focusedField(in pid: pid_t) -> AXUIElement? {
        guard let value = attribute(kAXFocusedUIElementAttribute, on: AXUIElementCreateApplication(pid)),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func attribute(_ name: String, on element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
}

struct DictationPreferences: View {
    @ObservedObject var dictation: Dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Dictation shortcut (⌃⌥D)", selection: $dictation.shortcutMode) {
                Text("Hold to speak").tag(DictationShortcutMode.hold)
                Text("Press to toggle").tag(DictationShortcutMode.toggle)
            }
            .disabled(dictation.recording || dictation.preparing)
            Toggle("Insert shortcut dictation in the focused field", isOn: $dictation.insertInField)
            if dictation.insertInField {
                Text("If the field changes or does not support insertion, your transcript stays in Voice.")
                    .font(.caption).foregroundStyle(.secondary)
                if !AXIsProcessTrusted() {
                    Button("Open Accessibility Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
    }
}
