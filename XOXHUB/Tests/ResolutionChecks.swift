import Foundation

func testResetResolution(_ check:(Bool,String)->Void)throws {
    let now=instant("2027-01-01T04:00:00Z")!
    let root="https://x.com/thsottiaux/status/"
    let preview=OfficialPost(root+"2138509638547222619",service:.codex)!
    let reply=OfficialPost(root+"2138759663550452084",service:.codex)!
    let posted=OfficialPost(root+"2138805081932001443",service:.codex)!
    let later=OfficialPost(root+"2138806081932001443",service:.codex)!
    let message="and soon to the rest of the world. enjoy a full usage reset to start the year in style."
    var item=preview.forecast("tomorrow = reset")!
    item.checked=now
    check(item.pending(now) && item.countdown(now)==nil,"in-window preview does not count down to its expiry")
    var review=NoticeLinks.Review(unresolved:true)
    review.read(posted,body:message,now:now)
    review.read(reply,body:"5pm pst",now:now)
    review.read(preview,body:"tomorrow = reset",now:now)
    check(review.terminal?.id==posted.id && review.update?.kind == .automatic,"recognize fulfillment after an unrelated greeting")
    check(review.entry.state == .none && review.entry.activeDeadline(now)==nil,"completion wins over stale pending hint")
    for negative in ["enjoy a full usage reset tomorrow","enjoy a full usage reset soon",
                     "enjoy a full usage reset if you upgrade", "enjoy a full usage reset after you sign up",
                     "enjoy a full usage reset by redeeming a reset card","enjoy a full usage reset?","no full usage reset",
                     "your limits will be reset tomorrow","enjoy a full usage reset on january 15"] {
        check(posted.recent(negative,at:now)?.kind != .automatic,"future or conditional grant "+negative)
    }
    for body in ["your usage has been reset","codex limits have just been reset","the reset is now live"] {
        check(posted.recent(body,at:now)?.kind == .automatic,"recognize completed grant "+body)
    }
    check(reply.forecast("5pm pst")==nil,"unlinked time alone never creates a reset")
    let resolution=PublicSchedule.resolution(.codex,terminal:review.terminal,previous:nil,site:nil,now:now)!
    check(resolution.suppresses(item,service:.codex),"later verification of an older preview does not reopen it")
    check(!resolution.suppresses(item,service:.claude),"resolution is service scoped")
    var next=later.forecast("tomorrow = reset")!
    next.checked=now
    check(!resolution.suppresses(next,service:.codex),"new cycle allowed")
    let schedule=PublicSchedule(fetched:now,entries:["codex":item],notices:["codex":review.update!],resolutions:["codex":resolution])
    let decoded=try JSONDecoder().decode(PublicSchedule.self,from:JSONEncoder().encode(schedule))
    let saved=PublicSchedule.resolution(.codex,terminal:nil,previous:decoded,site:nil,now:now.addingTimeInterval(3600))
    check(saved?.suppresses(item,service:.codex)==true,"restart and failed refresh cannot restore ended event")
    let reappeared=PublicSchedule(fetched:now,entries:["codex":item],resolutions:["codex":saved!])
    let store=Store()
    store.now=now
    store.publicSchedule=reappeared
    check(store.due.isEmpty && store.publicReset(.codex)?.activeDeadline(now)==nil,"calendar ignores an ended forecast even if index returns it again")
    let suite="resolution-"+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer {defaults.removePersistentDomain(forName:suite)}
    store.announce(reappeared,at:now,defaults:defaults)
    check(store.log.isEmpty,"old preview popup suppressed")
    let live=PublicSchedule(fetched:now,entries:["codex":next],resolutions:["codex":saved!])
    store.announce(live,at:now,defaults:defaults)
    check(store.log.count==1,"new preview remains deliverable")

    let site=PublicReset(state:.announced,post:Service.codex.resetInfo,end:item.end,checked:now,discovered:preview.posted)
    let previous=PublicSchedule(fetched:now,entries:["codex":site],sites:["codex":site])
    let closed=PublicSchedule.resolution(.codex,terminal:posted,previous:previous,site:site,now:now)
    check(closed?.suppresses(site,service:.codex)==true,"matching deadline does not return from site cache")
    var changed=site
    changed.end=now.addingTimeInterval(86400*3)
    check(closed?.suppresses(changed,service:.codex)==false,"independent new site event is still shown")

    func sample(_ percent:Double,_ end:Date,_ at:Date)->Snapshot {
        Snapshot(provider:.codex,source:"Codex App Server",cells:[Bucket(name:"每周",left:percent,reset:end)],updated:at)
    }
    let initialEnd=now.addingTimeInterval(86400*5)
    let first=sample(42,initialEnd,now.addingTimeInterval(-370))
    let newEnd=now.addingTimeInterval(86400*7-40)
    var updated=sample(98,newEnd,now)
    updated.observeEarlyWeek(after:first)
    let justPreview=PublicSchedule(fetched:now,entries:["codex":item])
    store.publicSchedule=justPreview
    store.values[.codex]=updated
    check(store.publicReset(.codex)?.state == .weekUpdated && store.recentNotice(.codex)==nil,"early account rollover is not global confirmation")
    check(store.due.count==1 && store.due.first?.at==newEnd && store.due.first?.forecast==false,"keep personal date only")
    store.announce(justPreview,at:now,defaults:defaults)
    check(store.log.count==1,"account change blocks outdated forecast toast")
    var laterSample=sample(95,newEnd,now.addingTimeInterval(55))
    laterSample.observeEarlyWeek(after:updated)
    let restored=try JSONDecoder().decode(Snapshot.self,from:JSONEncoder().encode(laterSample))
    check(restored.weekUpdatedDuring(item,at:laterSample.updated),"continued usage and restart preserve early rollover")
    var different=sample(90,newEnd,now)
    different.observeEarlyWeek(after:sample(11,now.addingTimeInterval(-5),first.updated))
    check(different.earlyWeekStart==nil,"ordinary weekly expiry")
    different.observeEarlyWeek(after:sample(99,initialEnd,first.updated))
    check(different.earlyWeekStart==nil,"date correction without a balance increase")
    var five=first
    five.cells[0]=Bucket(name:"5 小时",left:2,reset:initialEnd)
    different.observeEarlyWeek(after:five)
    check(different.earlyWeekStart==nil,"short window does not cancel a weekly forecast")
    let manual=Snapshot(provider:.codex,source:"手动导入",cells:first.cells,updated:first.updated)
    different.observeEarlyWeek(after:manual)
    check(different.earlyWeekStart==nil,"manual data cannot confirm a rollover")
    let recent=posted.posted.addingTimeInterval(30)
    let active=posted.recent(message,at:recent)!
    let both=PublicSchedule(fetched:recent,entries:["codex":item],notices:["codex":active])
    store.announce(both,at:recent,defaults:defaults)
    store.announce(both,at:recent,defaults:defaults)
    check(store.log.count==2 && store.log.first?.info.contains("发布")==true,"send completed notice just once")
}
