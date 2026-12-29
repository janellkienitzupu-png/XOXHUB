import AppKit
import ImageIO

// Record the live test panel rather than synthesizing a separate preview.
// Only the pointer coordinates are simulated. Capture stays within this app.
@MainActor func checkHoverBounce()throws {
    NSApplication.shared.setActivationPolicy(.accessory)
    let desktop=Desktop()
    let store=desktop.store
    for s in Service.allCases {store.last[s]=Date()}
    store.lineup.put(.empty,at:2)
    if let idx=CommandLine.arguments.firstIndex(of:"--snapshot"),idx+1<CommandLine.arguments.count {
        let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[idx+1]))
        for snap in try JSONDecoder().decode([Snapshot].self,from:data){store.values[snap.provider]=snap}
    }
    desktop.layout()
    let frame=desktop.region
    for y in [frame.maxY-12,frame.maxY] {
        let action=desktop.edge.check(pos:CGPoint(x:frame.midX,y:y),frame:frame,width:desktop.target,
                                      visible:desktop.visible,time:ProcessInfo.processInfo.systemUptime,held:false)
        if action==1 {desktop.show()}
    }
    guard desktop.visible else{throw Issue("Top edge did not open panel")}
    defer {desktop.hide()}
    guard let panel=desktop.panel else{throw Issue("No test panel")}
    try recordDrop(desktop,panel)
    let initial=panel.frame
    let height=initial.height+countdownHeight+Rim.margin
    let anchor=CGPoint(x:initial.midX-66.5,y:initial.minY+miniSize.height-14)
    var frames=[NSBitmapImageRep]()
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<96 {
        if i>=14 && i<50 {desktop.trackTile(anchor)}
        if i==50 {desktop.trackTile(CGPoint(x:initial.midX,y:anchor.y))}
        if i==82 {desktop.trackTile(CGPoint(x:initial.midX,y:initial.maxY-1))}
        guard desktop.panelLight.motion.elapsed==NotchDrop.duration else{throw Issue("Repeated entry on hover")}
        let deadline=start+Double(i+1)*0.03
        LightingChecks.pump(max(0.001,deadline-ProcessInfo.processInfo.systemUptime))
        let (frame,_,_)=try LightingChecks.capture(desktop.panelLight,minHeight:height)
        frames.append(frame)
    }
    guard store.hoveredIndex==nil,panel.frame==initial else{throw Issue("Hover did not settle")}
    desktop.hide()
    let url=URL(fileURLWithPath:"hover.gif")
    guard let dest=CGImageDestinationCreateWithURL(url as CFURL,"com.compuserve.gif" as CFString,frames.count,nil) else{throw Issue("GIF writer")}
    CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    let scale=CGFloat(frames[0].pixelsWide)/(initial.width+2*Rim.margin)
    let center=CGFloat(frames[0].pixelsWide)/2-66.5*scale
    let top=(initial.height-miniSize.height)*scale
    var ratios=[Double]()
    for (i,frame) in frames.enumerated() {
        guard let cg=frame.cgImage else{throw Issue("Missing frame")}
        CGImageDestinationAddImage(dest,cg,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.03]] as CFDictionary)
        if i>=14 && i<50 {
            var box=CGRect.null
            for y in Int(top-scale)..<Int(top+24*scale) {
                for x in Int(center-15*scale)..<Int(center+15*scale) {
                    guard let c=frame.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          c.blueComponent>0.68,c.blueComponent>c.redComponent+0.12 else{continue}
                    box=box.union(CGRect(x:x,y:y,width:1,height:1))
                }
            }
            guard box.height>16*scale && box.width>16*scale else{throw Issue("Icon slipped outside its slot")}
            ratios.append(box.width/box.height)
            if i<29 {print((i-13)*30,"ms",box.size)}
        }
        if [13,14,15,17,18,21,27,37,51,54,65].contains(i) {
            try frame.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"frame-\(i).png"))
        }
    }
    guard CGImageDestinationFinalize(dest) else{throw Issue("GIF finalize")}
    let steady=ratios.suffix(14)
    guard let final=steady.last,final>0,steady.allSatisfy({abs($0-final)<0.03}) else{throw Issue("Hover continued moving")}
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        guard ratios.prefix(6).contains(where:{$0>final+0.06}),ratios.prefix(10).contains(where:{$0<final-0.035}) else{throw Issue("Missing squash or rebound")}
    }
    print("Live animation and stationary hold passed")
}

@MainActor private func recordDrop(_ d:Desktop,_ panel:Floating)throws {
    let initial=panel.frame
    let start=ProcessInfo.processInfo.systemUptime
    var heights=[CGFloat]()
    var frames=[NSBitmapImageRep]()
    for i in 0...41 {
        if i>0 {LightingChecks.pump(max(0.001,start+Double(i)*0.02-ProcessInfo.processInfo.systemUptime))}
        let (frame,_,scale)=try LightingChecks.capture(d.panelLight)
        frames.append(frame)
        let front=try LightingChecks.bitmap(panel)
        let bottom=(0..<front.pixelsHigh).last{(front.colorAt(x:front.pixelsWide/2,y:$0)?.alphaComponent ?? 0)>0.4}
        heights.append(CGFloat((bottom ?? -1)+1)/scale)
        guard panel.frame==initial,!panel.isKeyWindow,d.panelLight.window?.frame==Rim.island.frame(around:initial) else{throw Issue("Moving activation region")}
    }
    print("Drop heights",heights)
    let url=URL(fileURLWithPath:"drop.gif")
    guard let dest=CGImageDestinationCreateWithURL(url as CFURL,"com.compuserve.gif" as CFString,frames.count,nil) else{throw Issue("No GIF encoder")}
    CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for (i,frame) in frames.enumerated() {
        guard let cg=frame.cgImage else{throw Issue("Missing frame")}
        let delay:Double=i==0 ? 0.35:i==frames.count-1 ? 1.15:0.02
        CGImageDestinationAddImage(dest,cg,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:delay]] as CFDictionary)
        if [0,3,5,7,9,10,14,15,19,23,27,30,33,40].contains(i){
            try frame.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"drop-\(i).png"))
        }
    }
    guard CGImageDestinationFinalize(dest) else{throw Issue("Drop GIF failed")}
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        guard let full=heights.last,heights[0]<full-20 else{throw Issue("Missing drop")}
        let peaks=[12...17,21...25,28...32].map{full-(heights[$0].min() ?? full)}
        print("Measured rebounds in points",peaks)
        guard peaks[0]>peaks[1],peaks[1]>peaks[2],peaks[2]>=1,
              [9...11,18...20,26...28].allSatisfy({(heights[$0].max() ?? 0)>=full-1.5}),
              heights.suffix(6).allSatisfy({abs($0-full)<0.5}) else{throw Issue("Missing three diminishing rebounds or settlement")}
    }
}
