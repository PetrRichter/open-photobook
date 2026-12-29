import CoreGraphics
import Vision


/// What can be seen in family photos, by the names Apple's Vision has for it, and how a page speaks of it. Only what is in this list is ever
/// suggested, so that no word comes onto a page that is not in the photos.
struct Thing: Sendable {
    let label: String
    /// Beginnings of the words that may be used when it is there. The first German one is its name.
    let en: [String], de: [String]
    /// "By the lake", "Am See", "U jezera"
    let scene: (en: String, de: String, cs: String)?

    init(_ label: String, _ en: String, _ de: String, _ scene: (String, String, String)? = nil) {
        self.label = label; self.en = en.split(separator: " ").map(String.init); self.de = de.split(separator: " ").map(String.init); self.scene = scene
    }
    func scene(in language: String) -> String? {
        switch language { case "de": scene?.de; case "cs": scene?.cs; default: Self.others[language].map { $0[label] } ?? scene?.en }
    }
    /// The languages that only have scenes: no model is asked in them, so they need no words for it. A test says when one is missing here.
    static let others = ["fr": french, "it": italian, "es": spanish]
    var name: String { label == "cityscape" ? "city" : label.replacing("_", with: " ") }

    static let known = Dictionary(uniqueKeysWithValues: all.map { ($0.label, $0) })
    static let all: [Thing] = [
        // Out and about
        Thing("lake", "lake shore water", "See Seen Ufer Wasser", ("By the lake", "Am See", "U jezera")),
        Thing("beach", "beach sand sea shore coast", "Strand Sand Meer Küste", ("At the beach", "Am Strand", "Na pláži")),
        Thing("ocean", "sea ocean coast shore water wave", "Meer Küste Ufer Wasser Welle", ("By the sea", "Am Meer", "U moře")),
        Thing("shore", "shore water", "Ufer Wasser", ("By the water", "Am Wasser", "U vody")),
        Thing("river", "river riverbank water", "Fluss Flüsse Ufer Wasser", ("By the river", "Am Fluss", "U řeky")),
        Thing("waterfall", "waterfall water", "Wasserfall Wasserfälle Wasser", ("At the waterfall", "Am Wasserfall", "U vodopádu")),
        Thing("island", "island", "Insel", ("On the island", "Auf der Insel", "Na ostrově")),
        Thing("harbour", "harbour harbor port boat", "Hafen Häfen Boot", ("In the harbour", "Am Hafen", "V přístavu")),
        Thing("lighthouse", "lighthouse", "Leuchtturm", ("At the lighthouse", "Am Leuchtturm", "U majáku")),
        Thing("mountain", "mountain", "Berg Gebirge", ("In the mountains", "In den Bergen", "V horách")),
        Thing("glacier", "glacier ice", "Gletscher Eis", ("At the glacier", "Am Gletscher", "U ledovce")),
        Thing("canyon", "canyon", "Schlucht"),
        Thing("cliff", "cliff rock", "Felsen Klippe"),
        Thing("cave", "cave", "Höhle", ("In the cave", "In der Höhle", "V jeskyni")),
        Thing("desert", "desert sand", "Wüste Sand", ("In the desert", "In der Wüste", "V poušti")),
        Thing("forest", "forest wood tree", "Wald Wälder Baum Bäume", ("In the forest", "Im Wald", "V lese")),
        Thing("snow", "snow", "Schnee", ("In the snow", "Im Schnee", "Na sněhu")),
        Thing("rainbow", "rainbow", "Regenbogen", ("A rainbow", "Ein Regenbogen", "Duha")),
        // Vision only knows "sunset_sunrise"; `PhotoFacts` finds out which.
        Thing("sunset", "sunset sun sky", "Sonnenuntergang Sonne Himmel", ("Sunset", "Sonnenuntergang", "Západ slunce")),
        Thing("sunrise", "sunrise sun sky", "Sonnenaufgang Sonne Himmel", ("Sunrise", "Sonnenaufgang", "Východ slunce")),
        Thing("night_sky", "night sky star", "Nachthimmel Nacht Sterne", ("At night", "In der Nacht", "V noci")),
        Thing("garden", "garden", "Garten Gärten", ("In the garden", "Im Garten", "Na zahradě")),
        Thing("flower", "flower bloom blossom", "Blume Blüte", ("Among the flowers", "Zwischen Blumen", "Mezi květinami")),
        Thing("park", "park", "Park", ("In the park", "Im Park", "V parku")),
        Thing("vineyard", "vineyard vine", "Weinberg Reben", ("Among the vines", "In den Reben", "Na vinici")),
        Thing("farm", "farm", "Bauernhof Hof", ("On the farm", "Auf dem Bauernhof", "Na farmě")),
        // In town
        Thing("cityscape", "city town street", "Stadt Straße", ("In the city", "In der Stadt", "Ve městě")),
        Thing("street", "street town", "Straße Gasse"),
        Thing("bridge", "bridge", "Brücke", ("By the bridge", "An der Brücke", "U mostu")),
        Thing("castle", "castle", "Burg Schloss"),
        Thing("tower", "tower", "Turm Türme"),
        Thing("fountain", "fountain water", "Brunnen Wasser", ("At the fountain", "Am Brunnen", "U kašny")),
        Thing("stairs", "stair step climb", "Treppe Stufe"),
        Thing("museum", "museum", "Museum", ("In the museum", "Im Museum", "V muzeu")),
        Thing("aquarium", "aquarium fish", "Aquarium Fisch", ("In the aquarium", "Im Aquarium", "V akváriu")),
        Thing("zoo", "zoo animal", "Zoo Tier", ("At the zoo", "Im Zoo", "V zoo")),
        Thing("playground", "playground play", "Spielplatz spiel Spiel", ("At the playground", "Auf dem Spielplatz", "Na hřišti")),
        Thing("amusement_park", "ride amusement", "Freizeitpark Fahrt", ("A day of rides", "Im Freizeitpark", "V zábavním parku")),
        // On the way, and moving
        Thing("train", "train rail", "Zug Züge Bahn", ("By train", "Mit dem Zug", "Vlakem")),
        Thing("airplane", "plane flight fly flew", "Flugzeug Flug geflogen", ("By plane", "Mit dem Flugzeug", "Letadlem")),
        Thing("automobile", "car drive drove road", "Auto Fahrt gefahren", ("On the road", "Unterwegs", "Na cestě")),
        Thing("motorcycle", "motorbike motorcycle ride rode", "Motorrad Fahrt gefahren", ("By motorbike", "Mit dem Motorrad", "Na motorce")),
        Thing("bicycle", "bike biking bicycle cycl ride rode", "Fahrrad Rad Räder Fahrräder Fahrt gefahren", ("By bike", "Mit dem Rad", "Na kole")),
        Thing("boat", "boat water", "Boot Wasser gefahren", ("Out on the water", "Auf dem Wasser", "Na vodě")),
        Thing("sailboat", "sail boat water", "Segelboot Segel gesegelt Boot Wasser", ("Under sail", "Unter Segeln", "Pod plachtami")),
        Thing("cruise_ship", "ship water", "Schiff Wasser", ("On the ship", "Auf dem Schiff", "Na lodi")),
        Thing("kayak", "kayak paddl boat water", "Kajak Paddel paddel gepaddelt Boot Wasser", ("Out in the kayak", "Mit dem Kajak", "Na kajaku")),
        Thing("canoe", "canoe paddl boat water", "Kanu Paddel paddel gepaddelt Boot Wasser", ("Out in the canoe", "Mit dem Kanu", "Na kánoi")),
        Thing("chairlift", "chairlift lift", "Sessellift Lift Bahn", ("Up with the lift", "Mit dem Lift nach oben", "Lanovkou nahoru")),
        Thing("cableway", "cable lift gondola", "Seilbahn Bahn Gondel", ("Up by cable car", "Mit der Seilbahn nach oben", "Lanovkou nahoru")),
        Thing("hiking", "hik walk trail path", "Wanderung wander gewandert Weg", ("On a hike", "Auf Wanderung", "Na túře")),
        Thing("rock_climbing", "climb rock", "Klettern kletter geklettert Felsen", ("Climbing", "Beim Klettern", "Na skále")),
        Thing("camping", "camp tent", "Zelten Zelt gezeltet Camping", ("In the tent", "Im Zelt", "Pod stanem")),
        Thing("tent", "tent camp", "Zelt Camping", ("In the tent", "Im Zelt", "Pod stanem")),
        Thing("fishing", "fish", "Angeln Angel geangelt Fisch", ("Gone fishing", "Beim Angeln", "Na rybách")),
        Thing("swimming", "swim swam water", "Schwimmen schwimm geschwommen Baden gebadet Wasser", ("In the water", "Im Wasser", "Ve vodě")),
        Thing("pool", "pool swim swam water", "Pool Becken schwimm geschwommen Wasser", ("At the pool", "Am Pool", "U bazénu")),
        Thing("underwater", "underwater water", "Unterwasser Wasser", ("Under water", "Unter Wasser", "Pod vodou")),
        Thing("surfing", "surf board wave ride rode", "Surfen Surf surf Brett Wellen", ("On the board", "Auf dem Brett", "Na prkně")),
        Thing("skiing", "ski slope snow", "Skifahren Ski Piste Schnee gefahren", ("On skis", "Auf Skiern", "Na lyžích")),
        Thing("snowboarding", "snowboard slope snow", "Snowboard Piste Schnee gefahren", ("On the snowboard", "Auf dem Snowboard", "Na snowboardu")),
        Thing("sledding", "sled snow", "Schlitten Schnee", ("On the sled", "Mit dem Schlitten", "Na sáňkách")),
        Thing("snowman", "snowman snow", "Schneemann Schnee", ("The snowman", "Der Schneemann", "Sněhulák")),
        Thing("ice_skating", "ice skat", "Schlittschuhe Eis", ("On the ice", "Auf dem Eis", "Na ledě")),
        Thing("soccer", "football ball game match play", "Fußball Ball Spiel spiel", ("Football", "Fußball", "Fotbal")),
        Thing("stadium", "stadium game match", "Stadion Spiel", ("At the stadium", "Im Stadion", "Na stadionu")),
        // Celebrating, and eating
        Thing("birthday_cake", "birthday cake party celebrat", "Geburtstagskuchen Geburtstag Kuchen Torte Fest feier gefeiert", ("Birthday", "Geburtstag", "Narozeniny")),
        Thing("christmas_tree", "christmas tree", "Weihnachtsbaum Weihnacht Christbaum Baum", ("Christmas", "Weihnachten", "Vánoce")),
        Thing("christmas_decoration", "christmas", "Weihnachtsschmuck Weihnacht", ("Christmas", "Weihnachten", "Vánoce")),
        Thing("easter_egg", "easter egg", "Osterei Oster", ("Easter", "Ostern", "Velikonoce")),
        Thing("jack_o_lantern", "halloween pumpkin", "Halloween Kürbis", ("Halloween", "Halloween", "Halloween")),
        Thing("pumpkin", "pumpkin", "Kürbis"),
        Thing("gift", "gift present wrapped unwrap", "Geschenk", ("Time for presents", "Zeit für Geschenke", "Čas na dárky")),
        Thing("candle", "candle", "Kerze"),
        Thing("balloon", "balloon", "Luftballon Ballon"),
        Thing("wedding", "wedding", "Hochzeit", ("The wedding", "Die Hochzeit", "Svatba")),
        Thing("wedding_dress", "wedding bride dress", "Brautkleid Hochzeit Braut", ("The wedding", "Die Hochzeit", "Svatba")),
        Thing("graduation", "graduation", "Abschlussfeier Abschluss", ("Graduation", "Der Abschluss", "Promoce")),
        Thing("concert", "concert music stage", "Konzert Musik Bühne", ("At the concert", "Im Konzert", "Na koncertě")),
        Thing("fireworks", "firework", "Feuerwerk", ("Fireworks", "Feuerwerk", "Ohňostroj")),
        Thing("restaurant", "restaurant table meal eat ate food", "Restaurant Tisch Essen essen gegessen", ("At the table", "Am Tisch", "U stolu")),
        Thing("pizza", "pizza", "Pizza", ("Time for pizza", "Zeit für Pizza", "Čas na pizzu")),
        Thing("grill", "barbecue grill", "Grill gegrillt", ("Barbecue", "Beim Grillen", "Grilování")),
        Thing("ice_cream", "ice cream", "Eis", ("Time for ice cream", "Zeit für ein Eis", "Čas na zmrzlinu")),
        Thing("cake", "cake", "Kuchen Torte", ("Time for cake", "Zeit für Kuchen", "Čas na dort")),
        Thing("coffee", "coffee", "Kaffee", ("Time for coffee", "Zeit für Kaffee", "Čas na kávu")),
        Thing("wine", "wine glass", "Wein", ("Cheers", "Zum Wohl", "Na zdraví")),
        Thing("beer", "beer", "Bier", ("Cheers", "Zum Wohl", "Na zdraví")),
        // Who was there
        Thing("dog", "dog paw", "Hund Pfote", ("With the dog", "Mit dem Hund", "Se psem")),
        Thing("cat", "cat paw", "Katze Pfote", ("The cat", "Die Katze", "Kočka")),
        Thing("horse", "horse", "Pferd", ("With the horses", "Bei den Pferden", "U koní")),
        Thing("cow", "cow", "Kuh Kühe"),
        Thing("sheep", "sheep", "Schaf"),
        Thing("bird", "bird", "Vogel Vögel"),
        Thing("child", "child kid", "Kind"),
        Thing("baby", "baby", "Baby"),  // not "people": nobody calls their family that
    ]
    private static let french: [String: String] = [
        "lake": "Au bord du lac", "beach": "À la plage", "ocean": "Au bord de la mer", "shore": "Au bord de l’eau", "river": "Au bord de la rivière",
        "waterfall": "À la cascade", "island": "Sur l’île", "harbour": "Au port", "lighthouse": "Au pied du phare", "mountain": "À la montagne",
        "glacier": "Au glacier", "cave": "Dans la grotte", "desert": "Dans le désert", "forest": "En forêt", "snow": "Dans la neige",
        "rainbow": "Un arc-en-ciel", "sunset": "Coucher de soleil", "sunrise": "Lever de soleil", "night_sky": "La nuit", "garden": "Au jardin",
        "flower": "Au milieu des fleurs", "park": "Au parc", "vineyard": "Dans les vignes", "farm": "À la ferme",
        "cityscape": "En ville", "bridge": "Près du pont", "fountain": "À la fontaine", "museum": "Au musée", "aquarium": "À l’aquarium", "zoo": "Au zoo",
        "playground": "À l’aire de jeux", "amusement_park": "Au parc d’attractions",
        "train": "En train", "airplane": "En avion", "automobile": "En route", "motorcycle": "À moto", "bicycle": "À vélo", "boat": "Sur l’eau",
        "sailboat": "À la voile", "cruise_ship": "Sur le bateau", "kayak": "En kayak", "canoe": "En canoë", "chairlift": "En télésiège", "cableway": "En téléphérique",
        "hiking": "En randonnée", "rock_climbing": "À l’escalade", "camping": "Sous la tente", "tent": "Sous la tente", "fishing": "À la pêche",
        "swimming": "Dans l’eau", "pool": "À la piscine", "underwater": "Sous l’eau", "surfing": "Sur la planche", "skiing": "À ski", "snowboarding": "En snowboard",
        "sledding": "Sur la luge", "snowman": "Le bonhomme de neige", "ice_skating": "Sur la glace", "soccer": "Football", "stadium": "Au stade",
        "birthday_cake": "Anniversaire", "christmas_tree": "Noël", "christmas_decoration": "Noël", "easter_egg": "Pâques", "jack_o_lantern": "Halloween",
        "gift": "L’heure des cadeaux", "wedding": "Le mariage", "wedding_dress": "Le mariage", "graduation": "La remise des diplômes",
        "concert": "Au concert", "fireworks": "Feu d’artifice", "restaurant": "À table", "pizza": "L’heure de la pizza", "grill": "Barbecue",
        "ice_cream": "L’heure de la glace", "cake": "L’heure du gâteau", "coffee": "L’heure du café", "wine": "Santé", "beer": "Santé",
        "dog": "Avec le chien", "cat": "Le chat", "horse": "Avec les chevaux",
    ]
    private static let italian: [String: String] = [
        "lake": "In riva al lago", "beach": "In spiaggia", "ocean": "Al mare", "shore": "In riva all’acqua", "river": "Lungo il fiume",
        "waterfall": "Alla cascata", "island": "Sull’isola", "harbour": "Al porto", "lighthouse": "Al faro", "mountain": "In montagna",
        "glacier": "Al ghiacciaio", "cave": "Nella grotta", "desert": "Nel deserto", "forest": "Nel bosco", "snow": "Sulla neve",
        "rainbow": "Un arcobaleno", "sunset": "Tramonto", "sunrise": "Alba", "night_sky": "Di notte", "garden": "In giardino",
        "flower": "Tra i fiori", "park": "Al parco", "vineyard": "Tra le vigne", "farm": "In fattoria",
        "cityscape": "In città", "bridge": "Al ponte", "fountain": "Alla fontana", "museum": "Al museo", "aquarium": "All’acquario", "zoo": "Allo zoo",
        "playground": "Al parco giochi", "amusement_park": "Al luna park",
        "train": "In treno", "airplane": "In aereo", "automobile": "In viaggio", "motorcycle": "In moto", "bicycle": "In bicicletta", "boat": "Sull’acqua",
        "sailboat": "A vela", "cruise_ship": "Sulla nave", "kayak": "In kayak", "canoe": "In canoa", "chairlift": "In seggiovia", "cableway": "In funivia",
        "hiking": "In escursione", "rock_climbing": "In arrampicata", "camping": "In tenda", "tent": "In tenda", "fishing": "A pesca",
        "swimming": "In acqua", "pool": "In piscina", "underwater": "Sott’acqua", "surfing": "Sulla tavola", "skiing": "Sugli sci", "snowboarding": "Sullo snowboard",
        "sledding": "Sulla slitta", "snowman": "Il pupazzo di neve", "ice_skating": "Sul ghiaccio", "soccer": "Calcio", "stadium": "Allo stadio",
        "birthday_cake": "Compleanno", "christmas_tree": "Natale", "christmas_decoration": "Natale", "easter_egg": "Pasqua", "jack_o_lantern": "Halloween",
        "gift": "È ora dei regali", "wedding": "Il matrimonio", "wedding_dress": "Il matrimonio", "graduation": "Il diploma",
        "concert": "Al concerto", "fireworks": "Fuochi d’artificio", "restaurant": "A tavola", "pizza": "È ora di pizza", "grill": "Grigliata",
        "ice_cream": "È ora di gelato", "cake": "È ora di torta", "coffee": "È ora di caffè", "wine": "Salute", "beer": "Salute",
        "dog": "Con il cane", "cat": "Il gatto", "horse": "Con i cavalli",
    ]
    private static let spanish: [String: String] = [
        "lake": "Junto al lago", "beach": "En la playa", "ocean": "Junto al mar", "shore": "Junto al agua", "river": "Junto al río",
        "waterfall": "En la cascada", "island": "En la isla", "harbour": "En el puerto", "lighthouse": "En el faro", "mountain": "En la montaña",
        "glacier": "En el glaciar", "cave": "En la cueva", "desert": "En el desierto", "forest": "En el bosque", "snow": "En la nieve",
        "rainbow": "Un arcoíris", "sunset": "Puesta de sol", "sunrise": "Amanecer", "night_sky": "De noche", "garden": "En el jardín",
        "flower": "Entre flores", "park": "En el parque", "vineyard": "Entre viñedos", "farm": "En la granja",
        "cityscape": "En la ciudad", "bridge": "Junto al puente", "fountain": "En la fuente", "museum": "En el museo", "aquarium": "En el acuario", "zoo": "En el zoo",
        "playground": "En el parque infantil", "amusement_park": "En el parque de atracciones",
        "train": "En tren", "airplane": "En avión", "automobile": "En camino", "motorcycle": "En moto", "bicycle": "En bici", "boat": "En el agua",
        "sailboat": "A vela", "cruise_ship": "En el barco", "kayak": "En kayak", "canoe": "En canoa", "chairlift": "En telesilla", "cableway": "En teleférico",
        "hiking": "De senderismo", "rock_climbing": "Escalando", "camping": "En la tienda", "tent": "En la tienda", "fishing": "De pesca",
        "swimming": "En el agua", "pool": "En la piscina", "underwater": "Bajo el agua", "surfing": "Sobre la tabla", "skiing": "Sobre los esquís", "snowboarding": "En snowboard",
        "sledding": "En trineo", "snowman": "El muñeco de nieve", "ice_skating": "Sobre el hielo", "soccer": "Fútbol", "stadium": "En el estadio",
        "birthday_cake": "Cumpleaños", "christmas_tree": "Navidad", "christmas_decoration": "Navidad", "easter_egg": "Pascua", "jack_o_lantern": "Halloween",
        "gift": "Hora de los regalos", "wedding": "La boda", "wedding_dress": "La boda", "graduation": "La graduación",
        "concert": "En el concierto", "fireworks": "Fuegos artificiales", "restaurant": "A la mesa", "pizza": "Hora de la pizza", "grill": "Barbacoa",
        "ice_cream": "Hora del helado", "cake": "Hora de la tarta", "coffee": "Hora del café", "wine": "Salud", "beer": "Salud",
        "dog": "Con el perro", "cat": "El gato", "horse": "Con los caballos",
    ]
}

/// What Apple's Vision sees in a picture, the surest first, only what it is sure of. It works on this Mac, and nothing leaves it.
public func thingsSeen(in image: CGImage) async throws -> [String] {
    try await ClassifyImageRequest().perform(on: image).filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }.sorted { $0.confidence > $1.confidence }.map(\.identifier)
}
