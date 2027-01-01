import BookCore
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A folder of pictures in place of Apple Photos, however deep. Its sub-folders are the albums. Only reads: whatever the app wants to remember
/// goes into `memory`, never into the person's folder.
///
/// A photo's id is its path from the chosen folder on, so that the books find their photos again when the folder has moved. One that was moved or whose
/// folder was renamed inside of it is found again by `find`.
final class FolderPhotos: PhotoLibrary, @unchecked Sendable {
    let root: URL
    private let scope: URL, memory: URL, isScoped: Bool
    private let lock = NSLock()
    /// The last look, and the one that is under way. Until that is done the old one answers.
    private var listing: Listing?, work: Task<Listing, Never>?
    private var looked = 0, now: Look?, changed: Set<String> = []
    /// Reading files blocks a thread as long as the disk takes, so not on Swift's own few: a disk that stalls would hold up everything else.
    private let hands: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 8; queue.qualityOfService = .userInitiated
        return queue
    }()

    /// `memory` is a folder of the app. With `isScoped` macOS was asked to let the sandboxed app into `root`, until this library is gone.
    init(_ root: URL, memory: URL, isScoped: Bool = false) { self.root = root.resolvingSymlinksInPath(); scope = root; self.memory = memory; self.isScoped = isScoped }
    deinit { if isScoped { scope.stopAccessingSecurityScopedResource() } }

    /// How many files the last look at the folder had to open; all others were remembered.
    var opened: Int { lock.withLock { looked } }

    /// How far a look has come: the files whose size and date are known, of all that were found; `all` is nil while they are still being found.
    struct Look: Equatable { var done = 0, all: Int? }
    var looking: Look? { lock.withLock { now } }

    private var isThere: Bool { (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil }
    /// False when the folder is gone, its disk is not there or macOS does not let the app in.
    func authorize() async -> Bool { await onHand { self.isThere } ?? false }

    /// nil when the task was cancelled before a thread was free.
    private func onHand<Found>(_ act: @escaping () -> Found) async -> Found? {
        let isOff = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in hands.addOperation { done.resume(returning: isOff.isSet ? nil : autoreleasepool { act() }) } }
        } onCancel: { isOff.set() }
    }
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    /// Also looks at the folder again; everything else answers from the last look.
    func albums() async -> [Album] { await look(again: true).albums }

    func photos(in album: String?) async -> [Photo] {
        let listing = await look()
        return album.map { listing.folders[Self.folder(of: $0)] ?? [] } ?? listing.photos
    }
    func photos(from: Date, to: Date) async -> [Photo] { await look().dated.filter { $0.date >= from && $0.date < to } }
    func years() async -> [Int] {
        let calendar = Calendar(identifier: .gregorian)
        return Set(await look().dated.filter { $0.date != .distantPast }.map { calendar.component(.year, from: $0.date) }).sorted()
    }

    /// The camera wrote it down; else `Photo.date` is that of the file.
    func isDateKnown(_ id: String) async -> Bool { await look().entries[id].map { $0.clock.flatMap { Self.date($0) } != nil } ?? true }

    // MARK: Looking at the folder

    private struct Listing: Sendable {
        var photos: [Photo] = [], folders: [String: [Photo]] = [:], albums: [Album] = [], entries: [String: Entry] = [:]
        /// Without screenshots, as they are left out of Apple Photos by date.
        var dated: [Photo] = []
    }
    private struct File { let id: String, folder: String, url: URL, size: Int, changed, made: Date }
    private struct Folder { let path: String, name: String, inside: [Folder] }
    /// What was read of a file. It counts as long as size and date of the file are the same. `clock` is what the camera's clock showed, from the year to
    /// the second: as a moment it would be another day once this Mac is in another time zone.
    struct Entry: Codable, Equatable, Sendable { let size: Int, changed: Date, width, height: Int, clock: [Int]?, isScreenshot: Bool }

    /// Everyone who asks while the first look is under way waits for it.
    private func look(again: Bool = false) async -> Listing {
        let (known, running) = lock.withLock { () -> (Listing?, Task<Listing, Never>?) in
            if !again, let listing { return (listing, nil) }
            if let work = self.work { return (nil, work) }
            let new = Task.detached(priority: .userInitiated) { [self] in
                // It keeps many threads busy, so it does not take one of the `hands` either.
                await withCheckedContinuation { done in DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: self.lookNow()) } }
            }
            self.work = new
            return (nil, new)
        }
        if let known { return known }
        return await running?.value ?? Listing()
    }
    private func lookNow() -> Listing {
        lock.withLock { now = Look() }
        let old = lock.withLock { listing }
        // While its disk is away, what was there is still the best answer. Never an empty one that would stay when the disk is back.
        let new = isThere ? read() : nil, isStillThere = isThere
        return lock.withLock {
            now = nil; work = nil
            guard let new, isStillThere else { return old ?? Listing() }
            for (id, entry) in old?.entries ?? [:] { if let other = new.entries[id], other.size != entry.size || other.changed != entry.changed { changed.insert(id) } }
            listing = new
            return new
        }
    }

    private func read() -> Listing {
        var files: [File] = []
        let tree = walk(root, "", &files)
        let known = remembered(), fresh = Fresh(), unknown = files.filter { file in known[file.id].map { $0.size != file.size || $0.changed != file.changed } ?? true }
        lock.withLock { now = Look(done: files.count - unknown.count, all: files.count) }
        // What was read is remembered now and then: a first look at a large folder takes minutes, and whoever quits meanwhile goes on from there.
        let step = 4000
        for start in stride(from: 0, to: unknown.count, by: step) {
            let some = unknown[start..<min(start + step, unknown.count)]
            DispatchQueue.concurrentPerform(iterations: some.count) { i in
                let file = some[start + i]
                autoreleasepool { fresh.add(Self.entry(of: file), for: file.id) }
                lock.withLock { now?.done += 1 }
            }
            if start + step < unknown.count { remember(known.merging(fresh.entries) { $1 }) }
        }
        lock.withLock { looked = unknown.count }

        var result = Listing()
        let calendar = Calendar(identifier: .gregorian)
        for file in files {
            guard let entry = fresh.entries[file.id] ?? (fresh.asked.contains(file.id) ? nil : known[file.id]) else { continue }  // no picture after all
            result.entries[file.id] = entry
            let photo = Photo(id: file.id, width: entry.width, height: entry.height, date: entry.clock.flatMap { Self.date($0, calendar) } ?? file.made)
            result.photos.append(photo); result.folders[file.folder, default: []].append(photo)
            if !entry.isScreenshot { result.dated.append(photo) }
        }
        if !files.isEmpty, result.entries != known { remember(result.entries) }
        func sorted(_ photos: [Photo]) -> [Photo] { photos.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
        result.photos = sorted(result.photos); result.dated = sorted(result.dated); result.folders = result.folders.mapValues(sorted)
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

    // MARK: Finding photos again

    func edited() async -> Set<String> { lock.withLock { defer { changed = [] }; return changed } }

    /// A photo that is not where it was, but once in the folder under the same name, as large and taken at the same time, is the same one.
    func find(_ photos: [Photo]) async -> [String: Photo]? {
        guard await authorize() else { return nil }
        let listing = await look(), there = Dictionary(listing.photos.map { ($0.id, $0) }) { a, _ in a }
        var found: [String: Photo] = [:], gone: [Photo] = []
        for photo in photos {
            if let now = there[photo.id] { found[photo.id] = now; continue }
            // In no album, but there: a RAW file beside its JPEG, or one that came after the last look.
            let read = await onHand { () -> Entry? in self.file(photo.id).flatMap { Self.entry(of: File(id: photo.id, folder: "", url: $0, size: 0, changed: .distantPast, made: photo.date)) } } ?? nil
            if let read { found[photo.id] = Photo(id: photo.id, width: read.width, height: read.height, date: photo.date) } else { gone.append(photo) }
        }
        if gone.isEmpty { return found }
        func name(_ id: String) -> String { (id as NSString).lastPathComponent }
        let names = Set(gone.map { name($0.id) }), held = Set(photos.map(\.id))
        // What the book holds already is another photo: none may be there twice.
        let same = Dictionary(grouping: listing.photos.filter { names.contains(name($0.id)) && !held.contains($0.id) }) { name($0.id) }
        var again: [String: [(old: String, new: Photo)]] = [:]
        for photo in gone {
            let all = (same[name(photo.id)] ?? []).filter { $0.width == photo.width && $0.height == photo.height && Self.isSameTime($0.date, photo.date) }
            if all.count == 1 { again[all[0].id, default: []].append((photo.id, all[0])) }
        }
        for match in again.values where match.count == 1 { found[match[0].old] = match[0].new }
        return found
    }
    /// Books from before took the time where the camera was, or on a Mac in another time zone, for the date: full quarters of an hour apart, less than a day or so.
    private static func isSameTime(_ a: Date, _ b: Date) -> Bool {
        let apart = abs(a.timeIntervalSince(b)), rest = apart.truncatingRemainder(dividingBy: 900)
        return apart <= 27 * 3600 && min(rest, 900 - rest) < 1
    }

    /// The folder an album stands for: "Trips/" is what lies in "Trips" beside its sub-folders, and "/" what lies in the chosen folder itself.
    private static func folder(of album: String) -> String { album.hasSuffix("/") ? String(album.dropLast()) : album }

    /// By name, as the Finder sorts. Not into packages: a library of Apple Photos in the folder is not a folder of photos. Links are not followed.
    private func walk(_ url: URL, _ path: String, _ files: inout [File]) -> Folder {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isRegularFileKey, .contentTypeKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        var inside: [Folder] = [], raws: [File] = [], names: Set<String> = []
        /// The same for both files of a pair.
        func stem(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent.lowercased() }
        for item in ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? [])
            .sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            guard let facts = try? item.resourceValues(forKeys: keys) else { continue }
            let id = path.isEmpty ? item.lastPathComponent : path + "/" + item.lastPathComponent
            if facts.isDirectory == true { if facts.isPackage != true, item.pathExtension != "photoslibrary" { inside.append(walk(item, id, &files)) } }
            else if facts.isRegularFile == true, facts.contentType?.conforms(to: .image) == true {
                let changed = facts.contentModificationDate ?? .distantPast
                let file = File(id: id, folder: path, url: item, size: facts.fileSize ?? 0, changed: changed, made: facts.creationDate ?? changed)
                if facts.contentType?.conforms(to: .rawImage) == true { raws.append(file) } else { files.append(file); names.insert(stem(item)) }
            }
        }
        // A camera that keeps both writes the same picture twice; the JPEG or HEIC is the one it has finished. A RAW file alone is a photo.
        files += raws.filter { !names.contains(stem($0.url)) }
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
        // An iPhone and a Mac write it there, and it stays when the file is exported.
        let isScreenshot = (exif?[kCGImagePropertyExifUserComment] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)) == "Screenshot"
        return Entry(size: file.size, changed: file.changed, width: isTurned ? h : w, height: isTurned ? w : h, clock: (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap(clock), isScreenshot: isScreenshot)
    }
    private static func properties(_ url: URL) -> [CFString: Any]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any]
    }
    /// The six numbers of "2025:07:03 14:05:09". A camera that does not know the time writes zeros.
    static func clock(_ text: String) -> [Int]? {
        guard let m = text.prefixMatch(of: #/(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)/#), let year = Int(m.1), let month = Int(m.2), let day = Int(m.3), let hour = Int(m.4), let minute = Int(m.5), let second = Int(m.6),
              year > 1800, (1...12).contains(month), (1...31).contains(day) else { return nil }
        return [year, month, day, hour, minute, second]
    }
    /// That time on this Mac, wherever the camera was. The offset a phone writes beside it is left alone: a day abroad stays the day it was there, and the photos of a
    /// camera, which writes none, stay in order with those of the phone.
    static func date(_ clock: [Int], _ calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        guard clock.count == 6 else { return nil }
        return calendar.date(from: DateComponents(year: clock[0], month: clock[1], day: clock[2], hour: clock[3], minute: clock[4], second: clock[5]))
    }

    // MARK: Remembering it

    /// One file for each folder, named after its path.
    var memoryFile: URL { memory.appending(path: SHA256.hash(data: Data(root.path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".plist") }
    /// One with another number, or without one as in the first versions, counts as none. It changes with what `Entry` means.
    private struct Memory: Codable { var version = Self.now, entries: [String: Entry]; static let now = 2 }
    private func remembered() -> [String: Entry] {
        guard let data = try? Data(contentsOf: memoryFile), let memory = try? PropertyListDecoder().decode(Memory.self, from: data), memory.version == Memory.now else { return [:] }
        return memory.entries
    }
    /// When that fails, the next start only takes longer.
    private func remember(_ entries: [String: Entry]) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? FileManager.default.createDirectory(at: memory, withIntermediateDirectories: true)
        try? encoder.encode(Memory(entries: entries)).write(to: memoryFile, options: .atomic)
    }

    // MARK: Pictures

    /// nil when the photo is not there: moved, deleted, or from another place, such as Apple Photos. Never outside the folder.
    private func file(_ id: String) -> URL? {
        if id.split(separator: "/").contains("..") { return nil }
        let url = root.appending(path: id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The whole folder may be away for a while, with its disk.
    func missing(_ ids: Set<String>) async -> Set<String> {
        guard await authorize() else { return [] }
        return await onHand { ids.filter { self.file($0) == nil } } ?? []
    }

    func image(_ id: String, pixels: Int) async throws -> CGImage {
        try Task.checkCancellation()
        let found = await onHand { () -> (isThere: Bool, image: CGImage?) in
            guard let url = self.file(id) else { return (false, nil) }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return (true, nil) }
            // Up to this size nobody can tell the two apart: it is for the screen, or for a look at what a photo shows.
            return (true, (pixels <= 800 ? Self.ready(source, pixels) : nil) ?? Self.picture(source, pixels))
        }
        guard let found else { throw CancellationError() }
        guard found.isThere else { throw LibraryError(errorDescription: String(localized: "A photo is not in your folder: \(id)")) }
        guard let image = found.image else { throw LibraryError(errorDescription: String(localized: "A photo could not be read: \(id)")) }
        return image
    }
    func quick(_ id: String, pixels: Int) async -> CGImage? {
        if Task.isCancelled { return nil }
        return await onHand { () -> CGImage? in
            guard let url = self.file(id), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return Self.ready(source, pixels) ?? Self.picture(source, pixels)
        } ?? nil
    }
    /// Developing a RAW file takes a second. The small picture in it is good enough, if it is not too small and shows the same part.
    private static func ready(_ source: CGImageSource, _ pixels: Int) -> CGImage? {
        guard let type = CGImageSourceGetType(source) as String?, UTType(type)?.conforms(to: .rawImage) == true, let ready = picture(source, pixels, isReady: true) else { return nil }
        guard let p = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        /// It is upright, and the file may not be.
        func length(_ a: Int, _ b: Int) -> Double { Double(max(a, b)) / Double(max(min(a, b), 1)) }
        guard max(ready.width, ready.height) >= pixels, abs(length(ready.width, ready.height) / length(w, h) - 1) < 0.03 else { return nil }
        return ready
    }
    /// Upright, and no larger than asked for. `isReady` takes the small picture that lies in the file.
    private static func picture(_ source: CGImageSource, _ pixels: Int, isReady: Bool = false) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            (isReady ? kCGImageSourceCreateThumbnailFromImageIfAbsent : kCGImageSourceCreateThumbnailFromImageAlways): true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
    }

    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? {
        guard let gps = await onHand({ () -> [CFString: Any]? in self.file(id).flatMap { Self.properties($0)?[kCGImagePropertyGPSDictionary] as? [CFString: Any] } }) ?? nil,
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double, let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        let isSouth = gps[kCGImagePropertyGPSLatitudeRef] as? String == "S", isWest = gps[kCGImagePropertyGPSLongitudeRef] as? String == "W"
        return (isSouth ? -latitude : latitude, isWest ? -longitude : longitude)
    }

    /// The camera's clock showed the time there already.
    func clocks(_ photos: [Photo]) async -> Clocks { .home }

    /// A file has no such mark.
    func favourites() async -> Set<String> { [] }
}
