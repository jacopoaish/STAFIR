import Foundation

/**
 * Un "concetto" ricercabile in italiano (es. "mare") collegato alle etichette dei riconoscitori
 * (ML Kit su Android, Apple Vision sul Mac). È il ponte tra le parole dell'utente e ciò che i modelli vedono.
 */
public struct Concept: Hashable, Sendable {
    public let id: String
    public let italianName: String
    public let synonyms: Set<String>
    public let labels: Set<String>
    public let emoji: String
    public static func == (a: Concept, b: Concept) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }
}

public enum Vocabulary {
    /** Etichetta aggiunta quando nella foto c'è del testo leggibile. */
    public static let textOCR = "text_ocr"
    /** Etichetta aggiunta quando il testo letto è quello di uno scontrino. */
    public static let receiptOCR = "receipt_ocr"
    /** Etichetta "virtuale": la cerca il database tra le foto con un volto grande in primo piano. */
    public static let selfieFace = "selfie_face"

    /** Etichette che fanno pensare a del testo: solo queste foto passano dalla lettura del testo. */
    public static let textLikeLabels: Set<String> = ["paper", "document", "receipt", "text", "menu", "poster", "newspaper", "book", "handwriting", "font", "letter", "ticket", "page", "label", "business card", "brochure", "comics", "notebook", "screenshot", "monitor", "screen", "whiteboard", "sign", "signage", "calendar", "envelope", "brand", "logo", "printed page", "diagram", "chart", "display", "computer screen"]

