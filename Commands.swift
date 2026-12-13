import Cocoa
struct CommandItem:Identifiable {
    let id:Int, title:String, key:UInt16, flags:CGEventFlags, finder:Bool
    init(_ i:Int,_ n:String,_ k:UInt16,_ f:CGEventFlags = .maskCommand,_ only:Bool = false) {
        id=i; title=n; key=k; flags=f; finder=only
    }
}
let cs:CGEventFlags = [.maskCommand,.maskShift]
let groups:[(String,[CommandItem])] = [
 ("编辑",[.init(8,"复制",8),.init(9,"粘贴",9),.init(10,"剪切",7),.init(40,"删除（智能）",117,[]),.init(41,"向前删除字符",117,[]),.init(42,"退格",51,[]),.init(43,"全选",0),.init(44,"撤销",6),.init(45,"重做",6,cs),.init(46,"查找",3),.init(47,"保存",1)]),
 ("导航",[.init(11,"后退",33),.init(12,"前进",30),.init(13,"新建标签页",17),.init(14,"切换到下一标签页",48,.maskControl),.init(15,"切换到上一标签页",48,[.maskControl,.maskShift]),.init(16,"重新载入",15)]),
 ("访达",[.init(5,"重命名",36,[],true),.init(21,"上一级文件夹",126,.maskCommand,true),.init(22,"打开所选项目",125,.maskCommand,true),.init(23,"新建文件夹",45,cs,true),.init(24,"快速查看",49,[],true),.init(25,"显示简介",34,.maskCommand,true),.init(26,"前往文件夹",5,cs,true),.init(27,"前往桌面",2,cs,true),.init(28,"前往下载",37,[.maskCommand,.maskAlternate],true),.init(29,"移动已复制的项目到这里",9,[.maskCommand,.maskAlternate],true),.init(30,"移到废纸篓",51,.maskCommand,true)]),
 ("窗口",[.init(34,"退出应用",12),.init(6,"最小化",46),.init(7,"关闭窗口",13),.init(31,"隐藏应用",4),.init(32,"全屏或退出全屏",3,[.maskCommand,.maskControl]),.init(33,"新建窗口",45)])]
let commands = Dictionary(uniqueKeysWithValues:groups.flatMap{$0.1}.map{($0.id,$0)})
func attr(_ el:AXUIElement,_ name:String)->CFTypeRef? {
    var v:CFTypeRef?
    guard AXUIElementCopyAttributeValue(el,name as CFString,&v) == .success else { return nil }
    return v
}
func element(_ el:AXUIElement,_ name:String)->AXUIElement? {
    guard let v = attr(el,name),CFGetTypeID(v)==AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}
