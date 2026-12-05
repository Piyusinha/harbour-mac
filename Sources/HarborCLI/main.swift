// harbor: the Harbor extension developer CLI (product `harbor-cli`; install it as `harbor`).
//
//   harbor new <script|web|native> <name>   scaffold an extension folder from a template
//   harbor validate <folder>                check manifest.json like Harbor does
//   harbor run-script <folder> [--tap]      run a script extension once and show what Harbor would draw
//   harbor install <folder>                 copy into ~/Library/Application Support/Harbor/Extensions
//   harbor reload <id|folder|--all>         ask the running Harbor to reload (developer mode)
//   harbor dev <folder>                     validate + install + reload on every change
//
// Depends on HarborCore only and builds on Linux too (reload is macOS-only).
// Inspired by Raycast's `ray develop` (MIT) and SwiftBar's plug-in workflow (MIT); independent code.
import Foundation
#if canImport(Glibc)
import Glibc
#endif
import HarborCore

/// Harbor version used for `minHarborVersion` checks (keep in step with HarborApp's Info.plist).
let defaultHarborVersion = SemanticVersion(0, 1, 0)

struct CLIError: Error, CustomStringConvertible {
    var description: String
    var exitCode: Int32 = 1
    init(_ description: String, exitCode: Int32 = 1) { self.description = description; self.exitCode = exitCode }
}

// MARK: - Output

var useColor: Bool = isatty(STDOUT_FILENO) != 0 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
func paint(_ s: String, _ code: String) -> String { useColor ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s }
func say(_ s: String = "") { print(s) }
func warn(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

let usage = """
harbor — build Harbor extensions

USAGE
  harbor new <script|web|native> <name> [--id com.you.name] [--dir PARENT] [--harbor-repo PATH]
  harbor validate <folder>
  harbor run-script <folder> [--kind KIND] [--size S|M|L] [--tone light|dark|glass|colorful]
                             [--set key=value]... [--tap [--item N]] [--drop FILE...] [--json]
  harbor install <folder> [--no-reload]
  harbor reload <id | folder | --all>
  harbor dev <folder> [--interval SECONDS]

OPTIONS
  --extensions-dir DIR   Extensions folder (default: ~/Library/Application Support/Harbor/Extensions,
                         or $HARBOR_EXTENSIONS_DIR)
  --harbor-version X.Y.Z Harbor version to validate against (default \(defaultHarborVersion))
  -h, --help             this help

Docs: Docs/EXTENSIONS.md ("Quick start").
"""

// MARK: - Arguments

struct Arguments {
    var positional: [String] = []
    var options: [String: [String]] = [:]
    var flags: Set<String> = []

    /// Options that take a value; everything else starting with `--` is a flag.
    static let valued: Set<String> = ["--id", "--dir", "--harbor-repo", "--kind", "--size", "--tone", "--set", "--item",
                                      "--extensions-dir", "--harbor-version", "--interval", "--support-dir"]

    init(_ args: [String]) throws {
        var i = 0
        var dropping = false
        while i < args.count {
            let a = args[i]
            if a == "--drop" { dropping = true; flags.insert(a); i += 1; continue }
            if a.hasPrefix("--") || a == "-h" {
                dropping = false
                if let eq = a.firstIndex(of: "="), Self.valued.contains(String(a[..<eq])) {
                    options[String(a[..<eq]), default: []].append(String(a[a.index(after: eq)...]))
                } else if Self.valued.contains(a) {
                    guard i + 1 < args.count else { throw CLIError("\(a) needs a value", exitCode: 64) }
                    options[a, default: []].append(args[i + 1]); i += 1
                } else {
                    flags.insert(a)
                }
            } else if dropping {
                options["--drop", default: []].append(a)
            } else {
                positional.append(a)
            }
            i += 1
        }
    }

    func value(_ name: String) -> String? { options[name]?.last }
    func has(_ flag: String) -> Bool { flags.contains(flag) }
}

// MARK: - Shared helpers

func harborVersion(_ args: Arguments) throws -> SemanticVersion {
    guard let raw = args.value("--harbor-version") else { return defaultHarborVersion }
    guard let v = SemanticVersion(raw) else { throw CLIError("--harbor-version: '\(raw)' isn't a version like 1.2.0", exitCode: 64) }
    return v
}

func extensionsDirectory(_ args: Arguments) -> URL {
    if let dir = args.value("--extensions-dir") ?? ProcessInfo.processInfo.environment["HARBOR_EXTENSIONS_DIR"], !dir.isEmpty {
        return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
    }
    return JSONFileSettingsStore.defaultDirectory().appendingPathComponent("Extensions", isDirectory: true)
}

func folderURL(_ path: String) -> URL {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
}

func requireFolder(_ args: Arguments, _ command: String) throws -> URL {
    guard let path = args.positional.first else { throw CLIError("usage: harbor \(command) <folder>", exitCode: 64) }
    let url = folderURL(path)
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
        throw CLIError("\(path) is not a folder")
    }
    return url
}

