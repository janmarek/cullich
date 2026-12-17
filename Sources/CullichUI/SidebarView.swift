import AppKit
import CullichCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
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
            .onAppear { proxy.scrollTo(model.selectedFolderURL) }
        }
    }
}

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
            .tag(node.url)
            .id(node.url)
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.open(node.url) }
            }
    }

    private var expanded: Binding<Bool> {
        Binding(
            get: { model.expandedFolders.contains(node.url) },
            set: { isOpen in
                if isOpen { model.expandedFolders.insert(node.url) } else { model.expandedFolders.remove(node.url) }
            }
        )
    }
}
