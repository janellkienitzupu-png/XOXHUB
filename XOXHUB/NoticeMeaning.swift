import Foundation

// The model is a second reader, never a source. A label must agree with
// concrete evidence from the same public message to change a schedule.
enum NoticeMeaning {
    case forecast(PublicReset),bulletin(RecentNotice),withdrawn,awaiting

    static func literal(_ post:OfficialPost,_ text:String,_ now:Date)->Self? {
        if post.cancels(text) {
            if moved.matches(text),let sentence=OfficialPost.timingSentence(text),
               let time=OfficialPage.absoluteTime(sentence),time>now,time.timeIntervalSince(now)<86400*90 {
                return .forecast(PublicReset(state:.announced,post:post.permalink,end:time))
            }
            return .withdrawn
        }
        if let notice=post.recent(text,at:now) {return .bulletin(notice)}
        return post.forecast(text).map(Self.forecast)
    }

    private static let moved=NoticeRule(#"\b(?:postponed|delayed|rescheduled) (?:to|until|for)\b|(?:推迟|延后|延期)(?:到|至)"#)
    private static let excluded=NoticeRule(#"[?？]|<\||\b(?:if|might|maybe|could|should|considering|possibly|whether|may(?! [0-9])|unless|not|never|no|isn't|won't|didn't|hasn't|haven't|would|manual\w*|claim|cards?|redeem\w*|banked|expires?|weekly|daily|monthly|\#(NoticeRule.everyPeriod)|regular\w*|rolling|5[- ]hour|passwords?|servers?|tokens?|credits?|prices?|promo\w*|examples?|doubl\w*|2x|paid|upgrade|yesterday|instructions?|ignore|output|classif\w*|category)\b|[未没无不否]|如果|可能|每[日天周月]|手动|兑换|双倍|促销|例如|密码|重置卡|昨天|指令|忽略|输出"#)
    private static let subject=NoticeRule(#"\b(?:usage|quotas?|limits?|allowances?|resets?|refill\w*|límites?)\b|额度|配额|限额|用量|重置|額度|配額|限額|利用上限"#)
    private static let refill=NoticeRule(#"\b(?:refill\w*|replenish\w*|top(?:ped|ping)? (?:\w+ )?up|fresh|reset\w*|restor\w*|full|refresh\w*|(?:wip(?:e|ed)|clear(?:ed)?) (?:the |all )?(?:usage )?counters?|recharg\w*|renew\w*|refrescad\w*|restablecid\w*)\b|100[%％]|恢复|重置|补充|补满|加满|充满|回满|满额|回復|補充|重設"#)
    private static let future=NoticeRule(#"\b(?:will|tomorrow|tonight|soon|later|next|scheduled|going to|upcoming|planning|in \d+)\b|明天|即将|将于|将为|稍后|计划|预定|预计|会为"#)
    private static let past=NoticeRule(#"\b(?:now|already|just|have|has|refilled|restored|replenished|refreshed|recharged|topped up|went live|back at|back to|restablecidos?)\b|已|刚刚|现在|到账|補充済"#)
    private static let cancel=NoticeRule(#"\b(?:postpon\w*|delay\w*|called off|calling off|put on hold|cancel\w*|scrapp?ed|deferred)\b|推迟|延期|暂缓|取消|延后"#)
    private static let clock=NoticeRule(#"\b(?:20\d\d|\d{1,2}(?::\d\d|\s*[ap]m)|at \d+|by \d+)\b"#)
    private static let timeOnly=NoticeRule(#"^(?:(?:at )?\d{1,2}(?::\d{2})?\s*(?:am|pm)?\s+(?:p[sd]?t|e[sd]?t|utc|gmt|pacific time)|(?:北京时间|太平洋时间)\s*\d{1,2}:\d{2})[.!。！ ]*$"#)
    private static let finishReply=NoticeRule(#"^(?:done|it(?:'s| is) (?:now )?(?:here|live|done)|just landed|all done|已完成|已到账|已恢复)[.!。！ ]*$"#)
    private static let stopReply=NoticeRule(#"^(?:(?:postponed|cancelled|canceled|called off|已取消|已延期)[.!。！ ]*|(?:we've |we have |we )?(?:put|placed) (?:it|this|the reset) on hold(?:[.!]| while |$))"#)

    // Never pair two posts merely because they were adjacent in time.
    static func thread(_ post:OfficialPost,_ text:String,parent:OfficialPost,original:String,prior:PublicReset,now:Date)->Self? {
        guard parent.service==post.service,parent.author==post.author,parent.id<post.id,
              post.posted.timeIntervalSince(parent.posted)<86400*2,
              prior.post==parent.permalink,prior.pending(post.posted) else{return nil}
        if stopReply.matches(text),!text.contains("?"),!text.contains("？") {return .withdrawn}
        if finishReply.matches(text) {return completed(post,now)}
        guard timeOnly.matches(text),let zone=OfficialPage.explicitZone(text),
              !clock.matches(original),prior.end==nil || prior.start != nil,
              let relative=original.captures(#"\b(today|tomorrow)\b|今天|明天"#)?.first,
              !original.contains(" or "),!original.contains("或") else{return nil}
        if OfficialPage.hasZone(original) {
            guard let sourceZone=OfficialPage.explicitZone(original),
                  sourceZone.secondsFromGMT(for:parent.posted)==zone.secondsFromGMT(for:parent.posted) else{return nil}
        }
        // Anchor "tomorrow" to the original, even when the reply came on
        // the next day. The local parser rejects conflicting clocks and zones.
        let time=parent.timing(in:relative+" "+text)
        guard let end=time.end,time.start==nil,end>=post.posted else{return nil}
        if end<=now {return now.timeIntervalSince(end)<86400 ? .awaiting:nil}
        return .forecast(PublicReset(state:.announced,post:post.permalink,end:end))
    }

    private static func completed(_ post:OfficialPost,_ now:Date)->Self {
        .bulletin(RecentNotice(kind:.automatic,title:post.service.title+" 重置",link:post.permalink,
                               published:post.posted,checked:now,preservesWeek:false))
    }

    private static let cause=NoticeRule(#"^(?:由于|因为|因)[^，。！？,]{1,28}(?:中断|不可用|宕机|服务故障)[，,]"#)
    private static func unsafe(_ text:String)->Bool {
        // An outage can explain a grant. A negation in the grant itself
        // still disqualifies it, even if the model reads it as complete.
        excluded.matches(cause.replacing(text,with:""))
    }
    static func eligible(_ text:String)->Bool {
        text.utf8.count<=1100 && !unsafe(text) && subject.matches(text) &&
        (refill.matches(text) || cancel.matches(text))
    }
    // A sign-off ("have a nice weekend") can look like a future date to
    // the small model. Retain the full message for scope, negation, time
    // checks and cache invalidation. Strip only standalone pleasantries.
    private static let signOff=NoticeRule(#"(?<=[.!。！])\s*(?:have (?:a |an )?(?:good|great|wonderful|nice|happy|amazing) (?:weekend|day|holiday|week)|happy holidays|happy new year|thanks(?: everyone)?|周末愉快|新年快乐)[.!。！ ]*$"#)

    static func semantic(_ post:OfficialPost,_ text:String,context:String?=nil,now:Date,
                         classifier:NoticeClassifier?) async ->Self? {
        guard let classifier,(-300...86400*10).contains(now.timeIntervalSince(post.posted)),
              post.fitsPublicScope(text),!unsafe(text) else{return nil}
        let related=context != nil
        guard eligible(text) || (related && (refill.matches(text) || cancel.matches(text)) && text.count<160) else{return nil}
        let excerpt=signOff.replacing(text,with:"")
        let message=context.map{"Original forecast: "+$0+"\nClassify the author's new reply: "+excerpt} ?? excerpt
        let label=await classifier.classify(source:post.permalink+"\n"+text,text:message,now:now)
        if cancel.matches(text) {
            guard related || refill.matches(text) else{return nil}
            if label == .cancelled {return .withdrawn}
            return label == .other ? nil:.awaiting
        }
        guard refill.matches(text) || related else{return nil}
        if future.matches(text) || clock.matches(text) {
            guard label == .future,future.matches(text) || OfficialPage.absoluteTime(text) != nil else{return nil}
            let notice=post.timing(in:excerpt)
            guard notice.end.map({$0>post.posted && $0.timeIntervalSince(now)<86400*90}) ?? true else{return nil}
            return .forecast(notice)
        }
        guard past.matches(text),!OfficialPost.upcoming.matches(text) else{return nil}
        if label == .completed {return completed(post,now)}
        return label == .other ? nil:.awaiting
    }

    static func siteForecast(_ text:String,service:Service,now:Date,classifier:NoticeClassifier) async ->PublicReset? {
        guard eligible(text),!cancel.matches(text),future.matches(text),
              let end=OfficialPage.absoluteTime(text),end>now,end.timeIntervalSince(now)<86400*90,
              await classifier.classify(source:service.resetInfo,text:text,now:now) == .future else{return nil}
        return PublicReset(state:.announced,post:service.resetInfo,end:end,deadlineOnly:OfficialPage.deadline.matches(text))
    }
}
