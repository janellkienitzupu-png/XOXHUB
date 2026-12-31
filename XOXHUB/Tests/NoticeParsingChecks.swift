import Foundation

func testNoticeParsing(_ check:(Bool,String)->Void)throws {
    let now=instant("2026-12-31T07:00:00Z")!
    let codex=OfficialPost("https://x.com/thsottiaux/status/2138509638547222619",service:.codex)!
    let agy=OfficialPost("https://x.com/_mohansolo/status/2137657618319728735",service:.agy)!
    for (body,utc) in [
        ("Reset tomorrow at 16:30 PT","2027-01-01T00:30:00Z"),
        ("We will reset usage limits tomorrow by 00:15 UTC","2027-01-01T00:15:00Z"),
        ("Global reset on Jan. 1st, 2027, 12:05 AM ET","2027-01-01T05:05:00Z"),
        ("We will reset usage on 2027-01-01 at 08:30 UTC","2027-01-01T08:30:00Z"),
        ("我们将于北京时间明天 08:30 额外重置所有用户的额度","2027-01-01T00:30:00Z"),
        ("北京时间 2027年1月1日 08:30 将额外重置用量","2027-01-01T00:30:00Z")
    ] {
        check(codex.forecast(body)?.end==instant(utc),"explicit clock in source time zone "+body)
    }
    for body in ["Your weekly limits will reset tomorrow","Your limits reset every 5 hours","We will reset today if approved","Tomorrow = Reset?","我们不会在明天额外重置额度","我们将在北京时间明天 08:30 手动重置额度"] {
        check(codex.forecast(body)==nil && codex.recent(body.lowercased(),at:now)?.kind != .automatic,"no false extra reset "+body)
    }
    for body in ["Reset tomorrow at 08:00","Reset tomorrow at 08:00 UTC+8","Reset tomorrow at 08:00 UTC or 09:00 UTC","Reset tomorrow at 14:75 PT","Reset tomorrow at 14:30 PM PT","Reset tomorrow at 08:00 PT or ET"] {
        check(codex.forecast(body)?.end==nil,"ambiguous or invalid clock "+body)
    }
    check(agy.recent("resetting gemini quota in 1 hour",at:now)==nil,"future relative quota not marked completed")
    check(agy.forecast("resetting gemini quota in 1 hour")?.end==agy.posted.addingTimeInterval(3600),"future quota from original publication")
    check(agy.recent("resetting gemini quota today at 12:00 pt",at:now)==nil,"scheduled reset not a completion")
    check(!codex.cancels("the reset is not cancelled"),"negative cancellation")
    check(codex.cancels("the reset is postponed"),"withdrawn announcement")
    let html="<p>用量说明</p><!-- <p>We will reset usage limits on January 1, 2027 at 00:01 UTC</p> --><p>我们将于北京时间 2027年1月1日 08:30 额外重置用量。</p>"
    let page=try OfficialPage.check(Data(html.utf8),service:.codex,at:now)
    check(page.end==instant("2027-01-01T00:30:00Z"),"first-party page ignores HTML comments, accepts dated Chinese text")
}
