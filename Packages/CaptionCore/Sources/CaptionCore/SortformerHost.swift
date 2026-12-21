import Accelerate
import Foundation

// Seal's own streaming Sortformer host (#340, docs/design/cross-device-backend.md §6.3): the logic FluidAudio 0.17.5's
// SortformerDiarizer ran around the Core ML graph, ported from it (Apache-2.0) through our Python port
// `scripts/engine-eval/speaker_onnx/sortformer.py`, which is the Android reference. Same names, same order of steps,
// so the three can be read side by side. `SortformerStep` is the ModelRunner seam: Core ML here, ONNX Runtime on Android.

/// Streaming parameters. They define the graph's input shapes, so they must match the model (fastV2_1 for the app).
public struct SortformerStreamConfig: Equatable, Sendable {
    public var numSpeakers = 4
    public var chunkLen = 6
    public var chunkLeftContext = 1
    public var chunkRightContext = 7
    public var fifoLen = 40
    public var spkcacheLen = 188
    public private(set) var spkcacheUpdatePeriod = 31
    public var silFramesPerSpk = 3
    public var subsampling = 8
    public var embDim = 512
    public var silenceThreshold: Float = 0.2
    public var predScoreThreshold: Float = 0.25
    public var scoresBoostLatest: Float = 0.05
    public var strongBoostRate: Float = 0.75
    public var weakBoostRate: Float = 1.5
    public var minPosScoresRate: Float = 0.5
    public var onset: Float = 0.5
    public var offset: Float = 0.5
    public var frameSeconds: Float = 0.08

    public init(chunkLen: Int = 6, chunkLeftContext: Int = 1, chunkRightContext: Int = 7, fifoLen: Int = 40,
                spkcacheLen: Int = 188, spkcacheUpdatePeriod: Int = 31) {
        self.chunkLen = chunkLen
        self.chunkLeftContext = chunkLeftContext
        self.chunkRightContext = chunkRightContext
        self.fifoLen = fifoLen
        self.spkcacheLen = max(spkcacheLen, (1 + silFramesPerSpk) * numSpeakers)
        // FluidAudio's SortformerConfig.init clamps the period the same way.
        self.spkcacheUpdatePeriod = max(min(spkcacheUpdatePeriod, fifoLen + chunkLen), chunkLen)
    }

    /// The shipped model: Sortformer v2.1, 6-frame chunks, about 1 s latency.
    public static let fastV2_1 = SortformerStreamConfig()

    /// Mel frames in one full chunk (left context + core + right context), the graph's `chunk` input length.
    public var chunkMelFrames: Int { (chunkLen + chunkLeftContext + chunkRightContext) * subsampling }
}

/// One run of the graph. `predictions` are probabilities (the graph applies the sigmoid), row-major
/// `[spkcacheFrames + fifoFrames + embeddingFrames, numSpeakers]` with the valid rows packed first; `embeddings` are the
/// chunk's `[embeddingFrames, embDim]`.
public struct SortformerStepOutput {
    public let predictions: [Float]
    public let embeddings: [Float]
    public let embeddingFrames: Int
}

/// The ModelRunner seam: run the Sortformer graph on a mel chunk plus the speaker cache and FIFO the host keeps.
public protocol SortformerStep: AnyObject {
    func run(chunk: [Float], chunkFrames: Int, spkcache: [Float], spkcacheFrames: Int,
             fifo: [Float], fifoFrames: Int) throws -> SortformerStepOutput
}

public enum SortformerHostError: Error, Equatable {
    case tooFewPredictions(got: Int, need: Int)
    case badEmbeddings(frames: Int, values: Int)
    case notPrepared          // audio arrived before the model was loaded
}

// MARK: - Mel front end

/// NeMo-style log mel (FluidAudio's AudioMelSpectrogram): preemphasis 0.97, symmetric Hann 400 in a 512 FFT, hop 160,
/// 128 Slaney mels, log(x + 2^-24), no normalisation. Frame j windows preemphasised samples [j*160-200, j*160+200).
public final class SortformerMel {
    public static let nFFT = 512, window = 400, hop = 160, mels = 128, preemph: Float = 0.97
    static let bins = nFFT / 2 + 1
    private static let logFloor = Float(pow(2.0, -24.0))

