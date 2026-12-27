import Cocoa
import ServiceManagement

// 登录项自注册（macOS 13+）：保证重启后服务常驻、快捷键不掉线
func registerLoginItem() {
    if #available(macOS 13.0, *) {
        let svc = SMAppService.mainApp
        if svc.status != .enabled {
            try? svc.register()
        }
    }
}

func unregisterLoginItem() {
    if #available(macOS 13.0, *) {
        try? SMAppService.mainApp.unregister()
    }
}

let kSettingsKey = "pc_settings"
let kDirectKey = "pc_direct"

let fontSizes: [Int] = [10, 11, 12, 14, 16, 18, 20, 24]
let lineMults: [Double] = [1.0, 1.25, 1.5, 1.75, 2.0]
let paraSpacings: [Int] = [0, 4, 8, 12, 16]
let margins: [Int] = [24, 48, 72]
let aligns: [String] = ["justify", "left", "center"]
let papers: [String] = ["a4", "letter"]

func defaultSettings() -> [String: Any] {
    return ["fontSize": 12, "lineMult": 1.5, "paraSpacing": 8, "margin": 48,
            "align": "justify", "indent": false, "pageNum": true,
            "title": false, "paper": "a4", "rich": true]
}

func loadSettings() -> [String: Any] {
    var s = defaultSettings()
    if let saved = UserDefaults.standard.dictionary(forKey: kSettingsKey) {
        for (k, v) in saved { s[k] = v }
    }
    return s
}

func intValue(_ v: Any?, _ def: Int) -> Int { (v as? NSNumber)?.intValue ?? def }
func doubleValue(_ v: Any?, _ def: Double) -> Double { (v as? NSNumber)?.doubleValue ?? def }
func boolValue(_ v: Any?, _ def: Bool) -> Bool { (v as? NSNumber)?.boolValue ?? def }
func stringValue(_ v: Any?, _ def: String) -> String { (v as? String) ?? def }

func runPrintScript(_ settings: [String: Any]) {
    guard let script = Bundle.main.path(forResource: "print_clipboard", ofType: "zsh") else { return }
    let jsonPath = NSTemporaryDirectory() + "pc_settings_current.json"
    if let data = try? JSONSerialization.data(withJSONObject: settings, options: []) {
        try? data.write(to: URL(fileURLWithPath: jsonPath))
    }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
    proc.arguments = [script, jsonPath]
    proc.standardOutput = FileHandle.nullDevice
    proc.standardError = FileHandle.nullDevice
    try? proc.run()
}

