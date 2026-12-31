import AppKit
import BookCore
import Photos

struct Album: Identifiable, Hashable {
    let id: String
    let name: String
    var children: [Album]?  // nil for an album, a list for a folder
    var isFolder: Bool { children != nil }
    /// All albums in here, however deep.
    var albums: [Album] { children?.flatMap(\.albums) ?? [self] }
}

/// A year of the calendar all books use, or one of its months.
func yearSpan(_ year: Int, month: Int? = nil) -> DateInterval? {
    bookCalendar.date(from: DateComponents(year: year, month: month ?? 1)).flatMap { bookCalendar.dateInterval(of: month == nil ? .year : .month, for: $0) }
}

struct LibraryError: LocalizedError { let errorDescription: String? }

/// Where photos come from. Only reads; nothing here can change the library.
protocol PhotoLibrary: AnyObject, Sendable {
    func authorize() async -> Bool
    func albums() async -> [Album]
    func photos(in album: String?) async -> [Photo]  // nil = the whole library
    /// Everything taken from here on and before there, by the clocks where it was taken, without screenshots.
    func photos(from: Date, to: Date) async -> [Photo]
    /// The years with photos.
    func years() async -> [Int]
    /// The best picture there is, from iCloud if need be; that can take long.
    func image(_ id: String, pixels: Int) async throws -> CGImage
    /// Whatever is on this Mac right now, often smaller than asked for; nil when there is nothing.
    func quick(_ id: String, pixels: Int) async -> CGImage?
    /// Where it was taken, if that is known.
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)?
    /// What the clocks showed where these were taken, for naming their days.
    func clocks(_ photos: [Photo]) async -> Clocks
    /// The ids of all photos marked as a favourite.
    func favourites() async -> Set<String>
    /// These photos of a book as they are now, by the ids asked for. One that was found again at another place has another id than that. Those that are gone
    /// are missing; nil when nothing can be said, because the place itself cannot be reached.
    func find(_ photos: [Photo]) async -> [String: Photo]?
    /// The ids of photos that look different by now than when they were last listed or found. Each change is told once.
    func edited() async -> Set<String>
    /// Which of these photos are no longer there: deleted, or from another place. Looked up now, never remembered. Empty when nobody can tell, because the app may
    /// not see all photos or a disk is away: "gone" is only said of what is gone.
    func missing(_ ids: Set<String>) async -> Set<String>
}
// No default answers here: `PhotoSource` stands before the real libraries, and what it forgot to pass on would be answered by the default without a word.

final class ApplePhotos: PhotoLibrary, @unchecked Sendable {
    /// Looking a photo up by its id is slow, so every photo that was listed once is remembered.
    private let lock = NSLock()
    private var known: [String: PHAsset] = [:]
    /// Edited in Apple Photos while the app ran.
    private var changed: Set<String> = []
    private func asset(_ id: String) -> PHAsset? {
        if let asset = lock.withLock({ known[id] }) { return asset }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        lock.withLock { known[id] = asset }
        return asset
    }

