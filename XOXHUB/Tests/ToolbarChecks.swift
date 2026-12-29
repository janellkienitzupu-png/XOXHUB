import AppKit
import ImageIO

@MainActor func checkToolbar()throws {
    guard support.path.hasPrefix("/private/tmp/tide-test-") else{throw Issue("need temp root")}
    NSApplication.shared.setActivationPolicy(.accessory)
    let d=Desktop(),store=d.store
    for s in Service.allCases {store.last[s]=Date()}
    d.layout();d.show();store.expand(true);store.page=0
    defer {d.hide()}
    LightingChecks.pump(0.72)
    guard let panel=d.panel else{throw Issue("Missing test toolbar")}
    let initial=panel.frame,originalRegion=d.region
    let scale=panel.backingScaleFactor
    let y=expandedSize.height-ToolbarPointer.row/2
    let top=initial.height-expandedSize.height
    var frames=[CGImage]()
    func capture(_ x:CGFloat,_ name:String="") throws ->CGRect {
        let frame=try LightingChecks.bitmap(panel)
        guard let cg=frame.cgImage,
              let strip=cg.cropping(to:CGRect(x:(initial.width/2+22)*scale,y:top*scale,width:116*scale,height:32*scale)) else{throw Issue("toolbar capture")}
        frames.append(strip)
        if !name.isEmpty {
            try NSBitmapImageRep(cgImage:strip).representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:name+".png"))
        }
        var box=CGRect.null
        for row in Int((top+5)*scale)..<Int((top+26)*scale) {
            let center=initial.width/2+x
            for col in Int((center-11)*scale)..<Int((center+11)*scale) {
                guard let c=frame.colorAt(x:col,y:row)?.usingColorSpace(.sRGB),
                      c.redComponent>0.65,c.greenComponent>0.52,c.alphaComponent>0.7 else{continue}
                box=box.union(.init(x:col,y:row,width:1,height:1))
            }
        }
        guard box.width>=7*scale,box.height>=7*scale else{throw Issue("Missing glyph "+name)}
        return box
    }
    let reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    for (index,page) in [(3,0),(2,1),(1,2),(0,3),(0,0)] {
        let x=ToolbarPointer.center(index)
        let id=String(index)+"-"+String(page)
        store.toolbar.clear()
        LightingChecks.pump(0.25)
        let idle=try capture(x,id+"-idle")
        let pos=CGPoint(x:d.region.midX+x,y:d.region.minY+y)
        d.trackTile(pos)
        guard store.toolbar.focus?.symbol==ToolbarPointer.icons[index] else{throw Issue("Wrong toolbar focus")}
        for i in 0..<8 {LightingChecks.pump(0.028);_=try capture(x,i==6 ? id+"-raised":"")}
        let raised=try capture(x)
        if index==3 {for s in Service.allCases {store.last[s]=Date()}}
        try LightingChecks.click(panel,x:x,y:y)
        let start=ProcessInfo.processInfo.systemUptime
        var ratios=[CGFloat]()
        for i in 1...18 {
            LightingChecks.pump(max(0.001,start+Double(i)*0.03-ProcessInfo.processInfo.systemUptime))
            let box=try capture(x,[2,5,12,18].contains(i) ? id+"-tap-"+String(i):"")
            ratios.append(box.width/box.height)
            guard d.region==originalRegion,panel.frame==initial else{throw Issue("Moving toolbar target")}
        }
        guard store.page==page else{throw Issue("Button action did not run "+id)}
        print("Toolbar",id,"idle",idle,"lifted",raised,"ratios",ratios.prefix(10).map{Int(($0*100).rounded())})
        if !reduced {
            let stable=ratios.last!
            guard raised.minY<idle.minY, (ratios.max() ?? 0)>stable+0.06,
                  (ratios.min() ?? 5)<stable-0.035, ratios.suffix(3).allSatisfy({abs($0-stable)<0.04}) else{
                throw Issue("Missing lift, squash, rebound or stable end "+id)
            }
        }
    }
    d.trackTile(.init(x:d.region.midX,y:d.region.midY))
    guard store.toolbar.focus==nil else{throw Issue("Hover stuck")}
    let file=URL(fileURLWithPath:"toolbar.gif")
    guard let dest=CGImageDestinationCreateWithURL(file as CFURL,"com.compuserve.gif" as CFString,frames.count,nil) else{throw Issue("No GIF encoder")}
    CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for (i,frame) in frames.enumerated() {
        let delay:Double=i%28==0 ? 0.18:i%28==9 ? 0.22:i%28==27 ? 0.22:0.03
        CGImageDestinationAddImage(dest,frame,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:delay]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(dest) else{throw Issue("GIF write failed")}
    print("Toolbar hover, click, repeated press and return verified")
}
