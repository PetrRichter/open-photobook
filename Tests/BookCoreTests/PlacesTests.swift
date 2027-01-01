import BookCore
import Foundation
import Testing

@Suite struct FindingPlaces {
    static let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Places/places.bin").standardized
    let places = Places(file)!

    @Test(arguments: [
        ("Zermatt", 46.0200, 7.7486), ("Zermatt", 45.9833, 7.7844),  // in the village, and high above it
        ("Zürich", 47.3500, 8.5450), ("Zürich", 47.4110, 8.5450),    // on the lake, and in a district with a name of its own
        ("Kloten", 47.4580, 8.5550),                                 // a town beside a large one keeps its name
        ("Paris", 48.8584, 2.2945), ("Versailles", 48.8049, 2.1204), ("Vienna", 48.1845, 16.3122), ("Prague", 50.0909, 14.4005), ("Karlštejn", 49.9394, 14.1881),
        ("Sydney", -33.8910, 151.2770), ("Tokyo", 35.6595, 139.7005), ("San Francisco", 37.8199, -122.4783),
        // The city, not one of its parts: the Strip, Central Park and Times Square, Vyšehrad, Žižkov and the zoo in Troja, the Bund, King's Cross.
        ("Las Vegas", 36.1126, -115.1767), ("New York", 40.7812, -73.9665), ("New York", 40.7580, -73.9855), ("Brooklyn", 40.6602, -73.9690), ("Hoboken", 40.7440, -74.0320), ("Henderson", 36.0395, -114.9817),
        ("Prague", 50.0645, 14.4183), ("Prague", 50.0810, 14.4508), ("Prague", 50.1167, 14.4061), ("Roztoky", 50.1584, 14.3976), ("Shanghai", 31.2400, 121.4900), ("London", 51.5308, -0.1238),
        // Jerusalem, on every side: the Western Wall, the Dome of the Rock, the Holy Sepulchre, the Mount of Olives, Mount Scopus, Yad Vashem, Ein Karem. The towns beside it keep their names.
        ("Jerusalem", 31.7767, 35.2345), ("Jerusalem", 31.7780, 35.2354), ("Jerusalem", 31.7785, 35.2296), ("Jerusalem", 31.7791, 35.2451), ("Jerusalem", 31.7946, 35.2446), ("Jerusalem", 31.7742, 35.1756), ("Jerusalem", 31.7680, 35.1620),
        ("Bethlehem", 31.7043, 35.2076), ("Mevasseret Tsiyyon", 31.8019, 35.1507), ("Abū Dīs", 31.7622, 35.2617),
        // A small place is not named from far away, but from the mountain above it.
        ("Rakovica", 44.9044, 15.6106), ("Zermatt", 45.9566, 7.8147), ("Jørpeland", 58.9864, 6.1904), ("Lauterbrunnen", 46.5475, 7.9854),
    ]) func theTownSomeoneWouldName(name: String, latitude: Double, longitude: Double) {
        #expect(places.nearest(latitude: latitude, longitude: longitude)?.name == name)
    }

    @Test func theSeaHasNoTownAndNeitherHasNonsense() {
        for (latitude, longitude) in [(40.0, -40.0), (43.2, 15.0), (-60, 0), (90, 0), (-90, 180), (0, -180), (200, 10), (.nan, .nan)] { #expect(places.nearest(latitude: latitude, longitude: longitude) == nil) }
    }

    @Test func aVillageOnTheHorizonIsNotNamed() {
        #expect(places.nearest(latitude: 44.865, longitude: 15.582) == nil, "the Plitvice Lakes, 16 km from a village in the next country")
        #expect(places.nearest(latitude: 50.95, longitude: 1.4) == nil, "a ferry in the Channel")
    }

    /// A file with one town just west of the date line, and the same file cut short.
    @Test func acrossTheDateLineAndADamagedFile() throws {
        func bytes<T: FixedWidthInteger>(_ number: T) -> Data { withUnsafeBytes(of: number.littleEndian) { Data($0) } }
        let name = Data("Edge".utf8), row = bytes(Int32(-1_680_000)) + bytes(Int32(17_995_000)) + bytes(UInt32(0)) + Data("FJ".utf8) + Data([80, UInt8(name.count)])
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString), whole = bytes(UInt32(1)) + row + name
        defer { try? FileManager.default.removeItem(at: file) }
        try whole.write(to: file)
        let one = try #require(Places(file))
        #expect(one.nearest(latitude: -16.8, longitude: -179.98)?.name == "Edge" && one.nearest(latitude: -16.8, longitude: 179.9)?.name == "Edge")
        #expect(one.nearest(latitude: -16.8, longitude: -179) == nil)
        try whole.prefix(12).write(to: file)
        #expect(Places(file) == nil)
    }

    @Test func itIsQuick() {
        let start = ContinuousClock.now
        for i in 0..<200 { _ = places.nearest(latitude: 45 + Double(i) * 0.03, longitude: 8 + Double(i % 7)) }  // where towns are densest
        let each = (ContinuousClock.now - start) / 200
        #expect(each < .milliseconds(50), "\(each)")  // only that it does not go through all places: this build is not optimised, and the Mac may be busy
    }

    @Test func aDamagedFileIsNoList() throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(Places(file) == nil)
        try Data([9, 9, 9, 9, 1]).write(to: file); #expect(Places(file) == nil)
        try Data(contentsOf: Self.file).prefix(2_000_000).write(to: file); #expect(Places(file) == nil)
    }

    @Test func jerusalemHasItsNameInEachLanguage() throws {
        let wall = try #require(places.nearest(latitude: 31.7767, longitude: 35.2345))
        #expect(["en", "de", "cs", "fr", "it", "es"].map(wall.name(in:)) == ["Jerusalem", "Jerusalem", "Jeruzalém", "Jérusalem", "Gerusalemme", "Jerusalén"])
    }

    @Test func townsHaveTheirNameInEachLanguage() {
        let prague = Town(name: "Prague", country: "CZ"), here = Town(name: "Zermatt", country: "CH")
        #expect(["en", "de", "cs"].map(prague.name(in:)) == ["Prague", "Prag", "Praha"])
        #expect(["en", "de", "cs"].map(here.name(in:)) == ["Zermatt", "Zermatt", "Zermatt"])
        #expect(Town(name: "Cape Town", country: "ZA").name(in: "cs") == "Kapské Město" && Town(name: "Seoul", country: "KR").name(in: "cs") == "Soul" && Town(name: "Cape Town", country: "ZA").name(in: "de") == "Kapstadt")
        #expect(Town(name: "Paris", country: "US").name(in: "cs") == "Paris")
        #expect([("London", "GB"), ("Geneva", "CH"), ("Venice", "IT"), ("Cairo", "EG"), ("Lyon", "FR")].map { Town(name: $0.0, country: $0.1).name(in: "fr") } == ["Londres", "Genève", "Venise", "Le Caire", "Lyon"])
        #expect([("London", "GB"), ("Geneva", "CH"), ("Venice", "IT"), ("Munich", "DE"), ("Lugano", "CH")].map { Town(name: $0.0, country: $0.1).name(in: "it") } == ["Londra", "Ginevra", "Venezia", "Monaco di Baviera", "Lugano"])
        #expect([("London", "GB"), ("Geneva", "CH"), ("Cadiz", "ES"), ("New York", "US"), ("Bilbao", "ES")].map { Town(name: $0.0, country: $0.1).name(in: "es") } == ["Londres", "Ginebra", "Cádiz", "Nueva York", "Bilbao"])
    }
}
