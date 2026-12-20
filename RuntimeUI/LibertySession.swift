// Liberty's own session and JIT surfaces; no legacy menu navigation.
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import os

struct LibertyJITSetupView: View {
    @ObservedObject private var coordinator = JITCoordinator.shared
    @ObservedObject private var pairing = OnDevicePairing.shared
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var importError: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Configuration JIT", systemImage: "bolt.fill").font(.title2.bold())
                Spacer()
                Button("Fermer") { coordinator.showSetup = false; dismiss() }.buttonStyle(.bordered)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    LibertyChoice(title: "Méthode", value: $coordinator.method,
                        choices: [(JITMethod.automatic,"Auto"),(.stikDebug,"StikDebug"),(.builtIn,"Intégré")])
                    Label(StikJITHelper.isAvailable ? "StikDebug détecté" : "StikDebug non détecté", systemImage: "app.badge.checkmark")
                        .font(.subheadline)
                    Button("Ouvrir LocalDevVPN") { LocalDevVPN.open() }.buttonStyle(.bordered)
                    if coordinator.method != .stikDebug {
                        Text(coordinator.pairingImported ? "Appairage enregistré" : "Appairage requis").font(.headline)
                        if OnDevicePairing.isSupported {
                            Button("Appairer cet iPhone") { pairing.start() }.buttonStyle(.bordered).disabled(pairing.active)
                            pairingDetails
                        }
                        Button("Importer le fichier d’appairage") { importing = true }.buttonStyle(.bordered)
                        Button("Vérifier la configuration") { coordinator.prepareBuiltIn() }
                            .buttonStyle(.bordered).disabled(coordinator.busy || !coordinator.pairingImported)
                    }
                    if coordinator.method == .stikDebug && !StikJITHelper.isAvailable {
                        Link("Installer StikDebug", destination: URL(string: "https://github.com/StikDebug/StikDebug/releases/latest")!)
                    }
                    Button("Activer le JIT") { coordinator.enable { _ in } }
                        .buttonStyle(.borderedProminent).disabled(coordinator.busy || (coordinator.method == .builtIn && !coordinator.pairingImported))
                    if coordinator.busy { ProgressView().tint(LibertyTheme.accent) }
                    if let status = coordinator.status { Text(libertyMessage(status)).font(.subheadline) }
                    if let error = coordinator.error { Text(libertyMessage(error)).foregroundStyle(.orange).font(.subheadline) }
                    if let importError { Text(importError).foregroundStyle(.orange).font(.subheadline) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LibertyTheme.ink.ignoresSafeArea()).foregroundStyle(.white)
        .tint(LibertyTheme.accent).preferredColorScheme(.dark)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .data]) { result in
            switch result {
            case .success(let url): coordinator.importPairingFile(url)
            case .failure(let error): importError = libertyMessage(error.localizedDescription)
            }
        }
        .onAppear { coordinator.refreshPairingStatus() }
    }
    @ViewBuilder private var pairingDetails: some View {
        switch pairing.phase {
        case .idle: EmptyView()
        case .waiting: Text("Réglages iOS › Confidentialité et sécurité › Mode développeur › Appairer avec \(OnDevicePairing.hostName). Laisse le Wi-Fi activé.")
        case .pin(let pin): Text("Code : \(pin)").font(.title2.monospacedDigit())
        case .paired(let name): Label("Appairé : \(name)", systemImage: "checkmark.circle")
        case .failed(let message): Text(libertyMessage(message)).foregroundStyle(.orange)
        }
        if pairing.active {
            Button("Annuler l’appairage", role: .cancel) { pairing.cancel() }
        }
    }
}

// Session diagnostics use the same native counters as the performance overlay.
final class LibertyTelemetry: ObservableObject {
    @Published private(set) var marker = "libre"
    @Published private(set) var status = "En attente"
    private static var meterOwner: UUID?
    static var measuringGPU: Bool { meterOwner != nil }
    private let owner = UUID()
    private var url: URL?
    private var started = 0.0
    private var lastTime = 0.0
    private var lastFrames: UInt64 = 0
    private var lastBusy = 0.0
    private var lastBuffers: UInt64 = 0
    private var lastMarker = ""
    private var lastPlayable = false
    private var cpu = CPUMeter()
    private var launchOptions: LibertyGameOptions?

