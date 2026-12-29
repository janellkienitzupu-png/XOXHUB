import SwiftUI
import AppKit
import ServiceManagement

struct Due:Identifiable {
    let provider:Agent
    let item:Bucket
    let at:Date
    var forecast=false
    var id:String {provider.key+item.name+String(at.timeIntervalSince1970)}
}

final class Store:ObservableObject {
    @Published var values=[Service:Snapshot]()
    @Published var publicSchedule:PublicSchedule?
    @Published var publicLoading=false
    @Published var publicFailed=false
    var trackPublicResets=false
    let toolbar=ToolbarPointer()
    var monitoring=false
    var lastTick=Date()
    var lastPublicCheck=Date.distantPast
    @Published var errors=[Service:String]()
    @Published var busy=Set<Service>()
    @Published var log=[Event]()
    @Published var linked=Set<Service>()
    @Published var now=Date()
    @Published var expanded=false
    @Published var lineup=Lineup()
    @Published var editing:Int?
    @Published var hoveredIndex:Int?
    @Published var hoverLean:CGFloat=0
    var lineupFile:URL?
    var input:((Int,Shortcut?)->Void)?
    var hoveredAgent:Agent? {hoveredIndex.map{lineup.slots[$0]}}
    var hovered:Service? {hoveredAgent?.service}
    var resize: ((Bool)->Void)?
    var currentSize:CGSize {
        if expanded {return expandedSize}
        let extra:CGFloat = editing != nil ? pickerHeight : hoverHeight
        return CGSize(width:miniSize.width,height:miniSize.height+extra)
    }
    var hoverHeight:CGFloat {hoveredIndex==nil ? 0:hovered==nil ? linkCountdownHeight:countdownHeight}
    var pickerHeight:CGFloat { 64+CGFloat((lineup.choices.count+3)/4)*40 }
    func hover(_ service:Service?) {
        hoverTile(service.flatMap{lineup.slots.firstIndex(of:.builtin($0))})
    }
    func expand(_ value:Bool) {
        editing=nil;hoveredIndex=nil;page=0;detail=nil;week=0;selected=nil
        toolbar.clear()
        expanded=value
        resize?(value)
    }
    func showService(_ service:Service) {
        expand(true)
        detail=service
    }
    @Published var page=0
    @Published var detail:Service?
    @Published var selected:Date?
    @Published var week=0
    @Published var banner=""
    @Published var alerts = !UserDefaults.standard.bool(forKey:"quiet") {
        didSet {UserDefaults.standard.set(!alerts,forKey:"quiet")}
    }
    var lighting:(()->Void)?
    @Published var style=LightingStyle.saved() {
        didSet {
            UserDefaults.standard.set(style.rawValue,forKey:"lightingStyle")
            lighting?()
        }
    }
    @Published var glow = !UserDefaults.standard.bool(forKey:"noGlow") {
        didSet {
            UserDefaults.standard.set(!glow,forKey:"noGlow")
            lighting?()
        }
    }
    @Published var autoStart=SMAppService.mainApp.status == .enabled
    var last=[Service:Date]()
    let monitor=Completions()
    var windows=[Service:Portal]()
    var chats=[Service:Portal]()
    var popup:((Event,Bool)->Void)?
    var close:(()->Void)?
    let cache=support.appendingPathComponent("Quotas.json")
    var due:[Due] {
        lineup.slots.flatMap {agent ->[Due] in
            let cells=agent.service.flatMap{values[$0]?.cells} ?? agent.shortcut.map{[$0.amount]} ?? []
            var events=cells.compactMap {item ->Due? in
                guard let time=item.reset,!item.expired(now) else {return nil}
                return Due(provider:agent,item:item,at:time)
            }
            if let s=agent.service,let end=publicReset(s)?.activeDeadline(now) {
                let item=Bucket(name:"额外重置 · 预计",left:nil,reset:end,estimated:true)
                events.append(Due(provider:agent,item:item,at:end,forecast:true))
            }
            return events
        }.sorted{$0.at<$1.at}
    }
    func bootstrap(){
        monitoring=true
        trackPublicResets=true
        if let data=try? Data(contentsOf:PublicSchedule.cache),let schedule=try? JSONDecoder().decode(PublicSchedule.self,from:data),
           now.timeIntervalSince(schedule.fetched)<PublicSchedule.lifetime {publicSchedule=schedule}
        let file=support.appendingPathComponent("Home.json")
        lineupFile=file;lineup=Lineup.load(file)
        if let data=try? Data(contentsOf:cache),let snapshots=try? JSONDecoder().decode([Snapshot].self,from:data) {
            for snap in snapshots {values[snap.provider]=snap}
        }
        linked=Set(Service.allCases.filter{Link.enabled($0)})
        monitor.received={ [weak self] event in self?.onEvent(event) }
        monitor.status={ [weak self] s in
            if s.updated > self?.values[.claude]?.updated ?? Date.distantPast { self?.accept(s) }
        }
        monitor.start()
        refresh()
    }
    func accept(_ s:Snapshot) {
        values[s.provider]=s
        errors[s.provider]=nil
        busy.remove(s.provider)
        persist()
    }
    func persist() {try? save(JSONEncoder().encode(Array(values.values)),to:cache)}
    func refresh(_ s:Service?=nil,force:Bool=false) {
        refreshSchedule(force:force)
        for service in s.map({[$0]}) ?? Service.allCases {refreshAccount(service,force:force)}
    }
    func refreshAccount(_ service:Service,force:Bool=false) {
        if busy.contains(service) {return}
        let delta=Date().timeIntervalSince(last[service] ?? .distantPast)
        if delta < (force ? 2 : 57) {return}
        if service.web {
            guard UserDefaults.standard.bool(forKey:"web-"+service.id) else {return}
            let w=portal(service)
            if w.window.isVisible && (!w.synced || !w.allowed(w.web.url) || w.web.isLoading) {
                w.inspect()
                return
            }
            last[service]=Date()
            busy.insert(service)
            w.reload()
        } else {
            last[service]=Date()
            busy.insert(service)
            DispatchQueue.global(qos:.utility).async { [weak self] in
                let result=Result{try ProviderCLI.query(service)}
                DispatchQueue.main.async { [weak self] in
                    guard let self else {return}
                    self.busy.remove(service)
                    switch result {
                    case .success(let snap): self.accept(snap)
                    case .failure(let err):self.errors[service]=err.localizedDescription
                    }
                }
            }
        }
    }
    func clock(visible:Bool=true) {
        let previous=lastTick
        let current=Date()
        lastTick=current
        if visible {now=current}
        guard monitoring else{return}
        for s in Service.allCases {
            let accountDue=values[s]?.cells.contains{!$0.expired(previous) && $0.expired(current)}==true
            let record=publicSchedule?.entries[s.radarID]
            let bounds=[record?.start,record?.end].compactMap{$0}
            let forecastDue=bounds.contains{$0>previous && $0<=current}
            if forecastDue {refreshSchedule(force:true)}
            if accountDue || forecastDue {refreshAccount(s,force:true)}
        }
    }
    func stale(_ s:Service)->Bool {
        guard let value=values[s] else {return false}
        return now.timeIntervalSince(value.updated)>660 || errors[s] != nil || value.source.contains("导入")
    }
    func onEvent(_ event:Event) {
        if log.contains(where:{$0.id==event.id}){return}
        log.insert(event,at:0)
        if log.count>30 {log.removeLast()}
        if alerts {popup?(event,false)}
        DispatchQueue.main.asyncAfter(deadline:.now()+3){[weak self] in
            guard let self,self.monitoring else {return}
            self.refreshAccount(event.service,force:true)
            self.refreshSchedule()
        }
    }
    func test() {popup?(Event.example,true)}
    func feedback(_ message:String) {
        banner=message
        DispatchQueue.main.asyncAfter(deadline:.now()+5){[weak self] in if self?.banner==message {self?.banner=""}}
    }
    func toggleStartup(){
        do {
            if SMAppService.mainApp.status == .enabled {try SMAppService.mainApp.unregister()}
            else {try SMAppService.mainApp.register()}
            autoStart = SMAppService.mainApp.status == .enabled
            if !autoStart && SMAppService.mainApp.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}
        } catch {feedback("请在系统设置的「登录项」中检查权限")}
    }
    func hook(_ s:Service,enable:Bool) {
        do {
            try Link.change(s,enable:enable)
            if Link.enabled(s){linked.insert(s)} else {linked.remove(s)}
            feedback(enable ? "已连接，重启对应客户端后生效" : "已断开连接")
        } catch {feedback(error.localizedDescription)}
    }
    func portal(_ s:Service,chat:Bool=false)->Portal {
        if let old=(chat ? chats : windows)[s] {return old}
        let win=Portal(service:s,store:self,chat:chat)
        if chat {chats[s]=win} else {windows[s]=win}
        return win
    }
    func open(_ s:Service,chat:Bool=false) {
        close?()
        portal(s,chat:chat).open()
    }
    func official(_ url:String) {
        if let u=URL(string:url){NSWorkspace.shared.open(u)}
    }
    func localApp(_ s:Service) {
        if let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:s.appID){
            NSWorkspace.shared.openApplication(at:url,configuration:.init())
        } else {official(s.usage)}
    }
    func disconnect(_ s:Service) {
        UserDefaults.standard.removeObject(forKey:"web-"+s.id)
        windows.removeValue(forKey:s)?.destroy()
        chats.removeValue(forKey:s)?.destroy()
        Portal.clear(s)
        errors[s]=nil;values[s]=nil;busy.remove(s);last[s]=nil;persist()
        feedback("已移除本地网页连接和用量")
    }
}
