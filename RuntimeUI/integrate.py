#!/usr/bin/env python3
"""Apply the independent Liberty launcher to the pinned runtime source checkout."""
from pathlib import Path
import json
import shutil
import sys

assets = Path(__file__).resolve().parent
runtime = Path(sys.argv[1]).resolve()
app = runtime / "app" / "Madeira"
library = app / "Library.swift"
content = app / "ContentView.swift"

# Keep all the runtime launch, game details, signing, JIT and error paths.
# Appending keeps private LibrarySheets accessible without editing the Xcode source list.
source = library.read_text()
marker = "struct LibraryView: View {"
assert source.count(marker) == 1
start = source.index(marker)
before, body = source[:start], source[start:]
old = "    @State private var tab = 0\n"
assert body.count(old) == 1
body = body.replace(old, old + "    @State private var libertyAdvanced = false\n", 1)
needle = "    var body: some View {\n        // The system tab bar:"
assert body.count(needle) == 1
replacement = '''    private var libertyGame: LibraryEntry? {
        model.entries
            .filter { entry in
                guard entry.desktop != true, entry.usesLaunchOptions else { return false }
                let name = URL(fileURLWithPath: entry.launchRelativePath).lastPathComponent.lowercased()
                guard name == "gtaiv.exe" || name == "launchgtaiv.exe" else { return false }
                return (try? LibraryModel.executable(entry.launchRelativePath)) != nil
            }
            .sorted {
                let first = URL(fileURLWithPath: $0.launchRelativePath).lastPathComponent.lowercased()
                let second = URL(fileURLWithPath: $1.launchRelativePath).lastPathComponent.lowercased()
                if first != second { return first == "gtaiv.exe" }
                return ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast)
            }.first
    }
    private func libertyAdd() {
        do {
            try FileManager.default.createDirectory(
                at: LibraryModel.drive.appendingPathComponent("Games", isDirectory: true),
                withIntermediateDirectories: true)
            browser = true
        } catch {
            model.error = error.localizedDescription
        }
    }
    var body: some View {
        Group {
            if libertyAdvanced {
                advancedBody
                    .toolbar(.visible, for: .navigationBar)
            } else {
                libertyHome
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
    }
    private var libertyHome: some View {
        LibertyLauncher(
            entry: libertyGame, jitReady: jitState.enabled,
            busy: model.startingJIT != nil || model.preparing != nil || model.current != nil,
            launch: { profile in
                guard model.startingJIT == nil, model.preparing == nil, model.current == nil else { return }
                model.save(profile)
                guard model.error == nil else { return }
                play(profile)
            },
            add: libertyAdd, details: { selected = $0 },
            openLibrary: { tab = 0; libertyAdvanced = true },
            openSettings: { tab = 1; libertyAdvanced = true },
            enableJIT: enableJIT
        )
        .modifier(LibrarySheets(model: model, browser: $browser, selected: $selected, play: play, jit: jit))
        .alert(jitProblem == nil ? "Liberty Mobile" : L("Couldn't Enable JIT"),
               isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            if let jitProblem { jitConnectionActions(jitProblem, retry: enableJIT) { model.error = nil } }
            Button("OK", role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
        .modifier(SigningRefreshOffer())
        .modifier(GameSetupInboxPresenter())
        .fullScreenCover(isPresented: $onboarding.presented) { OnboardingView() }
        .onAppear {
            EndedSessionSurface.install(); EndedSessionSurface.hide(reason: "liberty-home")
            // Create the import destination, without touching the runtime prefix stamp.
            try? FileManager.default.createDirectory(
                at: LibraryModel.drive.appendingPathComponent("Games", isDirectory: true),
                withIntermediateDirectories: true)
            onboarding.presentIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshFlag() } }
    }
    private var advancedBody: some View {
        // The system tab bar:'''
body = body.replace(needle, replacement, 1)

toolbar = '''        .toolbar {
            LibraryLargeTitle()
            if tab == 0 { libraryToolbar } else { settingsToolbar }
        }'''
assert body.count(toolbar) == 1
body = body.replace(toolbar, '''        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { libertyAdvanced = false } label: {
                    Label("Accueil Liberty", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                }
            }
            LibraryLargeTitle()
            if tab == 0 { libraryToolbar } else { settingsToolbar }
        }''', 1)
source = before + body
# Only visible branding, not runtime configuration names or upstream attributions.
source = source.replace('static let title = "Madeira"', 'static let title = "Liberty"')
source = source.replace("Copy files into Madeira/wine/drive_c using Files.", "Copy files into Liberty Mobile/wine/drive_c using Files.")
source = source.replace("Restart Madeira to start another game: swipe Madeira away in the app switcher, then open it again.", "Restart Liberty Mobile to start another game: swipe it away in the app switcher, then open it again.")
library.write_text(source + "\n\n" + (assets / "LibertyLauncher.swift").read_text())
c = content.read_text()
assert c.count('.navigationTitle("Madeira")') == 1
c = c.replace('.navigationTitle("Madeira")', '.navigationTitle("Liberty Mobile")')
c = c.replace('.alert("Restart Madeira",', '.alert("Restart Liberty Mobile",')
c = c.replace('Button("Close Madeira")', 'Button("Close Liberty Mobile")')
content.write_text(c)

# Migrate the previous diagnostic/advanced frontend preference once. Later
# explicit changes in the advanced settings still work as the user intended.
entrypoint = app / "MadeiraApp.swift"
initial = entrypoint.read_text()
needle = "    init() {\n"
assert initial.count(needle) == 1
initial = initial.replace(needle, needle + """        if !UserDefaults.standard.bool(forKey: "liberty.launcher.migrated.v1") {
            UserDefaults.standard.set("new", forKey: "madeiraFrontend")
            UserDefaults.standard.set(true, forKey: "liberty.launcher.migrated.v1")
        }
""", 1)
entrypoint.write_text(initial)

asset_set = app / "Assets.xcassets" / "LibertyHarbor.imageset"
asset_set.mkdir(exist_ok=True)
shutil.copyfile(assets / "Harbor.jpg", asset_set / "Harbor.jpg")
(asset_set / "Contents.json").write_text(json.dumps({
    "images": [{"filename": "Harbor.jpg", "idiom": "universal"}],
    "info": {"author": "xcode", "version": 1}
}, indent=2) + "\n")

project = runtime / "app" / "Madeira.xcodeproj" / "project.pbxproj"
p = project.read_text()
assert p.count("MARKETING_VERSION = 0.2.0;") == 4
assert p.count("CURRENT_PROJECT_VERSION = 5;") == 4
p = p.replace("MARKETING_VERSION = 0.2.0;", "MARKETING_VERSION = 0.19.0;")
p = p.replace("CURRENT_PROJECT_VERSION = 5;", "CURRENT_PROJECT_VERSION = 19;")
project.write_text(p)
