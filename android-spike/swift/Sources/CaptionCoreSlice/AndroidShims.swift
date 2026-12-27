#if os(Android)
import Foundation

// The one thing TailCommitter.swift needs that Android's Foundation lacks: ProcessInfo.ThermalState (used by
// AdaptiveHop, not by TailCommitter). Android reports heat through PowerManager.getCurrentThermalStatus, so the app
// would map that onto these four cases. Spike #362: shimmed here so the shared file builds unchanged.
extension ProcessInfo {
    public enum ThermalState: Int, Sendable { case nominal, fair, serious, critical }
}
#endif
