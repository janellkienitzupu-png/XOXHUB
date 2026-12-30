import AppKit
import SwiftUI

struct Edge {
    var last:CGPoint?
    var leftAt:TimeInterval?
    var revealUntil:TimeInterval?
    mutating func reveal(at time:TimeInterval) {
        revealUntil=time+10
        leftAt=nil
    }
    mutating func check(pos:CGPoint,frame:CGRect,width:CGFloat,visible:Bool,time:TimeInterval,held:Bool)->Int {
        defer {last=pos}
        let top=frame.maxY
        if visible {
            if frame.insetBy(dx:-5,dy:-6).contains(pos) {leftAt=nil;revealUntil=nil}
            else if held || time < (revealUntil ?? 0) {leftAt=nil}
            else if let leftAt { if time-leftAt>0.26 {return -1} }
            else {leftAt=time}
            return 0
        }
        leftAt=nil;revealUntil=nil
        guard !held,let last,last.y<top-3,pos.y>=top-3,pos.y<=top+0.1,abs(pos.x-frame.midX)<=width/2 else {return 0}
        return 1
    }
}
final class Floating:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    init(_ rect:NSRect) {
        super.init(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isFloatingPanel=true;isReleasedWhenClosed=false;hidesOnDeactivate=false
        isOpaque=false;backgroundColor = .clear;hasShadow=true;acceptsMouseMovedEvents=true
        collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        level=NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue+3)
        animationBehavior = .none
        ignoresMouseEvents=false
        isMovable=false
    }
}
final class Content<V:View>:NSHostingView<V> {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
}