func printIssues(_ issues: [ManifestIssue]) {
    for i in issues {
        let tag = i.severity == .error ? paint("error", "31;1") : paint("warning", "33;1")
        say("  \(tag) \(i.field): \(i.message)")
    }
}

/// Inspects a folder like Harbor's scanner; prints problems. Returns the manifest if loadable.
@discardableResult
func inspect(_ folder: URL, version: SemanticVersion, quiet: Bool = false) -> (ExtensionManifest?, Bool) {
    let found = ExtensionScanner(validator: ManifestValidator(hostVersion: version)).inspect(folder: folder)
    if let err = found.loadError {
        say("\(paint("✗", "31;1")) \(folder.lastPathComponent): \(err)")
        return (nil, false)
    }
    guard let m = found.manifest else { return (nil, false) }
    let errors = found.issues.filter { $0.severity == .error }
    if !quiet || !found.issues.isEmpty {
        let mark = errors.isEmpty ? paint("✓", "32;1") : paint("✗", "31;1")
        say("\(mark) \(m.name) (\(m.id) \(m.version), \(m.runtime.rawValue))")
        printIssues(found.issues)
    }
    return (m, errors.isEmpty)
}

// MARK: - Commands

func cmdNew(_ args: Arguments) throws -> Int32 {
    guard args.positional.count >= 2, let template = ExtensionScaffold.Template(rawValue: args.positional[0]) else {
        throw CLIError("usage: harbor new <script|web|native> <name>", exitCode: 64)
    }
    let name = args.positional.dropFirst().joined(separator: " ")
    let parent = folderURL(args.value("--dir") ?? FileManager.default.currentDirectoryPath)
    let folder = parent.appendingPathComponent(ExtensionScaffold.slug(name), isDirectory: true)
    let id = args.value("--id") ?? ExtensionScaffold.defaultID(for: name)
    let repo = args.value("--harbor-repo").map { folderURL($0).path } ?? "../harbour-mac"
    let files = ExtensionScaffold.files(template: template, name: name, id: id, harborRepository: repo)
    try ExtensionScaffold.write(files, to: folder)
    say("Created \(paint(folder.path, "1"))")
    for f in files { say("  \(f.path)") }
    let rel = folder.lastPathComponent
    say("")
    say("Next:")
    switch template {
    case .script:
        say("  harbor run-script \(rel)          # see what Harbor would draw")
        say("  harbor run-script \(rel) --tap    # try the tap hook")
    case .web:
        say("  open \(rel)/index.html            # the page works in a browser too (window.harbor is missing there)")
    case .native:
        say("  (cd \(rel) && ./build.sh /path/to/harbor-repo)")
    }
    say("  harbor dev \(rel)                 # install, then reinstall + reload on every save")
    let (_, ok) = inspect(folder, version: try harborVersion(args), quiet: true)
    return ok || template == .native ? 0 : 1
}

func cmdValidate(_ args: Arguments) throws -> Int32 {
    let folder = try requireFolder(args, "validate")
    let (m, ok) = inspect(folder, version: try harborVersion(args))
    guard let m else { return 1 }
    if ok {
        say("  \(m.widgets.count) widget(s), \(m.dockItems.count) dock item(s), permissions: "
            + (m.permissions.isEmpty ? "none" : m.permissions.map(\.key).joined(separator: ", ")))
        if let a = m.actions, !a.isEmpty {
            say("  actions: " + [a.onTap.map { "onTap \(hookText($0))" }, a.onDrop.map { "onDrop \(hookText($0))" }].compactMap { $0 }.joined(separator: ", "))
        }
    }
    return ok ? 0 : 1
}

func hookText(_ hook: ExtensionActionHook) -> String {
    switch hook {
    case .command(let c): return "→ \(c)"
    case .handled: return "(handled in code)"
    }
}

