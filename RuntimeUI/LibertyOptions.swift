// Liberty Mobile's independent game options and persistent custom profiles.
// Engine API names remain unchanged for compatibility with the pinned runtime.
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LibertyGameOptions: Codable, Equatable {
    var resolution = "1280x720"
    var fpsMode = 4
    var display = "fit"
    var hud = false
    var touch = false
    var opacity = 0.7
    var controlSize = 1.0
    var cpu = 0
    var aniso = 0
    var x87 = "automatic"
    var vram = 0
    var pool = 0
    var d3d9 = ""
    var avx = false
    var wineVCRT = false
    var services = false
    var arguments = ""
    var desktop = false
    var controller = ""
    var sync = true
    var logs = false

    init() {
        hud = UserDefaults.standard.bool(forKey: "liberty.performance.hud")
    }
    init(entry: LibraryEntry) {
        resolution = entry.resolution
        fpsMode = entry.fpsMode
        display = entry.displayMode.rawValue
        hud = entry.performance
        touch = entry.touchControls
        opacity = entry.controlOpacity ?? 0.7
        controlSize = entry.controlSize ?? 1
        cpu = entry.cpuCount ?? 0
        aniso = entry.anisotropyLimit ?? 0
        x87 = entry.x87Precision.rawValue
        let values = GameProfile(windowsPath: entry.windowsPath).values
        vram = Int(values["vram-mb"] ?? "") ?? 0
        pool = Int(values["pool"] ?? "") ?? 0
        d3d9 = values["d3d9"] ?? ""
        avx = LibraryPrefs.avx(entry.windowsPath) || entry.avx == true
        wineVCRT = LibraryPrefs.wineVCRT(entry.windowsPath)
        services = entry.startServices == true
        arguments = entry.arguments
        desktop = entry.launchMode == "desktop"
        controller = entry.controllerMode ?? ""
        sync = entry.fastSync != false
        logs = entry.liveLogs
    }

    static func fpsText(_ mode: Int) -> String {
        switch mode {
        case 3: return "30 FPS"
        case 4: return "40 FPS"
        case 1: return "60 FPS"
        case 0: return "Écran max."
        case 2: return "Sans limite"
        default: return "60 FPS"
        }
    }
    static var fpsChoices: [(Int, String)] {
        [(3,"30 FPS"), (4,"40 FPS"), (1,"60 FPS"), (0,"Écran max."), (2,"Sans limite")]
    }
    static let displayChoices = [("fit","Ajuster"), ("fill","Remplir"), ("aspect","Ratio d’origine"), ("stretch","Étirer")]

    func applying(to original: LibraryEntry) -> LibraryEntry {
        var entry = original
        entry.resolution = resolution
        entry.fpsMode = fpsMode
        entry.display = display
        entry.performance = hud
        entry.touchControls = touch
        entry.controlOpacity = opacity
        entry.controlSize = controlSize
        entry.cpuCount = cpu == 0 ? nil : cpu
        entry.anisotropyLimit = aniso == 0 ? nil : aniso
        entry.x87Precision = LibraryEntry.X87Precision(rawValue: x87) ?? .automatic
        entry.avx = nil // The runtime's per-game LibraryPrefs switch is authoritative.
        entry.startServices = services ? true : nil
        entry.arguments = arguments
        entry.launchMode = desktop ? "desktop" : nil
        entry.controllerMode = controller.isEmpty ? nil : controller
        entry.fastSync = sync
        entry.liveLogs = logs
        return entry
    }

    // Update just the managed keys; preserve all existing comments and unrelated overrides.
    static func setKey(_ key: String, value: String?, in text: String) -> String {
        var lines = text.components(separatedBy: .newlines).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("#"), let eq = trimmed.firstIndex(of: "=") else { return true }
            return trimmed[..<eq].trimmingCharacters(in: .whitespaces) != key
        }
        while lines.last == "" { lines.removeLast() }
        if let value { lines.append("\(key) = \(value)") }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }
    func writeEngine(for entry: LibraryEntry) throws {
        let profile = GameProfile(windowsPath: entry.windowsPath)
        let old = profile.text
        var next = Self.setKey("vram-mb", value: vram == 0 ? nil : String(vram), in: old)
        next = Self.setKey("pool", value: pool == 0 ? nil : String(pool), in: next)
        next = Self.setKey("d3d9", value: d3d9.isEmpty ? nil : d3d9, in: next)
        if next != old {
            guard let url = profile.url else { throw CocoaError(.fileWriteUnknown) }
            try next.write(to: url, atomically: true, encoding: .utf8)
        }
        LibraryPrefs.setAVX(avx, for: entry.windowsPath)
        LibraryPrefs.setWineVCRT(wineVCRT, for: entry.windowsPath)
    }
}

