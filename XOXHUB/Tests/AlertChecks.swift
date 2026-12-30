import AppKit
import SwiftUI
import WebKit
import SQLite3

func testAlerts(_ check:(Bool,String)->Void)throws {
    let tmp=URL(fileURLWithPath:"/private/tmp/tide-test-"+UUID().uuidString)
    try ensure(tmp)
    defer {try? files.removeItem(at:tmp)}
    let store=Store()
    var popups=[Event]()
    store.popup={e,_ in popups.append(e)}
    let initial=UserDefaults.standard.object(forKey:"quiet")
    defer {UserDefaults.standard.set(initial,forKey:"quiet")}
    store.alerts=true
    for s in Service.allCases {
        let d:Dict=["hook_event_name":"PermissionRequest","tool_name":"Bash","session_id":"s",
                    "tool_use_id":"tool","tool_input":["command":"hidden-command"],"lastUserInput":"never-display","cwd":"/apps/演示"]
        check(Link.waiting(d) && !Link.shouldNotify(s,d),s.title+" permission not stop")
        let a=TaskInfo.attention(s,d)
        let encoded=String(decoding:try JSONEncoder().encode(a),as:UTF8.self)
        check(a.headline=="待确认" && a.info.contains("命令") && a.displayProject=="演示" && !encoded.contains("hidden-command") && !encoded.contains("never-display"),"approval privacy "+s.title)
        let before=popups.count
        store.onEvent(a);store.onEvent(TaskInfo.attention(s,d))
        check(popups.count==before+1,"retry suppressed "+s.title)
        var second=d;second["tool_use_id"]="another"
        store.onEvent(TaskInfo.attention(s,second))
        store.onEvent(TaskInfo.hook(s,["sessionId":"s","summary":"已调整图标"]))
        check(popups.count==before+3 && popups.last?.headline=="已完成",s.title+" multiple approvals then finish")
        if s != .agy {
            let prior:Dict=["hooks":["PermissionRequest":[["matcher":"Bash","hooks":[["type":"command","command":"unrelated"]]]],"Notification":[["hooks":[["command":"other"]]]]]]
            try save(JSONSerialization.data(withJSONObject:prior),to:Link.location(s,root:tmp))
            try Link.change(s,enable:true,root:tmp)
            try Link.change(s,enable:true,root:tmp)
            let conf=try Link.config(s,root:tmp)
            check(!Link.needsUpdate(s,root:tmp) && Link.callbacks(s).allSatisfy{Link.hasCallback(s,$0,in:conf)},s.title+" all callbacks")
            try Link.change(s,enable:false,root:tmp)
            let final=try Link.config(s,root:tmp)
            check(NSDictionary(dictionary:prior).isEqual(to:final),"preserved other permissions")
        }
    }
    for type in ["permission_prompt","approvalRequired","elicitation_dialog"] {
        check(Link.waiting(["hookEventName":"Notification","notificationType":type]),type)
    }
    for type in ["PreToolUse","PermissionDenied","StopFailure","PostToolUse"] {
        let obj:Dict=["hook_event_name":type,"tool_name":"Bash"]
        check(!Link.waiting(obj) && !Link.shouldNotify(.grok,obj),"ignore "+type)
    }
    check(!Link.waiting(["hookEventName":"Notification","notificationType":"idle_prompt"]),"not all notifications are approvals")
    check(NativeWatch.classify(["Allow once","Deny"]) == .waiting && NativeWatch.classify(["取消","允许"]) == .waiting,"button pair")
    check(NativeWatch.classify(["取消","确认"]) == .idle && NativeWatch.classify(["Allow once"]) == .idle,"avoid unrelated buttons")
    var watch=ChatWatch()
    check(watch.update(.running)==nil && watch.update(.waiting) == .confirm && watch.update(.waiting)==nil,"pause once")
    for _ in 0..<5 {check(watch.update(.idle)==nil,"no completion when confirmation goes away")}
    for state in [ChatWatch.State.running,.stopped,.idle,.idle,.idle,.running,.idle,.idle] {check(watch.update(state)==nil,"resumed after stop")}
    check(watch.update(.idle) == .finished && watch.update(.idle)==nil,"completed once")
    let link=Shortcut.presets[0]
    let packet:Dict=["agent":link.name,"event":"approval","url":"https://example.invalid","task":"private"]
    check(Link.custom(packet,lineup:store.lineup)==nil,"unlinked agent ignored")
    store.lineup.put(.link(link),at:4)
    let custom=Link.custom(packet,lineup:store.lineup)
    check(custom?.source==link.name && custom?.needsApproval==true && custom?.shortcut==nil && custom?.work?.contains("private")==false,"linked callback with no sender URL or private task")
    for (i,item) in Shortcut.presets.enumerated() {
        store.lineup.put(.link(item),at:4+i)
        for type in ["completed","approval"] {
            let message=Link.custom(["agent":item.name,"event":type],lineup:store.lineup)
            check(message?.source==item.name && message?.needsApproval==(type=="approval"),item.name+" "+type)
        }
    }
    check(Link.presetHook("Kimi",["hook_event_name":"PermissionRequest","agent_id":"main"],lineup:store.lineup)?.needsApproval==true,"Kimi Code approval")
    check(Link.presetHook("Kimi",["hook_event_name":"Stop","agent_id":"main","response_text":"工作完成"],lineup:store.lineup)?.info=="工作完成","Kimi Code stop")
    check(Link.presetHook("Kimi",["hook_event_name":"Stop","finish_reason":"cancelled"],lineup:store.lineup)==nil,"Kimi cancellation")
    check(Link.presetHook("Gemini",["hook_event_name":"Notification","notification_type":"ToolPermission"],lineup:store.lineup)?.needsApproval==true,"Gemini permission")
    check(Link.presetHook("Gemini",["hook_event_name":"AfterAgent","prompt_response":"文件已导出"],lineup:store.lineup)?.info=="文件已导出","Gemini stop")
    check(Set(Shortcut.presets.compactMap{Portal.presetStore($0.url.host ?? "")}).count==4,"isolated logins")
    let count=popups.count;store.alerts=false;store.onEvent(TaskInfo.web(.claude,title:"工作台",waiting:true))
    check(popups.count==count && store.log.first?.needsApproval==true,"mute preserves history")
    let file=tmp.appendingPathComponent("test.db")
    var db:OpaquePointer?
    defer {sqlite3_close(db)}
    guard sqlite3_open(file.path,&db)==SQLITE_OK else{throw Issue("temp db")}
    let create="""
    CREATE TABLE conversation_summaries(conversation_id,title,status,killed,parent_conversation_id,last_modified_time,has_waiting_steps);
    INSERT INTO conversation_summaries VALUES('\(UUID().uuidString)','工作台','RUNNING',0,'',datetime('now'),0);
    """
    guard sqlite3_exec(db,create,nil,nil,nil)==SQLITE_OK else{throw Issue("fixture")}
    var scanner=GravityWaits()
    check(scanner.changes(file).isEmpty,"running is not waiting")
    for waiting in [1,0,1] {
        sqlite3_exec(db,"UPDATE conversation_summaries SET has_waiting_steps=\(waiting)",nil,nil,nil)
        check(scanner.changes(file).count==waiting && scanner.changes(file).isEmpty,"Antigravity re-arm")
    }
}

