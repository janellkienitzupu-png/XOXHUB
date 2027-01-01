import AppKit
import Foundation

// Keep integration tests in an isolated directory, including their cache.
@MainActor func checkResetPair()throws {
    guard support.path.hasPrefix("/private/tmp/tide-test-") else{throw Issue("need temp root")}
    NSApplication.shared.setActivationPolicy(.accessory)
    let d=Desktop()
    let store=d.store
    if let idx=CommandLine.arguments.firstIndex(of:"--snapshot"),idx+1<CommandLine.arguments.count {
        let file=URL(fileURLWithPath:CommandLine.arguments[idx+1])
        let data=try Data(contentsOf:file)
        for snap in try JSONDecoder().decode([Snapshot].self,from:data){store.values[snap.provider]=snap}
    }
    if let idx=CommandLine.arguments.firstIndex(of:"--previous-schedule"),idx+1<CommandLine.arguments.count {
        let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[idx+1]))
        store.publicSchedule=try JSONDecoder().decode(PublicSchedule.self,from:data)
    }
    store.trackPublicResets=true
    store.refreshSchedule()
    let deadline=Date().addingTimeInterval(100)
    while store.publicLoading && Date()<deadline {LightingChecks.pump(0.05)}
    guard !store.publicFailed else{throw Issue("Network or page parse error")}
    _=try JSONDecoder().decode(PublicSchedule.self,from:Data(contentsOf:PublicSchedule.cache))
    guard let schedule=store.publicSchedule else{throw Issue("no public data")}
    print("Updated",fmt(schedule.fetched,"M/d HH:mm"),"local time")
    for service in Service.allCases {
        store.last[service]=Date()
        guard let item=store.publicReset(service) else{throw Issue("Missing provider "+service.title)}
        if let note=store.recentNotice(service) {
            print(service.title,note.title,fmt(note.published,"M/d HH:mm"),note.link)
            guard !store.due.contains(where:{$0.forecast && $0.at==note.published}) else{throw Issue("posted time on calendar")}
        }
        print(service.title,item.phase(store.now),item.rangeText,item.post ?? "-","weekly",store.values[service]?.weekly?.absolute(store.now) ?? "-")
    }
    if let preview=schedule.entries["codex"],preview.activeDeadline(Date()) != nil {
        let suite="live-schedule-"+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        let old=UserDefaults.standard.object(forKey:"quiet")
        defer {defaults.removePersistentDomain(forName:suite);UserDefaults.standard.set(old,forKey:"quiet")}
        d.layout()
        store.alerts=true
        store.popup={ [weak d] event,test in d?.enqueue(event,test) }
        let selected=PublicSchedule(fetched:schedule.fetched,entries:["codex":preview])
        store.announce(selected,at:Date(),defaults:defaults)
        store.announce(selected,at:Date(),defaults:defaults)
        LightingChecks.pump(1.1)
        guard let toast=d.toast,d.queue.isEmpty,store.log.count==1,
              store.log.first?.info.contains(preview.rangeText)==true else{throw Issue("Forecast popup or deduplication failed")}
        let (image,_,_)=try LightingChecks.capture(d.toastLight)
        try image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"forecast-toast.png"))
        try LightingChecks.click(toast,x:0,y:36)
        LightingChecks.pump(0.12)
        guard d.toast==nil,store.windows.isEmpty,store.chats.isEmpty else{throw Issue("Forecast should only dismiss")}
        print("Verified live forecast banner, time, suppression and dismissal")
    }
    store.lineup.put(.empty,at:2)
    d.layout();d.show()
    defer {d.hide()}
    LightingChecks.pump(0.75)
    func capture(_ label:String)throws {
        LightingChecks.pump(0.28)
        let (image,_,_)=try LightingChecks.capture(d.panelLight)
        try image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:label+".png"))
    }
    for (s,dx) in [(Service.codex,-67),(Service.agy,0),(Service.grok,67)]{
        d.trackTile(CGPoint(x:d.region.midX+CGFloat(dx),y:d.region.maxY-40))
        guard store.hovered==s else{throw Issue("hover did not reach "+s.title)}
        try capture("hover-"+s.id)
    }
    store.showService(.codex)
    try capture("codex-detail")
    store.detail=nil;store.page=1
    try capture("dates")
    if let end=store.publicReset(.codex)?.activeDeadline(store.now) {
        guard store.due.contains(where:{$0.forecast && $0.at==end && $0.provider.service == .codex}) else{throw Issue("Missing forecast on calendar")}
    }
    if let weekly=store.values[.codex]?.weekly?.reset {
        guard store.due.contains(where:{!$0.forecast && $0.at==weekly && $0.provider.service == .codex}) else{throw Issue("Missing weekly reset")}
    }
    store.showService(.agy);try capture("agy-detail")
    store.showService(.grok);try capture("grok-detail")
    store.showService(.claude);try capture("claude-detail")
    store.detail=nil;store.page=3;try capture("model-preferences")
    print(schedule.sourceStatus,"model installed",store.modelInstalled,"enabled",store.semanticEnabled,"inferences",NoticeClassifier.shared.runs)
    store.expand(false);store.hover(.codex)
    store.publicFailed=true
    guard store.due.allSatisfy({!$0.forecast}) else{throw Issue("offline forecast")}
    try capture("unavailable")
    store.publicSchedule=nil
    try capture("offline")
    print("Independent resets, calendar, hover, provider switch and offline capture passed")
}

