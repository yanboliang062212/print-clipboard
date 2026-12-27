# PrintClipboard — 一键打印剪贴板

在 macOS 上，复制任何**文字、图片或文件**（Word / PPT / Excel / PDF / TXT 等）后，按下 **⌃⌥⌘P（Control + Option + Command + P）**，内容就会自动发送到默认打印机打印。

无需安装任何第三方软件，基于 macOS 原生 Services 机制实现。

## 功能

- **全局快捷键** ⌃⌥⌘P，在任意 App 中复制后一键打印
- **文件一键打印**：在 Finder 中复制文件（可多选）后按快捷键，按格式自动转换打印：PDF/图片直印，Word/HTML/RTF/TXT/Markdown/CSV/代码等走排版引擎，PPT/Excel 经 Keynote/Numbers 原生导出 PDF（无授权或失败时自动降级为按页提取文字打印）
- **内置排版工具**：按快捷键弹出排版设置窗口，可调字号、行距、段间距、页边距、对齐方式、纸张；支持首行缩进 2 字符、页码、首行自动作标题（加粗居中放大）
- **保留原文格式**：剪贴板含富文本（RTF，如从网页、备忘录、Word 复制）时保留加粗、斜体、颜色等格式；字号统一为设置值（避免网页小字打印出来过小），段落套用排版设置
- **真实页边距**：PDF 页面即整张纸（A4 / Letter），边距画在页面内，打印不会贴边或被裁切；打印命令附加 fit-to-page 双重保险
- **图片优先**：剪贴板里有图片（截图、复制的照片等）时直接按图片打印，自动适配纸张
- **中文友好**：纯文字使用苹方（PingFang SC）字体转成 A4 排版的 PDF 再打印，长文自动分页
- **菜单栏入口**：菜单栏打印机图标 → 打印剪贴板 / 排版设置 / 退出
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
5. App 首次启动时通过 `SMAppService` 自注册为**登录项**（系统设置 → 通用 → 登录项与扩展 可见），重启后自动常驻，快捷键不会掉线

> 首次按下快捷键时，如果 macOS 弹出「访问剪贴板」或「通知」的授权提示，请点允许。

## 使用

1. 在任意应用中复制文字或图片（⌘C），或在 Finder 中选中文件复制（⌘C，可多选）
2. 按 **⌃⌥⌘P**，弹出「打印排版设置」窗口
3. 按需调整排版选项，点「打印」（回车快捷确认）
4. 收到「已发送到默认打印机」通知，到打印机取件即可

> 勾选「以后按快捷键直接打印，不再弹出此窗口」后，快捷键将按保存的设置直接打印，恢复一键体验。
> 想改设置时，点菜单栏的打印机图标 →「排版设置…」即可重新打开窗口。

### 打印剪贴板文件

在 Finder 里复制文件后按快捷键，脚本按扩展名自动选择打印路径（优先级：文件 > 图片 > 文字）：

| 格式 | 打印路径 |
| --- | --- |
| PDF / PS / EPS | 直接打印 |
| PNG / JPG / TIFF / GIF / BMP | 直接打印，自动适配纸张 |
| HEIC / HEIF / WebP / AVIF | sips 转 PNG 后打印 |
| TXT / MD / CSV / TSV / JSON / XML / YAML / 日志 / 常见代码文件 | 读入内容走排版引擎（套用全部排版设置） |
| HTML / HTM | textutil 转 RTF 后走排版引擎（自动补 UTF-8 声明防乱码） |
| RTF / RTFD | 走排版引擎富文本路径 |
| DOC / DOCX | 系统内置 NSAttributedString 解析转 RTF 后走排版引擎（无需安装 Office） |
| PPT / PPTX | Keynote 原生导出 PDF → 打印；失败则 LibreOffice（若安装）→ 再失败按幻灯片提取文字打印 |
| XLS / XLSX | Numbers 原生导出 PDF → 打印；失败则 LibreOffice（若安装）→ 再失败按工作表提取表格文字打印 |
| Keynote / Numbers | 对应 iWork 应用原生导出 PDF → 打印 |
| Pages | 需安装 LibreOffice 转换；否则提示不支持 |
| 其他 | 尝试直接交给 CUPS 打印，失败则通知提示 |

