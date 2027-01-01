import Foundation

/// A town, as it is written on a page.
public struct Town: Hashable, Sendable {
    public let name: String
    /// Two letters, "CH".
    public let country: String
    public init(name: String, country: String) { self.name = name; self.country = country }

    /// The name people use for it in this language: "Prague" is "Prag" and "Praha". Most towns have only one.
    public func name(in language: String) -> String {
        let key = "\(name) \(country)"
        return switch language { case "de": Self.known[key]?.de ?? name; case "cs": Self.known[key]?.cs ?? name; default: Self.others[language]?[key] ?? name }
    }
    /// Its country in words, to say more about it. Jerusalem has none: which one it is would take a side, and `country` there only finds its names.
    func land(in language: String) -> String? { name == "Jerusalem" && country == "IL" ? nil : locale(language).localizedString(forRegionCode: country) }
    // GeoNames has one name for each town, the English one where there is one. These are the towns German or Czech speakers call differently.
    private static let known: [String: (de: String, cs: String)] = [
        "Prague CZ": ("Prag", "Praha"), "Pilsen CZ": ("Pilsen", "Plzeň"), "Brno CZ": ("Brünn", "Brno"), "Karlovy Vary CZ": ("Karlsbad", "Karlovy Vary"), "Český Krumlov CZ": ("Krumau", "Český Krumlov"),
        "Vienna AT": ("Wien", "Vídeň"), "Salzburg AT": ("Salzburg", "Salcburk"), "Graz AT": ("Graz", "Štýrský Hradec"), "Linz AT": ("Linz", "Linec"),
        "Munich DE": ("München", "Mnichov"), "Berlin DE": ("Berlin", "Berlín"), "Dresden DE": ("Dresden", "Drážďany"), "Leipzig DE": ("Leipzig", "Lipsko"), "Nuremberg DE": ("Nürnberg", "Norimberk"),
        "Köln DE": ("Köln", "Kolín nad Rýnem"), "Hamburg DE": ("Hamburg", "Hamburk"), "Regensburg DE": ("Regensburg", "Řezno"), "Passau DE": ("Passau", "Pasov"), "Hannover DE": ("Hannover", "Hannover"),
        "Zürich CH": ("Zürich", "Curych"), "Geneva CH": ("Genf", "Ženeva"), "Basel CH": ("Basel", "Basilej"), "Luzern CH": ("Luzern", "Lucern"), "Neuchâtel CH": ("Neuenburg", "Neuchâtel"),
        "Paris FR": ("Paris", "Paříž"), "Strasbourg FR": ("Straßburg", "Štrasburk"), "Nice FR": ("Nizza", "Nice"),
        "Rome IT": ("Rom", "Řím"), "Venice IT": ("Venedig", "Benátky"), "Milan IT": ("Mailand", "Milán"), "Florence IT": ("Florenz", "Florencie"), "Naples IT": ("Neapel", "Neapol"), "Turin IT": ("Turin", "Turín"),
        "Genoa IT": ("Genua", "Janov"), "Verona IT": ("Verona", "Verona"), "Padua IT": ("Padua", "Padova"), "Bolzano IT": ("Bozen", "Bolzano"), "Trieste IT": ("Triest", "Terst"), "Siracusa IT": ("Syrakus", "Syrakusy"),
        "London GB": ("London", "Londýn"), "Edinburgh GB": ("Edinburgh", "Edinburk"), "Lisbon PT": ("Lissabon", "Lisabon"), "Brussels BE": ("Brüssel", "Brusel"), "Brugge BE": ("Brügge", "Bruggy"), "Antwerp BE": ("Antwerpen", "Antverpy"),
        "The Hague NL": ("Den Haag", "Haag"), "Copenhagen DK": ("Kopenhagen", "Kodaň"), "Stockholm SE": ("Stockholm", "Stockholm"), "Warsaw PL": ("Warschau", "Varšava"), "Kraków PL": ("Krakau", "Krakov"),
        "Gdańsk PL": ("Danzig", "Gdaňsk"), "Wrocław PL": ("Breslau", "Vratislav"), "Budapest HU": ("Budapest", "Budapešť"), "Athens GR": ("Athen", "Atény"), "Thessaloníki GR": ("Thessaloniki", "Soluň"),
        "Bucharest RO": ("Bukarest", "Bukurešť"), "Belgrade RS": ("Belgrad", "Bělehrad"), "Zagreb HR": ("Zagreb", "Záhřeb"), "Ljubljana SI": ("Ljubljana", "Lublaň"), "Sofia BG": ("Sofia", "Sofie"),
        "Moscow RU": ("Moskau", "Moskva"), "Saint Petersburg RU": ("Sankt Petersburg", "Petrohrad"), "Kyiv UA": ("Kiew", "Kyjev"), "Lviv UA": ("Lemberg", "Lvov"), "Jerusalem IL": ("Jerusalem", "Jeruzalém"),
        "Cairo EG": ("Kairo", "Káhira"), "Tokyo JP": ("Tokio", "Tokio"), "Beijing CN": ("Peking", "Peking"), "Singapore SG": ("Singapur", "Singapur"), "Havana CU": ("Havanna", "Havana"), "Mexico City MX": ("Mexiko-Stadt", "Mexiko"),
        "Frankfurt am Main DE": ("Frankfurt am Main", "Frankfurt nad Mohanem"), "Aachen DE": ("Aachen", "Cáchy"), "Mainz DE": ("Mainz", "Mohuč"), "Luxembourg LU": ("Luxemburg", "Lucemburk"),
        "Bologna IT": ("Bologna", "Boloňa"), "Vatican City VA": ("Vatikanstadt", "Vatikán"), "Piraeus GR": ("Piräus", "Pireus"), "Algiers DZ": ("Algier", "Alžír"), "Marrakesh MA": ("Marrakesch", "Marrákeš"),
        "Damascus SY": ("Damaskus", "Damašek"), "Dubai AE": ("Dubai", "Dubaj"), "Seoul KR": ("Seoul", "Soul"), "Cape Town ZA": ("Kapstadt", "Kapské Město"),
    ]
    /// The other languages have a list of their own: what they call differently from GeoNames, and nothing else.
    private static let others = ["fr": french, "it": italian, "es": spanish]
    private static let french = [
        "Dunkirk FR": "Dunkerque", "Pilsen CZ": "Plzeň", "Vienna AT": "Vienne", "Salzburg AT": "Salzbourg",
        "Dresden DE": "Dresde", "Hamburg DE": "Hambourg", "Köln DE": "Cologne", "Hannover DE": "Hanovre", "Bremen DE": "Brême", "Aachen DE": "Aix-la-Chapelle",
        "Mainz DE": "Mayence", "Frankfurt am Main DE": "Francfort", "Freiburg DE": "Fribourg-en-Brisgau", "Regensburg DE": "Ratisbonne", "Augsburg DE": "Augsbourg", "Magdeburg DE": "Magdebourg", "Saarbrücken DE": "Sarrebruck",
        "Zürich CH": "Zurich", "Geneva CH": "Genève", "Basel CH": "Bâle", "Bern CH": "Berne", "Winterthur CH": "Winterthour", "Luzern CH": "Lucerne", "Sankt Gallen CH": "Saint-Gall", "Biel CH": "Bienne",
        "Thun CH": "Thoune", "Sitten CH": "Sion", "Chur CH": "Coire", "Schaffhausen CH": "Schaffhouse", "Zug CH": "Zoug",
        "Venice IT": "Venise", "Genoa IT": "Gênes", "Bologna IT": "Bologne", "Verona IT": "Vérone", "Padua IT": "Padoue", "Siracusa IT": "Syracuse", "Palermo IT": "Palerme", "Catania IT": "Catane",
        "Pisa IT": "Pise", "Mantua IT": "Mantoue", "Ravenna IT": "Ravenne", "Modena IT": "Modène", "Parma IT": "Parme", "Ferrara IT": "Ferrare", "Bergamo IT": "Bergame", "Perugia IT": "Pérouse", "Lucca IT": "Lucques",
        "Siena IT": "Sienne", "Trento IT": "Trente", "Como IT": "Côme", "Livorno IT": "Livourne", "Piacenza IT": "Plaisance", "Vicenza IT": "Vicence", "Treviso IT": "Trévise", "Aosta IT": "Aoste",
        "Barcelona ES": "Barcelone", "Valencia ES": "Valence", "Sevilla ES": "Séville", "Zaragoza ES": "Saragosse", "Córdoba ES": "Cordoue", "Granada ES": "Grenade", "Cadiz ES": "Cadix", "Pamplona ES": "Pampelune",
        "Donostia ES": "Saint-Sébastien", "Toledo ES": "Tolède", "Salamanca ES": "Salamanque", "Segovia ES": "Ségovie", "Santiago de Compostela ES": "Saint-Jacques-de-Compostelle", "A Coruña ES": "La Corogne", 
        "London GB": "Londres", "Edinburgh GB": "Édimbourg", "Dover GB": "Douvres", "Lisbon PT": "Lisbonne", "Brussels BE": "Bruxelles", "Brugge BE": "Bruges", "Antwerp BE": "Anvers", "Gent BE": "Gand", "Leuven BE": "Louvain",
        "Mechelen BE": "Malines", "Ostend BE": "Ostende", "Kortrijk BE": "Courtrai", "The Hague NL": "La Haye", "Groningen NL": "Groningue", "Nijmegen NL": "Nimègue", "Copenhagen DK": "Copenhague", "Gothenburg SE": "Göteborg",
        "Warsaw PL": "Varsovie", "Kraków PL": "Cracovie", "Athens GR": "Athènes", "Thessaloníki GR": "Thessalonique", "Pátra GR": "Patras", "Irákleion GR": "Héraklion", "Piraeus GR": "Le Pirée",
        "Bucharest RO": "Bucarest", "Nicosia CY": "Nicosie", "Moscow RU": "Moscou", "Saint Petersburg RU": "Saint-Pétersbourg", "Kyiv UA": "Kiev", "Odesa UA": "Odessa", "Algiers DZ": "Alger",
        "Fes MA": "Fès", "Tangier MA": "Tanger", "Marrakesh MA": "Marrakech", "Meknes MA": "Meknès", "Cairo EG": "Le Caire", "Alexandria EG": "Alexandrie", "Jerusalem IL": "Jérusalem", "Beirut LB": "Beyrouth", "Damascus SY": "Damas",
        "Beijing CN": "Pékin", "Seoul KR": "Séoul", "Singapore SG": "Singapour", "Hanoi VN": "Hanoï", "Ho Chi Minh City VN": "Hô Chi Minh-Ville", "Kathmandu NP": "Katmandou", "Dubai AE": "Dubaï",
        "Cape Town ZA": "Le Cap", "Havana CU": "La Havane", "Mexico City MX": "Mexico", "New Orleans US": "La Nouvelle-Orléans", "Philadelphia US": "Philadelphie", "Ulan Bator MN": "Oulan-Bator",
    ]
    private static let italian = [
        "Rome IT": "Roma", "Milan IT": "Milano", "Naples IT": "Napoli", "Turin IT": "Torino", "Genoa IT": "Genova", "Florence IT": "Firenze", "Venice IT": "Venezia", "Padua IT": "Padova", "Mantua IT": "Mantova",
        "Zürich CH": "Zurigo", "Geneva CH": "Ginevra", "Basel CH": "Basilea", "Bern CH": "Berna", "Lausanne CH": "Losanna", "Luzern CH": "Lucerna", "Sankt Gallen CH": "San Gallo", "Fribourg CH": "Friburgo", "Chur CH": "Coira",
        "Schaffhausen CH": "Sciaffusa", "Zug CH": "Zugo", "Sitten CH": "Sion", "Paris FR": "Parigi", "Marseille FR": "Marsiglia", "Lyon FR": "Lione", "Nice FR": "Nizza", "Strasbourg FR": "Strasburgo", "Toulouse FR": "Tolosa",
        "Toulon FR": "Tolone", "Avignon FR": "Avignone", "Dunkirk FR": "Dunkerque", "Salzburg AT": "Salisburgo",
        "Munich DE": "Monaco di Baviera", "Berlin DE": "Berlino", "Hamburg DE": "Amburgo", "Köln DE": "Colonia", "Frankfurt am Main DE": "Francoforte", "Stuttgart DE": "Stoccarda", "Dresden DE": "Dresda", "Leipzig DE": "Lipsia",
        "Nuremberg DE": "Norimberga", "Bremen DE": "Brema", "Augsburg DE": "Augusta", "Regensburg DE": "Ratisbona", "Aachen DE": "Aquisgrana", "Mainz DE": "Magonza", "Freiburg DE": "Friburgo in Brisgovia", "Lübeck DE": "Lubecca",
        "Prague CZ": "Praga", "Pilsen CZ": "Plzeň", "Barcelona ES": "Barcellona", "Sevilla ES": "Siviglia", "Zaragoza ES": "Saragozza", "Córdoba ES": "Cordova", "Cadiz ES": "Cadice",
        "Donostia ES": "San Sebastián", "Gasteiz ES": "Vitoria", "Palma ES": "Palma di Maiorca", "Santiago de Compostela ES": "Santiago di Compostela", "London GB": "Londra", "Edinburgh GB": "Edimburgo", "Dublin IE": "Dublino", "Lisbon PT": "Lisbona",
        "Luxembourg LU": "Lussemburgo", "Brussels BE": "Bruxelles", "Brugge BE": "Bruges", "Antwerp BE": "Anversa", "Gent BE": "Gand", "Leuven BE": "Lovanio", "Ostend BE": "Ostenda", "The Hague NL": "L’Aia", "Copenhagen DK": "Copenaghen", "Stockholm SE": "Stoccolma",
        "Gothenburg SE": "Göteborg", "Warsaw PL": "Varsavia", "Kraków PL": "Cracovia", "Gdańsk PL": "Danzica", "Wrocław PL": "Breslavia", "Athens GR": "Atene", "Thessaloníki GR": "Salonicco", "Pátra GR": "Patrasso", "Irákleion GR": "Heraklion", "Piraeus GR": "Il Pireo",
        "Bucharest RO": "Bucarest", "Belgrade RS": "Belgrado", "Zagreb HR": "Zagabria", "Split HR": "Spalato", "Zadar HR": "Zara", "Pula HR": "Pola", "Rijeka HR": "Fiume", "Šibenik HR": "Sebenico", "Ljubljana SI": "Lubiana", 
        "Moscow RU": "Mosca", "Saint Petersburg RU": "San Pietroburgo", "Kyiv UA": "Kiev", "Lviv UA": "Leopoli", "Odesa UA": "Odessa", "Algiers DZ": "Algeri", "Tunis TN": "Tunisi", "Tangier MA": "Tangeri", "Marrakesh MA": "Marrakech",
        "Cairo EG": "Il Cairo", "Alexandria EG": "Alessandria d’Egitto", "Jerusalem IL": "Gerusalemme", "Damascus SY": "Damasco", "Beijing CN": "Pechino", "Seoul KR": "Seul", "Ho Chi Minh City VN": "Ho Chi Minh",
        "Cape Town ZA": "Città del Capo", "Havana CU": "L’Avana", "Mexico City MX": "Città del Messico", "Philadelphia US": "Filadelfia", "Vatican City VA": "Città del Vaticano",
    ]
    private static let spanish = [
        "Cadiz ES": "Cádiz", "Gasteiz ES": "Vitoria", "Donostia ES": "San Sebastián", "Castelló de la Plana ES": "Castellón de la Plana", "Paris FR": "París", "Marseille FR": "Marsella", "Nice FR": "Niza", "Strasbourg FR": "Estrasburgo",
        "Bordeaux FR": "Burdeos", "Avignon FR": "Aviñón", "Dunkirk FR": "Dunkerque", "Perpignan FR": "Perpiñán", "Lisbon PT": "Lisboa", "Porto PT": "Oporto",
        "Rome IT": "Roma", "Milan IT": "Milán", "Naples IT": "Nápoles", "Turin IT": "Turín", "Genoa IT": "Génova", "Bologna IT": "Bolonia", "Florence IT": "Florencia", "Venice IT": "Venecia", 
        "Bergamo IT": "Bérgamo", "Ravenna IT": "Rávena", "Modena IT": "Módena", 
        "Vienna AT": "Viena", "Salzburg AT": "Salzburgo", "Zürich CH": "Zúrich", "Geneva CH": "Ginebra", "Basel CH": "Basilea", "Bern CH": "Berna", "Lausanne CH": "Lausana", "Luzern CH": "Lucerna", "Sankt Gallen CH": "San Galo",
        "Fribourg CH": "Friburgo", "Sitten CH": "Sion", "Chur CH": "Coira", 
        "Munich DE": "Múnich", "Berlin DE": "Berlín", "Hamburg DE": "Hamburgo", "Köln DE": "Colonia", "Frankfurt am Main DE": "Fráncfort", "Dresden DE": "Dresde", "Nuremberg DE": "Núremberg", 
        "Aachen DE": "Aquisgrán", "Mainz DE": "Maguncia", "Freiburg DE": "Friburgo de Brisgovia", "Regensburg DE": "Ratisbona", "Augsburg DE": "Augsburgo", "Magdeburg DE": "Magdeburgo", "Saarbrücken DE": "Sarrebruck",
        "Prague CZ": "Praga", "London GB": "Londres", "Edinburgh GB": "Edimburgo", "Dublin IE": "Dublín", "Luxembourg LU": "Luxemburgo", "Brussels BE": "Bruselas", "Brugge BE": "Brujas", "Antwerp BE": "Amberes",
        "Gent BE": "Gante", "Leuven BE": "Lovaina", "Mechelen BE": "Malinas", "Liège BE": "Lieja", "Ostend BE": "Ostende", "The Hague NL": "La Haya", "Amsterdam NL": "Ámsterdam", "Rotterdam NL": "Róterdam", "Groningen NL": "Groninga",
        "Nijmegen NL": "Nimega", "Copenhagen DK": "Copenhague", "Stockholm SE": "Estocolmo", "Gothenburg SE": "Gotemburgo", "Warsaw PL": "Varsovia", "Kraków PL": "Cracovia", "Wrocław PL": "Breslavia",
        "Athens GR": "Atenas", "Thessaloníki GR": "Salónica", "Pátra GR": "Patras", "Irákleion GR": "Heraclión", "Piraeus GR": "El Pireo", "Bucharest RO": "Bucarest", "Belgrade RS": "Belgrado", "Ljubljana SI": "Liubliana", "Sofia BG": "Sofía",
        "Istanbul TR": "Estambul", "İzmir TR": "Esmirna", "Moscow RU": "Moscú", "Saint Petersburg RU": "San Petersburgo", "Kyiv UA": "Kiev", "Lviv UA": "Leópolis", 
        "Algiers DZ": "Argel", "Oran DZ": "Orán", "Tunis TN": "Túnez", "Tangier MA": "Tánger", "Marrakesh MA": "Marrakech", "Tétouan MA": "Tetuán", "Meknes MA": "Mequinez", "Cairo EG": "El Cairo", "Alexandria EG": "Alejandría",
        "Jerusalem IL": "Jerusalén", "Damascus SY": "Damasco", "Tokyo JP": "Tokio", "Beijing CN": "Pekín", "Shanghai CN": "Shanghái", "Seoul KR": "Seúl", "Singapore SG": "Singapur", "Hanoi VN": "Hanói", "Ho Chi Minh City VN": "Ciudad Ho Chi Minh",
        "Kathmandu NP": "Katmandú", "Sydney AU": "Sídney", "Johannesburg ZA": "Johannesburgo", "Cape Town ZA": "Ciudad del Cabo", "New York US": "Nueva York", "New Orleans US": "Nueva Orleans",
        "Philadelphia US": "Filadelfia", "Havana CU": "La Habana", "Mexico City MX": "Ciudad de México", "Rio de Janeiro BR": "Río de Janeiro", "Vatican City VA": "Ciudad del Vaticano",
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

    /// The town someone would name for this spot. A larger one may lie a little further away. Further than 20 km there is none, and a place with
    /// fewer than 100,000 people is not named beyond 12 km: at the Plitvice Lakes or on a ferry in the Channel nobody would say the village on the horizon.
    public func nearest(latitude: Double, longitude: Double) -> Town? {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        let reach = 20.0, small = 12.0, town: UInt8 = 133 /* 8 · log2(100,000) */, km = 111.2, across = cos(latitude * .pi / 180)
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
                    let people = bytes[4 + low * Self.row + 14], score = (far + 0.5) * exp2(-0.15 * max(Double(people) / 8, 8))
                    if far < (people < town ? small : reach), score < best?.score ?? .infinity { best = (low, score) }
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
