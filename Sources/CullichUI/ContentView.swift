import CullichCore
import SwiftUI

/// The sidebar with the folder tree, and the folder shown as a grid, a compact grid, or one photo
/// at a time.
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
            ViewAndActionsToolbar(model: model) {
                // Like Photos: a plain button whose arrows show the current look, outward for whole
                // photos with names, inward for square crops.
                let isCompact = model.viewMode == .compact
                Button(
                    "Square Crops",
                    systemImage: isCompact ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward"
                ) {
                    model.viewMode = isCompact ? .grid : .compact
                }
                .help(isCompact ? "Show whole photos with names" : "Show square crops, tightly packed")
                Toggle("Group by Day", systemImage: "calendar", isOn: $model.groupByDay)
                    .help("Group by day")
            }
        }
    }
}

/// The right side of the toolbar in every view mode: a pill with the view options (the filter and
/// the RAW toggle, then the mode's own options), and a pill with favorite and reject.
struct ViewAndActionsToolbar<ModeOptions: View>: ToolbarContent {
    @Bindable var model: AppModel
    @ViewBuilder var modeOptions: ModeOptions

    var body: some ToolbarContent {
        // Items in one ToolbarItemGroup share one glass pill.
        ToolbarItemGroup {
            filterMenu
            Toggle("Show RAW", systemImage: "r.square", isOn: $model.showsRaw)
                .help("Show, copy and drag the RAW instead of the JPG (R)")
            modeOptions
        }
        ToolbarSpacer(.fixed)
        // Like Photos: the icon fills when the whole selection has the mark, and clicking then removes it.
        ToolbarItemGroup {
            let isFavorite = model.selectionIsAllFavorite
            Button(isFavorite ? "Unfavorite" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart") {
                model.toggleFavorite()
            }
            .help(isFavorite ? "Unfavorite (P)" : "Favorite (P)")
            .disabled(model.targetPhotos.isEmpty)
            let isRejected = model.selectionIsAllRejected
            Button(isRejected ? "Unreject" : "Reject", systemImage: isRejected ? "x.square.fill" : "x.square") {
                model.toggleReject()
            }
            .help(isRejected ? "Move back from _rejected (X)" : "Reject: move to _rejected (X)")
            .disabled(model.targetPhotos.isEmpty)
            ShareLink(items: model.targetPhotos.map { model.displayURL(for: $0) })
                .help("Share")
                .disabled(model.targetPhotos.isEmpty)
        }
    }

    private var filterMenu: some View {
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
    }

    /// The filter icon; while a filter other than All is on, white lines in a filled accent circle.
    /// The toolbar draws SwiftUI images as plain templates and ignores their colour, so this is an
    /// AppKit image with palette colours, which isn't a template and keeps them.
    private var filterIcon: NSImage {
        guard model.filter != .all else {
            return NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: "Filter")!
        }
        let symbol = NSImage(
            systemSymbolName: "line.3.horizontal.decrease.circle.fill", accessibilityDescription: "Filter")!
        let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
            .applying(.init(paletteColors: [.white, .controlAccentColor]))
        return symbol.withSymbolConfiguration(config) ?? symbol
    }
}