func testResetSources(_ check:(Bool,String)->Void)throws {
    let now=instant("2026-12-29T09:00:00Z")!
    let uid="2137714741552595054"
    let url="https://x.com/thsottiaux/status/"+uid
    guard let post=OfficialPost(url,service:.codex) else{throw Issue("Post URL rejected")}
    check(OfficialPost(url,service:.claude)==nil,"wrong provider")
    check(OfficialPost(url.replacingOccurrences(of:"x.com",with:"x.com.example.org"),service:.codex)==nil,"fake host")
    check(OfficialPost(url+"/track",service:.codex)==nil,"no suffix")
    check(OfficialPost(url.replacingOccurrences(of:"thsottiaux",with:"news"),service:.codex)==nil,"unknown author")
    func notice(_ body:String,author:String="thsottiaux",target:String?=nil)->PublicReset? {
        let object:Dict=["url":target ?? url,"author_url":"https://x.com/"+author,
                         "provider_name":"X","provider_url":"https://x.com","html":"<blockquote><p lang=\"en\">"+body+"</p></blockquote>"]
        return post.verify(try! JSONSerialization.data(withJSONObject:object),at:now)
    }
    let valid="We will reset again tomorrow"
    check(notice(valid,author:"test")==nil,"official response author mismatch")
    check(notice(valid,target:url+"0")==nil,"official response id mismatch")
    guard var record=notice(valid) else{throw Issue("Legitimate forecast rejected")}
    let deadline=instant("2026-12-30T07:59:59.999Z")!
    check(record.start==instant("2026-12-29T08:00:00Z"),"original PT calendar date across UTC midnight")
    check(abs(record.end!.timeIntervalSince(deadline))<0.002,"local end of Pacific day")
    check(record.activeDeadline(deadline.addingTimeInterval(1))==nil,"forecast expires")
    for text in ["We will not reset tomorrow","We will reset passwords tomorrow","We will reset tomorrow if possible",
                 "The reset has already happened","We will reset tomorrow. Cancelled.","We will reset your banked cards tomorrow","Will reset tomorrow?"] {
        check(notice(text)==nil,"ambiguous, cancelled or non-quota event")
    }
    check(notice("We will reset soon")?.end==nil,"no fabricated time")
    check(notice("We will reset in 3 hours")?.end==post.posted.addingTimeInterval(10800),"explicit offset")
    let exact="We will reset usage limits on December 30, 2026 at 4:10 PM PT"
    check(notice(exact)?.end==instant("2026-12-31T00:10:00Z"),"explicit time in a post")
    func page(_ text:String,_ s:Service) throws -> PublicReset {
        try OfficialPage.check(Data("<html><p>Usage limits</p><p>\(text)</p></html>".utf8),service:s,at:now)
    }
    for s in Service.allCases {
        let a=try page(exact,s)
        check(a.post==s.resetInfo && a.end==instant("2026-12-31T00:10:00Z"),"official site "+s.id)
        let expired=try page(exact.replacingOccurrences(of:"30",with:"10"),s)
        check(expired.end==nil,"expired event excluded "+s.id)
    }
    for sample in ["Your weekly limits will reset on December 30, 2026 at 5 pm PT",
                   "We will reset usage limits if you redeem by December 30, 2026 at 5 pm PT",
                   "We will reset your quota on December 30, 2026 at 5 pm",
                   "We will reset usage on February 30, 2027 at 5 pm PT"] {
        let r=try page(sample,.codex)
        check(r.end==nil,"reject recurring, redeemable, invalid or timezone-less announcements")
    }
    check(OfficialPage.absoluteTime("June 1, 2027 at 9am PT")==instant("2027-06-01T16:00:00Z"),"summer offset")
    let store=Store()
    store.now=now
    let weekly=Bucket(name:"每周",left:85,reset:now.addingTimeInterval(500000))
    let session=Bucket(name:"5 小时",left:5,reset:now.addingTimeInterval(600))
    store.values[.codex]=Snapshot(provider:.codex,source:"test",cells:[session,weekly])
    check(store.values[.codex]?.weekly?.reset==weekly.reset,"do not label five-hour window as weekly")
    record.checked=now
    store.publicSchedule=PublicSchedule(fetched:now,entries:["codex":record])
    check(store.due.count==4 && store.due.filter(\.forecast).map(\.at)==[record.start!,record.end!],"both forecast edges kept separate from personal dates")
    store.publicFailed=true
    check(store.due.count==2 && store.values[.codex]?.weekly?.percent=="85%","source failure preserves individual quota")
    store.publicFailed=false
    store.now=now.addingTimeInterval(PublicSchedule.lifetime+1)
    check(!store.due.contains(where:\.forecast),"stale forecast removed")
    store.now=now
    store.publicSchedule=PublicSchedule(fetched:now,entries:["codex":PublicReset(state:.unverified,post:url,end:deadline)])
    check(!store.due.contains(where:\.forecast),"unverified timing never enters calendar")
    record.post="https://example.org/invalid"
    store.publicSchedule=PublicSchedule(fetched:now,entries:["codex":record])
    check(store.publicReset(.codex)?.state == .unverified,"cached permalink still validated")
}