func windowAt(_ point:CGPoint)->AXUIElement? {
    var ref:AXUIElement?
    guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),Float(point.x),Float(point.y),&ref) == .success, let ref else { return nil }
    if attr(ref,"AXRole") as? String == "AXWindow" { return ref }
    return element(ref,"AXWindow")
}
var allowKeyFallback:Bool {
    (UserDefaults.standard.object(forKey:"allowKeyFallback") as? Bool) ?? true
}
extension Action {
    func shortcut(_ key:UInt16,_ flags:CGEventFlags,at point:CGPoint?) {
        guard let target = NSWorkspace.shared.frontmostApplication else { return }
        let pid = target.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        let finder = target.bundleIdentifier == "com.apple.finder"
        if commands[mode]?.finder == true && !finder { notice("此动作仅适用于访达"); return }
        let copy = key == 8 && flags == .maskCommand
        let paste = key == 9 && flags == .maskCommand
        if finder && paste, let point, let win = windowAt(point) {
            var owner:pid_t = 0
            AXUIElementGetPid(win,&owner)
            if owner == pid, let focused = element(app,"AXFocusedWindow"),!CFEqual(win,focused) {
                AXUIElementSetAttributeValue(win,kAXMainAttribute as CFString,kCFBooleanTrue)
                AXUIElementPerformAction(win,kAXRaiseAction as CFString)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.12) {
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,let current = element(app,"AXFocusedWindow"),CFEqual(current,win) else { notice("请先点选目标窗口"); return }
                    shortcut(key,flags,at:nil)
                }
                return
            }
        }
        if mode == 40 && browserDeleteKey(bundle:target.bundleIdentifier) != nil {
            // Browser Edit/Delete often affects text fields only. Web grids own
            // selection deletion through keyboard events (including Sheets).
            guard target.isActive else { return }
            postShortcut(browserDeleteKey(bundle:target.bundleIdentifier)!,[],pid)
            return
        }
        if finder && mode == 40 {
            if finderDeletionContext(pid) == true { moveFinderSelectionToTrash(pid); return }
            guard target.isActive else { return }
            postShortcut(key,flags,pid)
            return
        }
        if mode == 7 {
            guard target.isActive,
                  let win = element(app,"AXFocusedWindow") ?? element(app,"AXMainWindow"),
                  let button = element(win,"AXCloseButton"),
                  attr(button,"AXEnabled") as? Bool != false else {
                notice("当前窗口没有可用的关闭按钮"); return
            }
            // Ask the application to close its window normally. It owns save prompts.
            let result = AXUIElementPerformAction(button,kAXPressAction as CFString)
            if result != .success && result != .cannotComplete {
                notice("应用未接受关闭窗口请求")
            }
            return
        }
        let before = copy ? NSPasteboard.general.changeCount : 0
        if let command = nativeMode(mode:mode,key:key,flags:flags,bundle:target.bundleIdentifier) {
            switch pressMenu(app,command,pid:pid,customKey:key,flags:flags) {
            case .uncertain: notice("应用未确认执行结果，未重复发送"); return
            case .dispatched:
                if copy && target.bundleIdentifier != "com.blackmagic-design.DaVinciResolve" { verifyCopy(before,finder:finder) }
                return
            case .cancelled: notice("目标已切换或命令不可用，未重试"); return
            case .unavailable: break
            }
        }
        guard target.isActive else { return }
        if key == 46 && flags == .maskCommand {
            let win = element(app,"AXFocusedWindow") ?? element(app,"AXMainWindow")
            if let win {
                if attr(win,"AXFullScreen") as? Bool == true { notice("请先退出系统全屏，再最小化"); return }
                var result = AXUIElementSetAttributeValue(win,kAXMinimizedAttribute as CFString,kCFBooleanTrue)
                if result != .success && result != .cannotComplete,
                   let button = element(win,"AXMinimizeButton"),attr(button,"AXEnabled") as? Bool != false {
                    result = AXUIElementPerformAction(button,kAXPressAction as CFString)
                }
                if result != .success && result != .cannotComplete {
                    if allowKeyFallback { postShortcut(key,flags,pid) }
                    else { notice("原窗口不支持最小化") }
                    return
                }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.55) {
                    if attr(win,"AXMinimized") as? Bool == false { notice("当前窗口未能最小化") }
                }
                return
            }
        }
        guard target.isActive else { return }
        if mode == 34 {
            if !target.terminate() { notice("应用未接受退出请求，请使用应用菜单退出") }
            return
        }
        if mode == 31 && target.hide() { return }
        if mode == 32, let window = element(app,"AXFocusedWindow"),
           let full = attr(window,"AXFullScreen") as? Bool {
            let result = AXUIElementSetAttributeValue(window,"AXFullScreen" as CFString,full ? kCFBooleanFalse : kCFBooleanTrue)
            if result == .success || result == .cannotComplete { return }
        }
        guard target.isActive else { return }
        guard allowKeyFallback else {
            notice("没有可用的原生菜单命令：" + self.target)
            return
        }
        guard postShortcut(key,flags,pid) else { return }
        if copy && target.bundleIdentifier != "com.blackmagic-design.DaVinciResolve" {
            verifyCopy(before,finder:finder)
        } else {
            notice("已发送映射键：" + self.target)
        }
    }
    private func verifyCopy(_ before:Int,finder:Bool) {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
                let pb = NSPasteboard.general
                if pb.changeCount == before { notice("剪贴板未更新，请检查选区或权限") }
                else if finder, let items = pb.pasteboardItems,items.first?.types.contains(.fileURL) == true { notice("已复制 \(items.count) 个项目") }
                else { notice("已复制") }
            }
    }
}