enum LibertyProfileStore {
    static let key = "liberty.custom.profiles.v2"
    static let presetKey = "liberty.performance.preset"
    static func read(_ data: Data) -> [String: LibertyGameOptions] {
        (try? JSONDecoder().decode([String: LibertyGameOptions].self, from: data)) ?? [:]
    }
    static func write(_ options: LibertyGameOptions, id: String, data: Data) -> Data {
        var profiles = read(data)
        profiles[id] = options
        return (try? JSONEncoder().encode(profiles)) ?? data
    }
    // A manual performance change in the running game selects Custom as well.
    // Only copy the changed live fields, retaining the rest of the active launch profile.
    static func recordSession(_ model: LibraryModel, controls: TouchControlsModel) {
        guard let id = model.current, let entry = model.entries.first(where: { $0.id == id }) else { return }
        var options = LibertyGameOptions(entry: entry)
        options.fpsMode = model.fpsMode
        options.hud = model.performance
        options.touch = controls.visible
        options.opacity = model.opacity
        options.controlSize = controls.sizeScale
        options.display = model.displayMode.rawValue
        options.controller = model.controllerMode ?? ""
        options.logs = model.liveLogs
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: key) ?? Data()
        defaults.set(write(options, id: id.uuidString, data: data), forKey: key)
        defaults.set("custom", forKey: presetKey)
        model.saveCurrentProfile()
    }
}

// A new view only: the old library screen, its game-detail sheets and onboarding
// are not part of this navigation path. The backend still owns validation/JIT/run.
struct LibertyRootView: View {
    @ObservedObject private var model = LibraryModel.shared
    @ObservedObject private var jitState = LibraryJITState.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("liberty.selected.game.v1") private var selectedID = ""
    @State private var browser = false
    var play: (LibraryEntry) -> Void
    var enableJIT: () -> Void

    private var candidates: [LibraryEntry] {
        model.entries.filter { entry in
            guard entry.desktop != true, entry.usesLaunchOptions else { return false }
            let name = URL(fileURLWithPath: entry.launchRelativePath).lastPathComponent.lowercased()
            return (name == "gtaiv.exe" || name == "launchgtaiv.exe")
                && (try? LibraryModel.executable(entry.launchRelativePath)) != nil
        }.sorted {
            let a = URL(fileURLWithPath: $0.launchRelativePath).lastPathComponent.lowercased()
            let b = URL(fileURLWithPath: $1.launchRelativePath).lastPathComponent.lowercased()
            if a != b { return a == "gtaiv.exe" }
            return ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast)
        }
    }
    private var game: LibraryEntry? {
        candidates.first { $0.id.uuidString == selectedID } ?? candidates.first
    }
    private func add() {
        do {
            try FileManager.default.createDirectory(at: LibraryModel.drive.appendingPathComponent("Games", isDirectory: true),
                                                     withIntermediateDirectories: true)
            browser = true
        } catch { model.error = error.localizedDescription }
    }
    private func select(_ entry: LibraryEntry) {
        if let existing = model.entries.first(where: { $0.relativePath.caseInsensitiveCompare(entry.relativePath) == .orderedSame }) {
            selectedID = existing.id.uuidString
        } else {
            var item = entry
            item.title = "Grand Theft Auto IV"
            model.save(item)
            guard model.error == nil else { return }
            selectedID = item.id.uuidString
        }
        browser = false
    }
    private func launch(_ entry: LibraryEntry, _ options: LibertyGameOptions) {
        guard model.startingJIT == nil, model.preparing == nil, model.current == nil else { return }
        let profile = options.applying(to: entry)
        do {
            try profile.validate()
            try options.writeEngine(for: profile)
            model.save(profile)
            guard model.error == nil else { return }
            play(profile)
        } catch { model.error = error.localizedDescription }
    }
    var body: some View {
        LibertyLauncher(entry: game, jitReady: jitState.enabled,
                        busy: model.startingJIT != nil || model.preparing != nil || model.current != nil,
                        launch: launch, add: add, enableJIT: enableJIT)
            .sheet(isPresented: $browser) { LibertyExecutableBrowser(select: select) }
            .alert("Liberty Mobile", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                if jit.connectionProblem != nil {
                    Button("Réessayer le JIT") { model.error = nil; enableJIT() }
                    Button("Configuration JIT") { model.error = nil; jit.showSetup = true }
                }
                Button("OK", role: .cancel) { model.error = nil }
            } message: { Text(libertyMessage(model.error ?? "")) }
            .onAppear {
                EndedSessionSurface.install()
                EndedSessionSurface.hide(reason: "liberty-home")
                try? FileManager.default.createDirectory(at: LibraryModel.drive.appendingPathComponent("Games", isDirectory: true),
                                                         withIntermediateDirectories: true)
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshFlag() } }
    }
}