func testRecentNotices(_ check:(Bool,String)->Void)throws {
    let now=instant("2026-12-29T11:00:00Z")!
    let agy=OfficialPost("https://x.com/_mohansolo/status/2137657618319728735",service:.agy)!
    let announcement="resetting gemini quota again for all antigravity users without changing weekly refresh time!"
    let item=agy.recent(announcement,at:now)
    check(item?.kind == .automatic && item?.preservesWeek==true,"immediate AGY notice retains week")
    check(agy.forecast(announcement)==nil,"immediate announcement not treated as a preview")
    check(abs(item!.published.timeIntervalSince(instant("2026-12-28T21:11:06Z")!))<1,"AGY publication instant")
    check(!item!.valid(.grok,at:now),"provider isolation")
    check(!item!.valid(.agy,at:now.addingTimeInterval(900)),"recheck required after a long interruption")
    check(agy.recent("not resetting gemini quota for all antigravity users",at:now)==nil,"negative notice")
    check(agy.recent("we will reset gemini quota tomorrow",at:now)==nil,"future reset is not a completed one")
    let promo="we've doubled weekly limits for all grok bot users through january 4."
    let grok=OfficialPost("https://x.com/bot/status/2135511441415491678",service:.grok)!
    check(grok.recent(promo,at:now)?.kind == .doubleUsage && grok.forecast(promo)==nil,"Grok promotion cannot trigger a reset")
    var activity=NoticeLinks.Review(unresolved:false)
    activity.read(grok,body:promo,now:now)
    let older=OfficialPost("https://x.com/bot/status/2119871982946971659",service:.grok)!
    activity.read(older,body:"we've reset weekly limits for all grok bot users",now:now)
    check(activity.update?.kind == .doubleUsage && activity.entry.end==nil,"older reset cannot replace current Grok activity")
    let claude=OfficialPost("https://x.com/ClaudeDevs/status/2135099285721289000",service:.claude)!
    check(claude.recent("we're giving you up to 2x usage until jan 3",at:now)?.kind == .doubleUsage,"Claude developer notice")
    check(claude.recent("we've given users a free reset. use it by tomorrow",at:now)?.kind == .manual,"manual exception")
    let codex=OfficialPost("https://x.com/thsottiaux/status/2137714741552595054",service:.codex)!
    check(codex.forecast("reset landing tomorrow by 4pm pst")?.end==instant("2026-12-30T00:00:00Z"),"relative date and explicit time in PT")
    check(codex.forecast("reset lands before 6:15pm pst today")?.end==instant("2026-12-29T02:15:00Z"),"explicit minutes before today")
    check(codex.forecast("reset lands at 10am tomorrow")?.end==nil,"no unsupported timezone assumptions")
    let urls=NoticeLinks.links(Data((agy.permalink+" "+agy.permalink+" "+codex.permalink).utf8),service:.agy,at:now)
    check(urls.count==1 && urls.first?.id==agy.id,"deduplicate links and exclude wrong providers")
    let d=Store();d.now=now
    d.publicSchedule=PublicSchedule(fetched:now,entries:["antigravity":PublicReset(state:.none)],notices:["antigravity":item!])
    check(d.recentNotice(.agy)?.published==agy.posted && d.due.isEmpty,"announcement date is never a reset deadline")
}

