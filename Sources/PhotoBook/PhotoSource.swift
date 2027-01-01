import AppKit
import BookCore
import Observation

/// Apple Photos or a folder, whichever the person has chosen: one place at a time, for all books. The choice is kept in the settings.
@Observable final class PhotoSource: PhotoLibrary, @unchecked Sendable {
    enum Place: Equatable { case applePhotos, folder(URL) }
    private(set) var place: Place

    static let path = "photoFolder", mark = "photoFolderMark"
    private let settings: UserDefaults
    private let memory: URL
    private let lock = NSLock()
    @ObservationIgnored private var library: PhotoLibrary

    /// `memory` is where the app remembers what lies in a folder.
    init(settings: UserDefaults = .standard, memory: URL) {
        self.settings = settings; self.memory = memory
        let found = Self.find(settings, memory)
        place = found.place; library = found.library
    }
    /// For a test: stands before this library as if it were the chosen place.
    init(_ library: PhotoLibrary, place: Place = .applePhotos, settings: UserDefaults, memory: URL) {
        self.settings = settings; self.memory = memory; self.place = place; self.library = library
    }

    var folder: URL? { if case .folder(let url) = place { url } else { nil } }

    /// Only before a photo has been shown: the rest of the app keeps what it knows of photos by their ids. Later it is `Workbench` that changes.
    func choose(_ place: Place) { Self.remember(place, in: settings); findAgain() }

    // MARK: The choice

    static func remember(_ place: Place, in settings: UserDefaults) {
        settings.removeObject(forKey: path); settings.removeObject(forKey: mark)
        guard case .folder(let url) = place else { return }
        settings.set(url.path, forKey: path)
        if let data = bookmark(url) { settings.set(data, forKey: mark) }
    }
    /// macOS finds the folder by this also under another name. In the sandbox it is what lets the app in again after a restart, for reading only.
    private static func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: isSandboxed ? [.withSecurityScope, .securityScopeAllowOnlyReadAccess] : [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }
    private static let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    /// A folder that is not there stays the choice: its disk may come back.
    private static func find(_ settings: UserDefaults, _ memory: URL) -> (place: Place, library: PhotoLibrary) {
        guard let known = settings.string(forKey: path) else { return (.applePhotos, ApplePhotos()) }
        var isOld = false
        let options: URL.BookmarkResolutionOptions = isSandboxed ? [.withSecurityScope, .withoutUI, .withoutMounting] : [.withoutUI, .withoutMounting]
        guard let data = settings.data(forKey: mark), let folder = try? URL(resolvingBookmarkData: data, options: options, relativeTo: nil, bookmarkDataIsStale: &isOld) else {
            let folder = URL(filePath: known, directoryHint: .isDirectory)
            return (.folder(folder), FolderPhotos(folder, memory: memory))
        }
        let isScoped = isSandboxed && folder.startAccessingSecurityScopedResource()
        if folder.path != known { settings.set(folder.path, forKey: path) }
        if isOld, let new = bookmark(folder) { settings.set(new, forKey: mark) }
        return (.folder(folder), FolderPhotos(folder, memory: memory, isScoped: isScoped))
    }
    private func findAgain() { take(Self.find(settings, memory)) }
    private func take(_ found: (place: Place, library: PhotoLibrary)) {
        lock.withLock { library = found.library }
        if place != found.place { place = found.place }
    }

    // MARK: Asking the person

    /// A check never opens a dialog.
    @MainActor static func askForFolder(_ now: URL?) -> URL? {
        #if CHECKS
        return nil
        #else
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.message = String(localized: "Choose the folder with your photos. It is only read, never changed. All your books take their photos from one place at a time: while it is this folder, those from Apple Photos or another folder are missing.")
        panel.prompt = String(localized: "Use Folder")
        panel.directoryURL = now?.deletingLastPathComponent()
        return panel.runModal() == .OK ? panel.url : nil
        #endif
    }
    @MainActor static func confirmApplePhotos() -> Bool {
        #if CHECKS
        return false
        #else
        let alert = NSAlert()
        alert.messageText = String(localized: "Take All Photos from Apple Photos?")
        alert.informativeText = String(localized: "All your books take their photos from one place at a time. Those from your folder are missing until you choose it again. Your books and your folder stay as they are. Undo starts anew.")
        alert.addButton(withTitle: String(localized: "Use Apple Photos"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
        #endif
    }

    // MARK: The library

    private var now: PhotoLibrary { lock.withLock { library } }

    func authorize() async -> Bool {
        if await now.authorize() { return true }
        guard folder != nil else { return false }
        // The folder may have another name by now. Until it is there, the old one stays, with all it knows.
        let found = Self.find(settings, memory)
        guard found.place != .applePhotos, await found.library.authorize() else { return false }
        await MainActor.run { take(found) }
        return true
    }
    func albums() async -> [Album] { await now.albums() }
    func photos(in album: String?) async -> [Photo] { await now.photos(in: album) }
    func photos(from: Date, to: Date) async -> [Photo] { await now.photos(from: from, to: to) }
    func years() async -> [Int] { await now.years() }
    func image(_ id: String, pixels: Int) async throws -> CGImage { try await now.image(id, pixels: pixels) }
    func quick(_ id: String, pixels: Int) async -> CGImage? { await now.quick(id, pixels: pixels) }
    func coordinates(_ id: String) async -> (latitude: Double, longitude: Double)? { await now.coordinates(id) }
    func clocks(_ photos: [Photo]) async -> Clocks { await now.clocks(photos) }
    func favourites() async -> Set<String> { await now.favourites() }
    func find(_ photos: [Photo]) async -> [String: Photo]? { await now.find(photos) }
    func edited() async -> Set<String> { await now.edited() }
    func missing(_ ids: Set<String>) async -> Set<String> { await now.missing(ids) }

    /// Whether the date of a photo is the camera's. A file without one has that of the file, which is good enough for sorting.
    func isDateKnown(_ id: String) async -> Bool { await (now as? FolderPhotos)?.isDateKnown(id) ?? true }

    /// How far the look at a folder has come; nil when there is none under way.
    var looking: FolderPhotos.Look? { (now as? FolderPhotos)?.looking }
}
