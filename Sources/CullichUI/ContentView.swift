import CullichCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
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
            // A bare executable from Xcode has no bundle id, so macOS treats it as a background process.
            // CULLICH_NO_ACTIVATE keeps Claude's test runs from jumping in front.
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
                let isCompact = model.viewMode == .compact
                Button(
                    "Compact",
                    systemImage: isCompact ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward"
                ) {
                    model.viewMode = isCompact ? .grid : .compact
                }
                .help(isCompact ? "Turn off Compact: whole photos with names" : "Compact: square crops, no names")
                Toggle("Group by Day", systemImage: "calendar", isOn: $model.groupByDay)
                    .help("Group by day")
            }
        }
    }
}

struct ViewAndActionsToolbar<ModeOptions: View>: ToolbarContent {
    @Bindable var model: AppModel
    @ViewBuilder var modeOptions: ModeOptions
    @State private var showsFilters = false

    var body: some ToolbarContent {
        ToolbarItemGroup {
            filterMenu
            modeOptions
        }
        ToolbarSpacer(.fixed)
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
        Button {
            showsFilters.toggle()
        } label: {
            Label {
                Text("Filter")
            } icon: {
                Image(nsImage: filterIcon)
            }
        }
        .help("Filter: all photos, favorites, unmarked or rejected")
        .popover(isPresented: $showsFilters, arrowEdge: .bottom) {
            FilterPanel(model: model, isPresented: $showsFilters)
        }
    }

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

private struct FilterPanel: View {
    @Bindable var model: AppModel
    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 2) {
            ForEach(PhotoFilter.allCases, id: \.self) { filter in
                FilterRow(filter: filter, isSelected: model.filter == filter) {
                    model.filter = filter
                    isPresented = false
                }
            }
        }
        .padding(6)
        .frame(width: 190)
    }
}

private struct FilterRow: View {
    let filter: PhotoFilter
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: filter.systemImage).frame(width: 20)
                Text(filter.title)
                Spacer()
                if isSelected { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(.rect)
            .background(isHovered ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

extension PhotoFilter {
    var title: String {
        switch self {
        case .all: "All Photos"
        case .favorites: "Favorites"
        case .unmarked: "Unmarked"
        case .rejected: "Rejected"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "photo.stack"
        case .favorites: "heart"
        case .unmarked: "circle.dashed"
        case .rejected: "x.square"
        }
    }
}