多文件会逐个打印，通知汇总成功数量与失败清单。

> **授权提示**：首次打印 PPT/Excel 时 macOS 会询问「是否允许 PrintClipboard 控制 Keynote/Numbers」，点允许才能走原生导出（保留版式与图表）；点拒绝则自动降级为文字提取打印，功能不中断。
> **保真度说明**：Word 走系统内置解析，保留文字、加粗、字号、段落；复杂表格/嵌入图片会简化。需要完全保真时建议用 WPS/Office 打开后打印，或安装 LibreOffice 后由本工具自动转换。

### 排版选项

| 选项 | 可选值 | 默认 |
| --- | --- | --- |
| 字号 | 10 / 11 / 12 / 14 / 16 / 18 / 20 / 24 pt | 12 pt |
| 行距 | 1.0 / 1.25 / 1.5 / 1.75 / 2 倍 | 1.5 倍 |
| 段间距 | 无 / 4 / 8 / 12 / 16 pt | 8 pt |
| 页边距 | 窄 24 / 标准 48 / 宽 72 pt | 标准 |
| 对齐 | 两端对齐 / 左对齐 / 居中 | 两端对齐 |
| 纸张 | A4 / Letter | A4 |
| 首行缩进 2 字符 | 开 / 关 | 关 |
| 显示页码 | 开 / 关 | 开 |
| 首行作为标题 | 开 / 关（加粗、居中、1.5 倍字号） | 关 |
| 保留原文格式 | 开 / 关（保留加粗/斜体/颜色，字号统一为设置值） | 开 |

设置自动保存，下次打开窗口时恢复。

## 工作原理

```
⌃⌥⌘P → macOS Services 通道 → PrintClipboard.app
        → print_clipboard.zsh
            ├─ 剪贴板含文件 URL → 按扩展名分发（直印 / 转 PDF / 排版引擎）→ lp
            ├─ 剪贴板含图片 → 导出 PNG/TIFF → lp 打印
            └─ 剪贴板为文字 → AppleScriptObjC 分页排版 → PDF → lp 打印
```

- 服务 App 是一个约 30 行的 Swift 程序，通过 `NSApp.servicesProvider` 注册服务入口
- 文字排版用 `NSLayoutManager` 按纸张内容区逐页切分，`NSTextView` 以整张纸尺寸渲染 PDF（边距内嵌）后合并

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
1. 确认 App 在运行：菜单栏应有打印机图标；没有的话到「系统设置 → 通用 → 登录项与扩展」确认「打印剪贴板内容」已允许，或手动打开 `~/Library/Services/PrintClipboard.app`
2. 到「系统设置 → 键盘 → 键盘快捷键 → 服务」，确认「打印剪贴板内容」已勾选且快捷键为 ⌃⌥⌘P
3. 仍无效时重新运行 `python3 install.py`（会刷新系统服务注册）

**提示没有默认打印机？**
先在「系统设置 → 打印机与扫描仪」中添加打印机并设为默认。

**打印中文乱码？**
不会出现——文字走 PDF 渲染路径，使用系统苹方字体。若仍异常，请确认系统语言包完整。

**打印 PPT/Excel 时弹出「控制 Keynote/Numbers」授权？**
点允许即可走原生导出（版式最完整）。拒绝也不影响使用：自动降级为按幻灯片/工作表提取文字排版打印。

**Word 打印出来表格/图片没了？**
系统内置解析只保留文字与基本格式。要完全保真：安装 LibreOffice（本工具会自动优先用它转换），或用 WPS/Office 打开后打印。

## 文件结构

| 文件 | 说明 |
| --- | --- |
| `main.swift` | 服务 App 源码（Cocoa：服务入口、排版设置窗口、菜单栏图标） |
| `print_clipboard.zsh` | 打印主脚本（图片导出 / 按设置排版转 PDF / 调用 lp） |
| `text2pdf.applescript` | 文字转 PDF 的独立副本，便于单独调试 |
| `install.py` | 编译 + 安装 + 注册快捷键 |
| `uninstall.zsh` | 一键卸载 |

## License

MIT