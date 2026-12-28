import SwiftUI

#if DEMO
let windowTitle = CommandLine.arguments.contains("--demo") ? "SNSwap Demo: no controller is touched" : "SNSwap"
#else
let windowTitle = "SNSwap"
#endif

// Demo mode exists only in the developer build (build.sh demo). The app people download has none of it.
#if DEMO
let shot = CommandLine.arguments.contains("--shot")  // developer screenshots: demo controller, no demo labels
let demo = CommandLine.arguments.contains("--demo") || shot
#else
let demo = false
#endif

#if DEMO
// Demo backups are pretend data, so they stay out of the real folder
let backupFolder = demo
    ? FileManager.default.temporaryDirectory.appendingPathComponent("SNSwap-Demo")
    : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SNSwap/Backups")
#else
let backupFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("SNSwap/Backups")
#endif

final class Model: ObservableObject {
    @Published var info: PadInfo?
    @Published var message = "Looking for your controller…"
    @Published var busy = false
    @Published var choice: Scheme = .us
    @Published var confirming = false
    @Published var progress: Double?  // nil when nothing is being written
    private let queue = DispatchQueue(label: "controller")

    /// Runs one job with a fresh connection, then reads the controller again.
    private func run(_ working: String, _ job: @escaping (Pad) throws -> String?) {
        busy = true
        message = working
        queue.async {
            var result: String?
            var info: PadInfo?
            do {
                #if DEMO
                let link: Link = demo ? DemoLink.shared : try HIDLink()
                #else
                let link: Link = try HIDLink()
                #endif
                let pad = Pad(link: link)
                pad.progress.report = { value in DispatchQueue.main.async { self.progress = value } }
                result = try job(pad)
                info = try pad.info()
            } catch {
                result = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.info = info
                self.message = result ?? "Controller ready."
                self.busy = false
                self.progress = nil
            }
        }
    }

    func check() { run("Looking for your controller…") { _ in nil } }

    var canWrite: Bool { !busy && info != nil && info?.value != choice.rawValue }

    func showBackups() {
        try? FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(backupFolder)
    }

    func write() {
        let scheme = choice
        run("Backing up, writing and verifying. Do not touch the controller…") {
            try $0.set(scheme, backups: backupFolder)
        }
    }

    func repair() {
        let panel = NSOpenPanel()
        panel.directoryURL = backupFolder
        panel.message = "Choose a file ending in -factory.bin, made before the problem."
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        run("Repairing. Do not touch the controller…") {
            try $0.restore([UInt8](data), backups: backupFolder)
        }
    }
}

let windowSide: CGFloat = 600  // the window is square

/// SwiftUI picks its own window size, so set the square one directly.
func makeSquare(_ window: NSWindow) {
    window.styleMask.insert(.fullSizeContentView)
    window.styleMask.remove(.resizable)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = true
    window.setFrame(NSRect(x: 0, y: 0, width: windowSide, height: windowSide), display: true)
    window.center()
}

/// The controller drawing for a scheme, from the app's Resources.
struct ControllerArt: View {
    let scheme: Scheme
    var body: some View {
        let code = scheme == .us ? "US" : scheme == .europe ? "EU" : "JP"
        if let image = Bundle.main.image(forResource: "Controller \(code)") {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .accessibilityLabel("\(scheme.name) controller")
        }
    }
}

struct Credit: View {
    var body: some View {
        HStack(spacing: 4) {
            Text("Independent app. Not affiliated with Nintendo.  ·  Made with \(Image(systemName: "heart")) by Gabriel Freitas")
                .accessibilityLabel("Independent app. Not affiliated with Nintendo. Made with love by Gabriel Freitas")
        }
        .font(.subheadline)
        .foregroundColor(.secondary)
        .lineLimit(1)
    }
}

struct ContentView: View {
    @ObservedObject var model: Model

    var headline: String {
        if model.busy { return model.message }
        guard let info = model.info else { return "No Controller" }
        guard let current = info.scheme else { return "Unknown Setting" }
        return "Your controller is set to \(current.name)."
    }

