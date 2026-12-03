import AppKit

let arguments = CommandLine.arguments
if arguments.count == 3, arguments[1] == "--topdeck-agent-hook" {
    let provider = arguments[2] == "codex" ? AgentProvider.codex.rawValue : AgentProvider.claude.rawValue
    let input = FileHandle.standardInput.readDataToEndOfFile()
    if let output = AgentBridge().processHook(provider: provider, payload: input) {
        FileHandle.standardOutput.write(output)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
} else if arguments.contains("--self-test") {
    do { try MainActor.assumeIsolated { try runSelfTest() } }
    catch {
        FileHandle.standardError.write(Data("FAIL \(error.localizedDescription)\n".utf8))
        exit(EXIT_FAILURE)
    }
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let controller = Topdeck()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        app.run()
    }
}
