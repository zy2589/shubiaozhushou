import Cocoa

// Only inspect the application's menu bar. Web content and its menus are
// deliberately excluded so the application handles the user's selection.
struct NativeCommand {
    var menus:[String]
    var titles:[String]
    var identifier:String?
    var letter:String?
    init(_ menus:[String],_ titles:[String],_ identifier:String? = nil,_ letter:String? = nil) {
        self.menus = menus; self.titles = titles; self.identifier = identifier; self.letter = letter
    }
    func matches(title:String,id:String?,character:String?,modifiers:Int?) -> Bool {
        if let identifier, id == identifier { return true }
        if titles.contains(title) { return true }
        if let letter,character?.uppercased() == letter,modifiers == 0 { return true }
        return false
    }
}
let nativeCommands:[Int:NativeCommand] = {
    let edit = ["编辑","編輯","Edit","编辑(E)"], file = ["文件","檔案","File"]
    let go = ["前往","前往(G)","Go","历史记录","歷史記錄","历史","History","导航","Navigate","显示","顯示","顯示方式","View","查看"]
    let tab = ["标签页","標籤頁","Tab","窗口","Window"]
    let view = ["显示","顯示方式","View","查看"]
    return [
        34:.init([],[],"terminate:","Q"),
        2:.init(["窗口","Window","視窗"],["填充","填满","Fill"]),
        6:.init(["窗口","Window","視窗"],["最小化","最小化窗口","Minimize","Minimise"],"performMiniaturize:"),
        31:.init([],["隐藏","Hide"],"hide:"),
        32:.init(view + tab,["进入全屏幕","退出全屏幕","进入全屏","退出全屏","Enter Full Screen","Exit Full Screen"],"toggleFullScreen:"),
        40:.init(edit,["删除","刪除","Delete"],"delete:"),
        41:.init(edit,["向前删除","Forward Delete","Delete Forward"],"deleteForward:"),
        42:.init(edit,["退格","向后删除","Delete Backward","Backspace"],"deleteBackward:"),
        29:.init(edit,["将项目移到这里","移动项目至此","Move Item Here","Move Items Here"]),
        8:.init(edit,["复制","拷贝","拷貝","Copy"],"copy:","C"),
        9:.init(edit,["粘贴","粘贴项目","粘貼","貼上","Paste","Paste Item"],"paste:","V"),
        10:.init(edit,["剪切","剪下","Cut"],"cut:","X"),
        43:.init(edit,["全选","全選","Select All"],"selectAll:","A"),
        44:.init(edit,["撤销","撤回","Undo"],"undo:","Z"),
        45:.init(edit,["重做","Redo"],"redo:"),
        46:.init(edit,["查找…","查找...","Find…","Find..."],nil,"F"),
        47:.init(file,["保存","储存","儲存","Save"]),
        11:.init(go,["后退","後退","返回","上一页","上一頁","Back","Go Back"]),
        12:.init(go,["前进","前進","下一页","下一頁","Forward","Go Forward"]),
        13:.init(file,["新建标签页","新建标签","打开新的标签页","New Tab"]),
        14:.init(tab,["选择下一个标签页","显示下一个标签页","Select Next Tab","Show Next Tab"]),
        15:.init(tab,["选择上一个标签页","显示上一个标签页","Select Previous Tab","Show Previous Tab"]),
        16:.init(view,["重新加载","重新载入页面","重新载入此页","Reload","Reload Page","Reload This Page"]),
        5:.init(file,["重命名","Rename"]),
        21:.init(go,["上层文件夹","上层文件夹…","Enclosing Folder"]),
        22:.init(file,["打开","Open"]),
        23:.init(file,["新建文件夹","New Folder"]),
        24:.init(file,["快速查看","Quick Look"]),
        25:.init(file,["显示简介","Get Info"]),
        26:.init(go,["前往文件夹…","Go to Folder…"]),
        27:.init(go,["桌面","Desktop"]),
        28:.init(go,["下载","Downloads"]),
        30:.init(file,["移到废纸篓","Move to Trash","Move to Bin"]),
        7:.init(file,["关闭标签页","关闭窗口","关闭","Close Tab","Close Window","Close"],nil,"W"),
        33:.init(file,["新建窗口","新建访达窗口","New Window","New Finder Window"])
    ]
}()

func nativeMode(mode:Int,key:UInt16,flags:CGEventFlags,bundle:String?)->Int? {

    if mode == 0 {
        if let match = commands.values.first(where:{ !$0.finder && $0.key == key && $0.flags == flags && $0.id != 40 }) { return match.id }
        return 0
    }
    return nativeCommands[mode] == nil ? nil : mode
}

enum Delivery { case unavailable, dispatched, uncertain, cancelled }
func menuFlags(_ flags:CGEventFlags)->Int {
    var value = flags.contains(.maskCommand) ? 0 : 8
    if flags.contains(.maskShift) { value |= 1 }
    if flags.contains(.maskAlternate) { value |= 2 }
    if flags.contains(.maskControl) { value |= 4 }
    return value
}