final class SettingsWindowController: NSWindowController {
    private var fontSizePopup: NSPopUpButton!
    private var linePopup: NSPopUpButton!
    private var paraPopup: NSPopUpButton!
    private var marginPopup: NSPopUpButton!
    private var alignPopup: NSPopUpButton!
    private var paperPopup: NSPopUpButton!
    private var indentCheck: NSButton!
    private var pageNumCheck: NSButton!
    private var titleCheck: NSButton!
    private var richCheck: NSButton!
    private var directCheck: NSButton!

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 460),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "打印排版设置"
        window.center()
        self.init(window: window)
        buildUI()
    }

    private func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    private func popup(_ titles: [String]) -> NSPopUpButton {
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        p.addItems(withTitles: titles)
        p.translatesAutoresizingMaskIntoConstraints = false
        p.widthAnchor.constraint(equalToConstant: 180).isActive = true
        return p
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        fontSizePopup = popup(fontSizes.map { "\($0) pt" })
        linePopup = popup(["单倍 (1.0)", "1.25 倍", "1.5 倍", "1.75 倍", "2 倍"])
        paraPopup = popup(paraSpacings.map { $0 == 0 ? "无" : "\($0) pt" })
        marginPopup = popup(["窄 (24 pt)", "标准 (48 pt)", "宽 (72 pt)"])
        alignPopup = popup(["两端对齐", "左对齐", "居中"])
        paperPopup = popup(["A4", "Letter"])

        indentCheck = NSButton(checkboxWithTitle: "首行缩进 2 字符", target: nil, action: nil)
        pageNumCheck = NSButton(checkboxWithTitle: "显示页码", target: nil, action: nil)
        titleCheck = NSButton(checkboxWithTitle: "首行作为标题（加粗居中放大）", target: nil, action: nil)
        richCheck = NSButton(checkboxWithTitle: "保留原文格式（剪贴板含富文本时）", target: nil, action: nil)
        directCheck = NSButton(checkboxWithTitle: "以后按快捷键直接打印，不再弹出此窗口", target: nil, action: nil)

        let rows: [[NSView]] = [
            [label("字号"), fontSizePopup],
            [label("行距"), linePopup],
            [label("段间距"), paraPopup],
            [label("页边距"), marginPopup],
            [label("对齐"), alignPopup],
            [label("纸张"), paperPopup],
        ]
        let grid = NSGridView(views: rows)
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.setContentHuggingPriority(.required, for: .vertical)

        let checks = NSStackView(views: [indentCheck, pageNumCheck, titleCheck, richCheck])
        checks.orientation = .vertical
        checks.alignment = .leading
        checks.spacing = 8
        checks.translatesAutoresizingMaskIntoConstraints = false

        let printBtn = NSButton(title: "打印", target: self, action: #selector(doPrint))
        printBtn.bezelStyle = .rounded
        printBtn.keyEquivalent = "\r"
        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(doCancel))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [cancelBtn, printBtn])
        buttons.orientation = .horizontal
        buttons.spacing = 12
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let hint = label("设置会自动保存；勾选最后一项后，快捷键将按当前设置直接打印。")
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 2
        hint.preferredMaxLayoutWidth = 370
        hint.translatesAutoresizingMaskIntoConstraints = false

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .vertical)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        spacer.heightAnchor.constraint(greaterThanOrEqualToConstant: 0).isActive = true

        for v in [checks as NSView, directCheck as NSView, hint as NSView, buttons as NSView] {
            v.setContentHuggingPriority(.required, for: .vertical)
        }

        let stack = NSStackView(views: [grid, checks, directCheck, hint, spacer, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.distribution = .fill
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    func populate() {
        let s = loadSettings()
        fontSizePopup.selectItem(at: max(0, fontSizes.firstIndex(of: intValue(s["fontSize"], 12)) ?? 2))
        linePopup.selectItem(at: max(0, lineMults.firstIndex(of: doubleValue(s["lineMult"], 1.5)) ?? 2))
        paraPopup.selectItem(at: max(0, paraSpacings.firstIndex(of: intValue(s["paraSpacing"], 8)) ?? 2))
        marginPopup.selectItem(at: max(0, margins.firstIndex(of: intValue(s["margin"], 48)) ?? 1))
        alignPopup.selectItem(at: max(0, aligns.firstIndex(of: stringValue(s["align"], "justify")) ?? 0))
        paperPopup.selectItem(at: max(0, papers.firstIndex(of: stringValue(s["paper"], "a4")) ?? 0))
        indentCheck.state = boolValue(s["indent"], false) ? .on : .off
        pageNumCheck.state = boolValue(s["pageNum"], true) ? .on : .off
        titleCheck.state = boolValue(s["title"], false) ? .on : .off
        richCheck.state = boolValue(s["rich"], true) ? .on : .off
        directCheck.state = UserDefaults.standard.bool(forKey: kDirectKey) ? .on : .off
    }

    private func currentSettings() -> [String: Any] {
        return [
            "fontSize": fontSizes[fontSizePopup.indexOfSelectedItem],
            "lineMult": lineMults[linePopup.indexOfSelectedItem],
            "paraSpacing": paraSpacings[paraPopup.indexOfSelectedItem],
            "margin": margins[marginPopup.indexOfSelectedItem],
            "align": aligns[alignPopup.indexOfSelectedItem],
            "paper": papers[paperPopup.indexOfSelectedItem],
            "indent": indentCheck.state == .on,
            "pageNum": pageNumCheck.state == .on,
            "title": titleCheck.state == .on,
            "rich": richCheck.state == .on,
        ]
    }

    @objc private func doPrint() {
        let s = currentSettings()
        UserDefaults.standard.set(s, forKey: kSettingsKey)
        UserDefaults.standard.set(directCheck.state == .on, forKey: kDirectKey)
        window?.close()
        runPrintScript(s)
    }

    @objc private func doCancel() {
        window?.close()
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWC: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        registerLoginItem()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "printer.fill", accessibilityDescription: "打印剪贴板")
        let menu = NSMenu()
        let printItem = NSMenuItem(title: "打印剪贴板", action: #selector(menuPrint), keyEquivalent: "")
        printItem.target = self
        let settingsItem = NSMenuItem(title: "排版设置…", action: #selector(menuSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(printItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func showSettings() {
        if settingsWC == nil { settingsWC = SettingsWindowController() }
        settingsWC?.populate()
        NSApp.activate(ignoringOtherApps: true)
        settingsWC?.showWindow(nil)
        settingsWC?.window?.makeKeyAndOrderFront(nil)
    }

    private func servicePrint() {
        if UserDefaults.standard.bool(forKey: kDirectKey) {
            runPrintScript(loadSettings())
        } else {
            showSettings()
        }
    }

    @objc private func menuPrint() { servicePrint() }
    @objc private func menuSettings() { showSettings() }

    // 服务入口：NSMessage = printClipboard → printClipboard:userData:error:
    @objc func printClipboard(_ pboard: NSPasteboard, userData: String?,
                              error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        servicePrint()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }
}

// 卸载辅助：--unregister-login 仅注销登录项后退出
if CommandLine.arguments.contains("--unregister-login") {
    unregisterLoginItem()
    exit(0)
}

// 诊断辅助：--login-status 打印登录项注册状态后退出
if CommandLine.arguments.contains("--login-status") {
    if #available(macOS 13.0, *) {
        let s = SMAppService.mainApp.status
        print("login item status: \(s.rawValue) (0=未注册 1=已启用 2=需批准 3=未找到)")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()