func testResetMonitoring(_ check:(Bool,String)->Void)throws {
    let now=instant("2026-12-31T07:00:00Z")!
    let url="https://x.com/thsottiaux/status/2138509638547222619"
    let post=OfficialPost(url,service:.codex)!
    let payload:Dict=["provider_name":"X","provider_url":"https://x.com","url":url,
                      "author_url":"https://x.com/thsottiaux","html":"<blockquote><p lang=\"en\">Tomorrow = Reset</p></blockquote>"]
    let jsonData=try JSONSerialization.data(withJSONObject:payload)
    guard var record=post.verify(jsonData,at:now) else{throw Issue("missed day-first Codex post")}
    record.checked=now
    check(record.start==instant("2026-12-31T08:00:00Z") && record.pacificDay,"day-first post uses publication date in PT")
    check(abs(record.end!.timeIntervalSince(instant("2027-01-01T08:00:00Z")!))<0.002,"year boundary in user zone")
    check(record.countdown(now)=="距预计开始 01:00:00","before forecast range")
    check(record.countdown(record.start!)==nil && record.phase(record.start!)=="等待官方确认","window end is not the next refill")
    check(record.countdown(record.end!)==nil,"no countdown after range")
    for text in ["Tomorrow = Reset!", "Tomorrow, we reset again.", "Tomorrow: rate limit reset", "Reset tomorrow 🔥","Codex reset tomorrow","Tomorrow we'll reset your quota"] {
        check(post.forecast(text)?.start==record.start,"day first or abbreviated forecast "+text)
    }
    for text in ["Tomorrow = Reset?", "Tomorrow = Reset your password","Tomorrow = Reset card","Maybe tomorrow = reset","Tomorrow no reset", "Tomorrow is a weekly refresh","reset tomorrow if possible", "tomorrow = reset cancelled", "tomorrow = reset and 2x limits", "today or tomorrow = reset"] {
        check(post.forecast(text)==nil,"ignore ambiguous "+text)
    }
    let timeline:Dict=["props":["pageProps":["timeline":["entries":[["content":["tweet":["user":["screen_name":"thsottiaux"],"id_str":"2138509638547222619","full_text":"Tomorrow = Reset"]]]]]]]]
    let raw=String(decoding:try JSONSerialization.data(withJSONObject:timeline),as:UTF8.self)
    let page=Data(("<script id=\"__NEXT_DATA__\" type=\"application/json\">"+raw+"</script>").utf8)
    check(PublicTimelines.posts(page,author:post.author,service:.codex,now:now).first?.permalink==url,"profile feed yields a candidate")
    check(PublicTimelines.posts(page,author:"openai",service:.codex,now:now).isEmpty,"wrong timeline author")
    let escaped=url.replacingOccurrences(of:"/",with:"\\/")
    check(NoticeLinks.links(Data(escaped.utf8),service:.codex,at:now).first?.permalink==url,"escaped link discovery")
    let newer=OfficialPost("https://x.com/thsottiaux/status/2138510638547222619",service:.codex)!
    var review=NoticeLinks.Review(unresolved:false)
    review.read(newer,body:"new features available today",now:now)
    review.read(post,body:"tomorrow = reset",now:now)
    check(review.entry.start==record.start,"unrelated newest post and missing index hint do not block forecast")
    for text in ["the reset is cancelled","we've reset usage limits"] {
        var ended=NoticeLinks.Review(unresolved:true)
        ended.read(newer,body:text,now:now)
        ended.read(post,body:"tomorrow = reset",now:now)
        check(!ended.entry.pending(now),"no replay after newer cancellation or fulfillment")
    }
    let suite="reset-tests-"+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    let quiet=UserDefaults.standard.object(forKey:"quiet")
    defer {defaults.removePersistentDomain(forName:suite);UserDefaults.standard.set(quiet,forKey:"quiet")}
    let store=Store()
    store.alerts=true
    var events=[Event]()
    store.popup={event,_ in events.append(event)}
    let schedule=PublicSchedule(fetched:now,entries:["codex":record])
    store.announce(schedule,at:now,defaults:defaults)
    store.announce(schedule,at:now.addingTimeInterval(60),defaults:defaults)
    check(events.count==1 && events.first?.headline=="额外重置","one alert for repeated polling")
    check(events.first?.info.contains(record.rangeText)==true && events.first?.info.contains("http")==false,"alert displays time directly")
    let restarted=Store()
    restarted.announce(schedule,at:now,defaults:defaults)
    check(restarted.log.isEmpty,"restart does not replay the same preview")
    let count=events.count
    for service in Service.allCases {
        let actor=OfficialPost("https://x.com/"+OfficialPost.authors(service)[0]+"/status/2138509638547222619",service:service)!
        let relative=actor.forecast("tomorrow = reset")
        check(service == .codex || (relative != nil && relative?.end==nil),"avoid unsupported timezone "+service.title)
        check(actor.forecast("tomorrow = reset UTC")?.start==instant("2027-01-01T00:00:00Z"),"explicit zone "+service.title)
        let exact=PublicReset(state:.announced,post:service.resetInfo,end:now.addingTimeInterval(300),checked:now)
        store.announce(PublicSchedule(fetched:now,entries:[service.radarID:exact]),at:now,defaults:defaults)
        check(events.last?.service==service && events.last?.info.contains(exact.rangeText)==true,"official alert "+service.title)
    }
    check(events.count==count+4,"same timestamp on distinct platforms")
    let falseNotice=PublicReset(state:.announced,post:"https://example.org",end:now.addingTimeInterval(500),checked:now)
    store.announce(PublicSchedule(fetched:now,entries:["codex":falseNotice]),at:now,defaults:defaults)
    check(events.count==count+4,"no alerts for invalid sources")
    let confirmation=newer.recent("we've reset usage limits",at:now)!
    let confirmed=PublicSchedule(fetched:now,entries:[:],notices:["codex":confirmation])
    store.announce(confirmed,at:now,defaults:defaults)
    check(events.count==count+4,"old posted resets are not replayed")
    let issued=newer.posted.addingTimeInterval(20)
    let fresh=newer.recent("we've reset usage limits",at:issued)!
    store.announce(PublicSchedule(fetched:issued,entries:[:],notices:["codex":fresh]),at:issued,defaults:defaults)
    check(events.count==count+5 && events.last?.info.contains("发布")==true,"fresh announcement time labeled")
}
