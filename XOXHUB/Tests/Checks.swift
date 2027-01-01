import AppKit
import SwiftUI
import Foundation

func runTests()throws {
    var n=0
    func check(_ v:Bool,_ label:String) {
        if !v {print("FAIL",label);exit(1)}
        n+=1
    }
    check(Agent.builtin(.agy).title=="Antigravity" && TaskInfo.label(.agy)=="Antigravity","consistent Antigravity label")
    try testGravity(check)
    try testAlerts(check)
    try testResetSources(check)
    try testNoticeParsing(check)
    try testTransport(check)
    try testResetMonitoring(check)
    try testRecentNotices(check)
    try testResetResolution(check)
    try testGrantUpgrade(check)
    try testDiscoveryUpgrade(check)
    try testMeaning(check)
    let c=ReadQuota.codex(["rateLimits":["primary":["usedPercent":3,"windowDurationMins":10080,"resetsAt":1799114752]]])
    check(c?.primary?.percent=="97%" && c?.primary?.name=="每周","weekly primary")
    check(c?.primary?.reset==Date(timeIntervalSince1970:1799114752),"unix time")
    check(ReadQuota.codex(["rateLimits":["primary":["usedPercent":105]]])==nil,"bounds")
    let agy=ReadQuota.agy(["command":["data":["groups":[["name":"Gemini Models","buckets":[["remaining_fraction":1,"window":"weekly"],["remaining_fraction":0.29,"window":"5h","reset_time":"2026-12-29T07:28:47Z"]]]]]]])
    check(agy?.primary?.percent=="29%" && agy?.cells.first?.reset == nil,"per model, unknown time")
    check(ReadQuota.claude(["rate_limits":["five_hour":["used_percentage":17.0,"resets_at":1799114752]]])?.primary?.percent=="83%","status line")
    let now=instant("2026-12-29T04:20:00Z")!
    let claude=OfficialText.parse("Current session\nResets in 2 hr 30 min\n32% used\nWeekly limits\nAll models\nResets Fri 8:00 PM\n50% used\nExtra usage\n95% used",service:.claude,now:now)
    check(claude?.cells.count==2 && claude?.cells.first?.percent=="68%","Claude usage")
    check(claude?.cells.first?.reset==now.addingTimeInterval(9000),"relative time")
    check(claude?.cells.last?.reset.map{fmt($0,"EEE HH:mm")}=="周五 20:00","weekday time")
    let grok=OfficialText.parse("Weekly usage\n18% used\nResets Jan 3, 2027",service:.grok,now:now)
    check(grok?.cells.first?.percent=="82%" && grok?.cells.first?.dayOnly==true,"Grok date only")
    let chinese=OfficialText.parse("每周用量\n剩余 78%\n重置时间 1月4日 10:05",service:.grok,now:now)
    check(chinese?.cells.first?.percent=="78%" && chinese?.cells.first?.reset.map{fmt($0,"yyyyMMdd HH:mm")}=="20270104 10:05","Chinese year rollover")
    check(OfficialText.parse("Context window 30% used\nExtra usage 90% used",service:.claude)==nil,"no context confusion")
    check(OfficialText.parse("Weekly usage\n25%\nResets Jan 3",service:.grok,now:now)==nil,"ambiguous percent")
    check(Bucket(name:"x",left:0,reset:now).expired(now),"expiry")
    check(!Link.shouldNotify(.agy,["fullyIdle":false]),"async")
    check(!Link.shouldNotify(.agy,["terminationReason":"ERROR"]),"error")
    check(!Link.shouldNotify(.agy,["terminationReason":"USER_CANCELED"]),"cancel")
    check(!Link.shouldNotify(.agy,["rootConversationId":"a","conversationId":"b"]),"child")
    check(Link.shouldNotify(.agy,["fullyIdle":true,"terminationReason":"NO_TOOL_CALL","workspacePaths":["/apps/调色台"],"lastUserInput":"调整亮度"]),"finished")
    check(!Link.shouldNotify(.claude,["agent_id":"s"]),"Claude child")
    let tmp=URL(fileURLWithPath:"/private/tmp/tide-test-"+UUID().uuidString)
    defer {try? files.removeItem(at:tmp)}
    for s in Service.allCases {
        let original:Dict=["unrelated":true,"hooks":["Stop":[["hooks":[["type":"command","command":"existing"]]]]],"statusLine":["type":"command","command":"existing"]]
        try save(JSONSerialization.data(withJSONObject:original),to:Link.location(s,root:tmp))
        try Link.change(s,enable:true,root:tmp)
        try Link.change(s,enable:true,root:tmp)
        check(Link.enabled(s,root:tmp),s.title+" enabled")
        try Link.change(s,enable:false,root:tmp)
        let after=try Link.config(s,root:tmp)
        check(NSDictionary(dictionary:original).isEqual(to:after),s.title+" preserved")
    }
    var ed=Edge()
    let r=CGRect(x:100,y:500,width:480,height:500)
    func move(_ x:CGFloat,_ y:CGFloat,_ t:Double,_ show:Bool=false)->Int {
        ed.check(pos:CGPoint(x:x,y:y),frame:r,width:180,visible:show,time:t,held:false)
    }
    check(move(50,940,0)==0 && move(50,1000,0.1)==0 && move(340,1000,0.2)==0,"horizontal entry ignored")
    check(move(340,960,0.3)==0 && move(340,999,0.4)==1,"upward")
    check(move(340,530,0.5,true)==0 && move(340,420,0.6,true)==0 && move(340,420,0.9,true)==(-1),"hide delay")
    let mock=Store()
    mock.now=now
    ed.reveal(at:1)
    check(move(25,650,1.1,true)==0 && move(25,650,5,true)==0,"desktop launch holds overview")
    check(move(250,850,5.1,true)==0 && ed.revealUntil==nil,"hover takes over after desktop launch")
    check(move(20,650,5.2,true)==0 && move(20,650,5.5,true)==(-1),"leave after desktop entry")
    ed.reveal(at:10)
    check(move(0,650,19.99,true)==0 && move(0,650,20.01,true)==0 && move(0,650,20.4,true)==(-1),"unattended launch returns to hidden")
    check(Service.allCases == [.codex,.agy,.claude,.grok],"stable four-column order")
    check(TileReading(.claude,store:mock).value=="待连接","no fabricated usage")
    mock.values=[.codex:c!,.agy:agy!,.claude:claude!,.grok:grok!]
    check(Service.allCases.map{TileReading($0,store:mock).value}==["97%","29%","68%","82%"],"four independent percentages")
    mock.now=now.addingTimeInterval(99999)
    check(TileReading(.agy,store:mock).value=="待更新","expired quota")
    for service in Service.allCases {
        mock.showService(service)
        check(mock.expanded && mock.detail==service,"direct detail from tile")
        mock.expand(false)
        check(!mock.expanded && mock.detail==nil,"returns to four columns")
    }
    mock.now=now
    mock.values[.codex]=Snapshot(provider:.codex,source:"test",cells:[Bucket(name:"每周",left:54,reset:now.addingTimeInterval(90061))],updated:now)
    check(ResetReading(service:.codex,store:mock).time=="1天 01:01:01","full clock with days")
    mock.now=now.addingTimeInterval(1)
    check(ResetReading(service:.codex,store:mock).time=="1天 01:01:00","clock tick")
    mock.now=now.addingTimeInterval(90061)
    check(ResetReading(service:.codex,store:mock).time=="等待官方更新","clock expiry")
    check(TaskInfo.clean("密码 abc") == nil && TaskInfo.clean("api_key=secret123")==nil,"filtered credentials")
    check(TaskInfo.clean("已完成 **提醒** 和 [日期](https://example.com)。继续")=="已完成 提醒 和 日期","summary without markup")
    check(TaskInfo.folder("/Users/example/Documents/Codex/2026-12-30/https-example")==nil,"no generated folder name")
    let codexEvent=TaskInfo.codex(["cwd":"/Projects/潮汐"],["last_agent_message":"添加了重置提醒"],at:now)
    check(codexEvent.project=="潮汐" && codexEvent.info=="添加了重置提醒","project and work")
    check(Event.example.notificationText=="已添加图标长按替换和悬停倒计时" && Event.example.displayProject==nil,"brand-free example")
    for old in ["潮汐","Tide","XOXHUB","xoxhub.app"] {
        let event=Event(service:.codex,date:now,source:"Codex",project:old,work:"已更新"+old+"的界面")
        check(event.displayProject==nil && event.notificationText=="已更新应用的界面","no desktop name in alert")
    }
    let genuine=Event(service:.claude,date:now,source:"Claude Code",project:"调色台",work:"已导出项目")
    check(genuine.displayProject=="调色台" && genuine.notificationText=="调色台 · 已导出项目","project retained in description")
    for binary in ["Tide","XOXHUB"] {
        check(Link.isOurs(["command":"'/Applications/\(binary).app/Contents/MacOS/\(binary)' --finished agy;"],.agy),"recognise installed callback")
    }
    let web=TaskInfo.web(.grok,title:"产品研究 - Grok")
    check(web.info=="会话 · 产品研究" && web.headline=="生成结束","web title")
    check(TaskInfo.hook(.agy,["workspacePaths":["/a/b/团队看板"],"lastUserInput":"更改样式"]).info=="任务 · 更改样式","input only labeled as task")
    let page=Store()
    for service in Service.allCases {page.last[service]=Date()}
    page.lineupFile=tmp.appendingPathComponent("Home.json")
    page.now=now;page.values=mock.values
    check(page.lineup.valid && page.lineup.choices.count==4,"four builtins, four link presets")
    page.edit(2)
    check(page.editing==2 && page.currentSize.height==158,"picker for Claude")
    page.hoverTile(1)
    check(page.hovered==nil,"hover frozen while editing")
    let link=Agent.link(Shortcut.presets[0])
    check(page.put(link,at:2) && page.editing==nil && page.lineup.slots[2]==link,"replace Claude")
    check(page.lineup.choices.contains(.builtin(.claude)) && page.values[.claude] != nil,"connection retained")
    check(page.due.allSatisfy{$0.provider != .builtin(.claude)},"calendar respects home")
    check(Lineup.load(page.lineupFile!)==page.lineup,"home restored")
    page.edit(2);page.selectTile(0)
    check(page.lineup.slots[0]==link && page.lineup.slots[2] == .builtin(.codex),"swap")
    check(page.put(.empty,at:0),"remove")
    page.selectTile(0)
    check(page.editing==0 && page.lineup.choices.count==5,"add from plus")
    _=page.put(.builtin(.claude),at:0)
    check(page.lineup.slots[0] == .builtin(.claude),"restore builtin")
    for i in 0..<4 {_=page.put(.empty,at:i)}
    check(page.lineup.choices.count==8 && page.lineup.valid && Lineup.load(page.lineupFile!)==page.lineup,"recover empty lineup")
    for bad in ["","file:///tmp/tide","javascript:alert(0)","http://example.com","data:text/html,hi","https://a:b@example.org","https://","bad host.com"] {
        check(Shortcut.validate(bad)==nil,"reject unsafe or invalid link")
    }
    var draft=LinkDraft()
    draft.address="Example.com/agent";draft.percent="70%";draft.scheduled=true;draft.date=now.addingTimeInterval(3720)
    let manual=try draft.result(now:now)
    check(manual.name=="example.com" && manual.url.absoluteString=="https://example.com/agent" && manual.amount.percent=="70%","manual link")
    check(page.put(.link(manual),at:2) && page.due.count==1,"manual calendar")
    check(ResetReading(agent:.link(manual),store:page).time=="01:02:00","manual seconds")
    page.now=draft.date
    check(page.due.isEmpty && ResetReading(agent:.link(manual),store:page).time=="长按更新记录","manual expiration")
    draft.percent="110"
    check((try? draft.result(now:now))==nil,"reject bad percentage")
    draft.percent="";draft.date=now.addingTimeInterval(-1)
    check((try? draft.result(now:now))==nil,"reject past date")
    try Data("corrupt".utf8).write(to:page.lineupFile!)
    check(Lineup.load(page.lineupFile!)==Lineup(),"damaged config fallback")
    // Include gaps at either end and noncontiguous saved slots.
    for mask in 0..<16 {
        var lineup=Lineup()
        let kept=(0..<4).filter{mask & (1 << $0) != 0}
        for i in 0..<4 where !kept.contains(i){lineup.put(.empty,at:i)}
        let row=lineup.row
        check(row.columns.map(\.id)==(kept.isEmpty ? [0]:kept),"visible order \(mask)")
        check(row.columns.reduce(CGFloat(0)){$0+$1.width}==200 && row.columns.allSatisfy{abs($0.width-200/CGFloat(row.columns.count))<1},"full width \(mask)")
        check(row.columns.allSatisfy{row.hit($0.left+0.01)==$0.id && row.hit($0.right-0.01)==$0.id} && row.hit(-101)==nil && row.hit(100)==nil,"column edges \(mask)")
        check(lineup.overview.count==min(Lineup.capacity,kept.count+1),"one add action at most")
    }
    let progressive=Store()
    progressive.last=page.last
    var side:CGFloat=0
    for i in [2,0,3,1] {
        check(progressive.lineup.row.iconSize>side && progressive.currentSize==miniSize,"enlarge within fixed bounds")
        side=progressive.lineup.row.iconSize
        _=progressive.put(.empty,at:i)
    }
    progressive.selectTile(0)
    check(progressive.editing==0,"empty panel opens add")
    _=progressive.put(.builtin(.agy),at:0)
    progressive.edit(progressive.lineup.vacancy)
    _=progressive.put(.builtin(.grok),at:progressive.editing!)
    check(progressive.lineup.active==[0,1] && progressive.lineup.slots[0] == .builtin(.agy),"add without replacing")
    let builtins=Service.allCases.map(Agent.builtin)
    let allAgents=builtins+Shortcut.presets.map(Agent.link)
    let legacy=tmp.appendingPathComponent("old.json")
    try JSONEncoder().encode(["slots":[Agent.builtin(.agy),.empty,.builtin(.grok),.empty]]).write(to:legacy)
    let migrated=Lineup.load(legacy)
    check(migrated.active==[0,2] && migrated.slots[0] == .builtin(.agy) && migrated.vacancy==1,"legacy lineup, saved order and gaps")
    let adding=Store()
    adding.last=page.last
    adding.lineupFile=tmp.appendingPathComponent("adding.json")
    for i in 0..<4 {adding.lineup.put(.empty,at:i)}
    var previousSize:CGFloat=100
    for (i,agent) in allAgents.enumerated(){
        adding.edit(adding.lineup.vacancy)
        check(adding.editing==i && adding.put(agent,at:i),"add in order")
        let row=adding.lineup.row
        check(adding.currentSize==miniSize && row.iconSize<previousSize,"all icons shrink when adding")
        check(Lineup.load(adding.lineupFile!)==adding.lineup,"restore after adding")
        previousSize=row.iconSize
    }
    check(adding.lineup.vacancy==nil && adding.lineup.choices.isEmpty,"all eight visible")
    for mask in 0..<256 {
        var lineup=adding.lineup
        let kept=(0..<8).filter{mask & (1 << $0) != 0}
        for i in 0..<8 where !kept.contains(i){lineup.put(.empty,at:i)}
        let row=lineup.row
        let good=row.columns.allSatisfy{row.hit($0.left+0.01)==$0.id && row.hit($0.right-0.01)==$0.id && abs($0.width-200/CGFloat(row.columns.count))<1}
        check(good && row.columns.map(\.id)==(kept.isEmpty ? [0]:kept) && row.columns.reduce(CGFloat(0)){$0+$1.width}==200,"all home layouts")
    }
    for w in [CGFloat(238),308,296] {
        let size=CGSize(width:w,height:82)
        let arc=(0...200).map{LightField.angle(Double($0)/100,size)}
        check(zip(arc,arc.dropFirst()).allSatisfy{$0.0<$0.1},"continuous movement around corners")
        check(abs(arc[200]-arc[100]-1)<0.0001,"complete glow loop")
    }
    let suite="test.local.lighting."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    check(LightingStyle.saved(defaults) == .pearl,"default violet glint")
    for choice in LightingStyle.allCases {
        defaults.set(choice.rawValue,forKey:"lightingStyle")
        check(LightingStyle.saved(UserDefaults(suiteName:suite)!)==choice,"lighting persistence")
    }
    defaults.removePersistentDomain(forName:suite)
    let squash=JellyBounce.pulse(0.125)
    let rebound=JellyBounce.pulse(0.375)
    check(squash>0.07 && squash<0.10 && rebound<0 && -rebound<squash,"small squash then softer rebound")
    check(abs(JellyBounce.pulse(0.625)) < -rebound && abs(JellyBounce.pulse(0.875))<0.005,"damped jelly tail")
    check(JellyBounce.pulse(0)==0 && JellyBounce.pulse(1)==0 && JellyBounce.pulse(2)==0,"no idle wobble")
    check(JellyBounce.duration<PressSurface.delay,"settles before the hold menu")
    let inside=(0...840).allSatisfy { ms in
        let p=ToastPose.at(Double(ms)/1000)
        let angle=abs(p.tilt)*Double.pi/180
        let w=toastSize.width*p.x,h=toastSize.height*p.y
        return w*cos(angle)+h*sin(angle)<=toastSize.width &&
            h*cos(angle)+w*sin(angle)+2*abs(p.lift)<=toastSize.height
    }
    check(inside,"toast bounce fits the fixed notification window")
    check(ToastPose.at(0.12).x>ToastPose.at(0.21).x && ToastPose.at(0.12).y<ToastPose.at(0.21).y,"toast squash and stretch")
    check(ToastRise(-0.1).opacity==0 && ToastRise(0.09).offset<0 && ToastRise(0.30).offset==0,"text rises and settles")
    let motion=EntranceMotion(.toast)
    motion.prepare(reduced:true);motion.play()
    check(motion.elapsed==EntranceMotion.toastDuration,"reduced motion shows the complete notification")
    check(NotchDrop.distance(0)==miniSize.height && NotchDrop.distance(NotchDrop.landing)==0,"edge drop lands at bottom")
    let lifts=[0.285,0.455,0.59].map(NotchDrop.distance)
    check(abs(lifts[0]-5.5)<0.01 && abs(lifts[1]-3)<0.01 && abs(lifts[2]-1.5)<0.01,"three diminishing rebounds")
    check([0.38,0.53,0.65,0.9].allSatisfy{abs(NotchDrop.distance($0))<0.001},"returns to bottom and settles")
    let samples=(0...900).map{NotchDrop.distance(Double($0)/1000)}
    let peaks=(1..<(samples.count-1)).filter{samples[$0]>samples[$0-1] && samples[$0]>samples[$0+1]}
    check(peaks.count==3 && peaks.last!<650,"exactly three peaks")
    print("PASS \(n) checks")
}
@MainActor func render()throws {
    _=NSApplication.shared
    let store=Store()
    let source=arguments.last!
    if source != "--render",let data=try? Data(contentsOf:URL(fileURLWithPath:source)),let values=try? JSONDecoder().decode([Snapshot].self,from:data){for v in values{store.values[v.provider]=v}}
    for service in Service.allCases {store.last[service]=Date()}
    store.log=[Event.example]
    for key in ["mini","mini-five","mini-six","mini-seven","mini-eight","mini-eight-clock","mini-full","mini-three","mini-two","mini-one","mini-zero","mini-three-edit","mini-agy-picker","mini-agy-choice","mini-three-hover","mini-two-hover","mini-one-link","mini-clock","mini-agy","mini-missing","mini-picker","mini-add","mini-link","mini-edit","editor","overview","dates","detail","settings","notices","grok","toast","mini-test"] {
        store.lineup=Lineup()
        store.editing=nil;store.hoveredIndex=nil
        store.expanded = !key.hasPrefix("mini")
        if key.hasPrefix("mini-three") || key.hasPrefix("mini-two") || key.hasPrefix("mini-one") || key=="mini-zero" {store.lineup.put(.empty,at:2)}
        if key.hasPrefix("mini-two") || key.hasPrefix("mini-one") || key=="mini-zero" {store.lineup.put(.empty,at:3)}
        if key.hasPrefix("mini-one") || key=="mini-zero" {store.lineup.put(.empty,at:1)}
        if key=="mini-zero" {store.lineup.put(.empty,at:0)}
        if key=="mini-one-link" {store.lineup.put(.link(Shortcut.presets[1]),at:0)}
        if key=="mini-three-edit" {store.edit(3)}
        if key=="mini-agy-picker" {store.edit(1)}
        if key=="mini-agy-choice" {store.lineup.put(.empty,at:1);store.edit(1)}
        if let extra=["mini-five":1,"mini-six":2,"mini-seven":3,"mini-eight":4,"mini-eight-clock":4,"mini-full":4][key] {
            for i in 0..<extra {store.lineup.put(.link(Shortcut.presets[i]),at:4+i)}
            if key=="mini-full" {store.edit(4)}
        }
        if key=="mini-picker" {store.edit(2)}
        if key=="mini-add" {store.lineup.put(.empty,at:2);store.edit(2)}
        if ["mini-link","mini-edit"].contains(key) {
            store.lineup.put(.link(Shortcut.presets.first!),at:2)
            if key=="mini-edit" {store.edit(2)}
        }
        if !store.expanded {store.hover(key=="mini-clock" ? .codex : key=="mini-agy" ? .agy:key=="mini-missing" ? .claude:nil)}
        if key.hasSuffix("-hover") || key=="mini-eight-clock" {store.hover(.agy)}
        if key == "mini-test" {
            for (provider,left) in zip(Service.allCases,[100.0,99.8,0.0,0.3]) {
                store.values[provider]=Snapshot(provider:provider,source:"layout test",cells:[Bucket(name:"Test",left:left,reset:nil)])
            }
        }
        store.detail=key=="detail" ? .agy : (key=="grok" ? .grok:nil)
        store.page=key=="dates" ? 1:key=="settings" ? 3:key=="notices" ? 2:0
        store.linked=[.codex,.agy]
        var v=AnyView(key=="toast" ? AnyView(Toast(event:Event.example,test:true,action:{})) : AnyView(Island(store:store,inset:28)))
        if key=="editor" {v=AnyView(LinkEditor(index:2,old:Shortcut.presets.first,commit:{_ in nil},cancel:{}))}
        if key.hasPrefix("mini") || key=="toast" {
            let demo=GlowSample(store:store,notice:key=="toast",phase:0.15)
            try exportFrame(demo,"sample-"+key)
            if key=="mini" {
                for style in LightingStyle.allCases {
                    try exportFrame(GlowSample(store:store,notice:false,phase:0.15,style:style),"glow-"+style.rawValue)
                }
                for i in 0..<8 {
                    try exportFrame(GlowSample(store:store,notice:false,phase:Double(i)/8),"phase-\(i)")
                }
                try exportFrame(GlowSample(store:store,notice:false,phase:0.12,light:true),"day")
                if arguments.contains("--loop"){try exportLoop(store)}
            }
        }
        let view=NSHostingView(rootView:v)
        let frame=NSRect(origin:.zero,size:view.fittingSize)
        let win=NSWindow(contentRect:frame,styleMask:[.borderless],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false;win.backgroundColor = .clear;win.isOpaque=false
        win.contentView=view;view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until:Date().addingTimeInterval(0.12))
        if let rep=view.bitmapImageRepForCachingDisplay(in:frame) {
            view.cacheDisplay(in:frame,to:rep)
            try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"native-\(key).png"))
        }
        win.close()
        let renderer=ImageRenderer(content:v)
        renderer.scale=2
        guard let cg=renderer.cgImage,let png=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else {throw Issue("render")}
        try png.write(to:URL(fileURLWithPath:"\(key).png"))
    }
}
@MainActor func verifyDesktop()throws {
    let app=NSApplication.shared
    app.setActivationPolicy(.accessory)
    let d=Desktop()
    d.layout()
    for side:CGFloat in [13,16,17,22,26,36,82] {
        let renderer=ImageRenderer(content:PlatformMark(service:.codex,side:side))
        renderer.scale=2
        guard let frame=renderer.cgImage else{throw Issue("Codex icon missing")}
        let bitmap=NSBitmapImageRep(cgImage:frame)
        var light=0,dark=0,blue=0
        for x in 0..<frame.width {
            for y in 0..<frame.height {
                guard let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent>0.9 else{continue}
                if c.redComponent>0.9 {light+=1}
                if c.blueComponent<0.56 {dark+=1}
                if c.blueComponent-c.redComponent>0.35 {blue+=1}
            }
        }
        let pixels=frame.width*frame.height
        guard light>pixels/3,dark>pixels/20,blue==0 else{throw Issue("Codex white tile or dark emblem missing at \(side) pt")}
    }
    print("PASS Codex white tile and dark symbol at 7 sizes")
    print("Notch",d.target,"panel",d.region)
    guard let p=d.panel else {throw Issue("no display")}
    let active=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    for service in Service.allCases {d.store.last[service]=Date()}
    d.show()
    RunLoop.current.run(until:Date().addingTimeInterval(0.35))
    guard p.isVisible && !p.isKeyWindow && abs(d.region.maxY-p.frame.maxY)<1 else {throw Issue("panel failed")}
    print("panel",p.isVisible,p.frame,"key",p.isKeyWindow)
    guard let glow=d.panelLight.window,glow.isVisible,glow.ignoresMouseEvents,glow.parent===p,glow.frame==Rim.island.frame(around:p.frame) else{throw Issue("missing glow")}
    for choice in LightingStyle.allCases {
        d.panelLight.update(p,enabled:true,style:choice)
        guard let view=glow.contentView as? Content<MovingGlow>,view.rootView.style==choice,
            d.panelLight.window===glow else{throw Issue("live preview failed")}
    }
    print("Four lighting modes switch in place")
    let small=d.region
    guard small.width==238,small.height-27.5 <= 68, d.store.expanded==false else {throw Issue("oversize")}
    let y=small.minY+miniSize.height-12
    for (i,provider) in Service.allCases.enumerated(){
        d.trackTile(CGPoint(x:small.midX-75+CGFloat(i*50),y:y))
        guard d.store.hovered==provider,abs(d.region.maxY-small.maxY)<1,d.region.height==small.height+countdownHeight else {throw Issue("hover failed")}
    }
    d.trackTile(CGPoint(x:small.midX,y:small.maxY-2))
    guard d.store.hovered==nil,d.region.height==small.height else {throw Issue("hover did not collapse")}
    print("all four hover targets verified")
    func tiles(_ node:NSView)->[PressSurface] {
        if let button=node as? PressSurface {return [button]}
        return node.subviews.flatMap(tiles)
    }
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    let views=tiles(p.contentView!).filter{!$0.isHidden}.sorted{$0.convert(.zero as NSPoint,to:nil).x < $1.convert(.zero as NSPoint,to:nil).x}
    guard views.count==4 else {throw Issue("no tiles")}
    for (i,view) in views.enumerated() {
        let target=NSPoint(x:p.frame.width/2-75+CGFloat(i*50),y:miniSize.height-12)
        guard p.contentView!.hitTest(target) === view else{throw Issue("incorrect target")}
    }
    let third=views[2]
    let point=NSPoint(x:third.bounds.midX,y:third.bounds.midY)
    let hit=p.contentView!.hitTest(third.convert(point,to:p.contentView))
    print("Tile hit:",String(describing:hit),"geometry",third.bounds)
    guard hit===third,third.bounds.width>=48,third.bounds.height>=46 else {throw Issue("hit test")}
    third.begin(point);third.moved(NSPoint(x:0,y:0));third.finish(point)
    guard !d.store.expanded,d.store.editing==nil else {throw Issue("drag opened a tile")}
    third.begin(point)
    RunLoop.current.run(until:Date().addingTimeInterval(0.7))
    third.finish(point)
    guard d.store.editing==2,!d.store.expanded,d.region.height==small.height+104 else {throw Issue("hold did not reveal picker")}
    d.store.edit(nil)
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    third.begin(point);third.finish(point)
    guard d.store.detail == .claude,d.store.editing==nil else {throw Issue("tap failed")}
    print("long hold, drag cancel, quick click passed")
    d.store.showService(.agy)
    guard d.store.detail == .agy else {throw Issue("wrong service")}
    RunLoop.current.run(until:Date().addingTimeInterval(0.25))
    guard abs(small.midX-p.frame.midX)<1,abs(small.maxY-p.frame.maxY)<1,p.frame.width==308,d.store.expanded else {throw Issue("detail misaligned")}
    print("detail",p.frame)
    guard glow.frame==Rim.island.frame(around:p.frame) else {throw Issue("glow failed on resize")}
    d.panelLight.update(p,enabled:false)
    guard !glow.isVisible,d.panelLight.window==nil else{throw Issue("glow not disabled")}
    d.panelLight.update(p,enabled:true)
    guard d.panelLight.window?.isVisible==true else{throw Issue("glow did not return")}
    print("Glow: ignores mouse, resizes, turns off and on")
    d.store.expand(false)
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    guard abs(small.maxY-p.frame.maxY)<1, p.frame.width==238 else {throw Issue("shrink failed")}
    for toRemove in [2,0,1,3] {
        d.store.put(.empty,at:toRemove)
        RunLoop.current.run(until:Date().addingTimeInterval(0.06))
        let row=d.store.lineup.row
        guard d.region.size==small.size,views.filter({!$0.isHidden}).count==row.columns.count else {throw Issue("wrong visible count")}
        for col in row.columns {
            let view=views[col.id]
            let x=(col.left+col.right)/2
            let local=NSPoint(x:p.frame.width/2+x,y:miniSize.height-12)
            guard p.contentView!.hitTest(local)===view,view.bounds.width==col.width else{throw Issue("resized hit area")}
            d.trackTile(CGPoint(x:small.midX+x,y:y))
            if d.store.lineup.active.isEmpty {
                guard d.store.hoveredIndex==nil else {throw Issue("empty hover")}
            } else {
                guard d.store.hoveredIndex==col.id else{throw Issue("hover index")}
            }
            d.trackTile(CGPoint(x:small.midX,y:small.maxY-2))
        }
        let last=row.columns.last!
        let btn=views[last.id],mid=NSPoint(x:btn.bounds.midX,y:btn.bounds.midY)
        btn.begin(mid);btn.finish(mid)
        if d.store.lineup.active.isEmpty {
            guard d.store.editing==0 else{throw Issue("failed to add")}
            d.store.edit(nil)
        } else {
            guard d.store.detail == .grok else{throw Issue("rightmost agent should be Grok")}
            d.store.expand(false)
        }
        print("agents",d.store.lineup.active.count,"target widths",row.columns.map{$0.width})
    }
    guard let container=p.contentView as? IslandContainer else {throw Issue("container missing")}
    let all=Service.allCases.map(Agent.builtin)+Shortcut.presets.map(Agent.link)
    for (i,agent) in all.enumerated() {
        d.store.edit(d.store.lineup.vacancy)
        guard d.store.editing==i,d.store.put(agent,at:i),d.region==small else {throw Issue("add resized panel")}
        RunLoop.current.run(until:Date().addingTimeInterval(0.07))
        let row=d.store.lineup.row
        for col in row.columns {
            let dx=(col.left+col.right)/2
            let pt=NSPoint(x:p.frame.width/2+dx,y:miniSize.height-12)
            guard p.contentView!.hitTest(pt)===container.targets[col.id] else {throw Issue("click after add")}
            d.trackTile(CGPoint(x:small.midX+dx,y:y))
            guard d.store.hoveredIndex==col.id else{throw Issue("hover after add")}
            d.trackTile(CGPoint(x:small.midX,y:small.maxY-2))
        }
        print("agents",i+1,"icon",row.iconSize,"all targets pass")
    }
    d.store.lineup=Lineup();d.store.expand(false)
    d.hide()
    RunLoop.current.run(until:Date().addingTimeInterval(0.32))
    guard !p.isVisible,d.panelLight.window==nil else {throw Issue("did not hide")}
    d.enqueue(Event.example,true)
    RunLoop.current.run(until:Date().addingTimeInterval(0.35))
    guard let t=d.toast,t.isVisible,!t.isKeyWindow,t.frame.size==toastSize,abs(t.frame.midX-small.midX)<1 else {throw Issue("toast failed")}
    guard let tg=d.toastLight.window,tg.isVisible,tg.ignoresMouseEvents,tg.parent===t,tg.frame==Rim.toast.frame(around:t.frame) else{throw Issue("toast glow failed")}
    print("toast",t.frame,"focus unchanged",active==NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    d.show()
    guard t.frame.maxY<d.region.minY else {throw Issue("toast covers panel")}
    for choice in LightingStyle.allCases {
        d.panelLight.update(p,enabled:true,style:choice)
        d.toastLight.update(t,enabled:true,style:choice)
        guard d.panelLight.style==choice,d.toastLight.style==choice,tg===d.toastLight.window,
              (tg.contentView as? Content<MovingGlow>)?.rootView.style==choice else{throw Issue("style not synchronized")}
    }
    print("Toast and panel can switch styles without resizing")
    d.store.showService(.codex)
    guard t.frame.maxY<d.region.minY else {throw Issue("toast covers details")}
    d.hide()
    d.enqueue(Event.example,true)
    guard d.queue.count==1,d.toast===t else {throw Issue("queue skipped")}
    d.endToast(t)
    guard d.toast != nil,d.toast !== t,d.queue.isEmpty else{throw Issue("queue stuck")}
    RunLoop.current.run(until:Date().addingTimeInterval(5.35))
    guard d.toast==nil,d.toastLight.window==nil,!tg.isVisible else {throw Issue("toast stayed")}
    print("verified")
}

func signalTest()throws {
    guard support.path.hasPrefix("/private/tmp/tide-test-") else {throw Issue("need temp root")}
    let base=support.appendingPathComponent("Sessions")
    try ensure(base)
    let watch=Completions(sessions:base)
    var got=[Service]()
    var status=false
    var events=[Service:Event]()
    var lineup=Lineup()
    lineup.put(.link(Shortcut.presets[0]),at:4)
    try save(JSONEncoder().encode(lineup),to:support.appendingPathComponent("Home.json"))
    var waiting=[Service]()
    var extra=[Event]()
    watch.received={e in
        guard let s=e.service else{extra.append(e);return}
        if e.needsApproval {waiting.append(s)} else {got.append(s);events[s]=e}
    }
    watch.status={s in if s.cells.first?.percent=="83%" {status=true}}
    watch.start()
    RunLoop.current.run(until:Date().addingTimeInterval(0.8))
    let executable=URL(fileURLWithPath:arguments.last!)
    let fixtures=[
        ("agy",#"{"hookEventName":"Stop","fullyIdle":true,"error":"","terminationReason":"NO_TOOL_CALL","workspacePaths":["/apps/调色台"],"lastUserInput":"调整亮度"}"#),
        ("agy",#"{"hookEventName":"Stop","terminationReason":"USER_CANCELED"}"#),
        ("codex",#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"never disclose"}} "#),
        ("claude",#"{"hook_event_name":"PermissionRequest","tool_name":"Write"}"#),
        ("claude",#"{"hook_event_name":"Stop","cwd":"/apps/工作台","last_assistant_message":"已导出表格"}"#),
        ("grok",#"{"hookEventName":"UserPromptSubmit","sessionId":"session1","prompt":"整理工作进展"}"#),
        ("grok",#"{"hookEventName":"Notification","notificationType":"permission_prompt","sessionId":"session1"}"#),
        ("grok",#"{"hookEventName":"Notification","notificationType":"idle_prompt","sessionId":"session1"}"#),
        ("grok",#"{"hookEventName":"Stop","sessionId":"session1","workspaceRoot":"/apps/工作台","status":"completed"}"#),
        ("status",#"{"rate_limits":{"five_hour":{"used_percentage":17,"resets_at":1799114752}}}"#),
        ("custom",#"{"event":"approval","agent":"Gemini","project":"工作台","tool":"Edit"}"#),
        ("custom",#"{"event":"completed","agent":"Gemini","project":"工作台","task":"已导出"}"#)]
    for (s,input) in fixtures {
        let p=Process(),pipe=Pipe(),out=Pipe()
        p.executableURL=executable
        p.arguments=s=="custom" ? ["--agent-event"]:s=="status" ? ["--status","claude"]:["--finished",s]
        p.standardInput=pipe;p.standardOutput=out
        try p.run();try pipe.fileHandleForWriting.write(contentsOf:Data(input.utf8));try pipe.fileHandleForWriting.close();p.waitUntilExit()
        let reply=out.fileHandleForReading.readDataToEndOfFile()
        guard p.terminationStatus==0 else{throw Issue("Callback failed "+s)}
        if Link.waiting(json(Data(input.utf8)) ?? [:]) && !reply.isEmpty {throw Issue("Permission callback returned a decision")}
    }
    let date=ISO8601DateFormatter().string(from:Date().addingTimeInterval(1))
    let row="{\"timestamp\":\"\(date)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"turn_id\":\"test-1\"}}\n"
    let file=base.appendingPathComponent("fake.jsonl")
    let meta = #"{"type":"session_meta","payload":{"cwd":"/apps/潮汐"}}"#+"\n"
    let completed=row.replacingOccurrences(of:"test-1\"",with:"test-1\",\"last_agent_message\":\"已完成倒计时\"")
    try Data((meta+completed+completed).utf8).write(to:file)
    try Data(("{\"source\":{\"subagent\":{}}}\n"+row.replacingOccurrences(of:"test-1",with:"test-2")).utf8).write(to:base.appendingPathComponent("child.jsonl"))
    RunLoop.current.run(until:Date().addingTimeInterval(3))
    print("Signals",got.map{$0.rawValue},"status",status)
    guard events[.codex]?.project=="潮汐",events[.codex]?.info=="已完成倒计时",events[.agy]?.project=="调色台",events[.agy]?.info=="任务 · 调整亮度",events[.claude]?.info=="已导出表格",events[.grok]?.info=="任务 · 整理工作进展" else {print("Unexpected event metadata",events);exit(1)}
    guard waiting==[.codex,.claude,.grok],extra.count==2,extra.first?.needsApproval==true,
          extra.last?.agent == .link(Shortcut.presets[0]),extra.last?.info=="已导出" else {throw Issue("lost approval / custom event")}
    print("PASS four completions, three approval hooks (empty stdout), custom agent confirmation and completion")
    if got.count != 4 || Set(got) != Set(Service.allCases) || !status {exit(1)}
}

// Opt-in local check for a single selected rollout. Do not print or save message text.
func replayCompletion()throws {
    let f=try FileHandle(forReadingFrom:URL(fileURLWithPath:arguments.last!))
    defer {try? f.close()}
    guard let data=try f.readToEnd(),let head=data.split(separator:10).first,
        let meta=json(head)?["payload"] as? Dict else{throw Issue("missing session")}
    var n=0
    for row in data.split(separator:10) where row.prefix(210).range(of:Data(#""type":"task_complete""#.utf8)) != nil {
        guard let obj=json(row),let p=obj["payload"] as? Dict,let at=instant(obj["timestamp"]) else{continue}
        let e=TaskInfo.codex(meta,p,at:at)
        print("project available:",e.project != nil,"work available:",e.work != nil,"cleaned:",!e.info.contains("/Users/"))
        if e.project != nil && e.work != nil {n+=1}
    }
    guard n>0 else {throw Issue("no project with summary")}
    print("Verified",n,"previous completions")
}


struct GlowSample:View {
    let store:Store
    let notice:Bool
    let phase:Double
    var light=false
    var demoEvent:Event=Event.example
    var style:LightingStyle = .pearl
    var body:some View {
        let rim:Rim=notice ? .toast:.island
        let core=notice ? toastSize:CGSize(width:store.currentSize.width+22,height:store.currentSize.height+19)
        let total=rim.frame(around:CGRect(origin:.zero,size:core)).size
        ZStack(alignment:.top){
            (light ? Color(red:0.94,green:0.93,blue:0.91):Color(red:0.029,green:0.03,blue:0.048))
            LightField(rim:rim,phase:phase,style:style).frame(width:total.width,height:total.height)
            if notice {Toast(event:demoEvent,test:true,action:{}).padding(.top,Rim.margin)}
            else {Island(store:store,inset:19).frame(width:core.width,height:core.height)}
        }.frame(width:366,height:notice ? total.height:core.height+42).clipped()
    }
}
@MainActor func exportFrame(_ v:GlowSample,_ stem:String)throws {
    let renderer=ImageRenderer(content:v)
    renderer.scale=2
    guard let cg=renderer.cgImage,let png=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else{throw Issue("render glow")}
    try png.write(to:URL(fileURLWithPath:stem+".png"))
}
@MainActor func exportLoop(_ store:Store)throws {
    let frames=Int(Rim.period*25)
    guard let dest=CGImageDestinationCreateWithURL(URL(fileURLWithPath:"light.gif") as CFURL,"com.compuserve.gif" as CFString,frames,nil) else{throw Issue("GIF writer")}
    CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for i in 0..<frames {
        try autoreleasepool {
            let demo=GlowSample(store:store,notice:false,phase:Double(i)/Double(frames))
            let renderer=ImageRenderer(content:demo)
            renderer.scale=2
            guard let cg=renderer.cgImage else{throw Issue("render loop")}
            CGImageDestinationAddImage(dest,cg,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.04]] as CFDictionary)
        }
    }
    guard CGImageDestinationFinalize(dest) else{throw Issue("finish GIF")}
}

import SQLite3

// Poll an isolated desktop index without installing a file watcher. A second pass
// delivers the same event via the log to check cross-channel deduplication.
func checkPublicationFallback()throws {
    guard support.path.hasPrefix("/private/tmp/tide-test-") else{throw Issue("need temp root")}
    let dbFile=support.appendingPathComponent("state_5.sqlite")
    let sessions=support.appendingPathComponent("sessions")
    try ensure(sessions)
    let log=sessions.appendingPathComponent("session.jsonl")
    let thread=UUID().uuidString
    let turn=UUID().uuidString
    var db:OpaquePointer?
    defer {sqlite3_close(db)}
    guard sqlite3_open(dbFile.path,&db)==SQLITE_OK else{throw Issue("fixture")}
    func execSQL(_ sql:String)throws {
        if sqlite3_exec(db,sql,nil,nil,nil) != SQLITE_OK {throw Issue("bad fixture")}
    }
    try execSQL("""
    CREATE TABLE threads(id TEXT, rollout_path TEXT, name TEXT, cwd TEXT, source TEXT, updated_at INTEGER, archived INTEGER, agent_role TEXT);
    CREATE TABLE thread_read_receipts(thread_id TEXT,first_unread_turn TEXT,last_published_turn TEXT);
    INSERT INTO threads VALUES('\(thread)','\(log.path)','示例会话','/apps/面板','vscode',strftime('%s','now'),0,NULL);
    INSERT INTO thread_read_receipts VALUES('\(thread)',NULL,'old-turn');
    """)
    let watch=Completions(sessions:sessions)
    var events=[Event]()
    var scans=0
    watch.received={events.append($0)}
    watch.poller.start(since:watch.since){ [weak watch] entries in
        scans+=1
        watch?.reconcile(entries)
    }
    func until(_ predicate:()->Bool,seconds:TimeInterval=5)throws {
        let stop=Date().addingTimeInterval(seconds)
        while !predicate() && Date()<stop { RunLoop.current.run(until:Date().addingTimeInterval(0.05)) }
        if !predicate() {throw Issue("no receipt after wait")}
    }
    try until({scans>0})
    guard events.isEmpty else{throw Issue("replayed history")}
    let formatter=ISO8601DateFormatter()
    formatter.formatOptions.insert(.withFractionalSeconds)
    let now=formatter.string(from:Date())
    let rows="""
    {"type":"session_meta","payload":{"id":"\(thread)","cwd":"/apps/旧目录"}}
    {"timestamp":"\(now)","type":"event_msg","payload":{"type":"task_complete","turn_id":"\(turn)","last_agent_message":"已整理工作进展"}}
    """
    try Data(rows.utf8).write(to:log)
    try execSQL("UPDATE thread_read_receipts SET first_unread_turn='\(turn)', last_published_turn='\(turn)'")
    try until({events.count>0})
    watch.codex(log)
    guard events.count==1,events[0].displayThread=="示例会话",events[0].project=="面板",events[0].headline=="已完成" else{throw Issue("wrong preview or duplicate")}
    print("Confirmed turn from publication alone; current title and project; duplicate suppressed")
    let second=UUID().uuidString
    try execSQL("UPDATE thread_read_receipts SET first_unread_turn='\(second)',last_published_turn='\(second)'")
    try until({events.count>=2},seconds:6)
    guard events.count==2,events[1].headline=="新回复" else{throw Issue("unread was presented as completion")}
    try execSQL("UPDATE thread_read_receipts SET first_unread_turn=NULL")
    RunLoop.current.run(until:Date().addingTimeInterval(1.8))
    guard events.count==2 else{throw Issue("reading produced extra notification")}
    print("Unread-only event labelled as new reply; reading did not trigger a duplicate")
}

// Only the single rollout named on the command line can be replayed.
// Replays are clearly marked as tests and never change Codex read receipts.
@MainActor func previewCodexCompletion()throws {
    let path=URL(fileURLWithPath:arguments.last!)
    let records=try Data(contentsOf:path).split(separator:10)
    guard let header=records.first,let meta=json(header)?["payload"] as? Dict,
          let row=records.last(where:{$0.prefix(210).range(of:Data(#""type":"task_complete""#.utf8)) != nil}),
          let result=json(row),let completion=result["payload"] as? Dict,let at=instant(result["timestamp"]),
          let turn=completion["turn_id"] as? String else{throw Issue("no completed turn")}
    let index=CodexIndex(database:CodexIndex.local)
    guard let receipt=index.publications(since:at.addingTimeInterval(-120))?.first(where:{$0.file.path==path.path && $0.turn==turn}) else{throw Issue("published turn does not match local completion")}
    let event=TaskInfo.codex(meta,completion,at:at)
    guard let name=event.displayThread,let project=event.displayProject,
          event.session==receipt.thread else{throw Issue("missing thread metadata")}
    print("Matched previous completion to desktop receipt:",project,"/",name)
    let app=NSApplication.shared
    app.setActivationPolicy(.accessory)
    if arguments.contains("--frame-only"){
        try exportFrame(GlowSample(store:Store(),notice:true,phase:0.15,demoEvent:event),"codex-result")
        return
    }
    let desktop=Desktop()
    desktop.layout()
    desktop.store.last[.codex]=Date()
    desktop.store.popup={ [weak desktop] item,_ in desktop?.enqueue(item,true) }
    desktop.store.onEvent(event)
    RunLoop.current.run(until:Date().addingTimeInterval(0.65))
    guard let win=desktop.toast,win.isVisible,!desktop.visible,!win.isKeyWindow else{throw Issue("automatic toast missing")}
    print("Toast automatically shown without opening the notch; focus not taken")
    try exportFrame(GlowSample(store:desktop.store,notice:true,phase:0.15,demoEvent:event),"codex-result")
    RunLoop.current.run(until:Date().addingTimeInterval(4.8))
    guard desktop.toast==nil else{throw Issue("preview did not close")}
}
