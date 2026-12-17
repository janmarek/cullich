import SwiftUI

extension AppModel {
    func handleMarkKey(_ press: KeyPress) -> Bool {
        guard !press.modifiers.contains(.command) else { return false }
        switch press.characters.lowercased() {
        case "p", ".": toggleFavorite()
        case "x": toggleReject()
        case "u": unmark()
        default: return false
        }
        return true
    }
}
