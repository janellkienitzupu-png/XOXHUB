import SwiftUI

let forecastTint=Color(red:1,green:0.77,blue:0.39)

private struct ResetLine:View {
    let symbol:String
    let title:String
    let value:String
    let color:Color
    var body:some View {
        HStack(spacing:4) {
            Image(systemName:symbol).font(.system(size:10,weight:.semibold)).frame(width:11)
            Text(title).font(.system(size:10.5,weight:.medium))
            Spacer(minLength:1)
            Text(value).font(.system(size:12,weight:.semibold,design:.rounded)).monospacedDigit()
        }.foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.76).frame(height:15)
    }
}

// A forecast counts down to the *end* of a range, never to a guaranteed refill.
struct ForecastRow:View {
    @ObservedObject var store:Store
    let service:Service
    var detailed=false
    var body:some View {
        let notice=store.publicReset(service)
        let end=notice?.activeDeadline(store.now)
        let loading=store.publicLoading || !store.trackPublicResets
        let update=store.recentNotice(service)
        let status=notice?.phase(store.now) ?? (loading ? "查询中":"待官方核实")
        let countdown=end.map{ResetReading.clock($0,store.now)+" 内"}
        let active=notice?.pending(store.now)==true
        let recentReset=update?.kind == .automatic
        let phase=recentReset && status=="暂无预告" ? "下次未公布":status
        let author=notice?.post.flatMap{OfficialPost($0,service:service)?.author}
        let helpText=notice?.pacificDay==true ? "原帖只给相对日期，按美国太平洋时间估算。倒计时到预计范围结束，是否到账请看个人用量。":"仅展示可核验的官方预告，实际恢复以个人用量为准。"
        VStack(spacing:1) {
            ResetLine(symbol:"bolt.fill",title:"官方额外重置",value:countdown ?? phase,
                      color:active || recentReset ? forecastTint:Color(white:0.78))
            HStack(spacing:2) {
                if active,let url=notice?.post {
                    let label=author.map{detailed ? "@"+$0:"原帖"} ?? "官网"
                    Button{store.official(url)} label:{
                        Text((end==nil ? "": "预计 · ")+label+" ↗")
                    }.buttonStyle(.plain).help(author.map{"查看 @"+$0+" 的原帖"} ?? "查看官网")
                    Spacer(minLength:1)
                    if let end {
                        Text(detailed ? (notice?.rangeText ?? ""):fmt(end,"M/d HH:mm")+" 前")
                    }
                } else if let update {
                    let suffix=detailed && update.preservesWeek ? " · 周期不变":""
                    Button{store.official(update.link)} label:{
                        Text(update.title+suffix+" ↗")
                    }.buttonStyle(.plain).foregroundStyle(recentReset ? forecastTint:Color(white:0.82))
                        .help("查看官方原帖。此处是发布时间，实际到账请核对个人额度。")
                    Spacer(minLength:1)
                    Text(fmt(update.published,"M/d HH:mm")+" 发布")
                } else {
                    Text(status=="待官方核实" ? "核实后显示时间":loading && notice==nil ? "查询官方公告":"有新预告时显示时间")
                    Spacer(minLength:1)
                    if let checked=store.publicSchedule?.sites[service.radarID]?.checked {
                        Text(fmt(checked,"HH:mm")+" 已查官网")
                    } else if !loading {Text("点刷新重试")}
                }
            }.font(.system(size:10)).monospacedDigit().foregroundStyle(Color(white:0.68))
                .lineLimit(1).minimumScaleFactor(0.76).frame(height:12)
        }.help(helpText)
    }
}

struct ResetPair:View {
    @ObservedObject var store:Store
    let service:Service
    var body:some View {
        let account=store.values[service]
        let weekly=account?.weekly
        let agent=Agent.builtin(service)
        let value=ResetReading(agent:agent,store:store,bucket:weekly)
        let weeklyClock=weekly != nil || account==nil ? value.time:"未提供周限额"
        let first=account?.primary
        VStack(spacing:3) {
            ForecastRow(store:store,service:service)
            Color.white.opacity(0.12).frame(height:0.5)
            VStack(spacing:1) {
                ResetLine(symbol:"calendar",title:"个人周重置",value:weeklyClock,color:service.tint)
                if let first,!first.isWeekly {
                    ResetLine(symbol:"clock",title:first.name.replacingOccurrences(of:"Gemini · ",with:"")+"重置",
                              value:ResetReading(agent:agent,store:store).time,color:Color(white:0.83))
                } else {
                    HStack(spacing:2) {
                        Text(agent.compactTitle+(weekly.flatMap{$0.expired(store.now) ? nil:" · 剩余 "+$0.percent} ?? ""))
                        Spacer(minLength:0)
                        Text(value.deadline)
                    }.font(.system(size:10)).monospacedDigit().foregroundStyle(Color(white:0.68))
                        .lineLimit(1).minimumScaleFactor(0.78).frame(height:12)
                }
            }
        }.padding(.horizontal,13).padding(.bottom,4).frame(width:miniSize.width,height:countdownHeight)
            .overlay(alignment:.top){Color.white.opacity(0.12).frame(height:0.5).padding(.horizontal,12)}
    }
}