    private let hann: [Float]
    private let filterbank: [Float]        // [mels, bins] row-major
    private let dft: vDSP_DFT_Setup
    private var re = [Float](repeating: 0, count: nFFT), im = [Float](repeating: 0, count: nFFT)
    private var outRe = [Float](repeating: 0, count: nFFT), outIm = [Float](repeating: 0, count: nFFT)
    private var power = [Float](repeating: 0, count: bins)

    // Every value below is computed in Float, in the same order as FluidAudio's AudioMelSpectrogram: the model is
    // sensitive enough that a last-bit difference in the window or filterbank moves a few speaker frames (#340).
    public init() {
        let w = Self.window
        let divisor = Float(w - 1)
        hann = (0..<w).map { i in 0.5 * (1.0 - cos(2.0 * Float.pi * Float(i) / divisor)) }
        filterbank = Self.slaney()
        dft = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.nFFT), .FORWARD)!
    }

    deinit { vDSP_DFT_DestroySetup(dft) }

    static func slaney() -> [Float] {
        let fSp: Float = 200.0 / 3.0, minLogHz: Float = 1000.0
        let minLogMel: Float = minLogHz / fSp, logStep: Float = log(6.4) / 27.0
        func hzToMel(_ hz: Float) -> Float { hz >= minLogHz ? minLogMel + log(hz / minLogHz) / logStep : hz / fSp }
        func melToHz(_ m: Float) -> Float { m >= minLogMel ? minLogHz * exp(logStep * (m - minLogMel)) : fSp * m }
        let lo = hzToMel(0), hi = hzToMel(Float(16000) / 2.0)
        let pts = (0..<(mels + 2)).map { melToHz(lo + Float($0) * (hi - lo) / Float(mels + 1)) }
        var fb = [Float](repeating: 0, count: mels * bins)
        for m in 0..<mels {
            let l = pts[m], c = pts[m + 1], r = pts[m + 2], norm = 2.0 / (r - l)
            for k in 0..<bins {
                let f = Float(k) * Float(16000) / Float(nFFT)
                if f >= l && f < c { fb[m * bins + k] = norm * (f - l) / (c - l) }
                else if f >= c && f <= r { fb[m * bins + k] = norm * (r - f) / (r - c) }
            }
        }
        return fb
    }

    /// `x[n] - 0.97 * x[n-1]` for each sample, with `previous` before the first, through vDSP as FluidAudio does.
    static func preemphasis(_ x: [Float], previous: Float) -> [Float] {
        guard !x.isEmpty else { return [] }
        let src = [previous] + x
        var out = [Float](repeating: 0, count: x.count)
        var neg = -preemph
        src.withUnsafeBufferPointer { p in
            vDSP_vsma(p.baseAddress!, 1, &neg, p.baseAddress! + 1, 1, &out, 1, vDSP_Length(x.count))
        }
        return out
    }

    /// Appends `count` frames to `out`; frame j windows `y[start + j*160 ..< start + j*160 + 400]` (zeros outside),
    /// placed in the middle of the 512-point frame.
    func frames(_ y: [Float], start: Int, count: Int, into out: inout [Float]) {
        let w = Self.window, n = Self.nFFT, offset = (n - w) / 2, bins = vDSP_Length(Self.bins)
        out.reserveCapacity(out.count + count * Self.mels)
        var mel = [Float](repeating: 0, count: Self.mels)
        var imagSq = [Float](repeating: 0, count: Self.bins)
        for j in 0..<count {
            let a = start + j * Self.hop
            vDSP_vclr(&re, 1, vDSP_Length(n))
            vDSP_vclr(&im, 1, vDSP_Length(n))
            for i in 0..<w where a + i >= 0 && a + i < y.count { re[offset + i] = y[a + i] * hann[i] }
            vDSP_DFT_Execute(dft, re, im, &outRe, &outIm)
            vDSP_vsq(outRe, 1, &power, 1, bins)
            vDSP_vsq(outIm, 1, &imagSq, 1, bins)
            vDSP_vadd(power, 1, imagSq, 1, &power, 1, bins)
            vDSP_mmul(filterbank, 1, power, 1, &mel, 1, vDSP_Length(Self.mels), 1, bins)
            for m in 0..<Self.mels { out.append(log(mel[m] + Self.logFloor)) }
        }
    }

    /// The whole recording at once, centre-padded (what streaming plus the end-of-session pad would give). For tests.
    public func batch(_ x: [Float]) -> [Float] {
        guard !x.isEmpty else { return [] }
        let y = Self.preemphasis(x, previous: 0)
        let count = 1 + (x.count + Self.nFFT - Self.window) / Self.hop
        var out: [Float] = []
        frames(y, start: -Self.window / 2, count: count, into: &out)
        return out
    }
}