func cmdInstall(_ args: Arguments) throws -> Int32 {
    let folder = try requireFolder(args, "install")
    let version = try harborVersion(args)
    let (manifest, warnings): (ExtensionManifest, [ManifestIssue])
    do {
        (manifest, warnings) = try ExtensionFolderInstaller.check(folder: folder, validator: ManifestValidator(hostVersion: version))
    } catch {
        inspect(folder, version: version)
        throw CLIError("not installed")
    }
    printIssues(warnings)
    let dir = extensionsDirectory(args)
    let destination = try ExtensionFolderInstaller.destination(for: manifest, in: dir)
    try ExtensionFolderInstaller.copy(folder, to: destination, extensionsDirectory: dir)
    say("\(paint("✓", "32;1")) Installed \(manifest.name) \(manifest.version) → \(destination.path)")
    if !args.has("--no-reload") { postReload(.extensionID(manifest.id), quietIfUnsupported: true) }
    return 0
}

/// Returns false when distributed notifications aren't available (not macOS).
@discardableResult
func postReload(_ request: ExtensionReloadRequest, quietIfUnsupported: Bool = false) -> Bool {
    #if os(macOS)
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name(ExtensionReloadRequest.notificationName), object: request.object, userInfo: nil, deliverImmediately: true)
    say("Asked Harbor to reload \(request == .all ? "all extensions" : request.object) "
        + "(honoured while Settings › Extensions › developer mode is on; a new folder is also picked up by it)")
    return true
    #else
    if !quietIfUnsupported { warn("harbor reload needs macOS: it notifies the running Harbor app") }
    return false
    #endif
}

func cmdReload(_ args: Arguments) throws -> Int32 {
    let request: ExtensionReloadRequest
    if args.has("--all") {
        request = .all
    } else if let target = args.positional.first {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: folderURL(target).path, isDirectory: &isDir), isDir.boolValue {
            guard let m = inspect(folderURL(target), version: try harborVersion(args), quiet: true).0 else { return 1 }
            request = .extensionID(m.id)
        } else {
            guard let r = ExtensionReloadRequest(object: target) else { throw CLIError("'\(target)' isn't an extension id or folder", exitCode: 64) }
            request = r
        }
    } else {
        throw CLIError("usage: harbor reload <id | folder | --all>", exitCode: 64)
    }
    return postReload(request) ? 0 : 2
}

// MARK: run-script

struct ScriptRun {
    let folder: URL
    let manifest: ExtensionManifest
    let kind: String
    let environment: [String: String]

    func run(_ script: URL, arguments: [String] = [], extra: [String: String] = [:]) throws -> ScriptRunner.Output {
        try ScriptRunner.runSync(script: script, arguments: arguments, workingDirectory: folder,
                                 environment: environment.merging(extra) { _, new in new })
    }
}

func parseSetting(_ raw: String) -> JSONValue {
    switch raw.lowercased() {
    case "true": return .bool(true)
    case "false": return .bool(false)
    default: return Double(raw).map(JSONValue.number) ?? .string(raw)
    }
}

