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
let lineMults: [Double] = [1.0, 1.15, 1.25, 1.5, 1.75, 2.0]
let lineTitles: [String] = ["单倍 (1.0)", "1.15 倍", "1.25 倍", "1.5 倍", "1.75 倍", "2 倍"]
let paraSpacings: [Int] = [0, 4, 8, 12, 16, 24]
// 间距三档快捷预设：(行距倍数, 段间距 pt)
let spacingPresets: [(Double, Int)] = [(1.15, 4), (1.5, 8), (2.0, 24)]
let spacingPresetTitles: [String] = ["小（紧凑）", "中（标准）", "大（疏朗）", "自定义"]
// 留白（页边距）预设；最后一项「自定义」不在这张表里
let margins: [Int] = [18, 24, 36, 48, 60, 72, 96]
let marginTitles: [String] = ["极窄 (18 pt)", "窄 (24 pt)", "偏窄 (36 pt)", "标准 (48 pt)",
                             "偏宽 (60 pt)", "宽 (72 pt)", "很宽 (96 pt)", "自定义…"]
let marginCustomIndex = margins.count
let marginMin = 10
let marginMax = 200
let aligns: [String] = ["justify", "left", "center"]
let papers: [String] = ["a4", "letter"]
let aiStyles: [String] = ["layout", "format", "polish", "minutes", "typo"]
let aiStyleTitles: [String] = ["仅调整格式（不改动任何文字）", "整理排版（加小标题/分段）", "精修润色（语句更通顺）", "会议纪要", "仅纠错与标点"]