/// Mel frames of a live stream. A frame is emitted only once its whole window has arrived, so frames never depend on
/// how the audio was batched. Keeps only the samples the next frame still needs.
public struct SortformerMelStream {
    private let mel = SortformerMel()
    private var last: Float = 0
    private var y: [Float] = []           // preemphasised samples from absolute index y0
    private var y0 = 0
    private var received = 0
    private var feats: [Float] = []       // mel frames from absolute frame f0
    private(set) var f0 = 0

    public init() {}

    public static func availableFrames(received: Int) -> Int {
        received < SortformerMel.window / 2 ? 0 : (received - SortformerMel.window / 2) / SortformerMel.hop + 1
    }

    /// Absolute index one past the last frame computed so far.
    public var framesAvailable: Int { f0 + feats.count / SortformerMel.mels }

    public mutating func append(_ x: [Float]) {
        guard !x.isEmpty else { return }
        y += SortformerMel.preemphasis(x, previous: last)
        last = x[x.count - 1]
        received += x.count
        let have = framesAvailable, avail = Self.availableFrames(received: received)
        guard avail > have else { return }
        let lo = have * SortformerMel.hop - SortformerMel.window / 2     // absolute start of frame `have`'s window
        mel.frames(y, start: lo - y0, count: avail - have, into: &feats)
        let keepFrom = avail * SortformerMel.hop - SortformerMel.window / 2
        if keepFrom > y0 { y.removeFirst(min(y.count, keepFrom - y0)); y0 = keepFrom }
    }

    /// Frames `[a, b)` (absolute), flat `[b - a, 128]`.
    public func frames(from a: Int, to b: Int) -> [Float] {
        Array(feats[((a - f0) * SortformerMel.mels)..<((b - f0) * SortformerMel.mels)])
    }

    /// Forgets frames before absolute frame `a`.
    public mutating func drop(before a: Int) {
        let n = a - f0
        guard n > 0 else { return }
        feats.removeFirst(n * SortformerMel.mels)
        f0 = a
    }
}

// MARK: - State (Arrival-Order Speaker Cache)

struct SortformerState {
    var spkcache: [Float] = []        // [rows, embDim]
    var fifo: [Float] = []
    var meanSilence: [Float]
    var spkcachePreds: [Float]?       // [rows, numSpeakers]
    var fifoPreds: [Float]?
    var silenceCount = 0
}

struct SortformerStateUpdater {
    let c: SortformerStreamConfig

    func newState() -> SortformerState { SortformerState(meanSilence: [Float](repeating: 0, count: c.embDim)) }

