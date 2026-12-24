import CJNI
import SpikeHarness

// JNI entry points for com.gileskayo.seal.spike.SwiftBridge (spike #362). Plain @_cdecl + <jni.h>, no generator.
// Text crosses the boundary two ways: as UTF-8 byte arrays (exact), and as Java strings through UTF-16
// (GetStringChars/NewString, exact). The "modified UTF-8" calls (GetStringUTFChars/NewStringUTF) are what most JNI
// samples use; they are wrong for text outside the Basic Multilingual Plane, so they are only here to show that.

private func bytes(_ env: UnsafeMutablePointer<JNIEnv?>, _ array: jbyteArray?) -> [UInt8] {
    guard let array else { return [] }
    let fns = env.pointee!.pointee
    let n = Int(fns.GetArrayLength(env, array))
    var out = [UInt8](repeating: 0, count: n)
    out.withUnsafeMutableBufferPointer { buf in
        buf.baseAddress!.withMemoryRebound(to: jbyte.self, capacity: n) { fns.GetByteArrayRegion(env, array, 0, jsize(n), $0) }
    }
    return out
}

private func byteArray(_ env: UnsafeMutablePointer<JNIEnv?>, _ value: [UInt8]) -> jbyteArray? {
    let fns = env.pointee!.pointee
    guard let array = fns.NewByteArray(env, jsize(value.count)) else { return nil }
    value.withUnsafeBufferPointer { buf in
        buf.baseAddress.map { base in
            base.withMemoryRebound(to: jbyte.self, capacity: value.count) { fns.SetByteArrayRegion(env, array, 0, jsize(value.count), $0) }
        }
    }
    return array
}

private func utf16String(_ env: UnsafeMutablePointer<JNIEnv?>, _ s: jstring?) -> String {
    guard let s else { return "" }
    let fns = env.pointee!.pointee
    let n = Int(fns.GetStringLength(env, s))
    var units = [UInt16](repeating: 0, count: n)
    units.withUnsafeMutableBufferPointer { fns.GetStringRegion(env, s, 0, jsize(n), $0.baseAddress) }
    return String(decoding: units, as: UTF16.self)
}

private func javaString(_ env: UnsafeMutablePointer<JNIEnv?>, _ value: String) -> jstring? {
    let units = Array(value.utf16)
    return units.withUnsafeBufferPointer { env.pointee!.pointee.NewString(env, $0.baseAddress, jsize(units.count)) }
}

@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_runScenarios")
public func runScenarios(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ json: jbyteArray?) -> jbyteArray? {
    byteArray(env, Harness.run(bytes(env, json)))
}

@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_runScenariosString")
public func runScenariosString(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ json: jstring?) -> jstring? {
    let input = utf16String(env, json)
    return javaString(env, String(decoding: Harness.run(Array(input.utf8)), as: UTF8.self))
}

/// Echo through modified UTF-8, the common (wrong) way: returns what Swift saw, re-encoded as a Java string.
@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_echoModifiedUtf8")
public func echoModifiedUtf8(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ s: jstring?) -> jbyteArray? {
    guard let s else { return nil }
    let fns = env.pointee!.pointee
    guard let chars = fns.GetStringUTFChars(env, s, nil) else { return nil }
    defer { fns.ReleaseStringUTFChars(env, s, chars) }
    let n = Int(fns.GetStringUTFLength(env, s))
    let raw = UnsafeRawPointer(chars).assumingMemoryBound(to: UInt8.self)
    return byteArray(env, Array(UnsafeBufferPointer(start: raw, count: n)))
}

@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_noop")
public func noop(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ x: jint) -> jint { x &+ 1 }

@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_echoBytes")
public func echoBytes(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ b: jbyteArray?) -> jbyteArray? {
    byteArray(env, bytes(env, b))
}

// A live committer behind a handle, fed one decode per call the way the app's hop loop would.
@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_committerNew")
public func committerNew(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?) -> jlong {
    jlong(Int(bitPattern: Unmanaged.passRetained(LiveCommitter()).toOpaque()))
}

@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_committerFree")
public func committerFree(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong) {
    guard let p = UnsafeRawPointer(bitPattern: Int(h)) else { return }
    Unmanaged<LiveCommitter>.fromOpaque(p).release()
}

/// texts: words joined by U+001F as UTF-8; times: start,end pairs relative to windowStart. Returns the final
/// word count, then the volatile count (cheap result so the timing is the call and the logic, not formatting).
@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_committerIngest")
public func committerIngest(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong, _ texts: jbyteArray?,
                            _ times: jdoubleArray?, _ windowStart: jdouble, _ audioEnd: jdouble) -> jlong {
    guard let p = UnsafeRawPointer(bitPattern: Int(h)), let times else { return -1 }
    let live = Unmanaged<LiveCommitter>.fromOpaque(p).takeUnretainedValue()
    let fns = env.pointee!.pointee
    let n = Int(fns.GetArrayLength(env, times))
    var t = [Double](repeating: 0, count: n)
    t.withUnsafeMutableBufferPointer { fns.GetDoubleArrayRegion(env, times, 0, jsize(n), $0.baseAddress) }
    let r = live.ingest(textsUTF8: bytes(env, texts), times: t, windowStart: windowStart, audioEnd: audioEnd)
    return jlong(r.final) << 32 | jlong(r.volatile)
}

@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_committerWindowStart")
public func committerWindowStart(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ h: jlong, _ audioEnd: jdouble) -> jdouble {
    guard let p = UnsafeRawPointer(bitPattern: Int(h)) else { return .nan }
    return Unmanaged<LiveCommitter>.fromOpaque(p).takeUnretainedValue().windowStart(audioEnd: audioEnd)
}

/// Bench.hops inside Swift; returns ns per hop.
@_cdecl("Java_com_gileskayo_seal_spike_SwiftBridge_benchHopsInSwift")
public func benchHopsInSwift(_ env: UnsafeMutablePointer<JNIEnv?>, _ cls: jclass?, _ n: jint) -> jdouble {
    Bench.hops(Int(n)).nsPerHop
}
