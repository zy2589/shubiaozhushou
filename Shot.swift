import Cocoa
var shots:[NSPanel] = []
func capture() {
    guard CGPreflightScreenCaptureAccess() else {
        let alert = NSAlert()
        alert.messageText = "当前版本还没有可用的录屏权限"
        alert.informativeText = "请在隐私与安全 → 录屏与系统录音中允许鼠标助手。若开关已打开，请移除旧记录，再添加应用程序中的鼠标助手，退出并重新打开。"
        alert.addButton(withTitle:"打开系统设置")
        alert.addButton(withTitle:"取消")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
    let process = Process()
    process.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
    process.arguments = ["-i","-s","-x",url.path]
    process.terminationHandler = { _ in
        DispatchQueue.main.async {
            defer { try? FileManager.default.removeItem(at:url) }
            guard let data = try? Data(contentsOf:url), let img = NSImage(data:data) else { return }
            let item = NSPasteboardItem()
            item.setData(data,forType:.png)
            if let tiff = img.tiffRepresentation { item.setData(tiff,forType:.tiff) }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if !pasteboard.writeObjects([item]) { notice("截图已完成，但写入剪贴板失败") }
            let p = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where:{$0.frame.contains(p)}) ?? NSScreen.main else { return }
            let r = screen.visibleFrame
            let scale = min(1,r.width/img.size.width,r.height/img.size.height)
            let size = NSSize(width:img.size.width*scale,height:img.size.height*scale)
            let panel = NSPanel(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.level = .floating; panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false; panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            let view = Sticker(frame:NSRect(origin:.zero,size:size), image:img)
            panel.contentView = view
            panel.setFrameOrigin(NSPoint(x:r.midX-size.width/2,y:r.midY-size.height/2))
            shots.append(panel); panel.orderFrontRegardless()
            view.showTools()

        }
    }
    do { try process.run() } catch { showFailure("无法启动截图，请检查系统设置中的屏幕录制权限。") }
}
