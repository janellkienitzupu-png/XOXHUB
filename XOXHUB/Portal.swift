import AppKit
import WebKit

final class Portal:NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let agent:Agent
    var service:Service? {agent.service}
    let startURL:URL
    weak var store:Store?
    let chat:Bool
    let window:NSWindow
    let web:WKWebView
    let status=NSTextField(labelWithString:"")
    let address=NSTextField(labelWithString:"")
    var timer:Timer?
    var attempt=0
    var loading=false
    var watch=ChatWatch()
    var synced=false
    var checking=false
    static func dataID(_ s:Service)->UUID {UUID(uuidString:s == .grok ? "DEC181F6-A0FA-4ABE-89E0-7BDFC973E195" : "ADBB34E6-0E94-4AFE-AB44-DFFFED3F2680")!}
    static func presetStore(_ host:String)->UUID? {
        let ids=["gemini.google.com":"01","chat.deepseek.com":"02","www.kimi.com":"03","chatgpt.com":"04"]
        guard let suffix=ids[host] else{return nil}
        return UUID(uuidString:"4910F522-460D-48A0-8682-A012AE87E2"+suffix)
    }
    static func clear(_ s:Service) {
        let data=WKWebsiteDataStore(forIdentifier:dataID(s))
        data.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast,completionHandler:{})
    }
    convenience init(service:Service,store:Store,chat:Bool){
        let url=URL(string:chat ? (service == .grok ? "https://grok.com/" : "https://claude.ai/new") : service.usage)!
        self.init(agent:.builtin(service),url:url,store:store,chat:chat)
    }
    init(agent:Agent,url:URL,store:Store,chat:Bool){
        self.agent=agent;self.startURL=url;self.store=store;self.chat=chat
        let cfg=WKWebViewConfiguration()
        if let service=agent.service {cfg.websiteDataStore=WKWebsiteDataStore(forIdentifier:Portal.dataID(service))}
        else if let host=url.host,let id=Self.presetStore(host),url.port==nil {
            cfg.websiteDataStore=WKWebsiteDataStore(forIdentifier:id)
        } else {cfg.websiteDataStore = .nonPersistent()}
        web=WKWebView(frame:.zero,configuration:cfg)
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:890,height:680),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        super.init()
        window.isReleasedWhenClosed=false
        window.title="\(agent.title)  /  "+(chat ? "对话" : "连接官方用量")
        window.delegate=self;window.minSize=NSSize(width:680,height:440)
        web.navigationDelegate=self;web.uiDelegate=self
        let root=NSView(),bar=NSStackView()
        bar.orientation = .horizontal;bar.spacing=10
        let group=NSStackView(views:[address,status]);group.orientation = .vertical;group.alignment = .leading;group.spacing=4
        status.font = .systemFont(ofSize:11);status.textColor = .secondaryLabelColor
        address.font = .systemFont(ofSize:13,weight:.semibold)
        for v in [status,address] {
            v.lineBreakMode = .byTruncatingTail;v.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        }
        bar.addArrangedSubview(group)
        let spacer=NSView();spacer.setContentHuggingPriority(.init(rawValue:1),for:.horizontal);bar.addArrangedSubview(spacer)
        func add(_ name:String,_ selector:Selector) {bar.addArrangedSubview(NSButton(title:name,target:self,action:selector))}
        add(chat ? "返回首页" : "返回用量页",#selector(go))
        add("浏览器打开",#selector(external))
        if !chat {
            add("导入复制的文字",#selector(importUsage))
        }
        window.contentView=root
        for view in [bar,web] {view.translatesAutoresizingMaskIntoConstraints=false;root.addSubview(view)}
        NSLayoutConstraint.activate([bar.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:16),bar.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-16),bar.topAnchor.constraint(equalTo:root.topAnchor),bar.heightAnchor.constraint(equalToConstant:62),web.topAnchor.constraint(equalTo:bar.bottomAnchor),web.leftAnchor.constraint(equalTo:root.leftAnchor),web.rightAnchor.constraint(equalTo:root.rightAnchor),web.bottomAnchor.constraint(equalTo:root.bottomAnchor)])
        window.center()
        status.stringValue=chat ? "识别本窗口的生成和确认按钮，仅用会话标题提醒。" : "登录后返回用量页，自动提取比例与日期。也可以在浏览器复制用量文字后导入。"
        address.stringValue=startURL.host ?? ""
    }
    func open() {
        NSApp.activate(ignoringOtherApps:true)
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil)
        if web.url==nil || (!chat && !loading && (synced || allowed(web.url))) {reload()} else {schedule()}
    }
    @objc func go(){reload()}
    @objc func external(){NSWorkspace.shared.open(startURL)}
    @objc func importUsage() {
        guard let service,let text=NSPasteboard.general.string(forType:.string),text.count<60000,
              let s=OfficialText.parse(text,service:service,source:"官方页文字 · 手动导入") else {
            status.stringValue="未识别。请复制含周期、已用或剩余百分比、重置时间的完整用量区块。";return
        }
        let dlg=NSAlert();dlg.messageText="核对 \(service.title) 的剩余额度"
        dlg.informativeText=s.cells.map{"\($0.name)　\($0.percent)　\($0.absolute(Date()))"}.joined(separator:"\n")+"\n\n仅保存这次快照。下次使用后请重新导入。"
        dlg.addButton(withTitle:"保存快照");dlg.addButton(withTitle:"取消")
        if dlg.runModal() == .alertFirstButtonReturn {
            store?.accept(s);status.stringValue="已保存导入快照";window.close()
        }
    }
    func reload() {
        attempt+=1;let current=attempt
        loading=true;synced=false
        web.load(URLRequest(url:startURL,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:24))
        schedule()
        DispatchQueue.main.asyncAfter(deadline:.now()+32){[weak self] in
            guard let self,self.attempt==current,!self.chat,!self.synced else {return}
            self.failure()
        }
    }
    func failure(){
        guard let service else{return}
        loading=false
        store?.busy.remove(service)
        store?.errors[service]="请在官方用量页登录或重新导入。"
        if !window.isVisible {timer?.invalidate();timer=nil}
        status.stringValue="未读到用量。登录后点「返回用量页」，或用外部浏览器复制用量区块后导入。"
    }
    func destroy() {attempt+=1;timer?.invalidate();timer=nil;web.stopLoading();window.close()}
    func windowWillClose(_ notification:Notification){
        timer?.invalidate();timer=nil;watch=ChatWatch();attempt+=1
        if !chat,let service {store?.busy.remove(service);loading=false}
    }
    func schedule(){
        if timer != nil {return}
        timer=Timer.scheduledTimer(withTimeInterval:chat ? 0.85:2,repeats:true){[weak self] _ in self?.inspect()}
    }
    func allowed(_ url:URL?) ->Bool {
        guard let u=url,u.scheme=="https",let host=u.host,u.port==startURL.port else{return false}
        if let link=agent.shortcut {return link.chatHosts.contains(host)}
        guard host==startURL.host else{return false}
        return chat || u.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))==startURL.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
    }
    func inspect(){
        guard !checking,!web.isLoading,allowed(web.url),!synced,(!chat || window.isVisible || window.isMiniaturized) else {return}
        checking=true
        let current=attempt
        let code=chat ? ChatWatch.script : #"""
        (()=> {
          const body=document.querySelector('main, [role=main]') || document.body;
          return body ? body.innerText.slice(0,35000) : "";
        })()
        """#
        web.evaluateJavaScript(code,in:nil,in:.defaultClient){[weak self] result in
            guard let self else {return}
            self.checking=false
            guard current==self.attempt,self.allowed(self.web.url),case .success(let value)=result else {return}
            if self.chat {
                guard let raw=value as? String,let state=ChatWatch.State(rawValue:raw) else{return}
                self.observe(state,title:self.web.title)
            } else if let service=self.service,let text=value as? String,let s=OfficialText.parse(text,service:service) {
                self.synced=true;self.loading=false
                UserDefaults.standard.set(true,forKey:"web-"+service.id)
                self.store?.last[service]=Date()
                self.store?.accept(s)
                self.status.stringValue="已同步  ·  "+s.cells.map{"\($0.name) 剩 \($0.percent)"}.joined(separator:"   ")
                self.timer?.invalidate();self.timer=nil
            }
        }
    }
    func observe(_ state:ChatWatch.State,title:String?) {
        let alert=watch.update(state)
        switch state {
        case .waiting:status.stringValue="等待你确认操作"
        case .running:status.stringValue="正在生成"
        case .stopped:status.stringValue="已停止"
        case .answered:status.stringValue="已确认"
        case .idle:
            if alert == .finished {status.stringValue="本轮生成已结束"}
            else if status.stringValue=="等待你确认操作" {status.stringValue="正在监听会话"}
        }
        guard let alert else{return}
        let waiting=alert == .confirm
        if let service {
            store?.onEvent(TaskInfo.web(service,title:title,waiting:waiting))
        } else if let item=agent.shortcut {
            let label=TaskInfo.clean(title,maxLength:48)
            store?.onEvent(Event(service:nil,date:Date(),source:item.name,
                work:waiting ? "点按返回对话确认操作":"点按查看本轮回复",
                threadName:label==item.name ? nil:label,approval:waiting,shortcut:item,isWeb:true))
        }
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
        address.stringValue=webView.url?.host ?? ""
        inspect()
    }
    func webView(_ webView:WKWebView,didStartProvisionalNavigation navigation:WKNavigation!){
        address.stringValue=webView.url?.host ?? "正在载入"
        watch=ChatWatch();if chat {attempt+=1}
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        if action.targetFrame?.isMainFrame == false {decisionHandler(.allow);return}
        if let link=agent.shortcut {
            guard let url=action.request.url,url.scheme=="https",url.user==nil,url.password==nil,
                let host=url.host,link.loginHosts.contains(host),(host==startURL.host ? url.port==startURL.port:url.port==nil) else {decisionHandler(.cancel);return}
            decisionHandler(.allow);return
        }
        guard let url=action.request.url,let host=url.host,url.scheme=="https",
              [service == .grok ? "grok.com":"claude.ai",service == .grok ? "x.ai":"anthropic.com","accounts.google.com","appleid.apple.com","login.microsoftonline.com",service == .grok ? "x.com":"claude.com"].contains(where:{host==$0 || host.hasSuffix("."+$0)}) else {decisionHandler(.cancel);return}
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for action:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView?{
        if action.targetFrame==nil {webView.load(action.request)}
        return nil
    }
}
