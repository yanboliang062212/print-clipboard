#!/bin/zsh
# 卸载「打印剪贴板内容」服务（注销登录项、删除 App、快捷键配置并刷新服务注册）
APP="$HOME/Library/Services/PrintClipboard.app"
"$APP/Contents/MacOS/PrintClipboard" --unregister-login 2>/dev/null
launchctl bootout "gui/$(id -u)/com.workbuddy.printclipboard" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/com.workbuddy.printclipboard.plist"
pkill -f "PrintClipboard.app" 2>/dev/null
rm -rf "$HOME/Library/Services/PrintClipboard.app"
defaults write pbs NSServicesStatus -dict-remove '"(com.workbuddy.printclipboard) - 打印剪贴板内容 - printClipboard"' 2>/dev/null
/System/Library/CoreServices/pbs -flush 2>/dev/null
killall pbs 2>/dev/null
echo "已卸载打印剪贴板服务"