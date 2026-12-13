import Cocoa
import CoreImage

enum ShotTool: String, CaseIterable {
    case move = "移动", arrow = "箭头", line = "直线", rect = "矩形", oval = "圆形", pen = "画笔", text = "文字", mosaic = "马赛克"
}
struct ShotMark {
    var tool: ShotTool
    var points: [CGPoint]
    var color: NSColor
    var width: CGFloat
    var text = ""
}
final class Sticker: NSView {
    let original: NSImage
    let pixels: CGSize
    var marks: [ShotMark] = []
    var draft: ShotMark?
    var tool = ShotTool.move
    var ink = NSColor.systemRed
    var thickness: CGFloat = 4
    var editing = true
    var zoom: CGFloat = 1
    var restoredZoom: CGFloat = 1
    var small = false
    var anchor = CGPoint.zero
    var initial = CGPoint.zero
    var tools: NSPanel?
    var toolPicker: NSPopUpButton?
    var tracking: NSTrackingArea?
    let baseSize: CGSize
    init(frame: NSRect, image: NSImage) {
        original = image
        let rep = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        pixels = CGSize(width: rep?.pixelsWide ?? Int(image.size.width), height: rep?.pixelsHigh ?? Int(image.size.height))
        baseSize = frame.size
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited,.activeAlways,.inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { if editing { showTools() } }
    func button(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title:title,target:self,action:action)
        b.bezelStyle = .rounded
        return b
    }
    func showTools() {
        guard let window else { return }
        if tools == nil {
            let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:760,height:44),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
            panel.level = .floating; panel.hasShadow = true
            let stack = NSStackView(); stack.orientation = .horizontal; stack.spacing = 5
            stack.edgeInsets = NSEdgeInsets(top:6,left:8,bottom:6,right:8)
            let picker = NSPopUpButton(frame:.zero,pullsDown:false)
            picker.addItems(withTitles:ShotTool.allCases.map(\.rawValue))
            picker.target = self; picker.action = #selector(changeTool(_:)); toolPicker = picker
            stack.addArrangedSubview(picker)
            let colors = NSPopUpButton(frame:.zero,pullsDown:false)
            colors.addItems(withTitles:["红色","黄色","绿色","蓝色","黑色","白色"])
            colors.target = self; colors.action = #selector(changeColor(_:)); stack.addArrangedSubview(colors)
            let widths = NSPopUpButton(frame:.zero,pullsDown:false)
            widths.addItems(withTitles:["细","中","粗"]); widths.selectItem(at:1)
            widths.target = self; widths.action = #selector(changeWidth(_:)); stack.addArrangedSubview(widths)
            for (title,action) in [("撤销",#selector(undoMark)),("原尺寸",#selector(actualSize)),("复制",#selector(copyShot)),("保存",#selector(saveShot)),("完成",#selector(finishEditing)),("编辑",#selector(editAgain)),("关闭",#selector(closeShot))] {
                stack.addArrangedSubview(button(title,action))
            }
            panel.contentView = stack
            panel.setContentSize(stack.fittingSize)
            window.addChildWindow(panel,ordered:.above); tools = panel
        }
        positionTools(); tools?.orderFrontRegardless()
    }
    func positionTools() {
        guard let window, let tools else { return }
        let screen = window.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        if editing && window.frame.maxY + 6 + tools.frame.height > screen.maxY {
            window.setFrameOrigin(CGPoint(x:window.frame.minX,y:screen.maxY-tools.frame.height-6-window.frame.height))
        }
        let y = window.frame.maxY + 6
        tools.setFrameOrigin(CGPoint(x:max(screen.minX,min(window.frame.minX,screen.maxX-tools.frame.width)),y:y))
    }
    @objc func changeTool(_ sender: NSPopUpButton) { editing = true; draft = nil; tool = ShotTool.allCases[sender.indexOfSelectedItem]; needsDisplay = true }
    @objc func changeColor(_ sender: NSPopUpButton) { ink = [NSColor.systemRed,.systemYellow,.systemGreen,.systemBlue,.black,.white][sender.indexOfSelectedItem] }
    @objc func changeWidth(_ sender: NSPopUpButton) { thickness = [2,4,8][sender.indexOfSelectedItem] }
    @objc func undoMark() { draft = nil; if !marks.isEmpty { marks.removeLast() }; needsDisplay = true }
    @objc func finishEditing() { editing = false; draft = nil; tool = .move; toolPicker?.selectItem(at:0); tools?.orderOut(nil); needsDisplay = true }
    @objc func editAgain() { editing = true; showTools() }
    @objc func closeShot() { tools?.close(); tools = nil; guard let window else { return }; window.close(); shots.removeAll { $0 === window } }
    @objc func actualSize() { resize(to:pixels.width/baseSize.width, at:CGPoint(x:bounds.midX,y:bounds.midY)) }
    func imagePoint(_ event:NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow,from:nil)
        return CGPoint(x:max(0,min(pixels.width,p.x/bounds.width*pixels.width)),y:max(0,min(pixels.height,p.y/bounds.height*pixels.height)))
    }
    override func mouseDown(with event:NSEvent) {
        guard let window else { return }
        if !editing && event.clickCount == 2 {
            small.toggle()
            if small { restoredZoom = zoom }
            resize(to:small ? min(0.45,200/max(baseSize.width,baseSize.height)) : restoredZoom,at:CGPoint(x:bounds.midX,y:bounds.midY)); return
        }
        if !editing || tool == .move { anchor = NSEvent.mouseLocation; initial = window.frame.origin; return }
        let p = imagePoint(event)
        if tool == .text {
            let alert = NSAlert(); alert.messageText = "添加文字"
            let field = NSTextField(frame:NSRect(x:0,y:0,width:320,height:28)); field.placeholderString = "输入标注文字"
            alert.accessoryView = field; alert.addButton(withTitle:"添加"); alert.addButton(withTitle:"取消")
            NSApp.activate(ignoringOtherApps:true); alert.window.initialFirstResponder = field
            if alert.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {
                marks.append(ShotMark(tool:.text,points:[p],color:ink,width:thickness,text:field.stringValue)); needsDisplay = true
            }
            return
        }
        draft = ShotMark(tool:tool,points:[p,p],color:ink,width:thickness)
    }
    override func mouseDragged(with event:NSEvent) {
        if !editing || tool == .move {
            let p = NSEvent.mouseLocation
            window?.setFrameOrigin(CGPoint(x:initial.x+p.x-anchor.x,y:initial.y+p.y-anchor.y)); positionTools(); return
        }
        guard var mark = draft else { return }
        if tool == .pen { mark.points.append(imagePoint(event)) } else { mark.points[1] = imagePoint(event) }
        draft = mark; needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        if let mark = draft { marks.append(mark); draft = nil; needsDisplay = true }
    }
    override func rightMouseDown(with event:NSEvent) {
        if editing { draft = nil; tool = .move; toolPicker?.selectItem(at:0); needsDisplay = true }
        else { closeShot() }
    }
    override func scrollWheel(with event:NSEvent) {
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0 else { return }
        let factor = exp(delta * (event.hasPreciseScrollingDeltas ? 0.008 : 0.08))
        resize(to:zoom*factor,at:convert(event.locationInWindow,from:nil)); small = false
    }
    func resize(to requested:CGFloat, at point:CGPoint) {
        guard let window else { return }
        let next = max(0.05,min(8,requested))
        let fraction = CGPoint(x:point.x/bounds.width,y:point.y/bounds.height)
        let fixed = CGPoint(x:window.frame.minX+point.x,y:window.frame.minY+point.y)
        let size = CGSize(width:baseSize.width*next,height:baseSize.height*next)
        zoom = next
        window.setFrame(NSRect(x:fixed.x-size.width*fraction.x,y:fixed.y-size.height*fraction.y,width:size.width,height:size.height),display:true)
        positionTools(); needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.scaleBy(x:bounds.width/pixels.width,y:bounds.height/pixels.height)
        render(includeDraft:true)
        NSGraphicsContext.restoreGraphicsState()
    }
    func render(includeDraft:Bool) {
        original.draw(in:NSRect(origin:.zero,size:pixels),from:.zero,operation:.copy,fraction:1)
        for mark in marks + (includeDraft ? draft.map { [$0] } ?? [] : []) { drawMark(mark) }
    }
    func drawMark(_ mark:ShotMark) {
        guard let a = mark.points.first, let b = mark.points.last else { return }
        mark.color.setStroke(); mark.color.setFill()
        let rect = NSRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(b.x-a.x),height:abs(b.y-a.y))
        let path = NSBezierPath(); path.lineWidth = mark.width; path.lineCapStyle = .round; path.lineJoinStyle = .round
        switch mark.tool {
        case .rect: path.appendRect(rect)
        case .oval: path.appendOval(in:rect)
        case .line,.arrow,.pen:
            path.move(to:a); for p in mark.points.dropFirst() { path.line(to:p) }
            if mark.tool == .arrow {
                let angle = atan2(b.y-a.y,b.x-a.x), length = max(14,mark.width*4)
                for offset:CGFloat in [-0.5,0.5] { path.move(to:b); path.line(to:CGPoint(x:b.x-length*cos(angle+offset),y:b.y-length*sin(angle+offset))) }
            }
        case .text:
            (mark.text as NSString).draw(at:a,withAttributes:[.font:NSFont.systemFont(ofSize:max(18,mark.width*6),weight:.semibold),.foregroundColor:mark.color]); return
        case .mosaic:
            guard rect.width > 0, rect.height > 0,
                  let tiff = original.tiffRepresentation, let input = CIImage(data:tiff),
                  let filter = CIFilter(name:"CIPixellate") else { return }
            filter.setValue(input,forKey:kCIInputImageKey)
            filter.setValue(max(12,mark.width*5),forKey:kCIInputScaleKey)
            guard let output = filter.outputImage,
                  let cg = CIContext().createCGImage(output,from:input.extent) else { return }
            NSGraphicsContext.saveGraphicsState(); rect.clip()
            NSGraphicsContext.current?.imageInterpolation = .none
            NSImage(cgImage:cg,size:pixels).draw(in:NSRect(origin:.zero,size:pixels),from:.zero,operation:.sourceOver,fraction:1)
            NSGraphicsContext.restoreGraphicsState(); return
        case .move: return
        }
        path.stroke()
    }
    func pngData() -> Data? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(pixels.width),pixelsHigh:Int(pixels.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0), let context = NSGraphicsContext(bitmapImageRep:bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        render(includeDraft:false); context.flushGraphics(); NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using:.png,properties:[:])
    }
    @objc func copyShot() {
        guard let data = pngData() else { showFailure("无法生成截图"); return }
        let item = NSPasteboardItem(); item.setData(data,forType:.png)
        if let tiff = NSImage(data:data)?.tiffRepresentation { item.setData(tiff,forType:.tiff) }
        NSPasteboard.general.clearContents()
        if !NSPasteboard.general.writeObjects([item]) { showFailure("无法复制截图") }
    }
    @objc func saveShot() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = "截图.png"
        NSApp.activate(ignoringOtherApps:true)
        if panel.runModal() == .OK, let url = panel.url, let data = pngData() {
            do { try data.write(to:url,options:.atomic) } catch { showFailure("保存截图失败：\(error.localizedDescription)") }
        }
    }
}
