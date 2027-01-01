import Foundation
import FoundationModels

extension PageFacts {
    /// Apple's model on this Mac is there, switched on, and can write this language. Nothing is ever sent anywhere.
    public static func hasModel(for language: String) -> Bool {
        // Only for these there are instructions and a list of words; Czech the model cannot write.
        ["en", "de"].contains(language) && SystemLanguageModel.default.isAvailable && SystemLanguageModel.default.supportsLocale(Locale(identifier: language))
    }

    /// Why the model finds nothing now though this Mac has it; nil also where it could not help with these photos.
    public enum Missing: Sendable { case switchedOff, loading }
    public func missingModel(for language: String) -> Missing? {
        guard ["en", "de"].contains(language), !things.isEmpty, kind != .text || language != "de" else { return nil }
        return switch SystemLanguageModel.default.availability {
        case .unavailable(.appleIntelligenceNotEnabled): .switchedOff
        case .unavailable(.modelNotReady): .loading
        default: nil
        }
    }

    /// Asks the model once, about a second. What comes back can be offered; it may be nothing.
    public func written(in language: String) async throws -> [String] {
        if things.isEmpty { return [] }  // it would only write about its examples
        if kind == .text, language == "de" { return [] }  // its longer German has mistakes in the grammar, and those would be printed
        let examples = Example.of(kind, language)
        var entries: [Transcript.Entry] = [.instructions(.init(segments: [.text(.init(content: Self.instructions(kind, language)))], toolDefinitions: []))]
        for example in examples {
            entries.append(.prompt(.init(segments: [.text(.init(content: example.facts))])))
            entries.append(.response(.init(assetIDs: [], segments: [.text(.init(content: example.answer))])))
        }
        let session = LanguageModelSession(transcript: Transcript(entries: entries))
        let answer = try await session.respond(to: told(in: language), options: GenerationOptions(sampling: .random(probabilityThreshold: 0.9), temperature: 0.8, maximumResponseTokens: 260)).content
        return accepted(answer, in: language)
    }

    // The examples do most of the work. They come from a place and things that are rarely in a book, so that a copy is noticed by `fault`.
    static func instructions(_ kind: Kind, _ language: String) -> String {
        switch (kind, language) {
        case (.title, "de"): """
            Du schreibst Überschriften für die Seiten eines gedruckten Fotobuchs einer Familie. Zu jeder Seite bekommst du, was bekannt ist. Antworte mit acht verschiedenen deutschen Überschriften, eine pro Zeile, und sonst nichts.
            Eine Überschrift hat zwei bis sechs Wörter. Sie klingt so, wie man wirklich spricht, und handelt von ein oder zwei Dingen auf den Fotos. In einigen kommt der Ort vor. Keine Aufzählungen.
            Schreibe nur, was bekannt ist. Nichts über Licht, Wetter, Tageszeit, Geräusche, Gefühle oder Namen von Menschen.
            """
        case (.title, _): """
            You write headings for the pages of a family's printed photo book. For each page you get what is known. Answer with eight different headings, one in each line, and nothing else.
            A heading has two to six words. It is a phrase people would really say, with its articles ("the", "a"), about one or two things from the photos. Name the place in some of them. No lists.
            Only say what is known. Nothing about light, weather, time of day, sounds, feelings or people's names.
            """
        case (.caption, "de"): """
            Du schreibst Bildunterschriften für einzelne Fotos im gedruckten Fotobuch einer Familie. Zu jedem Foto bekommst du, was bekannt ist. Antworte mit acht verschiedenen deutschen Bildunterschriften, eine pro Zeile, und sonst nichts.
            Eine Bildunterschrift hat drei bis neun Wörter. Sie klingt so, wie man wirklich spricht, und handelt von ein oder zwei Dingen auf dem Foto. In einigen kommt der Ort vor. Keine Aufzählungen.
            Schreibe nur, was bekannt ist. Nichts über Licht, Wetter, Tageszeit, Geräusche, Gefühle oder Namen von Menschen.
            """
        case (.caption, _): """
            You write captions for single photos in a family's printed photo book. For each photo you get what is known. Answer with eight different captions, one in each line, and nothing else.
            A caption has three to nine words. It is something people would really say, with its articles ("the", "a"), about one or two things in the photo. Name the place in some of them. No lists.
            Only say what is known. Nothing about light, weather, time of day, sounds, feelings or people's names.
            """
        case (.text, "de"): """
            Du schreibst einen kurzen Text für eine Seite im gedruckten Fotobuch einer Familie. Zu jeder Seite bekommst du, was bekannt ist. Antworte mit fünf verschiedenen deutschen Texten, einer pro Zeile, und sonst nichts.
            Ein Text hat ein oder zwei kurze Sätze, höchstens 25 Wörter, wie auf einer Postkarte an Freunde: schlicht, in der Vergangenheit, mit „wir“. Nenne den Ort.
            Schreibe nur, was bekannt ist. Nichts über Licht, Wetter, Tageszeit, Geräusche, Gefühle oder Namen von Menschen.
            """
        case (.text, _): """
            You write a short text for a page of a family's printed photo book. For each page you get what is known. Answer with five different texts, one in each line, and nothing else.
            A text is one or two short sentences, at most 25 words, as in a postcard to a friend: plain, in the past tense, with "we". Name the place.
            Only say what is known. Nothing about light, weather, time of day, sounds, feelings or people's names.
            """
        }
    }

