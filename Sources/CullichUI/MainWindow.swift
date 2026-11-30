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
            }
            CommandGroup(after: .toolbar) {
                Button("Reload Folder") { model.reload() }
                    .keyboardShortcut("r")
                Button("Enclosing Folder") { model.openParentFolder() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
            }
        }
    }
}
