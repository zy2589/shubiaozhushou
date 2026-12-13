import Cocoa
import ScreenCaptureKit
import AVFoundation
import CoreImage

func pinAppKitPoint(_ point:CGPoint?)->CGPoint? {
    guard let point,let top = NSScreen.screens.first?.frame.maxY else { return nil }
    return CGPoint(x:point.x,y:top-point.y)
}
let pin = Pin()
final class Pin:ObservableObject {
    @Published var sessions:[PinSession] = []
    var pinned:Bool { !sessions.isEmpty }
    func clear() {
        let old = sessions
        sessions = []
        for session in old { session.clear() }
    }
    func remove(_ session:PinSession) {
        sessions.removeAll { $0 === session }
    }
    func session(at point:CGPoint)->PinSession? {
        guard let front = WindowInfo.visible().first(where:{$0.rect.contains(point)}) else { return nil }
        return sessions.first { session in
            if front.id == session.windowID { return true }
            return session.panel?.isVisible == true && front.id == session.panel.map { CGWindowID($0.windowNumber) }
        }
    }
    func toggle(at point:CGPoint?) {
        let origin = pinAppKitPoint(point) ?? NSEvent.mouseLocation
        let front = point.flatMap { p in WindowInfo.visible().first { $0.rect.contains(p) } }
        if let existing = sessions.first(where: {
            guard let panel = $0.panel,panel.isVisible else { return false }
            if let front { return front.id == CGWindowID(panel.windowNumber) }
            return panel.frame.contains(origin)
        }) {
            existing.clear()
            notice("已取消此窗口置顶")
            return
        }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let info = WindowInfo.visible().first { candidate in
            guard candidate.pid != ProcessInfo.processInfo.processIdentifier && candidate.layer == 0 else { return false }
            return point.map { candidate.rect.contains($0) } ?? (candidate.pid == pid)
        }
        guard let info else { notice("无法找到目标窗口"); return }
        if let existing = sessions.first(where: { $0.windowID == info.id }) {
            existing.clear()
            notice("已取消此窗口置顶")
            return
        }
        let session = PinSession()
        session.onClear = { [weak self,weak session] in
            guard let session else { return }
            self?.remove(session)
        }
        sessions.append(session)
        session.begin(info)
        if session.windowID == nil { remove(session) }
    }
}
final class PinSession:NSObject,ObservableObject,SCStreamDelegate,SCStreamOutput {
    var onClear:(()->Void)?
    @Published var window:AXUIElement?
    @Published var pinned = false
    var panel:NSPanel?
    var stream:SCStream?
    var windowID:CGWindowID?
    var generation = UUID()
    var timer:Timer?
    let layer = CALayer()
    let captureBackground = CGColor(gray:0,alpha:0)
    let imageContext = CIContext(options:[.cacheIntermediates:false])
    let queue = DispatchQueue(label:"local.mousehelper.livepin")
    var captureSize = CGSize.zero
    var resizingCapture = false
    var owner:pid_t = 0
    var handingOff = false
    var handoffDeadline = 0.0
    var inactiveChecks = 0
    func clear() {
        generation = UUID(); timer?.invalidate(); timer = nil
        handingOff = false; inactiveChecks = 0; resizingCapture = false
        panel?.orderOut(nil); panel = nil
        if let old = stream { Task { try? await old.stopCapture() } }
        stream = nil; window = nil; windowID = nil; pinned = false
        layer.contents = nil
        onClear?()
    }
    func begin(_ info:WindowInfo) {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        guard CGPreflightScreenCaptureAccess() else { notice("请先授予当前版本录屏权限"); return }
        let callback = onClear
        onClear = nil
        clear()
        onClear = callback
        windowID = info.id; owner = info.pid
        window = (attr(AXUIElementCreateApplication(info.pid),"AXWindows") as? [AXUIElement])?.first {
            frameOf($0).map{sameFrame($0,info.rect)} ?? false
        }
        let token = generation
        Task { @MainActor [self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                guard self.generation == token else { return }
                guard let source = content.windows.first(where:{$0.windowID == info.id}) else { self.clear(); notice("窗口已关闭"); return }
                let filter = SCContentFilter(desktopIndependentWindow:source)
                let config = SCStreamConfiguration()
                let factor = min(CGFloat(filter.pointPixelScale),1920 / max(1,filter.contentRect.width))
                config.width = max(2,Int(filter.contentRect.width*factor))
                config.height = max(2,Int(filter.contentRect.height*factor))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.backgroundColor = self.captureBackground
                config.ignoreShadowsSingleWindow = true
                config.scalesToFit = true
                config.preservesAspectRatio = true
                config.destinationRect = CGRect(x:0,y:0,width:config.width,height:config.height)
                config.minimumFrameInterval = CMTime(value:1,timescale:30)
                config.queueDepth = 3; config.capturesAudio = false; config.showsCursor = false
                let s = SCStream(filter:filter,configuration:config,delegate:self)
                try s.addStreamOutput(self,type:.screen,sampleHandlerQueue:self.queue)
                self.captureSize = info.rect.size
                self.stream = s
                try await s.startCapture()
                guard self.generation == token else { try? await s.stopCapture(); return }
                let rect = NSRect(x:info.rect.minX,y:top-info.rect.maxY,width:info.rect.width,height:info.rect.height)
                let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                panel.level = .floating; panel.hidesOnDeactivate = false; panel.hasShadow = true
                panel.animationBehavior = .none
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
                let view = LivePinView(frame:NSRect(origin:.zero,size:rect.size))
                view.manager = self; view.wantsLayer = true
                view.layer?.backgroundColor = NSColor.clear.cgColor
                view.layer?.isOpaque = false
                self.layer.isOpaque = false
                self.layer.frame = view.bounds; self.layer.autoresizingMask = [.layerWidthSizable,.layerHeightSizable]
                self.layer.contentsGravity = .resizeAspect
                view.layer?.addSublayer(self.layer); panel.contentView = view
                self.panel = panel; self.pinned = true
                panel.orderFrontRegardless()
                let timer = Timer(timeInterval:0.4,repeats:true) { [weak self] _ in self?.follow() }
                self.timer = timer; RunLoop.main.add(timer,forMode:.common)
                notice("实时置顶已开启，点击操作原窗口，右键取消")
            } catch {
                guard self.generation == token else { return }
                self.clear(); notice("窗口捕获失败，请检查录屏权限或内容保护")
            }
        }
    }
    func follow() {
        guard let panel else { return }
        if let window,attr(window,"AXRole") == nil { clear(); return }
        if let window,attr(window,"AXMinimized") as? Bool == true {
            panel.orderOut(nil)
            return
        }
        // Follow only this captured window ID, including moves and resizes.
        if let info = WindowInfo.visible().first(where:{$0.id == windowID}),
           let top = NSScreen.screens.first?.frame.maxY {
            let rect = NSRect(x:info.rect.minX,y:top-info.rect.maxY,width:info.rect.width,height:info.rect.height)
            if captureSize != info.rect.size && !resizingCapture, let current = stream {
                resizingCapture = true
                let token = generation
                let size = info.rect.size
                let color = captureBackground
                Task { @MainActor [self] in
                    defer { if self.generation == token { self.resizingCapture = false } }
                    let config = SCStreamConfiguration()
                    let scale = min(CGFloat(2),1920/max(1,size.width))
                    config.width = max(2,Int(size.width*scale))
                    config.height = max(2,Int(size.height*scale))
                    config.pixelFormat = kCVPixelFormatType_32BGRA
                    config.backgroundColor = color
                    config.ignoreShadowsSingleWindow = true
                    config.scalesToFit = true
                    config.preservesAspectRatio = true
                    config.destinationRect = CGRect(x:0,y:0,width:config.width,height:config.height)
                    config.minimumFrameInterval = CMTime(value:1,timescale:30)
                    config.queueDepth = 3; config.capturesAudio = false; config.showsCursor = false
                    guard self.generation == token else { return }
                    do {
                        try await current.updateConfiguration(config)
                        if self.generation == token { self.captureSize = size }
                    } catch {
                        if self.generation == token { notice("置顶尺寸更新失败") }
                    }
                }
            }
            if panel.frame != rect {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                panel.setFrame(rect,display:true,animate:false)
                CATransaction.commit()
            }
        }
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier == owner
        let focused = element(AXUIElementCreateApplication(owner),"AXFocusedWindow")
        let same = window != nil && focused != nil && CFEqual(window!,focused!)
        if active && same {
            handingOff = false
            inactiveChecks = 0
            if panel.isVisible { panel.orderOut(nil) }
        } else {
            // Keep the mirror visible until the original actually becomes focused.
            if handingOff && ProcessInfo.processInfo.systemUptime < handoffDeadline { return }
            handingOff = false
            inactiveChecks += 1
            // Ignore one transient focus miss while the application switches panels.
            if inactiveChecks >= 2 && !panel.isVisible { panel.orderFrontRegardless() }
        }
    }
    func activateOriginal() {
        guard !handingOff else { return }
        handingOff = true
        handoffDeadline = ProcessInfo.processInfo.systemUptime + 1.2
        inactiveChecks = 0
        NSRunningApplication(processIdentifier:owner)?.activate(options:[])
        if let window { AXUIElementPerformAction(window,kAXRaiseAction as CFString) }
        // Hide only after follow() confirms the original window has focus.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak self] in self?.follow() }
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sampleBuffer:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .screen,CMSampleBufferIsValid(sampleBuffer),
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer:buffer)
        guard let frame = imageContext.createCGImage(image,from:image.extent) else { return }
        DispatchQueue.main.async { [weak self,weak stream] in
            guard let self,let stream,self.stream === stream,self.pinned else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.layer.contents = frame
            CATransaction.commit()
        }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self,self.stream === stream else { return }
            self.clear(); notice("窗口捕获已停止")
        }
    }
}
final class LivePinView:NSView {
    weak var manager:PinSession?
    override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
    override func mouseDown(with event:NSEvent) { manager?.activateOriginal() }
    override func rightMouseDown(with event:NSEvent) { manager?.clear() }
}