    private func csv(_ fields: [String]) -> String {
        fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",") + "\n"
    }
    private func decimal(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "" }
        return String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), arguments: [value])
    }
    func start(_ model: LibraryModel) {
        guard url == nil else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("logs")
        let target = dir.appendingPathComponent("telemetry-022-\(Int(Date().timeIntervalSince1970))-\(owner.uuidString.prefix(8)).csv")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let header = "timestamp,elapsed_s,sample_s,marker,comparison_valid,foreground,loading,menu,shown_frames,fps,present_mean_ms,present_p95_ms,present_max_ms,since_last_present_ms,cpu_total_pct,cpu_top_thread_pct,gpu_busy_est_pct,gpu_ms_per_shown_frame,gpu_completed_buffers,thermal,available_memory_bytes,requested_fps_mode,applied_fps_mode,eco,resolution,requested_vram_mb,requested_jit_pool_mb,d3d9_profile,cpu_profile,anisotropy_profile\n"
            try Data(header.utf8).write(to: target, options: .atomic)
            url = target
            status = "Enregistrement automatique"
        } catch {
            status = "Impossible de créer le journal"
            return
        }
        if let id = model.current, let entry = model.entries.first(where: { $0.id == id }) {
            launchOptions = LibertyGameOptions(entry: entry)
        }
        started = ProcessInfo.processInfo.systemUptime
        lastTime = started
        lastFrames = madeira_shown_frame_count()
        cpu = CPUMeter()
        _ = cpu.sample()
        lastMarker = ""
        lastPlayable = false
        marker = "libre"
    }
    func mark(_ value: String) {
        guard url != nil else { return }
        marker = value
        if Self.meterOwner != owner {
            Self.meterOwner = owner
            madeira_gpu_meter_enable(1)
        }
        lastBusy = madeira_gpu_meter_busy_seconds()
        lastBuffers = madeira_gpu_meter_cmdbufs()
        lastPlayable = false
    }
    func stop() {
        if Self.meterOwner == owner {
            Self.meterOwner = nil
            madeira_gpu_meter_enable(0)
        }
        url = nil
        lastPlayable = false
    }
    func sample(_ model: LibraryModel, date: Date) {
        guard let url else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastTime
        guard dt > 0 else { return }
        let count = madeira_shown_frame_count()
        let frames = count >= lastFrames ? count - lastFrames : 0
        let foreground = UIApplication.shared.applicationState == .active
        let playable = foreground && !model.startingScreen && !model.menu
        let valid = playable && lastPlayable && lastMarker == marker && count >= lastFrames
        let window = FrameTimes.read(windowMs: UInt32(min(10, max(0.1, dt)) * 1000), max: 1400)
        let times = window.intervals.filter { $0 > 0 && $0.isFinite }.sorted()
        let mean = times.isEmpty ? nil : times.reduce(0, +) / Double(times.count)
        let p95 = times.isEmpty ? nil : times[min(times.count - 1, Int(ceil(Double(times.count) * 0.95)) - 1)]
        let load = cpu.sample()
        var gpuBusy: Double?
        var gpuFrame: Double?
        var completed: UInt64?
        if Self.meterOwner == owner {
            let busy = madeira_gpu_meter_busy_seconds()
            let buffers = madeira_gpu_meter_cmdbufs()
            if buffers >= lastBuffers, busy >= lastBusy {
                let delta = buffers - lastBuffers
                completed = delta
                if delta > 0 {
                    let used = busy - lastBusy
                    gpuBusy = min(100, used / dt * 100)
                    if frames > 0 { gpuFrame = used * 1000 / Double(frames) }
                }
            }
            lastBusy = busy
            lastBuffers = buffers
        }
        let options = launchOptions
        var fields = [decimal(date.timeIntervalSince1970), decimal(now - started), decimal(dt), marker,
            valid ? "1" : "0", foreground ? "1" : "0", model.startingScreen ? "1" : "0", model.menu ? "1" : "0",
            String(frames), decimal(Double(frames) / dt), decimal(mean), decimal(p95),
            decimal(times.last), decimal(window.sinceLast), decimal(load?.total), decimal(load?.top),
            decimal(gpuBusy), decimal(gpuFrame), completed.map { String($0) } ?? ""]
        fields += [String(ProcessInfo.processInfo.thermalState.rawValue), String(os_proc_available_memory()),
            String(model.fpsMode), String(madeira_get_vsync_locked()), String(madeira_get_eco()),
            options?.resolution ?? "", options.map { String($0.vram) } ?? "",
            options.map { String($0.pool) } ?? "", options?.d3d9 ?? "",
            options.map { String($0.cpu) } ?? "", options.map { String($0.aniso) } ?? ""]
        do {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(csv(fields).utf8))
        } catch {
            status = "Erreur d’écriture du journal"
            stop()
        }
        lastTime = now
        lastFrames = count
        lastMarker = marker
        lastPlayable = playable
    }
}

