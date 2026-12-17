import Foundation

/// Chip and battery temperatures. Apple has no public API for these, so every symbol is looked
/// up at run time: if a macOS update removes one, the readings disappear and nothing breaks.
@MainActor
final class TemperatureSensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatching = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEvent = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias GetValue = @convention(c) (AnyObject, Int32) -> Double

    private static let temperatureEvent: Int64 = 15

    private var client: AnyObject?
    private var chip: [AnyObject] = []
    private var battery: [AnyObject] = []
    private var copyEvent: CopyEvent?
    private var getValue: GetValue?

    init() {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return }
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", as: Create.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let getValue = symbol("IOHIDEventGetFloatValue", as: GetValue.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return }
        self.client = client
        self.copyEvent = copyEvent
        self.getValue = getValue
        _ = setMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        for service in copyServices(client)?.takeRetainedValue() as? [AnyObject] ?? [] {
            let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String ?? ""
            if name.contains("tdie") { chip.append(service) } else if name.contains("battery") { battery.append(service) }
        }
    }

    func read() -> (chip: [Double], battery: [Double]) { (chip.compactMap(value), battery.compactMap(value)) }

    private func value(_ service: AnyObject) -> Double? {
        guard let event = copyEvent?(service, Self.temperatureEvent, 0, 0)?.takeRetainedValue() else { return nil }
        return getValue?(event, Int32(Self.temperatureEvent << 16))
    }
}
