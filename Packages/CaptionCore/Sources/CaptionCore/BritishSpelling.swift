import Foundation

/// #419: the "English · British spelling" row. Apple's British engines already write British spelling, but Seal's own
/// English engine (Parakeet) writes American, so its captions go through this when that row is chosen.
///
/// Deterministic, a fixed word table, O(n). Whole words only (Colorado stays Colorado), case kept (COLOR → COLOUR,
/// Color → Colour), and never inside a name or a web address: a capitalised word mid-sentence is taken for a name
/// ("Lincoln Center", "Labor Day"), and so is one at the start of a sentence followed straight by another ("Center Parcs");
/// anything with a dot, slash, @, # or digit in it is left as it is. Words with two meanings in British English
/// (meter, license, practice, program, tire, check) are left alone rather than guessed.
public enum BritishSpelling {
    /// The rows it applies to: English · British spelling, whichever Apple region is behind it (en-GB, en-AU, ...).
    public static func applies(to locale: Locale) -> Bool {
        guard locale.region != nil else { return false }
        return CaptionLanguageGrouping.label(locale) == .english(british: true)
    }

    /// `text` in British spelling. Spacing and line breaks are kept exactly.
    public static func convert(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var pieces: [(text: Substring, isSpace: Bool)] = []
        var i = text.startIndex
        while i < text.endIndex {
            let space = text[i].isWhitespace
            var j = text.index(after: i)
            while j < text.endIndex, text[j].isWhitespace == space { j = text.index(after: j) }
            pieces.append((text[i..<j], space))
            i = j
        }
        let words = pieces.filter { !$0.isSpace }.map { String($0.text) }
        var converted = convert(words: words).makeIterator()
        return pieces.map { $0.isSpace ? String($0.text) : (converted.next() ?? String($0.text)) }.joined()
    }

    /// A run of words (a recognised piece's words, in order) in British spelling; one out for each one in.
    public static func convert(words: [String]) -> [String] {
        var out: [String] = []
        out.reserveCapacity(words.count)
        var sentenceStart = true
        for (n, word) in words.enumerated() {
            let next = n + 1 < words.count ? words[n + 1] : nil
            out.append(convert(token: word, sentenceStart: sentenceStart, next: next))
            sentenceStart = endsSentence(word)
        }
        return out
    }

    // MARK: one word

    private static let edge: Set<Character> = ["\"", "'", "“", "”", "‘", "’", "(", ")", "[", "]", "{", "}", ",", ".", ";",
                                               ":", "!", "?", "…", "—", "–", "-", "«", "»", "*"]
    private static let apostrophes: Set<Character> = ["'", "’"]
    private static let hyphens: Set<Character> = ["-", "–", "—"]

    private static func convert(token: String, sentenceStart: Bool, next: String?) -> String {
        let (lead, core, trail) = split(token)
        guard !core.isEmpty, isPlainWord(core) else { return token }
        // A name: capitalised mid-sentence, or at a sentence start beside another capitalised word.
        if isCapitalised(core) {
            if !sentenceStart { return token }
            // Joined to the next word with nothing between them ("Center Parcs", not "Favorite? Center.").
            if trail.isEmpty, let next, isCapitalised(split(next).core) { return token }
        }
        var parts: [String] = []
        var part = ""
        for ch in core {
            if hyphens.contains(ch) { parts.append(convert(part: part)); parts.append(String(ch)); part = "" }
            else { part.append(ch) }
        }
        parts.append(convert(part: part))
        return lead + parts.joined() + trail
    }

    /// One hyphen-free part: its letters, then any apostrophe ending ('s, ’s, ').
    private static func convert(part: String) -> String {
        let cut = part.firstIndex(where: apostrophes.contains) ?? part.endIndex
        let base = String(part[..<cut]), rest = part[cut...]
        guard !base.isEmpty, let british = table[base.lowercased()] else { return part }
        if base == base.lowercased() { return british + rest }
        if base == base.uppercased() { return british.uppercased() + rest }
        if base == base.prefix(1).uppercased() + base.dropFirst().lowercased() { return british.prefix(1).uppercased() + british.dropFirst() + rest }
        return part   // mixed case: a brand (ColorSync, iColor)
    }