    func authorize() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    func albums() async -> [Album] {
        func walk(_ found: PHFetchResult<PHCollection>) -> [Album] {
            var list: [Album] = []
            found.enumerateObjects { item, _, _ in
                let folder = item as? PHCollectionList
                list.append(Album(id: item.localIdentifier, name: item.localizedTitle ?? String(localized: "Untitled"),
                                  children: folder.map { walk(PHCollection.fetchCollections(in: $0, options: nil)) }))
            }
            return list
        }
        // The favourites are no album of the person's own, but stand first in Apple Photos too.
        let loved = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumFavorites, options: nil).firstObject.flatMap { album -> Album? in
            PHAsset.fetchAssets(in: album, options: images()).count > 0 ? Album(id: album.localIdentifier, name: album.localizedTitle ?? String(localized: "Untitled"), children: nil) : nil
        }
        return [loved].compactMap { $0 } + walk(PHCollectionList.fetchTopLevelUserCollections(with: nil))
    }

    private func images(from: Date? = nil, to: Date? = nil, withScreenshots: Bool = true) -> PHFetchOptions {
        let options = PHFetchOptions()
        var all = [NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)]
        if !withScreenshots { all.append(NSPredicate(format: "NOT ((mediaSubtypes & %d) != 0)", PHAssetMediaSubtype.photoScreenshot.rawValue)) }
        if let from, let to { all.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", from as NSDate, to as NSDate)) }
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: all)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return options
    }

    func photos(from: Date, to: Date) async -> [Photo] {
        // The clocks on the other side of the world are up to a day away from here.
        let wide = list(PHAsset.fetchAssets(with: images(from: Self.earlier(from), to: Self.later(to)))) { !$0.mediaSubtypes.contains(.photoScreenshot) }
        return wide.filter { photo in
            if photo.date >= Self.later(from), photo.date < Self.earlier(to) { return true }  // most of them, whatever the clocks say
            let date = clocks([photo]).date(photo)
            return date >= from && date < to
        }
    }
    private static let day = 86_400.0
    private static func earlier(_ date: Date) -> Date { date == .distantPast ? date : date - day }
    private static func later(_ date: Date) -> Date { date == .distantFuture ? date : date + day }
    /// A camera without a place has its own time, which Apple Photos took for this Mac's: it needs no change.
    func clocks(_ photos: [Photo]) -> Clocks {
        var clocks = Clocks()
        for photo in photos { if let place = asset(photo.id)?.location { clocks.set(photo, longitude: place.coordinate.longitude) } }
        return clocks
    }

    func years() async -> [Int] {
        // Without screenshots, as `photos(from:to:)`: or a year of nothing else would open as an empty book.
        let all = PHAsset.fetchAssets(with: images(withScreenshots: false))
        // Photos without a date come first or last, depending on macOS.
        guard let first = (0..<all.count).lazy.compactMap({ all.object(at: $0).creationDate }).first,
              let last = (0..<all.count).reversed().lazy.compactMap({ all.object(at: $0).creationDate }).first else { return [] }
        var years: [Int] = []
        // At New Year a photo may belong to the year before or after, so there each one is asked; first for the days nobody doubts.
        for year in bookCalendar.component(.year, from: Self.earlier(first))...bookCalendar.component(.year, from: Self.later(max(first, last))) {
            guard let time = yearSpan(year) else { continue }
            if PHAsset.fetchAssets(with: images(from: Self.later(time.start), to: Self.earlier(time.end), withScreenshots: false)).count > 0 { years.append(year) }
            else if !(await photos(from: time.start, to: time.end)).isEmpty { years.append(year) }
        }
        return years
    }

    func photos(in album: String?) async -> [Photo] {
        let options = images(), assets: PHFetchResult<PHAsset>
        if let album {
            guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album], options: nil).firstObject
            else { return [] }
            assets = PHAsset.fetchAssets(in: collection, options: options)
        } else {
            assets = PHAsset.fetchAssets(with: options)
        }
        return list(assets) { _ in true }
    }

    func favourites() async -> Set<String> {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d AND isFavorite == YES", PHAssetMediaType.image.rawValue)
        var ids: Set<String> = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }

    func missing(_ ids: Set<String>) async -> Set<String> {
        // Someone who lets the app see only some photos hides the others from it.
        guard !ids.isEmpty, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return [] }
        var there: Set<String> = []
        PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: Self.fromEverywhere()).enumerateObjects { asset, _, _ in there.insert(asset.localIdentifier) }
        let gone = ids.subtracting(there)
        lock.withLock { for id in gone { known[id] = nil } }
        return gone
    }

    private func list(_ assets: PHFetchResult<PHAsset>, where isWanted: @escaping (PHAsset) -> Bool) -> [Photo] {
        // Going through a whole library takes seconds; pictures are asked for meanwhile, so the lock is only held at the end.
        var photos: [Photo] = [], found: [String: PHAsset] = [:]
        photos.reserveCapacity(assets.count); found.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            guard isWanted(asset) else { return }
            let id = asset.localIdentifier
            found[id] = asset
            photos.append(Photo(id: id, width: asset.pixelWidth, height: asset.pixelHeight, date: asset.creationDate ?? .distantPast))
        }
        lock.withLock {
            // An asset stays as it was when it was fetched, so an older one tells what was edited since.
            for (id, asset) in found { if let old = known[id], old.modificationDate != asset.modificationDate { changed.insert(id) } }
            known.merge(found) { $1 }
        }
        return photos
    }

    /// An album may hold shared photos and those from a computer too.
    private static func fromEverywhere() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        return options
    }
    func find(_ photos: [Photo]) async -> [String: Photo]? {
        let now = list(PHAsset.fetchAssets(withLocalIdentifiers: photos.map(\.id), options: Self.fromEverywhere())) { _ in true }
        return Dictionary(now.map { ($0.id, $0) }) { a, _ in a }
    }
    func edited() async -> Set<String> { lock.withLock { defer { changed = [] }; return changed } }

    func image(_ id: String, pixels: Int) async throws -> CGImage {
        guard let asset = asset(id) else { throw LibraryError(errorDescription: String(localized: "A photo is no longer in Apple Photos.")) }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat  // exactly one answer
        options.resizeMode = pixels > 1600 ? .exact : .fast
        options.isNetworkAccessAllowed = true
        // With an error, or marked as a stand-in, it is not the photo itself: small enough to be printed blurred without anybody noticing.
        let (image, reason, isStandIn) = await request(asset, pixels, options)
        if let image, reason == nil, !isStandIn { return image }
        let why = reason ?? String(localized: "it may still be in iCloud")
        throw LibraryError(errorDescription: asset.creationDate.map { String(localized: "A photo from \($0.formatted()) could not be loaded: \(why)") } ?? String(localized: "A photo without a date could not be loaded: \(why)"))
    }

    func quick(_ id: String, pixels: Int) async -> CGImage? {
        guard let asset = asset(id) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat  // exactly one answer, never from iCloud
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return await request(asset, pixels, options).image
    }

    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { asset(id)?.location.map { ($0.coordinate.latitude, $0.coordinate.longitude) } }

    private func request(_ asset: PHAsset, _ pixels: Int, _ options: PHImageRequestOptions) async -> (image: CGImage?, reason: String?, isStandIn: Bool) {
        let running = Running()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                let number = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels), contentMode: .aspectFit, options: options) { image, info in
                    guard running.finish() else { return }
                    let isStandIn = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                    done.resume(returning: (image?.cgImage(forProposedRect: nil, context: nil, hints: nil), (info?[PHImageErrorKey] as? Error)?.localizedDescription, isStandIn))
                }
                running.start(number) { if running.finish() { done.resume(returning: (nil, String(localized: "it was cancelled"), false)) } }
            }
        } onCancel: { running.cancel() }
    }

    /// Makes sure a request answers once, also when it is cancelled.
    private final class Running: @unchecked Sendable {
        private let lock = NSLock()
        private var number: PHImageRequestID?, stop: (() -> Void)?, isDone = false, isCancelled = false
        func start(_ number: PHImageRequestID, stop: @escaping () -> Void) {
            let now = lock.withLock { self.number = number; self.stop = stop; return isCancelled }
            if now { cancel() }
        }
        func finish() -> Bool { lock.withLock { defer { isDone = true }; return !isDone } }
        func cancel() {
            let (number, stop) = lock.withLock { isCancelled = true; return (self.number, self.stop) }
            if let number { PHImageManager.default().cancelImageRequest(number); stop?() }
        }
    }
}

