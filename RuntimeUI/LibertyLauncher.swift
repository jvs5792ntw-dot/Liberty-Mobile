// Liberty Mobile launcher, original layout and background.
// Integrates with the upstream runtime library rather than replacing its launch path.
import SwiftUI
import UIKit

private enum LibertyPreset: String, CaseIterable, Identifiable {
    case economy, balanced, performance
    var id: String { rawValue }
    var name: String {
        switch self {
        case .economy: return "Économie"
        case .balanced: return "Équilibré"
        case .performance: return "Performance"
        }
    }
    var fps: Int {
        switch self {
        case .economy: return 30
        case .balanced: return 40
        case .performance: return 60
        }
    }
    var fpsMode: Int {
        switch self {
        case .economy: return 3
        case .balanced: return 4
        case .performance: return 1
        }
    }
    var resolution: String { self == .balanced ? "1280x720" : "960x540" }
    var image: String {
        switch self {
        case .economy: return "leaf"
        case .balanced: return "gauge.with.dots.needle.50percent"
        case .performance: return "bolt.fill"
        }
    }
    var color: Color {
        switch self {
        case .economy: return Color(red: 0.55, green: 0.80, blue: 0.51)
        case .balanced: return Color(red: 0.39, green: 0.89, blue: 0.77)
        case .performance: return Color(red: 0.99, green: 0.66, blue: 0.39)
        }
    }
    func configure(_ entry: LibraryEntry, hud: Bool) -> LibraryEntry {
        var copy = entry
        copy.resolution = resolution
        copy.fpsMode = fpsMode
        copy.performance = hud
        return copy
    }
}

private struct LibertyLauncher: View {
    let entry: LibraryEntry?
    let jitReady: Bool
    let busy: Bool
    let launch: (LibraryEntry) -> Void
    let add: () -> Void
    let details: (LibraryEntry) -> Void
    let openLibrary: () -> Void
    let openSettings: () -> Void
    let enableJIT: () -> Void
    @AppStorage("liberty.performance.preset") private var presetName = LibertyPreset.balanced.rawValue
    @AppStorage("liberty.performance.hud") private var showHUD = false
    @State private var page: Page = .play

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
                        Spacer(minLength: 12)
                        content(wide: true)
                        Spacer(minLength: 10)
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
            .frame(width: geometry.size.width, height: geometry.size.height)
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
                if let entry { launch(preset.configure(entry, hud: showHUD)) } else { page = .data }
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
            if let entry {
                Button { details(entry) } label: {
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
                HStack(spacing: 8) {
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
            presetName = profile.rawValue
        } label: {
            Group {
                if compact {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Image(systemName: profile.image).font(.system(size: 19, weight: .semibold))
                            Spacer(minLength: 2)
                            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14))
                        }
                        .foregroundStyle(chosen ? profile.color : .white.opacity(0.65))
                        Spacer(minLength: 0)
                        fpsLabel(profile)
                        Text(profile.name).font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.72)
                        Text(profile.resolution.replacingOccurrences(of: "x", with: " × "))
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.63)).lineLimit(1)
                    }
                    .padding(12).frame(maxWidth: .infinity, minHeight: 128, maxHeight: 156, alignment: .leading)
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: profile.image).font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(profile.color).frame(width: 36)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(profile.name).font(.system(size: 15, weight: .bold))
                            Text(profile.resolution.replacingOccurrences(of: "x", with: " × "))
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
        .accessibilityLabel("\(profile.name), limite \(profile.fps) images par seconde, \(profile.resolution)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func fpsLabel(_ profile: LibertyPreset) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(String(profile.fps)).font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
            Text("FPS").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.65))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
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
                action("Bibliothèque", icon: "square.grid.2x2", primary: false, action: openLibrary)
            }
            if let entry { action("Options et sauvegardes", icon: "slider.horizontal.3", primary: false) { details(entry) } }
        }
        .padding(18).frame(maxWidth: 640, alignment: .leading)
        .background(ink.opacity(0.86), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13), lineWidth: 1) }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func settingsPanel(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Réglages").font(.system(size: 26, weight: .bold))
            HStack {
                Image(systemName: "bolt.fill").foregroundStyle(jitReady ? accent : .orange)
                Text(jitReady ? "JIT prêt" : "JIT non prêt").font(.system(size: 15, weight: .medium))
                Spacer()
                if !jitReady { action("Activer", icon: "bolt", primary: true, action: enableJIT) }
            }
            Toggle("Afficher les FPS en jeu", isOn: $showHUD).tint(accent)
                .font(.system(size: 15, weight: .medium))
            action("Réglages avancés du moteur", icon: "gearshape", primary: false, action: openSettings)
        }
        .padding(18).frame(maxWidth: 640, alignment: .leading)
        .background(ink.opacity(0.86), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13), lineWidth: 1) }
        .frame(maxWidth: .infinity, alignment: .leading)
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