    /// FluidAudio's streamingUpdate: returns this chunk's confirmed and tentative prediction rows.
    func update(_ st: inout SortformerState, embs chunkEmbs: [Float], embFrames: Int, preds: [Float],
                lc: Int, rc: Int) throws -> (confirmed: [Float], tentative: [Float]) {
        let d = c.embDim, s = c.numSpeakers
        let scLen = st.spkcache.count / d, ffLen = st.fifo.count / d
        if ffLen > 0 { st.fifoPreds = Array(preds[(scLen * s)..<((scLen + ffLen) * s)]) }
        let core = embFrames - lc - rc
        let start = scLen + ffLen + lc
        guard core > 0, start + core + rc <= preds.count / s else {
            throw SortformerHostError.tooFewPredictions(got: preds.count / s, need: start + max(core, 0) + rc)
        }
        let confirmed = Array(preds[(start * s)..<((start + core) * s)])
        let tentative = Array(preds[((start + core) * s)..<((start + core + rc) * s)])
        st.fifo += chunkEmbs[(lc * d)..<((lc + core) * d)]
        st.fifoPreds = (st.fifoPreds ?? []) + confirmed
        let context = core + ffLen
        if context > c.fifoLen {
            let pop = min(max(c.spkcacheUpdatePeriod, context - c.fifoLen), context)
            let popEmbs = Array(st.fifo[0..<(pop * d)]), popPreds = Array(st.fifoPreds![0..<(pop * s)])
            updateSilence(&st, embs: popEmbs, preds: popPreds)
            st.fifo.removeFirst(pop * d)
            st.fifoPreds!.removeFirst(pop * s)
            st.spkcache += popEmbs
            if st.spkcachePreds != nil { st.spkcachePreds! += popPreds }
            if st.spkcache.count / d > c.spkcacheLen {
                if st.spkcachePreds == nil {
                    st.spkcachePreds = (scLen > 0 ? Array(preds[0..<(scLen * s)]) : []) + popPreds
                }
                compress(&st)
            }
        }
        return (confirmed, tentative)
    }

    func updateSilence(_ st: inout SortformerState, embs: [Float], preds: [Float]) {
        let d = c.embDim, s = c.numSpeakers
        for r in 0..<(preds.count / s) {
            var sum: Float = 0
            for j in 0..<s { sum += preds[r * s + j] }
            guard sum < c.silenceThreshold else { continue }
            let n = Float(st.silenceCount)
            for k in 0..<d { st.meanSilence[k] = (st.meanSilence[k] * n + embs[r * d + k]) / (n + 1) }
            st.silenceCount += 1
        }
    }

    /// Adds `-scale * log(0.5)` to each speaker's `k` best scores (highest first, the earlier frame on a tie).
    private func boostTopK(_ scores: inout [Float], frames n: Int, k: Int, scale: Float) {
        let s = c.numSpeakers, k = min(k, n)
        guard n > 0, k > 0 else { return }
        let delta = -scale * log(Float(0.5))
        for j in 0..<s {
            let ok = (0..<n).filter { scores[$0 * s + j] != -.infinity }
            let top = ok.sorted { a, b in
                let va = scores[a * s + j], vb = scores[b * s + j]
                return va != vb ? va > vb : a < b
            }.prefix(k)
            for r in top { scores[r * s + j] += delta }
        }
    }

    /// Keeps the speaker cache at `spkcacheLen` rows: the frames that best represent each speaker, in arrival order,
    /// plus a few silence frames per speaker.
    func compress(_ st: inout SortformerState) {
        let d = c.embDim, s = c.numSpeakers, cap = c.spkcacheLen, sil = c.silFramesPerSpk
        let preds = st.spkcachePreds!
        let n = st.spkcache.count / d
        let perSpk = cap / s - sil
        let strong = Int(Float(perSpk) * c.strongBoostRate), weak = Int(Float(perSpk) * c.weakBoostRate)
        let minPos = Int(Float(perSpk) * c.minPosScoresRate)
        let t = c.predScoreThreshold, ln2 = log(Float(2))

        var scores = [Float](repeating: 0, count: n * s)
        for r in 0..<n {
            var rowSum: Float = 0
            var l1 = [Float](repeating: 0, count: s)
            for j in 0..<s { l1[j] = log1p(-min(max(preds[r * s + j], 0), 1 - t)); rowSum += l1[j] }
            for j in 0..<s { scores[r * s + j] = log(max(preds[r * s + j], t)) - l1[j] + ln2 + rowSum }
        }
        var pos = [Int](repeating: 0, count: s)
        for r in 0..<n { for j in 0..<s where preds[r * s + j] > 0.5 && scores[r * s + j] > 0 { pos[j] += 1 } }
        for r in 0..<n {
            for j in 0..<s {
                let i = r * s + j
                if preds[i] <= 0.5 { scores[i] = -.infinity }
                if scores[i] <= 0 && pos[j] >= minPos { scores[i] = -.infinity }
            }
        }
        if n > cap { for i in (cap * s)..<(n * s) { scores[i] += c.scoresBoostLatest } }
        boostTopK(&scores, frames: n, k: strong, scale: 2)
        boostTopK(&scores, frames: n, k: weak, scale: 1)

        // Candidates indexed speaker-major (spk * total + frame), with `sil` always-chosen silence slots per speaker.
        let total = n + sil
        var flat = [Float](repeating: .infinity, count: s * total)
        for j in 0..<s { for r in 0..<n { flat[j * total + r] = scores[r * s + j] } }
        let order = flat.indices.sorted { a, b in flat[a] != flat[b] ? flat[a] > flat[b] : a < b }.prefix(cap)
        var top = order.map { flat[$0] == -.infinity ? Int.max : $0 }
        top += [Int](repeating: Int.max, count: cap - top.count)
        top.sort()

        var newCache = [Float](), newPreds = [Float]()
        newCache.reserveCapacity(cap * d); newPreds.reserveCapacity(cap * s)
        for idx in top {
            let frame = idx == Int.max ? n : idx % total
            if frame >= n {
                newCache += st.meanSilence
                newPreds += [Float](repeating: 0, count: s)
            } else {
                newCache += st.spkcache[(frame * d)..<((frame + 1) * d)]
                newPreds += preds[(frame * s)..<((frame + 1) * s)]
            }
        }
        st.spkcache = newCache
        st.spkcachePreds = newPreds
    }
}

