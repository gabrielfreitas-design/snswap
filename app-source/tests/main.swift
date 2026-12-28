// Runs the controller logic against a simulated controller.
import Foundation

final class Fake: Link {
    var flash = [UInt8](repeating: 0xFF, count: 0x10000)
    var writes = 0, millivolts = 4000, refuse = false

    init(type: UInt8 = 0x0B, value: UInt8 = 0x02) {
        flash[0x6012] = type
        flash[0x605C] = value
        flash.replaceSubrange(0x6000 ..< 0x6010, with: Array("TESTSERIAL000000".utf8))
    }

    func request(_ sub: UInt8, _ args: [UInt8], match: [UInt8], attempts: Int, timeout: Double) throws
        -> (status: UInt8, data: [UInt8]) {
        if sub == 0x50 { return (0x80, [UInt8((millivolts * 2 / 5) & 0xFF), UInt8((millivolts * 2 / 5) >> 8)]) }
        let at = Int(args[0]) | Int(args[1]) << 8, n = Int(args[4])
        precondition(n <= 0x1D)
        if sub == 0x10 { return (0x80, Array(args[0 ..< 5]) + flash[at ..< at + n]) }
        precondition(sub == 0x11 && attempts == 1, "writes must be sent once")
        writes += 1
        if refuse { return (0x80, [1]) }
        flash.replaceSubrange(at ..< at + n, with: args[5 ..< 5 + n])
        return (0x80, [0])
    }
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("padtest-\(UUID().uuidString)")
func expectFailure(_ label: String, _ job: () throws -> Void) {
    do { try job(); preconditionFailure("\(label) should have failed") } catch { print("refused:", label) }
}

let good = Fake()
let tracked = Pad(link: good)
var seen: [Double] = []
tracked.progress.report = { seen.append($0) }
_ = try tracked.set(.us, backups: folder)
precondition(seen.first == 0 && seen.last == 1 && seen == seen.sorted(), "progress must run 0 to 1")
precondition(seen.dropLast().allSatisfy { $0 < 1 }, "progress must not finish early")
precondition(good.flash[0x605C] == 0 && good.writes == 1)

let same = Fake(value: 0)
_ = try Pad(link: same).set(.us, backups: folder)
precondition(same.writes == 0)

for (label, pad) in [("wrong device", Fake(type: 0x03)), ("unknown value", Fake(value: 0x7F))] {
    expectFailure(label) { _ = try Pad(link: pad).set(.us, backups: folder) }
    precondition(pad.writes == 0)
}
let flat = Fake(); flat.millivolts = 3600
expectFailure("low battery") { _ = try Pad(link: flat).set(.us, backups: folder) }
precondition(flat.writes == 0)
let locked = Fake(); locked.refuse = true
expectFailure("refused write") { _ = try Pad(link: locked).set(.us, backups: folder) }
precondition(locked.flash[0x605C] == 2)

// Wiped settings area: restore must still work
let wiped = Fake()
for i in 0x6100 ..< 0x6150 { wiped.flash[i] = UInt8(i & 0xFF) }
let original = wiped.flash
let saved = [UInt8](try Data(contentsOf: try Pad(link: wiped).backup(to: folder)))
wiped.flash.replaceSubrange(0x6000 ..< 0x7000, with: repeatElement(0xFF, count: 0x1000))
let repair = Pad(link: wiped)
seen = []
repair.progress.report = { seen.append($0) }
_ = try repair.restore(saved, backups: folder)
precondition(seen.last == 1 && seen == seen.sorted() && seen.dropLast().allSatisfy { $0 < 1 })
precondition(wiped.flash == original)

let other = Fake(); other.flash[0x6000] = 0x41
expectFailure("another controller's backup") { _ = try Pad(link: other).restore(saved, backups: folder) }
precondition(other.writes == 0)

try? FileManager.default.removeItem(at: folder)
print("ALL APP TESTS PASSED")

// The demo controller must survive a whole write
let demoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("paddemo-\(UUID().uuidString)")
let pretend = DemoLink()
pretend.delay = 0
let before = try Pad(link: pretend).info().scheme
precondition(before == .europe)
_ = try Pad(link: pretend).set(.us, backups: demoFolder)
let after = try Pad(link: pretend).info().scheme
precondition(after == .us)
try? FileManager.default.removeItem(at: demoFolder)
print("DEMO TEST PASSED")
