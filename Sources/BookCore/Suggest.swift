import Foundation

/// What is known about one photo without asking anyone.
public struct PhotoFacts: Hashable, Sendable {
    let date: Date, place: Town?, latitude: Double?, seen: [String]
    /// `seen` is what Apple's Vision sees, by its own names, the surest first.
    public init(date: Date, place: Town? = nil, latitude: Double? = nil, longitude: Double? = nil, seen: [String] = []) {
        self.place = place; self.latitude = latitude
        self.date = longitude.map { date + Clocks.shift(longitude: $0, at: date) } ?? date  // the day it was there
        // Before noon by the sun over that place, or by this Mac's clock.
        let hour = longitude.map { (date.timeIntervalSince1970 / 3600 + $0 / 15 + 24).truncatingRemainder(dividingBy: 24) } ?? Double(bookCalendar.component(.hour, from: date))
        // Without a date nobody knows which of the two it was.
        self.seen = seen.compactMap { $0 == "sunset_sunrise" ? date == .distantPast ? nil : hour < 12 ? "sunrise" : "sunset" : $0 }
    }
}

/// What is known about the photos a text is for, and what could be written there. Works in every language of the app.
public struct PageFacts: Sendable {
    public enum Kind: Sendable { case title, text, caption }
    enum Season: Int { case spring, summer, autumn, winter }

    let kind: Kind
    /// The first and the last photo, and how many days that is. nil when no photo has a date.
    let days: (first: Date, last: Date, count: Int)?
    /// Where most of the photos were taken comes first. A place with less than a fifth of them is left out.
    public let places: [Town]
    /// At least half of the photos are from the first place, or at least a third from the second one.
    private let isMostlyThere: Bool, hasTwoPlaces: Bool
    /// What is on most photos comes first. What is on less than a fifth of them says nothing about them all.
    let things: [Thing], season: Season?
    /// Album, chapter or book, as someone named it.
    let names: [String]
    /// Neither a day nor a place nor a thing: all there is to say is what someone named it.
    public var isEmpty: Bool { days == nil && places.isEmpty && things.isEmpty }

