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
    check(store.due.count==3 && store.due.filter(\.forecast).count==1,"all three dates kept separate")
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
