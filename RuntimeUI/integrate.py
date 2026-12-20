#!/usr/bin/env python3
"""Mount Liberty's original interface on the pinned compatibility runtime."""
from pathlib import Path
import json
import shutil
import sys

assets = Path(__file__).resolve().parent
runtime = Path(sys.argv[1]).resolve()
app = runtime / "app" / "Madeira"
library = app / "Library.swift"
content = app / "ContentView.swift"

def once(source, old, new):
    assert source.count(old) == 1, f"Unexpected pinned source: {old[:100]}"
    return source.replace(old, new, 1)

source = library.read_text()
source = once(source, "let allowed = FrontendChoice.startup.useNew", "let allowed = true // Liberty is the only frontend.")
# Preserve the native floating control hit rectangles and backend, replace the
# actual HUD body so that its old loading screens and menus cannot be opened.
start = source.index("struct LibraryHUD: View {")
a = source.index("    var body: some View {", start)
b = source.index("    /// Landscape: the cover large on the left", a)
source = source[:a] + "    var body: some View { LibertySessionHUD() }\n" + source[b:]
# The new session menu owns these live preferences, including the log visibility.
source = once(source, 'if MadeiraConfig.flag("MADEIRA_SESSION_TOOLS") { entry.display = displayMode.rawValue }',
              'entry.display = displayMode.rawValue; entry.liveLogs = liveLogs')
# Share the GPU meter with Liberty's comparison logger; the overlay must not
# disable it when it is hidden or when its own GPU field is off.
source = once(source, 'UIDevice.current.isBatteryMonitoringEnabled = false; madeira_gpu_meter_enable(0)',
              'UIDevice.current.isBatteryMonitoringEnabled = false; madeira_gpu_meter_enable(LibertyTelemetry.measuringGPU ? 1 : 0)')
source = once(source, 'madeira_gpu_meter_enable(model.overlayFields.contains("GPU") ? 1 : 0)',
              'madeira_gpu_meter_enable((LibertyTelemetry.measuringGPU || model.overlayFields.contains("GPU")) ? 1 : 0)')
# Keep the compatibility backend, legal notices and protocol names intact.
source = source.replace('static let title = "Madeira"', 'static let title = "Liberty"')
source = source.replace("Copy files into Madeira/wine/drive_c using Files.", "Copy files into Liberty Mobile/wine/drive_c using Files.")
source = source.replace("Restart Madeira to start another game: swipe Madeira away in the app switcher, then open it again.", "Restart Liberty Mobile to start another game: swipe it away in the app switcher, then open it again.")
# Keeping views in this existing Xcode compilation unit also preserves access to
# upstream file-private implementation types.
library.write_text(source + "\n\n" + "\n\n".join((assets / path).read_text() for path in
    ["LibertyOptions.swift", "LibertyLauncher.swift", "LibertySession.swift"]))

c = content.read_text()
c = once(c, """if library.enabled && library.current != nil {
                    sessionBody
                        .navigationBarHidden(true)
                } else if library.enabled {
                    LibraryView(play: launchLibraryEntry, enableJIT: enableJIT,
                                startDock: { startDock($0, compactPool: $1) })
                } else {
                    developerBody
                }""", """if library.current != nil {
                    sessionBody.navigationBarHidden(true)
                } else {
                    LibertyRootView(play: launchLibraryEntry, enableJIT: enableJIT)
                        .navigationBarHidden(true)
                }""")
c = once(c, '.sheet(isPresented: $jitCoordinator.showSetup) { JITSetupView() }',
         '.sheet(isPresented: $jitCoordinator.showSetup) { LibertyJITSetupView() }')
c = once(c, 'if let txt = MadeiraConfig.get("d3d9") {',
         'if let txt = MadeiraConfig.gameValue("d3d9") ?? MadeiraConfig.get("d3d9") {')
c = once(c, '.navigationTitle("Madeira")', '.navigationTitle("Liberty Mobile")')
c = c.replace('.alert("Restart Madeira",', '.alert("Redémarrer Liberty Mobile",')
c = c.replace('Button("Close Madeira")', 'Button("Fermer Liberty Mobile")')
c = c.replace('Text(library.restartNotice ?? "")', 'Text(libertyMessage(library.restartNotice ?? ""))')
c = c.replace('Text(library.jitNotice ?? "")', 'Text(libertyMessage(library.jitNotice ?? ""))')
content.write_text(c)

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
p = p.replace("MARKETING_VERSION = 0.2.0;", "MARKETING_VERSION = 0.22.0;")
p = p.replace("CURRENT_PROJECT_VERSION = 5;", "CURRENT_PROJECT_VERSION = 22;")
project.write_text(p)
print("Liberty 0.22: native frame metrics, CPU/GPU diagnostics and comparison markers integrated.")
