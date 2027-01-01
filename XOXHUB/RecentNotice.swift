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
    private static let manual=NoticeRule(#"\b(?:use it|banked|redeem\w*|manual(?:ly)?|reset card|claim your)\b|手动重置|重置卡|兑换"#)
    private static let negative=NoticeRule(#"\b(?:cancel\w*|postpone\w*|delay\w*|not resetting|won't reset|passwords?|servers?|temporarily suspended|wasn't|hasn't|haven't|didn't|never|not|no)\b|[?？]|未重置|没有重置|取消|延期|推迟|密码|不再"#)
    static let upcoming=NoticeRule(#"\b(?:tomorrow|soon|will|going to reset|we'll reset|(?:within|in) (?:the next )?(?:[\w-]+ ){0,2}(?:mins?|minutes?|hrs?|hours?|days?)|this (?:morning|afternoon|evening|weekend)|next week|planning to|if|may|might|should we|today at|tonight|later|scheduled|unless|when)\b|\b(?:at|by) \d|\bon (?:\d|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|mon|tue|wed|thu|fri|sat|sun)[a-z]*\b)|明天|即将|将于|如果|可能"#)
    private static let postedReset=NoticeRule(#"^(?:codex )?reset (?:just landed|landed|is (?:live|done)|done|complete)[.!\s\p{So}\uFE0F]*$"#)
    private static let completed=NoticeRule(#"\b(?:(?:we've|have|has|just) (?:also |just )?reset\b|reset (?:landed|has landed)|(?:limits|quotas) (?:have |were )(?:been )?reset\b)|已(?:经)?重置|重置完成"#)
    // "We're resetting" alone can be a plan for later. Only an explicit
    // immediate grant or the public "again for all" wording closes a preview.
    private static let immediate=NoticeRule(#"^(?:we're |we are )?resetting [^.!?。！？]{0,120}\b(?:now|again for (?:all|everyone))\b"#)
    private static let fixedWeek=NoticeRule(#"without changing (?:your |the )?weekly refresh|weekly refresh (?:time )?(?:won't|will not|doesn't) change|周(?:期|重置时间)不变"#)
    // Evaluate the grant in its own sentence. An unrelated greeting may
    // include "soon"; a future or conditional grant must still be rejected.
    private static let grant=NoticeRule(#"^(?:enjoy (?:your|a|the) (?:full |fresh |extra )?(?:codex )?(?:usage|quota|rate limit) reset|(?:your |all |codex )*(?:usage|quota|limits) (?:has|have) (?:just |now )?been (?:fully )?reset|(?:the )?(?:codex )?(?:usage |quota )?reset (?:is (?:now )?(?:live|complete|done)|has (?:just )?landed))\b"#)
    private static let qualifier=NoticeRule(#"\b(?:after|before|until|next|starting|once|could|would|should|can|on|in the future|in \d+)\b|\d{1,2}:\d{2}"#)
    private static let sentences=CharacterSet(charactersIn:".!。！\n")

    // A full replenishment may be expressed without the word “reset”.
    // Match whole statements, not fragments of a hypothetical or offer.
    private static let productName=#"(?:codex|antigravity|gemini|claude|grok|反重力)"#
    private static let restoredBalance=NoticeRule(#"^(?:your |all )?\#(productName) (?:rate |usage )?(?:limits?|quota|usage) (?:is|are) (?:now )?back (?:to|at) 100%$"#)
    private static let restoredUsage=NoticeRule(#"^(?:we've|we have|we) (?:just )?(?:restored|replenished|refilled) (?:everyone's \#(productName) (?:quota|limits|usage)|full (?:usage|quota|limits) for all \#(productName) users)$"#)
    private static let restoredChinese=NoticeRule(#"^(?:\#(productName)\s*(?:额度|配额|限额|用量)已(?:经)?(?:全部恢复|完全恢复|补满|恢复[到至]\s*100[%％])|(?:我们)?已(?:经)?为(?:所有|全体)用户补充(?:了)?\s*\#(productName)\s*(?:额度|配额|限额))$"#)
    // A dated incident can explain a new grant. Do not misdate a reset
    // merely because its cause ("following yesterday's outage") was earlier.
    private static let incident=NoticeRule(#"^(?:following|after|due to|in response to) yesterday's (?:outage|incident|report|interruption|maintenance|disruption)[, ]+"#)
    private static let routine=NoticeRule(#"\b(?:daily|monthly|\#(NoticeRule.everyPeriod)|routine|regularly|normally|yesterday|rolling)\b|每[日天周月]|常规|昨天"#)
    private static let weeklyCycle=NoticeRule(#"\b(?:weekly|five[- ]hour|5[- ]hour)\b|每周|每五小时"#)
    private static let widespread=NoticeRule(#"\b(?:again|one-time|extra|for all|everyone)\b|额外|一次性|所有用户"#)

    private static func confirmsRefill(_ body:String)->Bool {
        let text=body.trimmingCharacters(in:CharacterSet(charactersIn:".!。！ "))
        return restoredBalance.matches(text) || restoredUsage.matches(text) || restoredChinese.matches(text)
    }

    private func confirmsGrant(_ body:String)->Bool {
        guard service == .codex,
              !Self.qualifier.matches(body),!body.contains("tomorrow"),
              !body.contains("next week"),!body.contains("will reset") else{return false}
        return body.components(separatedBy:Self.sentences).contains {part in
            let sentence=part.trimmingCharacters(in:.whitespacesAndNewlines)
            return Self.grant.matches(sentence) && !Self.upcoming.matches(sentence)
        }
    }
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
        guard fitsPublicScope(body) else{return nil}
        if body.contains("reset") || body.contains("重置") {
            if Self.manual.matches(body) {return result(.manual,"手动重置公告")}
            guard !Self.routine.matches(Self.incident.replacing(body,with:"")),
                  !Self.weeklyCycle.matches(body) || Self.widespread.matches(body) || Self.fixedWeek.matches(body),
                  OfficialPage.absoluteTime(body).map({$0<=now}) ?? true else{return nil}
            if confirmsGrant(body) {return result(.automatic,"Codex 重置")}
            if service == .codex,author=="thsottiaux",Self.postedReset.matches(body) {return result(.automatic,"Codex 重置")}
            guard !Self.upcoming.matches(body),Self.allowance.matches(body),
                  Self.completed.matches(body) || Self.immediate.matches(body) else{return nil}
        } else if !Self.confirmsRefill(body) {return nil}
        switch service {
        case .agy:
            guard body.contains("gemini") || body.contains("antigravity") || body.contains("反重力") else{return nil}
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
