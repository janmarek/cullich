import SwiftUI

extension AppModel {
    /// The marking keys and `R`, the same in the grid and the single-photo view.
    /// Returns false for keys it doesn't handle (and for anything with Cmd, which belongs to the menu).
    func handleMarkKey(_ press: KeyPress) -> Bool {
        guard !press.modifiers.contains(.command) else { return false }
        switch press.characters.lowercased() {
        case "p", ".": toggleFavorite()
        case "x": toggleReject()
        case "u": unmark()
        case "r": showsRaw.toggle()
        default: return false
        }
        return true
    }
}