    /// `photos` may be some out of many: `dates` are then those of all, by the clocks where they were taken, so that the first and the last day are right.
    public init(_ kind: Kind, _ photos: [PhotoFacts], names: [String] = [], dates: [Date]? = nil) {
        self.kind = kind
        let calendar = bookCalendar, dates = (dates ?? photos.map(\.date)).filter { $0 != .distantPast }  // that is what a photo without a date has
        days = dates.min().flatMap { first in dates.max().map { (first, $0, (calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: $0)).day ?? 0) + 1) } }
        func most<T: Hashable>(_ all: [T]) -> [(T, Int)] {
            var count: [T: (Int, Int)] = [:]
            for (i, one) in all.enumerated() { count[one] = (count[one]?.0 ?? i, (count[one]?.1 ?? 0) + 1) }
            return count.sorted { ($1.value.1, $0.value.0) < ($0.value.1, $1.value.0) }.map { ($0.key, $0.value.1) }
        }
        let towns = most(photos.compactMap(\.place)).filter { $0.1 * 5 >= photos.count }.prefix(3)
        places = towns.map(\.0)
        isMostlyThere = towns.first.map { $0.1 * 2 >= photos.count } ?? false
        hasTwoPlaces = towns.dropFirst().first.map { $0.1 * 3 >= photos.count } ?? false
        things = most(photos.flatMap(\.seen)).filter { $0.1 * 5 >= photos.count }.compactMap { Thing.known[$0.0] }.prefix(6).map { $0 }
        let latitudes = photos.compactMap(\.latitude)
        if let days, days.count <= 31, let latitude = latitudes.first, latitudes.allSatisfy({ abs($0) > 24 && ($0 > 0) == (latitude > 0) }) {
            let quarter = { (date: Date) in (calendar.component(.month, from: date) % 12) / 3 }  // December to February is 0
            let all: [Season] = latitude > 0 ? [.winter, .spring, .summer, .autumn] : [.summer, .autumn, .winter, .spring]
            season = quarter(days.first) == quarter(days.last) ? all[quarter(days.first)] : nil
        } else { season = nil }
        self.names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // MARK: Dates

    /// The months of the book's calendar, not of the Mac's.
    private static func style(_ language: String) -> Date.FormatStyle { var style = Date.FormatStyle(locale: locale(language)); style.calendar = bookCalendar; return style }

    /// "23 July 2025", "3–9 July 2025", "July 2025", "May–July 2025", "2025": as exact as it is worth saying.
    func date(in language: String) -> String? {
        guard let days else { return nil }
        let style = Self.style(language), calendar = bookCalendar, year = { calendar.component(.year, from: $0) }
        let isOneYear = year(days.first) == year(days.last)
        // Not `Date.IntervalFormatStyle`: in Czech it says "3.–9. 7. 2025".
        if days.count <= 14 {
            if isOneYear { return dated(BookCore.days(days.first, days.last, in: language), String(year(days.last)), in: language) }
            return [days.first, days.last].map { dated(BookCore.days($0, $0, in: language), String(year($0)), in: language) }.joined(separator: " – ")
        }
        if let month = month(in: language) { return month }
        if days.count > 120 { return isOneYear ? String(year(days.last)) : "\(year(days.first))–\(year(days.last))" }
        return "\(days.first.formatted(isOneYear ? style.month(.wide) : style.month(.wide).year()))–\(days.last.formatted(style.month(.wide).year()))"
    }
    /// "July 2025", when all of them are from one month.
    private func month(in language: String) -> String? {
        guard let days, bookCalendar.isDate(days.first, equalTo: days.last, toGranularity: .month) else { return nil }
        return days.last.formatted(Self.style(language).month(.wide).year())
    }
    private func season(in language: String) -> String? {
        guard let season else { return nil }
        let names = ["en": ["Spring", "Summer", "Autumn", "Winter"], "de": ["Frühling", "Sommer", "Herbst", "Winter"], "cs": ["Jaro", "Léto", "Podzim", "Zima"], "fr": ["Printemps", "Été", "Automne", "Hiver"],
                     "it": ["Primavera", "Estate", "Autunno", "Inverno"], "es": ["Primavera", "Verano", "Otoño", "Invierno"]]
        return (names[language] ?? names["en"]!)[season.rawValue]
    }
    private var isWeekend: Bool { days.map { $0.count == 2 && bookCalendar.component(.weekday, from: $0.first) == 7 } ?? false }
    /// "A weekend", "Three days". A Czech place would need another ending after it, so there is none in Czech.
    private func span(in language: String) -> String? {
        guard let days, language != "cs" else { return nil }
        /// One, a weekend, a week, days, and from two to six.
        let all = ["en": ["A day", "A weekend", "A week", "days", "Two", "Three", "Four", "Five", "Six"], "de": ["Ein Tag", "Ein Wochenende", "Eine Woche", "Tage", "Zwei", "Drei", "Vier", "Fünf", "Sechs"],
                   "fr": ["Un jour", "Un week-end", "Une semaine", "jours", "Deux", "Trois", "Quatre", "Cinq", "Six"],
                   "it": ["Un giorno", "Un weekend", "Una settimana", "giorni", "Due", "Tre", "Quattro", "Cinque", "Sei"],
                   "es": ["Un día", "Un fin de semana", "Una semana", "días", "Dos", "Tres", "Cuatro", "Cinco", "Seis"]]
        let words = all[language] ?? all["en"]!
        if isWeekend { return words[1] }
        return switch days.count { case 1: words[0]; case 2...6: "\(words[days.count + 2]) \(words[3])"; case 7...8: words[2]; default: nil }
    }
    /// "in Flims", "à Flims"; nil where an article would melt into the word before it: "au Caire", "aux Sables-d’Olonne", "all’Aquila".
    static func at(_ place: String, in language: String) -> String? {
        switch language {
        case "fr": place.hasPrefix("Le ") || place.hasPrefix("Les ") ? nil : "à \(place)"
        case "it": ["Il ", "Lo ", "La ", "I ", "Gli ", "Le ", "L'", "L’"].contains(where: place.hasPrefix) ? nil : "\(place.hasPrefix("A") ? "ad" : "a") \(place)"
        case "es": "en \(place)"
        default: "in \(place)"
        }
    }
    /// Before this word: "Praga e Roma", but "Praga ed Edimburgo"; "Praga y Roma", but "Praga e Ibiza".
    static func and(_ next: String, in language: String) -> String {
        switch language { case "de": "und"; case "cs": "a"; case "fr": "et"; case "it": next.hasPrefix("E") ? "ed" : "e"
        case "es": next.hasPrefix("I") || next.hasPrefix("Hi") && !next.hasPrefix("Hie") ? "e" : "y"; default: "and" }
    }
    /// They keep their capital letter in the middle of a sentence. Not in Czech.
    private static let feasts: Set = ["Christmas", "Easter", "Halloween", "Noël", "Pâques", "Natale", "Pasqua", "Navidad", "Pascua"]

    /// The towns to name: the one with most photos, and a second one when at least a third of them are from there.
    public func towns(in language: String) -> [String] { places.prefix(hasTwoPlaces ? 2 : 1).map { $0.name(in: language) } }
    /// "Paris and Versailles"
    public static func joined(_ towns: [String], in language: String) -> String {
        guard let last = towns.last, towns.count > 1 else { return towns.first ?? "" }
        return "\(towns.dropLast().joined(separator: ", ")) \(and(last, in: language)) \(last)"
    }

    // MARK: From facts alone

    /// Suggestions that need no model, the best first: place, date, what is there, the album's name.
    public func plain(in language: String) -> [String] {
        let place = places.first?.name(in: language), date = date(in: language), span = span(in: language)
        // Two things can have the same one: a tree and its decoration are both "Christmas".
        var told: Set<String> = []
        let scenes = things.compactMap { $0.scene(in: language) }.filter { told.insert($0).inserted }
        let second = places.count > 1 ? places[1].name(in: language) : nil, both = second.map { Self.joined([place!, $0], in: language) }
        func joined(_ parts: String?...) -> String? { parts.contains { $0 == nil } ? nil : parts.compactMap { $0 }.joined(separator: ", ") }
        func dated(_ text: String?) -> String? { text.map { $0 + "." } }
        // Days somewhere else are no days there.
        let stay = places.count != 1 || !isMostlyThere ? nil : span.flatMap { span in place.flatMap { Self.at($0, in: language) }.map { "\(span) \($0)" } }
        // The winter of a holiday from December into January has two years: "Winter 2024/25".
        let season = season(in: language).flatMap { season in
            days.map { days in
                let first = bookCalendar.component(.year, from: days.first), last = bookCalendar.component(.year, from: days.last)
                return BookCore.dated(season, first == last ? String(last) : "\(first)/\(String(last).suffix(2))", in: language)
            }
        }
        var all: [String?]
        switch kind {
        case .title: all = [joined(both ?? place, month(in: language) ?? date), scenes.first, stay, names.first, both, scenes.dropFirst().first, place, date, season]
        case .caption: all = [joined(place, date), joined(scenes.first, place), scenes.first, scenes.dropFirst().first, place, date]
        case .text:
            // "Zeit für ein Eis" keeps its capital letter.
            let second = scenes.dropFirst().first { language != "de" || !$0.hasPrefix("Zeit") && $0.contains(" ") && !$0.hasPrefix("D") }
            let two = second.map { "\(scenes[0]), \(language != "cs" && Self.feasts.contains($0) ? $0 : $0.prefix(1).lowercased() + $0.dropFirst())." } ?? dated(scenes.first)
            all = [two == nil ? nil : [dated(joined(place, date) ?? date ?? place), two].compactMap { $0 }.joined(separator: " "), dated(joined(stay ?? both ?? place, date)), two, dated(date)]
        }
        // An album's own name is as someone wrote it, everything else starts with a capital letter.
        all = all.map { $0.flatMap { $0.isEmpty ? nil : names.contains($0) ? $0 : $0.prefix(1).uppercased() + $0.dropFirst() } }
        var known: Set<String> = []
        return all.compactMap { $0 }.filter { known.insert($0.lowercased()).inserted }
    }

    // MARK: From a model, in English and German: `hasModel(for:)`

    /// What the model is told, in its own words for things: it understands them in every language.
    func told(in language: String) -> String {
        let isGerman = language == "de", locale = BookCore.locale(language)
        var lines: [String] = []
        let where_ = places.map { place in [place.name(in: language), locale.localizedString(forRegionCode: place.country)].compactMap { $0 }.joined(separator: ", ") }
        if !where_.isEmpty { lines.append((isGerman ? "Ort: " : "Place: ") + where_.joined(separator: isGerman ? " und " : " and ")) }
        if let days, let date = date(in: language) {
            let day = days.count == 1 ? days.first.formatted(Self.style(language).weekday(.wide)) + ", " : "", length = days.count > 1 ? span(in: language).map { " (\($0.prefix(1).lowercased())\($0.dropFirst()))" } ?? "" : ""
            lines.append((isGerman ? "Datum: " : "Date: ") + day + date + length)
        }
        let seen = things.prefix(kind == .text ? 3 : 5).map { isGerman ? $0.de[0] : $0.name }
        if !seen.isEmpty { lines.append((kind == .caption ? isGerman ? "Auf dem Foto: " : "In the photo: " : isGerman ? "Auf den Fotos: " : "In the photos: ") + seen.joined(separator: ", ")) }
        return lines.joined(separator: "\n")
    }

    /// The lines of a model's answer that can be offered. Those that only count up what is there come last.
    public func accepted(_ answer: String, in language: String) -> [String] {
        var known: [Set<String>] = [], good: [(String, isDull: Bool)] = []
        for line in answer.split(whereSeparator: \.isNewline) {
            let text = Self.cleaned(String(line), kind)
            guard fault(in: text, language) == nil else { continue }
            // "Ice cream by the harbour" and "The harbour and the ice cream" are the same.
            let words = Self.words(text), main = Set(words.filter { !Self.small(language).contains($0) })
            if known.contains(main) { continue }
            known.append(main)
            good.append((text, main.count > 1 && words.contains(language == "de" ? "und" : "and") && words.count <= main.count + 3))
        }
        return good.filter { !$0.isDull }.map(\.0) + good.filter(\.isDull).map(\.0)
    }

    static func cleaned(_ line: String, _ kind: Kind) -> String {
        var text = line.replacing(#/^\s*(?:\d+[.)]|[-–•*])\s+/#, with: "").replacing("**", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " \t\"“”„«»"))
        if kind != .text { while text.hasSuffix(".") { text.removeLast() } }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    static func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// Why this must not be offered; nil when it can. Every word has to come from the facts or from a short list of words that claim nothing.
    /// So nothing invented is offered: no light, no weather, no feelings, no names, and none of the phrases that photo books are full of.
    func fault(in text: String, _ language: String) -> String? {
        let words = Self.words(text), isGerman = language == "de"
        let (least, most, letters) = switch kind { case .title: (2, 7, 42); case .caption: (3, 11, 70); case .text: (6, 32, 200) }
        guard words.count >= least, words.count <= most, text.count <= letters else { return "length" }
        if text.contains(where: { ":;!?…()[]{}#*/_&".contains($0) }) { return "signs" }

        // What the facts allow.
        let names = Set(places.flatMap { [$0.name(in: language), locale(language).localizedString(forRegionCode: $0.country) ?? ""] }.flatMap(Self.words))
        var allowed = names
        if let days {
            let style = Self.style(language)
            for date in [days.first, days.last] { allowed.formUnion(Self.words(date.formatted(style.month(.wide))) + [String(bookCalendar.component(.year, from: date))] + (days.count == 1 ? [date.formatted(style.weekday(.wide)).lowercased(), String(bookCalendar.component(.day, from: date))] : [])) }
        }
        allowed.formUnion((span(in: language) ?? "").isEmpty ? [] : Self.words(span(in: language)!))
        if isWeekend { allowed.formUnion(isGerman ? ["samstag", "sonntag", "zwei", "tage", "tagen"] : ["saturday", "sunday", "two", "days"]) }
        if days?.count ?? 1 > 1 { allowed.formUnion(isGerman ? ["tage", "tagen"] : ["days"]) } else if days != nil { allowed.formUnion(isGerman ? ["tag", "tages"] : ["day"]) }
        if let season = season(in: language)?.lowercased() { allowed.insert(season) }
        let roots = things.flatMap { isGerman ? $0.de : $0.en }.map { $0.lowercased() }
        func isThere(_ word: String) -> Bool {
            // "Balloons" beside "balloon" is the thing itself, "cards" beside "car" is not.
            let alike = isGerman ? Self.alikeGerman : Self.alikeEnglish
            if alike.contains(word) { return roots.contains { word == $0 || alike.contains($0) && word.hasPrefix($0) } }
            if names.contains(where: { $0.count > 2 && word == $0 + "s" }) { return true }
            return roots.contains { root in word.hasPrefix(root) && word.count <= root.count + 4 || isGerman && root.count > 2 && word.hasSuffix(root) && roots.contains { word.hasPrefix($0) } }
                || isGerman && roots.contains { word.hasPrefix($0) && $0.count > 2 } && roots.contains { word.hasSuffix($0) }
        }
        let small = Self.small(language)
        if let odd = words.first(where: { !small.contains($0) && !allowed.contains($0) && !isThere($0) }) { return "invented: \(odd)" }
        let main = words.filter { !small.contains($0) }
        if main.isEmpty { return "says nothing" }

        // No lists, and no telegrams.
        if kind != .text {
            if text.contains(",") { return "a list" }
            if things.count(where: { thing in (isGerman ? thing.de : thing.en).contains { root in words.contains { $0.hasPrefix(root.lowercased()) } } }) > 3 { return "a list" }
        }
        if kind == .text {
            if text.split(separator: ".").contains(where: { $0.count { $0 == "," } > 1 }) { return "a list" }
            // "The lake had a dog": only people have things.
            let had = isGerman ? ["hat", "hatte", "hatten"] : ["had", "has"]
            if words.indices.contains(where: { had.contains(words[$0]) && !(isGerman ? words.contains("wir") : $0 > 0 && words[$0 - 1] == "we") }) { return "had" }
        }
        if words.count > 2, words.count(where: small.contains) * 4 < words.count { return "a list" }
        if zip(main, main.dropFirst()).contains(where: ==) || kind != .text && Set(main).count < main.count { return "says it twice" }
        if !isGerman { for sentence in text.split(separator: ".") { let first = Self.words(String(sentence)); if first.count > 1, Self.counted.contains(first[0]), !first[1].hasPrefix("view"), small.contains(first[1]) || first[1].hasSuffix("s") { return "no article" } } }
        return nil
    }
    /// Things there can be several of: they need "the" or "a" before them.
    private static let counted = Set("lake river beach island harbour lighthouse mountain cave forest garden park castle tower fountain museum bridge train plane car bike boat sailboat ship kayak canoe chairlift tent pool sled snowman ball stadium tree candle gift balloon dog cat horse cow bird child kid baby flower waterfall street town city".split(separator: " ").map(String.init))

    /// Words that only begin like something in the photos and say something else: the sun allows no Sunday and no sunny day, a car no care, and water no waterfall.
    /// They count only when the photos show the thing itself, or the facts allow them, as a Sunday on a Sunday.
    private static let alikeEnglish = Set("""
        waterfall waterfalls sunrise sunset snowman snowmen balloon balloons iceberg icebergs starfish seagull seagulls
        sunny sunday sundays sundown sunburn sunburnt sunk sunken sung snowing snowed snowfall nightmare nightfall nightcap stare stared stares staring stark starve starving starter starters
        sandwich sandal sandals season seasons seasonal seat seats seated seal seals search seasick seafood islander coaster coasters waver wavered
        portion portions porter portal portable portrait rocket rockets rocking caveman deserted icebox parka vinegar farmhouse stepmum stepmom stepson steppe towering
        care cared cares caring careful card cards carry carries carried carrot carrots cart carts carve carved carol carols carpet cargo
        zoom zoomed zooming playful playlist trainer trainers training trained planet planets flyer flyers driven droves pathetic campus campaign tenth tenths tentative
        surface surfaces skin skinny skip skipped skips skirt skirts skill skills skies ballet ballot ballad matching matched eastern gifted presently
        tablet tablets creamy pawn catch catches catcher cater category cattle cow cowboy coward childish kidney kidding kidnap fishy lifted boarding
        """.split { $0.isWhitespace }.map(String.init))
    private static let alikeGerman = Set("""
        wasserfall wasserfälle schneemann ballon ballons luftballon weinberg weinberge eisberg eisberge eisbär eisbären seehund seehunde
        seele seelen seelig sonnig sonnen sandale sandalen eisen eisern eisig bergung baumeln baumelt parken parkt hoffen hofft hoffe hoffte hoffnung hoffentlich schlossen
        burger hundert hunderte weinen weint weine weinte weinten weinend autor autoren automat automaten radio radios radius radikal radikale wegen angelegt
        tischler essenz ballett ballast skizze skizzen zugabe zugang zugig zügig festen fester festes festival festland festhalten festlich festlicher
        schaffen schafft schaffe schaffte kindheit kindisch kindlich essentiell
        """.split { $0.isWhitespace }.map(String.init))

    static func small(_ language: String) -> Set<String> { language == "de" ? smallGerman : smallEnglish }
    /// Words that claim nothing about a photo: none for how large, how far, how long or how good something was.
    private static let smallEnglish = Set("""
        a an the this that these those here there some any all every everyone everything someone both each one another other such own same
        and or but so then than as if when while until after before again too also even just only still not no never yet already almost
        of in on at by to from with without for into onto over under up down out off along across around among through between behind above below near beside past back inside outside about against towards
        we us our ours it its they them their who what which where how be is are was were been being do did done does had has have having can could would will
        go goes going gone went come comes came coming get gets got take takes took taking taken make makes made making find finds found look looks looked looking see sees saw seen seeing
        walk walks walked walking stop stopped stopping stay stayed start started starting begin began end ended ending wait waits waited waiting watch watched stand stood standing sit sat sitting lie lay
        follow followed cross crosses crossed crossing lead leads led leading climb climbed turn turned leave left spend spent enjoy visit visited try tried share shared like liked need needed want wanted keep kept meet met bring brought
        trip tour way ways time times view views place places visit break stop part side edge middle top bottom end start moment day out way home lot
        whole next many more most much few little
        """.split { $0.isWhitespace }.map(String.init)).subtracting(["moment", "day", "home", "top", "climb", "climbed", "enjoy"])
    private static let smallGerman = Set("""
        der die das den dem des ein eine einen einem einer eines kein keine keinen dieser diese dieses diesen diesem jeder jede jedes alle allen alles beide beiden andere anderen
        und oder aber so dann als wie wenn während bis nach vor wieder auch sogar nur noch nicht nie schon fast sehr ganz ganze ganzen ganzer etwas mehr viel viele vielen
        in im ins an am ans auf aufs bei beim zu zum zur von vom mit ohne für über übers unter durch durchs zwischen hinter hinterm neben um ums entlang gegen aus hoch hinauf hinunter hinab runter rauf hinaus raus rein hinein herum rund zurück draußen drinnen unterwegs mitten dabei da dort hier los
        wir uns unser unsere unserem unseren unserer es er sie ihr ihre ihren sein seine wer was wo man sich
        ist sind war waren wird wurde wurden sein gewesen hat haben hatte hatten geht gehen ging gingen gegangen kommt kommen kam kamen gekommen macht machen machte gemacht nehmen nahmen genommen mitgenommen
        sehen sieht sah sahen gesehen finden fand gefunden bleiben blieb geblieben stehen stand steht standen liegt lag lagen gab gibt gegeben wartet warten gewartet führt führte führen fuhren läuft nah nahe besucht spaziert laufen lief gelaufen verbracht probiert geteilt
        blick aussicht ausflug reise tour weg wege zeit stopp pause besuch spaziergang runde teil seite rand mitte ende anfang stück
        nächste nächsten einmal
        """.split { $0.isWhitespace }.map(String.init))
}
