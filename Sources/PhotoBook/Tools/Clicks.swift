import AppKit
import BookCore
import SwiftUI

/// What a click and a key do while the pages are open.
extension Tools {
    // MARK: Clicks and keys

    func click(_ hit: Hit?, at point: CGPoint, count: Int) -> Bool {
        if closer != nil { endCloser(); return true }
        guard stage.focused.isClose else { return false }
        if note != nil { select(note: nil) }
        if count == 2, case .photo(let photo) = hit, photo.id == stage.focused.photo, !photo.home.isLoose { startCrop(); return true }
        if let field = text(at: point) { type(field, at: point); return true }
        if case .photo(let photo) = hit, case .cover(let side) = photo.home, stage.focused.spread == coverID { stage.select(photo.id, page: id(of: side)); return true }
        if case .page(let page) = hit, page.month == nil, isCoverOpen { stage.select(nil, page: page.id); return true }
        return false
    }

    func key(_ event: NSEvent) -> Bool {
        if event.charactersIgnoringModifiers == " ", cropping == nil { lookCloser(); return true }
        if closer != nil {
            switch event.specialKey {
            case .leftArrow, .upArrow: if selectPhoto(-1) { closer = stage.focused.photo; stage.toolsChanged() }
            case .rightArrow, .downArrow: if selectPhoto(1) { closer = stage.focused.photo; stage.toolsChanged() }
            default: endCloser()
            }
            return true
        }
        if event.specialKey == .upArrow, event.modifierFlags.contains(.command) { stage.back(); return true }
        guard stage.focused.isClose else { return false }
        if let cropping {
            let step = event.modifierFlags.contains(.shift) ? 40.0 : 8.0, zoom = cropping.placed.focus?.zoom ?? 1
            switch event.specialKey {
            case .leftArrow: moveCrop(by: CGSize(width: -step, height: 0))
            case .rightArrow: moveCrop(by: CGSize(width: step, height: 0))
            case .upArrow: moveCrop(by: CGSize(width: 0, height: -step))
            case .downArrow: moveCrop(by: CGSize(width: 0, height: step))
            case .carriageReturn, .enter: endCrop(keep: true)
            case .delete, .deleteForward: removePhoto()
            default:
                switch event.charactersIgnoringModifiers {
                case "\u{1b}": endCrop(keep: false)
                case "+", "=": zoomCrop(to: zoom * 1.1)
                case "-": zoomCrop(to: zoom / 1.1)
                default: return false
                }
            }
            return true
        }
        if typing != nil, event.charactersIgnoringModifiers == "\u{1b}" { endTyping(); return true }
        if noteKey(event) { return true }
        switch event.specialKey {
        case .leftArrow where stage.focused.photo != nil: return selectPhoto(-1)
        case .rightArrow where stage.focused.photo != nil: return selectPhoto(1)
        case .tab where !event.modifierFlags.contains(.control): return selectNext(1)
        case .backTab where !event.modifierFlags.contains(.control): return selectNext(-1)
        case .carriageReturn, .enter:
            if stage.desk.press() { return true }  // the print check's note offers its fix first
            if stage.focused.photo != nil, !(selectedPhoto?.home.isLoose ?? true) { startCrop(); return true }
            if let field = fields(of: stage.focused.page).first { type(field); return true }
        case .delete, .deleteForward: if side != nil, stage.focused.photo != nil { removePhoto(); return true }
        default:
            if event.charactersIgnoringModifiers == "c", !event.modifierFlags.contains(.command), let photo = selectedPhoto, !photo.home.isLoose { startCrop(); return true }
            if event.charactersIgnoringModifiers == "\u{1b}", isCoverOpen, stage.focused.photo == nil { openCover(false); return true }
        }
        return false
    }
    /// The words under the selected photo.
    var caption: Field? { guard let photo = stage.focused.photo?.photo, let page, page.placed.contains(where: { $0.id == photo }) else { return nil }; return .caption(page.id, photo) }
    func select(_ side: Cover.Side) { stage.select(nil, page: id(of: side)) }
    var selectedPhoto: PhotoSpot? { stage.focused.photo.flatMap { id in stage.scene.photos.first { $0.id == id } } }

    /// Through the open pages and their photos, then the month's loose photos, and round again. With "Keyboard navigation" on in macOS Tab goes on
    /// to the bars after the last one: false.
    private func selectNext(_ step: Int) -> Bool {
        let goesOn = NSApplication.shared.isFullKeyboardAccessEnabled
        let pages = stage.scene.pages.filter { $0.spread == stage.focused.spread && $0.place.opacity > 0.5 }
        var things: [(photo: PhotoID?, page: UUID?, note: Field?)] = []
        for page in pages {
            things.append((nil, page.id, nil))
            things += notes(of: page.id).map { (nil, page.id, $0) }
            things += stage.scene.photos.filter { $0.home == .page(page.id) || $0.home == .cover(.front) && page.id == coverID || $0.home == .cover(.back) && page.id == Self.backID }.map { ($0.id, page.id, nil) }
        }
        if let month = pages.first?.month { things += stage.scene.photos.filter { $0.home == .loose(month) && $0.place.opacity > 0.3 }.map { ($0.id, nil, nil) } }
        if things.isEmpty { return !goesOn }
        let now = things.firstIndex { $0.photo == stage.focused.photo && $0.page == stage.focused.page && $0.note == note }
        let at = now.map { $0 + step } ?? (step > 0 ? 0 : things.count - 1)
        if goesOn, !things.indices.contains(at) { return false }
        let next = things[(at + things.count) % things.count]
        if next.note != nil || note != nil { select(note: next.note) }
        if next.note == nil { stage.select(next.photo, page: next.page) }
        return true
    }
}
