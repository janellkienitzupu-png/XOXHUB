import Foundation

extension Service {
    var radarID:String {self == .agy ? "antigravity":rawValue}
    var radarLink:String {"https://radarultra.com/zh-hans/"+radarID}
}

extension Bucket {
    var isWeekly:Bool {name=="每周" || name.hasSuffix("· 每周")}
}

extension Snapshot {
    // A five-hour allowance can reset sooner than the weekly one. Never
    // relabel the first available window as the user's weekly reset.
    var weekly:Bucket? {
        let list=cells.filter(\.isWeekly)
        return list.first{$0.name=="每周"} ?? list.first{$0.reset != nil} ?? list.first
    }
}

// Public announcements have no personal balance and never enter Quotas.json.
struct PublicReset:Codable {
    enum State:String,Codable {case none,unverified,announced}
    let state:State
    var post:String?
    var start:Date?
    var end:Date?
    var pacificDay=false
    var checked:Date?
    var discovered:Date?

    func pending(_ now:Date)->Bool {state == .announced && post != nil && (end.map{$0>now} ?? true)}
    func activeDeadline(_ now:Date)->Date? {pending(now) ? end:nil}
    func phase(_ now:Date)->String {
        switch state {
        case .none:return "暂无预告"
        case .unverified:return "待官方核实"
        case .announced:return !pending(now) ? "预告已到期":end==nil ? "时间待定":"预计"
        }
    }
    var rangeText:String {
        guard let end else{return "时间待定"}
        if let start,start<end {return fmt(start,"M/d HH:mm")+" – "+fmt(end,"M/d HH:mm")}
        return fmt(end,"M/d HH:mm")+" 前"
    }
}

// Radar Ultra is a discovery index only. Retain just which pages to search
// and candidate permalinks. Never import its text, dates, timers or balances.
enum ResetIndex {
    static let page=URL(string:"https://radarultra.com/zh-hans")!
    private static func field(_ value:Any?)->Any? {
        guard let pair=value as? [Any],pair.count==2,let kind=pair[0] as? Int else{return nil}
        if kind==0 {return pair[1]}
        if kind==1,let items=pair[1] as? [Any] {return items.compactMap{field($0)}}
        return nil
    }
    private static func document(_ key:String,in data:Data)throws->Dict {
        guard data.count<=3_000_000,let html=String(data:data,encoding:.utf8) else{throw Issue("预告页面不可用")}
        for part in html.components(separatedBy:" props=\"").dropFirst(){
            let raw=part.prefix(while:{$0 != "\"" })
            guard raw.contains(key) else{continue}
            let decoded=String(raw).replacingOccurrences(of:"&quot;",with:"\"")
                .replacingOccurrences(of:"&#34;",with:"\"").replacingOccurrences(of:"&#39;",with:"'")
                .replacingOccurrences(of:"&lt;",with:"<").replacingOccurrences(of:"&gt;",with:">")
                .replacingOccurrences(of:"&amp;",with:"&")
            if let props=json(Data(decoded.utf8)),let value=field(props[key]) as? Dict {return value}
        }
        throw Issue("预告数据格式有变")
    }
    static func candidates(_ data:Data,at now:Date)throws->([Service:Bool],[String:String]) {
        let summary=try document("initialHomeSummary",in:data)
        guard let generated=instant(field(summary["generatedAt"])),
              generated<=now.addingTimeInterval(300),now.timeIntervalSince(generated)<86400,
              let cards=field(summary["subjects"]) as? [Dict] else{throw Issue("索引已过期或格式有变")}
        var result=[Service:Bool]()
        var revisions=[String:String]()
        for card in cards {
            guard let id=field(card["id"]) as? String,let s=Service.allCases.first(where:{$0.radarID==id}),
                  let resets=field(card["resets"]) as? Dict,let upcoming=field(resets["upcoming"]) else{continue}
            // An opaque change token only invalidates the link catalogue.
            let capsule=field(card["resetCapsule"]) as? Dict
            let latest=field(capsule?["latestLanded"]) as? Dict
            revisions[id]=(field(latest?["at"]) as? String ?? "")+(upcoming is NSNull ? "-":"+")
            if upcoming is NSNull {result[s]=false;continue}
            if let next=upcoming as? Dict,let kinds=field(next["kinds"]) as? [String],!kinds.isEmpty {
                result[s]=kinds.contains("hard")
            }
        }
        guard !result.isEmpty else{throw Issue("无法读取预告索引")}
        return (result,revisions)
    }

    static func latest(_ data:Data,service:Service)->OfficialPost? {
        guard let doc=try? document("initialProductHistory",in:data),
              field(doc["id"]) as? String==service.radarID,
              let history=field(doc["history"]) as? Dict,
              let pending=field(history["pendingResetActions"]) as? [Dict] else{return nil}
        var candidates=[OfficialPost]()
        for event in pending {
            guard (field(event["pendingEffects"]) as? [String])?.contains("hard_reset")==true,
                  let posts=field(event["noticeTimeline"]) as? [Dict] else{continue}
            for post in posts where (field(post["kinds"]) as? [String])?.contains("preview")==true {
                if let url=field(post["sourceUrl"]) as? String,let link=OfficialPost(url,service:service) {
                    candidates.append(link)
                }
            }
        }
        return candidates.max{$0.id<$1.id}
    }
}