func cmdRunScript(_ args: Arguments) throws -> Int32 {
    let folder = try requireFolder(args, "run-script")
    let version = try harborVersion(args)
    let (found, ok) = inspect(folder, version: version, quiet: true)
    guard let m = found, ok else { return 1 }
    guard m.runtime == .script else { throw CLIError("\(m.id) is a \(m.runtime.rawValue) extension; run-script runs script extensions") }
    guard let script = ExtensionPaths.entryURL(folder: folder, entry: m.entry) else { throw CLIError("entry '\(m.entry ?? "")' not found") }

    let kind = args.value("--kind") ?? m.widgets.first?.kind ?? m.dockItems.first?.kind ?? "main"
    guard let size = WidgetSize(rawValue: (args.value("--size") ?? m.widget(kind: kind)?.defaultSize.rawValue ?? "S").uppercased()) else {
        throw CLIError("--size must be S, M or L", exitCode: 64)
    }
    guard let tone = WidgetTone(rawValue: args.value("--tone") ?? "dark"), tone != .automatic else {
        throw CLIError("--tone must be light, dark, glass or colorful", exitCode: 64)
    }
    var settings: [String: JSONValue] = [:]
    for pair in args.options["--set"] ?? [] {
        guard let eq = pair.firstIndex(of: "=") else { throw CLIError("--set wants key=value, got '\(pair)'", exitCode: 64) }
        settings[String(pair[..<eq])] = parseSetting(String(pair[pair.index(after: eq)...]))
    }
    let support = args.value("--support-dir").map(folderURL)
        ?? FileManager.default.temporaryDirectory.appendingPathComponent("harbor-dev/" + ExtensionPaths.safeFolderName(for: m.id), isDirectory: true)
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    let env = ExtensionPolicy.scriptEnvironment(manifest: m, size: size, tone: tone, kind: kind,
                                                configuration: ExtensionPolicy.resolvedConfiguration(manifest: m, settings: settings, instance: [:]),
                                                supportDirectory: support.path, hostVersion: version, base: ProcessInfo.processInfo.environment)
    let runner = ScriptRun(folder: folder, manifest: m, kind: kind, environment: env)
    let json = args.has("--json")
    if !json { say(paint("HARBOR_SIZE=\(size.rawValue) HARBOR_TONE=\(tone.rawValue) HARBOR_WIDGET_KIND=\(kind) HARBOR_SUPPORT_DIR=\(support.path)", "2")) }

    var output = try render(runner, script, label: "widget", json: json)
    if args.has("--tap") || args.has("--drop") {
        let invocation: ScriptInvocation?
        if args.has("--drop") {
            let paths = (args.options["--drop"] ?? []).map { folderURL($0).path }
            guard !paths.isEmpty else { throw CLIError("--drop needs at least one file", exitCode: 64) }
            invocation = ScriptInteraction.drop(paths: paths, actions: m.actions)
            if invocation == nil { throw CLIError("manifest.json has no \"actions\": {\"onDrop\": \"…\"} command") }
        } else {
            let item = args.value("--item").flatMap(Int.init)
            switch ScriptInteraction.tap(output: output, itemIndex: item, actions: m.actions) {
            case .openURL(let url):
                say("tap → would open \(url)")
                invocation = nil
            case .run(let inv):
                invocation = inv
            case .none:
                say("tap → nothing to do (no href/bash= in the output, no \"actions\": {\"onTap\": …} in manifest.json)")
                invocation = nil
            }
        }
        if let inv = invocation {
            guard let url = inv.executableURL(folder: folder) else { throw CLIError("'\(inv.program)' is outside the extension folder") }
            say(paint("\(inv.event.rawValue) → \(([inv.program] + inv.arguments).map(shellQuoted).joined(separator: " "))", "1"))
            let out = try runner.run(url, arguments: inv.arguments, extra: inv.environment)
            printStreams(out)
            if out.exitStatus != 0 { say(paint("  exited with code \(out.exitStatus)", "31")) }
            if inv.refreshAfter { output = try render(runner, script, label: "widget (after \(inv.event.rawValue))", json: json) }
        }
    }
    _ = output
    return 0
}

/// For display only: how the arguments would look typed in a shell.
func shellQuoted(_ s: String) -> String {
    let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./=:,+@%")
    return !s.isEmpty && s.allSatisfy({ safe.contains($0) }) ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func printStreams(_ out: ScriptRunner.Output) {
    let err = String(decoding: out.stderr, as: UTF8.self).trimmingCharacters(in: .newlines)
    if !err.isEmpty { for line in err.split(separator: "\n", omittingEmptySubsequences: false) { say(paint("  stderr: ", "33") + line) } }
    if out.truncated { say(paint("  output passed the \(ScriptRunner.maxOutputBytes / 1024) KB limit; Harbor stops the script and cuts it", "33")) }
}

func render(_ runner: ScriptRun, _ script: URL, label: String, json: Bool) throws -> ScriptWidgetOutput? {
    let started = Date()
    let out: ScriptRunner.Output
    do { out = try runner.run(script) } catch {
        throw CLIError((error as? LocalizedError)?.errorDescription ?? "\(error)")
    }
    let ms = Int(Date().timeIntervalSince(started) * 1000)
    if !json { say(paint("\(label) (\(ms) ms)", "1")) }
    printStreams(out)
    do {
        let parsed = try ScriptOutputParser.parse(out.stdout)
        if json {
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            say(String(decoding: try enc.encode(parsed), as: UTF8.self))
        } else {
            printOutput(parsed)
        }
        return parsed
    } catch ScriptOutputError.emptyOutput {
        say(paint("  (no output: Harbor shows \(out.exitStatus == 0 ? "the empty state" : "an error"))", "33"))
    } catch {
        say(paint("  can't parse the output: \(error)", "31"))
    }
    return nil
}

func printOutput(_ o: ScriptWidgetOutput) {
    func line(_ k: String, _ v: String?) { if let v, !v.isEmpty { say("  \(k.padding(toLength: 9, withPad: " ", startingAt: 0)) \(v)") } }
    if let e = o.error { line("error", e) }
    if let e = o.empty { line("empty", e) }
    line("title", o.title)
    line("value", o.value)
    line("subtitle", o.subtitle)
    line("symbol", o.symbol)
    line("color", o.color?.hexString)
    line("progress", o.progress.map { "\(Int(($0 * 100).rounded())) %" })
    line("badge", o.badge)
    line("href", o.href)
    line("on tap", o.action.map(actionText))
    for (i, item) in o.items.enumerated() {
        var parts = [item.title]
        if let v = item.value { parts.append("= \(v)") }
        if let h = item.href { parts.append("href \(h)") }
        if let a = item.action { parts.append("tap \(actionText(a))") }
        line(i == 0 ? "items" : "", "[\(i)] " + parts.joined(separator: "  "))
    }
    for s in o.statuses { line("status", "\(s.bundleID): \(s.status.map { "\($0.text) (\($0.tone.rawValue))" } ?? "cleared")") }
    if o.isEmpty && o.error == nil && o.empty == nil { say(paint("  (nothing to draw: Harbor shows \"No output\")", "33")) }
}

func actionText(_ a: ScriptOutputAction) -> String {
    "runs " + ([a.program] + a.arguments).map(shellQuoted).joined(separator: " ") + (a.refresh ? " (then refreshes)" : "")
}

// MARK: dev (watch + install + reload)

func snapshot(_ folder: URL) -> [String: String] {
    var out: [String: String] = [:]
    guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                                 options: [.skipsHiddenFiles]) else { return out }
    for case let url as URL in e {
        if url.lastPathComponent == ".build" { e.skipDescendants(); continue }
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        out[url.path] = "\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)/\(v?.fileSize ?? -1)"
        if out.count > 5_000 { break }
    }
    return out
}

