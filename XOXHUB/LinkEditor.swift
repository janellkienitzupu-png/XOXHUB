import SwiftUI
import AppKit

struct LinkDraft {
    var name:String
    var address:String
    var percent:String
    var nativeID:String?
    var scheduled:Bool
    var date:Date
    init(_ item:Shortcut?=nil) {
        nativeID=item?.nativeID
        name=item?.name ?? ""
        address=item?.url.absoluteString ?? ""
        percent=item?.remaining.map{String($0).replacingOccurrences(of:#"\.0$"#,with:"",options:.regularExpression)} ?? ""
        scheduled=item?.reset != nil
        date=item?.reset ?? Date().addingTimeInterval(3600)
    }
    func result(now:Date=Date())throws->Shortcut {
        guard let url=Shortcut.validate(address),let host=url.host else{throw Issue("请填写有效的 HTTPS 网址，勿附带账号密码。")}
        var label=name.trimmingCharacters(in:.whitespacesAndNewlines)
        if label.isEmpty {label=String(host.replacingOccurrences(of:#"^www\."#,with:"",options:.regularExpression).prefix(24))}
        guard label.count<=24,label.rangeOfCharacter(from:.controlCharacters)==nil else{throw Issue("名称最多 24 个字，请使用单行文字。")}
        let value=percent.trimmingCharacters(in:CharacterSet.whitespaces.union(CharacterSet(charactersIn:"%％")))
        var left:Double?
        if !value.isEmpty {
            guard let number=Double(value),number.isFinite,(0...100).contains(number) else{throw Issue("剩余额度请填 0 到 100 的数字，或留空。")}
            left=number
        }
        let reset=Calendar.current.dateInterval(of:.minute,for:date)?.start ?? date
        if scheduled && reset<=now {throw Issue("请选择未来的重置时间，或取消勾选。")}
        return Shortcut(name:label,url:url,remaining:left,reset:scheduled ? reset:nil,nativeID:nativeID)
    }
}

final class EditorState:ObservableObject {
    @Published var draft:LinkDraft
    @Published var warning=""
    init(_ item:Shortcut?){draft=LinkDraft(item)}
}

struct LinkEditor:View {
    let index:Int
    let old:Shortcut?
    let commit:(Shortcut)->String?
    let cancel:()->Void
    @StateObject var form:EditorState
    @FocusState var writing:Bool
    init(index:Int,old:Shortcut?,commit:@escaping(Shortcut)->String?,cancel:@escaping()->Void){
        self.index=index;self.old=old;self.commit=commit;self.cancel=cancel
        _form=StateObject(wrappedValue:EditorState(old))
    }
    var appLabel:String {
        guard let id=form.draft.nativeID else{return "自动匹配"}
        if id.isEmpty {return "不关联"}
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? id
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11){
            HStack(spacing:8){
                Image(systemName:"link").foregroundStyle(.cyan)
                Text(old==nil ? "添加智能体链接":"编辑智能体链接").fontWeight(.semibold)
                Spacer()
                Text("位置 \(index+1) / \(Lineup.capacity)").font(.system(size:11)).foregroundStyle(.secondary)
            }.font(.system(size:14))
            HStack{Text("网址").frame(width:38,alignment:.leading);TextField("https://…",text:$form.draft.address).focused($writing)}
            HStack{Text("名称").frame(width:38,alignment:.leading);TextField("可选，默认使用域名",text:$form.draft.name)}
            HStack {
                Text("桌面应用")
                Spacer()
                Menu {
                    Button("自动匹配"){form.draft.nativeID=nil}
                    Button("不关联"){form.draft.nativeID=""}
                    Divider()
                    ForEach(NSWorkspace.shared.runningApplications.filter{
                        $0.activationPolicy == .regular && $0.bundleIdentifier != nil
                    }.sorted{($0.localizedName ?? "")<($1.localizedName ?? "")},id:\.processIdentifier) {app in
                        Button(app.localizedName ?? "应用"){form.draft.nativeID=app.bundleIdentifier}
                    }
                } label: {
                    Text(appLabel).lineLimit(1).truncationMode(.middle)
                }.frame(width:182)
            }
            Divider()
            HStack {
                Text("剩余额度")
                TextField("选填",text:$form.draft.percent).frame(width:57)
                Text("%").foregroundStyle(.secondary)
                Spacer()
                Text("手动记录").font(.system(size:11)).foregroundStyle(.secondary)
            }
            HStack{
                Toggle("重置时间",isOn:$form.draft.scheduled)
                Spacer()
                DatePicker("重置",selection:$form.draft.date,displayedComponents:[.date,.hourAndMinute]).datePickerStyle(.field)
                    .labelsHidden().disabled(!form.draft.scheduled)
            }
            Text(form.warning.isEmpty ? "点图标打开对话并接收提醒。要识别已关联应用的按钮，请在设置开启桌面识别。":form.warning)
                .font(.system(size:11)).foregroundStyle(form.warning.isEmpty ? Color.secondary:Color.orange)
                .fixedSize(horizontal:false,vertical:true).frame(height:32,alignment:.topLeading)
            HStack{
                Spacer()
                Button("取消",action:cancel).keyboardShortcut(.cancelAction)
                Button("保存"){
                    do{form.warning=commit(try form.draft.result()) ?? ""}
                    catch {form.warning=error.localizedDescription}
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.font(.system(size:12)).textFieldStyle(.roundedBorder).padding(18).frame(width:338)
            .background(Color(nsColor:.windowBackgroundColor)).environment(\.colorScheme,.dark)
            .onAppear{writing=true}
    }
}

extension Desktop {
    func presentEditor(_ index:Int,_ old:Shortcut?) {
        editor?.close()
        let win=NSWindow(contentRect:NSRect(x:0,y:0,width:338,height:300),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        win.titlebarAppearsTransparent=true;win.titleVisibility = .hidden;win.isMovableByWindowBackground=true
        win.standardWindowButton(.closeButton)?.isHidden=true
        win.standardWindowButton(.miniaturizeButton)?.isHidden=true
        win.standardWindowButton(.zoomButton)?.isHidden=true
        win.isReleasedWhenClosed=false;win.appearance=NSAppearance(named:.darkAqua)
        win.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        win.level = .floating
        let view=LinkEditor(index:index,old:old,commit:{[weak self,weak win] item in
            guard let self else{return "请重新打开编辑窗口。"}
            if self.store.lineup.slots.enumerated().contains(where:{$0.offset != index && $0.element.key==item.url.absoluteString}) {
                return "首页已有这个链接，长按图标可交换位置。"
            }
            guard self.store.put(.link(item),at:index) else{return "无法保存，请检查本机存储空间。"}
            win?.close()
            return nil
        },cancel:{[weak win] in win?.close()})
        let host=NSHostingView(rootView:view)
        let size=host.fittingSize
        win.contentView=host
        win.setContentSize(size)
        win.center()
        if let screen {
            win.setFrameTopLeftPoint(NSPoint(x:round(screen.frame.midX-size.width/2),y:screen.visibleFrame.maxY-96))
        }
        editor=win
        NSApp.activate(ignoringOtherApps:true)
        win.makeKeyAndOrderFront(nil)
    }
}
