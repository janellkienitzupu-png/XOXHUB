import SwiftUI
import AppKit

struct Shortcut:Codable,Equatable {
    var name:String
    var url:URL
    var remaining:Double?
    var reset:Date?
    var nativeID:String?
    var appID:String? {
        if let nativeID {return nativeID.isEmpty ? nil:nativeID}
        switch url.host {
        case "chat.deepseek.com":return "com.deepseek.dsh"
        case "gemini.google.com":return "com.google.GeminiMacOS"
        default:return nil
        }
    }
    var chatHosts:Set<String> {
        if ["www.kimi.com","kimi.com","kimi.moonshot.cn"].contains(url.host) {return ["www.kimi.com","kimi.com","kimi.moonshot.cn"]}
        return [url.host ?? ""]
    }
    var loginHosts:Set<String> {
        var hosts=chatHosts.union(["accounts.google.com","appleid.apple.com","login.microsoftonline.com"])
        if url.host=="chatgpt.com" {hosts.formUnion(["auth.openai.com","auth0.openai.com"])}
        if url.host=="chat.deepseek.com" {hosts.insert("auth.deepseek.com")}
        if chatHosts.contains("www.kimi.com") {hosts.formUnion(["auth.kimi.com","open.weixin.qq.com"])}
        return hosts
    }
    var amount:Bucket {Bucket(name:"手动记录",left:remaining,reset:reset)}

    // Only open ordinary web links on an explicit click. Never load icons or query custom sites in the background.
    static func validate(_ input:String)->URL? {
        let raw=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty,raw.count<=2048,raw.rangeOfCharacter(from:.whitespacesAndNewlines)==nil,
              !raw.contains("\\"),!raw.hasPrefix("/"),raw.rangeOfCharacter(from:.controlCharacters)==nil else{return nil}
        let full=raw.contains("://") ? raw:"https://"+raw
        guard var parts=URLComponents(string:full),parts.scheme?.lowercased()=="https",parts.user==nil,parts.password==nil,
              let host=parts.host?.lowercased(),host.contains("."),!host.hasPrefix("."),!host.hasSuffix("."),!host.contains(".."),
              (1...65535).contains(parts.port ?? 443) else{return nil}
        parts.scheme="https";parts.host=host
        if parts.path.isEmpty {parts.path="/"}
        return parts.url
    }
    static let presets:[Shortcut]=[
        ("Gemini","https://gemini.google.com/app"),("DeepSeek","https://chat.deepseek.com/"),
        ("Kimi","https://www.kimi.com/"),("ChatGPT","https://chatgpt.com/")
    ].map{Shortcut(name:$0.0,url:URL(string:$0.1)!)}
    var color:Color {
        switch url.host {
        case "gemini.google.com":return .indigo
        case "chat.deepseek.com":return .blue
        case "www.kimi.com":return Color(red:0.2,green:0.46,blue:0.95)
        case "chatgpt.com":return Color(red:0.03,green:0.62,blue:0.51)
        default:return Color(hue:Double(name.utf8.reduce(0){($0+Int($1))%360})/360,saturation:0.62,brightness:0.82)
        }
    }
}

enum Agent:Codable,Equatable {
    case builtin(Service)
    case link(Shortcut)
    case empty
    var service:Service? {if case .builtin(let s)=self{return s};return nil}
    var shortcut:Shortcut? {if case .link(let s)=self{return s};return nil}
    var title:String {service?.title ?? shortcut?.name ?? "添加"}
    var tint:Color {service?.tint ?? shortcut?.color ?? .gray}
    var key:String {service?.id ?? shortcut?.url.absoluteString ?? ""}
}