// MARK: - Timeline

/// A speaker segment in model frames (0.08 s each).
public struct SortformerFrameSegment: Equatable, Sendable {
    public let speaker: Int
    public let startFrame: Int
    public let endFrame: Int
}

/// FluidAudio's DiarizerTimeline.updateSegments with `.sortformerDefault`: 0.5 onset and offset, no padding, no
/// minimum lengths. Finalized frames advance the cursor; the tentative tail is re-read every update.
struct SortformerTimeline {
    private struct Scratch {
        var speaking = false
        var hasSegment = false
        var startFrame = -(1 << 62)
        var endFrame = -(1 << 62)
        var unmergedStart = -(1 << 62)
    }

    let c: SortformerStreamConfig
    private var cursor = 0
    private var scratch: [Scratch]

    init(_ c: SortformerStreamConfig) {
        self.c = c
        scratch = Array(repeating: Scratch(), count: c.numSpeakers)
    }

    mutating func add(finalized: [Float], tentative: [Float])
        -> (finalized: [SortformerFrameSegment], tentative: [SortformerFrameSegment]) {
        var fin: [SortformerFrameSegment] = [], ten: [SortformerFrameSegment] = []
        segments(finalized, isFinal: true, trailing: false, fin: &fin, ten: &ten)
        cursor += finalized.count / c.numSpeakers
        segments(tentative, isFinal: false, trailing: true, fin: &fin, ten: &ten)
        return (fin, ten)
    }

    private mutating func segments(_ preds: [Float], isFinal: Bool, trailing: Bool,
                                   fin: inout [SortformerFrameSegment], ten: inout [SortformerFrameSegment]) {
        let s = c.numSpeakers, n = preds.count / s
        if n == 0 && !trailing { return }
        let off0 = cursor, endFrame = off0 + n
        let finEnd = isFinal ? endFrame : Int.min

        func commit(_ aux: inout Scratch, _ spk: Int, _ final: Bool) {
            guard aux.hasSegment else { return }
            let seg = SortformerFrameSegment(speaker: spk, startFrame: aux.startFrame, endFrame: aux.endFrame)
            if final { fin.append(seg) } else { ten.append(seg) }
            aux.hasSegment = false
        }

        for spk in 0..<s {
            var aux = scratch[spk]
            for i in 0..<n {
                let a = preds[i * s + spk], frame = off0 + i
                if aux.speaking {
                    if a >= c.offset { continue }
                    aux.speaking = false
                    if !(frame >= aux.unmergedStart) { aux.hasSegment = aux.endFrame >= aux.startFrame; continue }
                    aux.endFrame = frame
                    aux.hasSegment = true
                } else if a > c.onset {
                    aux.speaking = true
                    aux.unmergedStart = frame
                    if aux.hasSegment && !(frame > aux.endFrame) { aux.hasSegment = false; continue }
                    commit(&aux, spk, isFinal)
                    aux.startFrame = frame
                }
            }
            if aux.hasSegment && (!isFinal || aux.endFrame < finEnd) { commit(&aux, spk, isFinal && aux.endFrame < finEnd) }
            if isFinal { scratch[spk] = aux; continue }
            guard trailing && aux.speaking, endFrame >= aux.startFrame else { continue }
            aux.hasSegment = true
            if endFrame >= aux.unmergedStart { aux.endFrame = endFrame }
            commit(&aux, spk, false)
        }
    }
}

