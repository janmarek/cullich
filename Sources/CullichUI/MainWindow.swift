import CullichCore
import SwiftUI

public struct MainWindow: Scene {
    @State private var model = AppModel()

    public init() {}

    public var body: some Scene {
        Window("Cullich", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 700, minHeight: 450)
        }
        .windowToolbarLabelStyle(fixed: .iconOnly)
        .commands {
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
            CommandGroup(before: .toolbar) {
                let isViewingPhoto = model.isViewingPhoto
                let isZoomed = model.zoomPercent != nil
                Picker("Filter", selection: $model.filter) {
                    ForEach(PhotoFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Show RAW", isOn: $model.showsRaw)
                    .keyboardShortcut("r", modifiers: [])
                Section("Folder View") {
                    Toggle(
                        "Compact",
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
