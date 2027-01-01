import Foundation

func testGrantUpgrade(_ check:(Bool,String)->Void)throws {
    let now=instant("2027-01-01T04:00:00Z")!
    let codex=OfficialPost("https://x.com/thsottiaux/status/2138805081932001443",service:.codex)!
    for text in ["Your Codex limits are back to 100%.","We've replenished everyone's Codex quota.",
                 "We’ve restored full usage for all Codex users.","All Codex usage limits have been reset.",
                 "Codex 额度已全部恢复。","Codex 限额已恢复至 100%","已为所有用户补充 Codex 额度"] {
        let body=OfficialPage.plainText(text)
        check(codex.recent(body,at:now)?.kind == .automatic && codex.forecast(body)==nil,"completed Codex grant "+text)
    }
    for s in Service.allCases {
        let post=OfficialPost("https://x.com/"+OfficialPost.authors(s)[0]+"/status/2138805081932001443",service:s)!
        let own=OfficialPage.plainText("We’ve restored full usage for all \(s.title) users.")
        check(post.recent(own,at:now)?.kind == .automatic,"verified service refill "+s.id)
        let other=s == .codex ? "claude":"codex"
        check(post.recent("your \(other) limits are back to 100%",at:now)==nil,"other service refill "+s.id)
        check(post.recent("we've reset \(other) usage limits",at:now)==nil,"other service reset "+s.id)
        check(post.forecast("we will reset \(other) usage tomorrow")==nil,"other service preview "+s.id)
        check(!post.cancels("\(other) reset cancelled"),"other service cannot end preview "+s.id)
    }
    for text in ["Your Codex limits are back to 100%?", "Your Codex limits are back to 100% if you upgrade.",
                 "We've restored full usage for all Codex users tomorrow.", "We've restored full usage for some Codex users.",
                 "Your weekly limits have been reset.", "We've reset Codex usage for Pro users.",
                 "@someone we've reset your usage limits", "We've reset your API limits.", "We've reset limits for your account.",
                 "We're considering resetting your limits.", "Codex 额度已全部恢复了吗？", "Codex 额度将全部恢复。",
                 "已为部分用户补充 Codex 额度", "仅限部分用户，额度已重置。", "每周额度已重置。", "5pm PST"] {
        let body=OfficialPage.plainText(text)
        check(codex.recent(body,at:now)==nil && !codex.cancels(body) && codex.forecast(body)==nil,"no public transition "+text)
    }
    check(codex.recent("manual reset of your usage limits",at:now)?.kind == .manual,"manual refill never ends a public forecast")
    for body in ["we're resetting codex limits at 11pm utc","enjoy a full usage reset at 5pm",
                 "we are resetting codex usage on january 4","we're resetting codex usage later",
                 "we're resetting codex usage in two hours","we're resetting limits this evening",
                 "resetting codex usage in 30 min","resetting codex usage again for all users in two hours"] {
        check(codex.recent(body,at:now)==nil,"scheduled refill is not a completion "+body)
    }
    check(codex.recent("we're resetting codex usage right now",at:now)?.kind == .automatic,"immediate present-tense refill")
    check(codex.forecast("resetting codex usage in 30 min")?.end==codex.posted.addingTimeInterval(1800),"abbreviated interval")
    check(codex.forecast("resetting codex usage in 1 hr and 30 min")?.end==nil,"do not truncate a compound interval")
    for body in ["weekly reset cancelled","the reset hasn't been cancelled","重置没有延期","@someone your reset is postponed",
                 "the reset might be postponed","no reset needed to get 2x usage","no reset is required",
                 "we are considering cancelling the reset","额度重置可能延期"] {
        check(!codex.cancels(body),"ignore non-public or negated withdrawal "+body)
    }
    for body in ["we will not reset tomorrow","the reset is postponed","we are not resetting codex this time","额度重置已推迟"] {
        check(codex.cancels(body),"withdrawn event "+body)
    }
    for body in ["we will reset your settings tomorrow","we will reset the cache at 10pm pt",
                 "we will reset our dashboard tomorrow","明天将重置个人设置"] {
        check(codex.forecast(body)==nil,"non-quota operation "+body)
    }
    let day=codex.forecast("tomorrow = reset")!
    for body in ["we will reset codex usage tomorrow. join the livestream at 5pm pt.",
                 "we will reset codex limits tomorrow. the outage started december 31, 2026 at 9am pt.",
                 "livestream at 11am utc! we will reset usage limits tomorrow."] {
        let forecast=codex.forecast(body)
        check(forecast?.start==day.start && forecast?.end==day.end,"ignore unrelated clock "+body)
    }
    check(codex.forecast("happy holidays! global reset on jan. 2nd, 2027 at 3pm pt.")?.end==instant("2027-01-02T23:00:00Z"),"month abbreviation preserved across sentences")
    check(codex.timing(in:"limits will refill tomorrow. we reset again at 7pm pt.").end==nil,"ambiguous clauses do not create an exact time")
    for (author,service) in [("openai",Service.codex),("_mohansolo",.agy),("anthropicai",.claude),("xai",.grok)] {
        let post=OfficialPost("https://x.com/"+author+"/status/2138805081932001443",service:service)!
        func payload(_ body:String,_ user:String?=nil)throws->Data {
            let object:Dict=["url":post.permalink,"author_url":"https://x.com/"+(user ?? author),
                             "provider_name":"X","provider_url":"https://x.com","html":"<p>"+body+"</p>"]
            return try JSONSerialization.data(withJSONObject:object)
        }
        let reply=try payload("5pm PT")
        check(post.text(reply,at:now)==nil && !post.namesProductIfRequired("5pm pt"),"short post requires a verified parent "+author)
        check(post.text(reply,at:now,allowReply:true)=="5pm pt","thread can read short reply "+author)
        check(post.text(try payload("Done!","untrusted"),at:now,allowReply:true)==nil,"same author still required "+author)
        check(post.text(try payload(String(repeating:"x",count:160)),at:now,allowReply:true)==nil,"long answer requires product "+author)
        check(post.text(try payload(service.title+" reset"),at:now) != nil,"normal post with explicit product "+author)
    }
}
