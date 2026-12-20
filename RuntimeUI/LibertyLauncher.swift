// Liberty Mobile launcher, original layout and background.
// Integrates with the upstream runtime library rather than replacing its launch path.
import SwiftUI
import UIKit

private enum LibertyPreset: String, CaseIterable, Identifiable {
    case economy, balanced, performance, custom
    var id: String { rawValue }
    var name: String {
        switch self {
        case .economy: return "Économie"
        case .balanced: return "Équilibré"
        case .performance: return "Performance"
        case .custom: return "Personnalisé"
        }
    }
    var fps: Int {
        switch self {
        case .economy: return 30
        case .balanced: return 40
        case .performance: return 60
        case .custom: return 0
        }
    }
    var fpsMode: Int {
        switch self {
        case .economy: return 3
        case .balanced: return 4
        case .performance: return 1
        case .custom: return 4
        }
    }
    var resolution: String { self == .balanced ? "1280x720" : "960x540" }
    var image: String {
        switch self {
        case .economy: return "leaf"
        case .balanced: return "gauge.with.dots.needle.50percent"
        case .performance: return "bolt.fill"
        case .custom: return "slider.horizontal.3"
        }
    }
    var color: Color {
        switch self {
        case .economy: return Color(red: 0.55, green: 0.80, blue: 0.51)
        case .balanced: return Color(red: 0.39, green: 0.89, blue: 0.77)
        case .performance: return Color(red: 0.99, green: 0.66, blue: 0.39)
        case .custom: return Color(red: 0.68, green: 0.73, blue: 0.99)
        }
    }

}

private struct LibertyLauncher: View {
    let entry: LibraryEntry?
    let jitReady: Bool
    let busy: Bool
    let launch: (LibraryEntry, LibertyGameOptions) -> Void
    let add: () -> Void
    let enableJIT: () -> Void
    @AppStorage("liberty.performance.preset") private var presetName = LibertyPreset.balanced.rawValue
    @AppStorage(LibertyProfileStore.key) private var customData = Data()
    @ObservedObject private var jit = JITCoordinator.shared
    @State private var page: Page = .play
    @State private var category = "Affichage"
    private var gameKey: String { entry?.id.uuidString ?? "pending" }
    private var baseOptions: LibertyGameOptions { entry.map { LibertyGameOptions(entry: $0) } ?? LibertyGameOptions() }
    private var savedOptions: LibertyGameOptions? {
        let profiles = LibertyProfileStore.read(customData)
        return profiles[gameKey] ?? profiles["pending"]
    }
    private var activeOptions: LibertyGameOptions {
        if preset == .custom { return savedOptions ?? baseOptions }
        // Presets own their FPS and resolution; retain the stored engine options.
        var options = baseOptions
        options.fpsMode = preset.fpsMode
        options.resolution = preset.resolution
        if preset == .economy { options.pool = 512; options.aniso = 1 }
        return options
    }
    private func choose(_ profile: LibertyPreset) {
        if profile == .custom {
            if savedOptions == nil {
                customData = LibertyProfileStore.write(activeOptions, id: gameKey, data: customData)
            }
            page = .settings
        }
        presetName = profile.rawValue
    }
    private func binding<T: Equatable>(_ key: WritableKeyPath<LibertyGameOptions, T>) -> Binding<T> {
        Binding(get: { activeOptions[keyPath: key] }, set: { value in
            var edited = activeOptions
            guard edited[keyPath: key] != value else { return }
            edited[keyPath: key] = value
            customData = LibertyProfileStore.write(edited, id: gameKey, data: customData)
            presetName = LibertyPreset.custom.rawValue
        })
    }

    private enum Page: String, CaseIterable {
        case play = "Jouer", data = "Données", settings = "Réglages"
        var icon: String {
            switch self {
            case .play: return "gamecontroller"
            case .data: return "folder"
            case .settings: return "slider.horizontal.3"
            }
        }
    }
    private let ink = Color(red: 0.045, green: 0.075, blue: 0.10)
    private let accent = Color(red: 0.39, green: 0.89, blue: 0.77)
    private var preset: LibertyPreset { LibertyPreset(rawValue: presetName) ?? .balanced }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > 630 && geometry.size.width > geometry.size.height
            ZStack {
                ink.ignoresSafeArea()
                Image("LibertyHarbor")
                    .resizable().scaledToFill()
                    .frame(width: geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing,
                           height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom)
                    .clipped()
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                LinearGradient(colors: [ink.opacity(0.93), ink.opacity(0.48), ink.opacity(0.28)],
                               startPoint: .leading, endPoint: .trailing).ignoresSafeArea()
                VStack(spacing: 0) {
                    header(wide: wide)
                    if wide {
                        if page == .settings {
                            content(wide: true).frame(maxHeight: .infinity, alignment: .top)
                        } else {
                            Spacer(minLength: 6)
                            content(wide: true)
                            Spacer(minLength: 6)
                        }
                    } else {
                        ScrollView {
                            content(wide: false).padding(.vertical, 22)
                        }
                        .scrollIndicators(.hidden)
                    }
                    footer
                }
                .padding(.horizontal, wide ? 20 : 18)
                .padding(.top, 5)
                .padding(.bottom, 6)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .clipped()
            .statusBarHidden(wide)
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(Color.white)
    }