@MainActor func checkAlerts()throws {
    guard support.path.hasPrefix("/private/tmp/tide-test-") else{throw Issue("temp root only")}
    NSApplication.shared.setActivationPolicy(.accessory)
    let d=Desktop()
    let settings=UserDefaults.standard
    let old=settings.object(forKey:"noGlow")
    defer {settings.set(old,forKey:"noGlow")}
    d.store.glow=true;d.layout()
    let attention=TaskInfo.attention(.agy,["workspacePaths":["/apps/页面设计"],"toolName":"write_to_file"])
    d.enqueue(attention,true)
    d.enqueue(TaskInfo.hook(.grok,["projectName":"数据看板","summary":"已更新本周趋势图"]),true)
    d.enqueue(TaskInfo.attention(.claude,["tool_name":"Bash","projectName":"数据看板"]),false)
    guard d.queue.first?.0.service == .claude else{throw Issue("approval priority")}
    for name in ["Antigravity-confirm","Claude-confirm","Grok-done"] {
        LightingChecks.pump(1.05)
        guard let toast=d.toast,!toast.isKeyWindow else{throw Issue("missing or focused toast")}
        let (rep,_,_)=try LightingChecks.capture(d.toastLight)
        try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:name+".png"))
        if name=="Claude-confirm" {d.endToast(toast)} else {try LightingChecks.click(toast,x:0,y:36)}
        LightingChecks.pump(0.1)
    }
    guard d.toast==nil,d.queue.isEmpty else{throw Issue("queue not drained")}
    let oldQuiet=settings.object(forKey:"quiet")
    defer {settings.set(oldQuiet,forKey:"quiet")}
    d.store.alerts=true
    d.store.popup={ [weak d] event,_ in d?.enqueue(event,true) }
    for (i,item) in Shortcut.presets.enumerated() {
        d.store.lineup.put(.link(item),at:4+i)
        let portal=Portal(agent:.link(item),url:item.url,store:d.store,chat:true)
        let before=d.store.log.count
        guard portal.allowed(item.url),!portal.allowed(URL(string:"https://example.org/")) else{throw Issue("wrong origin")}
        for state in [ChatWatch.State.running,.waiting,.waiting,.running,.idle,.idle,.idle,.idle] {
            portal.observe(state,title:"周报整理")
        }
        guard d.store.log.count==before+2,d.store.log.first?.agent == .link(item),d.store.log.first?.needsApproval==false,
              d.store.log[1].needsApproval,d.queue.count==1 else{throw Issue("wrong events for "+item.name)}
        for kind in ["confirm","done"] {
            guard let win=d.toast,!win.isKeyWindow else{throw Issue("no linked toast")}
            LightingChecks.pump(0.96)
            let (image,_,_)=try LightingChecks.capture(d.toastLight)
            try image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:item.name+"-"+kind+".png"))
            try LightingChecks.click(win,x:0,y:36)
            LightingChecks.pump(0.06)
        }
        portal.destroy()
        print("PASS",item.name,"wait, resume, finish, origin guard and 2 native banners")
    }
    d.store.lineup=Lineup()
    d.store.linked=[.codex,.agy]
    let root=Preferences(store:d.store).font(.system(size:11.5)).buttonStyle(.plain)
        .foregroundStyle(.white).environment(\.colorScheme,.dark)
        .frame(width:266,height:392).padding(10).background(Color.black)
    let view=NSHostingView(rootView:root)
    let panel=Floating(NSRect(x:10,y:10,width:286,height:412))
    panel.contentView=view
    panel.orderFrontRegardless()
    LightingChecks.pump(0.25)
    let png=try LightingChecks.bitmap(panel)
    try png.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"agent-settings.png"))
    panel.orderOut(nil)
    let config=WKWebViewConfiguration();config.websiteDataStore = .nonPersistent()
    let web=WKWebView(frame:NSRect(x:0,y:0,width:640,height:480),configuration:config)
    web.loadHTMLString("<html><body><section></section></body></html>",baseURL:nil)
    let until=Date().addingTimeInterval(6)
    while web.isLoading && Date()<until {LightingChecks.pump(0.05)}
    for (html,expected) in [
        ("<button>允许一次</button><button>拒绝</button>","waiting"),
        ("<button>Allow once</button><button>Deny</button><button aria-label='Stop generating'></button>","waiting"),
        ("<button>Confirm</button><button>Cancel</button>","idle"),
        ("<button hidden>Allow</button><button>Deny</button>","idle"),
        ("<button data-testid='stop-button'></button>","running"),
        ("<button>停止生成</button>","running"),
        ("<div role='button' aria-label='停止输出'></div>","running"),
        ("<div class='send-button stop'></div>","running"),
        ("<button>仅本次允许</button><button>拒绝</button>","waiting"),
        ("<div data-is-streaming='true'></div>","running"),
        ("<div id='cookie'><button>Allow</button><button>Deny</button></div>","idle"),("<span>Allow Deny</span>","idle")
    ] {
        var observed:String?
        let script="document.querySelector('section').innerHTML=`"+html+"`;"+ChatWatch.script
        web.evaluateJavaScript(script,in:nil,in:.defaultClient){result in
            if case .success(let raw)=result {observed=raw as? String} else {observed="script error"}
        }
        let limit=Date().addingTimeInterval(3)
        while observed==nil && Date()<limit {LightingChecks.pump(0.03)}
        guard observed==expected else{throw Issue("WebKit \(html) \(expected) saw \(observed ?? "timeout")")}
    }
    print("PASS live toast queue, non-key windows, click dismissal, 12 offline WebKit checks")
}