struct PublicSchedule:Codable {
    let fetched:Date
    let entries:[String:PublicReset]
    var sites=[String:PublicReset]()
    var notices:[String:RecentNotice]?
    var catalog:NoticeLinks?
    static let cache=support.appendingPathComponent("PublicResets.json")
    static let lifetime:TimeInterval=600

    static func download(_ url:URL,using session:URLSession) async throws -> Data {
        let (data,response)=try await session.data(from:url)
        #if TESTING
        if CommandLine.arguments.contains("--resets-qa"){
            print("Fetch",url.host ?? "",response.url?.host ?? "",response.url?.path ?? "",(response as? HTTPURLResponse)?.statusCode ?? 0,data.count)
        }
        #endif
        guard let http=response as? HTTPURLResponse,http.statusCode==200,http.url?.host==url.host,
              http.url?.scheme=="https",http.url?.path==url.path else{throw Issue("无法获取重置预告")}
        return data
    }
    static func sites(using session:URLSession,previous:Self?,force:Bool) async ->[String:PublicReset] {
        var result=[String:PublicReset]()
        await withTaskGroup(of:(String,PublicReset).self){group in
            for s in Service.allCases {
                let key=s.radarID
                if !force,let old=previous?.sites[key],Date().timeIntervalSince(old.checked ?? .distantPast)<285,
                   old.end.map({$0>Date()}) ?? true {
                    result[key]=old
                    continue
                }
                group.addTask {
                    do {
                        let data=try await download(URL(string:s.resetInfo)!,using:session)
                        var item=try OfficialPage.check(data,service:s,at:Date())
                        item.checked=Date()
                        return (key,item)
                    } catch {
                        return (key,PublicReset(state:.unverified))
                    }
                }
            }
            for await (id,item) in group {result[id]=item}
        }
        return result
    }

    static func load(previous:Self?,force:Bool) async ->Self? {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest=9
        config.timeoutIntervalForResource=15
        let session=URLSession(configuration:config)
        defer {session.finishTasksAndInvalidate()}
        async let checks=sites(using:session,previous:previous,force:force)
        var candidates=[Service:Bool]()
        var revisions=[String:String]()
        if let data=try? await download(ResetIndex.page,using:session),
           let found=try? ResetIndex.candidates(data,at:Date()) {(candidates,revisions)=found}
        let links=await NoticeLinks.discover(using:session,previous:previous?.catalog,revisions:revisions,force:force)
        var records=[String:PublicReset]()
        var notices=[String:RecentNotice]()
        await withTaskGroup(of:(String,PublicReset,RecentNotice?).self){group in
            for s in Service.allCases {
                let possible=candidates[s]
                group.addTask {
                    let (item,update)=await links.verify(s,session:session,expected:possible)
                    return (s.radarID,item,update)
                }
            }
            for await (id,item,update) in group {records[id]=item;notices[id]=update}
        }
        let pages=await checks
        guard !notices.isEmpty || records.values.contains(where:{$0.state == .announced}) || pages.values.contains(where:{$0.checked != nil}) else{return nil}
        for s in Service.allCases {
            let key=s.radarID
            guard let site=pages[key] else{continue}
            if site.activeDeadline(Date()) != nil {
                records[key]=site
            } else if records[key]?.state == PublicReset.State.none,site.checked==nil {
                records[key]=PublicReset(state:.unverified)
            } else if records[key]==nil {
                records[key]=PublicReset(state:.unverified)
            }
        }
        return Self(fetched:Date(),entries:records,sites:pages,notices:notices,catalog:links)
    }
}

extension Store {
    func publicReset(_ s:Service)->PublicReset? {
        guard !publicFailed,let schedule=publicSchedule,
              now.timeIntervalSince(schedule.fetched)<PublicSchedule.lifetime,
              let item=schedule.entries[s.radarID] else{return nil}
        if item.state == .announced {
            guard let url=item.post,item.checked != nil,
                  url==s.resetInfo || OfficialPost(url,service:s)?.permalink==url else{return PublicReset(state:.unverified)}
        }
        return item
    }

    func recentNotice(_ s:Service)->RecentNotice? {
        guard publicReset(s) != nil,let item=publicSchedule?.notices?[s.radarID],
              item.valid(s,at:now) else{return nil}
        return item
    }

    func refreshSchedule(force:Bool=false) {
        guard trackPublicResets,!publicLoading,Date().timeIntervalSince(lastPublicCheck)>=(force ? 10:55) else{return}
        publicLoading=true
        lastPublicCheck=Date()
        let previous=publicSchedule
        Task { @MainActor [weak self] in
            let fresh=await PublicSchedule.load(previous:previous,force:force)
            guard let self else{return}
            self.publicSchedule=fresh
            self.publicFailed=fresh==nil
            self.publicLoading=false
            if let fresh {
                try? save(JSONEncoder().encode(fresh),to:PublicSchedule.cache)
                for s in Service.allCases {
                    let key=s.radarID
                    let changed=previous?.entries[key]?.post != fresh.entries[key]?.post
                    let newReset=fresh.notices?[key]?.kind == .automatic && fresh.notices?[key]?.link != previous?.notices?[key]?.link
                    if self.monitoring,changed || newReset {
                        self.refreshAccount(s,force:true)
                    }
                }
            } else {try? FileManager.default.removeItem(at:PublicSchedule.cache)}
        }
    }
}
