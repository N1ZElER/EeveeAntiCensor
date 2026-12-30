import EACBridge
import Orion
import UIKit

struct EACRowsGroup: HookGroup {}

// A diffable update or an interactive scroll can update the content
// without calling layoutSubviews on the cell itself.
class EACCollectionList: ClassHook<UICollectionView> {
    typealias Group = EACRowsGroup

    func layoutSubviews() {
        orig.layoutSubviews()
        EACListLayout(target)
    }
}

class EACTableList: ClassHook<UITableView> {
    typealias Group = EACRowsGroup

    func layoutSubviews() {
        orig.layoutSubviews()
        EACListLayout(target)
    }
}

// UIKit can recycle a cell several times while the main run loop is tracking
// a finger. Invalidate before reuse and read the new content after layout.
class EACCollectionRow: ClassHook<UICollectionViewCell> {
    typealias Group = EACRowsGroup

    func prepareForReuse() {
        EACRowWillReuse(target)
        orig.prepareForReuse()
    }

    func didMoveToWindow() {
        orig.didMoveToWindow()
        EACRowLayout(target)
    }

    func layoutSubviews() {
        orig.layoutSubviews()
        EACRowLayout(target)
    }
}

class EACTableRow: ClassHook<UITableViewCell> {
    typealias Group = EACRowsGroup

    func prepareForReuse() {
        EACRowWillReuse(target)
        orig.prepareForReuse()
    }

    func didMoveToWindow() {
        orig.didMoveToWindow()
        EACRowLayout(target)
    }

    func layoutSubviews() {
        orig.layoutSubviews()
        EACRowLayout(target)
    }
}
