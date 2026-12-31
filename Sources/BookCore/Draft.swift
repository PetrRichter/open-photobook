import Foundation

/// An album that goes into a month.
public struct Source: Sendable {
    public let name: String
    public let photos: [Photo]
    let clocks: Clocks
    public init(name: String, photos: [Photo], clocks: Clocks = .home) {
        self.name = name.trimmingCharacters(in: .whitespaces); self.clocks = clocks
        self.photos = photos.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
    /// Everything of a month, not a trip; without a name it comes from the library by date.
    public var isCameraRoll: Bool { name.isEmpty || Self.isCameraRoll(name) }
    /// Also the title of its first page.
    public static func isCameraRoll(_ name: String) -> Bool { name.lowercased() == "camera roll" }
    func filter(_ isWanted: (Photo) -> Bool) -> Source { Source(name: name, photos: photos.filter(isWanted), clocks: clocks) }
    /// Without photos that have no date.
    fileprivate func dates(_ photos: [Photo]) -> [Date] { photos.filter { $0.date != .distantPast }.map(clocks.date) }
}

/// "7-July", "10 - Oktober" and " 11 -  Novemeber" are months; "2021", "1. Den", "3-Day Hike" and "1 - Paris" are not. The first three letters of the
/// month's name, in any language of the app, are enough.
public func monthNumber(_ folderName: String) -> Int? {
    guard let match = folderName.wholeMatch(of: #/\s*(\d{1,2})\s*-\s*(.*)/#), let n = Int(match.1), (1...12).contains(n) else { return nil }
    return monthBeginnings[n - 1].contains(beginning(String(match.2))) ? n : nil
}
private func beginning(_ word: String) -> String { String(word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).prefix(3)) }
private let monthBeginnings: [Set<String>] = (0..<12).map { month in
    Set(["en", "de", "cs", "fr", "it", "es"].map { beginning(formatter($0).standaloneMonthSymbols[month]) })
}

/// The language of the app, "en" (also for American spelling, "en-US"), "de", "cs", "fr", "it" or "es". Whatever the app writes by itself, also into a new book, is in this one. Tests always run in English.
public let appLanguage = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"

/// Not the Mac's own region, so that a book looks the same wherever it was made.
func locale(_ language: String) -> Locale { Locale(identifier: ["de": "de_DE", "cs": "cs_CZ", "fr": "fr_FR", "it": "it_IT", "es": "es_ES"][language] ?? "en_GB") }

private func formatter(_ language: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = locale(language)
    f.calendar = bookCalendar
    return f
}
func format(_ date: Date, _ pattern: String, in language: String = appLanguage) -> String {
    let f = formatter(language)
    f.dateFormat = pattern
    return f.string(from: date)
}

/// As they stand alone, with a capital letter in every language.
public let monthNames: [String] = formatter(appLanguage).standaloneMonthSymbols.map(\.capitalized)

public func monthTitle(year: Int, month: Int) -> String { dated(monthNames[month - 1], String(year)) }

/// "July 2025", "Summer 2025"; "Julio de 2025".
func dated(_ text: String, _ year: String, in language: String = appLanguage) -> String { language == "es" ? "\(text) de \(year)" : "\(text) \(year)" }

/// "Jul" for "July" and "čvc" for "července", in all languages: a book keeps the names it was made with. Other words stay as they are.
public func shortMonth(_ word: String) -> String { shortMonths[word] ?? word }
private let shortMonths: [String: String] = {
    var all: [String: String] = [:]
    for language in ["en", "de", "cs", "fr", "it", "es"] {
        let f = formatter(language)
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

/// The same with the years where there are two: "28 December 2025 – 3 January 2026".
func span(_ first: Date, _ last: Date) -> String {
    let years = [first, last].map { format($0, "y") }
    return years[0] == years[1] ? days(first, last) : "\(dated(days(first, first), years[0])) – \(dated(days(last, last), years[1]))"
}

func tripTitle(_ name: String, _ photos: [Photo], clocks: Clocks = .home) -> String {
    let dates = Source(name: name, photos: [], clocks: clocks).dates(photos)
    guard let first = dates.min(), let last = dates.max() else { return name }
    return "\(name) · \(span(first, last))"
}

private func daysTitle(_ dates: [Date], in chapter: String) -> String {
    guard let first = dates.min(), let last = dates.max(), days(first, last) != chapter else { return "" }
    return span(first, last)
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

/// What a chapter of a book of one's own is made of; its name alone does not tell.
struct Part {
    let name: String
    /// All of an album, whose days are worth saying. A chapter by dates says them in its name.
    var isWhole = true
    /// Its photos come from the library, not from an album.
    var isByDate = false
    init(name: String, isWhole: Bool = true, isByDate: Bool = false) { self.name = name; self.isWhole = isWhole; self.isByDate = isByDate }
    init(_ chapter: OwnBook.Chapter) { self.init(name: chapter.name, isWhole: chapter.from == nil && chapter.to == nil, isByDate: chapter.album == nil) }
}

private func photosOnPage(_ count: Int, isByDate: Bool, isCameraRoll: Bool) -> Int { isByDate ? (count > 40 ? 11 : 6) : isCameraRoll ? 11 : 6 }

/// About how many pages `YearBook.fill` will make for these chapters, before a photo was looked at. Of what came over the years about one in twelve is near-identical to
/// another one. `photos` are those of each chapter; one that several have counts in the first.
public func likelyPages(_ chapters: [OwnBook.Chapter], photos: [[Photo]], clocks: Clocks = .home) -> Int {
    var used: Set<String> = [], pages = 0
    for (chapter, all) in zip(chapters, photos) {
        let photos = all.filter { used.insert($0.id).inserted }
        if photos.isEmpty { continue }
        let source = Source(name: chapter.name, photos: photos, clocks: clocks), dates = source.dates(photos)
        let time = (dates.max() ?? .distantPast).timeIntervalSince(dates.min() ?? .distantPast), kept = Int((Double(photos.count) * 0.92).rounded())
        let target = photosOnPage(kept, isByDate: chapter.album == nil && time > 14 * 86_400, isCameraRoll: source.isCameraRoll)
        let made = 1 + Int((Double(kept) / Double(target)).rounded())
        pages += made + made % 2  // each chapter begins on a left page
    }
    return pages
}

/// Photos that belong together, with the title of their first page.
private typealias Group = (title: String, photos: [Photo])

/// The photos of one album page by page, with a title where one begins. `photos` are those to place, `kept` all that are in the book.
private func pages(of source: Source, _ photos: [Photo], kept: [Photo], in part: Part?, afterTrips: Bool = false) -> [Group] {
    let (groups, target) = groups(of: source, photos, kept: kept, in: part, afterTrips: afterTrips)
    return groups.flatMap { group in splitIntoPages(group.photos, target: target).enumerated().map { ($0.offset == 0 ? group.title : "", $0.element) } }
}

/// The same before it is known how many go on a page; `target` is how many do when nobody wished for a number of pages. `afterTrips`: the photos of a month by date that are in
/// none of its trips. Their first page says which days these are, or it would look like another one of the last trip.
private func groups(of source: Source, _ photos: [Photo], kept: [Photo], in part: Part?, afterTrips: Bool) -> (groups: [Group], target: Int) {
    let day = 86_400.0, dates = source.dates(kept), time = (dates.max() ?? .distantPast).timeIntervalSince(dates.min() ?? .distantPast)
    // What was taken over some weeks is no trip, and more goes on a page. A quiet time has more pages instead of crowded ones.
    let isByDate = part.map { $0.isByDate && time > 14 * day } ?? source.name.isEmpty, target = photosOnPage(photos.count, isByDate: isByDate, isCameraRoll: source.isCameraRoll)
    var groups: [Group] = []
    if let part, !part.isWhole, time > 31 * day {
        // A whole year in one chapter: its months are the only thing that divides it.
        var month: Int?
        for photo in photos {
            let new = photo.date == .distantPast ? month : bookCalendar.component(.month, from: source.clocks.date(photo))
            if groups.isEmpty || new != month && month != nil { groups.append((new.map { monthNames[$0 - 1] } ?? "", [])) }
            else if month == nil, let new { groups[0].title = monthNames[new - 1] }  // before it only photos without a date
            month = new
            groups[groups.count - 1].photos.append(photo)
        }
    } else {
        let title = if let part { part.isWhole ? daysTitle(dates, in: part.name) : "" } else if afterTrips, source.name.isEmpty { daysTitle(dates, in: "") } else { source.isCameraRoll ? source.name : tripTitle(source.name, kept, clocks: source.clocks) }
        groups = [(title, photos)]
    }
    return (groups, target)
}

/// A month begins on a left page, so an odd number of pages leaves an empty one at its end, which is paid for too. The fullest page becomes two instead, where the
/// most time passed; `first` is the first one that may. Without a page of at least six photos everything stays as it is.
private func evenOut(_ pages: inout [Page], from first: Int, beside others: Int = 0) {
    guard (pages.count + others) % 2 == 1 else { return }
    /// Where a page would be divided, and how long nothing was taken there.
    func cut(_ page: Page) -> (at: Int, time: Double) {
        let dates = page.placed.map(\.photo.date), count = dates.count
        let gaps = (2...count - 2).map { (at: $0, time: dates[$0].timeIntervalSince(dates[$0 - 1])) }
        return gaps.max { ($0.time, -abs(2 * $0.at - count)) < ($1.time, -abs(2 * $1.at - count)) }!
    }
    let full = pages.indices.dropFirst(first).filter { pages[$0].placed.count >= 6 }.map { (index: $0, count: pages[$0].placed.count, cut: cut(pages[$0])) }
    guard let (at, count, (cut, _)) = full.max(by: { ($0.count, $0.cut.time) < ($1.count, $1.cut.time) }) else { return }
    let photos = pages[at].placed.map(\.photo)
    pages[at].placed.removeLast(count - cut)
    pages.insert(Page(photos: Array(photos[cut...])), at: at + 1)
}

/// Trips by their first day, the camera roll last. An album without any date comes after the trips.
private func ordered(_ sources: [Source]) -> [Source] {
    let first = { (s: Source) in s.dates(s.photos).min() ?? .distantFuture }
    return sources.filter { !$0.isCameraRoll }.sorted { first($0) < first($1) } + sources.filter(\.isCameraRoll)
}

/// First version of a month: opening page, trips by date, camera roll last. Positions are not set yet.
/// `chapter` is its name in a book of its own; there the first page after the opening one only says which days these are.
public func draft(year: Int, month: Int, chapter: String? = nil, sources: [Source], aside: Set<String>, opener: String?) -> MonthBook {
    draft(year: year, month: month, part: chapter.map { Part(name: $0) }, sources: sources, aside: aside, opener: opener)
}
/// A number of pages somebody wished for, as the app counts, with the title page. `stay` are the photos that are on a page in any case.
struct Wish {
    let pages: Int, stay: Set<String>, quality: [String: Double]
    /// Even, because an odd number leaves an empty page that is paid for too.
    init(pages: Int, stay: Set<String>, quality: [String: Double]) { self.pages = max(pages + pages % 2, 2); self.stay = stay; self.quality = quality }
}

func draft(year: Int, month: Int, part: Part?, sources: [Source], aside: Set<String>, opener: String?, wish: Wish? = nil) -> MonthBook {
    var book = MonthBook(year: year, month: month)
    var used: Set<String> = []
    let openerPhoto = sources.flatMap(\.photos).first { $0.id == opener }
    book.pages = [Page(style: .month, title: part?.name ?? monthTitle(year: year, month: month), photos: openerPhoto.map { [$0] } ?? [])]
    if let openerPhoto { used.insert(openerPhoto.id) }
    if let wish { return draft(book, wish, sources, aside, part, used) }
    let hasTrips = sources.contains { !$0.isCameraRoll && !$0.photos.isEmpty }
    for source in ordered(sources) {
        let fresh = source.photos.filter { used.insert($0.id).inserted }
        book.aside += fresh.filter { aside.contains($0.id) }
        var split = pages(of: source, fresh.filter { !aside.contains($0.id) }, kept: source.photos.filter { !aside.contains($0.id) }, in: part, afterTrips: hasTrips)
        if part != nil || source.name.isEmpty, openerPhoto == nil, book.pages.count == 1, let first = split.first {
            // A day has few photos: the opening page takes some of them instead of staying empty.
            let taken = split.count == 1 ? (first.photos.count + 1) / 2 : first.photos.count
            book.pages[0] = Page(style: .month, title: book.pages[0].title, photos: Array(first.photos[..<taken]))
            split.removeFirst()
            if taken < first.photos.count { split.insert((first.title, Array(first.photos[taken...])), at: 0) }
            else if split.first?.title.isEmpty == true { split[0].title = first.title }
        }
        book.pages += split.map { Page(title: $0.title, photos: $0.photos) }
    }
    if book.pages.count > 1 { evenOut(&book.pages, from: 1) }
    return book
}

/// The same with a wish. `begun` has its opening page, with the photos in `used`. Every trip has a page of its own at least, so a month with many of them can become longer than was
/// wished for, and with one photo on each page there is an end too.
private func draft(_ begun: MonthBook, _ wish: Wish, _ sources: [Source], _ aside: Set<String>, _ part: Part?, _ used: Set<String>) -> MonthBook {
    var book = begun, used = used, all: [(group: Group, day: (Photo) -> Date)] = []
    let hasTrips = sources.contains { !$0.isCameraRoll && !$0.photos.isEmpty }
    for source in ordered(sources) {
        let fresh = source.photos.filter { used.insert($0.id).inserted }, clocks = source.clocks
        book.aside += fresh.filter { aside.contains($0.id) }
        let (groups, _) = groups(of: source, fresh.filter { !aside.contains($0.id) }, kept: source.photos.filter { !aside.contains($0.id) }, in: part, afterTrips: hasTrips)
        for group in groups where !group.photos.isEmpty { all.append((group, { $0.date == .distantPast ? .distantPast : bookCalendar.startOfDay(for: clocks.date($0)) })) }
    }
    // As without a wish: where no photo opens the chapter and it has no trips, its opening page is the first page of photos.
    let takesFirst = book.pages[0].placed.isEmpty && (part != nil || !hasTrips && sources.contains { $0.name.isEmpty })
    let counts = all.map(\.group.photos.count), stay = all.map { $0.group.photos.count { wish.stay.contains($0.id) } }
    let least = stay.map { max(($0 + fullestPage - 1) / fullestPage, 1) }
    let opening = takesFirst ? 0 : 1, fewest = least.reduce(opening, +)
    var shares = sharedOut(wish.pages - opening, by: counts, least: least, most: counts)
    if fewest > wish.pages, fewest % 2 == 1 {
        // More pages than were wished for, and an odd number of them: `evenOut` adds one in any case. It is for photos that would wait in the tray; where all have a place it stays with `evenOut`.
        let most = zip(shares, counts).map { share, count in count > share * fullestPage ? share + 1 : share }
        shares = sharedOut(fewest + 1 - opening, by: counts, least: shares, most: most)
    }
    var weaker: [String] = [], new: [Page] = []
    for (one, share) in zip(all, shares) {
        let kept = strongest(one.group.photos, share * fullestPage, stay: wish.stay, quality: wish.quality, day: one.day), ids = Set(kept.map(\.id)), left = one.group.photos.filter { !ids.contains($0.id) }
        book.aside += left; weaker += left.map(\.id)
        new += splitIntoPages(kept, pages: share).enumerated().map { Page(title: $0.offset == 0 ? one.group.title : "", photos: $0.element) }
    }
    if takesFirst, let first = new.first {
        book.pages[0] = Page(style: .month, title: book.pages[0].title, photos: first.placed.map(\.photo))
        new.removeFirst()
        if new.first?.title.isEmpty == true { new[0].title = first.title }
    }
    book.pages += new
    book.leaveOut(weaker: weaker, useful: [])
    if book.pages.count > 1 { evenOut(&book.pages, from: 1) }
    return book
}

/// Pages for photos that came later, to stand behind the `others` the month has.
func draftMore(year: Int, month: Int, part: Part?, sources: [Source], aside: Set<String>, others: Int) -> MonthBook {
    var book = MonthBook(year: year, month: month)
    var used: Set<String> = []
    for source in ordered(sources) {
        let fresh = source.photos.filter { used.insert($0.id).inserted }, kept = fresh.filter { !aside.contains($0.id) }
        book.aside += fresh.filter { aside.contains($0.id) }
        // The name of the camera roll stands there already.
        book.pages += pages(of: source, kept, kept: kept, in: part).map { Page(title: source.isCameraRoll && part == nil ? "" : $0.title, photos: $0.photos) }
    }
    evenOut(&book.pages, from: 0, beside: others)
    return book
}

/// The photos of a month by date, with the trips among them: albums that cover a month at most and have four photos here or more. Of two albums with the same photos the
/// larger one has them. A trip over the end of a month is in both, each with its own days. Only photos of `month` count: videos, screenshots and what a folder has are not in it.
public func withTrips(_ month: Source, _ albums: [(name: String, photos: [Photo])]) -> [Source] {
    var rest = Dictionary(month.photos.map { ($0.id, $0) }) { first, _ in first }
    var trips: [Source] = []
    let here = albums.filter { isTrip($0.name, $0.photos) }.map { album in (name: album.name, photos: album.photos.compactMap { rest[$0.id] }) }
    for album in here.sorted(by: { ($1.photos.count, $0.name) < ($0.photos.count, $1.name) }) {
        let photos = album.photos.filter { rest[$0.id] != nil }
        if photos.count < 4 { continue }
        trips.append(Source(name: album.name, photos: photos, clocks: month.clocks))
        for photo in photos { rest[photo.id] = nil }
    }
    return trips.isEmpty ? [month] : trips + [month.filter { rest[$0.id] != nil }]
}
/// A name and photos of at most a month. "2025-07", "July" and "7-July" only say when, and "Camera Roll" is everything.
public func isTrip(_ name: String, _ photos: [Photo]) -> Bool {
    let dates = photos.map(\.date).filter { $0 != .distantPast }
    guard let first = dates.min(), let last = dates.max(), last.timeIntervalSince(first) <= 31 * 86_400, !Source(name: name, photos: []).isCameraRoll else { return false }
    let words = name.split { !$0.isLetter }.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    return words.contains { !monthWords.contains($0) }
}
private let monthWords: Set<String> = {
    var words: Set<String> = ["de"]  // "julio de 2025"
    for language in ["en", "de", "cs", "fr", "it", "es"] {
        let f = formatter(language)
        for name in f.standaloneMonthSymbols + f.monthSymbols + f.shortMonthSymbols + f.shortStandaloneMonthSymbols {
            words.insert(name.filter(\.isLetter).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
        }
    }
    return words
}()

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
        // Each photo is compared with all before it, which takes a while for thousands. Who cancels throws the answer away.
        if Task.isCancelled { return [:] }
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
    // By their ids: one that was edited between the reading of two albums is there with two sizes, and must not be its own twin.
    let trips = sources.filter { !$0.isCameraRoll }.flatMap(\.photos), inTrips = Set(trips.map(\.id))
    let all = Dictionary((trips + sources.flatMap(\.photos)).map { ($0.id, $0) }) { first, _ in first }
    let ranked = Dictionary(uniqueKeysWithValues: all.keys.map { ($0, quality[$0, default: 0] + (inTrips.contains($0) ? 10 : 0)) })
    return twins(Array(all.values), quality: ranked, favourites: favourites, distance: distance)
}

// Measured on 92 photos of July 2025. Minutes apart: same shot 0.06-0.27, different pictures from 0.30.
// Hours or weeks apart: an edited copy 0.06, different pictures from 0.11.
let sameSceneLimit = 0.28
let samePictureLimit = 0.08

/// These two would not both be in a first version.
func areTwins(_ a: Photo, _ b: Photo, _ distance: (Photo, Photo) -> Double?) -> Bool {
    (distance(a, b) ?? .infinity) < (abs(a.date.timeIntervalSince(b.date)) <= 180 ? sameSceneLimit : samePictureLimit)
}

/// The month's opening picture: the best landscape photo of a trip, or of the camera roll if no trip has one. Without any landscape
/// photo the best upright one. In a portrait book, `tall` times as high as wide, an upright one comes first: it fills the page. Among photos of the right shape a favourite comes first.
/// It is not repeated inside the trip, so only albums with at least 4 photos give one away.
public func chooseOpener(_ sources: [Source], aside: Set<String>, quality: [String: Double], favourites: Set<String> = [], tall: Double = 1) -> String? {
    func best(_ group: [Source], _ shapes: ClosedRange<Double>, loved: Bool) -> String? {
        group.map { $0.photos.filter { !aside.contains($0.id) } }.filter { $0.count >= 4 }.joined()
            .filter { shapes.contains($0.aspect) && (!loved || favourites.contains($0.id)) }
            .max { quality[$0.id, default: 0] < quality[$1.id, default: 0] }?.id
    }
    let trips = sources.filter { !$0.isCameraRoll }, roll = sources.filter(\.isCameraRoll)
    func opener(_ shapes: ClosedRange<Double>) -> String? {
        best(trips, shapes, loved: true) ?? best(roll, shapes, loved: true) ?? best(trips, shapes, loved: false) ?? best(roll, shapes, loved: false)
    }
    return (tall > 1.1 ? opener(0.6...0.85) : nil) ?? opener(1.2...2) ?? opener(0.5...1.2)
}
