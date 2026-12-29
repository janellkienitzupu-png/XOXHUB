import AppKit
import ImageIO

// Use only test events. Capture the two live hosting views in the same positions
// as on the desktop, without recording anything else on the user's screen.
@MainActor func checkToastMotion()throws {
    NSApplication.shared.setActivationPolicy(.accessory)
    let d=Desktop()
    let defaults=UserDefaults.standard
    let saved=defaults.object(forKey:"noGlow")
    defer {defaults.set(saved,forKey:"noGlow")}
    d.store.glow=true
    d.layout()
    let event=Event(service:.codex,date:Date(),source:"Codex",project:"通知动效",work:"已添加果冻回弹和文字浮动效果",threadName:"优化任务完成提醒")
    d.enqueue(event,true)
    guard let first=d.toast else{throw Issue("No notification")}
    d.enqueue(Event(service:.agy,date:Date(),source:"Antigravity",work:"已完成首页图标和额度布局调整"),true)
    let reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let start=ProcessInfo.processInfo.systemUptime
    var frames=[NSBitmapImageRep]()
    for i in 0...36 {
        if i>0 {LightingChecks.pump(max(0.001,start+Double(i)*0.03-ProcessInfo.processInfo.systemUptime))}
        let (image,_,_)=try LightingChecks.capture(d.toastLight)
        frames.append(image)
        guard d.toast===first,first.frame==d.toastFrame,!first.isKeyWindow,
              d.toastLight.window?.frame==Rim.toast.frame(around:first.frame) else{throw Issue("Moving hit target")}
        if i%3==0 {print(i,"time",Int(d.toastLight.motion.elapsed*1000))}
    }
    guard d.toastLight.motion.elapsed==EntranceMotion.toastDuration,d.queue.count==1 else{throw Issue("First entry did not finish")}
    d.endToast(first)
    guard let second=d.toast,second !== first,reduced || d.toastLight.motion.elapsed==0 else{throw Issue("Queued notification did not restart")}
    for i in 1...4 {
        LightingChecks.pump(0.235)
        let (image,_,_)=try LightingChecks.capture(d.toastLight)
        try image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"second-\(i).png"))
    }
    try LightingChecks.click(second,x:0,y:36)
    LightingChecks.pump(0.08)
    guard d.toast==nil,d.toastLight.window==nil else{throw Issue("Could not dismiss notification")}
    d.store.glow=false
    d.enqueue(Event.example,true)
    LightingChecks.pump(0.13)
    guard let third=d.toast,d.toastLight.window==nil,reduced || d.toastLight.motion.elapsed<EntranceMotion.toastDuration else{throw Issue("Animation depends on lighting")}
    d.endToast(third)
    let stopped=d.toastLight.motion.elapsed
    LightingChecks.pump(0.065)
    guard d.toastLight.motion.elapsed==stopped else{throw Issue("Motion timer survived dismissal")}
    let file=URL(fileURLWithPath:"toast.gif")
    guard let dest=CGImageDestinationCreateWithURL(file as CFURL,"com.compuserve.gif" as CFString,frames.count,nil) else{throw Issue("No GIF encoder")}
    CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for (i,frame) in frames.enumerated() {
        guard let cg=frame.cgImage else{throw Issue("Bad toast frame")}
        let delay:Double=i==0 ? 0.28:i==frames.count-1 ? 1.6:0.03
        CGImageDestinationAddImage(dest,cg,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:delay]] as CFDictionary)
        if [0,2,4,6,7,9,11,13,15,17,19,21,26,36].contains(i) {
            try frame.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"frame-\(i).png"))
        }
    }
    guard CGImageDestinationFinalize(dest) else{throw Issue("GIF write failed")}
    if !reduced {
        // Find the first bright content in four interior bands of the toast.
        // Skip the luminous rim so a moving highlight cannot pass this check.
        let scale=CGFloat(frames[0].pixelsWide)/(toastSize.width+2*Rim.margin)
        func firstLight(_ x:Range<Int>,_ y:Range<Int>)->Int {
            frames.firstIndex { rep in
                var count=0
                for row in y {for col in x {
                    guard let c=rep.colorAt(x:Int(CGFloat(col)*scale),y:Int(CGFloat(row)*scale))?.usingColorSpace(.sRGB) else{continue}
                    if max(c.blueComponent,c.greenComponent)>0.46 {count+=1}
                    if count>=6 {return true}
                }}
                return false
            } ?? frames.count
        }
        let icon=firstLight(43..<64,50..<71)
        let name=firstLight(77..<108,36..<51)
        let summary=firstLight(114..<161,73..<88)
        let badge=firstLight(273..<305,36..<53)
        print("First visible frames (mark, name, body, status)",icon,name,summary,badge)
        guard icon<name,name<summary,summary<badge,badge<frames.count else{throw Issue("Unexpected reveal order")}
    }
    print("Queue, dismissal, motion without backlight, stable frame and cleanup passed")
}
