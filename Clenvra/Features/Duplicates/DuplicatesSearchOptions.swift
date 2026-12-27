import ClenvraKit
import SwiftUI

/// Folders to search and the minimum file size; used on the start screen and in the options popover.
struct DuplicatesSearchOptions: View {
    @Bindable var session: DuplicatesSession

    var inPopover = false

    var body: some View {
        SearchFolderOptions(
            roots: session.roots, addRoot: session.addRoot, removeRoot: session.removeRoot,
            isBusy: isBusy, inPopover: inPopover, minimumSize: $session.minimumSize)
    }

    private var isBusy: Bool {
        switch session.phase {
        case .scanning, .removing: true
        case .idle, .ready: false
        }
    }
}
