import CullichCore
import SwiftUI

/// The sidebar with the folder tree, and the folder shown in one of three view modes:
/// grid, compact grid, or one photo at a time.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    /// The single-photo view hides the sidebar (it can still be shown with the sidebar button).
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 240)
        } detail: {
            if model.isViewingPhoto {
                SinglePhotoView()
            } else {
                FolderView()
            }
        }
        .task {
            // Xcode runs the bare executable (no .app bundle, so no bundle identifier), which macOS
            // treats as a background process: no Dock icon or menu bar, and its window stays behind
            // others. Make it a normal app and bring it to the front. Claude's test runs set
            // CULLICH_NO_ACTIVATE, so they don't jump in front of whatever Jan is doing.
            if Bundle.main.bundleIdentifier == nil {
                NSApp.setActivationPolicy(.regular)
                if ProcessInfo.processInfo.environment["CULLICH_NO_ACTIVATE"] == nil {
                    NSApp.activate()
                }
            }
            await model.start()
        }
        .onChange(of: model.isViewingPhoto) {
            columnVisibility = model.isViewingPhoto ? .detailOnly : .all
        }
        .alert("Couldn't change the photo", isPresented: errorShown) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }
}

/// The grid (or compact grid) of the selected folder, with the footer.
private struct FolderView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            Group {
                if model.selectedFolderURL == nil || model.isLoading {
                    ProgressView()
                } else if model.photos.isEmpty {
                    if let folder = model.selectedFolder, !folder.children.isEmpty {
                        FolderTilesView(folder: folder)
                    } else {
                        ContentUnavailableView("No Photos", systemImage: "photo.on.rectangle")
                    }
                } else if model.visiblePhotos.isEmpty {
                    ContentUnavailableView {
                        Label("No Matching Photos", systemImage: "line.3.horizontal.decrease")
                    } actions: {
                        Button("Clear Filter") { model.filter = .all }
                            .buttonStyle(.link)
                    }
                } else {
                    PhotoGridView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !model.photos.isEmpty {
                FooterView()
            }
        }
        .navigationTitle(model.selectedFolder?.name ?? "Cullich")
        .toolbar {
            ViewModeToolbar(model: model)
            // The second pill: options of this view mode.
            ToolbarItemGroup {
                Toggle("Group by Day", systemImage: "calendar", isOn: $model.groupByDay)
                    .help("Group by day")
            }
        }
    }
}

/// Toolbar items shared by all view modes: the mode in the middle, then one pill with the filter
/// and the RAW toggle. Each view mode adds a second pill with its own options after it.
struct ViewModeToolbar: ToolbarContent {
    @Bindable var model: AppModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("View", selection: $model.viewMode) {
                Label("Grid", systemImage: "square.grid.2x2").tag(ViewMode.grid)
                Label("Compact", systemImage: "square.grid.4x3.fill").tag(ViewMode.compact)
                Label("Photo", systemImage: "photo").tag(ViewMode.photo)
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .help("Grid, compact grid, or one photo (Space)")
            .disabled(model.visiblePhotos.isEmpty)
        }
        // Items in one ToolbarItemGroup share one glass pill.
        ToolbarItemGroup {
            // One icon that opens a menu; tinted while a filter other than All is on.
            Menu {
                Picker("Filter", selection: $model.filter) {
                    Label("All Photos", systemImage: "photo.stack").tag(PhotoFilter.all)
                    Label("Favorites", systemImage: "heart").tag(PhotoFilter.favorites)
                    Label("Unmarked", systemImage: "circle.dashed").tag(PhotoFilter.unmarked)
                    Label("Rejected", systemImage: "xmark.circle").tag(PhotoFilter.rejected)
                }
                .pickerStyle(.inline)
            } label: {
                Label {
                    Text("Filter")
                } icon: {
                    Image(nsImage: filterIcon)
                }
            }
            .menuIndicator(.hidden)
            .help("Filter: all photos, favorites, unmarked or rejected")
            Toggle("Show RAW", systemImage: "r.square", isOn: $model.showsRaw)
                .help("Show, copy and drag the RAW instead of the JPG (R)")
        }
        // A gap, so the view mode's own options get a pill of their own.
        ToolbarSpacer(.fixed)
    }

    /// The filter icon, in the accent colour while a filter other than All is on (the symbol has no
    /// filled variant). The toolbar draws SwiftUI images as plain templates and ignores their colour,
    /// so this is an AppKit image with a palette colour, which isn't a template and keeps its colour.
    private var filterIcon: NSImage {
        let symbol = NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: "Filter")!
        guard model.filter != .all else { return symbol }
        return symbol.withSymbolConfiguration(.init(paletteColors: [.controlAccentColor])) ?? symbol
    }
}