func cmdDev(_ args: Arguments) throws -> Int32 {
    let folder = try requireFolder(args, "dev")
    let interval = max(0.2, args.value("--interval").flatMap(Double.init) ?? 0.5)
    let version = try harborVersion(args)
    var installArgs = args
    installArgs.positional = [folder.path]
    installArgs.flags.insert("--no-reload")

    func cycle() {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        say(paint("[\(stamp)]", "2"))
        let (m, ok) = inspect(folder, version: version, quiet: true)
        guard let m, ok else { say("  not installed: fix the errors above"); return }
        do {
            _ = try cmdInstall(installArgs)
            postReload(.extensionID(m.id), quietIfUnsupported: true)
            if m.runtime == .native { say(paint("  native bundles load once: restart Harbor after rebuilding", "33")) }
        } catch {
            say(paint("  \(error)", "31"))
        }
    }

    say("Watching \(folder.path) (Ctrl-C to stop). Turn on developer mode in Settings › Extensions.")
    cycle()
    var last = snapshot(folder)
    while true {
        Thread.sleep(forTimeInterval: interval)
        let now = snapshot(folder)
        if now != last {
            // Let an editor finish writing (several files, atomic saves) before reacting.
            Thread.sleep(forTimeInterval: 0.3)
            last = snapshot(folder)
            cycle()
        }
    }
}

// MARK: - Main

func main() -> Int32 {
    setvbuf(stdout, nil, _IOLBF, 0)   // `harbor dev` runs until Ctrl-C: show lines as they come
    let raw = Array(CommandLine.arguments.dropFirst())
    guard let command = raw.first, command != "-h", command != "--help", command != "help" else { say(usage); return raw.isEmpty ? 64 : 0 }
    if command == "--version" || command == "version" { say("harbor-cli for Harbor \(defaultHarborVersion)"); return 0 }
    do {
        let args = try Arguments(Array(raw.dropFirst()))
        if args.has("--help") || args.has("-h") { say(usage); return 0 }
        if args.has("--no-color") { useColor = false }
        switch command {
        case "new": return try cmdNew(args)
        case "validate": return try cmdValidate(args)
        case "install": return try cmdInstall(args)
        case "reload": return try cmdReload(args)
        case "run-script", "run": return try cmdRunScript(args)
        case "dev": return try cmdDev(args)
        default:
            warn("harbor: unknown command '\(command)'\n")
            warn(usage)
            return 64
        }
    } catch let e as CLIError {
        warn("harbor: \(e.description)")
        return e.exitCode
    } catch {
        warn("harbor: \((error as? LocalizedError)?.errorDescription ?? "\(error)")")
        return 1
    }
}

exit(main())
