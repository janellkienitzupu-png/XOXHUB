import SwiftUI
import AppKit

let miniSize=CGSize(width:216,height:54)
let expandedSize=CGSize(width:286,height:184)
private let ink=Color.white
private let dim=Color(white:0.62)
private let warm=Color(red:1,green:0.82,blue:0.65)
private let divider=Color(white:0.14)
private let tone=Color(white:0.80)

extension Service {
    var tint:Color {
        switch self {
        case .codex:return Color(red:0.52,green:0.81,blue:1)
        case .agy:return Color(red:0.73,green:0.66,blue:1)
        case .grok:return Color(white:0.86)
        case .claude:return Color(red:1,green:0.6,blue:0.38)
        }
    }
}
private final class Pointer:ObservableObject { @Published var over=false }
struct Rollover:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {Surface(c:configuration)}
    struct Surface:View {
        let c:ButtonStyle.Configuration
        @StateObject private var state=Pointer()
        var body:some View {
            c.label.contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius:7).fill(Color(white:c.isPressed ? 0.20 : state.over ? 0.115:0)))
                .onHover{state.over=$0}
        }
    }
}
private func compact(_ text:String)->String {
    text.replacingOccurrences(of:" ",with:"").replacingOccurrences(of:"小时",with:"时")
}
private func resetText(_ b:Bucket,_ now:Date)->String {
    guard let date=b.reset else { return "未公布重置时间" }
    guard !b.expired(now) else { return "等待额度更新" }
    if b.dayOnly {return fmt(date,"M月d日")+"重置 · 时间待定"}
    let day=Calendar.current.isDate(date,inSameDayAs:now) ? "今天 "+fmt(date,"HH:mm"):fmt(date,"M月d日 HH:mm")
    return day+" · "+b.timeLeft(now).replacingOccurrences(of:" ",with:"")+"后"
}
struct TileReading {
    let value:String
    let hint:String
    let isAmount:Bool
    let stale:Bool
    let low:Bool
    init(_ provider:Service, store:Store) {
        let snapshot=store.values[provider]
        let row=snapshot?.primary
        let service=provider.title
        let now=store.now
        let cached=store.stale(provider)
        if let row,!row.expired(now),let remaining=row.left {
            isAmount=true
            low=remaining<=15
            stale=cached
            value=row.percent
            hint=service+" · "+row.name+" · 剩余 "+row.percent+"\n"+resetText(row,now)+(cached ? "\n上次记录，请刷新":"")
        } else {
            isAmount=false
            low=false
            stale=false
            if store.busy.contains(provider) {value="同步中"}
            else if store.errors[provider] != nil {value="待检查"}
            else if row != nil {value="待更新"}
            else {value="待连接"}
            hint=service+" · "+value+"\n点击查看详情"
        }
    }
}
private struct Mini:View {
    @ObservedObject var store:Store
    var body:some View {
        let row=store.lineup.row
        HStack(spacing:0) {
            ForEach(row.columns){cell in AgentTile(store:store,index:cell.id,row:row,width:cell.width)}
        }.padding(.bottom,2).frame(width:miniSize.width,height:miniSize.height)
    }
}
private struct Overview:View {
    @ObservedObject var store:Store
    var body:some View {
        ScrollView {
            VStack(spacing:0) {
            ForEach(store.lineup.overview,id:\.self){index in
                let s=store.lineup.slots[index]
                let row=s.service.flatMap{store.values[$0]?.primary} ?? s.shortcut.flatMap{$0.remaining == nil && $0.reset == nil ? nil:$0.amount}
                Button{
                    if s == .empty {store.expand(false);store.edit(index)}
                    else {store.selectAgent(s)}
                } label:{
                    HStack(spacing:6) {
                        AgentMark(agent:s,side:16)
                        Text(s.title).font(.system(size:12,weight:.medium)).frame(width:78,alignment:.leading)
                        if let row {
                            Text(row.expired(store.now) ? "—":row.percent).font(.system(size:13,weight:.semibold,design:.rounded)).foregroundStyle(ink)
                                .frame(width:39,alignment:.trailing)
                            Spacer(minLength:0)
                            if s.service.map({store.stale($0)}) == true {Image(systemName:"clock").font(.system(size:9)).foregroundStyle(.orange)}
                            Text(row.reset==nil ? "时间待定":compact(row.timeLeft(store.now))).font(.system(size:11)).foregroundStyle(dim)
                        } else {
                            Spacer()
                            if let service=s.service {
                                Text(store.busy.contains(service) ? "同步中" : (store.errors[service] == nil ? "连接账号":"检查连接")).font(.system(size:11)).foregroundStyle(warm)
                            } else {Text(s == .empty ? "添加智能体":"打开对话").font(.system(size:11)).foregroundStyle(warm)}
                        }
                        Image(systemName:"chevron.right").font(.system(size:9,weight:.medium)).foregroundStyle(dim)
                    }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.85).padding(.horizontal,7).frame(height:34)
                }.buttonStyle(Rollover())
            }
            }
        }.scrollBounceBehavior(.basedOnSize)
    }
}

