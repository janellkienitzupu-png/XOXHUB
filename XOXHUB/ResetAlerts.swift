import Foundation

extension Service {
    func trustsResetLink(_ link:String)->Bool {
        link==resetInfo || OfficialPost(link,service:self)?.permalink==link
    }
}

extension Store {
    // Store stable notification identities separately from the short-lived
    // network cache. Reopening the app or rechecking a post cannot replay it.
    func announce(_ schedule:PublicSchedule,at now:Date,defaults:UserDefaults = .standard) {
        let key="deliveredResetNotices"
        var delivered=defaults.stringArray(forKey:key) ?? []
        for s in Service.allCases {
            let id=s.radarID
            func send(_ token:String,_ link:String,_ text:String) {
                guard s.trustsResetLink(link),!delivered.contains(token) else{return}
                delivered.append(token)
                defaults.set(Array(delivered.suffix(128)),forKey:key)
                onEvent(Event(service:s,date:now,source:s.title,work:text,resetAlert:true))
            }
            if let item=schedule.visibleEntry(s,account:values[s],at:now),item.pending(now),let link=item.post,
               let checked=item.checked,(-300...120).contains(now.timeIntervalSince(checked)) {
                let token="preview:"+id+":"+(item.end.map{String(Int($0.timeIntervalSince1970))} ?? link)
                let info=item.end==nil ? "具体时间待公布":item.timeLabel+"\n"+item.rangeText
                send(token,link,info)
            }
            if let notice=schedule.notices?[id],notice.kind == .automatic,notice.valid(s,at:now),
               now.timeIntervalSince(notice.published)<3600 {
                send("issued:"+notice.link,notice.link,notice.title+" · "+fmt(notice.published,"M/d HH:mm")+" 发布")
            }
        }
    }
}
