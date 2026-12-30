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
    let calendar = Calendar(identifier: .gregorian)
    return calendar.date(from: DateComponents(year: year, month: month ?? 1)).flatMap { calendar.dateInterval(of: month == nil ? .year : .month, for: $0) }
}

struct LibraryError: LocalizedError { let errorDescription: String? }

/// Where photos come from. Only reads; nothing here can change the library.
protocol PhotoLibrary: AnyObject, Sendable {
    func authorize() async -> Bool
    func albums() async -> [Album]
    func photos(in album: String?) async -> [Photo]  // nil = the whole library
    /// Everything taken from here on and before there, without screenshots.
    func photos(from: Date, to: Date) async -> [Photo]
    /// The years with photos.
    func years() async -> [Int]
    /// The best picture there is, from iCloud if need be; that can take long.
    func image(_ id: String, pixels: Int) async throws -> CGImage
    /// Whatever is on this Mac right now, often smaller than asked for; nil when there is nothing.
    func quick(_ id: String, pixels: Int) async -> CGImage?
    /// Where it was taken, if that is known.
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)?
    /// The ids of all photos marked as a favourite.
    func favourites() async -> Set<String>
    /// Which of these photos are no longer there: deleted, or from another place. Looked up now, never remembered. Empty when nobody can tell, because the app may
    /// not see all photos or a disk is away: "gone" is only said of what is gone.
    func missing(_ ids: Set<String>) async -> Set<String>
}
extension PhotoLibrary {
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { nil }
    func favourites() async -> Set<String> { [] }
    func missing(_ ids: Set<String>) async -> Set<String> { [] }
}

final class ApplePhotos: PhotoLibrary, @unchecked Sendable {
    /// Looking a photo up by its id is slow, so every photo that was listed once is remembered.
    private let lock = NSLock()
    private var known: [String: PHAsset] = [:]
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
        return walk(PHCollectionList.fetchTopLevelUserCollections(with: nil))
    }

    private func images(from: Date? = nil, to: Date? = nil) -> PHFetchOptions {
        let options = PHFetchOptions(), isImage = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.predicate = isImage
        if let from, let to { options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [isImage, NSPredicate(format: "creationDate >= %@ AND creationDate < %@", from as NSDate, to as NSDate)]) }
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return options
    }

    func photos(from: Date, to: Date) async -> [Photo] {
        list(PHAsset.fetchAssets(with: images(from: from, to: to))) { !$0.mediaSubtypes.contains(.photoScreenshot) }
    }

    func years() async -> [Int] {
        let calendar = Calendar(identifier: .gregorian), all = PHAsset.fetchAssets(with: images())
        // Photos without a date come first or last, depending on macOS.
        guard let first = (0..<all.count).lazy.compactMap({ all.object(at: $0).creationDate }).first,
              let last = (0..<all.count).reversed().lazy.compactMap({ all.object(at: $0).creationDate }).first else { return [] }
        return (calendar.component(.year, from: first)...calendar.component(.year, from: max(first, last))).filter { year in
            guard let time = yearSpan(year) else { return false }
            return PHAsset.fetchAssets(with: images(from: time.start, to: time.end)).count > 0
        }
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
        PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: nil).enumerateObjects { asset, _, _ in there.insert(asset.localIdentifier) }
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
        lock.withLock { known.merge(found) { $1 } }
        return photos
    }

    func image(_ id: String, pixels: Int) async throws -> CGImage {
        guard let asset = asset(id) else { throw LibraryError(errorDescription: String(localized: "A photo is no longer in Apple Photos.")) }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat  // exactly one answer
        options.resizeMode = pixels > 1600 ? .exact : .fast
        options.isNetworkAccessAllowed = true
        let (image, reason) = await request(asset, pixels, options)
        if let image { return image }
        let why = reason ?? String(localized: "it may still be in iCloud")
        throw LibraryError(errorDescription: asset.creationDate.map { String(localized: "A photo from \($0.formatted()) could not be loaded: \(why)") } ?? String(localized: "A photo without a date could not be loaded: \(why)"))
    }

    func quick(_ id: String, pixels: Int) async -> CGImage? {
        guard let asset = asset(id) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat  // exactly one answer, never from iCloud
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return await request(asset, pixels, options).0
    }

    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { asset(id)?.location.map { ($0.coordinate.latitude, $0.coordinate.longitude) } }

    private func request(_ asset: PHAsset, _ pixels: Int, _ options: PHImageRequestOptions) async -> (CGImage?, String?) {
        let running = Running()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                let number = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels), contentMode: .aspectFit, options: options) { image, info in
                    guard running.finish() else { return }
                    done.resume(returning: (image?.cgImage(forProposedRect: nil, context: nil, hints: nil), (info?[PHImageErrorKey] as? Error)?.localizedDescription))
                }
                running.start(number) { if running.finish() { done.resume(returning: (nil, String(localized: "it was cancelled"))) } }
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
    func missing(_ ids: Set<String>) async -> Set<String> { ids.intersection(deleted) }

    private func list(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url.resolvingSymlinksInPath(), includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    func albums() async -> [Album] {
        func walk(_ url: URL) -> [Album] {
            list(url).filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.map { folder in
                let sub = walk(folder)
                return Album(id: folder.path, name: folder.lastPathComponent, children: sub.isEmpty ? nil : sub)
            }
        }
        return walk(root)
    }

    /// Every photo once, and a year before that has no folders: the same photos again and again, as many as people take, spread over its months.
    private var dated: [Photo]?
    private func allByDate() async -> [Photo] {
        if let dated { return dated }
        var seen: Set<String> = []
        let once = await photos(in: nil).filter { seen.insert(($0.id as NSString).lastPathComponent).inserted }
        let year = (once.last.map { Calendar(identifier: .gregorian).component(.year, from: $0.date) } ?? 2025) - 1, start = yearSpan(year)!.start
        let count = once.isEmpty ? 0 : 2400
        let before = (0..<count).map { i in let p = once[i % once.count]; return Photo(id: "\(p.id)#\(year) \(i)", width: p.width, height: p.height, date: start + (Double(i) + 0.5) * 364 * 86400 / Double(count)) }
        dated = before + once
        return dated!
    }
    func photos(from: Date, to: Date) async -> [Photo] { await allByDate().filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] { Set(await allByDate().map { Calendar(identifier: .gregorian).component(.year, from: $0.date) }).sorted() }

    func photos(in album: String?) async -> [Photo] {
        // A library as large as a real one: the same photos again and again, under names of their own.
        if let count = album.flatMap({ $0.hasPrefix("many ") ? Int($0.dropFirst(5)) : nil }) {
            let real = await photos(in: nil)
            return (0..<count).map { i in let p = real[i % real.count]; return Photo(id: "\(p.id)#\(i)", width: p.width, height: p.height, date: Date(timeIntervalSince1970: 1_300_000_000 + Double(i) * 15_000)) }
        }
        let folders = if let album { [album] } else { await albums().flatMap(\.albums).map(\.id) }
        let format = DateFormatter()
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return folders.flatMap { list(URL(filePath: $0)) }.filter { $0.pathExtension == "jpeg" }.compactMap { url in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
            let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            let taken = (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String
            return Photo(id: url.path, width: turned ? h : w, height: turned ? w : h, date: taken.flatMap(format.date) ?? .distantPast)
        }.sorted { $0.date < $1.date }
    }

    func quick(_ id: String, pixels: Int) async -> CGImage? { try? await image(id, pixels: pixels) }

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
