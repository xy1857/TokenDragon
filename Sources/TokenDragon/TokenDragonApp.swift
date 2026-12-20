import AppKit
import SwiftUI

@main
struct TokenDragonApp {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--self-test") {
            guard DragonCore.selfTest() else { exit(1) }
            print("TokenDragon self-test OK")
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = DragonDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class DragonDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let panel = NSPopover()
    private var item: NSStatusItem!
    private var timer: Timer?
    private var frame = 0
    private var lastImage = ""
    private let banners = BannerQueue()
    private let model: AppModel = {
        #if DEBUG
        if CommandLine.arguments.contains("--preview") {
            return AppModel(defaults: UserDefaults(suiteName: "local.tokendragon.preview")!,
                            directory: URL(fileURLWithPath: ".build/preview"))
        }
        #endif
        return AppModel()
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            button.setAccessibilityLabel(model.language("TokenDragon 算力小龙", "TokenDragon"))
        }
        #if DEBUG
        if CommandLine.arguments.contains("--preview") {
            model.loadDemo()
            preview()
            return
        }
        #endif
        let visibleHeight = NSScreen.main?.visibleFrame.height ?? 800
        let height = min(606, max(556, visibleHeight - 30))
        panel.behavior = .transient
        panel.delegate = self
        panel.contentViewController = NSHostingController(rootView: DragonPanel(model: model, height: height))
        panel.contentSize = NSSize(width: 360, height: height)
        model.requestSetup = { [weak self] in
            guard let self, !self.panel.isShown else { return }
            self.show()
        }
        model.onLanguageChange = { [weak self] in
            self?.updateButton(now: Date())
        }
        NotificationCenter.default.addObserver(self, selector: #selector(localeChanged),
                                              name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        model.notice = { [weak self] alert in
            guard let self else { return }
            let l = self.model.language
            self.banners.enqueue(Banner(title: l.title(alert), detail: l.detail(alert), stage: self.model.stage,
                                        pose: alert.kind.pose, animated: self.model.motion))
        }
        model.evolved = { [weak self] stage in
            guard let self else { return }
            let l = self.model.language
            self.banners.enqueue(Banner(title: l("进化成功", "Evolution complete"),
                                        detail: l("第 \(stage + 1) 阶", "Stage \(stage + 1)") + " · " + l.names[stage],
                                        stage: stage, pose: .evolving, animated: self.model.motion))
        }
        model.pickingFile = { [weak self] picking in
            self?.panel.behavior = picking ? .applicationDefined : .transient
        }
        model.dismissNotices = { [weak self] in self?.banners.clear() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        model.syncLoginState()
        model.start()
        startClock()
        if model.showWelcome {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, !self.panel.isShown, self.model.showWelcome else { return }
                self.show()
            }
        }
    }

