// A pretend controller for "--demo", to try the app with nothing connected.
import Foundation

final class DemoLink: Link {
    static let shared = DemoLink()  // keeps its setting while the app is open
    private var flash = [UInt8](repeating: 0xFF, count: 0x10000)
    var delay = 0.01  // seconds per request, so the progress bar can be watched

    init() {
        flash[0x6012] = Pad.snesType
        flash[0x605C] = Scheme.europe.rawValue
    }

    func request(_ sub: UInt8, _ args: [UInt8], match: [UInt8], attempts: Int, timeout: Double) throws
        -> (status: UInt8, data: [UInt8]) {
        Thread.sleep(forTimeInterval: delay)
        if sub == 0x50 { return (0x90, [0x40, 0x06]) }  // 4.0 V, charging
        let at = Int(args[0]) | Int(args[1]) << 8, count = Int(args[4])
        if sub == 0x10 { return (0x90, Array(args[0 ..< 5]) + flash[at ..< at + count]) }
        flash.replaceSubrange(at ..< at + count, with: args[5 ..< 5 + count])
        return (0x90, [0])
    }
}