func pressMenu(_ app:AXUIElement,_ mode:Int,pid:pid_t,customKey:UInt16? = nil,flags:CGEventFlags = []) -> Delivery {
    let cmd = nativeCommands[mode]
    guard let bar = element(app,"AXMenuBar"),
          let items = attr(bar,"AXChildren") as? [AXUIElement] else { return .unavailable }
    var disabledNavigation = false
    var deadline = ProcessInfo.processInfo.systemUptime + 0.35
    let appName = NSRunningApplication(processIdentifier:pid)?.localizedName ?? ""
    func locate(_ list:[AXUIElement],depth:Int)->AXUIElement? {
        var submenus = [AXUIElement]()
        for child in list {
            if ProcessInfo.processInfo.systemUptime > deadline { break }
            let title = attr(child,"AXTitle") as? String ?? ""
            var match = false
            if let cmd {
                let id = cmd.identifier == nil ? nil : attr(child,"AXIdentifier") as? String
                let character = cmd.letter == nil ? nil : attr(child,"AXMenuItemCmdChar") as? String
                let mods = character == nil ? nil : attr(child,"AXMenuItemCmdModifiers") as? Int
                match = cmd.matches(title:title,id:id,character:character,modifiers:mods)
                if mode == 11 || mode == 12 {
                    // Match the native navigation shortcut as well as translated
                    // titles. Finder and browsers can expose different menu names.
                    let expected = mode == 11 ? 33 : 30
                    let nativeKey = attr(child,"AXMenuItemCmdVirtualKey") as? Int
                    let nativeMods = attr(child,"AXMenuItemCmdModifiers") as? Int
                    match = match || (nativeKey == expected && nativeMods == 0)
                    if match && attr(child,"AXEnabled") as? Bool == false { disabledNavigation = true }
                }
                if mode == 7 { match = character?.uppercased() == "W" && mods == 0 }
                if mode == 34 { match = id == "terminate:" || ["退出"+appName,"退出 "+appName,"Quit "+appName].contains(title) || (character?.uppercased() == "Q" && mods == 0) }
                if mode == 31 { match = id == "hide:" || ["隐藏"+appName,"隐藏 "+appName,"Hide "+appName].contains(title) }
            } else if let key = customKey {
                match = attr(child,"AXMenuItemCmdVirtualKey") as? Int == Int(key) && attr(child,"AXMenuItemCmdModifiers") as? Int == menuFlags(flags)
            }
            if match && attr(child,"AXEnabled") as? Bool != false { return child }
            if depth > 0 && (mode == 0 || ["查找","Find","移动与调整大小","Move & Resize"].contains(title)),
               let menu = (attr(child,"AXChildren") as? [AXUIElement])?.first { submenus.append(menu) }
        }
        for menu in submenus {
            if let sub = attr(menu,"AXChildren") as? [AXUIElement],let hit = locate(sub,depth:depth-1) { return hit }
        }
        return nil
    }
    for (index,item) in items.enumerated() {
        if ProcessInfo.processInfo.systemUptime > deadline { break }
        let title = attr(item,"AXTitle") as? String ?? ""
        if [31,34].contains(mode) && index != 1 { continue }
        if let cmd,!cmd.menus.isEmpty && !cmd.menus.contains(title) { continue }
        if mode == 0 && index == 0 { continue }
        func currentItem()->AXUIElement? {
            guard let menu = (attr(item,"AXChildren") as? [AXUIElement])?.first,
                  let list = attr(menu,"AXChildren") as? [AXUIElement] else { return nil }
            return locate(list,depth:2)
        }
        var candidate = currentItem()
        // Chrome builds some commands only when the native Edit menu opens.
        let navigation = mode == 11 || mode == 12
        if candidate == nil && !disabledNavigation && (navigation || ([8,9,10].contains(mode) &&
            NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == "com.google.Chrome")) {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return .cancelled }
            let status = AXUIElementPerformAction(item,kAXPressAction as CFString)
            if status == .success || status == .cannotComplete {
                deadline = ProcessInfo.processInfo.systemUptime + 0.35
                candidate = currentItem()
                if candidate == nil {
                    let closed = AXUIElementPerformAction(item,kAXCancelAction as CFString)
                    if closed != .success { return .cancelled }
                }
            }
        }
        if disabledNavigation { return .cancelled }
        guard let candidate else { continue }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return .cancelled }
        switch AXUIElementPerformAction(candidate,kAXPressAction as CFString) {
        case .success: return .dispatched
        case .cannotComplete: return .uncertain
        case .actionUnsupported, .notImplemented, .invalidUIElement: return .unavailable
        default: return .cancelled
        }
    }
    return disabledNavigation ? .cancelled : .unavailable
}
