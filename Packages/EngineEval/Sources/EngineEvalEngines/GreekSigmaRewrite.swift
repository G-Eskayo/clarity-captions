import CaptionCore
import Foundation

/// #331: re-score the shipped Parakeet's Greek decodes through the app's own final-sigma rule
/// (`CaptionCore.GreekFinalSigma`, applied in `ParakeetWords`), without decoding again: each `parakeet-fluidaudio`
/// result line is copied with its hypothesis rewritten and its engine named `parakeet-fluidaudio+sigma`. Other lines
/// are skipped. O(lines x characters).
public enum GreekSigmaRewrite {
    public static let engine = "parakeet-fluidaudio+sigma"

    public static func rewrite(lines: [String]) throws -> [String] {
        try lines.compactMap { line in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty,
                  var obj = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  obj["engine"] as? String == "parakeet-fluidaudio" else { return nil }
            obj["engine"] = engine
            if let h = obj["hypothesis"] as? String { obj["hypothesis"] = GreekFinalSigma.restore(h) }
            let data = try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes])
            return String(decoding: data, as: UTF8.self)
        }
    }
}