    var detail: String {
        if model.busy { return "Keep this window open until it finishes." }
        guard let info = model.info else { return model.message }
        if model.message != "Controller ready." { return model.message }
        return String(format: "Battery %.2f V", info.volts) + (info.charging ? ", charging" : "")
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("Choose a controller region").font(.title2.weight(.semibold))
                Text("Your Switch shows the one you pick.")
                    .foregroundColor(.secondary)
                #if DEMO
                if demo && !shot {
                    Text("Demo: no controller is touched").font(.caption.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.2)))
                }
                #endif
            }

            Spacer(minLength: 16)

            ControllerArt(scheme: model.choice).frame(width: 300, height: 165)

            RegionControl(selection: $model.choice).disabled(model.busy)

            Spacer(minLength: 20)

            VStack(spacing: 6) {
                Text(headline).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.subheadline).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let progress = model.progress {
                    ProgressView(value: progress).frame(width: 300).tint(Theme.accent)
                }
            }
            .multilineTextAlignment(.center)
            .frame(height: 68, alignment: .top)  // fixed, so nothing jumps

            Spacer(minLength: 12)

            Text("Before writing, leave the controller on its charger and put the Switch to sleep.")
                .font(.caption).foregroundColor(.secondary)
                .multilineTextAlignment(.center).lineSpacing(3)
                .padding(.bottom, 20)

            Divider().padding(.horizontal, -32)

            // Primary action bottom right, supporting actions bottom left
            HStack(spacing: 12) {
                Button {
                    popUpMenu([("Show Backups in Finder", { model.showBackups() }),
                               ("Repair from Backup…", { model.repair() })])
                } label: {
                    HStack(spacing: 6) {
                        Text("Backups")
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(model.busy)
                Spacer()
                Button("Check Again") { model.check() }
                    .buttonStyle(PillButtonStyle())
                    .disabled(model.busy)
                Button("Write to Controller…") { model.confirming = true }
                    .buttonStyle(PillButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canWrite)
            }
            .padding(.vertical, 14)

            Divider().padding(.horizontal, -32)

            Credit().padding(.vertical, 22)
        }
        .padding(.horizontal, 32)
        .padding(.top, 8)
        .frame(width: windowSide)
        .frame(maxHeight: .infinity)  // the window sets the height, whatever the title bar takes
        .onAppear { if model.info == nil && !model.busy { model.check() } }
        .alert("Write “\(model.choice.name)” to your controller?", isPresented: $model.confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Accept Risk and Write", role: .destructive) { model.write() }
        } message: {
            Text("This changes the controller's memory. If the write fails, the controller could stop working for good, and there is no known repair. It has been tested on one controller only.")
        }
    }
}

/// Every action is also in the menu bar, with the usual shortcuts.
struct PadCommands: Commands {
    @ObservedObject var model: Model

    var body: some Commands {
        CommandGroup(replacing: .newItem) {  // one window only, so no "New"
            Button("Check Again") { model.check() }.keyboardShortcut("r").disabled(model.busy)
            Divider()
            Button("Show Backups in Finder") { model.showBackups() }.keyboardShortcut("b", modifiers: [.command, .shift])
            Button("Repair from Backup…") { model.repair() }.disabled(model.busy)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: Model?

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async { NSApp.windows.filter { $0.canBecomeMain }.forEach(makeSquare) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model?.progress != nil else { return .terminateNow }
        NSSound.beep()  // never quit in the middle of a write
        return .terminateCancel
    }
}

@main
struct SNSwapApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    init() {
        // "--info" reads the controller and prints the result, without opening a window
        guard CommandLine.arguments.contains("--info") else { return }
        do {
            let info = try Pad(link: try HIDLink()).info()
            print(String(format: "value 0x%02X (%@), %.3f V, charging %@", info.value,
                         info.scheme?.name ?? "unknown", info.volts, info.charging ? "yes" : "no"))
            exit(0)
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }

    var body: some Scene {
        WindowGroup(windowTitle) {
            ContentView(model: model).onAppear {
                delegate.model = model
                // Also covers a window reopened from the Dock
                DispatchQueue.main.async { NSApp.windows.filter { $0.canBecomeMain }.forEach(makeSquare) }
            }
        }
        .windowStyle(HiddenTitleBarWindowStyle())
        .commands { PadCommands(model: model) }
    }
}
