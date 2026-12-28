import Foundation

/// A town, as it is written on a page.
public struct Town: Hashable, Sendable {
    public let name: String
    /// Two letters, "CH".
    public let country: String
    public init(name: String, country: String) { self.name = name; self.country = country }

    /// The name people use for it in this language: "Prague" is "Prag" and "Praha". Most towns have only one.
    public func name(in language: String) -> String {
        guard let known = Self.known["\(name) \(country)"] else { return name }
        return language == "de" ? known.de : language == "cs" ? known.cs : name
    }
    // GeoNames has one name for each town, the English one where there is one. These are the towns German or Czech speakers call differently.
    private static let known: [String: (de: String, cs: String)] = [
        "Prague CZ": ("Prag", "Praha"), "Pilsen CZ": ("Pilsen", "Plzeň"), "Brno CZ": ("Brünn", "Brno"), "Karlovy Vary CZ": ("Karlsbad", "Karlovy Vary"), "Český Krumlov CZ": ("Krumau", "Český Krumlov"),
        "Vienna AT": ("Wien", "Vídeň"), "Salzburg AT": ("Salzburg", "Salcburk"), "Graz AT": ("Graz", "Štýrský Hradec"), "Linz AT": ("Linz", "Linec"),
        "Munich DE": ("München", "Mnichov"), "Berlin DE": ("Berlin", "Berlín"), "Dresden DE": ("Dresden", "Drážďany"), "Leipzig DE": ("Leipzig", "Lipsko"), "Nuremberg DE": ("Nürnberg", "Norimberk"),
        "Köln DE": ("Köln", "Kolín nad Rýnem"), "Hamburg DE": ("Hamburg", "Hamburk"), "Regensburg DE": ("Regensburg", "Řezno"), "Passau DE": ("Passau", "Pasov"), "Hannover DE": ("Hannover", "Hannover"),
        "Zürich CH": ("Zürich", "Curych"), "Geneva CH": ("Genf", "Ženeva"), "Basel CH": ("Basel", "Basilej"), "Luzern CH": ("Luzern", "Lucern"), "Neuchâtel CH": ("Neuenburg", "Neuchâtel"),
        "Paris FR": ("Paris", "Paříž"), "Strasbourg FR": ("Straßburg", "Štrasburk"), "Nice FR": ("Nizza", "Nice"),
        "Rome IT": ("Rom", "Řím"), "Venice IT": ("Venedig", "Benátky"), "Milan IT": ("Mailand", "Milán"), "Florence IT": ("Florenz", "Florencie"), "Naples IT": ("Neapel", "Neapol"), "Turin IT": ("Turin", "Turín"),
        "Genoa IT": ("Genua", "Janov"), "Verona IT": ("Verona", "Verona"), "Padova IT": ("Padua", "Padova"), "Bolzano IT": ("Bozen", "Bolzano"), "Trieste IT": ("Triest", "Terst"), "Siracusa IT": ("Syrakus", "Syrakusy"),
        "London GB": ("London", "Londýn"), "Edinburgh GB": ("Edinburgh", "Edinburk"), "Lisbon PT": ("Lissabon", "Lisabon"), "Brussels BE": ("Brüssel", "Brusel"), "Brugge BE": ("Brügge", "Bruggy"), "Antwerp BE": ("Antwerpen", "Antverpy"),
        "The Hague NL": ("Den Haag", "Haag"), "Copenhagen DK": ("Kopenhagen", "Kodaň"), "Stockholm SE": ("Stockholm", "Stockholm"), "Warsaw PL": ("Warschau", "Varšava"), "Kraków PL": ("Krakau", "Krakov"),
        "Gdańsk PL": ("Danzig", "Gdaňsk"), "Wrocław PL": ("Breslau", "Vratislav"), "Budapest HU": ("Budapest", "Budapešť"), "Athens GR": ("Athen", "Atény"), "Thessaloníki GR": ("Thessaloniki", "Soluň"),
        "Bucharest RO": ("Bukarest", "Bukurešť"), "Belgrade RS": ("Belgrad", "Bělehrad"), "Zagreb HR": ("Zagreb", "Záhřeb"), "Ljubljana SI": ("Ljubljana", "Lublaň"), "Sofia BG": ("Sofia", "Sofie"),
        "Moscow RU": ("Moskau", "Moskva"), "Saint Petersburg RU": ("Sankt Petersburg", "Petrohrad"), "Kyiv UA": ("Kiew", "Kyjev"), "Lviv UA": ("Lemberg", "Lvov"), "Jerusalem IL": ("Jerusalem", "Jeruzalém"),
        "Cairo EG": ("Kairo", "Káhira"), "Tokyo JP": ("Tokio", "Tokio"), "Beijing CN": ("Peking", "Peking"), "Singapore SG": ("Singapur", "Singapur"), "Havana CU": ("Havanna", "Havana"), "Mexico City MX": ("Mexiko-Stadt", "Mexiko"),
    ]
}

/// All towns with more than about 500 people, from GeoNames (geonames.org, CC BY 4.0), in one file inside the app. Nothing is asked over a network.
/// `Places/make-places.sh` makes the file and says how it is built.
public struct Places: Sendable {
    private let data: Data, count: Int
    private static let row = 16

    /// nil when the file is missing or damaged.
    public init?(_ file: URL) {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped), data.count > 4 else { return nil }
        let count = Int(data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) })
        guard count > 0, data.count >= 4 + count * Self.row else { return nil }
        self.data = data; self.count = count
    }

    /// The town someone would name for this spot. A larger one may lie a little further away; further than 20 km there is none.
    public func nearest(latitude: Double, longitude: Double) -> Town? {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        let reach = 20.0, km = 111.2, across = cos(latitude * .pi / 180)
        return data.withUnsafeBytes { bytes in
            func number(_ row: Int, _ at: Int) -> Int32 { Int32(littleEndian: bytes.loadUnaligned(fromByteOffset: 4 + row * Self.row + at, as: Int32.self)) }
            // The rows go from south to north.
            let south = Int32((latitude - reach / km) * 1e5), north = Int32((latitude + reach / km) * 1e5)
            var low = 0, high = count
            while low < high { let middle = (low + high) / 2; if number(middle, 0) < south { low = middle + 1 } else { high = middle } }
            var best: (row: Int, score: Double)?
            while low < count, number(low, 0) <= north {
                var east = abs(Double(number(low, 4)) / 1e5 - longitude)
                if east > 180 { east = 360 - east }
                if east * across * km < reach {
                    let far = hypot((Double(number(low, 0)) / 1e5 - latitude) * km, east * across * km)
                    // Twice as many people weigh as much as being a tenth nearer: near and small beats far and large. Tried on some 50 known spots.
                    let score = (far + 0.5) * exp2(-0.15 * max(Double(bytes[4 + low * Self.row + 14]) / 8, 8))
                    if far < reach, score < best?.score ?? .infinity { best = (low, score) }
                }
                low += 1
            }
            guard let best else { return nil }
            let row = 4 + best.row * Self.row, name = 4 + count * Self.row + Int(number(best.row, 8)), end = name + Int(bytes[row + 15])
            guard name >= 0, end <= bytes.count else { return nil }
            return Town(name: String(decoding: bytes[name..<end], as: UTF8.self), country: String(decoding: bytes[(row + 12)..<(row + 14)], as: UTF8.self))
        }
    }
}