// MARK: - The streaming host

/// Audio in, speaker segments out: SortformerDiarizer's streaming path plus LiveDiarizer's merge (finalized segments
/// kept, the tentative tail replaced every update). Not thread-safe: LiveDiarizer calls it from one serial queue.
public final class SortformerStream {
    public let config: SortformerStreamConfig
    private let step: SortformerStep
    private let updater: SortformerStateUpdater
    private var state: SortformerState
    private var timeline: SortformerTimeline
    private var mel = SortformerMelStream()
    private var chunkIndex = 0
    private var start = 0                          // next chunk's core start, absolute mel frame
    private var finalized: [SortformerFrameSegment] = []
    private var tentative: [SortformerFrameSegment] = []
    public private(set) var updates = 0

    public init(step: SortformerStep, config: SortformerStreamConfig = .fastV2_1) {
        self.step = step
        self.config = config
        updater = SortformerStateUpdater(c: config)
        state = updater.newState()
        timeline = SortformerTimeline(config)
    }

    public var frameSegments: [SortformerFrameSegment] { finalized + tentative }

    /// Segments in seconds, timed as FluidAudio did (`Float(frame) * 0.08`), so labels downstream don't move.
    public var segments: [SpeakerSegment] {
        frameSegments.map {
            SpeakerSegment(speaker: $0.speaker, start: Double(Float($0.startFrame) * config.frameSeconds),
                           end: Double(Float($0.endFrame) * config.frameSeconds))
        }
    }

    var spkcacheFrames: Int { state.spkcache.count / config.embDim }
    var fifoFrames: Int { state.fifo.count / config.embDim }

    /// Adds 16 kHz mono audio and runs every chunk whose right context has now arrived.
    public func feed(_ samples: [Float]) throws {
        guard !samples.isEmpty else { return }
        mel.append(samples)
        let c = config, core = c.chunkLen * c.subsampling
        let lcf = c.chunkLeftContext * c.subsampling, rcf = c.chunkRightContext * c.subsampling
        var fin: [Float] = [], ten: [Float]? = nil
        while true {
            let total = mel.framesAvailable
            let end = min(start + core, total)
            guard end > start, end + rcf <= total else { break }
            let left = min(lcf, start)
            let chunk = mel.frames(from: start - left, to: end + rcf)
            let chunkFrames = end + rcf - (start - left)
            let d = c.embDim
            let out = try step.run(chunk: chunk, chunkFrames: chunkFrames, spkcache: state.spkcache,
                                   spkcacheFrames: state.spkcache.count / d, fifo: state.fifo,
                                   fifoFrames: state.fifo.count / d)
            guard out.embeddingFrames > 0, out.embeddings.count >= out.embeddingFrames * d else {
                throw SortformerHostError.badEmbeddings(frames: out.embeddingFrames, values: out.embeddings.count)
            }
            let lc = chunkIndex > 0 ? c.chunkLeftContext : 0
            let r = try updater.update(&state, embs: out.embeddings, embFrames: out.embeddingFrames,
                                       preds: out.predictions, lc: lc, rc: c.chunkRightContext)
            fin += r.confirmed
            ten = r.tentative
            chunkIndex += 1
            start = end
            mel.drop(before: max(0, start - lcf))
        }
        guard let ten else { return }
        let u = timeline.add(finalized: fin, tentative: ten)
        finalized += u.finalized
        tentative = u.tentative
        updates += 1
    }
}
