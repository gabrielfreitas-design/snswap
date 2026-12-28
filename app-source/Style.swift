// The controls, styled like the SNSwap website.
import SwiftUI

/// A colour with a light and a dark value, as in the website's stylesheet.
func themed(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(NSColor(name: nil) { appearance in
        let v = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                       blue: CGFloat(v & 255) / 255, alpha: 1)
    })
}

enum Theme {
    static let accent = themed(0x503191, 0xA19FDF), accentInk = themed(0xFFFFFF, 0x17132B)
    // Buttons use two purples from the American controller (the light one deepened so white text reads), the same in light and dark
    static let primary = themed(0x503191, 0x503191), primaryInk = themed(0xFFFFFF, 0xFFFFFF)
    static let secondary = themed(0x6F6BB8, 0x6F6BB8), secondaryInk = themed(0xFFFFFF, 0xFFFFFF)
    static let soft = themed(0xECEBF7, 0x2A2836), thumb = themed(0xFFFFFF, 0x46425C)
}

struct PillButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, primary: primary)
    }

    private struct Pill: View {
        @Environment(\.isEnabled) private var enabled
        let configuration: Configuration
        let primary: Bool

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: primary ? .semibold : .regular))
                .padding(.horizontal, 20).frame(height: 36)
                .background(Capsule().fill(primary ? Theme.primary : Theme.secondary))
                .foregroundColor(primary ? Theme.primaryInk : Theme.secondaryInk)
                .brightness(configuration.isPressed ? -0.08 : 0)
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Capsule())
        }
    }
}

struct RegionControl: View {
    @Environment(\.isEnabled) private var enabled
    @Binding var selection: Scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach([Scheme.us, .europe, .japan]) { scheme in
                let selected = selection == scheme
                Button { selection = scheme } label: {
                    Text(scheme.name)
                        .font(.system(size: 14, weight: selected ? .semibold : .regular))
                        .padding(.horizontal, 22).frame(height: 34)
                        .background(Capsule().fill(selected ? Theme.thumb : .clear)
                            .shadow(color: .black.opacity(selected ? 0.18 : 0), radius: 2, y: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Theme.soft))
        .opacity(enabled ? 1 : 0.4)
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}

/// Opens a native menu at the pointer, so the whole pill can be the button.
func popUpMenu(_ items: [(String, () -> Void)]) {
    guard let event = NSApp.currentEvent, let view = event.window?.contentView else { return }
    let menu = NSMenu()
    for (title, run) in items { menu.addItem(ActionItem(title, run)) }
    NSMenu.popUpContextMenu(menu, with: event, for: view)
}
