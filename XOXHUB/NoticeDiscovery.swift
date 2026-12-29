import Foundation

// Only normalized permalinks survive discovery. Never accept other sites'
// quotations, timestamps, reset counts or inferred schedules.
struct NoticeLinks:Codable {
    var fetched=Date()
    var urls=[String:[String]]()
    var previews=[String:String]()
    var seen=[String]()
    var revisions=[String:String]()

    static func links(_ data:Data,service:Service,at now:Date)->[OfficialPost] {
        guard data.count<3_000_000,let html=String(data:data,encoding:.utf8),
              let re=try? NSRegularExpression(pattern:#"https://(?:www\.)?(?:x|twitter)\.com/[a-zA-Z0-9_]{1,15}/status/\d{15,20}\b"#) else{return []}
        let strings=Set(re.matches(in:html,range:NSRange(html.startIndex...,in:html)).compactMap{m -> String? in
            guard let r=Range(m.range,in:html) else{return nil}
            return String(html[r])
        })
        return strings.compactMap{OfficialPost($0,service:service)}
            .filter{(-300...86400*90).contains(now.timeIntervalSince($0.posted))}
            .sorted{$0.id>$1.id}
    }

    static func discover(using session:URLSession,previous:Self?,revisions:[String:String],force:Bool) async ->Self {
        if !force,let old=previous,old.revisions==revisions,Date().timeIntervalSince(old.fetched)<285,
           old.seen.count==Service.allCases.count {return old}
        let mirrors=["https://resettoken.com/","https://antigravity-resets.com/"]
        var catalog=Self(revisions:revisions)
        var found=[String:Set<String>]()
        await withTaskGroup(of:(Service?,Data?).self){group in
            for service in Service.allCases {
                group.addTask {
                    (service,try? await PublicSchedule.download(URL(string:service.radarLink)!,using:session))
                }
            }
            for page in mirrors {
                group.addTask {(nil,try? await PublicSchedule.download(URL(string:page)!,using:session))}
            }
            for await (target,data) in group {
                guard let data else{continue}
                for s in target.map({[$0]}) ?? Service.allCases {
                    let key=s.radarID
                    if target != nil {
                        catalog.seen.append(key)
                        catalog.previews[key]=ResetIndex.latest(data,service:s)?.permalink
                    }
                    let posts=links(data,service:s,at:Date())
                    for post in posts.prefix(2) {found[key,default:[]].insert(post.permalink)}
                }
            }
        }
        for s in Service.allCases {
            let key=s.radarID
            if !catalog.seen.contains(key) {
                if let old=previous?.urls[key] {found[key,default:[]].formUnion(old)}
                catalog.previews[key]=previous?.previews[key]
            }
            catalog.urls[key]=found[key,default:[]].compactMap{OfficialPost($0,service:s)}
                .sorted{$0.id>$1.id}.prefix(3).map(\.permalink)
        }
        return catalog
    }

    // Poll an explicit pending notice first, then the newest discovered posts.
    // Known links may be reverified if an index is down. They never become
    // announcements unless the platform itself returns matching original text.
    func verify(_ s:Service,session:URLSession,expected:Bool?) async ->(PublicReset,RecentNotice?) {
        let key=s.radarID
        let pending=previews[key]
        var candidates=urls[key] ?? []
        if let pending {candidates.removeAll{$0==pending};candidates.insert(pending,at:0)}
        var unresolved=expected==true || !seen.contains(key)
        let now=Date()
        for link in candidates.prefix(3) {
            guard let post=OfficialPost(link,service:s) else{continue}
            guard let data=try? await PublicSchedule.download(post.embedURL,using:session),
                  let body=post.text(data,at:now) else{
                if link==candidates.first {unresolved=true}
                continue
            }
            if link==pending || link==candidates.first {
                if let update=post.recent(body,at:now) {
                    return (PublicReset(state:unresolved && link != pending ? .unverified:.none),update)
                }
                if now.timeIntervalSince(post.posted)<86400*10,var notice=post.forecast(body),notice.pending(now) {
                    // Do not re-activate old, already superseded index entries.
                    guard link==pending || !seen.contains(key) || expected != false || notice.end != nil else{continue}
                    notice.discovered=fetched
                    notice.checked=Date()
                    return (notice,nil)
                }
            } else if let update=post.recent(body,at:now) {
                return (PublicReset(state:unresolved ? .unverified:.none),update)
            }
        }
        return (PublicReset(state:unresolved ? .unverified:.none),nil)
    }
}