#if CHECKS
/// Test stand-in: folders on disk play the role of albums (PB_DEMO=<folder>).
final class FolderLibrary: PhotoLibrary, @unchecked Sendable {
    let root: URL
    init(_ root: URL) { self.root = root }
    /// What the person answers.
    var isAllowed = true
    func authorize() async -> Bool { isAllowed }
    /// Photos the person has deleted, for a check: the files themselves stay.
    var deleted: Set<String> = []
    /// Photos that will only come later, for a check.
    var hidden: Set<String> = []
    func missing(_ ids: Set<String>) async -> Set<String> { ids.intersection(deleted) }

    private func list(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url.resolvingSymlinksInPath(), includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private func folders() -> [Album] {
        func walk(_ url: URL) -> [Album] {
            list(url).filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.map { folder in
                let sub = walk(folder)
                return Album(id: folder.path, name: folder.lastPathComponent, children: sub.isEmpty ? nil : sub)
            }
        }
        return walk(root)
    }
    func albums() async -> [Album] { folders() + trips.map { Album(id: "trip \($0.name)", name: $0.name, children: nil) } }
    /// Albums of the year without folders, for a check: everything from the first of these moments to the last.
    var trips: [(name: String, from: Date, to: Date)] = []

    /// Every photo once, and a year before that has no folders: the same photos again and again, as many as people take, spread over its months.
    private var dated: [Photo]?
    private func allByDate() async -> [Photo] {
        if let dated { return dated }
        var seen: Set<String> = []
        let once = await photos(in: nil).filter { seen.insert(($0.id as NSString).lastPathComponent).inserted }
        let year = (once.last.map { bookCalendar.component(.year, from: $0.date) } ?? 2025) - 1, start = yearSpan(year)!.start
        let count = once.isEmpty ? 0 : 2400
        let before = (0..<count).map { i in let p = once[i % once.count]; return Photo(id: "\(p.id)#\(year) \(i)", width: p.width, height: p.height, date: start + (Double(i) + 0.5) * 364 * 86400 / Double(count)) }
        dated = before + once
        return dated!
    }
    func photos(from: Date, to: Date) async -> [Photo] { await allByDate().filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { Set(await allByDate().map { bookCalendar.component(.year, from: $0.date) }).sorted() }

    func photos(in album: String?) async -> [Photo] {
        // A library as large as a real one: the same photos again and again, under names of their own.
        if let count = album.flatMap({ $0.hasPrefix("many ") ? Int($0.dropFirst(5)) : nil }) {
            let real = await photos(in: nil)
            return (0..<count).map { i in let p = real[i % real.count]; return Photo(id: "\(p.id)#\(i)", width: p.width, height: p.height, date: Date(timeIntervalSince1970: 1_300_000_000 + Double(i) * 15_000)) }
        }
        if let trip = trips.first(where: { album == "trip \($0.name)" }) { return await photos(from: trip.from, to: trip.to) }
        let folders = if let album { [album] } else { folders().flatMap(\.albums).map(\.id) }
        let format = DateFormatter()
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return folders.flatMap { list(URL(filePath: $0)) }.filter { $0.pathExtension == "jpeg" }.compactMap { url in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
            let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            let taken = (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String
            return Photo(id: url.path, width: turned ? h : w, height: turned ? w : h, date: taken.flatMap(format.date) ?? .distantPast)
        }.filter { !hidden.contains($0.id) }.sorted { $0.date < $1.date }
    }

    func quick(_ id: String, pixels: Int) async -> CGImage? { try? await image(id, pixels: pixels) }

    func clocks(_ photos: [Photo]) async -> Clocks { .home }
    func favourites() async -> Set<String> { [] }
    /// As large as their files say, which are read only once.
    private var sized: [String: Photo]?
    func find(_ photos: [Photo]) async -> [String: Photo]? {
        let real: [String: Photo] = if let sized { sized } else { Dictionary(await self.photos(in: nil).map { ($0.id, $0) }) { a, _ in a } }
        sized = real
        var found: [String: Photo] = [:]
        for photo in photos where !deleted.contains(photo.id) { if let now = real[String(photo.id.prefix { $0 != "#" })] { found[photo.id] = Photo(id: photo.id, width: now.width, height: now.height, date: photo.date) } }
        return found
    }
    func edited() async -> Set<String> { [] }

    /// Invented, never the ones in the files: ten days each in one of these towns.
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: String(id.prefix { $0 != "#" })) as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let taken = (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String, let day = Int(taken.dropFirst(8).prefix(2)) else { return nil }
        return [(46.0200, 7.7486), (42.6407, 18.1077), (50.0880, 14.4207), (55.6761, 12.5683)][day / 10]
    }

    /// Apple Photos has small pictures ready. Here all months hold the same photos, so each one only needs to be read once.
    private let small = NSCache<NSString, CGImage>()

    func image(_ id: String, pixels: Int) async throws -> CGImage {
        if deleted.contains(id) { throw LibraryError(errorDescription: "No longer there: \(id)") }
        let id = String(id.prefix { $0 != "#" })
        let key = "\(id.split(separator: "/").suffix(2).joined(separator: "/")) \(pixels)" as NSString
        if let known = small.object(forKey: key) { return known }
        guard let source = CGImageSourceCreateWithURL(URL(filePath: id) as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
        else { throw LibraryError(errorDescription: "Could not read \(id)") }
        if pixels <= 800 { small.setObject(image, forKey: key) }
        return image
    }
}
#endif