    private func startClock() {
        timer?.invalidate()
        let pulse = Timer(timeInterval: 0.5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        pulse.tolerance = 0.12
        RunLoop.main.add(pulse, forMode: .common)
        timer = pulse
        tick()
    }

    @objc private func localeChanged() { model.updateLanguage() }
    @objc private func sleep() { timer?.invalidate(); timer = nil }
    @objc private func wake() {
        model.refresh(force: true)
        startClock()
    }

    @objc private func tick() {
        let now = Date()
        frame = (frame + 1) % 32
        if frame % 2 == 1 { model.tick(now: now) }
        updateButton(now: now)
    }

    private func updateButton(now: Date) {
        guard let button = item.button else { return }
        let animated = model.motion && !model.paused && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let index = animated ? frame : 0
        let signature = "\(model.stage)-\(model.pose.rawValue)-\(index)"
        if signature != lastImage {
            button.image = DragonArt.menuIcon(stage: model.stage, pose: model.pose, frame: index)
            lastImage = signature
        }
        let label = model.paused ? " Ⅱ" : (model.lowestRemaining(at: now).map { " \($0)%" } ?? " —")
        if button.title != label { button.title = label }
        let tip = model.menuTip(now: now)
        if button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
    }

    @objc private func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            panel.performClose(nil)
            let menu = NSMenu()
            let l = model.language
            let actions: [(String, Selector)] = [
                (model.paused ? l("恢复监测", "Resume monitoring") : l("暂停监测", "Pause monitoring"), #selector(pause)),
                (l("打开设置", "Settings"), #selector(settings)),
                (l("退出 TokenDragon", "Quit TokenDragon"), #selector(quit))
            ]
            for (text, selector) in actions { menu.addItem(withTitle: text, action: selector, keyEquivalent: "").target = self }
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if panel.isShown {
            panel.performClose(nil)
        } else { show() }
    }

    @objc private func pause() { model.setPaused(!model.paused); tick() }
    @objc private func settings() { model.page = .settings; show() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func show() {
        guard let button = item.button else { return }
        model.syncLoginState()
        model.panelVisible = true
        model.refresh()
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
        model.showIntroIfNeeded()
    }

    func popoverDidClose(_ notification: Notification) {
        model.panelVisible = false
        model.skipIntro()
        model.page = .home
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !panel.isShown { show() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        model.shutdown()
        NSStatusBar.system.removeStatusItem(item)
    }

    #if DEBUG
    private func preview() {
        Task {
            do {
                let dir = URL(fileURLWithPath: ".build/preview", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                for language in [Language.zh, .en] {
                    for scene in ["home", "gallery", "stats", "settings", "setup", "hint"] {
                        model.loadDemo(language: language, setup: scene == "setup")
                        model.page = SectionPage.allCases.first { String(describing: $0) == scene } ?? .home
                        for mode in [ColorScheme.light, ColorScheme.dark] {
                            let hints = HintSelection()
                            if scene == "hint", let day = model.totals.last30.last {
                                hints.update(day.day, visible: true)
                            }
                            let view = DragonPanel(model: model, hints: hints).environment(\.colorScheme, mode)
                            let host = NSHostingView(rootView: view)
                            host.frame = NSRect(x: 0, y: 0, width: 360, height: 606)
                            host.appearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
                            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                            window.contentView = host
                            window.appearance = host.appearance
                            window.displayIfNeeded()
                            host.layoutSubtreeIfNeeded()
                            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
                            host.cacheDisplay(in: host.bounds, to: rep)
                            guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                            let prefix = language == .zh ? "" : "en-"
                            try data.write(to: dir.appendingPathComponent("\(prefix)\(scene)-\(mode).png"))
                        }
                    }
                }
            } catch { print("Preview failed: \(error)") }
            NSApp.terminate(nil)
        }
    }
    #endif
}

struct Banner: View {
    let title: String
    let detail: String
    let stage: Int
    let pose: DragonPose
    let animated: Bool
    var tint: Color {
        switch pose {
        case .resting: return .yellow
        case .charging: return .mint
        case .tired: return .orange
        default: return Color(rgb: 0xffd775)
        }
    }

    var body: some View {
        HStack(spacing: 11) {
            DragonSprite(stage: stage, pose: pose, animated: animated).frame(width: 66, height: 63)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(tint)
                Text(detail).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
            }
            Spacer()
        }
        .padding(.horizontal, 13).frame(width: 296, height: 85)
        .background(LinearGradient(colors: [Color(rgb: 0x191830),
                      pose == .restored || pose == .evolving ? Color(rgb: 0x6838a1) : Color(rgb: 0x323355)],
                    startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(tint.opacity(0.7)))
    }
}

@MainActor
final class BannerQueue {
    private var pending = [Banner]()
    private var window: NSPanel?
    private var hideTask: Task<Void, Never>?
    func enqueue(_ banner: Banner) { pending.append(banner); next() }
    func clear() {
        hideTask?.cancel()
        pending.removeAll()
        window?.orderOut(nil)
        window = nil
    }
    private func next() {
        guard window == nil, !pending.isEmpty, let screen = NSScreen.main else { return }
        let banner = pending.removeFirst()
        let bounds = screen.visibleFrame
        let rect = NSRect(x: bounds.maxX - 312, y: bounds.maxY - 103, width: 296, height: 85)
        let panel = NSPanel(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: banner)
        window = panel
        panel.orderFrontRegardless()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.window?.orderOut(nil)
            self.window = nil
            self.next()
        }
    }
}