private struct Dates:View {
    @ObservedObject var store:Store
    private let calendar=Calendar.current
    var days:[Date] {(0..<7).compactMap{calendar.date(byAdding:.day,value:store.week*7+$0,to:calendar.startOfDay(for:store.now))}}
    func same(_ d:Date,_ a:Date) -> Bool {calendar.isDate(d,inSameDayAs:a)}
    var list:[Due] {guard let day=store.selected else {return store.due};return store.due.filter{same(day,$0.at)}}
    var body:some View {
        VStack(spacing:4) {
            HStack(spacing:0) {
                Tool("chevron.left","前七天",inCalendar:true){store.week=max(0,store.week-1);store.selected=nil}.disabled(store.week==0)
                ForEach(days,id:\.self){d in
                    let selected=store.selected.map{same($0,d)}==true
                    let events=store.due.filter{same($0.at,d)}
                    Button{ store.selected=selected ? nil:d } label:{
                        VStack(spacing:3) {
                            Text(same(d,store.now) ? "今天":fmt(d,"d")).font(.system(size:11,weight:.medium))
                            HStack(spacing:2){
                                ForEach(events.prefix(4)){v in Circle().fill(v.forecast ? forecastTint:v.provider.tint).frame(width:3,height:3)}
                            }.frame(height:3)
                        }.frame(maxWidth:.infinity).frame(height:29).foregroundStyle(selected ? warm:tone)
                            .background(RoundedRectangle(cornerRadius:6).fill(ink.opacity(selected ? 0.14:0)))
                    }.buttonStyle(.plain).help(fmt(d,"M月d日 EEEE"))
                }
                Tool("chevron.right","后七天",inCalendar:true){store.week+=1;store.selected=nil}
            }
            if list.isEmpty {
                Text("暂无重置时间或预告").foregroundStyle(dim).frame(maxHeight:.infinity)
            } else {
                ScrollView{
                    VStack(spacing:0){
                        ForEach(list){v in
                            Button{store.selectAgent(v.provider)} label:{
                                HStack(spacing:6) {
                                    Text(fmt(v.at,"MM/dd")).fontWeight(.semibold).foregroundStyle(v.forecast ? forecastTint:v.provider.tint)
                                    Text(v.provider.title).fontWeight(.medium)
                                    Text(v.item.name=="每周" ? "个人周重置":compact(v.item.name).replacingOccurrences(of:"Gemini·",with:"")).foregroundStyle(v.forecast ? forecastTint:dim).lineLimit(1).minimumScaleFactor(0.78)
                                    Spacer(minLength:0)
                                    Text(v.forecast ? fmt(v.at,"HH:mm")+(v.deadlineOnly ? " 前":""):v.item.dayOnly ? "待定":(v.item.estimated ? "约 ":"")+fmt(v.at,"HH:mm")).foregroundStyle(v.forecast ? forecastTint:tone).fixedSize()
                                }.font(.system(size:11)).monospacedDigit().padding(.horizontal,6).frame(height:25)
                            }.buttonStyle(Rollover())
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }.padding(.top,4)
    }
}

private struct Detail:View {
    @ObservedObject var store:Store
    let s:Service
    var body:some View {
        let snap=store.values[s]
        let many=(snap?.cells.count ?? 0)>2
        VStack(alignment:.leading,spacing:4) {
            ForecastRow(store:store,service:s,detailed:true)
            divider.frame(height:0.5)
            if let snap {
                HStack{
                    Text(snap.source).lineLimit(1)
                    Spacer()
                    Text(fmt(snap.updated,"M/d HH:mm")+" 更新").foregroundStyle(store.stale(s) ? .orange:dim)
                }.font(.system(size:10)).foregroundStyle(dim)
                if let weekly=snap.weekly {
                    HStack(spacing:3){
                        Text("个人周重置")
                        Spacer()
                        Text(ResetReading(agent:.builtin(s),store:store,bucket:weekly).time)
                    }.font(.system(size:11,weight:.semibold)).monospacedDigit().foregroundStyle(s.tint)
                        .lineLimit(1).minimumScaleFactor(0.8)
                } else if let next=snap.primary, next.reset != nil {
                    Text(resetText(next,store.now)).font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(s.tint)
                }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:1) {
                    if let error=store.errors[s] {
                        Text(error).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    }
                    if let snap {
                        ForEach(Array(snap.cells.enumerated()),id:\.offset){_,cell in
                            HStack(spacing:6){
                                Text(cell.name.replacingOccurrences(of:"Claude / GPT",with:"Claude/GPT")).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength:0)
                                Text(cell.expired(store.now) ? "—":cell.percent).foregroundStyle(s.tint).fontWeight(.semibold).frame(width:36,alignment:.trailing)
                                Text(cell.reset.map{fmt($0,cell.dayOnly ? "M/d":"M/d HH:mm")} ?? "时间待定")
                                    .foregroundStyle(tone).frame(width:70,alignment:.trailing)
                            }.monospacedDigit().frame(height:16).help(cell.timeLeft(store.now))
                        }
                    } else {
                        Text(s.web ? "登录官方用量页后自动同步。也可以在浏览器复制用量区块，回到连接窗口导入。" : "请先登录官方客户端，然后点右上角刷新。")
                            .foregroundStyle(tone).lineSpacing(4).fixedSize(horizontal:false,vertical:true).padding(.top,7)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.scrollIndicators(many ? .automatic:.hidden)
                .frame(height:many ? 34:nil)
                .frame(maxHeight:.infinity,alignment:.top)
            HStack(spacing:12){
                if s.web {
                    Button(snap==nil ? "连接用量页":"用量页"){store.open(s)}
                    Tool("globe","打开 "+s.title+" 对话",true,inCalendar:true){store.open(s,chat:true)}
                    if snap != nil || store.windows[s] != nil || store.chats[s] != nil || UserDefaults.standard.bool(forKey:"web-"+s.id) {
                        Button("断开"){store.disconnect(s)}.foregroundStyle(.orange)
                    }
                } else {
                    Button("打开应用"){store.localApp(s)}
                    if s == .codex {Button("官方用量页"){store.official(s.usage)}}
                }
                if let time=store.publicReset(s)?.checked ?? store.recentNotice(s)?.checked {
                    Text(fmt(time,"HH:mm")+" 核验").font(.system(size:10)).foregroundStyle(dim)
                        .help("最近一次直接核验官网或原帖的时间")
                }
                Spacer(minLength:0)
                Button("说明 ↗"){store.official(s.resetInfo)}
            }.foregroundStyle(warm).frame(height:20)
        }.font(.system(size:11)).padding(.horizontal,6).padding(.top,7)
    }
}

private struct Notices:View {
    @ObservedObject var store:Store
    var body:some View {
        VStack(spacing:5){
            HStack {
                Text(store.alerts ? "弹窗已开启":"已关闭弹窗").foregroundStyle(dim)
                Spacer()
                Button("测试确认"){store.test(true)}.foregroundStyle(warm)
                Button("测试完成"){store.test()}.foregroundStyle(warm)
            }.frame(height:23)
            if store.log.isEmpty {
                VStack(spacing:9) {
                    Image(systemName:"bell").font(.system(size:16))
                    Text("本次运行还没有提醒")
                }.foregroundStyle(dim).frame(maxHeight:.infinity)
            } else {
                ScrollView {
                    ForEach(store.log){event in
                        Button {store.visit(event)} label:{
                        HStack(alignment:.top,spacing:7) {
                            AgentMark(agent:event.agent,side:17)
                            VStack(alignment:.leading,spacing:3){
                                HStack(spacing:5) {
                                    Text(event.source).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                                    if let project=event.displayProject {Text(project).foregroundStyle(dim).lineLimit(1)}
                                    Spacer(minLength:0)
                                    Text(event.headline).foregroundStyle(event.needsApproval || event.resetAlert == true ? warm:Color.mint).fixedSize()
                                    Text(fmt(event.date,"HH:mm")).monospacedDigit().foregroundStyle(dim)
                                }
                                if let thread=event.displayThread {Text(thread).fontWeight(.semibold).lineLimit(2)}
                                Text(event.info).foregroundStyle(tone).fixedSize(horizontal:false,vertical:true)
                            }
                        }.font(.system(size:11)).padding(.vertical,4).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(event.resetAlert == true)
                    }
                }
            }
        }.padding(.horizontal,6).padding(.top,4)
    }
}

// Retain the native Toggle binding and accessibility semantics in a non-key panel.
private struct PreferenceSwitch:ToggleStyle {
    var showsLabel=true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        let on=configuration.isOn
        return Button {
            configuration.isOn.toggle()
        } label:{
            HStack(spacing:7) {
                if showsLabel {configuration.label}
                GlassSwitch(on:on)
                    .animation(reduceMotion ? nil:.snappy(duration:0.23,extraBounce:0.04),value:on)
                    .accessibilityHidden(true)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityRepresentation {Toggle(configuration).toggleStyle(.switch)}
    }
}

struct Preferences:View {
    @ObservedObject var store:Store
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:7){
                HStack {
                    Toggle("任务与重置提醒",isOn:$store.alerts)
                    Spacer()
                    Toggle("登录时启动",isOn:Binding(get:{store.autoStart},set:{_ in store.toggleStartup()}))
                }
                HStack {
                    Toggle("边框背光",isOn:$store.glow)
                    Spacer()
                    Text(store.glow ? store.style.label+" · 已启用":"已关闭").font(.system(size:10.5)).foregroundStyle(dim)
                }
                LightingOptions(store:store)
                divider.frame(height:1)
                HStack {
                    Toggle("公告智能复核",isOn:store.modelInstalled ? $store.semanticEnabled:.constant(false))
                        .disabled(!store.modelInstalled)
                    Spacer()
                    Text(!store.modelInstalled ? "模型未安装":!store.semanticEnabled ? "仅规则":store.modelRetrying ? "稍后重试":"本机 Qwen3")
                        .font(.system(size:10.5)).foregroundStyle(dim)
                }.help("仅在规则无法确认公告时调用本机模型，不发送账号或任务信息。")
                if let schedule=store.publicSchedule {
                    Text(store.lastPollFailed ? "最近查询失败，正在自动重试":schedule.sourceStatus)
                        .help("本轮成功读取的服务数。时间线无法访问时，仍会通过公开索引查找并核对 X 原帖。")
                        .font(.system(size:10.5)).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.8)
                }
                divider.frame(height:1)
                ForEach(Service.allCases){s in
                    HStack(spacing:8){
                        PlatformMark(service:s,side:14)
                        Text(s == .claude ? "Claude Code":s == .grok ? "Grok Build":s.title)
                        Spacer()
                        if s.web { Tool("globe","打开 "+s.title+" 对话",true,inCalendar:true){store.open(s,chat:true)} }
                        if s == .codex {Text("审批回调").font(.system(size:10.5)).foregroundStyle(dim)}
                        Toggle("连接"+s.title,isOn:Binding(get:{store.linked.contains(s)},set:{store.hook(s,enable:$0)}))
                            .toggleStyle(PreferenceSwitch(showsLabel:false))
                    }.frame(height:19)
                }
                ForEach(store.lineup.slots.compactMap(\.shortcut),id:\.url){link in
                    HStack(spacing:8) {
                        AgentMark(agent:.link(link),side:14)
                        Text(link.name).lineLimit(1)
                        Spacer()
                        Tool("globe","打开 "+link.name+" 对话",true,inCalendar:true){store.openChat(link)}
                    }.frame(height:19)
                }
                divider.frame(height:1)
                HStack {
                    Toggle("桌面识别",isOn:Binding(get:{store.desktopAlerts},set:{store.toggleDesktop($0)}))
                    Spacer()
                    if store.desktopAlerts && !NativeWatch.trusted {
                        Button("授权辅助功能 ↗"){store.toggleDesktop(true)}.foregroundStyle(warm)
                    } else {
                        Text("仅识别应用按钮").foregroundStyle(dim).font(.system(size:10.5))
                    }
                }
                Text("Codex 完成自动提醒，审批回调需在 Codex 设置中审核。其他回调开启后请重启客户端。点地球打开对话并保留窗口。桌面识别用于补充 Grok Bot、Claude Duet 等应用的提示。")
                    .foregroundStyle(dim).font(.system(size:10.5)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                HStack{
                    Button("Grok Bot 通知说明 ↗"){store.official("https://docs.grok.com/grok-bot/settings-and-notifications")}.foregroundStyle(warm)
                    Spacer()
                    Button("退出应用"){NSApp.terminate(nil)}.foregroundStyle(.orange)
                }.padding(.vertical,4)
            }.toggleStyle(PreferenceSwitch()).controlSize(.mini).tint(warm).padding(.horizontal,6).padding(.top,6)
        }
    }
}
private struct Dashboard:View {
    @ObservedObject var store:Store
    var title:String {
        if let s=store.detail {return s.title}
        if store.page==1 {return fmt(Calendar.current.date(byAdding:.day,value:store.week*7,to:store.now) ?? store.now,"M 月")+"重置"}
        return ["剩余额度","重置日历","任务通知","偏好设置"][store.page]
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:ToolbarPointer.gap){
                Tool(store.detail != nil || store.page != 0 ? "chevron.left":"chevron.up","返回"){
                    if store.detail != nil {store.detail=nil}
                    else if store.page != 0 {store.page=0}
                    else {store.expand(false)}
                }
                if let provider=store.detail {PlatformMark(service:provider,side:15)}
                Text(title).font(.system(size:12.5,weight:.semibold)).padding(.leading,3).lineLimit(1)
                Spacer(minLength:0)
                Tool("arrow.clockwise","刷新公告和个人用量",loading:!store.busy.isEmpty || store.publicLoading){
                    store.refresh(store.detail,force:true)
                }
                Tool("calendar","重置日历",store.page==1 && store.detail==nil){change(1)}
                Tool("bell","任务通知",store.page==2 && store.detail==nil){change(2)}
                Tool("gearshape","偏好设置",store.page==3 && store.detail==nil){change(3)}
            }.frame(height:ToolbarPointer.row).environmentObject(store.toolbar)
            divider.frame(height:0.5).padding(.horizontal,5)
            Group {
                if let s=store.detail {Detail(store:store,s:s)}
                else if store.page==1 {Dates(store:store)}
                else if store.page==2 {Notices(store:store)}
                else if store.page==3 {Preferences(store:store)}
                else {Overview(store:store)}
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.font(.system(size:11.5)).padding(.horizontal,ToolbarPointer.inset).padding(.bottom,9)
            .overlay(alignment:.bottom){
                if !store.banner.isEmpty {
                    Text(store.banner).font(.system(size:11)).foregroundStyle(warm).lineLimit(2).padding(7)
                        .background(RoundedRectangle(cornerRadius:10).fill(Color(white:0.11))).padding(7).allowsHitTesting(false)
                }
            }.frame(width:expandedSize.width,height:expandedSize.height)
    }
    func change(_ page:Int){
        store.page=(store.page==page && store.detail==nil) ? 0:page
        store.detail=nil;store.week=0;store.selected=nil
    }
}

struct IslandShape:Shape {
    var openTop=false
    func path(in rect:CGRect)->Path {
        var path=Path()
        let w=rect.width, h=rect.height, r:CGFloat=20
        path.move(to:.zero)
        path.addCurve(to:CGPoint(x:11,y:13),control1:CGPoint(x:8,y:0),control2:CGPoint(x:11,y:4))
        path.addLine(to:CGPoint(x:11,y:h-r))
        path.addCurve(to:CGPoint(x:11+r,y:h),control1:CGPoint(x:11,y:h-5),control2:CGPoint(x:16,y:h))
        path.addLine(to:CGPoint(x:w-11-r,y:h))
        path.addCurve(to:CGPoint(x:w-11,y:h-r),control1:CGPoint(x:w-16,y:h),control2:CGPoint(x:w-11,y:h-5))
        path.addLine(to:CGPoint(x:w-11,y:13))
        path.addCurve(to:CGPoint(x:w,y:0),control1:CGPoint(x:w-11,y:4),control2:CGPoint(x:w-8,y:0))
        if !openTop {path.closeSubpath()}
        return path
    }
}
struct Island:View {
    @ObservedObject var store:Store
    let inset:CGFloat
    @ObservedObject var motion=EntranceMotion(.island)
    var body:some View {
        let size=store.currentSize
        VStack(spacing:0){
            if store.expanded {Dashboard(store:store)}
            else {
                Mini(store:store)
                if let index=store.editing {AgentPicker(store:store,index:index)}
                else if let agent=store.hoveredAgent {HoverClock(store:store,agent:agent)}
            }
        }.frame(width:size.width+22,height:size.height)
            .modifier(NotchDrop(time:motion.elapsed,isContent:true))
            .padding(.top,inset)
            .background(IslandShape().fill(.black).modifier(NotchDrop(time:motion.elapsed)))
            .foregroundStyle(ink).buttonStyle(.plain).environment(\.colorScheme,.dark)
    }
}