final class Desktop:NSObject,NSApplicationDelegate {
    let store=Store()
    var panel:Floating?
    var toast:Floating?
    let panelLight=HaloWindow(.island)
    let toastLight=HaloWindow(.toast)
    func syncLights(){
        panelLight.update(panel,enabled:visible && store.glow,style:store.style)
        toastLight.update(toast,enabled:store.glow,style:store.style)
    }
    var editor:NSWindow?
    var edge=Edge()
    var region=CGRect.zero
    var target:CGFloat=190
    var visible=false
    var motion:Timer?
    var second:Timer?
    var pulse:Timer?
    var sequence=0
    var queue=[(Event,Bool)]()
    var screen:NSScreen? {NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}) ?? NSScreen.main}
    // Login launches stay hidden. Finder, Spotlight and an alias open the
    // overview, including when this accessory app already has a running process.
    private var backgroundLaunch=false
    func applicationWillFinishLaunching(_ n:Notification) {
        backgroundLaunch=Self.launchInBackground()
    }
    private static func launchInBackground()->Bool {
        let event=NSAppleEventManager.shared().currentAppleEvent
        let kind=event?.paramDescriptor(forKeyword:AEKeyword(keyAEPropData))?.enumCodeValue
        return CommandLine.arguments.contains("--background")
            || kind==keyAELaunchedAsLogInItem || kind==keyAELaunchedAsServiceItem
    }
    func revealOverview() {
        if let editor,editor.isVisible {editor.makeKeyAndOrderFront(nil);return}
        if !visible {show()} else {store.clock();store.refresh()}
        store.expand(true)
        edge.reveal(at:ProcessInfo.processInfo.systemUptime)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if panel != nil {revealOverview()}
        return false
    }
    func applicationDidFinishLaunching(_ n:Notification){
        guard NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "io.github.janellkienitzupu-png.XOXHUB").filter({$0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated}).isEmpty else {NSApp.terminate(nil);return}
        store.lighting={ [weak self] in self?.syncLights() }
        store.popup={ [weak self] e,test in self?.enqueue(e,test) }
        store.close={ [weak self] in self?.hide() }
        store.input={ [weak self] index,old in self?.presentEditor(index,old) }
        let menu=NSMenu()
        let item=NSMenuItem();menu.addItem(item)
        let appMenu=NSMenu();item.submenu=appMenu
        appMenu.addItem(withTitle:"退出应用",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenuItem();menu.addItem(edit)
        let actions=NSMenu(title:"编辑");edit.submenu=actions
        for (label,method,key) in [("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a"),("关闭","performClose:","w")] {
            actions.addItem(withTitle:label,action:NSSelectorFromString(method),keyEquivalent:key)
        }
        NSApp.mainMenu=menu
        store.bootstrap()
        layout()
        NotificationCenter.default.addObserver(self,selector:#selector(layout),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        let timer=Timer(timeInterval:0.055,repeats:true){[weak self] _ in self?.check()}
        timer.tolerance=0.012;RunLoop.main.add(timer,forMode:.common);motion=timer
        let ticks=Timer(timeInterval:1,repeats:true){[weak self] _ in
            guard let self else{return}
            self.store.clock(visible:self.visible)
        }
        RunLoop.main.add(ticks,forMode:.common);second=ticks
        pulse=Timer.scheduledTimer(withTimeInterval:5,repeats:true){[weak self] _ in self?.store.refresh()}
        pulse?.tolerance=0.6
        if !backgroundLaunch && !Self.launchInBackground() {revealOverview()}
        let request=support.appendingPathComponent("ConnectOnce")
        if (try? String(contentsOf:request,encoding:.utf8))=="grok claude" {
            try? files.removeItem(at:request)
            DispatchQueue.main.async { [weak self] in
                guard let self else {return}
                let screen=self.screen?.visibleFrame ?? .zero
                for (index,s) in [Service.grok,Service.claude].enumerated() {
                    let portal=self.store.portal(s)
                    let w=max(680,min(900,floor(screen.width/2)-12))
                    let h=min(screen.height-80,740)
                    portal.window.setFrame(NSRect(x:screen.midX + (index==0 ? -w-4:4),y:screen.midY-h/2,width:w,height:h),display:false)
                    portal.open()
                }
            }
        }
    }
    @objc func wake(){layout();store.clock();store.refresh(force:true)}
    @objc func layout(){
        sequence+=1
        panelLight.motion.stop()
        panelLight.stop()
        panel?.orderOut(nil);visible=false;edge=Edge()
        guard let screen else{return}
        let inset=max(6,screen.safeAreaInsets.top)
        store.expanded=false;store.editing=nil;store.hoveredIndex=nil
        let w=miniSize.width+22,h=miniSize.height+inset
        var mid=screen.frame.midX
        if let left=screen.auxiliaryTopLeftArea,let right=screen.auxiliaryTopRightArea,right.minX>left.maxX {
            mid=(left.maxX+right.minX)/2
            target=max(155,min(right.minX-left.maxX+14,260))
        } else {target=184}
        region=NSRect(x:round(mid-w/2),y:screen.frame.maxY-h,width:w,height:h)
        let p=Floating(region)
        let host=IslandContainer(frame:NSRect(origin:.zero,size:region.size),store:store,inset:inset,motion:panelLight.motion)
        store.resize={ [weak self] expanded in self?.fit(expanded) }
        p.contentView=host
        p.setFrame(region,display:false)
        panel=p
        positionToast()
    }
    func fit(_ expanded:Bool) {
        guard let screen,let panel else{return}
        let size=store.currentSize
        let w=size.width+22,h=size.height+max(6,screen.safeAreaInsets.top)
        region=NSRect(x:round(region.midX-w/2),y:screen.frame.maxY-h,width:w,height:h)
        panel.setFrame(region,display:true)
        (panel.contentView as? IslandContainer)?.place()
        if visible {panelLight.update(panel,enabled:store.glow,style:store.style)}
        panel.invalidateShadow()
        positionToast()
        edge.leftAt=nil
    }
    // Hit testing uses the fixed top edge so growing the panel never shifts the icon under the mouse.
    func trackTile(_ pos:CGPoint) {
        guard visible,store.editing==nil,let screen else{return}
        let x=pos.x-region.midX
        let y=screen.frame.maxY-max(6,screen.safeAreaInsets.top)-pos.y
        if store.expanded {
            store.toolbar.track(x:x,y:y)
            return
        }
        if y<miniSize.height {
            let cell=y<0 ? nil:store.lineup.row.columns.first{$0.left<=x && x<$0.right}
            let lean=cell.map{2*(x-$0.left)/$0.width-1} ?? 0
            store.hoverTile(cell?.id,lean:lean)
        }
    }
    func check(){
        let pos=NSEvent.mouseLocation
        let action=edge.check(pos:pos,frame:region,width:target,visible:visible,time:ProcessInfo.processInfo.systemUptime,held:NSEvent.pressedMouseButtons != 0)
        if action==1 && editor?.isVisible != true {show()}
        if action == -1 {hide()}
        if visible && action==0 {trackTile(pos)}
    }
    func show(){
        guard let panel,!visible else{return}
        sequence+=1;visible=true;edge.leftAt=nil
        store.clock();store.expand(false);store.refresh()
        panelLight.motion.prepare(reduced:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        panel.alphaValue=1
        panel.setFrame(region,display:true)
        panel.orderFrontRegardless()
        panelLight.update(panel,enabled:store.glow,style:store.style)
        panelLight.motion.play()
    }
    func hide(){
        guard let panel,visible else{return}
        sequence+=1;let seq=sequence;visible=false;edge.revealUntil=nil
        panelLight.motion.stop()
        panelLight.stop()
        positionToast()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {panel.orderOut(nil);return}
        NSAnimationContext.runAnimationGroup{ctx in
            ctx.duration=0.14;ctx.timingFunction=CAMediaTimingFunction(name:.easeIn)
            panel.animator().alphaValue=0
        } completionHandler: { [weak self] in if self?.sequence==seq {panel.orderOut(nil)} }
    }
    func enqueue(_ evt:Event,_ test:Bool) {
        if evt.needsApproval && !test {
            let next=queue.firstIndex{!$0.0.needsApproval} ?? queue.endIndex
            queue.insert((evt,test),at:next)
        } else {queue.append((evt,test))}
        displayNext()
    }
    var toastFrame:NSRect {
        let height=toastSize.height
        let top=visible ? region.minY-6 : (screen?.visibleFrame.maxY ?? region.maxY)-5
        return NSRect(x:round(region.midX-toastSize.width/2),y:floor(top-height),width:toastSize.width,height:height)
    }
    func positionToast() {
        toast?.setFrame(toastFrame,display:true)
        if toast != nil {toastLight.update(toast,enabled:store.glow,style:store.style)}
    }
    func displayNext(){
        guard toast==nil,!queue.isEmpty,screen != nil else{return}
        let (evt,test)=queue.removeFirst()
        let r=toastFrame
        let win=Floating(r);toast=win
        let motion=toastLight.motion
        motion.prepare(reduced:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        win.contentView=Content(rootView:Toast(event:evt,test:test,motion:motion){ [weak self,weak win] in
            guard let self,let win else{return}
            self.endToast(win)
            if !test {self.store.visit(evt)}
        })
        win.setFrame(r,display:false);win.orderFrontRegardless()
        toastLight.update(win,enabled:store.glow,style:store.style)
        motion.play()
        let seconds:Double = test ? 5 : evt.needsApproval ? 10 : evt.service == .codex ? 8:5
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds){[weak self,weak win] in if let win {self?.endToast(win)}}
    }
    func endToast(_ win:Floating) {
        guard win===toast else{return}
        toastLight.motion.stop()
        toastLight.stop()
        win.orderOut(nil);toast=nil;displayNext()
    }
}
