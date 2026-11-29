import AppKit  // NSWorkspace
import CullichCore
import SwiftUI

/// The folder tree of ~/Pictures.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // @Bindable lets us pass `$model.property` bindings (two-way, like value + onChange).
        @Bindable var model = model
        ScrollViewReader { proxy in
            List(selection: $model.selectedFolderURL) {
                if let root = model.rootFolder {
                    FolderRow(node: root, isRoot: true)
                }
            }
            .overlay {
                if model.rootFolder == nil { ProgressView() }
            }
            // The sidebar is rebuilt when coming back from the single-photo view; keep the folder in view.
            .onAppear { proxy.scrollTo(model.selectedFolderURL) }
        }
    }
}

/// One folder; folders with subfolders get a disclosure triangle. The view uses itself for children.
private struct FolderRow: View {
    let node: FolderNode
    var isRoot = false
    @Environment(AppModel.self) private var model

    var body: some View {
        if node.children.isEmpty {
            label
        } else {
            DisclosureGroup(isExpanded: expanded) {
                ForEach(node.children) { FolderRow(node: $0) }
            } label: {
                label
            }
        }
    }

    private var label: some View {
        Label(node.name, systemImage: isRoot ? "photo.on.rectangle" : "folder")
            .tag(node.url)  // what `List(selection:)` stores when this row is clicked
            .id(node.url)   // what `proxy.scrollTo` looks for
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.open(node.url) }
            }
    }

    /// Expanded state lives in the model so subfolder tiles and session restore can open parents.
    private var expanded: Binding<Bool> {
        Binding(
            get: { model.expandedFolders.contains(node.url) },
            set: { isOpen in
                if isOpen { model.expandedFolders.insert(node.url) } else { model.expandedFolders.remove(node.url) }
            }
        )
    }
}
