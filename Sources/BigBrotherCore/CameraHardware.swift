import Foundation
import IOKit

/// Asks the built-in camera's driver whether it is streaming. Independent of the log,
/// and unlike the camera frameworks it can't hang while the services are suspended.
public struct CameraHardware {
    private let service: io_service_t

    public init?() {
        for name in ["AppleH13CamIn", "AppleH16CamIn"] {
            let found = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name))
            if found != 0 { service = found; return }
        }
        return nil
    }

    public var isStreaming: Bool {
        IORegistryEntryCreateCFProperty(service, "FrontCameraStreaming" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool ?? false
    }
}
