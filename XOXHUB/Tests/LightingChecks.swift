import AppKit
import SwiftUI

// Exercise the notification and settings windows through the store's live event
// path, then inspect the pixels produced by the actual attached hosting views.
@MainActor enum LightingChecks {
    static func pump(_ seconds:Double){RunLoop.current.run(until:Date().addingTimeInterval(seconds))}
    // Deliver a click only to this process's test panel. Coordinates are in
    // window points from the bottom, independent of the screen's notch height.
    static func click(_ panel:Floating,x:CGFloat,y:CGFloat)throws {
        let p=CGPoint(x:panel.frame.width/2+x,y:y)
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            guard let event=NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:type == .leftMouseDown ? 1:0) else{throw Issue("missing button event")}
            NSApp.sendEvent(event)
            if type == .leftMouseDown {pump(0.045)}
        }
    }
    static func bitmap(_ win:Floating)throws->NSBitmapImageRep {
        guard let host=win.contentView,win.isVisible,let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds) else{throw Issue("no visible pixels")}
        host.cacheDisplay(in:host.bounds,to:rep)
        return rep
    }
    static func capture(_ light:HaloWindow,minHeight:CGFloat=0)throws->(NSBitmapImageRep,NSBitmapImageRep,CGFloat) {
        guard let glow=light.window,let owner=glow.parent as? Floating else{throw Issue("No attached light")}
        let rep=try bitmap(glow)
        let front=try bitmap(owner)
        let scale=CGFloat(rep.pixelsWide)/glow.frame.width
        let height=max(rep.pixelsHigh,Int((minHeight*scale).rounded()))
        let pad=CGFloat(height-rep.pixelsHigh)
        let output=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:rep.pixelsWide,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let area=CGRect(x:0,y:0,width:rep.pixelsWide,height:height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:output)
        NSColor(white:0.09,alpha:1).setFill();area.fill()
        rep.draw(in:CGRect(x:0,y:pad,width:CGFloat(rep.pixelsWide),height:CGFloat(rep.pixelsHigh)),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:false,hints:nil)
        front.draw(in:CGRect(x:(owner.frame.minX-glow.frame.minX)*scale,y:pad+(owner.frame.minY-glow.frame.minY)*scale,width:owner.frame.width*scale,height:owner.frame.height*scale),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:false,hints:nil)
        NSGraphicsContext.restoreGraphicsState()
        return (output,rep,scale)
    }
    static func inspect(_ light:HaloWindow,_ expected:LightingStyle,_ label:String,secondFrame:Bool=false)throws {
        let (output,rep,scale)=try capture(light)
        let name=label+"-"+expected.rawValue
        if CommandLine.arguments.contains("--lighting-qa") {
            guard let png=output.representation(using:.png,properties:[:]) else{throw Issue("PNG encoding failed")}
            try png.write(to:URL(fileURLWithPath:name+".png"))
        }
        // Ignore the center, including the selected swatch. Only count pixels
        // where the attached glow is visible outside the opaque content.
        var reds=0,blues=0,teal=0,violet=0,gold=0,lit=0
        for y in stride(from:0,to:rep.pixelsHigh,by:2){
            for x in stride(from:0,to:rep.pixelsWide,by:2) {
                let dx=min(CGFloat(x),CGFloat(rep.pixelsWide-1-x))/scale
                let dy=min(CGFloat(y),CGFloat(rep.pixelsHigh-1-y))/scale
                if dx>Rim.margin+13 && dy>Rim.margin+2 {continue}
                guard let c=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent>0.09,
                      let visible=output.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                      max(visible.redComponent,visible.greenComponent,visible.blueComponent)>0.12 else{continue}
                let r=c.redComponent,g=c.greenComponent,b=c.blueComponent
                lit+=1
                if r>b+0.25 {reds+=1}
                if r>b+0.25 && g>b+0.20 && r>g {gold+=1}
                if b>r+0.25 {blues+=1}
                if b>r+0.25 && g>r+0.22 {teal+=1}
                if b>g+0.25 && r>g+0.14 {violet+=1}
            }
        }
        print(name,"lit",lit,"gold",gold,"red",reds,"blue",blues,"cyan",teal,"violet",violet)
        let matches:Bool
        switch expected {
        case .amber: matches=gold>lit/2 && blues==0 && violet==0
        case .ice: matches=teal>lit/2 && reds==0
        case .pearl: matches=blues>lit/3 && teal<lit/10 && reds==0
        case .neon: matches=reds>5 && blues>5
        }
        // Neon travels past the open top edge. Sample a later frame if its
        // warm or blue band is out of view during the first capture.
        if expected == .neon && !matches && !secondFrame && light.rim == .island {
            pump(Rim.period/8)
            try inspect(light,expected,label,secondFrame:true)
            return
        }
        guard lit>40 && matches else{throw Issue("Unexpected visible rim colors: "+name)}
    }
    // Check the non-key panel's rendered pixels, independent of the binding.
    // Sample the moving lens and the empty side away from contrast symbols.
    static func checkSwitch(_ panel:Floating,x:CGFloat,y:CGFloat,on:Bool)throws {
        let rep=try bitmap(panel)
        let scale=CGFloat(rep.pixelsWide)/panel.frame.width
        func color(_ dx:CGFloat)throws->NSColor {
            let column=Int((panel.frame.width/2+x+dx)*scale)
            let row=Int((panel.frame.height-y)*scale)
            guard let pixel=rep.colorAt(x:column,y:row)?.usingColorSpace(.sRGB) else{throw Issue("switch pixel unavailable")}
            return pixel
        }
        let thumb=try color(on ? 8:-8)
        let track=try color(on ? -13:13)
        let blue=thumb.blueComponent>0.75 && thumb.blueComponent>thumb.greenComponent+0.12 && thumb.blueComponent>thumb.redComponent+0.24
        let silver=abs(thumb.redComponent-thumb.blueComponent)<0.15 && thumb.redComponent>0.63
        let glass=on ? track.greenComponent>0.5:track.greenComponent<0.46
        guard (on ? blue:silver),glass else{
            throw Issue("Glass lens or track mismatch at \(x), \(y): \(track), \(thumb)")
        }
    }
    static func run()throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let defaults=UserDefaults.standard
        let old=defaults.object(forKey:"lightingStyle"),off=defaults.object(forKey:"noGlow")
        let quiet=defaults.object(forKey:"quiet")
        defer {defaults.set(old,forKey:"lightingStyle");defaults.set(off,forKey:"noGlow");defaults.set(quiet,forKey:"quiet")}
        let d=Desktop()
        for s in Service.allCases {d.store.last[s]=Date()}
        d.store.style = .pearl;d.store.glow=true
        d.store.alerts=true;d.store.autoStart=false
        d.store.lighting={ [weak d] in d?.syncLights() }
        d.layout();d.show();d.store.expand(true);d.store.page=3
        pump(0.35)
        try inspect(d.panelLight,.pearl,"start")
        guard let panel=d.panel else{throw Issue("No panel")}
        try checkSwitch(panel,x:-22,y:137,on:true)
        try checkSwitch(panel,x:109,y:137,on:false)
        try checkSwitch(panel,x:-56,y:113,on:true)
        // Flip only the in-memory login indicator. Never register a login item
        // or write a provider's hook settings from the test executable.
        d.store.autoStart=true
        try click(panel,x:-22,y:137)
        pump(0.24)
        guard !d.store.alerts else{throw Issue("alert switch did not turn off")}
        try checkSwitch(panel,x:-22,y:137,on:false)
        try checkSwitch(panel,x:109,y:137,on:true)
        try inspect(d.panelLight,.pearl,"reversed")
        d.store.autoStart=false
        try click(panel,x:-22,y:137)
        pump(0.24)
        guard d.store.alerts else{throw Issue("alert switch did not turn on")}
        try checkSwitch(panel,x:-22,y:137,on:true)
        d.enqueue(Event.example,true)
        for s in [LightingStyle.amber,.ice,.neon,.pearl,.amber] {
            let index=LightingStyle.allCases.firstIndex(of:s)!
            try click(panel,x:(CGFloat(index)-1.5)*65,y:82)
            pump(0.28)
            print("clicked",s.label,"active",d.store.style.label)
            guard d.store.style==s,LightingStyle.saved()==s else{throw Issue("button did not select "+s.label)}
            try inspect(d.panelLight,s,"settings")
            try inspect(d.toastLight,s,"toast")
        }
        try click(panel,x:-60,y:115)
        pump(0.25)
        guard !d.store.glow,d.panelLight.window==nil,d.toastLight.window==nil else{throw Issue("lights not disabled")}
        try checkSwitch(panel,x:-56,y:113,on:false)
        try click(panel,x:97.5,y:82)
        pump(0.25)
        try inspect(d.panelLight,.amber,"reenabled")
        try checkSwitch(panel,x:-56,y:113,on:true)
        print("Both track colors and thumb positions verified on all three preference switches")
        try inspect(d.toastLight,.amber,"reenabled-toast")
        if let win=d.toast{d.endToast(win)}
        if let idx=CommandLine.arguments.firstIndex(of:"--snapshot"),idx+1<CommandLine.arguments.count {
            let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[idx+1]))
            for snapshot in try JSONDecoder().decode([Snapshot].self,from:data){d.store.values[snapshot.provider]=snapshot}
        }
        d.store.expand(false);pump(0.22)
        try inspect(d.panelLight,.amber,"mini")
        let mini=d.region
        let y=mini.minY+miniSize.height-14
        var centerTime:Date?
        for (offset,name) in [(-75,"hover"),(-55,"tilt"),(-25,"antigravity"),(25,"claude"),(75,"grok")] {
            d.trackTile(CGPoint(x:mini.midX+CGFloat(offset),y:y))
            pump(0.31)
            guard d.store.hoveredIndex==d.store.lineup.row.hit(CGFloat(offset)),
                  d.region.height==mini.height+countdownHeight,d.region.width==mini.width,
                  d.region.maxY==mini.maxY else{throw Issue("hover changed target geometry")}
            if name=="hover" {centerTime=d.store.now}
            if name=="tilt" {
                guard d.store.hoverLean>0.5,centerTime==d.store.now else{throw Issue("tilt restarted countdown")}
            }
            try inspect(d.panelLight,.amber,name)
        }
        d.trackTile(CGPoint(x:mini.midX,y:mini.maxY-1))
        pump(0.32)
        guard d.store.hoveredIndex==nil,d.region==mini else{throw Issue("hover not cleared")}
        try inspect(d.panelLight,.amber,"leave")
        d.store.lineup.put(.empty,at:2)
        pump(0.2)
        try inspect(d.panelLight,.amber,"three")
        d.trackTile(CGPoint(x:mini.midX-67,y:y))
        pump(0.32)
        guard d.store.hovered == .codex else{throw Issue("wrong hover with three icons")}
        try inspect(d.panelLight,.amber,"three-hover")
        d.trackTile(CGPoint(x:mini.midX,y:mini.maxY-1))
        d.store.lineup=Lineup()
        for (i,item) in Shortcut.presets.enumerated(){d.store.lineup.put(.link(item),at:i+4)}
        d.trackTile(CGPoint(x:mini.midX+87,y:y))
        pump(0.32)
        guard d.store.hoveredIndex==7 else{throw Issue("wrong hover with eight icons")}
        try inspect(d.panelLight,.amber,"eight-hover")
        d.trackTile(CGPoint(x:mini.midX,y:mini.maxY-1))
        d.store.lineup=Lineup()
        d.hide();pump(0.2);d.show();pump(0.3)
        try inspect(d.panelLight,.amber,"reopen")
        d.hide();pump(0.25)
        let next=Desktop()
        guard next.store.glow,next.store.style == .amber else{throw Issue("lighting preferences did not persist")}
        for s in Service.allCases {next.store.last[s]=Date()}
        next.layout();next.show();pump(0.25)
        try inspect(next.panelLight,.amber,"restored")
        next.hide();pump(0.2)
        print("Lighting buttons, window colors and saved preferences verified")
    }
}
