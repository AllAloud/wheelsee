import AppKit

// Owned test fixture: no global event taps, posting, permissions, filesystem
// or network. Counts only actual view deliveries, no coordinates or content.
@MainActor final class ScrollWitness: NSObject {
    var expected = 0
    var fresh = 0, freshCorrect = 0, momentum = 0, other = 0
    var seen = [0, 0, 0, 0]
    var statusLabels: [NSTextField] = []
    func record(_ pane: Int, event: NSEvent) {
        seen[pane] += 1
        if !event.momentumPhase.isEmpty {
            momentum += 1
        } else if event.phase.isEmpty || event.phase == .began {
            fresh += 1
            if pane == expected { freshCorrect += 1 }
        } else { other += 1 }
        refresh()
    }
    func refresh() {
        let value = "Expected \(expected + 1) • fresh \(freshCorrect)/\(fresh) • momentum \(momentum) • continuation \(other) • deliveries \(seen)"
        for label in statusLabels { label.stringValue = value }
    }
    @objc func expect(_ sender: NSButton) { expected = sender.tag; refresh() }
    @objc func reset(_ sender: Any?) {
        fresh = 0; freshCorrect = 0; momentum = 0; other = 0; seen = [0, 0, 0, 0]; refresh()
    }
}

@MainActor final class WitnessScrollView: NSScrollView {
    private let witness: ScrollWitness
    private let pane: Int
    init(pane: Int, witness: ScrollWitness) {
        self.pane = pane; self.witness = witness
        super.init(frame: .zero)
        hasVerticalScroller = true
        borderType = .bezelBorder
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 3200))
        for i in 0..<48 {
            let label = NSTextField(labelWithString: "Pane \(pane + 1) — row \(48 - i)")
            label.font = .monospacedSystemFont(ofSize: 18, weight: .regular)
            label.frame = NSRect(x: 15, y: 20 + i * 65, width: 245, height: 40)
            document.addSubview(label)
        }
        documentView = document
        setAccessibilityLabel("Scrollable pane \(pane + 1)")
    }
    required init?(coder: NSCoder) { nil }
    override func scrollWheel(with event: NSEvent) {
        witness.record(pane, event: event)
        super.scrollWheel(with: event)
    }
}

@MainActor final class FixtureDelegate: NSObject, NSApplicationDelegate {
    let witness = ScrollWitness()
    var windows: [NSWindow] = []
    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = makeWindow(title: "WheelSee owned fixture — same window", panes: [0, 1],
            origin: NSPoint(x: 70, y: 130), width: 760)
        let third = makeWindow(title: "WheelSee — other window A", panes: [2],
            origin: NSPoint(x: 100, y: 150), width: 380)
        let fourth = makeWindow(title: "WheelSee — other window B", panes: [3],
            origin: NSPoint(x: 500, y: 150), width: 380)
        windows = [window, third, fourth]
        // Other windows are opt-in; same-window test is initial.
        window.makeKeyAndOrderFront(nil)
        witness.refresh()
    }
    private func makeWindow(title: String, panes: [Int], origin: NSPoint, width: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: origin, size: NSSize(width: width, height: 500)),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title; window.isReleasedWhenClosed = false
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 8
        let help = NSTextField(wrappingLabelWithString:
            "Set the expected pane, then move the real pointer over it and operate the physical wheel. Confirm the visible pane moves; natural momentum may stay attached to the earlier pane.")
        let status = NSTextField(wrappingLabelWithString: "")
        witness.statusLabels.append(status)
        let controls = NSStackView()
        for i in panes {
            let button = NSButton(title: "Expect pane \(i + 1)", target: witness, action: #selector(ScrollWitness.expect(_:)))
            button.tag = i
            controls.addArrangedSubview(button)
        }
        controls.addArrangedSubview(NSButton(title: "Reset counts", target: witness, action: #selector(ScrollWitness.reset(_:))))
        if panes == [0, 1] {
            controls.addArrangedSubview(NSButton(title: "Show other windows", target: self, action: #selector(showOthers)))
        }
        let row = NSStackView()
        row.distribution = .fillEqually
        row.spacing = 8
        for i in panes { row.addArrangedSubview(WitnessScrollView(pane: i, witness: witness)) }
        [help, controls, status, row].forEach(column.addArrangedSubview)
        column.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(column)
        window.contentView = content
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            row.widthAnchor.constraint(equalTo: column.widthAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 180)
        ])
        return window
    }
    @objc private func showOthers() { for window in windows.dropFirst() { window.orderFront(nil) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct FixtureMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = FixtureDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
