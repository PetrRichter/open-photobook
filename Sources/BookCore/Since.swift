import Foundation

// What became of a book's photos, in Apple Photos or in the person's folder, since their pages were made.

extension Photo {
    /// A small difference is no other shape: it is how a size was rounded.
    public func isShaped(like other: Photo) -> Bool { abs(aspect / other.aspect - 1) <= 0.02 }

    /// The shape to draw a picture of this photo with, `width` by `height` pixels. That is the photo's own, unless the picture shows that it was
    /// cropped or turned since. The sides of a small picture are whole pixels, so they say less.
    public func aspect(in width: Int, _ height: Int) -> Double {
        let real = Double(max(width, 1)) / Double(max(height, 1))
        return abs(real / aspect - 1) > max(0.02, 1.5 / Double(max(min(width, height), 1))) ? real : aspect
    }
}

extension YearBook {
    /// Every photo in the book once: on the pages, in the trays and on the cover.
    public var held: [Photo] {
        var seen: Set<String> = [], all: [Photo] = []
        for book in months { all += book.pages.flatMap { $0.placed.map(\.photo) } + book.aside }
        all += [cover.front, cover.back].compactMap { $0?.photo }
        return all.filter { seen.insert($0.id).inserted }
    }

    /// Takes over the shape of photos that were cropped or turned since. What was chosen or found out about the part that shows belonged to the old
    /// picture. Automatic pages are laid out anew; a photo in a chosen layout keeps its place.
    @discardableResult
    public mutating func reshape(_ now: [String: Photo]) -> Set<UUID> {
        func new(_ photo: Photo) -> Photo? {
            guard let other = now[photo.id], !other.isShaped(like: photo) else { return nil }
            return Photo(id: photo.id, width: other.width, height: other.height, date: photo.date)
        }
        var waiting: Set<UUID> = []
        for m in months.indices {
            for i in months[m].aside.indices { if let photo = new(months[m].aside[i]) { months[m].aside[i] = photo; months[m].keep(.init(caption: months[m].kept?[photo.id]?.caption), for: photo.id) } }
            for p in months[m].pages.indices {
                var page = months[m].pages[p], isNew = false
                for i in page.placed.indices {
                    guard let photo = new(page.placed[i].photo) else { continue }
                    page.placed[i].photo = photo; page.placed[i].focus = nil; page.placed[i].subject = nil
                    isNew = true
                }
                if !isNew { continue }
                if page.template == nil { page.arrangement = nil }  // also where the old places would nearly do
                page.fitAtOnce()
                if page.needsLayout { waiting.insert(page.id) }
                months[m].pages[p] = page
            }
        }
        if !unreadable.contains(.cover) {
            if let photo = cover.front.flatMap({ new($0.photo) }) { cover.front = Cover.Picture(photo) }
            if let photo = cover.back.flatMap({ new($0.photo) }) { cover.back = Cover.Picture(photo) }
        }
        return waiting
    }

    /// Photos and albums that lie at another place in the person's folder now, both by their old ids. For a person nothing changes by it, so it is
    /// no step to undo: `YearHistory.move` takes the older books along.
    public mutating func move(_ photos: [String: String], albums: [String: String] = [:]) {
        func new(_ photo: Photo) -> Photo { photos[photo.id].map { Photo(id: $0, width: photo.width, height: photo.height, date: photo.date) } ?? photo }
        func moved(_ picture: Cover.Picture) -> Cover.Picture {
            var other = Cover.Picture(new(picture.photo), subject: picture.subject)
            other.focus = picture.focus
            return other
        }
        for m in months.indices {
            let kept = months[m].kept ?? [:], left = months[m].leftOut, hand = months[m].byHand
            func now(_ ids: [String]?) -> [String] { (ids ?? []).map { photos[$0] ?? $0 } }
            months[m].aside = months[m].aside.map(new)
            for (id, one) in kept { months[m].keep(one, for: photos[id] ?? id) }
            if left != nil { months[m].leaveOut(weaker: now(left?.weaker), useful: now(left?.useful)) }
            if hand != nil { months[m].byHand = now(hand) }
            for p in months[m].pages.indices {
                for i in months[m].pages[p].placed.indices { months[m].pages[p].placed[i].photo = new(months[m].pages[p].placed[i].photo) }
                if let id = months[m].pages[p].across, let other = photos[id] { months[m].pages[p].across = other }
            }
        }
        cover.front = cover.front.map(moved); cover.back = cover.back.map(moved)
        cover.accepted = cover.accepted?.map { one in var one = one; one.photo = one.photo.map { photos[$0] ?? $0 }; return one }
        if let old = own, old.chapters.contains(where: { $0.album.map { albums[$0] != nil } ?? false }) {
            let chapters = old.chapters.map { chapter in OwnBook.Chapter(name: chapter.name, album: chapter.album.map { albums[$0] ?? $0 }, from: chapter.from, to: chapter.to) }
            own = OwnBook(number: old.number, name: old.name, chapters: chapters)
        }
    }
}