    private static func split(_ token: String) -> (lead: String, core: String, trail: String) {
        let chars = Array(token)
        var a = 0, b = chars.count
        while a < b, edge.contains(chars[a]) { a += 1 }
        while b > a, edge.contains(chars[b - 1]) && !(apostrophes.contains(chars[b - 1]) && b - 1 > a && chars[b - 2] == "s") { b -= 1 }
        return (String(chars[..<a]), String(chars[a..<b]), String(chars[b...]))
    }

    /// Only ASCII letters, inner hyphens and apostrophes. Anything else (a dot, slash, @, #, _, digit, accent, another
    /// alphabet) means a web address, a handle, a number or another language: left alone.
    private static func isPlainWord(_ core: String) -> Bool {
        core.allSatisfy { ($0.isASCII && $0.isLetter) || hyphens.contains($0) || apostrophes.contains($0) }
    }

    /// First letter uppercase and some lowercase after it, on the part before any apostrophe: "Center", "McDonald's".
    /// "I" and "I'm" are not; nor is an all-caps word.
    private static func isCapitalised(_ core: String) -> Bool {
        let base = core.prefix { !apostrophes.contains($0) && !hyphens.contains($0) }
        guard let first = base.first, first.isUppercase, base.count > 1 else { return false }
        return base.dropFirst().contains { $0.isLowercase }
    }

    /// A full stop that doesn't end a sentence: a title before a name ("Mr. Gray") or a dotted abbreviation ("U.S."),
    /// so the capitalised word after it is still taken for a name.
    private static let titles: Set<String> = ["mr", "mrs", "ms", "dr", "st", "prof", "mt", "jr", "sr", "vs", "gen", "col",
                                              "capt", "lt", "sgt", "rev", "hon", "gov", "sen", "rep", "pres", "ft", "ave"]

    private static func endsSentence(_ token: String) -> Bool {
        var t = Substring(token)
        while let last = t.last, ["\"", "'", "”", "’", ")", "]", "»"].contains(last) { t = t.dropLast() }
        guard let last = t.last, [".", "!", "?", "…"].contains(last) else { return false }
        if last == "." {
            let word = t.dropLast().drop { edge.contains($0) }
            if titles.contains(word.lowercased()) || word.contains(".") { return false }
        }
        return true
    }

    // MARK: the table (lowercase American → British)