struct LibertySessionHUD: View {
    @ObservedObject private var model = LibraryModel.shared
    @ObservedObject private var controls = TouchControlsModel.shared
    @State private var forceConfirm = false
    @StateObject private var telemetry = LibertyTelemetry()
    private let diagnosticTick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private func record() { LibertyProfileStore.recordSession(model, controls: controls) }
    private func change<T: Equatable>(_ getter: @escaping () -> T, _ setter: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: getter, set: { value in
            guard getter() != value else { return }
            setter(value)
            record()
        })
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if model.startingScreen {
                    loading
                } else {
                    if model.performance { LibraryFloatingItem(isMenu: false, viewport: geo.size, insets: geo.safeAreaInsets) }
                    if model.liveLogs {
                        LibraryLiveLogs().frame(maxWidth: 550, maxHeight: 140)
                            .padding(.top, LibraryHUD.topInset(geo) + 60).padding(.horizontal, 12).allowsHitTesting(false)
                    }
                    if !model.sessionMessage.isEmpty {
                        Text(libertyMessage(model.sessionMessage)).font(.caption).padding(10)
                            .background(LibertyTheme.ink, in: Capsule()).frame(maxWidth: .infinity)
                            .padding(.top, LibraryHUD.topInset(geo) + 12).allowsHitTesting(false)
                    }
                    LibraryFloatingItem(isMenu: true, viewport: geo.size, insets: geo.safeAreaInsets)
                }
                if model.menu {
                    Color.black.opacity(0.65).ignoresSafeArea().onTapGesture { model.menu = false }
                    sessionMenu
                        .frame(width: min(520, max(220, geo.size.width - 72)),
                               height: min(620, max(180, geo.size.height - geo.safeAreaInsets.top - geo.safeAreaInsets.bottom - 20)))
                        .background(LibertyTheme.ink, in: RoundedRectangle(cornerRadius: 20))
                        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(LibertyTheme.accent.opacity(0.4)) }
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
        .foregroundStyle(.white).preferredColorScheme(.dark).ignoresSafeArea()
        .onAppear {
            model.saveCurrentProfile()
            telemetry.start(model)
        }
        .onDisappear { telemetry.stop() }
        .onReceive(diagnosticTick) { date in
            telemetry.sample(model, date: date)
        }
        .onChange(of: model.menu) { _, open in
            LibraryController.shared.configure(enabled: model.enabled, ownsInput: open)
            if !open { model.saveCurrentProfile() }
        }
        .onReceive(LibraryController.shared.commands) { command in
            if command == "menu" { if model.menu { model.menu = false } else { model.showMenu() } }
            else if command == "back", model.menu { model.menu = false }
        }
        .alert("Fermer Liberty Mobile ?", isPresented: $forceConfirm) {
            Button("Forcer la fermeture", role: .destructive) { exit(0) }
            Button("Annuler", role: .cancel) {}
        } message: { Text("La progression non sauvegardée peut être perdue.") }
    }
    private var loading: some View {
        ZStack {
            LibertyTheme.ink.ignoresSafeArea()
            Image("LibertyHarbor").resizable().scaledToFill().overlay(.black.opacity(0.72))
                .ignoresSafeArea().accessibilityHidden(true)
            VStack(spacing: 10) {
                Text("LIBERTY MOBILE").font(.caption.bold()).tracking(3).foregroundStyle(LibertyTheme.accent)
                Text("GRAND THEFT AUTO IV").font(.title2.bold())
                ProgressView().tint(LibertyTheme.accent)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Démarrage du jeu · \(max(0, Int(context.date.timeIntervalSince(model.startingSince)))) s")
                        .font(.subheadline.monospacedDigit())
                }
                HStack {
                    Button(model.launchLogs ? "Masquer le journal" : "Afficher le journal") { model.toggleLaunchLogs() }
                        .buttonStyle(.bordered)
                    if model.launchSlow { Button("Afficher le jeu") { model.showGameView() }.buttonStyle(.borderedProminent) }
                }
                if model.launchLogs { LibraryLiveLogs().frame(maxWidth: 550, maxHeight: 138) }
            }.padding(16)
        }.clipped().tint(LibertyTheme.accent)
    }
    private var sessionMenu: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LIBERTY MOBILE").font(.caption.bold()).tracking(2).foregroundStyle(LibertyTheme.accent)
                    Text("Menu en jeu").font(.title2.bold())
                }
                Spacer()
                Button("Reprendre") { model.menu = false }.buttonStyle(.borderedProminent)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    LibertyChoice(title: "Limite FPS", value: change({ model.fpsMode }, { model.setFPS($0) }), choices: LibertyGameOptions.fpsChoices)
                    LibertyChoice(title: "Affichage", value: change({ model.displayMode.rawValue }, { model.displayMode = DisplayMode(rawValue: $0) ?? .fit }), choices: LibertyGameOptions.displayChoices)
                    LibertyToggle(title: "Afficher les FPS", value: change({ model.performance }, { model.performance = $0 }))
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Test de performances").font(.subheadline.bold())
                        Text("Repère : \(telemetry.marker) · \(telemetry.status)")
                            .font(.caption).foregroundStyle(LibertyTheme.muted)
                        HStack {
                            Button("Vue ville") { telemetry.mark("ville"); model.menu = false }
                                .buttonStyle(.bordered)
                            Button("Vue eau") { telemetry.mark("eau"); model.menu = false }
                                .buttonStyle(.bordered)
                            Button("Autre") { telemetry.mark("autre"); model.menu = false }
                                .buttonStyle(.bordered)
                        }
                    }
                    LibertyToggle(title: "Commandes tactiles", value: change({ controls.visible }, { controls.visible = $0 }))
                    if controls.visible && ControlPresetsModel.enabled {
                        layoutPicker
                    }
                    Text("Taille des commandes").font(.caption).foregroundStyle(LibertyTheme.muted)
                    Slider(value: change({ controls.sizeScale }, { controls.sizeScale = $0 }), in: 0.5...2)
                    Text("Opacité").font(.caption).foregroundStyle(LibertyTheme.muted)
                    Slider(value: change({ model.opacity }, { model.opacity = $0 }), in: 0.15...1)
                    Button("Clavier", systemImage: "keyboard") { model.menu = false; LibraryKeyboard.show() }.buttonStyle(.bordered)
                    Button("Quitter le jeu", systemImage: "rectangle.portrait.and.arrow.right") { model.requestQuit() }.buttonStyle(.bordered)
                    if model.forceCloseOffered {
                        Button("Forcer la fermeture", role: .destructive) { forceConfirm = true }.buttonStyle(.bordered)
                    }
                }
            }.scrollIndicators(.hidden)
        }.padding(15).tint(LibertyTheme.accent)
    }
    private var layoutPicker: some View {
        let presets = ControlPresetsModel.shared.store.all
        return LibertyChoice(title: "Disposition", value: change({ controls.layoutID ?? "" }, { id in
            if !id.isEmpty { ControlPresetsModel.shared.load(id, screen: ControlPresetsModel.currentScreen()) }
        }), choices: [("","Actuelle")] + presets.map { ($0.id, $0.name) })
    }
}
