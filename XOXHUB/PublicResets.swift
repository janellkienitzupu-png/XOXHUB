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
    enum State:String,Codable {case none,unverified,announced,weekUpdated,failed}
    let state:State
    var post:String?
    var start:Date?
    var end:Date?
    var pacificDay=false
    var deadlineOnly:Bool?
    var checked:Date?
    var discovered:Date?

    func pending(_ now:Date)->Bool {state == .announced && post != nil && (end.map{$0>now} ?? true)}
    func activeDeadline(_ now:Date)->Date? {pending(now) ? end:nil}
    func phase(_ now:Date)->String {
        switch state {
        case .none:return "暂无预告"
        case .unverified:return "待官方核实"
        case .failed:return "查询失败"
        case .weekUpdated:return "周额度已更新"
        case .announced:
            guard pending(now) else{return "预告已到期"}
            if let start,start<=now {return "等待官方确认"}
            return end==nil ? "时间待定":"预计"
        }
    }
    var rangeText:String {
        guard let end else{return "时间待定"}
        if let start,start<end {return fmt(start,"M/d HH:mm")+" – "+fmt(end,"M/d HH:mm")}
        return fmt(end,"M/d HH:mm")+(deadlineOnly==true ? " 前":"")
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
    private static func properties(_ raw:String)->Dict? {
        let decoded=raw.replacingOccurrences(of:"&quot;",with:"\"",options:.literal)
            .replacingOccurrences(of:"&#34;",with:"\"",options:.literal).replacingOccurrences(of:"&#39;",with:"'",options:.literal)
            .replacingOccurrences(of:"&lt;",with:"<",options:.literal).replacingOccurrences(of:"&gt;",with:">",options:.literal)
            .replacingOccurrences(of:"&amp;",with:"&",options:.literal)
        return json(Data(decoded.utf8))
    }
    // Decode just the needed field on known pages. The full props decoder
    // below remains the fallback if the page changes field order or escaping.
    private static func fragment(_ key:String,before next:String,in data:Data)->Any? {
        guard data.count<=3_000_000,
              let start=data.range(of:Data(("&quot;"+key+"&quot;:").utf8)),
              let end=data.range(of:Data((",&quot;"+next+"&quot;:").utf8),in:start.upperBound..<data.endIndex),
              let raw=String(data:data[start.lowerBound..<end.lowerBound],encoding:.utf8),
              let attrs=properties("{"+raw+"}") else{return nil}
        return field(attrs[key])
    }
    private static func document(_ key:String,in data:Data)throws->Dict {
        guard data.count<=3_000_000,let html=String(data:data,encoding:.utf8) else{throw Issue("预告页面不可用")}
        for part in html.components(separatedBy:" props=\"").dropFirst(){
            let raw=part.prefix(while:{$0 != "\"" })
            guard raw.contains(key) else{continue}
            if let props=properties(String(raw)),let value=field(props[key]) as? Dict {return value}
        }
        throw Issue("预告数据格式有变")
    }
    struct Summary {
        let hints:[Service:Bool]
        let expires:Date
    }
    static func candidates(_ data:Data,at now:Date)throws->Summary {
        let summary=try (fragment("initialHomeSummary",before:"initialHeadlines",in:data) as? Dict) ?? document("initialHomeSummary",in:data)
        guard let generated=instant(field(summary["generatedAt"])),
              generated<=now.addingTimeInterval(300),now.timeIntervalSince(generated)<86400,
              let cards=field(summary["subjects"]) as? [Dict] else{throw Issue("索引已过期或格式有变")}
        var result=[Service:Bool]()
        for card in cards {
            guard let id=field(card["id"]) as? String,let s=Service.allCases.first(where:{$0.radarID==id}),
                  let resets=field(card["resets"]) as? Dict,let upcoming=field(resets["upcoming"]) else{continue}
            if upcoming is NSNull {result[s]=false;continue}
            if let next=upcoming as? Dict,let kinds=field(next["kinds"]) as? [String],!kinds.isEmpty {
                result[s]=kinds.contains("hard")
            }
        }
        guard !result.isEmpty else{throw Issue("无法读取预告索引")}
        return Summary(hints:result,expires:generated.addingTimeInterval(86400))
    }

    // A valid, empty history has no pending preview. A challenge page or
    // unexpected schema must remain distinguishable from an empty history.
    static func history(_ data:Data,service:Service)throws->OfficialPost? {
        let pending:[Dict]
        let marker="&quot;initialProductHistory&quot;:[0,{&quot;id&quot;:[0,&quot;"+service.radarID+"&quot;]"
        if data.range(of:Data(marker.utf8)) != nil,
           let items=fragment("pendingResetActions",before:"eventSlugs",in:data) as? [Dict] {
            pending=items
        } else {
            let doc=try document("initialProductHistory",in:data)
            guard field(doc["id"]) as? String==service.radarID,
                  let history=field(doc["history"]) as? Dict,
                  let items=field(history["pendingResetActions"]) as? [Dict] else{throw Issue("预告索引格式有变")}
            pending=items
        }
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
    var resolutions:[String:ResetResolution]?
    var verifiedOriginals:[String]?
    static let cache=support.appendingPathComponent("PublicResets.json")
    static let lifetime:TimeInterval=600
    var sourceStatus:String {
        let count=sites.values.filter{$0.checked != nil}.count
        let direct=catalog?.directOK?.count ?? 0
        let originals=verifiedOriginals?.count ?? 0
        return fmt(fetched,"HH:mm")+"  官网 \(count)/4 · X 原帖 \(originals)/4 · 时间线 \(direct)/4"
    }

    static func sites(using client:ResetTransport,session:URLSession,classifier:NoticeClassifier?) async ->[String:PublicReset] {
        var result=[String:PublicReset]()
        await withTaskGroup(of:(String,PublicReset).self){group in
            for s in Service.allCases {
                let key=s.radarID
                group.addTask {
                    do {
                        let report=try await client.sites.read(URL(string:s.resetInfo)!,using:session) {data in
                            try OfficialPage.scan(data,service:s,at:Date())
                        } expires: { $0.expires }
                        var item=await report.verified(s,at:Date(),classifier:classifier)
                        item.checked=Date()
                        return (key,item)
                    } catch {
                        return (key,PublicReset(state:.failed))
                    }
                }
            }
            for await (id,item) in group {result[id]=item}
        }
        return result
    }

    static func hints(using client:ResetTransport,session:URLSession) async ->[Service:Bool] {
        let page=try? await client.summary.read(ResetIndex.page,using:session) {data in
            try ResetIndex.candidates(data,at:Date())
        } expires: { $0.expires }
        return page?.hints ?? [:]
    }

    static func load(previous:Self?,using client:ResetTransport = .shared,classifier:NoticeClassifier?=nil) async ->Self? {
        let session=client.makeSession()
        defer {session.finishTasksAndInvalidate()}
        async let checks=sites(using:client,session:session,classifier:classifier)
        async let hints=hints(using:client,session:session)
        let links=await NoticeLinks.discover(using:client,session:session,previous:previous?.catalog)
        let candidates=await hints
        var records=[String:PublicReset]()
        var notices=[String:RecentNotice]()
        var terminals=[String:OfficialPost]()
        var verified=[String]()
        await withTaskGroup(of:(String,NoticeLinks.Review).self){group in
            for s in Service.allCases {
                let possible=candidates[s]
                group.addTask {
                    let review=await links.verify(s,session:session,expected:possible,classifier:classifier)
                    return (s.radarID,review)
                }
            }
            for await (id,review) in group {
                records[id]=review.entry;notices[id]=review.update;terminals[id]=review.terminal
                if review.originalRead {verified.append(id)}
            }
        }
        var pages=await checks
        guard !terminals.isEmpty || !notices.isEmpty || records.values.contains(where:{$0.state == .announced}) || pages.values.contains(where:{$0.checked != nil}) else{return nil}
        var resolutions=[String:ResetResolution]()
        for s in Service.allCases {
            let key=s.radarID
            guard var site=pages[key] else{continue}
            if site.state == .announced {
                let prior=previous?.sites[key]
                let firstSeen=prior?.end==site.end ? (prior?.discovered ?? prior?.checked):nil
                site.discovered=firstSeen ?? site.checked
                pages[key]=site
            }
            let closed=resolution(s,terminal:terminals[key],previous:previous,site:site,now:Date())
            resolutions[key]=closed
            if let item=records[key],closed?.suppresses(item,service:s)==true {
                records[key]=PublicReset(state:.none)
            }
            if closed?.suppresses(site,service:s)==true {site=PublicReset(state:.none,checked:site.checked)}
            if let siteDate=site.activeDeadline(Date()),
               siteDate <= (records[key]?.activeDeadline(Date()) ?? .distantFuture) {
                records[key]=site
            } else if records[key]?.state == .failed || (site.checked==nil && records[key]?.state != .announced),
                      let old=previous?.entries[key],old.pending(Date()),let checked=old.checked,
                      Date().timeIntervalSince(checked)<Self.lifetime,
                      closed?.suppresses(old,service:s) != true,
                      (old.post==s.resetInfo ? site.checked==nil : records[key]?.state == .failed) {
                // A transient outage may reuse an actual verification for at most
                // ten minutes. Never advance its timestamp or the announced range.
                records[key]=old
            } else if records[key]?.state == PublicReset.State.none,site.checked==nil,terminals[key]==nil {
                records[key]=PublicReset(state:.failed)
            } else if records[key]==nil {
                records[key]=PublicReset(state:.unverified)
            }
        }
        return Self(fetched:Date(),entries:records,sites:pages,notices:notices,catalog:links,resolutions:resolutions,verifiedOriginals:verified.sorted())
    }
}

extension Store {
    func publicReset(_ s:Service)->PublicReset? {
        guard !publicFailed,let schedule=publicSchedule,
              now.timeIntervalSince(schedule.fetched)<PublicSchedule.lifetime,
              let item=schedule.visibleEntry(s,account:values[s],at:now) else{return nil}
        if item.state == .announced {
            guard let url=item.post,let checked=item.checked,now.timeIntervalSince(checked)<PublicSchedule.lifetime,
                  s.trustsResetLink(url) else{return PublicReset(state:.unverified)}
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
        let classifier:NoticeClassifier? = semanticEnabled && modelInstalled ? .shared:nil
        Task { @MainActor [weak self] in
            let fresh=await PublicSchedule.load(previous:previous,classifier:classifier)
            let paused=await classifier?.retrying() ?? false
            guard let self else{return}
            self.modelRetrying=paused
            self.lastPollFailed=fresh==nil
            self.publicFailed=fresh==nil && Date().timeIntervalSince(previous?.fetched ?? .distantPast)>=PublicSchedule.lifetime
            self.publicLoading=false
            if let fresh {
                self.publicSchedule=fresh
                if self.monitoring {self.announce(fresh,at:Date())}
                try? save(JSONEncoder().encode(fresh),to:PublicSchedule.cache)
                for s in Service.allCases {
                    let key=s.radarID
                    let changed=previous?.entries[key]?.post != fresh.entries[key]?.post || previous?.entries[key]?.end != fresh.entries[key]?.end
                    let newReset=fresh.notices?[key]?.kind == .automatic && fresh.notices?[key]?.link != previous?.notices?[key]?.link
                    if self.monitoring,changed || newReset {
                        self.refreshAccount(s,force:true)
                    }
                }
            }
        }
    }
}
