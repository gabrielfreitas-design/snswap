// Controller logic: what to read, what to check, what to write. No hardware code here,
// so it can be tested against a simulated controller.
import Foundation

struct PadError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

protocol Link {
    /// Sends one subcommand. Returns the reply's battery byte and its payload.
    func request(_ sub: UInt8, _ args: [UInt8], match: [UInt8], attempts: Int, timeout: Double) throws
        -> (status: UInt8, data: [UInt8])
}

/// The value stored at SPI 0x605C. Measured on real hardware; Japan is inferred.
enum Scheme: UInt8, CaseIterable, Identifiable {
    case us = 0x00, japan = 0x01, europe = 0x02
    var id: UInt8 { rawValue }
    var name: String {
        switch self {
        case .us: return "North America"
        case .japan: return "Japan"
        case .europe: return "Europe"
        }
    }
}

struct PadInfo {
    let value: UInt8
    let volts: Double
    let charging: Bool
    var scheme: Scheme? { Scheme(rawValue: value) }
}

/// Counts finished requests so the app can show how far a write has got.
final class Progress {
    var report: (Double) -> Void = { _ in }
    private var done = 0, total = 0
    func start(_ total: Int) { (self.total, done) = (total, 0); report(0) }
    func step() {
        guard total > 0 else { return }
        done += 1
        report(min(1, Double(done) / Double(total)))
    }
}

struct Pad {
    let link: Link
    let progress = Progress()
    static let minVolts = 3.75  // the range is about 3.3 V (empty) to 4.2 V (full)
    static let chunk = 0x1D
    static let sector = 0x6000, sectorSize = 0x1000
    static let sectorReads = (sectorSize + chunk - 1) / chunk  // requests to read one block
    static let typeOffset = 0x12, variantOffset = 0x5C, snesType: UInt8 = 0x0B

    func read(_ address: Int, _ size: Int) throws -> [UInt8] {
        var out: [UInt8] = []
        while out.count < size {
            let at = address + out.count, n = min(Pad.chunk, size - out.count)
            let header = [UInt8(at & 0xFF), UInt8((at >> 8) & 0xFF), UInt8((at >> 16) & 0xFF),
                          UInt8((at >> 24) & 0xFF), UInt8(n)]
            let reply = try link.request(0x10, header, match: header, attempts: 5, timeout: 0.5).data
            guard reply.count >= 5 + n else { throw PadError("The controller sent a short answer.") }
            out += reply[5 ..< 5 + n]
            progress.step()
        }
        return out
    }

    private func write(_ address: Int, _ data: [UInt8]) throws {
        let header = [UInt8(address & 0xFF), UInt8((address >> 8) & 0xFF), 0, 0, UInt8(data.count)]
        // Sent once: repeating a write while the controller is still erasing is not safe
        let reply = try link.request(0x11, header + data, match: [], attempts: 1, timeout: 3).data
        guard reply.first == 0 else { throw PadError("The controller refused the write.") }
        progress.step()
    }

    private func power() throws -> (volts: Double, charging: Bool) {
        let reply = try link.request(0x50, [], match: [], attempts: 5, timeout: 0.5)
        guard reply.data.count >= 2 else { throw PadError("Could not read the battery.") }
        let millivolts = Double(Int(reply.data[0]) | Int(reply.data[1]) << 8) * 2.5
        return (millivolts / 1000, reply.status & 0x10 != 0)
    }

    private func requireSNES() throws {
        guard try read(Pad.sector + Pad.typeOffset, 1)[0] == Pad.snesType else {
            throw PadError("This is not an SNES controller. Nothing was changed.")
        }
    }

    func info() throws -> PadInfo {
        try requireSNES()
        let value = try read(Pad.sector + Pad.variantOffset, 1)[0]
        let battery = try power()
        return PadInfo(value: value, volts: battery.volts, charging: battery.charging)
    }

    /// Saves the settings and user areas, each read twice. Returns the settings file.
    @discardableResult
    func backup(to folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss-SSS"
        var stamp = format.string(from: Date())
        // Never reuse a name: an earlier backup must not be replaced
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(stamp)-factory.bin").path) {
            stamp += "-2"
        }
        var settings: URL!
        for (name, address) in [("factory", Pad.sector), ("user", 0x8000)] {
            let data = try read(address, Pad.sectorSize)
            guard try read(address, Pad.sectorSize) == data else {
                throw PadError("Two readings differ. Move the controller closer and try again.")
            }
            let url = folder.appendingPathComponent("\(stamp)-\(name).bin")
            try Data(data).write(to: url, options: .withoutOverwriting)
            if name == "factory" { settings = url }
        }
        return settings
    }

    func set(_ scheme: Scheme, backups: URL) throws -> String {
        let now = try info()
        if now.value == scheme.rawValue { return "Your controller is already set to \(scheme.name)." }
        guard now.scheme != nil else {
            throw PadError("The controller holds an unexpected value. Nothing was changed.")
        }
        guard now.volts >= Pad.minVolts else {
            throw PadError(String(format: "The battery is too low (%.2f V). Charge it first. Nothing was changed.", now.volts))
        }
        // Backup reads two blocks twice; then one read, the write, and the verifying read
        progress.start(6 * Pad.sectorReads + 1)
        try backup(to: backups)
        var expected = try read(Pad.sector, Pad.sectorSize)
        try write(Pad.sector + Pad.variantOffset, [scheme.rawValue])
        expected[Pad.variantOffset] = scheme.rawValue
        guard try read(Pad.sector, Pad.sectorSize) == expected else {
            throw PadError("Verification failed. Keep the controller connected and use “Repair from backup” with the newest factory file.")
        }
        return "Done. Restart your Switch, then pair the controller again."
    }

    /// Puts the settings area back to what a backup holds, even if it was partly erased.
    func restore(_ image: [UInt8], backups: URL) throws -> String {
        guard image.count == Pad.sectorSize, image[Pad.typeOffset] == Pad.snesType else {
            throw PadError("That file is not a settings backup of an SNES controller.")
        }
        let current = try read(Pad.sector, Pad.sectorSize)
        guard current[Pad.typeOffset] == Pad.snesType || current[Pad.typeOffset] == 0xFF else {
            throw PadError("The connected device is not an SNES controller.")
        }
        guard zip(current.prefix(16), image.prefix(16)).allSatisfy({ $0 == $1 || $0 == 0xFF }) else {
            throw PadError("That backup is from a different controller.")
        }
        let changes = (0 ..< Pad.sectorSize).filter { current[$0] != image[$0] }
        if changes.isEmpty { return "The controller already matches that backup." }
        let battery = try power()
        guard battery.volts >= Pad.minVolts || battery.charging else {
            throw PadError("The battery is too low. Charge it first. Nothing was changed.")
        }
        var blocks: [Range<Int>] = []
        for i in changes where i >= (blocks.last?.upperBound ?? 0) {
            blocks.append(i ..< min(i + Pad.chunk, Pad.sectorSize))
        }
        progress.start(5 * Pad.sectorReads + blocks.count)
        try backup(to: backups)
        for block in blocks { try write(Pad.sector + block.lowerBound, Array(image[block])) }
        guard try read(Pad.sector, Pad.sectorSize) == image else {
            throw PadError("Verification failed. Keep the controller connected and try again.")
        }
        return "Repaired and verified."
    }
}