// Only presentation messages are rebranded. Paths, preferences and protocol names
// deliberately retain their original identifiers so existing files remain usable.
func libertyMessage(_ message: String) -> String {
    message.replacingOccurrences(of: "Madeira", with: "Liberty Mobile")
}

private struct LibertyExecutableBrowser: View {
    struct Item: Identifiable {
        var url: URL
        var directory: Bool
        var id: String { url.path }
    }
    let select: (LibraryEntry) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var folder = LibraryModel.drive
    @State private var rows: [Item] = []
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Données du jeu", systemImage: "folder.fill").font(.title2.bold())
                Spacer()
                Button("Fermer") { dismiss() }.buttonStyle(.bordered)
            }
            HStack {
                if folder.standardizedFileURL != LibraryModel.drive.standardizedFileURL {
                    Button { folder = folder.deletingLastPathComponent(); reload() } label: {
                        Image(systemName: "arrow.left").frame(width: 44, height: 42)
                    }.buttonStyle(.bordered)
                }
                Text(folder.path.replacingOccurrences(of: LibraryModel.drive.path, with: "C:"))
                    .font(.system(size: 13, design: .monospaced)).lineLimit(2).foregroundStyle(.secondary)
                Spacer()
                Button { reload() } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 42) }
                    .buttonStyle(.bordered)
            }
            if let error { Text(libertyMessage(error)).foregroundStyle(.orange) }
            if rows.isEmpty {
                Text("Copie les fichiers de GTA IV dans Fichiers › Sur mon iPhone › Liberty Mobile › wine › drive_c › Games, puis actualise cette page.")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(rows) { item in
                        Button {
                            if item.directory { folder = item.url; reload() }
                            else {
                                do { select(try LibraryModel.inspect(item.url)) }
                                catch { self.error = error.localizedDescription }
                            }
                        } label: {
                            HStack {
                                Image(systemName: item.directory ? "folder" : "gamecontroller.fill").foregroundStyle(LibertyTheme.accent)
                                Text(item.url.lastPathComponent).font(.subheadline.weight(.medium))
                                Spacer()
                                Image(systemName: item.directory ? "chevron.right" : "plus.circle").foregroundStyle(.secondary)
                            }.padding(13).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LibertyTheme.ink.ignoresSafeArea())
        .foregroundStyle(.white).preferredColorScheme(.dark).tint(LibertyTheme.accent)
        .onAppear { reload() }
    }
    private func reload() {
        error = nil
        do {
            rows = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
                .compactMap { url in
                    guard LibraryModel.relativeToDrive(url) != nil else { return nil }
                    let directory = (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    let name = url.lastPathComponent.lowercased()
                    guard directory || name == "gtaiv.exe" || name == "launchgtaiv.exe" else { return nil }
                    return Item(url: url, directory: directory)
                }.sorted {
                    if $0.directory != $1.directory { return $0.directory }
                    return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
                }
        } catch { rows = []; self.error = error.localizedDescription }
    }
}

enum LibertyTheme {
    static let ink = Color(red: 0.045, green: 0.075, blue: 0.10)
    static let accent = Color(red: 0.39, green: 0.89, blue: 0.77)
    static let muted = Color.white.opacity(0.65)
}

struct LibertyChoice<T: Hashable>: View {
    var title: String
    @Binding var value: T
    var choices: [(T, String)]
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer(minLength: 8)
            Picker(title, selection: $value) {
                ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                    Text(choice.1).tag(choice.0)
                }
            }
            .labelsHidden().pickerStyle(.menu).tint(LibertyTheme.accent)
        }
        .padding(.horizontal, 12).frame(minHeight: 42)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
    }
}

struct LibertyToggle: View {
    var title: String
    @Binding var value: Bool
    var body: some View {
        Toggle(title, isOn: $value).font(.system(size: 14, weight: .medium))
            .tint(LibertyTheme.accent).padding(.horizontal, 12).frame(minHeight: 44)
            .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
    }
}