    private static func c(_ id: String, _ name: String, _ emoji: String, _ syn: String, _ labels: String) -> Concept {
        var s = Set(syn.split(separator: ",").map { TextNormalizer.normalize(String($0)) }.filter { !$0.isEmpty })
        s.insert(TextNormalizer.normalize(name))
        let l = Set(labels.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
        return Concept(id: id, italianName: name, synonyms: s, labels: l, emoji: emoji)
    }

    public static let concepts: [Concept] = [
        c("sea", "Mare", "🌊", "mare,mari,spiaggia,spiagge,costa,oceano,lido,scogli,scogliera,onde",
          "beach,sea,ocean,coast,wave,waves,surfing,shore,sand,lagoon,pier,swimwear,bikini,seashore,water body,waterways,surfboard,swimsuit,underwater"),
        c("mountain", "Montagna", "⛰️", "montagna,montagne,monti,monte,alpi,dolomiti,vetta,cima,escursione,trekking,rifugio",
          "mountain,hill,cliff,glacier,rock,alps,hiking,climbing,valley,himalayan,mountain range,canyon,rocks,volcano,peak"),
        c("snow", "Neve", "❄️", "neve,nevicata,innevato,innevata,sci,sciare,inverno,ghiaccio",
          "snow,skiing,ski,snowboarding,ice,iceberg,glacier,sled,winter,snowman,snowy,blizzard,frost"),
        c("forest", "Bosco e natura", "🌲", "bosco,boschi,foresta,foreste,natura,alberi,albero,prato,prati,campagna,parco",
          "forest,tree,trees,woodland,jungle,plant,grass,park,garden,leaf,moss,field,vegetation,nature,foliage,meadow,shrub,bush,outdoor"),
        c("lake", "Lago e fiume", "🏞️", "lago,laghi,fiume,fiumi,cascata,cascate,torrente",
          "lake,river,waterfall,stream,pond,canal,water,creek,riverbank,dam"),
        c("sunset", "Tramonto e cielo", "🌅", "tramonto,tramonti,alba,albe,cielo,nuvole,arcobaleno",
          "sunset,sunrise,sky,cloud,clouds,rainbow,dusk,horizon,sunset sunrise,cloudy,blue sky,sun"),
        c("city", "Città", "🏙️", "citta,centro,strada,strade,piazza,piazze,palazzo,palazzi,grattacielo,grattacieli,monumento,monumenti,chiesa,chiese,ponte,ponti,castello",
          "city,building,skyscraper,tower,street,road,bridge,church,cathedral,temple,castle,palace,monument,statue,town,architecture,downtown,fountain,plaza,cityscape,structure,sidewalk,skyline,house,urban,monastery,mosque,lighthouse,ruins"),
        c("indoor", "Interni", "🏠", "interni,casa,camera,cucina,salotto,stanza,ufficio",
          "room,kitchen,bedroom,living room,furniture,couch,sink,shelf,interior design,office,bathroom,table,chair,desk,indoor,bed,sofa,lamp,curtain,interior room"),
        c("food", "Cibo", "🍝", "cibo,piatto,piatti,pranzo,cena,colazione,pizza,pasta,dolce,dolci,torta,gelato,mangiare,aperitivo,frutta,verdura",
          "food,dish,cuisine,pizza,pasta,cake,dessert,bread,meal,lunch,dinner,breakfast,restaurant,vegetable,fruit,sushi,salad,cheeseburger,hot dog,sandwich,ice cream,cookie,bento,soup,noodle,meat,seafood,baked goods,fast food,foodhall,pastry,burger,cupcake,donut,steak,fries,breakfast food"),
        c("drink", "Bevande", "🍷", "vino,birra,caffe,cocktail,drink,bevanda,bevande,bicchiere",
          "wine,beer,coffee,cocktail,drink,juice,cup,tea,bottle,alcohol,wine glass,beverage,wine bottle,beer glass,coffee cup,glass"),
        c("animals", "Animali", "🐾", "animale,animali,cane,cani,gatto,gatti,cavallo,cavalli,uccello,uccelli,pesce,pesci,mucca",
          "dog,cat,horse,bird,fish,cow,animal,pet,sheep,duck,butterfly,insect,rabbit,bear,lion,elephant,monkey,zoo,aquarium,dinosaur,reptile,turtle,squirrel,mammal,canine,feline,poultry,horse riding,wildlife,livestock,goat,pig,deer,fox,owl,parrot,penguin,dolphin,shark"),
        c("dog", "Cani", "🐶", "cane,cani,cagnolino,cucciolo",
          "dog,puppy,pet,canine,dog breed,retriever,poodle,terrier,bulldog,shepherd dog"),
        c("cat", "Gatti", "🐱", "gatto,gatti,gattino,micio",
          "cat,kitten,feline,domestic cat,tabby"),
        c("people", "Persone", "🧑", "persona,persone,gente,ritratto,ritratti,gruppo,amici,famiglia,bambino,bambini,bimbo,bimbi,neonato",
          "person,people,smile,selfie,baby,child,crowd,team,beard,moustache,hand,ear,eyelash,sitting,standing,fun,portrait,face,adult,teen,group,headshot"),
        c("selfie", "Selfie", "🤳", "selfie,autoscatto,autoscatti",
          "selfie,selfie_face"),
        c("events", "Eventi e feste", "🎉", "festa,feste,evento,eventi,compleanno,matrimonio,matrimoni,concerto,concerti,natale,capodanno,laurea,cerimonia,party,discoteca",
          "party,event,wedding,concert,birthday,christmas,fireworks,balloon,graduation,prom,dance,carnival,musical instrument,musician,stage,bonfire,circus,cake,celebration,festival,candle,gift,decoration,costume,performance"),
        c("sport", "Sport", "⚽", "sport,calcio,partita,stadio,palestra,bici,bicicletta,corsa,nuoto,piscina,tennis",
          "sport,stadium,football,soccer,swimming pool,swimming,bicycle,cycling,running,tennis,skateboard,surfing,skiing,rafting,gym,basketball,racket,team,athlete,ball,sports equipment,ski,golf,racing"),
        c("vehicles", "Veicoli e viaggi", "🚗", "auto,macchina,macchine,moto,treno,treni,aereo,aerei,barca,barche,nave,traghetto,bus,autobus,viaggio,viaggi,aeroporto",
          "car,vehicle,motorcycle,train,airplane,aircraft,boat,ship,bus,truck,bicycle,tractor,sailboat,yacht,jet ski,airport,wheel,helicopter,shipwreck,automobile,watercraft,locomotive,road vehicle,sports car,van"),
        c("flowers", "Fiori e piante", "🌸", "fiore,fiori,pianta,piante,giardino,giardini,rosa,rose",
          "flower,plant,garden,petal,rose,houseplant,flowerpot,blossom,bouquet,flowering plant,sunflower,tulip,orchid"),
        c("documents", "Documenti", "📄", "documento,documenti,carta,fogli,foglio,lettera,contratto,biglietto,biglietti,etichetta,etichette,menu,testo,testi,scritta,scritte,pagina,libro,libri",
          "paper,document,receipt,text,menu,poster,newspaper,book,handwriting,font,letter,ticket,page,label,business card,brochure,comics,notebook,text_ocr,receipt_ocr,printed page,diagram,chart,whiteboard"),
        c("receipts", "Scontrini e ricevute", "🧾", "scontrino,scontrini,ricevuta,ricevute,fattura,fatture,ricevuta fiscale,conto del ristorante",
          "receipt,receipt_ocr"),
        c("screens", "Schermi e screenshot", "📱", "screenshot,schermata,schermate,schermo,monitor,computer,telefono",
          "screenshot,monitor,computer,screen,display device,mobile phone,laptop,television,electronic device,display,computer screen,smartphone,tablet,keyboard"),
        c("night", "Notte", "🌙", "notte,notturna,notturne,sera,stelle,luna,luci",
          "night,moon,star,stars,darkness,lights,neon,light,night sky,fireworks,starry sky,low light"),
    ]

    private static let bySynonym: [String: Concept] = {
        var map: [String: Concept] = [:]
        // i concetti più specifici (cani, gatti, selfie, neve) vincono su quelli generali
        for concept in concepts.sorted(by: { $0.synonyms.count > $1.synonyms.count }) {
            for s in concept.synonyms { map[s] = concept }
        }
        for concept in concepts where ["dog", "cat", "selfie", "snow", "drink", "receipts"].contains(concept.id) {
            for s in concept.synonyms { map[s] = concept }
        }
        return map
    }()

    /** Parole inglesi per ogni concetto (oltre alle etichette dei modelli, che sono già in inglese). */
    static let englishSynonyms: [String: String] = [
        "sea": "sea,seaside,beach,beaches,ocean,coast,shore,waves,surf,lido,bay",
        "mountain": "mountain,mountains,hill,hills,alps,peak,summit,hike,hiking,trekking,valley",
        "snow": "snow,snowy,ski,skiing,snowboard,winter sports,ice",
        "forest": "forest,forests,woods,wood,nature,trees,tree,park,countryside,jungle",
        "lake": "lake,lakes,river,rivers,waterfall,waterfalls,stream,pond",
        "sunset": "sunset,sunsets,sunrise,dawn,dusk,sky,clouds,golden hour",
        "city": "city,cities,town,street,streets,buildings,building,architecture,skyline,square,monument,monuments,church",
        "indoor": "indoor,indoors,inside,home,house,room,kitchen,living room,bedroom",
        "food": "food,meal,meals,dish,dishes,lunch,dinner,breakfast,pizza,pasta,dessert,cake,fruit,vegetables,eating",
        "drink": "drink,drinks,coffee,wine,beer,cocktail,cocktails,aperitif,tea",
        "animals": "animal,animals,pet,pets,wildlife,bird,birds,horse,horses",
        "dog": "dog,dogs,puppy,puppies,doggy",
        "cat": "cat,cats,kitten,kittens,kitty",
        "people": "people,person,persons,friends,family,group,crowd,portrait,portraits",
        "selfie": "selfie,selfies",
        "events": "event,events,party,parties,birthday,wedding,weddings,celebration,concert,christmas,festival",
        "sport": "sport,sports,football,soccer,tennis,running,gym,bike,cycling,match,game",
        "vehicles": "vehicle,vehicles,car,cars,train,trains,plane,planes,airplane,boat,boats,travel,trip,airport,motorbike",
        "flowers": "flower,flowers,plant,plants,garden,gardens,roses,blossom",
        "documents": "document,documents,paper,papers,letter,letters,contract,ticket,tickets,page,pages,book,books,menu,text,notes,id card,passport",
        "receipts": "receipt,receipts,bill,bills,invoice,invoices",
        "screens": "screen,screens,screenshot,screenshots,monitor,display,computer",
        "night": "night,nights,evening,stars,moon,lights,fireworks",
    ]

    static let englishNames: [String: String] = [
        "sea": "Sea", "mountain": "Mountains", "snow": "Snow", "forest": "Woods and nature", "lake": "Lakes and rivers",
        "sunset": "Sunset and sky", "city": "City", "indoor": "Indoors", "food": "Food", "drink": "Drinks", "animals": "Animals",
        "dog": "Dogs", "cat": "Cats", "people": "People", "selfie": "Selfies", "events": "Events and parties", "sport": "Sport",
        "vehicles": "Vehicles and travel", "flowers": "Flowers and plants", "documents": "Documents", "receipts": "Receipts",
        "screens": "Screens and screenshots", "night": "Night",
    ]

    private static let byEnglish: [String: Concept] = {
        var map: [String: Concept] = [:]
        for c in concepts.sorted(by: { $0.labels.count > $1.labels.count }) {
            for l in c.labels where !l.contains(" ") { map[TextNormalizer.normalize(l)] = c }
        }
        for c in concepts.sorted(by: { (englishSynonyms[$0.id]?.count ?? 0) > (englishSynonyms[$1.id]?.count ?? 0) }) {
            for w in (englishSynonyms[c.id] ?? "").split(separator: ",") { map[TextNormalizer.normalize(String(w))] = c }
        }
        for c in concepts where ["dog", "cat", "selfie", "snow", "drink", "receipts"].contains(c.id) {
            for w in (englishSynonyms[c.id] ?? "").split(separator: ",") { map[TextNormalizer.normalize(String(w))] = c }
        }
        return map
    }()

    /** Concetto da una parola (prima l'italiano, poi l'inglese). */
    public static func concept(forWord normalizedWord: String) -> Concept? { bySynonym[normalizedWord] ?? byEnglish[normalizedWord] }

    /** Concetto da due parole inglesi («living room», «golden hour»). */
    public static func concept(forPhrase p: String) -> Concept? { byEnglish[p] }
    public static func concept(id: String) -> Concept? { concepts.first { $0.id == id } }

    /** Concetti attivati da un insieme di etichette. */
    public static func concepts(forLabels labels: [String]) -> [Concept] {
        let set = Set(labels.map { $0.lowercased() })
        return concepts.filter { !$0.labels.isDisjoint(with: set) }
    }

    /** Nome di etichetta come lo salva il Mac: «water_body» → «water body». */
    public static func normalizeLabel(_ identifier: String) -> String {
        identifier.lowercased().replacingOccurrences(of: "_", with: " ")
    }

    private static let translations: [String: String] = [
        "beach": "spiaggia",
        "sea": "mare",
        "ocean": "oceano",
        "coast": "costa",
        "wave": "onda",
        "sand": "sabbia",
        "mountain": "montagna",
        "hill": "collina",
        "cliff": "scogliera",
        "glacier": "ghiacciaio",
        "rock": "roccia",
        "snow": "neve",
        "ice": "ghiaccio",
        "skiing": "sci",
        "forest": "bosco",
        "tree": "albero",
        "plant": "pianta",
        "grass": "erba",
        "park": "parco",
        "garden": "giardino",
        "flower": "fiore",
        "petal": "petalo",
        "leaf": "foglia",
        "lake": "lago",
        "river": "fiume",
        "waterfall": "cascata",
        "sky": "cielo",
        "cloud": "nuvola",
        "sunset": "tramonto",
        "sunrise": "alba",
        "rainbow": "arcobaleno",
        "city": "città",
        "building": "edificio",
        "skyscraper": "grattacielo",
        "tower": "torre",
        "street": "strada",
        "road": "strada",
        "bridge": "ponte",
        "church": "chiesa",
        "temple": "tempio",
        "castle": "castello",
        "monument": "monumento",
        "statue": "statua",
        "fountain": "fontana",
        "room": "stanza",
        "kitchen": "cucina",
        "furniture": "mobili",
        "couch": "divano",
        "table": "tavolo",
        "chair": "sedia",
        "desk": "scrivania",
        "shelf": "scaffale",
        "food": "cibo",
        "dish": "piatto",
        "cuisine": "cucina",
        "pizza": "pizza",
        "pasta": "pasta",
        "cake": "torta",
        "dessert": "dolce",
        "bread": "pane",
        "meal": "pasto",
        "vegetable": "verdura",
        "fruit": "frutta",
        "sushi": "sushi",
        "salad": "insalata",
        "ice cream": "gelato",
        "cookie": "biscotto",
        "soup": "zuppa",
        "meat": "carne",
        "seafood": "frutti di mare",
        "wine": "vino",
        "beer": "birra",
        "coffee": "caffè",
        "cocktail": "cocktail",
        "drink": "bevanda",
        "juice": "succo",
        "cup": "tazza",
        "bottle": "bottiglia",
        "tea": "tè",
        "dog": "cane",
        "cat": "gatto",
        "horse": "cavallo",
        "bird": "uccello",
        "fish": "pesce",
        "cow": "mucca",
        "sheep": "pecora",
        "duck": "anatra",
        "butterfly": "farfalla",
        "insect": "insetto",
        "pet": "animale domestico",
        "person": "persona",
        "smile": "sorriso",
        "selfie": "selfie",
        "baby": "neonato",
        "child": "bambino",
        "crowd": "folla",
        "team": "squadra",
        "beard": "barba",
        "hand": "mano",
        "fun": "divertimento",
        "party": "festa",
        "event": "evento",
        "wedding": "matrimonio",
        "concert": "concerto",
        "birthday": "compleanno",
        "christmas": "natale",
        "fireworks": "fuochi d'artificio",
        "balloon": "palloncino",
        "graduation": "laurea",
        "dance": "ballo",
        "musical instrument": "strumento musicale",
        "musician": "musicista",
        "stadium": "stadio",
        "swimming pool": "piscina",
        "bicycle": "bicicletta",
        "car": "auto",
        "vehicle": "veicolo",
        "motorcycle": "moto",
        "train": "treno",
        "airplane": "aereo",
        "boat": "barca",
        "ship": "nave",
        "bus": "autobus",
        "truck": "camion",
        "paper": "carta",
        "document": "documento",
        "receipt": "scontrino",
        "text": "testo",
        "menu": "menu",
        "poster": "manifesto",
        "newspaper": "giornale",
        "book": "libro",
        "handwriting": "scrittura a mano",
        "ticket": "biglietto",
        "screenshot": "screenshot",
        "monitor": "monitor",
        "computer": "computer",
        "mobile phone": "telefono",
        "laptop": "portatile",
        "television": "televisione",
        "night": "notte",
        "moon": "luna",
        "star": "stella",
        "light": "luce",
        "toy": "giocattolo",
        "sitting": "seduto",
        "jacket": "giacca",
        "shoe": "scarpa",
        "glasses": "occhiali",
        "sunglasses": "occhiali da sole",
        "hat": "cappello",
        "flag": "bandiera",
        "umbrella": "ombrello",
        "bag": "borsa",
        "pool": "piscina",
        "swimwear": "costume da bagno",
        "camping": "campeggio",
        "tent": "tenda",
        "bonfire": "falò",
        "desert": "deserto",
        "cave": "grotta",
        "aquarium": "acquario",
        "zoo": "zoo",
        "circus": "circo",
        "museum": "museo",
        "font": "testo",
        "pier": "molo",
        "lagoon": "laguna",
        "boardwalk": "lungomare",
        "shore": "riva",
        "net": "rete",
        "cool": "bello",
        "musical": "musicale",
        "stage": "palco",
        "sports": "sport",
        "sport": "sport",
        "leisure": "tempo libero",
        "vacation": "vacanza",
        "basset hound": "bassotto",
        "boxer": "boxer",
        "cathedral": "cattedrale",
        "competition": "gara",
        "eyelash": "ciglia",
        "jeans": "jeans",
        "metal": "metallo",
        "palace": "palazzo",
        "architecture": "architettura",
        "town": "paese",
        "downtown": "centro città",
        "plaza": "piazza",
        "lunch": "pranzo",
        "dinner": "cena",
        "breakfast": "colazione",
        "restaurant": "ristorante",
        "baked goods": "dolci da forno",
        "fast food": "fast food",
        "sandwich": "panino",
        "noodle": "spaghetti",
        "puppy": "cucciolo",
        "kitten": "gattino",
        "rabbit": "coniglio",
        "bear": "orso",
        "lion": "leone",
        "elephant": "elefante",
        "monkey": "scimmia",
        "turtle": "tartaruga",
        "squirrel": "scoiattolo",
        "flowerpot": "vaso di fiori",
        "houseplant": "pianta da appartamento",
        "rose": "rosa",
        "football": "calcio",
        "soccer": "calcio",
        "swimming": "nuoto",
        "running": "corsa",
        "tennis": "tennis",
        "skateboard": "skateboard",
        "surfing": "surf",
        "rafting": "rafting",
        "gym": "palestra",
        "basketball": "basket",
        "racket": "racchetta",
        "snowboarding": "snowboard",
        "sled": "slittino",
        "iceberg": "iceberg",
        "hiking": "escursionismo",
        "climbing": "arrampicata",
        "valley": "valle",
        "field": "prato",
        "jungle": "giungla",
        "moss": "muschio",
        "stream": "ruscello",
        "pond": "stagno",
        "canal": "canale",
        "dusk": "crepuscolo",
        "horizon": "orizzonte",
        "bedroom": "camera da letto",
        "living room": "soggiorno",
        "bathroom": "bagno",
        "office": "ufficio",
        "interior design": "arredamento",
        "sink": "lavandino",
        "carnival": "carnevale",
        "prom": "ballo",
        "dress": "vestito",
        "letter": "lettera",
        "page": "pagina",
        "label": "etichetta",
        "business card": "biglietto da visita",
        "brochure": "opuscolo",
        "comics": "fumetti",
        "notebook": "quaderno",
        "display device": "schermo",
        "electronic device": "dispositivo elettronico",
        "screen": "schermo",
        "darkness": "buio",
        "lights": "luci",
        "neon": "neon",
        "aircraft": "aereo",
        "sailboat": "barca a vela",
        "yacht": "yacht",
        "jet ski": "moto d'acqua",
        "airport": "aeroporto",
        "wheel": "ruota",
        "helicopter": "elicottero",
        "tractor": "trattore",
        "shipwreck": "relitto",
        "hair": "capelli",
        "ear": "orecchio",
        "nail": "unghia",
        "standing": "in piedi",
        "pattern": "motivo",
        "flesh": "pelle",
        "denim": "jeans",
        "superhero": "supereroe",
        "text_ocr": "testo letto",
        "receipt_ocr": "scontrino (dal testo)",
    ]

    public static func italianLabel(_ label: String) -> String { translations[label.lowercased()] ?? label.lowercased() }

    /** Etichetta nella lingua dell'interfaccia. */
    public static func localizedLabel(_ label: String) -> String {
        if Lang.current == .it { return italianLabel(label) }
        switch label { case textOCR: return "text read"; case receiptOCR: return "receipt (from text)"; default: return label.lowercased() }
    }
}

extension Concept {
    /** Nome nella lingua dell'interfaccia. */
    public var name: String { Lang.current == .it ? italianName : (Vocabulary.englishNames[id] ?? italianName) }
}
