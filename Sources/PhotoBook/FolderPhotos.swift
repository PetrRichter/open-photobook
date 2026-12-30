import BookCore
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A folder of pictures in place of Apple Photos, however deep. Its sub-folders are the albums. Only reads: whatever the app wants to remember
/// goes into `memory`, never into the person's folder.
///
/// A photo's id is its path from the chosen folder on, so that the books find their photos again when the folder has moved.
final class FolderPhotos: PhotoLibrary, @unchecked Sendable {
    let root: URL
    private let scope: URL, memory: URL, isScoped: Bool
    private let lock = NSLock()
    private var listing: Task<Listing, Never>?
    private var looked = 0

    /// `memory` is a folder of the app. With `isScoped` macOS was asked to let the sandboxed app into `root`, until this library is gone.
    init(_ root: URL, memory: URL, isScoped: Bool = false) { self.root = root.resolvingSymlinksInPath(); scope = root; self.memory = memory; self.isScoped = isScoped }
    deinit { if isScoped { scope.stopAccessingSecurityScopedResource() } }

    /// How many files the last look at the folder had to open; all others were remembered.
    var opened: Int { lock.withLock { looked } }

    /// False when the folder is gone, its disk is not there or macOS does not let the app in.
    func authorize() async -> Bool { (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil }

    /// Also looks at the folder again; everything else answers from the last look.
    func albums() async -> [Album] { await look(again: true).albums }

    func photos(in album: String?) async -> [Photo] {
        let listing = await look()
        return album.map { listing.folders[Self.folder(of: $0)] ?? [] } ?? listing.photos
    }
    func photos(from: Date, to: Date) async -> [Photo] { await look().photos.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] {
        let calendar = Calendar(identifier: .gregorian)
        return Set(await look().photos.filter { $0.date != .distantPast }.map { calendar.component(.year, from: $0.date) }).sorted()
    }

    // MARK: Looking at the folder

    private struct Listing: Sendable { var photos: [Photo] = [], folders: [String: [Photo]] = [:], albums: [Album] = [] }
    private struct File { let id: String, folder: String, url: URL, size: Int, changed, made: Date }
    private struct Folder { let path: String, name: String, inside: [Folder] }
    /// What was read of a file. It counts as long as size and date of the file are the same.
    struct Entry: Codable, Equatable, Sendable { let size: Int, changed: Date, width, height: Int, taken: Date? }

    /// Everyone who asks meanwhile waits for the same look.
    private func look(again: Bool = false) async -> Listing {
        let work = lock.withLock { () -> Task<Listing, Never> in
            if !again, let listing { return listing }
            let new = Task.detached(priority: .userInitiated) { [self] in
                // It keeps many threads busy with a slow disk, so not on Swift's own few.
                await withCheckedContinuation { done in DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: self.read()) } }
            }
            listing = new
            return new
        }
        return await work.value
    }

    private func read() -> Listing {
        var files: [File] = []
        let tree = walk(root, "", &files)
        let known = remembered(), fresh = Fresh(), unknown = files.filter { file in known[file.id].map { $0.size != file.size || $0.changed != file.changed } ?? true }
        DispatchQueue.concurrentPerform(iterations: unknown.count) { i in autoreleasepool { fresh.add(Self.entry(of: unknown[i]), for: unknown[i].id) } }
        lock.withLock { looked = unknown.count }

        var entries: [String: Entry] = [:], result = Listing()
        for file in files {
            guard let entry = fresh.entries[file.id] ?? (fresh.asked.contains(file.id) ? nil : known[file.id]) else { continue }  // no picture after all
            entries[file.id] = entry
            let photo = Photo(id: file.id, width: entry.width, height: entry.height, date: entry.taken ?? file.made)
            result.photos.append(photo); result.folders[file.folder, default: []].append(photo)
        }
        if !files.isEmpty, entries != known { remember(entries) }
        func sorted(_ photos: [Photo]) -> [Photo] { photos.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
        result.photos = sorted(result.photos); result.folders = result.folders.mapValues(sorted)
        let folders = result.folders
        /// Folders without photos are left out. The photos beside sub-folders are an album of their own: only an album has photos.
        func albums(in folder: Folder) -> [Album] {
            let inside = folder.inside.flatMap { child -> [Album] in
                let albums = albums(in: child)
                if albums.isEmpty { return [] }
                return albums.count == 1 && albums[0].id == child.path ? albums : [Album(id: child.path, name: child.name, children: albums)]
            }
            if folders[folder.path] == nil { return inside }
            return [Album(id: inside.isEmpty && !folder.path.isEmpty ? folder.path : folder.path + "/", name: folder.name, children: nil)] + inside
        }
        result.albums = albums(in: tree)
        return result
    }
    /// The folder an album stands for: "Trips/" is what lies in "Trips" beside its sub-folders, and "/" what lies in the chosen folder itself.
    private static func folder(of album: String) -> String { album.hasSuffix("/") ? String(album.dropLast()) : album }

    /// By name, as the Finder sorts. Not into packages: a library of Apple Photos in the folder is not a folder of photos. Links are not followed.
    private func walk(_ url: URL, _ path: String, _ files: inout [File]) -> Folder {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isRegularFileKey, .contentTypeKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        var inside: [Folder] = []
        for item in ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? [])
            .sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            guard let facts = try? item.resourceValues(forKeys: keys) else { continue }
            let id = path.isEmpty ? item.lastPathComponent : path + "/" + item.lastPathComponent
            if facts.isDirectory == true { if facts.isPackage != true, item.pathExtension != "photoslibrary" { inside.append(walk(item, id, &files)) } }
            else if facts.isRegularFile == true, facts.contentType?.conforms(to: .image) == true {
                let changed = facts.contentModificationDate ?? .distantPast
                files.append(File(id: id, folder: path, url: item, size: facts.fileSize ?? 0, changed: changed, made: facts.creationDate ?? changed))
            }
        }
        return Folder(path: path, name: url.lastPathComponent, inside: inside)
    }

    /// What the threads found, side by side.
    private final class Fresh: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var entries: [String: Entry] = [:], asked: Set<String> = []
        func add(_ entry: Entry?, for id: String) { lock.withLock { asked.insert(id); entries[id] = entry } }
    }

    /// Size and date from the head of the file, without decoding the picture; nil when it is none.
    private static func entry(of file: File) -> Entry? {
        guard let p = properties(file.url), let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        let isTurned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5, exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let taken = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap { date($0, offset: exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String) }
        return Entry(size: file.size, changed: file.changed, width: isTurned ? h : w, height: isTurned ? w : h, taken: taken)
    }
    private static func properties(_ url: URL) -> [CFString: Any]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any]
    }
    /// "2025:07:03 14:05:09" and "+02:00". Without an offset it is the time on this Mac, as in Apple Photos. A camera that does not know the time writes zeros.
    static func date(_ text: String, offset: String?) -> Date? {
        guard let m = text.prefixMatch(of: #/(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)/#), let year = Int(m.1), let month = Int(m.2), let day = Int(m.3), let hour = Int(m.4), let minute = Int(m.5), let second = Int(m.6),
              year > 1800, (1...12).contains(month), (1...31).contains(day) else { return nil }
        var zone: TimeZone?
        if let o = offset?.prefixMatch(of: #/([+-])(\d\d):(\d\d)/#), let hours = Int(o.2), let minutes = Int(o.3) { zone = TimeZone(secondsFromGMT: (o.1 == "-" ? -1 : 1) * (hours * 3600 + minutes * 60)) }
        return Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: zone, year: year, month: month, day: day, hour: hour, minute: minute, second: second))
    }

    // MARK: Remembering it

    /// One file for each folder, named after its path.
    var memoryFile: URL { memory.appending(path: SHA256.hash(data: Data(root.path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".plist") }
    private func remembered() -> [String: Entry] { (try? PropertyListDecoder().decode([String: Entry].self, from: Data(contentsOf: memoryFile))) ?? [:] }
    /// When that fails, the next start only takes longer.
    private func remember(_ entries: [String: Entry]) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? FileManager.default.createDirectory(at: memory, withIntermediateDirectories: true)
        try? encoder.encode(entries).write(to: memoryFile, options: .atomic)
    }

    // MARK: Pictures

    /// nil when the photo is not there: moved, deleted, or from another place, such as Apple Photos. Never outside the folder.
    private func file(_ id: String) -> URL? {
        if id.split(separator: "/").contains("..") { return nil }
        let url = root.appending(path: id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The whole folder may be away for a while, with its disk.
    func missing(_ ids: Set<String>) async -> Set<String> { await authorize() ? ids.filter { file($0) == nil } : [] }

    func image(_ id: String, pixels: Int) async throws -> CGImage {
        try Task.checkCancellation()
        guard let url = file(id) else { throw LibraryError(errorDescription: String(localized: "A photo is not in your folder: \(id)")) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = Self.picture(source, pixels) else { throw LibraryError(errorDescription: String(localized: "A photo could not be read: \(id)")) }
        return image
    }
    func quick(_ id: String, pixels: Int) async -> CGImage? {
        guard !Task.isCancelled, let url = file(id), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Developing a RAW file takes a second. The small picture in it is good enough, if it is not too small.
        if let type = CGImageSourceGetType(source) as String?, UTType(type)?.conforms(to: .rawImage) == true, let ready = Self.picture(source, pixels, isReady: true), max(ready.width, ready.height) >= pixels { return ready }
        return Self.picture(source, pixels)
    }
    /// Upright, and no larger than asked for. `isReady` takes the small picture that lies in the file.
    private static func picture(_ source: CGImageSource, _ pixels: Int, isReady: Bool = false) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            (isReady ? kCGImageSourceCreateThumbnailFromImageIfAbsent : kCGImageSourceCreateThumbnailFromImageAlways): true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
    }

    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? {
        guard let url = file(id), let gps = Self.properties(url)?[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double, let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        let isSouth = gps[kCGImagePropertyGPSLatitudeRef] as? String == "S", isWest = gps[kCGImagePropertyGPSLongitudeRef] as? String == "W"
        return (isSouth ? -latitude : latitude, isWest ? -longitude : longitude)
    }
}
