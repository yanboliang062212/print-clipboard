#!/usr/bin/env python3
# 安装脚本：编译并安装「打印剪贴板内容」服务（原生 Swift Cocoa + NSServices）
# 安装位置: ~/Library/Services/PrintClipboard.app
import plistlib
import pathlib
import shutil
import subprocess
import sys

HOME = pathlib.Path.home()
HERE = pathlib.Path(__file__).resolve().parent
APP = HOME / "Library" / "Services" / "PrintClipboard.app"
CONT = APP / "Contents"
BUNDLE_ID = "com.workbuddy.printclipboard"
SERVICE_NAME = "打印剪贴板内容"

def run(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode != 0:
        print("FAILED:", cmd, "\n", r.stdout, r.stderr)
        sys.exit(1)
    return r

# 0. 停掉旧进程、清理旧安装
subprocess.run(["pkill", "-f", "PrintClipboard.app"], capture_output=True)
if APP.exists():
    shutil.rmtree(APP)
(CONT / "MacOS").mkdir(parents=True)
(CONT / "Resources").mkdir(parents=True)

# 1. 编译 Swift
run(["swiftc", "-O", "-o", str(CONT / "MacOS" / "PrintClipboard"),
     str(HERE / "main.swift"), "-framework", "Cocoa", "-framework", "ServiceManagement"])

# 2. 打印脚本
shutil.copy(HERE / "print_clipboard.zsh", CONT / "Resources" / "print_clipboard.zsh")

# 3. Info.plist
info = {
    "CFBundleIdentifier": BUNDLE_ID,
    "CFBundleName": SERVICE_NAME,
    "CFBundleDisplayName": SERVICE_NAME,
    "CFBundleExecutable": "PrintClipboard",
    "CFBundlePackageType": "APPL",
    "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleShortVersionString": "1.0",
    "CFBundleVersion": "1",
    "LSUIElement": True,
    "LSMinimumSystemVersion": "12.0",
    "NSPrincipalClass": "NSApplication",
    "NSServices": [
        {
            "NSMenuItem": {"default": SERVICE_NAME},
            "NSKeyEquivalent": {"default": "^~@p"},
            "NSMessage": "printClipboard",
            "NSPortName": "PrintClipboard",
            "NSRestricted": False,
            "NSRequiredContext": {},
            "NSSendTypes": [],
            "NSReturnTypes": [],
        }
    ],
}
(CONT / "Info.plist").write_bytes(plistlib.dumps(info))
(CONT / "PkgInfo").write_bytes(b"APPL????")

# 4. ad-hoc 签名 + 注册
run(["codesign", "--force", "--deep", "--sign", "-", str(APP)])
run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", "-f", str(APP)])

# 5. 启动一次 App：内部通过 SMAppService 自注册为登录项（重启后自动常驻），
#    并调用 NSUpdateDynamicServices 刷新服务注册
subprocess.run(["open", "-g", str(APP)], capture_output=True)

# 6. 刷新服务注册缓存
import time
time.sleep(2)
subprocess.run(["killall", "pbs"], capture_output=True)

print("installed:", APP)
print("登录项由 App 内 SMAppService 自注册（系统设置 → 通用 → 登录项 可见）")