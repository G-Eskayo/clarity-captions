import Foundation
import SpikeHarness

// Mac reference. spike-cli scenarios.json > mac-output.txt;  spike-cli --bench
if CommandLine.arguments.dropFirst().first == "--bench" {
    let r = Bench.hops(100_000)
    print("committer hop in Swift (no JNI): \(Int(r.nsPerHop)) ns/hop (finals=\(r.finals))")
} else {
    let path = CommandLine.arguments.dropFirst().first ?? "scenarios.json"
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    FileHandle.standardOutput.write(Data(Harness.run(Array(data))))
}
