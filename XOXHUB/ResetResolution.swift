import Foundation

// The publication order is embedded in X post IDs. A preview checked again
// this minute is still older than the official confirmation or withdrawal.
struct ResetResolution:Codable {
    let link:String
    var siteEnd:Date?

    func suppresses(_ item:PublicReset,service:Service)->Bool {
        guard item.state == .announced,let url=item.post,
              let terminal=OfficialPost(link,service:service) else{return false}
        if url==service.resetInfo {return siteEnd != nil && item.end==siteEnd}
        guard let preview=OfficialPost(url,service:service) else{return false}
        return preview.id<=terminal.id
    }
}

extension PublicSchedule {
    // Merge the terminal event before choosing between the official site,
    // the X forecast, and a short-lived offline fallback. Keep one marker
    // per service across restarts, even if a timeline drops its newest post.
    static func resolution(_ s:Service,terminal:OfficialPost?,previous:Self?,site:PublicReset?,now:Date)->ResetResolution? {
        let key=s.radarID
        var saved=previous?.resolutions?[key]
        if let link=saved?.link {
            if let event=OfficialPost(link,service:s),(-300...86400*90).contains(now.timeIntervalSince(event.posted)) {
                if event.id >= (terminal?.id ?? 0) {return saved}
            } else {saved=nil}
        }
        guard let terminal,terminal.service==s,(-300...86400*90).contains(now.timeIntervalSince(terminal.posted)) else{return saved}
        var result=ResetResolution(link:terminal.permalink,siteEnd:saved?.siteEnd)
        // Pages do not supply a post ID. Retire only a previously observed
        // matching deadline, never an unrelated deadline first seen later.
        if let previous,let prior=previous.sites[key],prior.post==s.resetInfo,let end=prior.end,
           end>terminal.posted,end.timeIntervalSince(terminal.posted)<=86400,
           (prior.discovered ?? previous.fetched)<=terminal.posted,site?.end==end || site?.checked==nil {
            result.siteEnd=end
        }
        return result
    }

    func visibleEntry(_ service:Service,account:Snapshot?,at now:Date)->PublicReset? {
        let key=service.radarID
        guard let item=entries[key] else{return nil}
        guard item.state == .announced else{return item}
        if resolutions?[key]?.suppresses(item,service:service)==true {return PublicReset(state:.none)}
        if let notice=notices?[key],notice.kind == .automatic,notice.valid(service,at:now),
           ResetResolution(link:notice.link).suppresses(item,service:service) {return PublicReset(state:.none)}
        if let account,account.provider==service,account.weekUpdatedDuring(item,at:now) {
            return PublicReset(state:.weekUpdated,checked:account.updated)
        }
        return item
    }
}

extension Snapshot {
    private var hasLiveWeek:Bool {
        switch provider {
        case .codex:return source=="Codex App Server"
        case .agy:return source=="Google · agy usage"
        case .grok:return source=="官方用量页"
        case .claude:return source=="官方用量页" || source=="Claude Code · 状态栏"
        }
    }

    // A personal rollover alone never asserts that all users were reset.
    // Require an early move of the same official weekly clock and a balance
    // increase. Normal expiry, a five-hour refresh or an import do not count.
    mutating func observeEarlyWeek(after old:Snapshot?) {
        guard hasLiveWeek,
              let old,old.provider==provider,old.source==source,updated>old.updated,
              let latest=weekly,let prior=old.weekly,prior.name==latest.name,
              latest.name=="每周" || (provider == .agy && latest.name=="Gemini · 每周"),
              !latest.dayOnly,!latest.estimated,!prior.dayOnly,!prior.estimated,
              let end=latest.reset,let oldEnd=prior.reset else{return}
        if end==oldEnd {earlyWeekStart=old.earlyWeekStart;return}
        let start=end.addingTimeInterval(-7*86400)
        guard oldEnd>updated.addingTimeInterval(60),end>oldEnd.addingTimeInterval(60),
              start>=old.updated.addingTimeInterval(-60),start<=updated.addingTimeInterval(60),
              let before=prior.left,let after=latest.left,after>before else{return}
        earlyWeekStart=start
    }

    func weekUpdatedDuring(_ preview:PublicReset,at now:Date)->Bool {
        guard hasLiveWeek,let start=earlyWeekStart,
              let until=preview.end,start<=until,start<=now,let link=preview.post,
              weekly?.reset==start.addingTimeInterval(7*86400) else{return false}
        // An exact forecast has no start. Only correlate a nearby rollover
        // after the public announcement, never an unrelated future event.
        guard start >= (preview.start ?? until.addingTimeInterval(-3600)) else{return false}
        if link==provider.resetInfo {return (preview.discovered ?? .distantFuture)<=start}
        guard let post=OfficialPost(link,service:provider) else{return false}
        return post.posted<=start
    }
}
