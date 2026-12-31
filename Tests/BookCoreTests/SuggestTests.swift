@testable import BookCore
import Foundation
import Testing

/// Noon of a day.
private func day(_ text: String, _ hour: Int = 12) -> Date {
    let n = text.split(separator: "-").map { Int($0)! }
    return Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: hour))!
}
private let flims = Town(name: "Flims", country: "CH"), prague = Town(name: "Prague", country: "CZ")
/// A day at the lake with the dog.
private func lake(_ kind: PageFacts.Kind, _ from: String = "2025-07-23", _ to: String = "2025-07-23") -> PageFacts {
    PageFacts(kind, [from, to].map { PhotoFacts(date: day($0), place: flims, latitude: 46.8, longitude: 9.3, seen: ["outdoor", "lake", "dog", "kayak"]) })
}

@Suite struct SuggestionsFromFacts {
    @Test func aTitleSaysWhereAndWhen() {
        #expect(lake(.title).plain(in: "en") == ["Flims, July 2025", "By the lake", "A day in Flims", "With the dog", "Flims", "23 July 2025", "Summer 2025"])
        #expect(lake(.title).plain(in: "de") == ["Flims, Juli 2025", "Am See", "Ein Tag in Flims", "Mit dem Hund", "Flims", "23. Juli 2025", "Sommer 2025"])
        #expect(lake(.title).plain(in: "cs") == ["Flims, červenec 2025", "U jezera", "Se psem", "Flims", "23. července 2025", "Léto 2025"])
    }
    @Test func aCaptionAndAText() {
        #expect(lake(.caption).plain(in: "en").prefix(3) == ["Flims, 23 July 2025", "By the lake, Flims", "By the lake"])
        #expect(lake(.text, "2025-07-23", "2025-07-25").plain(in: "en").prefix(2) == ["Flims, 23–25 July 2025. By the lake, with the dog.", "Three days in Flims, 23–25 July 2025."])
        #expect(lake(.text).plain(in: "cs").first == "Flims, 23. července 2025. U jezera, se psem.")
        let ice = PageFacts(.text, [PhotoFacts(date: day("2025-07-23"), seen: ["harbour", "ice_cream", "kayak"])])
        #expect(ice.plain(in: "de").first == "23. Juli 2025. Am Hafen, mit dem Kajak.")  // never "zeit für ein Eis"
    }
    @Test func datesAreAsExactAsItIsWorthSaying() {
        func date(_ from: String, _ to: String, _ language: String = "en") -> String? { lake(.title, from, to).date(in: language) }
        #expect(date("2025-07-03", "2025-07-09") == "3–9 July 2025")
        #expect(date("2025-07-03", "2025-07-09", "de") == "3.–9. Juli 2025")
        #expect(date("2025-07-03", "2025-07-09", "cs") == "3.–9. července 2025")
        #expect(date("2025-07-01", "2025-07-30") == "July 2025")
        #expect(date("2025-06-30", "2025-07-02") == "30 June – 2 July 2025" && date("2024-12-30", "2025-01-02", "cs") == "30. prosince 2024 – 2. ledna 2025")
        #expect(date("2025-05-10", "2025-07-30") == "May–July 2025" && date("2025-05-10", "2025-07-30", "cs") == "květen–červenec 2025")
        #expect(date("2025-01-01", "2025-12-30") == "2025")
        #expect(date("2023-11-01", "2025-12-30") == "2023–2025")
        #expect(PageFacts(.title, [PhotoFacts(date: .distantPast)]).date(in: "en") == nil)
    }
    @Test func aWeekendIsOne() {
        #expect(lake(.title, "2025-07-05", "2025-07-06").plain(in: "en").contains("A weekend in Flims"))
        #expect(lake(.title, "2025-07-06", "2025-07-07").plain(in: "de").contains("Zwei Tage in Flims"))
    }
    @Test func placesInTheLanguageAndOnlyThoseThatCount() {
        let photos = (0..<10).map { PhotoFacts(date: day("2025-04-05"), place: $0 < 6 ? prague : $0 < 9 ? flims : Town(name: "Nowhere", country: "CZ")) }
        let facts = PageFacts(.title, photos)
        #expect(facts.places == [prague, flims])
        #expect(facts.plain(in: "cs").first == "Praha a Flims, duben 2025")
        #expect(facts.plain(in: "de").first == "Prag und Flims, April 2025")
    }
    @Test func seasonsFollowTheHemisphere() {
        func title(_ latitude: Double?) -> [String] { PageFacts(.title, [PhotoFacts(date: day("2025-01-10"), place: flims, latitude: latitude)]).plain(in: "en") }
        #expect(title(46).contains("Winter 2025") && title(-33).contains("Summer 2025"))
        #expect(!title(3).joined().contains("er 2025") && !title(nil).contains("Winter 2025"))
    }
    @Test func aWinterHolidayHasTwoYears() {
        func title(_ from: String, _ to: String, _ language: String) -> String? { PageFacts(.title, [from, to].map { PhotoFacts(date: day($0), latitude: 46) }).plain(in: language).last }
        #expect(title("2024-12-27", "2025-01-03", "en") == "Winter 2024/25" && title("2024-12-27", "2025-01-03", "es") == "Invierno de 2024/25")
        #expect(title("2025-01-03", "2025-01-10", "en") == "Winter 2025")
    }
    /// The cover looks at some photos from all over the book, and the last day need not be among them.
    @Test func theDaysAreThoseOfAllPhotos() {
        let all = (0..<160).map { PhotoFacts(date: day($0 < 155 ? "2025-07-0\(3 + $0 * 6 / 155)" : "2025-07-09"), place: Town(name: "Rome", country: "IT")) }
        let some = (0..<16).map { all[$0 * all.count / 16] }, offers = PageFacts(.title, some, dates: all.map(\.date)).plain(in: "en")
        #expect(PageFacts(.title, some).date(in: "en") == "3–8 July 2025" && PageFacts(.title, some, dates: all.map(\.date)).date(in: "en") == "3–9 July 2025")
        #expect(offers.contains("A week in Rome") && !offers.contains("Six days in Rome"))
        #expect(PageFacts(.title, some, dates: [.distantPast]).days == nil)
        #expect(PageFacts(.title, [], names: ["Sicily"]).isEmpty && !PageFacts(.title, some).isEmpty)
    }
    @Test func daysAreOnlySpentWhereMostPhotosAreFrom() {
        let split = Town(name: "Split", country: "HR"), dubrovnik = Town(name: "Dubrovnik", country: "HR"), zermatt = Town(name: "Zermatt", country: "CH")
        let coast = [dubrovnik, dubrovnik, dubrovnik, dubrovnik, split, split, split, nil].enumerated().map { PhotoFacts(date: day("2025-07-0\($0.offset == 7 ? 7 : $0.offset + 1)"), place: $0.element) }
        let title = PageFacts(.title, coast).plain(in: "en"), text = PageFacts(.text, coast).plain(in: "en")
        #expect(title.first == "Dubrovnik and Split, July 2025" && !title.contains { $0.hasPrefix("A week") })
        #expect(text.first == "Dubrovnik and Split, 1–7 July 2025.")
        // One located photo out of five.
        let hut = (0..<5).map { PhotoFacts(date: day("2025-07-0\($0 + 1)"), place: $0 == 0 ? zermatt : nil) }
        #expect(PageFacts(.title, hut).plain(in: "en") == ["Zermatt, July 2025", "Zermatt", "1–5 July 2025"])
        #expect(PageFacts(.title, hut + hut.prefix(1) + hut.prefix(1) + hut.prefix(1)).plain(in: "en").contains("Five days in Zermatt"))
    }
    @Test func bothTownsWhenThereAreTwo() {
        let paris = Town(name: "Paris", country: "FR"), versailles = Town(name: "Versailles", country: "FR")
        func facts(_ first: Int, _ second: Int) -> PageFacts { PageFacts(.title, Array(repeating: PhotoFacts(date: day("2025-07-01"), place: paris), count: first) + Array(repeating: PhotoFacts(date: day("2025-07-01"), place: versailles), count: second)) }
        #expect(facts(4, 4).towns(in: "en") == ["Paris", "Versailles"] && facts(6, 2).towns(in: "en") == ["Paris"] && PageFacts(.title, []).towns(in: "en").isEmpty)
        #expect(PageFacts.joined(["Paris", "Versailles"], in: "en") == "Paris and Versailles" && PageFacts.joined(["Praha"], in: "cs") == "Praha" && PageFacts.joined([], in: "en") == "")
    }
    @Test func aThingSeenOnceNamesNoBook() {
        let photos = (0..<8).map { PhotoFacts(date: day("2025-07-01"), seen: $0 == 3 ? ["wine", "dog"] : $0 == 5 ? ["dog"] : []) }
        #expect(PageFacts(.title, photos).things.map(\.label) == ["dog"])
        #expect(PageFacts(.title, [photos[3]] + photos.prefix(3)).things.map(\.label) == ["wine", "dog"], "on a page of a few photos it does")
    }
    @Test func nothingIsSaidTwice() {
        for pair in [["christmas_tree", "christmas_decoration"], ["wedding", "wedding_dress"], ["camping", "tent"], ["wine", "beer"], ["chairlift", "cableway"], ["boat", "swimming"]] {
            for language in ["en", "de", "cs", "fr", "it", "es"] {
                let scenes = Set(pair.compactMap { Thing.known[$0]?.scene(in: language) })
                for text in PageFacts(.text, [PhotoFacts(date: day("2025-12-24"), seen: pair)]).plain(in: language) {
                    for scene in scenes { #expect(text.lowercased().components(separatedBy: scene.lowercased()).count <= 2, "\(text)") }
                }
            }
        }
    }
    /// Which country it is in is not said, neither to the model nor by it.
    @Test func jerusalemIsOnlyJerusalem() {
        let facts = PageFacts(.title, [PhotoFacts(date: day("2025-07-23"), place: Town(name: "Jerusalem", country: "IL"))])
        #expect(facts.told(in: "en").hasPrefix("Place: Jerusalem\nDate: "))
        #expect(facts.fault(in: "July in Jerusalem", "en") == nil && facts.fault(in: "July in Israel", "en") == "invented: israel")
    }
    @Test func aCarInTheStreetIsNoJourney() {
        let street = PageFacts(.caption, [PhotoFacts(date: day("2025-07-01"), place: flims, seen: ["automobile"])])
        #expect(street.plain(in: "en") == ["Flims, 1 July 2025", "Flims", "1 July 2025"])
        #expect(street.fault(in: "The car in Flims", "en") == nil)
    }
    @Test func withoutADateNobodyKnowsWhetherTheSunRises() {
        #expect(PageFacts(.title, [PhotoFacts(date: .distantPast, seen: ["sunset_sunrise", "lake"])]).things.map(\.label) == ["lake"])
    }
    @Test func theSunRisesInTheMorningOfItsPlace() {
        // Six in the evening in Sydney is early morning in Greenwich.
        let evening = Date(timeIntervalSince1970: 1_736_496_000)  // 10 January 2025, 08:00 UTC
        func seen(_ longitude: Double) -> [String] { PageFacts(.title, [PhotoFacts(date: evening, longitude: longitude, seen: ["sunset_sunrise"])]).things.map(\.label) }
        #expect(seen(151) == ["sunset"] && seen(0) == ["sunrise"])
    }
    @Test func anAlbumsNameStaysAsItWasWritten() {
        let facts = PageFacts(.title, [PhotoFacts(date: day("2025-07-23"))], names: ["  iPhone snaps ", ""])
        #expect(facts.plain(in: "en") == ["iPhone snaps", "23 July 2025"])
        #expect(PageFacts(.title, []).plain(in: "en").isEmpty)
    }
    @Test func inFrench() {
        #expect(lake(.title).plain(in: "fr") == ["Flims, juillet 2025", "Au bord du lac", "Un jour à Flims", "Avec le chien", "Flims", "23 juillet 2025", "Été 2025"])
        #expect(lake(.text, "2025-07-01", "2025-07-03").plain(in: "fr").prefix(2) == ["Flims, 1er–3 juillet 2025. Au bord du lac, avec le chien.", "Trois jours à Flims, 1er–3 juillet 2025."])
        #expect(lake(.title, "2025-07-05", "2025-07-06").plain(in: "fr").contains("Un week-end à Flims"))
        #expect(lake(.title, "2024-12-30", "2025-01-01").date(in: "fr") == "30 décembre 2024 – 1er janvier 2025" && lake(.title, "2025-05-10", "2025-07-30").date(in: "fr") == "mai–juillet 2025")
        // "Un jour à Le Caire" is wrong, so that offer is left out.
        let cairo = PageFacts(.title, [PhotoFacts(date: day("2025-07-23"), place: Town(name: "Cairo", country: "EG"))]).plain(in: "fr")
        #expect(cairo == ["Le Caire, juillet 2025", "Le Caire", "23 juillet 2025"])
    }
    @Test func inItalian() {
        #expect(lake(.title).plain(in: "it") == ["Flims, luglio 2025", "In riva al lago", "Un giorno a Flims", "Con il cane", "Flims", "23 luglio 2025", "Estate 2025"])
        #expect(lake(.text, "2025-07-23", "2025-07-25").plain(in: "it").prefix(2) == ["Flims, 23–25 luglio 2025. In riva al lago, con il cane.", "Tre giorni a Flims, 23–25 luglio 2025."])
        #expect(["Atene", "L’Avana", "La Spezia", "Roma"].map { PageFacts.at($0, in: "it") } == ["ad Atene", nil, nil, "a Roma"])
        #expect(["Edimburgo", "Roma"].map { PageFacts.and($0, in: "it") } == ["ed", "e"])
    }
    @Test func inSpanish() {
        #expect(lake(.title).plain(in: "es") == ["Flims, julio de 2025", "Junto al lago", "Un día en Flims", "Con el perro", "Flims", "23 de julio de 2025", "Verano de 2025"])
        #expect(lake(.text, "2025-07-23", "2025-07-25").plain(in: "es").prefix(2) == ["Flims, 23–25 de julio de 2025. Junto al lago, con el perro.", "Tres días en Flims, 23–25 de julio de 2025."])
        #expect(lake(.title, "2024-12-30", "2025-01-02").date(in: "es") == "30 de diciembre de 2024 – 2 de enero de 2025" && lake(.title, "2025-05-10", "2025-07-30").date(in: "es") == "mayo–julio de 2025")
        #expect(["Ibiza", "Roma", "Hiroshima"].map { PageFacts.and($0, in: "es") } == ["e", "y", "e"])
    }
    @Test func aFeastKeepsItsCapitalLetter() {
        func text(_ language: String) -> String? { PageFacts(.text, [PhotoFacts(date: day("2025-12-24"), seen: ["dog", "christmas_tree"])]).plain(in: language).first }
        #expect(text("en") == "24 December 2025. With the dog, Christmas." && text("fr") == "24 décembre 2025. Avec le chien, Noël.")
        func pumpkin(_ language: String) -> String? { PageFacts(.text, [PhotoFacts(date: day("2025-10-31"), seen: ["dog", "jack_o_lantern"])]).plain(in: language).first }
        #expect(pumpkin("en") == "31 October 2025. With the dog, Halloween." && pumpkin("es") == "31 de octubre de 2025. Con el perro, Halloween." && pumpkin("cs") == "31. října 2025. Se psem, halloween.")
    }
    @Test func everySceneIsThereInAllLanguages() {
        #expect(Thing.known.count == Thing.all.count)
        for thing in Thing.all {
            #expect(!thing.en.isEmpty && !thing.de.isEmpty)
            for language in ["en", "de", "cs"] { #expect(thing.scene(in: language)?.isEmpty != true) }
            for language in Thing.others.keys { #expect((thing.scene(in: language) == nil) == (thing.scene == nil), "\(thing.label) in \(language)") }
        }
        for (language, scenes) in Thing.others { #expect(scenes.keys.allSatisfy { Thing.known[$0] != nil }, "\(language) has one too many") }
    }
}

/// What a model may answer, and what of it is offered. None of these tests asks the real one.
@Suite struct WordsOfAModel {
    @Test(arguments: [
        "The dog by the lake", "Three quiet words", "Brienz Lake Kayak Dog Mountain", "Unforgettable memories by the lake", "Sunset over the lake", "Anna and the dog", "Two days by the lake", "Golden light on the water",
        "Lake, kayak, dog", "Dog by the lake", "The lake: a story", "The dog and the lake and the kayak on the water in summer", "A happy dog", "Lake",
        "The dog far from the lake", "A long day by the lake", "The dog and the big lake", "The lake was so good",
    ]) func onlyTheFirstOfTheseIsOffered(title: String) {
        #expect((lake(.title).fault(in: title, "en") == nil) == (title == "The dog by the lake"), "\(lake(.title).fault(in: title, "en") ?? "")")
    }
    @Test(arguments: [("Mit dem Hund am See", true), ("Der See in Flims", true), ("Ein Tag am Seeufer", true), ("Die Ruhe am See", false), ("Zwei Wochen am See", false), ("Unvergessliche Momente am See", false), ("Der Hund am Meer", false), ("See, Hund, Kajak", false), ("Der große See", false), ("Der See ist weit", false)])
    func german(title: String, isGood: Bool) { #expect((lake(.title).fault(in: title, "de") == nil) == isGood, "\(lake(.title).fault(in: title, "de") ?? "")") }

    @Test func wordsThatOnlyBeginAlikeAreInvented() {
        func fault(_ title: String, _ seen: [String], _ date: String = "2025-07-23", _ language: String = "en") -> String? { PageFacts(.title, [PhotoFacts(date: day(date, 18), place: flims, seen: seen)]).fault(in: title, language) }
        #expect(fault("A sunny day in Flims", ["sunset_sunrise"]) == "invented: sunny" && fault("The Sunday in Flims", ["sunset_sunrise"]) == "invented: sunday")
        #expect(fault("The Sunday in Flims", ["lake"], "2025-07-27") == nil, "on a Sunday")
        #expect(fault("The careful dog", ["automobile", "dog"]) == "invented: careful" && fault("A season by the sea", ["beach"]) == "invented: season")
        #expect(fault("The birthday by the lake", ["bird", "lake"]) == "invented: birthday" && fault("The birthday by the lake", ["birthday_cake", "lake"]) == nil)
        #expect(fault("The waterfall by the lake", ["lake"]) == "invented: waterfall" && fault("The waterfall by the lake", ["lake", "waterfall"]) == nil)
        #expect(fault("All the balloons in Flims", ["balloon"]) == nil && fault("All the balloons in Flims", ["soccer"]) == "invented: balloons")
        #expect(fault("Wir weinen in Flims", ["wine"], "2025-07-23", "de") == "invented: weinen" && fault("Hundert in Flims", ["dog"], "2025-07-23", "de") == "invented: hundert")
        #expect(fault("Der Wein in Flims", ["wine"], "2025-07-23", "de") == nil && fault("Die Hunde in Flims", ["dog"], "2025-07-23", "de") == nil)
    }
    @Test func aTextIsSentencesAndLakesOwnNothing() {
        let facts = lake(.text)
        #expect(facts.fault(in: "We were in Flims with the dog. The kayak went out on the lake.", "en") == nil)
        #expect(facts.fault(in: "The lake in Flims had the dog and the kayak.", "en") == "had")
        #expect(facts.fault(in: "We were in Flims with Anna and the dog on the lake.", "en") == "invented: anna")
    }
    @Test func anAnswerBecomesOffers() {
        let answer = "1. \"The dog by the lake\"\n- Out in the kayak.\n\n* **The lake and the kayak**\nThe lake, the dog\nBy the lake with the dog\nMagic moments\nthe water in July"
        // Without signs, without the bad ones, once each, and what only counts up at the end.
        #expect(lake(.title).accepted(answer, in: "en") == ["The dog by the lake", "Out in the kayak", "The water in July", "The lake and the kayak"])
    }
    @Test func theModelIsToldFactsInItsLanguage() {
        #expect(lake(.title).told(in: "en") == "Place: Flims, Switzerland\nDate: Wednesday, 23 July 2025\nIn the photos: lake, dog, kayak")
        #expect(lake(.caption, "2025-07-23", "2025-07-25").told(in: "de") == "Ort: Flims, Schweiz\nDatum: 23.–25. Juli 2025 (drei Tage)\nAuf dem Foto: See, Hund, Kajak")
    }
    @Test func itsExamplesPassItsOwnCheckExceptForTheirPlaces() {
        // The examples teach the model: a phrase the check would throw out for its form must not be among them.
        for kind in [PageFacts.Kind.title, .caption, .text] { for language in ["en", "de"] { for example in PageFacts.Example.of(kind, language) { for line in example.answer.split(separator: "\n") {
            let fault = lake(kind, "2022-05-03", "2022-05-05").fault(in: String(line), language)
            #expect(fault == nil || fault!.hasPrefix("invented") || fault == "says nothing", "\(line): \(fault ?? "")")
        } } } }
    }
    @Test func czechIsNeverAskedOfTheModel() { #expect(!PageFacts.hasModel(for: "cs") && !PageFacts.hasModel(for: "fr")) }
}
