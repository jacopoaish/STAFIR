import Foundation
import IOKit.ps

enum Power {
    /** true se il Mac è collegato alla corrente (i Mac fissi lo sono sempre). */
    static var onAC: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return true }
        guard let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return type == kIOPMACPowerKey
    }
}
