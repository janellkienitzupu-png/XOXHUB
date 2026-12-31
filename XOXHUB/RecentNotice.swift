import Foundation

// A publication timestamp is never a deadline. These records have neither
// a balance nor a reset date, so they cannot generate a calendar countdown.
struct RecentNotice:Codable {
    enum Kind:String,Codable {case automatic,doubleUsage,manual}
    let kind:Kind
    let title:String
    let link:String
    let published:Date
    let checked:Date
    let preservesWeek:Bool
    func valid(_ service:Service,at now:Date)->Bool {
        guard let post=OfficialPost(link,service:service),post.permalink==link,
              abs(post.posted.timeIntervalSince(published))<0.01 else{return false}
        let age=now.timeIntervalSince(published)
        return age >= -300 && age < 86400*(kind == .automatic ? 90:15) && now.timeIntervalSince(checked)<600
    }
}

extension OfficialPost {
    private static let promotion=NoticeRule(#"\b(?:doubled (?:the )?(?:weekly |usage )?limits|giving you (?:up to )?2x usage)\b|双倍(?:用量|额度)"#)
    private static let manual=NoticeRule(#"\b(?:use it|banked|redeem|reset card|claim your)\b|手动重置|重置卡|兑换"#)
    private static let negative=NoticeRule(#"\b(?:cancel\w*|postpone\w*|not resetting|won't reset|passwords?|servers?|temporarily suspended|wasn't|hasn't|haven't|didn't|never|not|no)\b|[?？]|未重置|没有重置|取消|延期|密码|不再"#)
    private static let upcoming=NoticeRule(#"\b(?:tomorrow|soon|will|going to reset|we'll reset|(?:within|in) (?:the next )?\d+ (?:minutes?|hours?)|next week|planning to|if|may|might|should we|every|daily|monthly|regularly|normally|today at|tonight|at \d|by \d)\b|明天|即将|将于|每周|每天|每月"#)
    private static let postedReset=NoticeRule(#"^(?:codex )?reset (?:just landed|landed|is (?:live|done)|done|complete)[.!\s\p{So}\uFE0F]*$"#)
    private static let completed=NoticeRule(#"\b(?:(?:we've|have|has|just) (?:also |just )?reset\b|resetting\b|reset (?:landed|has landed)|(?:limits|quotas) (?:have |were )(?:been )?reset\b)|已(?:经)?重置|重置完成"#)
    private static let allowance=NoticeRule(#"\b(?:quotas?|limits?|usage|reset landed)\b|用量|限额|配额|额度"#)
    private static let fixedWeek=NoticeRule(#"without changing (?:your |the )?weekly refresh|weekly refresh (?:time )?(?:won't|will not|doesn't) change|周(?:期|重置时间)不变"#)
    func recent(_ body:String,at now:Date)->RecentNotice? {
        func result(_ kind:RecentNotice.Kind,_ title:String,unchanged:Bool=false)->RecentNotice? {
            let note=RecentNotice(kind:kind,title:title,link:permalink,published:posted,checked:now,preservesWeek:unchanged)
            return note.valid(service,at:now) ? note:nil
        }
        guard !Self.negative.matches(body) else{return nil}
        if Self.promotion.matches(body) {
            if service == .grok && author=="bot" && body.contains("grok bot") {return result(.doubleUsage,"Grok Bot 双倍")}
            if service == .claude {return result(.doubleUsage,body.contains("up to 2x") ? "最高双倍用量":"双倍用量")}
            return nil
        }
        guard body.contains("reset") || body.contains("重置") else{return nil}
        if Self.manual.matches(body) {return result(.manual,"手动重置公告")}
        if service == .codex,author=="thsottiaux",Self.postedReset.matches(body) {return result(.automatic,"Codex 重置")}
        guard !Self.upcoming.matches(body),Self.completed.matches(body),Self.allowance.matches(body),
              OfficialPage.absoluteTime(body).map({$0<=now}) ?? true else{return nil}
        switch service {
        case .agy:
            guard body.contains("gemini") || body.contains("antigravity") else{return nil}
            let fixed=Self.fixedWeek.matches(body)
            return result(.automatic,body.contains("gemini") ? "Gemini 重置":"Antigravity 重置",unchanged:fixed)
        case .grok:
            if body.contains("grok bot") {return result(.automatic,"Grok Bot 重置")}
            if body.contains("grok build") {return result(.automatic,"Grok Build 重置")}
            return result(.automatic,"Grok 重置")
        case .claude:return result(.automatic,"Claude 重置")
        case .codex:return result(.automatic,"Codex 重置")
        }
    }
}