func defaultSettings() -> [String: Any] {
    return ["fontSize": 12, "lineMult": 1.5, "paraSpacing": 8, "margin": 48,
            "align": "justify", "indent": false, "pageNum": true,
            "title": false, "paper": "a4", "rich": true,
            "ai": false, "aiModel": "gpt-oss:20b", "aiStyle": "format"]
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

// 找不到完全匹配时下拉框取最接近的一档
func nearestIndex(_ values: [Double], _ v: Double) -> Int {
    var best = 0
    var bestDelta = Double.greatestFiniteMagnitude
    for (i, x) in values.enumerated() {
        let d = abs(x - v)
        if d < bestDelta { bestDelta = d; best = i }
    }
    return best
}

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
    private var spacingPopup: NSPopUpButton!
    private var linePopup: NSPopUpButton!
    private var paraPopup: NSPopUpButton!
    private var marginPopup: NSPopUpButton!
    private var marginField: NSTextField!
    private var alignPopup: NSPopUpButton!
    private var paperPopup: NSPopUpButton!
    private var indentCheck: NSButton!
    private var pageNumCheck: NSButton!
    private var titleCheck: NSButton!
    private var richCheck: NSButton!
    private var directCheck: NSButton!
    private var aiCheck: NSButton!
    private var aiModelPopup: NSPopUpButton!
    private var aiStylePopup: NSPopUpButton!
    private var aiStatusLabel: NSTextField!

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 604),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "打印排版设置"
        window.center()
        self.init(window: window)
        buildUI()
    }

    private func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    private func popup(_ titles: [String], width: CGFloat = 180) -> NSPopUpButton {
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        p.addItems(withTitles: titles)
        p.translatesAutoresizingMaskIntoConstraints = false
        p.widthAnchor.constraint(equalToConstant: width).isActive = true
        return p
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        fontSizePopup = popup(fontSizes.map { "\($0) pt" })
        spacingPopup = popup(spacingPresetTitles, width: 180)
        linePopup = popup(lineTitles)
        paraPopup = popup(paraSpacings.map { $0 == 0 ? "无" : "\($0) pt" })
        marginPopup = popup(marginTitles)

        spacingPopup.target = self
        spacingPopup.action = #selector(spacingPresetChanged)
        linePopup.target = self
        linePopup.action = #selector(spacingManualChanged)
        paraPopup.target = self
        paraPopup.action = #selector(spacingManualChanged)
        marginPopup.target = self
        marginPopup.action = #selector(marginChanged)

        marginField = NSTextField()
        marginField.translatesAutoresizingMaskIntoConstraints = false
        marginField.widthAnchor.constraint(equalToConstant: 64).isActive = true
        marginField.alignment = .right
        marginField.stringValue = "48"
        marginField.toolTip = "自定义留白，范围 \(marginMin)–\(marginMax) pt（1 pt ≈ 0.35 毫米）"

        alignPopup = popup(["两端对齐", "左对齐", "居中"])
        paperPopup = popup(["A4", "Letter"])
        aiModelPopup = popup(["gpt-oss:20b", "qwen3-vl:8b"])
        aiStylePopup = popup(aiStyleTitles, width: 240)

        indentCheck = NSButton(checkboxWithTitle: "首行缩进 2 字符", target: nil, action: nil)
        pageNumCheck = NSButton(checkboxWithTitle: "显示页码", target: nil, action: nil)
        titleCheck = NSButton(checkboxWithTitle: "首行作为标题（加粗居中放大）", target: nil, action: nil)
        richCheck = NSButton(checkboxWithTitle: "保留原文格式（剪贴板含富文本时）", target: nil, action: nil)
        directCheck = NSButton(checkboxWithTitle: "以后按快捷键直接打印，不再弹出此窗口", target: nil, action: nil)
        aiCheck = NSButton(checkboxWithTitle: "AI 先整理文本再打印（本地 Ollama，离线不外传）",
                           target: self, action: #selector(aiToggled))
        aiStatusLabel = label("正在检测 Ollama…")
        aiStatusLabel.font = NSFont.systemFont(ofSize: 11)
        aiStatusLabel.textColor = .secondaryLabelColor
        aiStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        let rows: [[NSView]] = [
            [label("字号"), fontSizePopup],
            [label("间距"), spacingPopup],
            [label("行距"), linePopup],
            [label("段间距"), paraPopup],
            [label("留白"), marginPopup, marginField],
            [label("对齐"), alignPopup],
            [label("纸张"), paperPopup],
            [label("AI 模型"), aiModelPopup],
            [label("AI 风格"), aiStylePopup],
        ]
        let grid = NSGridView(views: rows)
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.setContentHuggingPriority(.required, for: .vertical)

        let checks = NSStackView(views: [aiCheck, aiStatusLabel, indentCheck, pageNumCheck, titleCheck, richCheck])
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

        let hint = label("间距可选小/中/大，也可单独调行距与段间距；留白可选预设或自定义 pt（10–200）。设置自动保存；勾选「以后直接打印」后快捷键不再弹窗。AI 整理约需 10–60 秒，失败则按原文打印；选「仅调整格式」时若 AI 改动了任何文字或标点，会自动按原文打印。")
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 5
        hint.lineBreakMode = .byWordWrapping
        hint.cell?.wraps = true
        hint.preferredMaxLayoutWidth = 400
        hint.widthAnchor.constraint(equalToConstant: 400).isActive = true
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
        linePopup.selectItem(at: nearestIndex(lineMults, doubleValue(s["lineMult"], 1.5)))
        paraPopup.selectItem(at: max(0, paraSpacings.firstIndex(of: intValue(s["paraSpacing"], 8)) ?? 2))
        let savedMargin = min(marginMax, max(marginMin, intValue(s["margin"], 48)))
        if let idx = margins.firstIndex(of: savedMargin) {
            marginPopup.selectItem(at: idx)
        } else {
            marginPopup.selectItem(at: marginCustomIndex)
        }
        marginField.stringValue = "\(savedMargin)"
        marginField.isEnabled = marginPopup.indexOfSelectedItem == marginCustomIndex
        syncSpacingPreset()
        alignPopup.selectItem(at: max(0, aligns.firstIndex(of: stringValue(s["align"], "justify")) ?? 0))
        paperPopup.selectItem(at: max(0, papers.firstIndex(of: stringValue(s["paper"], "a4")) ?? 0))
        indentCheck.state = boolValue(s["indent"], false) ? .on : .off
        pageNumCheck.state = boolValue(s["pageNum"], true) ? .on : .off
        titleCheck.state = boolValue(s["title"], false) ? .on : .off
        richCheck.state = boolValue(s["rich"], true) ? .on : .off
        directCheck.state = UserDefaults.standard.bool(forKey: kDirectKey) ? .on : .off
        aiCheck.state = boolValue(s["ai"], false) ? .on : .off
        let savedModel = stringValue(s["aiModel"], "gpt-oss:20b")
        if !aiModelPopup.itemTitles.contains(savedModel) { aiModelPopup.addItem(withTitle: savedModel) }
        aiModelPopup.selectItem(withTitle: savedModel)
        aiStylePopup.selectItem(at: max(0, aiStyles.firstIndex(of: stringValue(s["aiStyle"], "format")) ?? 0))
        aiToggled()
        fetchOllamaModels()
    }

    @objc private func aiToggled() {
        let on = aiCheck.state == .on
        aiModelPopup.isEnabled = on
        aiStylePopup.isEnabled = on
    }

    private func setAIStatus(_ text: String, ok: Bool) {
        aiStatusLabel.stringValue = text
        aiStatusLabel.textColor = ok ? .secondaryLabelColor : .systemOrange
    }

    // 读取本机 Ollama 已安装模型列表（127.0.0.1:11434）
    private func fetchOllamaModels() {
        guard let url = URL(string: "http://127.0.0.1:11434/api/tags") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = [:]
        let session = URLSession(configuration: cfg)
        session.dataTask(with: req) { [weak self] data, _, err in
            var names: [String] = []
            if err == nil, let data = data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let models = obj["models"] as? [[String: Any]] {
                names = models.compactMap { $0["name"] as? String }
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if names.isEmpty {
                    self.setAIStatus("未检测到 Ollama 服务（请先启动 Ollama）", ok: false)
                } else {
                    self.applyModels(names)
                }
            }
        }.resume()
    }

    private func applyModels(_ names: [String]) {
        let saved = aiModelPopup.titleOfSelectedItem ?? "gpt-oss:20b"
        var list = names
        if !list.contains(saved) { list.insert(saved, at: 0) }
        aiModelPopup.removeAllItems()
        aiModelPopup.addItems(withTitles: list)
        aiModelPopup.selectItem(withTitle: saved)
        setAIStatus("已连接 Ollama · \(names.count) 个模型可用", ok: true)
    }

    // 「间距」选小/中/大 → 同时设定行距与段间距
    @objc private func spacingPresetChanged() {
        let i = spacingPopup.indexOfSelectedItem
        guard i >= 0, i < spacingPresets.count else { return }
        let (lm, ps) = spacingPresets[i]
        linePopup.selectItem(at: nearestIndex(lineMults, lm))
        if let idx = paraSpacings.firstIndex(of: ps) { paraPopup.selectItem(at: idx) }
    }

    // 手动改行距/段间距 → 「间距」自动回到「自定义」或匹配的档位
    @objc private func spacingManualChanged() {
        syncSpacingPreset()
    }

    private func syncSpacingPreset() {
        guard linePopup.indexOfSelectedItem >= 0, paraPopup.indexOfSelectedItem >= 0 else { return }
        let lm = lineMults[min(linePopup.indexOfSelectedItem, lineMults.count - 1)]
        let ps = paraSpacings[min(paraPopup.indexOfSelectedItem, paraSpacings.count - 1)]
        if let i = spacingPresets.firstIndex(where: { abs($0.0 - lm) < 0.001 && $0.1 == ps }) {
            spacingPopup.selectItem(at: i)
        } else {
            spacingPopup.selectItem(at: spacingPresetTitles.count - 1)
        }
    }

    @objc private func marginChanged() {
        marginField.isEnabled = marginPopup.indexOfSelectedItem == marginCustomIndex
        if marginPopup.indexOfSelectedItem != marginCustomIndex {
            marginField.stringValue = "\(margins[marginPopup.indexOfSelectedItem])"
        } else {
            window?.makeFirstResponder(marginField)
        }
    }

    private func currentMargin() -> Int {
        if marginPopup.indexOfSelectedItem != marginCustomIndex {
            return margins[max(0, min(marginPopup.indexOfSelectedItem, margins.count - 1))]
        }
        let raw = marginField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let v = Int(raw) ?? 48
        return min(marginMax, max(marginMin, v))
    }

    private func currentSettings() -> [String: Any] {
        return [
            "fontSize": fontSizes[max(0, min(fontSizePopup.indexOfSelectedItem, fontSizes.count - 1))],
            "lineMult": lineMults[max(0, min(linePopup.indexOfSelectedItem, lineMults.count - 1))],
            "paraSpacing": paraSpacings[max(0, min(paraPopup.indexOfSelectedItem, paraSpacings.count - 1))],
            "margin": currentMargin(),
            "align": aligns[alignPopup.indexOfSelectedItem],
            "paper": papers[paperPopup.indexOfSelectedItem],
            "indent": indentCheck.state == .on,
            "pageNum": pageNumCheck.state == .on,
            "title": titleCheck.state == .on,
            "rich": richCheck.state == .on,
            "ai": aiCheck.state == .on,
            "aiModel": aiModelPopup.titleOfSelectedItem ?? "gpt-oss:20b",
            "aiStyle": aiStyles[max(0, aiStylePopup.indexOfSelectedItem)],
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