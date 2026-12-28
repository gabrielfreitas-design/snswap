// The Bluetooth (HID) connection to the controller. Use one instance on one thread.
import Foundation
import IOKit.hid

final class HIDLink: Link {
    private let manager: IOHIDManager
    private let device: IOHIDDevice
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 362)
    private var reports: [[UInt8]] = []
    private var packet: UInt8 = 0
    private let mode = CFRunLoopMode.defaultMode!

    init() throws {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x057E, kIOHIDProductIDKey: 0x2017] as CFDictionary)
        let found = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        guard let first = found.first else {
            throw PadError("No controller found. Connect it in Bluetooth settings.")
        }
        guard found.count == 1 else {
            throw PadError("More than one SNES controller is connected. Leave only one.")
        }
        device = first
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            throw PadError("macOS did not allow access. Check System Settings > Privacy & Security > Input Monitoring.")
        }
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 362, { context, _, _, _, _, report, length in
            let link = Unmanaged<HIDLink>.fromOpaque(context!).takeUnretainedValue()
            link.reports.append(Array(UnsafeBufferPointer(start: report, count: length)))
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), mode.rawValue)
        // Ask for the simple input format so replies are not buried under button data
        _ = try request(0x03, [0x3F], match: [], attempts: 5, timeout: 0.5)
    }

    deinit {
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), mode.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        buffer.deallocate()
    }

    func request(_ sub: UInt8, _ args: [UInt8], match: [UInt8], attempts: Int, timeout: Double) throws
        -> (status: UInt8, data: [UInt8]) {
        for _ in 0 ..< attempts {
            var out: [UInt8] = [0x01, packet & 0x0F, 0x00, 0x01, 0x40, 0x40, 0x00, 0x01, 0x40, 0x40, sub] + args
            out += [UInt8](repeating: 0, count: max(0, 49 - out.count))
            packet &+= 1
            reports.removeAll()
            guard IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x01, out, out.count) == kIOReturnSuccess else {
                throw PadError("Lost the connection to the controller.")
            }
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                CFRunLoopRunInMode(mode, 0.01, true)
                // 0x21 = subcommand reply; byte 13 is the acknowledgement, 14 the subcommand
                for r in reports where r.count > 15 && r[0] == 0x21 && r[13] & 0x80 != 0 && r[14] == sub
                    && Array(r[15...].prefix(match.count)) == match {
                    return (r[2], Array(r[15...]))
                }
                reports.removeAll()
            }
        }
        throw PadError("The controller did not answer. Is it still connected?")
    }
}
