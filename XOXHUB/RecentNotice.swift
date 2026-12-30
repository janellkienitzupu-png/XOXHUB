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
    func recent(_ body:String,at now:Date)->RecentNotice? {
        func result(_ kind:RecentNotice.Kind,_ title:String,unchanged:Bool=false)->RecentNotice? {
            let note=RecentNotice(kind:kind,title:title,link:permalink,published:posted,checked:now,preservesWeek:unchanged)
            return note.valid(service,at:now) ? note:nil
        }
        guard body.captures(#"\b(?:cancel\w*|postpone\w*|not resetting|won't reset|passwords?|servers?|temporarily suspended)\b"#)==nil else{return nil}
        if body.captures(#"\b(?:doubled (?:the )?(?:weekly |usage )?limits|giving you (?:up to )?2x usage)\b"#) != nil {
            if service == .grok && author=="bot" && body.contains("grok bot") {return result(.doubleUsage,"Grok Bot 双倍")}
            if service == .claude {return result(.doubleUsage,body.contains("up to 2x") ? "最高双倍用量":"双倍用量")}
        }
        if body.contains("reset") && body.captures(#"\b(?:use it|banked|redeem|reset card|claim your)\b"#) != nil {
            return result(.manual,"手动重置公告")
        }
        guard body.captures(#"\b(?:tomorrow|soon|will reset|going to reset|we'll reset|in \d+ (?:minutes|hours)|next week|planning to|if|may reset|might|should we|might reset|haven't|didn't|never|not|no)\b|\?"#)==nil,
              OfficialPage.absoluteTime(body).map({$0<=now}) ?? true,
              body.captures(#"\b(?:(?:we've|have|has|just) (?:also |just )?reset\b|resetting\b|reset (?:landed|has landed)|limits (?:have |were )?(?:been )?reset\b)"#) != nil,
              body.captures(#"\b(?:quotas?|limits?|usage|reset landed)\b"#) != nil else{return nil}
        switch service {
        case .agy:
            guard body.contains("gemini") || body.contains("antigravity") else{return nil}
            let fixed=body.captures(#"without changing (?:your |the )?weekly refresh|weekly refresh (?:time )?(?:won't|will not|doesn't) change"#) != nil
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
