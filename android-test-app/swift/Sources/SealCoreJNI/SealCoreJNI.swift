#if os(Android)
// Android only: <jni.h> comes from the NDK. On the Mac, `swift test` checks LiveCaptions, which this only wraps.
import CJNI
import LiveCaptions

// JNI entry points for com.gileskayo.seal.core.SealCore (#341): the shared live-caption committer, behind a handle.
// Plain @_cdecl + <jni.h> as in spike #362. Text crosses as UTF-8 byte arrays only (exact for every script).

private func bytes(_ env: UnsafeMutablePointer<JNIEnv?>, _ array: jbyteArray?) -> [UInt8] {
    guard let array else { return [] }
    let fns = env.pointee!.pointee
    let n = Int(fns.GetArrayLength(env, array))
    var out = [UInt8](repeating: 0, count: n)
    if n > 0 {
        out.withUnsafeMutableBufferPointer { buf in
            buf.baseAddress!.withMemoryRebound(to: jbyte.self, capacity: n) { fns.GetByteArrayRegion(env, array, 0, jsize(n), $0) }
        }
    }
    return out
}

private func doubles(_ env: UnsafeMutablePointer<JNIEnv?>, _ array: jdoubleArray?) -> [Double] {
    guard let array else { return [] }
    let fns = env.pointee!.pointee
    let n = Int(fns.GetArrayLength(env, array))
    var out = [Double](repeating: 0, count: n)
    if n > 0 { out.withUnsafeMutableBufferPointer { fns.GetDoubleArrayRegion(env, array, 0, jsize(n), $0.baseAddress) } }
    return out
}

private func byteArray(_ env: UnsafeMutablePointer<JNIEnv?>, _ value: [UInt8]) -> jbyteArray? {
    let fns = env.pointee!.pointee
    guard let array = fns.NewByteArray(env, jsize(value.count)) else { return nil }
    if !value.isEmpty {
        value.withUnsafeBufferPointer { buf in
            buf.baseAddress!.withMemoryRebound(to: jbyte.self, capacity: value.count) { fns.SetByteArrayRegion(env, array, 0, jsize(value.count), $0) }
        }
    }
    return array
}

/// Writes the result's times into the caller's array (sized at least 2 x the words passed in). Returns false if it
/// is too small, so nothing is cut silently.
private func putTimes(_ env: UnsafeMutablePointer<JNIEnv?>, _ out: jdoubleArray?, _ times: [Double]) -> Bool {
    guard let out else { return times.isEmpty }
    let fns = env.pointee!.pointee
    guard Int(fns.GetArrayLength(env, out)) >= times.count else { return false }
    if !times.isEmpty { times.withUnsafeBufferPointer { fns.SetDoubleArrayRegion(env, out, 0, jsize(times.count), $0.baseAddress) } }
    return true
}

private func box(_ h: jlong) -> LiveCommitterBox? {
    guard let p = UnsafeRawPointer(bitPattern: Int(h)) else { return nil }
    return Unmanaged<LiveCommitterBox>.fromOpaque(p).takeUnretainedValue()
}

@_cdecl("Java_com_gileskayo_seal_core_SealCore_committerNew")
public func committerNew(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?) -> jlong {
    jlong(Int(bitPattern: Unmanaged.passRetained(LiveCommitterBox()).toOpaque()))
}

@_cdecl("Java_com_gileskayo_seal_core_SealCore_committerFree")
public func committerFree(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong) {
    guard let p = UnsafeRawPointer(bitPattern: Int(h)) else { return }
    Unmanaged<LiveCommitterBox>.fromOpaque(p).release()
}

@_cdecl("Java_com_gileskayo_seal_core_SealCore_committerWindowStart")
public func committerWindowStart(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong, _ audioEnd: jdouble) -> jdouble {
    box(h)?.windowStart(audioEnd: audioEnd) ?? .nan
}

@_cdecl("Java_com_gileskayo_seal_core_SealCore_committerIsSettled")
public func committerIsSettled(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong) -> jboolean {
    (box(h)?.isSettled ?? true) ? jboolean(JNI_TRUE) : jboolean(JNI_FALSE)
}

/// One decode in (word times relative to windowStart); the final and open words out, in session time. Null on a
/// bad handle or an out array too small.
@_cdecl("Java_com_gileskayo_seal_core_SealCore_committerIngest")
public func committerIngest(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong, _ texts: jbyteArray?,
                            _ times: jdoubleArray?, _ windowStart: jdouble, _ audioEnd: jdouble, _ outTimes: jdoubleArray?) -> jbyteArray? {
    guard let live = box(h) else { return nil }
    let words = WordCodec.decode(bytes(env, texts), times: doubles(env, times))
    let r = live.ingest(decode: words, windowStart: windowStart, audioEnd: audioEnd)
    let enc = WordCodec.encodeResult(final: r.final, volatile: r.volatile)
    guard putTimes(env, outTimes, enc.times) else { return nil }
    return byteArray(env, enc.bytes)
}

@_cdecl("Java_com_gileskayo_seal_core_SealCore_committerFinish")
public func committerFinish(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong, _ texts: jbyteArray?,
                            _ times: jdoubleArray?, _ windowStart: jdouble, _ outTimes: jdoubleArray?) -> jbyteArray? {
    guard let live = box(h) else { return nil }
    let words = WordCodec.decode(bytes(env, texts), times: doubles(env, times))
    let enc = WordCodec.encodeResult(final: live.finish(decode: words, windowStart: windowStart), volatile: [])
    guard putTimes(env, outTimes, enc.times) else { return nil }
    return byteArray(env, enc.bytes)
}

@_cdecl("Java_com_gileskayo_seal_core_SealCore_adaptiveHop")
public func adaptiveHop(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ decodeTimes: jdoubleArray?, _ thermal: jint) -> jdouble {
    LiveCommitterBox.hop(decodeTimes: doubles(env, decodeTimes), thermal: Int(thermal))
}
#endif
