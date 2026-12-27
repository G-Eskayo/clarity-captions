import CaptionCore
import Foundation

// #440: CaptionCore's caption language rules on fixed inputs, as JSON, for the Android port to be checked against.
// Every answer is a plain string: a locale as its BCP 47 tag, a row label as "english:british", "language:de", ...

func tag(_ l: Locale) -> String { CaptionLanguage.bcp47(l) }
func loc(_ s: String) -> Locale { Locale(identifier: s) }

func label(_ l: CaptionLanguageGrouping.Label) -> String {
    switch l {
    case .english(let british): british ? "english:british" : "english:american"
    case .mandarin(let traditional): traditional ? "mandarin:traditional" : "mandarin:simplified"
    case .cantonese: "cantonese"
    case .portuguese(let portugal): portugal ? "portuguese:portugal" : "portuguese:brazil"
    case .language(let code): "language:" + code
    }
}

func choice(_ c: CaptionLanguage.Choice) -> String {
    switch c {
    case .use(let l): "use:" + tag(l)
    case .ask(let suggested): "ask:" + suggested.map(tag).joined(separator: ",")
    }
}

func alphabet(_ a: CaptionAlphabet) -> String {
    switch a {
    case .latin: "latin"
    case .vietnamese: "vietnamese"
    case .greek: "greek"
    case .cyrillic: "cyrillic"
    case .hebrew: "hebrew"
    case .arabic: "arabic"
    case .other(let s): "other:" + s
    }
}

let args = CommandLine.arguments
let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[1]))) as! [String: Any]
let regions: [String?] = (cases["regions"] as! [Any]).map { $0 as? String }
let ids = cases["ids"] as! [String]
let lists = (cases["lists"] as! [String: [String]])
let preferredLists = cases["preferred"] as! [[String]]
let saved: [String?] = (cases["saved"] as! [Any]).map { $0 as? String }
func key(_ r: String?) -> String { r ?? "-" }

var out: [String: Any] = [:]
out["_about"] = "Written by android/tools/language-golden (CaptionCore, Swift) from caption-language-cases.json. Do not edit by hand."

var tags: [String: String] = [:], labels: [String: [String: String]] = [:], alphabets: [String: String] = [:]
var early: [String: Bool] = [:], serbian: [String: Bool] = [:]
for id in ids {
    let l = loc(id)
    tags[id] = tag(l)
    var byRegion: [String: String] = [:]
    for r in regions { byRegion[key(r)] = label(CaptionLanguageGrouping.label(l, region: r)) }
    labels[id] = byRegion
    alphabets[id] = alphabet(CaptionAlphabet(l))
    early[id] = CaptionLanguage.isEarly(l)
    serbian[id] = SerbianScript.isSerbian(l)
}
out["tags"] = tags; out["labels"] = labels; out["alphabets"] = alphabets; out["early"] = early; out["serbian"] = serbian

var collapse: [String: [String: [String]]] = [:]
for (name, list) in lists {
    var byRegion: [String: [String]] = [:]
    for r in regions { byRegion[key(r)] = CaptionLanguageGrouping.collapse(list.map(loc), region: r).map(tag) }
    collapse[name] = byRegion
}
out["collapse"] = collapse

// defaultChoice and resolve: "<list>|<preferred joined>|<region>" (and "|<saved>").
let resolveLists: Set<String> = ["android", "everything", "apple", "serbian", "empty"]
let resolveRegions: Set<String> = ["-", "US", "GB", "IE", "HK"]
var defaults: [String: String] = [:], resolved: [String: String] = [:]
for (name, list) in lists {
    for p in preferredLists {
        for r in regions {
            let k = name + "|" + p.joined(separator: ",") + "|" + key(r)
            defaults[k] = choice(CaptionLanguage.defaultChoice(preferred: p, supported: list.map(loc), region: r))
            guard resolveLists.contains(name), resolveRegions.contains(key(r)) else { continue }
            for s in saved {
                resolved[k + "|" + (s ?? "-")] = choice(CaptionLanguage.resolve(saved: s.map(loc), preferred: p, supported: list.map(loc), region: r))
            }
        }
    }
}
out["defaultChoice"] = defaults; out["resolve"] = resolved

var rows: [[String: Any]] = []
for spec in cases["rows"] as! [[String: Any]] {
    let speech = lists[spec["speech"] as! String]!.map(loc)
    let installed = (spec["installed"] as! [String]).map(loc)
    let current = loc(spec["current"] as! String)
    var byRegion: [String: [String]] = [:]
    for r in regions {
        byRegion[key(r)] = CaptionLanguageList.rows(speech: speech, installed: installed, current: current, translation: nil, region: r)
            .map { "\(tag($0.locale))|current=\($0.isCurrent)|onDevice=\($0.onDevice)|supported=\($0.supported)|early=\($0.isEarly)|\(label($0.label))" }
    }
    rows.append(["speech": spec["speech"]!, "installed": spec["installed"]!, "current": spec["current"]!, "rows": byRegion])
}
out["rows"] = rows

var drawn: [String] = []
for spec in cases["drawn"] as! [[String: String]] {
    let font = CaptionFont(rawValue: spec["font"]!)!
    let a = CaptionAlphabet(loc(spec["language"]!))
    drawn.append("\(spec["font"]!)|\(spec["language"]!)|\(spec["text"]!)|has=\(font.has(a))|drawn=\(font.drawn(in: a, text: spec["text"]!).rawValue)")
}
out["drawn"] = drawn

let data = try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
try data.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2]): \(tags.count) ids, \(defaults.count) default choices, \(resolved.count) resolves, \(rows.count) row lists")