    @ViewBuilder private func header(wide: Bool) -> some View {
        if wide {
            HStack(spacing: 16) {
                brand
                Spacer(minLength: 8)
                tabs
            }
            .padding(.bottom, 8)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                brand
                tabs.frame(maxWidth: .infinity)
            }
            .padding(.bottom, 8)
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            Text("LM")
                .font(.system(size: 17, weight: .black, design: .monospaced))
                .foregroundStyle(ink)
                .frame(width: 42, height: 36)
                .background(accent, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("LIBERTY").font(.system(size: 17, weight: .black)).tracking(2)
                Text("MOBILE").font(.system(size: 10, weight: .semibold)).tracking(5)
                    .foregroundStyle(accent)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Page.allCases, id: \.self) { destination in
                Button {
                    page = destination
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: destination.icon).font(.system(size: 13, weight: .semibold))
                        Text(destination.rawValue).font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 12).frame(minHeight: 42)
                    .foregroundStyle(page == destination ? ink : Color.white.opacity(0.82))
                    .background(page == destination ? accent : Color.clear,
                                in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityAddTraits(page == destination ? .isSelected : [])
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(ink.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12), lineWidth: 1) }
    }

    @ViewBuilder private func content(wide: Bool) -> some View {
        switch page {
        case .play:
            if wide {
                HStack(alignment: .center, spacing: 22) {
                    gameIntro(wide: true).frame(maxWidth: 270, alignment: .leading)
                    profilePanel(wide: true).frame(maxWidth: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: 26) {
                    gameIntro(wide: false)
                    profilePanel(wide: false)
                }
            }
        case .data:
            dataPanel(wide: wide)
        case .settings:
            settingsPanel(wide: wide)
        }
    }

    private func gameIntro(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: wide ? 9 : 13) {
            HStack(spacing: 7) {
                Circle().fill(entry == nil ? Color.orange : accent).frame(width: 7, height: 7)
                Text(entry == nil ? "Fichiers du jeu requis" : "Jeu ajouté")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.86))
            }
            Text("GRAND THEFT\nAUTO IV")
                .font(.system(size: wide ? 37 : 46, weight: .black, design: .default))
                .tracking(-1.4)
                .lineSpacing(-1)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Grand Theft Auto IV")
            Text("Édition PC • Histoire originale")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.65))
            Button {
                if let entry { launch(entry, activeOptions) } else { page = .data }
            } label: {
                HStack {
                    Image(systemName: busy ? "hourglass" : (entry == nil ? "folder.badge.plus" : "play.fill"))
                    Text(busy ? "Démarrage…" : (entry == nil ? "Ajouter le jeu" : "JOUER"))
                        .font(.system(size: 17, weight: .heavy))
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(ink)
                .padding(.horizontal, 16).frame(minHeight: 49)
                .background(accent, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .opacity(busy ? 0.65 : 1)
            .padding(.top, 4)
            if entry != nil {
                Button { page = .settings } label: {
                    Label("Options du jeu", systemImage: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func profilePanel(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Profil de performance").font(.system(size: 16, weight: .bold))
                Spacer(minLength: 4)
                Text("Limites FPS").font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
            }
            if wide {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(LibertyPreset.allCases) { profile in profileCard(profile, compact: true) }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(LibertyPreset.allCases) { profile in profileCard(profile, compact: false) }
                }
            }
            Text("La fluidité réelle dépend du jeu et de la température.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.63))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func profileCard(_ profile: LibertyPreset, compact: Bool) -> some View {
        let chosen = profile == preset
        return Button {
            choose(profile)
        } label: {
            Group {
                if compact {
                    HStack(spacing: 9) {
                        Image(systemName: profile.image).font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(profile.color)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.name).font(.system(size: 13, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(profileResolution(profile)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
                            fpsLabel(profile)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(chosen ? profile.color : .white.opacity(0.5))
                    }
                    .padding(9).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: profile.image).font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(profile.color).frame(width: 36)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(profile.name).font(.system(size: 15, weight: .bold))
                            Text(profileResolution(profile))
                                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                        }
                        Spacer()
                        fpsLabel(profile)
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(chosen ? profile.color : .white.opacity(0.5))
                    }
                    .padding(15).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(
                LinearGradient(colors: [profile.color.opacity(chosen ? 0.21 : 0.08), ink.opacity(0.94)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 13)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(chosen ? profile.color : .white.opacity(0.15), lineWidth: chosen ? 1.6 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(profile.name), \(profileFPS(profile)), \(profileResolution(profile))")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func profileResolution(_ profile: LibertyPreset) -> String {
        (profile == .custom ? (savedOptions ?? activeOptions).resolution : profile.resolution).replacingOccurrences(of: "x", with: " × ")
    }
    private func profileFPS(_ profile: LibertyPreset) -> String {
        LibertyGameOptions.fpsText(profile == .custom ? (savedOptions ?? activeOptions).fpsMode : profile.fpsMode)
    }
    private func fpsLabel(_ profile: LibertyPreset) -> some View {
        Text(profileFPS(profile)).font(.system(size: 19, weight: .heavy, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }

    private func dataPanel(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Données du jeu").font(.system(size: 26, weight: .bold))
            HStack(spacing: 10) {
                Image(systemName: entry == nil ? "shippingbox" : "checkmark.circle.fill").foregroundStyle(accent)
                Text(entry == nil ? "Aucun GTA IV détecté" : "Exécutable sélectionné").font(.system(size: 16, weight: .semibold))
            }
            if let entry {
                Text(entry.relativePath).font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(2).textSelection(.enabled)
            } else {
                Text("Copie ton dossier GTA IV depuis Fichiers vers Liberty Mobile › wine › drive_c, puis sélectionne GTAIV.exe.")
                    .font(.system(size: 14)).foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                action("Choisir l’exécutable", icon: "folder", primary: true, action: add)
            }
            if entry != nil { action("Options du jeu", icon: "slider.horizontal.3", primary: false) { page = .settings } }
        }
        .padding(18).frame(maxWidth: 640, alignment: .leading)
        .background(ink.opacity(0.86), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13), lineWidth: 1) }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func settingsPanel(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Réglages").font(.system(size: 25, weight: .bold))
                Spacer()
                Label(preset.name, systemImage: preset.image).font(.system(size: 12, weight: .bold))
                    .foregroundStyle(preset.color)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(["Affichage", "Moteur", "Commandes", "JIT", "Diagnostics", "À propos"], id: \.self) { item in
                        Button { category = item } label: {
                            Text(item).font(.system(size: 13, weight: .semibold)).padding(10)
                                .foregroundStyle(category == item ? ink : .white)
                                .background(category == item ? accent : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain)
                    }
                }
            }.scrollIndicators(.hidden)
            if wide {
                ScrollView { settingsRows }.scrollIndicators(.hidden)
            } else {
                settingsRows
            }
        }
        .padding(14).frame(maxWidth: 720, alignment: .leading)
        .background(ink.opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13), lineWidth: 1) }
        .frame(maxWidth: .infinity)
    }
    private func choices<T: Hashable>(_ key: KeyPath<LibertyGameOptions,T>, _ values: [(T,String)]) -> [(T,String)] {
        let current = activeOptions[keyPath: key]
        return values.contains { $0.0 == current } ? values : values + [(current, String(describing: current))]
    }
    @ViewBuilder private var settingsRows: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch category {
            case "Moteur":
                LibertyChoice(title: "Cœurs CPU", value: binding(\.cpu), choices: choices(\.cpu, [(0,"Auto"),(2,"2"),(4,"4"),(6,"6"),(8,"8")]))
                LibertyChoice(title: "Mémoire vidéo (Mo)", value: binding(\.vram), choices: choices(\.vram, [(0,"Auto"),(512,"512"),(1024,"1024"),(2048,"2048"),(3072,"3072"),(4096,"4096")]))
                LibertyChoice(title: "Cache JIT (Mo)", value: binding(\.pool), choices: choices(\.pool, [(0,"Auto"),(256,"256"),(512,"512"),(640,"640"),(768,"768"),(1024,"1024"),(1152,"1152")]))
                LibertyChoice(title: "Direct3D 9", value: binding(\.d3d9), choices: choices(\.d3d9, [("","DXMT auto"),("native","DXMT natif")]))
                LibertyChoice(title: "Filtrage anisotrope", value: binding(\.aniso), choices: choices(\.aniso, [(0,"Auto"),(1,"1×"),(2,"2×"),(4,"4×"),(8,"8×")]))
                LibertyChoice(title: "Précision x87", value: binding(\.x87), choices: [("automatic","Auto"),("reduced","Réduite"),("full","Complète")])
                LibertyToggle(title: "AVX", value: binding(\.avx))
                LibertyToggle(title: "Wine VCRT", value: binding(\.wineVCRT))
                LibertyToggle(title: "Synchronisation rapide", value: binding(\.sync))
                LibertyToggle(title: "Démarrer les services Wine", value: binding(\.services))
                LibertyToggle(title: "Bureau virtuel", value: binding(\.desktop))
                Text("Arguments de lancement").font(.caption).foregroundStyle(LibertyTheme.muted)
                TextField("Arguments facultatifs", text: binding(\.arguments)).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                LibertyToggle(title: "Journal en jeu", value: binding(\.logs))
            case "Commandes":
                LibertyToggle(title: "Commandes tactiles", value: binding(\.touch))
                slider("Taille", value: binding(\.controlSize), range: 0.5...2)
                slider("Opacité", value: binding(\.opacity), range: 0.1...1)
                LibertyChoice(title: "Mode manette", value: binding(\.controller), choices: choices(\.controller, [("","Auto"),("dinput","XInput + DirectInput"),("keys","Clavier / souris")]))
            case "JIT":
                Label(jitReady ? "JIT prêt" : "JIT à activer", systemImage: "bolt.fill").font(.headline)
                action("Activer le JIT", icon: "bolt", primary: true, action: enableJIT)
                action("Configuration du JIT", icon: "gearshape", primary: false) { jit.showSetup = true }
            case "Diagnostics":
                LibertyDiagnosticsPanel()
            case "À propos":
                Text("Liberty Mobile 0.21").font(.headline)
                Text("Interface indépendante. Moteur de compatibilité : Madeira et ses contributeurs, FEX, Wine et DXMT. Les licences d’origine sont conservées.")
                    .font(.subheadline).foregroundStyle(LibertyTheme.muted)
                Link("Projet moteur et licences", destination: URL(string: "https://github.com/willfaust/Madeira")!).tint(accent)
            default:
                LibertyChoice(title: "Limite FPS", value: binding(\.fpsMode), choices: LibertyGameOptions.fpsChoices)
                LibertyChoice(title: "Résolution", value: binding(\.resolution), choices: choices(\.resolution, ["640x360","800x450","960x540","1024x576","1280x720","1600x900","1920x1080"].map { ($0, $0.replacingOccurrences(of: "x", with: " × ")) }))
                LibertyChoice(title: "Affichage", value: binding(\.display), choices: LibertyGameOptions.displayChoices)
                LibertyToggle(title: "Afficher les FPS", value: binding(\.hud))
            }
        }.padding(.bottom, 4)
    }
    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title); Spacer(); Text("\(Int(value.wrappedValue * 100)) %").monospacedDigit() }.font(.caption)
            Slider(value: value, in: range, step: 0.05).tint(accent)
        }.padding(10).background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
    }

    private func action(_ title: String, icon: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.8)
                .foregroundStyle(primary ? ink : Color.white)
                .padding(.horizontal, 12).frame(minHeight: 42)
                .background(primary ? accent : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Circle().fill(jitReady ? accent : Color.orange).frame(width: 7, height: 7)
            Text(jitReady ? "JIT prêt" : "JIT à activer").font(.system(size: 11, weight: .semibold))
            Spacer()
            Text("Metal · FEX · Wine").font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.64))
        }
        .padding(.top, 8)
        .foregroundStyle(.white.opacity(0.82))
    }
}

private struct LibertyDiagnosticsPanel: View {
    @State private var files: [URL] = []
    private func refresh() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("logs")
        files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { ["txt", "log", "csv"].contains($0.pathExtension.lowercased()) }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                return a == b ? $0.lastPathComponent > $1.lastPathComponent : a > b
            }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Journaux de sessions").font(.headline)
            Text("Les FPS réels et les temps d’image sont enregistrés automatiquement. Pour mesurer le GPU aussi, marque Vue ville ou Vue eau dans le menu en jeu. Après la partie, partage le CSV telemetry-022 et le journal du moteur correspondant.").font(.caption)
            Button("Actualiser", systemImage: "arrow.clockwise") { refresh() }.buttonStyle(.bordered)
            if files.isEmpty { Text("Aucun journal trouvé.").font(.caption) }
            ForEach(files, id: \.self) { url in
                ShareLink(item: url) {
                    Label(url.lastPathComponent, systemImage: "square.and.arrow.up").font(.caption).lineLimit(2)
                }.buttonStyle(.bordered)
            }
        }.onAppear { refresh() }
    }
}
