import Cocoa
struct Action: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var path = ""
    var enabled = true
    var mode = 0
    var launch: Bool { mode == 1 }
    var app = ""
    var key: UInt16?
    var flags: UInt64 = 0
    var label = ""
    var line:[CGPoint]?
    var recordedPoints:[CGPoint]?
    var recordedCanvas:CGSize?
    var trainingSamples:[[CGPoint]]?
    var trainingRaw:[[CGPoint]]?
    static let arrangeMode = 20
    static let arrangeTitle = "刷新整理（访达）"
    var target: String {
        if mode == Self.arrangeMode { return Self.arrangeTitle }
        if let cmd = commands[mode] { return cmd.title }
        return mode == 4 ? "截图并置顶" : mode == 3 ? "切换单窗口置顶" : mode == 2 ? "最大化窗口" : launch ? (app as NSString).lastPathComponent : label }
    func run(at point:CGPoint? = nil) {
        if mode == Self.arrangeMode {
            arrangeFolder()
        } else if let cmd = commands[mode] {
            shortcut(cmd.key,cmd.flags,at:point)
        } else if mode == 4 { capture() } else if mode == 3 { pin.toggle(at:point) } else if mode == 2 { maximize() } else if launch {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app), configuration: .init()) { _,error in
                if error != nil { DispatchQueue.main.async { showFailure("无法打开应用，请重新选择应用后保存。") } }
            }
        } else if let key {
            shortcut(key, CGEventFlags(rawValue:flags),at:point)
        }
    }
}
final class Engine: ObservableObject {
    @Published var actions = (UserDefaults.standard.data(forKey:"actions").flatMap { try? JSONDecoder().decode([Action].self,from:$0) } ?? []) {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(actions),forKey:"actions") }
    }
    @Published var active = false
    @Published var paused = false
    var editing = false
    var tap: CFMachPort?
    var deleteKeys = Set<Int64>()
    var stroke: Stroke?
    var start: CGEvent?
    weak var rightClickPin:PinSession?
    let trail = Trail()
    func connect() {
        if let tap, CFMachPortIsValid(tap) { return }
        active = false
        guard AXIsProcessTrusted() else { return }
        let mask = [CGEventType.rightMouseDown,.rightMouseDragged,.rightMouseUp,.keyDown,.keyUp].reduce(UInt64(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,eventsOfInterest:mask,callback:{ _,type,event,ptr in
            let engine = Unmanaged<Engine>.fromOpaque(ptr!).takeUnretainedValue()
            return engine.handle(type,event) ? nil : Unmanaged.passUnretained(event)
        },userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(),CFMachPortCreateRunLoopSource(nil,port,0),.commonModes)
        CGEvent.tapEnable(tap:port,enable:true)
        active = true
    }
    func handle(_ type:CGEventType,_ e:CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stroke = nil; rightClickPin = nil; trail.hide()
            if let tap { CGEvent.tapEnable(tap:tap,enable:true) }
            return false
        }
        if e.getIntegerValueField(.eventSourceUserData) == 719421 { return false }
        if type == .keyDown || type == .keyUp {
            let key = e.getIntegerValueField(.keyboardEventKeycode)
            if type == .keyUp { return deleteKeys.remove(key) != nil }
            if deleteKeys.contains(key) { return true }
            guard (UserDefaults.standard.object(forKey:"smartDeleteKey") as? Bool) ?? true,
                  [51,117].contains(key),e.flags.intersection([.maskCommand,.maskControl,.maskAlternate,.maskShift]).isEmpty,
                  let app = NSWorkspace.shared.frontmostApplication,
                  app.bundleIdentifier == "com.apple.finder",
                  finderDeletionContext(app.processIdentifier) == true else { return false }
            deleteKeys.insert(key)
            let pid = app.processIdentifier
            DispatchQueue.main.async { moveFinderSelectionToTrash(pid) }
            return true
        }
        if type == .rightMouseDown {
            guard !shots.contains(where:{$0.frame.contains(NSEvent.mouseLocation)}),
                  e.flags.intersection([.maskCommand,.maskAlternate,.maskShift,.maskControl]).isEmpty else { return false }
            let pinnedTarget = pin.session(at:e.location)
            guard pinnedTarget != nil || (!paused && !editing && actions.contains(where:{$0.enabled})) else { return false }
            rightClickPin = pinnedTarget
            start = e.copy(); stroke = Stroke(origin:e.location)
            return true
        }
        guard stroke != nil else { return false }
        stroke?.add(e.location)
        guard let drawn = stroke else { return false }
        if type == .rightMouseUp {
            stroke = nil; trail.hide()
            if !drawn.valid, let target = rightClickPin {
                rightClickPin = nil
                start = nil
                target.clear()
                notice("已取消此窗口置顶")
                return true
            }
            rightClickPin = nil
            if !drawn.valid {
                for event in [start,e.copy()] {
                    event?.setIntegerValueField(.eventSourceUserData,value:719421)
                    event?.post(tap:.cgSessionEventTap)
                }
            } else {
                let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
                DispatchQueue.main.asyncAfter(deadline:.now()+0.025) { [weak self] in
                    guard let self, !self.paused, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                    if let match = Action.match(drawn.points,in:self.actions) {
                        match.run(at:drawn.points.first)
                    } else { notice("未匹配，请重画") }
                }
            }
            start = nil
        } else if drawn.valid { trail.update(drawn.points) }
        return true
    }
}
func maximize() {
    guard let app = NSWorkspace.shared.frontmostApplication, let top = NSScreen.screens.first?.frame.maxY else { return }
    let result = pressMenu(AXUIElementCreateApplication(app.processIdentifier),2,pid:app.processIdentifier)
    if result != .unavailable { return }
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier),kAXFocusedWindowAttribute as CFString,&ref) == .success, let ref else { NSSound.beep(); return }
    let win = ref as! AXUIElement
    var pos = CGPoint.zero, size = CGSize.zero
    func read(_ attr:String,_ type:AXValueType,_ ptr:UnsafeMutableRawPointer) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win,attr as CFString,&value) == .success, let value else { return false }
        return AXValueGetValue(value as! AXValue,type,ptr)
    }
    guard read(kAXPositionAttribute,.cgPoint,&pos), read(kAXSizeAttribute,.cgSize,&size) else { NSSound.beep(); return }
    let center = CGPoint(x:pos.x+size.width/2,y:top-pos.y-size.height/2)
    guard let rect = (NSScreen.screens.first{$0.frame.contains(center)} ?? NSScreen.main)?.visibleFrame else { return }
    pos = CGPoint(x:rect.minX,y:top-rect.maxY); size = rect.size
    let a = AXUIElementSetAttributeValue(win,kAXPositionAttribute as CFString,AXValueCreate(.cgPoint,&pos)!)
    let b = AXUIElementSetAttributeValue(win,kAXSizeAttribute as CFString,AXValueCreate(.cgSize,&size)!)
    if a != .success || b != .success { NSSound.beep() }
}
private func arrangeFolder() {
    guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
    var error: NSDictionary?
    if let url = Bundle.main.url(forResource:"Arrange",withExtension:"scpt"),
       let script = NSAppleScript(contentsOf:url,error:&error) {
        script.executeAndReturnError(&error)
        if error == nil { return }
    }
    let alert = NSAlert()
    alert.messageText = "未能整理当前文件夹"
    if error?[NSAppleScript.errorNumber] as? Int == -1743 {
        alert.informativeText = "请在系统设置 → 隐私与安全性 → 自动化中，允许鼠标助手控制访达。"
    } else {
        alert.informativeText = "请打开普通访达文件夹后重试。"
    }
    alert.addButton(withTitle:"好")
    alert.runModal()
}

func showFailure(_ message:String) {
    let alert = NSAlert()
    alert.messageText = message
    alert.addButton(withTitle:"好")
    alert.runModal()
}