struct Lineup:Codable,Equatable {
    static let capacity=8
    private(set) var slots:[Agent]=Service.allCases.map(Agent.builtin)
        + Array(repeating:.empty,count:capacity-Service.allCases.count)
    var active:[Int] {slots.indices.filter{slots[$0] != .empty}}
    var vacancy:Int? {slots.firstIndex(of:.empty)}
    var overview:[Int] {active + (vacancy.map{[$0]} ?? [])}
    var row:HomeRow {HomeRow(active:active)}
    var choices:[Agent] {
        let all=Service.allCases.map(Agent.builtin)+Shortcut.presets.map(Agent.link)
        return all.filter{choice in !slots.contains{$0.key==choice.key}}
    }
    var valid:Bool {
        let keys=slots.map(\.key).filter{!$0.isEmpty}
        guard slots.count==Self.capacity,keys.count==Set(keys).count else{return false}
        return slots.compactMap(\.shortcut).allSatisfy {s in
            !s.name.isEmpty && s.name.count<=24 && s.url == Shortcut.validate(s.url.absoluteString) &&
            (s.remaining.map{(0...100).contains($0)} ?? true)
        }
    }
    mutating func put(_ agent:Agent,at index:Int) {
        guard slots.indices.contains(index) else{return}
        if agent != .empty,let other=slots.firstIndex(where:{$0.key==agent.key}),other != index {
            slots.swapAt(index,other)
        } else {slots[index]=agent}
    }
    static func load(_ url:URL)->Self {
        guard let data=try? Data(contentsOf:url),var lineup=try? JSONDecoder().decode(Self.self,from:data) else{return Lineup()}
        // Older installations have four saved slots, possibly with gaps.
        if lineup.slots.count==4 {
            lineup.slots += Array(repeating:.empty,count:Self.capacity-4)
        }
        return lineup.valid ? lineup:Lineup()
    }
}

// Keep saved slot identities when closing gaps. The drawing, pointer tracking
// and the native mouse targets use exactly the same column boundaries.
struct HomeRow {
    struct Column:Identifiable {
        let id:Int
        let left:CGFloat
        let right:CGFloat
        var width:CGFloat {right-left}
    }
    static let span=miniSize.width-16
    let columns:[Column]
    let iconSize:CGFloat
    let height:CGFloat
    init(active:[Int]){
        let ids=active.isEmpty ? [0]:active
        func edge(_ i:Int)->CGFloat {(Self.span*CGFloat(i)/CGFloat(ids.count)).rounded()-Self.span/2}
        columns=ids.enumerated().map{Column(id:$0.element,left:edge($0.offset),right:edge($0.offset+1))}
        iconSize=[20,36,29,22,17,16,15,14,13][active.count]
        height=active.count==3 ? 50:48
    }
    func hit(_ x:CGFloat)->Int? {columns.first{$0.left<=x && x<$0.right}?.id}
}

extension Store {
    func edit(_ index:Int?) {
        guard !expanded else{return}
        hoveredIndex=nil
        editing=index
        resize?(false)
    }
    @discardableResult func put(_ agent:Agent,at index:Int)->Bool {
        var next=lineup
        next.put(agent,at:index)
        guard next.valid else{return false}
        if let lineupFile {
            do {try save(JSONEncoder().encode(next),to:lineupFile)}
            catch {feedback("首页保存失败，请检查磁盘空间");return false}
        }
        for (url,portal) in customChats where !next.slots.contains(portal.agent) {
            customChats.removeValue(forKey:url)?.destroy()
        }
        lineup=next
        edit(nil)
        if let s=agent.service {refresh(s)}
        return true
    }
    func selectTile(_ index:Int) {
        let a=lineup.slots[index]
        if let editing {
            if editing==index {edit(nil)}
            else if lineup.slots[editing] == .empty {edit(index)}
            else if a != .empty {put(a,at:editing)}
            else if lineup.slots[editing] != .empty {put(lineup.slots[editing],at:index)}
            else {edit(index)}
        } else {
            switch a {
            case .builtin(let s):showService(s)
            case .link(let link):openChat(link)
            case .empty:edit(index)
            }
        }
    }
    func launch(_ link:Shortcut) {
        guard let u=Shortcut.validate(link.url.absoluteString) else{return}
        close?()
        NSWorkspace.shared.open(u)
    }
    func selectAgent(_ agent:Agent) {
        if let s=agent.service {detail=s}
        else if let shortcut=agent.shortcut {openChat(shortcut)}
    }
    func customize(_ index:Int,existing:Bool) {
        let old=existing ? lineup.slots[index].shortcut:nil
        edit(nil)
        close?()
        input?(index,old)
    }
    func hoverTile(_ index:Int?,lean:CGFloat=0) {
        if let index,lineup.slots[index] == .empty {return}
        guard !expanded,editing==nil else{return}
        // Moving across a single icon should only change its viewing angle.
        let angle=index==nil ? 0:(max(-1,min(1,lean))*8).rounded()/8
        if angle != hoverLean {hoverLean=angle}
        guard hoveredIndex != index else{return}
        let before=hoverHeight
        hoveredIndex=index
        if before != hoverHeight {resize?(false)}
        now=Date()
        guard let s=hovered else{return}
        if now.timeIntervalSince(last[s] ?? .distantPast)>30 {refreshAccount(s,force:true)}
        refreshSchedule()
    }
}
