import CullichCore
import SwiftUI

/// The app's one window and its menu commands. `CullichApp` (in the `Cullich` target) shows it; it
/// lives here so the views are in a library, where Xcode previews work.
public struct MainWindow: Scene {
    // One model for the whole app. `@State` keeps it alive for the app's lifetime.
    @State private var model = AppModel()

    public init() {}

    public var body: some Scene {
        // `Window` (not `WindowGroup`): a single main window, since all state is shared.
        Window("Cullich", id: "main") {
            ContentView()
                .environment(model)  // like a React context provider
                .frame(minWidth: 700, minHeight: 450)
        }
        // Icons only, and no "Icon and Text / Text Only" menu when right-clicking the toolbar.
        .windowToolbarLabelStyle(fixed: .iconOnly)
        .commands {
            // Our own Undo/Redo: they undo favorites and rejects (file changes), not text edits.
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { model.undo() }
                    .keyboardShortcut("z")
                    .disabled(!model.canUndo)
                Button("Redo") { model.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!model.canRedo)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("Copy") { model.copySelection() }
                    .keyboardShortcut("c")
                Button("Select All") { model.selectAll() }
                    .keyboardShortcut("a")
                    .disabled(model.isViewingPhoto)
            }
            CommandGroup(after: .newItem) {
                Button("Open in Editor") { model.openInEditor(model.targetPhotos) }
                    .keyboardShortcut("e")
                    .disabled(model.targetPhotos.isEmpty)
                Button("Show in Finder") { model.showSelectionInFinder() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Reload Folder") { model.reload() }
                    .keyboardShortcut("r")
                Button("Enclosing Folder") { model.openParentFolder() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
            }
            // The filter, Show RAW and zooming (thumbnails in the grid) apply everywhere; the rest to the grid
            // or to the single-photo view. Each section brings a separator before and after it, and two
            // sections next to each other would show two, so zooming sits between them.
            CommandGroup(before: .toolbar) {
                let isViewingPhoto = model.isViewingPhoto
                let isZoomed = model.zoomPercent != nil
                Picker("Filter", selection: $model.filter) {
                    Text("All Photos").tag(PhotoFilter.all)
                    Text("Favorites").tag(PhotoFilter.favorites)
                    Text("Unmarked").tag(PhotoFilter.unmarked)
                    Text("Rejected").tag(PhotoFilter.rejected)
                }
                Toggle("Show RAW", isOn: $model.showsRaw)
                    .keyboardShortcut("r", modifiers: [])
                Section("Grid") {
                    Toggle(
                        "Square Crops",
                        isOn: Binding(
                            get: { model.viewMode == .compact }, set: { model.viewMode = $0 ? .compact : .grid })
                    )
                    .disabled(isViewingPhoto)
                    Toggle("Group by Day", isOn: $model.groupByDay)
                        .disabled(isViewingPhoto)
                }
                Button("Zoom In") { model.zoomIn() }
                    .keyboardShortcut("+")
                    .disabled(!model.canZoomIn)
                Button("Zoom Out") { model.zoomOut() }
                    .keyboardShortcut("-")
                    .disabled(!model.canZoomOut)
                Section("Photo View") {
                    Menu("Size") {
                        Toggle(
                            "Fit",
                            isOn: Binding(
                                get: { !isZoomed && model.photoFit == .fit }, set: { _ in model.photoFit = .fit })
                        )
                        Toggle(
                            "Cover",
                            isOn: Binding(
                                get: { !isZoomed && model.photoFit == .cover }, set: { _ in model.photoFit = .cover })
                        )
                        Divider()
                        Toggle(
                            "Actual Size",
                            isOn: Binding(get: { model.zoomPercent == 100 }, set: { _ in model.toggleZoom() })
                        )
                        .keyboardShortcut("z", modifiers: [])
                    }
                    .disabled(!isViewingPhoto)
                    Toggle("Show Info", isOn: $model.showsInfo)
                        .keyboardShortcut("i", modifiers: [])
                        .disabled(!isViewingPhoto)
                    Toggle("Show Filmstrip", isOn: $model.showsFilmstrip)
                        .keyboardShortcut("t", modifiers: [])
                        .disabled(!isViewingPhoto)
                }
            }
        }
    }
}
