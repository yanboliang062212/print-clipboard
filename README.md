# PrintClipboard — 一键打印剪贴板

在 macOS 上，复制任何**文字或图片**后，按下 **⌃⌥⌘P（Control + Option + Command + P）**，内容就会自动发送到默认打印机打印。

无需安装任何第三方软件，基于 macOS 原生 Services 机制实现。

## 功能

- **全局快捷键** ⌃⌥⌘P，在任意 App 中复制后一键打印
- **图片优先**：剪贴板里有图片（截图、复制的照片等）时直接按图片打印，自动适配纸张
- **中文友好**：文字使用苹方（PingFang SC）字体转成 A4 排版的 PDF 再打印，长文自动分页
- **结果通知**：打印成功、剪贴板为空、未配置打印机时都会弹出系统通知
- 也可以从菜单栏「服务」菜单中手动点击「打印剪贴板内容」触发

## 系统要求

- macOS 12 及以上（已在 macOS 27 实测）
- Xcode Command Line Tools（提供 `swiftc` 编译器，`xcode-select --install` 安装）
- Python 3（系统自带或自行安装）
- 已在「系统设置 → 打印机与扫描仪」中配置默认打印机

## 安装

```bash
git clone https://github.com/yanboliang062212/print-clipboard.git
cd print-clipboard
python3 install.py
```

`install.py` 会自动完成：

1. 用 `swiftc` 编译一个原生 Cocoa 服务小程序
2. 安装到 `~/Library/Services/PrintClipboard.app`（无 Dock 图标，后台常驻）
3. 声明服务「打印剪贴板内容」并注册快捷键 ⌃⌥⌘P
4. ad-hoc 签名并刷新系统服务注册（pbs / LaunchServices）

> 首次按下快捷键时，如果 macOS 弹出「访问剪贴板」或「通知」的授权提示，请点允许。

## 使用

1. 在任意应用中复制文字或图片（⌘C）
2. 按 **⌃⌥⌘P**
3. 收到「已发送到默认打印机」通知，到打印机取件即可

## 工作原理

```
⌃⌥⌘P → macOS Services 通道 → PrintClipboard.app
        → print_clipboard.zsh
            ├─ 剪贴板含图片 → 导出 PNG/TIFF → lp 打印
            └─ 剪贴板为文字 → AppleScriptObjC 分页排版 → PDF → lp 打印
```

- 服务 App 是一个约 30 行的 Swift 程序，通过 `NSApp.servicesProvider` 注册服务入口
- 文字排版用 `NSLayoutManager` 按 A4 内容区（499×746 pt）逐页切分，`NSTextView` 渲染为 PDF 后合并

## 自定义

- **字体 / 字号 / 页面尺寸**：编辑 `print_clipboard.zsh` 中内嵌 AppleScript 的 `PingFang SC`、`12.0`、`pageW`、`pageH`，然后重新运行 `python3 install.py`
- **快捷键**：修改 `install.py` 中 `NSKeyEquivalent` 的值（`^`=Control、`~`=Option、`@`=Command、`$`=Shift），重新安装；或到「系统设置 → 键盘 → 键盘快捷键 → 服务」中直接改

## 卸载

```bash
zsh uninstall.zsh
```

会删除服务 App、清除快捷键配置并刷新服务注册。

## 常见问题

**按快捷键没反应？**
到「系统设置 → 键盘 → 键盘快捷键 → 服务」，确认「打印剪贴板内容」已勾选且快捷键为 ⌃⌥⌘P；必要时注销再登录一次。

**提示没有默认打印机？**
先在「系统设置 → 打印机与扫描仪」中添加打印机并设为默认。

**打印中文乱码？**
不会出现——文字走 PDF 渲染路径，使用系统苹方字体。若仍异常，请确认系统语言包完整。

## 文件结构

| 文件 | 说明 |
| --- | --- |
| `main.swift` | 服务 App 源码（Cocoa，注册服务入口并调用打印脚本） |
| `print_clipboard.zsh` | 打印主脚本（图片导出 / 文字转 PDF / 调用 lp） |
| `text2pdf.applescript` | 文字转 PDF 的独立副本，便于单独调试 |
| `install.py` | 编译 + 安装 + 注册快捷键 |
| `uninstall.zsh` | 一键卸载 |

## License

MIT