    struct Example {
        let facts: String, answer: String
        static func of(_ kind: Kind, _ language: String) -> [Example] {
            switch (kind, language) {
            case (.title, "de"): [
                Example(facts: "Ort: Brighton, Vereinigtes Königreich\nDatum: 3.–5. Mai 2022 (drei Tage)\nAuf den Fotos: Pier, Fahrrad, Möwe, Hund", answer: "Drei Tage in Brighton\nMit dem Rad zum Pier\nDer Hund und die Möwen\nEinmal über den Pier\nBrighton mit Hund\nMit den Rädern unterwegs\nDie Möwen von Brighton\nBis ans Ende des Piers"),
                Example(facts: "Datum: Sonntag, 9. Oktober 2022\nAuf den Fotos: Kürbis, Suppe, Küche", answer: "Der Tag des Kürbisses\nSuppe für alle\nVom Kürbis zur Suppe\nEin Sonntag in der Küche\nErst Kürbis, dann Suppe\nKürbisse auf dem Küchentisch\nHeute gibt es Suppe\nEin Kürbis kommt selten allein")]
            case (.title, _): [
                Example(facts: "Place: Brighton, United Kingdom\nDate: 3–5 May 2022 (three days)\nIn the photos: pier, bicycle, seagull, dog", answer: "Three days in Brighton\nBy bike to the pier\nThe dog and the seagulls\nA walk on the pier\nBrighton with the dog\nOut and about by bike\nThe seagulls of Brighton\nAll the way to the pier"),
                Example(facts: "Date: Sunday, 9 October 2022\nIn the photos: pumpkin, soup, kitchen", answer: "The day of the pumpkin\nSoup for everyone\nFrom pumpkin to soup\nA Sunday in the kitchen\nFirst pumpkin, then soup\nPumpkins on the kitchen table\nToday there is soup\nOne pumpkin after the other")]
            case (.caption, "de"): [
                Example(facts: "Ort: Brighton, Vereinigtes Königreich\nDatum: Dienstag, 3. Mai 2022\nAuf dem Foto: Pier, Fahrrad, Hund", answer: "Der Hund wartet auf die Räder\nAuf dem Pier in Brighton\nEine Pause mitten auf dem Pier\nMit dem Hund bis ans Ende des Piers\nMit den Rädern durch Brighton\nDie Räder stehen am Pier\nErst einmal eine Runde über den Pier\nAuch der Hund war dabei"),
                Example(facts: "Datum: Sonntag, 9. Oktober 2022\nAuf dem Foto: Kürbis, Küche", answer: "Dieser Kürbis muss in den Topf\nEin Kürbis nimmt die Küche ein\nWer soll das alles essen\nDer Kürbis vor der Suppe\nEin Sonntag mit Kürbis\nDie Küche am Kürbistag\nEin Kürbis für alle\nNoch ist der Kürbis ganz")]
            case (.caption, _): [
                Example(facts: "Place: Brighton, United Kingdom\nDate: Tuesday, 3 May 2022\nIn the photo: pier, bicycle, dog", answer: "The dog waits for the bikes\nOn the pier in Brighton\nA break halfway along the pier\nWith the dog on the pier\nWe took the bikes to Brighton\nThe bikes had to stay outside\nFirst a walk along the pier\nEven the dog came along"),
                Example(facts: "Date: Sunday, 9 October 2022\nIn the photo: pumpkin, kitchen", answer: "This one goes into the pot\nA pumpkin takes over the kitchen\nThe pumpkin before it became soup\nA Sunday with a pumpkin\nThe kitchen on pumpkin day\nOne pumpkin for everyone\nA whole pumpkin to get through\nThe pumpkin is still whole")]
            case (.text, "de"): [
                Example(facts: "Ort: Brighton, Vereinigtes Königreich\nDatum: 3.–5. Mai 2022 (drei Tage)\nAuf den Fotos: Pier, Fahrrad, Möwe, Hund", answer: "Drei Tage in Brighton, mit den Rädern und dem Hund. Wir sind bis ans Ende des Piers gegangen.\nWir haben die Räder nach Brighton mitgenommen. Der Hund wollte zu den Möwen.\nIm Mai waren wir drei Tage in Brighton. Die meiste Zeit waren wir am Pier.\nIn Brighton sind wir mit dem Rad gefahren. Der Hund war auch dabei.\nWir waren in Brighton und haben die Möwen besucht."),
                Example(facts: "Datum: Sonntag, 9. Oktober 2022\nAuf den Fotos: Kürbis, Suppe, Küche", answer: "Ein Kürbis, ein ganzer Sonntag und sehr viel Suppe.\nDiesen Sonntag haben wir in der Küche verbracht. Aus dem Kürbis wurde Suppe.\nDas war der Tag des Kürbisses. Am Ende gab es Suppe für alle.\nWir haben einen Kürbis gefunden und Suppe gemacht.\nAn diesem Sonntag gab es Kürbissuppe, und zwar für alle.")]
            case (.text, _): [
                Example(facts: "Place: Brighton, United Kingdom\nDate: 3–5 May 2022 (three days)\nIn the photos: pier, bicycle, seagull, dog", answer: "Three days in Brighton, with the bikes and the dog. We went all the way to the end of the pier.\nWe took the bikes to Brighton. The dog wanted to meet the seagulls.\nIn May we went to Brighton for three days. We spent most of the time on the pier.\nWe saw Brighton by bike, and the dog came along.\nWe were in Brighton and went to see the seagulls."),
                Example(facts: "Date: Sunday, 9 October 2022\nIn the photos: pumpkin, soup, kitchen", answer: "One pumpkin, a whole Sunday and a lot of soup.\nWe spent this Sunday in the kitchen. The pumpkin became soup.\nThis was the day of the pumpkin. In the end there was soup for everyone.\nWe found a pumpkin and made soup.\nOn this Sunday there was pumpkin soup, and a lot of it.")]
            }
        }
    }
}
