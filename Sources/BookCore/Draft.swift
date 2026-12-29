import Foundation

/// An album that goes into a month.
public struct Source: Sendable {
    public let name: String
    public let photos: [Photo]
    public init(name: String, photos: [Photo]) {
        self.name = name.trimmingCharacters(in: .whitespaces)
        self.photos = photos.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
    /// Everything of a month, not a trip; without a name it comes from the library by date.
    public var isCameraRoll: Bool { ["", "camera roll"].contains(name.lowercased()) }
}

/// "7-July", "10 - Oktober" and " 11 -  Novemeber" are months; "2021" and "1. Den" are not.
public func monthNumber(_ folderName: String) -> Int? {
    guard let match = folderName.wholeMatch(of: #/\s*(\d{1,2})\s*-.*/#), let n = Int(match.1) else { return nil }
    return (1...12).contains(n) ? n : nil
}

/// The language of the app, "en", "de", "cs", "fr", "it" or "es". Whatever the app writes by itself, also into a new book, is in this one. Tests always run in English.
public let appLanguage = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"

/// Not the Mac's own region, so that a book looks the same wherever it was made.
func locale(_ language: String) -> Locale { Locale(identifier: ["de": "de_DE", "cs": "cs_CZ", "fr": "fr_FR", "it": "it_IT", "es": "es_ES"][language] ?? "en_GB") }

func format(_ date: Date, _ pattern: String, in language: String = appLanguage) -> String {
    let f = DateFormatter()
    f.locale = locale(language)
    f.dateFormat = pattern
    return f.string(from: date)
}

/// As they stand alone, with a capital letter in every language.
public let monthNames: [String] = {
    let f = DateFormatter()
    f.locale = locale(appLanguage)
    return f.standaloneMonthSymbols.map(\.capitalized)
}()

public func monthTitle(year: Int, month: Int) -> String { dated(monthNames[month - 1], String(year)) }

/// "July 2025", "Summer 2025"; "Julio de 2025".
func dated(_ text: String, _ year: String, in language: String = appLanguage) -> String { language == "es" ? "\(text) de \(year)" : "\(text) \(year)" }

/// "Jul" for "July" and "čvc" for "července", in all languages: a book keeps the names it was made with. Other words stay as they are.
public func shortMonth(_ word: String) -> String { shortMonths[word] ?? word }
private let shortMonths: [String: String] = {
    var all: [String: String] = [:]
    for language in ["en", "de", "cs", "fr", "it", "es"] {
        let f = DateFormatter()
        f.locale = locale(language)
        for month in 0..<12 {
            // The first three letters of "červen" and "červenec" are the same, and those of "juin" and "juillet". No full stop, as in the others.
            let short = ["cs", "fr"].contains(language) ? f.shortStandaloneMonthSymbols[month].replacing(".", with: "") : String(f.standaloneMonthSymbols[month].prefix(3))
            for name in [f.standaloneMonthSymbols[month], f.monthSymbols[month]] { all[name] = short; all[name.capitalized] = short.capitalized }
        }
    }
    return all
}()

/// "3 July", "3–9 July" or "30 June – 2 July"; "3.–9. Juli", "3.–9. července", "1er–9 juillet", "3–9 luglio" and "3–9 de julio".
func days(_ first: Date, _ last: Date, in language: String = appLanguage) -> String {
    func number(_ date: Date) -> String {
        let day = format(date, "d")
        return switch language { case "de", "cs": day + "."; case "fr" where day == "1": "1er"; default: day }
    }
    func whole(_ date: Date) -> String { "\(number(date)) \(language == "es" ? "de " : "")\(format(date, "MMMM", in: language))" }
    if whole(first) == whole(last) { return whole(last) }
    return format(first, "M") == format(last, "M") ? "\(number(first))–\(whole(last))" : "\(whole(first)) – \(whole(last))"
}

func tripTitle(_ name: String, _ photos: [Photo]) -> String {
    guard let first = photos.map(\.date).min(), let last = photos.map(\.date).max() else { return name }
    return "\(name) · \(days(first, last))"
}

private func daysTitle(_ photos: [Photo], in chapter: String?) -> String {
    let dates = photos.map(\.date).filter { $0 != .distantPast }
    guard let first = dates.min(), let last = dates.max(), days(first, last) != chapter else { return "" }
    return days(first, last)
}

/// Splits photos (sorted by date) into pages of about `target`, preferring to break where time passed.
func splitIntoPages(_ photos: [Photo], target: Int) -> [[Photo]] {
    let n = photos.count
    if n == 0 { return [] }
    let t = Double(target), biggest = Int(t * 1.6)
    var best = [0.0] + Array(repeating: Double.infinity, count: n)
    var cut = Array(repeating: 0, count: n + 1)
    for end in 1...n {
        for start in max(0, end - biggest)..<end {
            var cost = best[start] + pow(Double(end - start) - t, 2) / t
            if end - start == 1 { cost += 3 }
            if start > 0 {
                let minutes = photos[start].date.timeIntervalSince(photos[start - 1].date) / 60
                cost -= 1.5 * min(1, log10(1 + max(0, minutes)) / 3)
            }
            if cost < best[end] { best[end] = cost; cut[end] = start }
        }
    }
    var pages: [[Photo]] = [], end = n
    while end > 0 { pages.append(Array(photos[cut[end]..<end])); end = cut[end] }
    return pages.reversed()
}

/// First version of a month: opening page, trips by date, camera roll last. Positions are not set yet.
/// `chapter` is its name in a book of its own; there the first page after the opening one only says which days these are.
public func draft(year: Int, month: Int, chapter: String? = nil, sources: [Source], aside: Set<String>, opener: String?) -> MonthBook {
    var book = MonthBook(year: year, month: month)
    var used: Set<String> = []
    let first = { (s: Source) in s.photos.first?.date ?? .distantFuture }
    let ordered = sources.filter { !$0.isCameraRoll }.sorted { first($0) < first($1) } + sources.filter(\.isCameraRoll)
    let openerPhoto = sources.flatMap(\.photos).first { $0.id == opener }
    book.pages = [Page(style: .month, title: chapter ?? monthTitle(year: year, month: month), photos: openerPhoto.map { [$0] } ?? [])]
    if let openerPhoto { used.insert(openerPhoto.id) }
    for source in ordered {
        let fresh = source.photos.filter { used.insert($0.id).inserted }
        book.aside += fresh.filter { aside.contains($0.id) }
        let kept = source.photos.filter { !aside.contains($0.id) }
        var split = splitIntoPages(fresh.filter { !aside.contains($0.id) }, target: source.isCameraRoll ? 11 : 6)
        if chapter != nil || source.name.isEmpty, openerPhoto == nil, book.pages.count == 1, let first = split.first {
            // A day has few photos: the opening page takes some of them instead of staying empty.
            let part = split.count == 1 ? (first.count + 1) / 2 : first.count
            book.pages[0] = Page(style: .month, title: book.pages[0].title, photos: Array(first[..<part]))
            split = (part < first.count ? [Array(first[part...])] : []) + split.dropFirst()
        }
        for (i, photos) in split.enumerated() {
            let title = i > 0 ? "" : chapter != nil ? daysTitle(kept, in: chapter) : source.isCameraRoll ? source.name : tripTitle(source.name, kept)
            book.pages.append(Page(title: title, photos: photos))
        }
    }
    return book
}

/// Near-identical shots of one album: returns all but the best of each cluster.
public func nearIdentical(_ photos: [Photo], quality: [String: Double], favourites: Set<String> = [], distance: (Photo, Photo) -> Double?) -> Set<String> {
    Set(twins(photos, quality: quality, favourites: favourites, distance: distance).keys)
}

/// For every photo to leave out, the one that stays instead.
/// Within 3 minutes "the same scene" is enough. Further apart only a copy of the same picture counts
/// (an edited version saved later); then the original stays, because it has the right date.
/// A favourite stays before all others, whatever its quality and date; of several favourites the best one.
/// `distance` is nil when two photos could not be compared; those are never set aside.
func twins(_ photos: [Photo], quality: [String: Double], favourites: Set<String>, distance: (Photo, Photo) -> Double?) -> [String: Photo] {
    let burst: TimeInterval = 180
    var clusters: [[Photo]] = []
    for photo in photos.sorted(by: { $0.date < $1.date }) {
        let home = clusters.lastIndex { cluster in
            func closer(_ other: Photo, than limit: Double) -> Bool { (distance(other, photo) ?? .infinity) < limit }
            let near = cluster.filter { photo.date.timeIntervalSince($0.date) <= burst }
            return near.allSatisfy { closer($0, than: sameSceneLimit) }
                && (near.count == cluster.count || cluster.contains { closer($0, than: samePictureLimit) })
        }
        if let home { clusters[home].append(photo) } else { clusters.append([photo]) }
    }
    var twins: [String: Photo] = [:]
    for cluster in clusters {
        let early = cluster.filter { $0.date.timeIntervalSince(cluster[0].date) <= burst }, loved = cluster.filter { favourites.contains($0.id) }
        let earlyLoved = early.filter { favourites.contains($0.id) }
        let best = (!earlyLoved.isEmpty ? earlyLoved : !loved.isEmpty ? loved : early)
            .max { quality[$0.id, default: 0] < quality[$1.id, default: 0] }!
        for photo in cluster where photo.id != best.id { twins[photo.id] = best }
    }
    return twins
}

/// The same across all albums of a month: a copy in the camera roll goes, the trip keeps its photo.
public func nearIdentical(in sources: [Source], quality: [String: Double], favourites: Set<String> = [], distance: (Photo, Photo) -> Double?) -> Set<String> {
    Set(twins(in: sources, quality: quality, favourites: favourites, distance: distance).keys)
}

func twins(in sources: [Source], quality: [String: Double], favourites: Set<String>, distance: (Photo, Photo) -> Double?) -> [String: Photo] {
    let inTrips = Set(sources.filter { !$0.isCameraRoll }.flatMap(\.photos))
    let all = inTrips.union(sources.flatMap(\.photos))
    let ranked = Dictionary(uniqueKeysWithValues: all.map { ($0.id, quality[$0.id, default: 0] + (inTrips.contains($0) ? 10 : 0)) })
    return twins(Array(all), quality: ranked, favourites: favourites, distance: distance)
}

// Measured on 92 photos of July 2025. Minutes apart: same shot 0.06-0.27, different pictures from 0.30.
// Hours or weeks apart: an edited copy 0.06, different pictures from 0.11.
let sameSceneLimit = 0.28
let samePictureLimit = 0.08

/// The month's opening picture: the best landscape photo of a trip, or of the camera roll if no trip has one. Without any landscape
/// photo the best upright one. Among photos of the right shape a favourite comes first.
/// It is not repeated inside the trip, so only albums with at least 4 photos give one away.
public func chooseOpener(_ sources: [Source], aside: Set<String>, quality: [String: Double], favourites: Set<String> = []) -> String? {
    func best(_ group: [Source], _ shapes: ClosedRange<Double>, loved: Bool) -> String? {
        group.map { $0.photos.filter { !aside.contains($0.id) } }.filter { $0.count >= 4 }.joined()
            .filter { shapes.contains($0.aspect) && (!loved || favourites.contains($0.id)) }
            .max { quality[$0.id, default: 0] < quality[$1.id, default: 0] }?.id
    }
    let trips = sources.filter { !$0.isCameraRoll }, roll = sources.filter(\.isCameraRoll)
    func opener(_ shapes: ClosedRange<Double>) -> String? {
        best(trips, shapes, loved: true) ?? best(roll, shapes, loved: true) ?? best(trips, shapes, loved: false) ?? best(roll, shapes, loved: false)
    }
    return opener(1.2...2) ?? opener(0.5...1.2)
}