    static let table: [String: String] = {
        var t: [String: String] = [:]
        func add(_ us: String, _ uk: String) { t[us] = uk }

        // -or → -our. Only these endings: honorary, humorous, laborious, vigorous and humorist stay as they are.
        let our = ["color", "favor", "flavor", "honor", "humor", "labor", "neighbor", "rumor", "behavior", "harbor", "odor",
                   "vapor", "vigor", "savior", "armor", "endeavor", "parlor", "splendor", "rigor", "clamor", "valor", "candor",
                   "fervor", "tumor", "savor", "arbor", "demeanor", "discolor", "watercolor", "dishonor", "misbehavior"]
        let ourEndings = ["", "s", "ed", "ing", "ful", "fully", "less", "able", "ably", "er", "ers", "ite", "ites", "hood",
                          "hoods", "ly", "al", "ally", "y", "blind"]
        for stem in our {
            let uk = String(stem.dropLast(2)) + "our"
            for e in ourEndings { add(stem + e, uk + e) }
        }
        for (us, uk) in [("unfavorable", "unfavourable"), ("unfavorably", "unfavourably"), ("multicolored", "multicoloured"),
                         ("dishonorable", "dishonourable")] { add(us, uk) }

        // -ize → -ise, -yze → -yse. Only these words: size, prize, seize and capsize stay.
        let ize = ["organ", "real", "recogn", "apolog", "critic", "emphas", "priorit", "summar", "memor", "minim", "maxim",
                   "special", "final", "util", "categor", "author", "civil", "standard", "custom", "optim", "visual",
                   "sympath", "character", "symbol", "normal", "mobil", "legal", "modern", "familiar", "general", "harmon",
                   "hospital", "local", "monopol", "neutral", "penal", "polar", "privat", "public", "rational", "scrutin",
                   "social", "stabil", "steril", "subsid", "synchron", "terror", "theor", "vapor", "colon", "agon", "fertil",
                   "immun", "jeopard", "legitim", "marginal", "mesmer", "patron", "plagiar", "revolution", "stigmat",
                   "tantal", "trivial", "western", "energ", "digit", "item", "euthan", "hypnot", "ideal", "ostrac",
                   "epitom", "capital", "commercial", "criminal", "decentral", "demoral", "desensit", "global",
                   "industrial", "international", "natural", "personal", "popular", "regular", "sensit", "central",
                   "compartmental", "dramat", "fantas", "galvan", "glamor", "homogen", "human", "motor", "pasteur",
                   "pulver", "satir", "urban", "verbal", "victim", "vandal", "accessor", "alphabet", "amort", "antagon",
                   "bapt", "brutal", "cannibal", "crystall", "demon", "evangel", "fratern", "liberal", "national",
                   "oxid", "random", "reorgan", "revital", "sanit", "serial", "tender", "union", "weapon", "disorgan",
                   "unorgan", "unauthor", "unreal", "unrecogn", "deodor", "eulog", "fossil", "jeopard", "lion", "mechan",
                   "metabol", "miniatur", "moral", "philosoph", "proselyt", "sermon", "solemn", "stabil", "temporar",
                   "tranquil", "womanless"]
        let izeEndings = ["ize", "izes", "ized", "izing", "izer", "izers", "ization", "izations", "izational", "izable",
                          "izably", "izability"]
        for stem in ize {
            for e in izeEndings { add(stem + e, stem + e.replacingOccurrences(of: "iz", with: "is")) }
        }
        for stem in ["anal", "paral", "catal", "electrol", "dial", "hydrol"] {
            for e in ["yze", "yzes", "yzed", "yzing", "yzer", "yzers", "yzable"] {
                add(stem + e, stem + e.replacingOccurrences(of: "yz", with: "ys"))
            }
        }

        // -er → -re. "meter" stays: a gas meter is a meter in Britain too.
        for (us, uk) in [("center", "centre"), ("theater", "theatre"), ("fiber", "fibre"), ("liter", "litre"),
                         ("kilometer", "kilometre"), ("centimeter", "centimetre"), ("millimeter", "millimetre"),
                         ("caliber", "calibre"), ("somber", "sombre"), ("saber", "sabre"), ("specter", "spectre"),
                         ("luster", "lustre"), ("meager", "meagre"), ("epicenter", "epicentre"), ("sepulcher", "sepulchre")] {
            add(us, uk); add(us + "s", uk + "s")
        }
        for (us, uk) in [("centered", "centred"), ("centering", "centring"), ("centerpiece", "centrepiece"),
                         ("centerpieces", "centrepieces"), ("centerfold", "centrefold"), ("theatergoer", "theatregoer"),
                         ("theatergoers", "theatregoers"), ("fiberglass", "fibreglass"), ("somberly", "sombrely"),
                         ("maneuver", "manoeuvre"), ("maneuvers", "manoeuvres"), ("maneuvered", "manoeuvred"),
                         ("maneuvering", "manoeuvring"), ("maneuverable", "manoeuvrable")] { add(us, uk) }

        // -ense → -ence, -og → -ogue.
        for (us, uk) in [("defense", "defence"), ("defenses", "defences"), ("defenseless", "defenceless"),
                         ("offense", "offence"), ("offenses", "offences"), ("pretense", "pretence"), ("pretenses", "pretences")] { add(us, uk) }
        for stem in ["catalog", "analog", "dialog", "monolog", "prolog", "epilog"] {
            add(stem, stem + "ue"); add(stem + "s", stem + "ues")
        }
        for (us, uk) in [("cataloged", "catalogued"), ("cataloging", "cataloguing")] { add(us, uk) }

        // A doubled l before -ed, -ing, -er.
        for stem in ["travel", "cancel", "model", "label", "fuel", "level", "signal", "total", "channel", "counsel", "dial",
                     "duel", "equal", "funnel", "grovel", "jewel", "libel", "marvel", "panel", "parcel", "pedal", "pencil",
                     "quarrel", "refuel", "rival", "shovel", "shrivel", "snorkel", "spiral", "swivel", "tunnel", "unravel",
                     "yodel", "barrel", "bevel", "cudgel", "enamel", "gravel", "initial", "revel", "tassel", "towel"] {
            for e in ["ed", "ing", "er", "ers"] { add(stem + e, stem + "l" + e) }
        }
        for (us, uk) in [("marvelous", "marvellous"), ("marvelously", "marvellously"), ("jewelry", "jewellery"),
                         ("counselor", "counsellor"), ("counselors", "counsellors"), ("councilor", "councillor"),
                         ("councilors", "councillors"), ("woolen", "woollen"), ("woolens", "woollens")] { add(us, uk) }
        // ... and a single one where American doubles it.
        for (us, uk) in [("enroll", "enrol"), ("enrolls", "enrols"), ("enrollment", "enrolment"), ("enrollments", "enrolments"),
                         ("fulfill", "fulfil"), ("fulfills", "fulfils"), ("fulfillment", "fulfilment"), ("skillful", "skilful"),
                         ("skillfully", "skilfully"), ("willful", "wilful"), ("willfully", "wilfully"), ("installment", "instalment"),
                         ("installments", "instalments"), ("instill", "instil"), ("instills", "instils"), ("distill", "distil"),
                         ("distills", "distils"), ("appall", "appal"), ("appalls", "appals"), ("enthrall", "enthral"),
                         ("enthralls", "enthrals")] { add(us, uk) }

        // Words of their own.
        for (us, uk) in [("gray", "grey"), ("grays", "greys"), ("grayed", "greyed"), ("graying", "greying"),
                         ("grayish", "greyish"), ("grayer", "greyer"), ("grayest", "greyest"), ("aluminum", "aluminium"),
                         ("plow", "plough"), ("plows", "ploughs"), ("plowed", "ploughed"), ("plowing", "ploughing"),
                         ("mold", "mould"), ("molds", "moulds"), ("molded", "moulded"), ("molding", "moulding"), ("moldy", "mouldy"),
                         ("molt", "moult"), ("molting", "moulting"), ("smolder", "smoulder"), ("smoldering", "smouldering"),
                         ("mustache", "moustache"), ("mustaches", "moustaches"), ("skeptic", "sceptic"), ("skeptics", "sceptics"),
                         ("skeptical", "sceptical"), ("skeptically", "sceptically"), ("skepticism", "scepticism"),
                         ("pajamas", "pyjamas"), ("cozy", "cosy"), ("cozier", "cosier"), ("coziest", "cosiest"),
                         ("artifact", "artefact"), ("artifacts", "artefacts"), ("pediatric", "paediatric"),
                         ("pediatrician", "paediatrician"), ("pediatricians", "paediatricians"), ("anemia", "anaemia"),
                         ("anemic", "anaemic"), ("anesthesia", "anaesthesia"), ("anesthetic", "anaesthetic"),
                         ("anesthetist", "anaesthetist"), ("leukemia", "leukaemia"), ("orthopedic", "orthopaedic"),
                         ("diarrhea", "diarrhoea"), ("estrogen", "oestrogen"), ("omelet", "omelette"), ("omelets", "omelettes")] {
            add(us, uk)
        }
        // Never changed, whatever a rule above made of them.
        for keep in ["honorary", "humorous", "humorist", "laborious", "vigorous", "rigorous", "glamorous", "odorous",
                     "vaporous", "valorous", "clamorous"] { t[keep] = nil }
        return t
    }()
}

extension RecognizedPiece {
    /// The same piece in British spelling (#419), its text and its words alike; times and word count stay.
    func inBritishSpelling() -> RecognizedPiece {
        let british = BritishSpelling.convert(words: words.map(\.text))
        return RecognizedPiece(text: BritishSpelling.convert(text), isFinal: isFinal,
                               words: zip(words, british).map { RecognizedWord(text: $1, range: $0.range) }, start: start, end: end)
    }
}
