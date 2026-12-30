import Foundation

// A confirmation can replace the stop button. Never turn that pause, a rejection,
// a manually stopped run or an initial idle page into a completion notification.
struct ChatWatch {
    enum State:String {case idle,running,waiting,stopped,answered}
    enum Alert {case confirm,finished}
    private var last=State.idle
    private var quiet=0
    mutating func update(_ state:State)->Alert? {
        switch state {
        case .waiting:
            quiet=0
            guard last != .waiting else{return nil}
            last = .waiting
            return .confirm
        case .running:
            last = .running;quiet=0
        case .stopped, .answered:
            last = .idle;quiet=0
        case .idle:
            quiet+=1
            guard quiet>=3 else{return nil}
            let finished=last == .running
            last = .idle;quiet=0
            if finished {return .finished}
        }
        return nil
    }
    // Runs in WebKit's isolated client world. Only an enum value leaves the page.
    static let script = #"""
    (() => {
      const labels=b=>[b.getAttribute("aria-label"),b.title,b.dataset.testid,b.getAttribute("data-tooltip"),b.getAttribute("data-icon"),b.innerText]
         .filter(Boolean).map(x=>x.trim().replace(/\s+/g,' ').toLowerCase());
      const stop=/^(?:stop|stop[-_ ]?(?:generating|generation|generating response|response|streaming|button|reply|agent|task|answering|output|thinking)|停止(?:生成|生成回答|生成回复|回答|回复|回應|响应|回覆|任务|运行|输出|思考|推理)?|中止生成)$/;
      const yes=/^(?:allow(?: once| this time| for this session| always| just once)?|approve(?: once| & run)?|always allow|accept|grant permission|run once|confirm|同意|允许(?:一次|本次|此操作|执行)?|本次允许|始终允许|仅允许一次|仅本次允许|确认授权|同意并继续|批准|确认(?:执行|运行)?|授权|允許|確認)$/;
      const no=/^(?:deny(?: once)?|reject|decline|don.t allow|disallow|cancel|拒绝|拒絕|不允许|不允許|取消)$/;
      const weak=/^(?:confirm|accept|确认|確認)$/;
      const match=(b,r)=>labels(b).some(s=>r.test(s));
      const controls='button,[role=button],.stop-button,.stop-btn,.chat-input-stop-button,.send-button.stop,.send-btn.stop';
      const isStop=b=>match(b,stop) || b.matches('.stop-button,.stop-btn,.chat-input-stop-button,.stop-response-button,.send-button.stop,.send-btn.stop,[data-testid=stop-generation-button]') ||
          !!b.querySelector('svg[data-icon=stop],use[href$="#stop"],use[href$="#icon-stop"],.icon-stop,[data-icon=stop-generating]');
      const streaming='[data-is-streaming=true],[data-message-streaming=true],[data-testid=streaming-indicator],.result-streaming,.message-streaming';
      const visible=b=>!b.disabled && b.getAttribute('aria-disabled')!=='true' && b.getClientRects().length &&
        !b.closest('[hidden],[aria-hidden=true],[inert]') && getComputedStyle(b).visibility==='visible';
      if(!globalThis.agentWatch){
        globalThis.agentWatch={};
        addEventListener('click',e=>{
          if(!e.isTrusted) return;
          const b=e.target.closest?.(controls);
          if(!b) return;
          const w=globalThis.agentWatch;
          if(isStop(b) || (w.wait && match(b,no))) w.action='stopped';
          else if(w.wait && match(b,yes)) w.action='answered';
        },true);
        // Catch a short response whose stop control arrives between polling ticks.
        const observer=new MutationObserver(records=>{
          for(const r of records) {
            for(const node of r.addedNodes) {
              if(node.nodeType!==1 || globalThis.agentWatch.pulse) continue;
              const btn=node.matches(controls)?node:node.querySelector(controls);
              if(btn && isStop(btn) && visible(btn)) globalThis.agentWatch.pulse=true;
            }
          }
        });
        observer.observe(document.documentElement,{childList:true,subtree:true});
      }
      const w=globalThis.agentWatch;
      const buttons=[...document.querySelectorAll(controls)].filter(visible);
      const running=buttons.some(isStop) || [...document.querySelectorAll(streaming)].some(visible) || (!w.wait && w.pulse===true);
      w.pulse=false;
      const reject=buttons.filter(b=>match(b,no));
      const wait=buttons.some(b=>{
        if(!match(b,yes) || b.closest('pre,code,[data-testid*=cookie i],[id*=cookie i]')) return false;
        if(match(b,weak) && !b.closest('[data-testid*="permission" i],[data-testid*="approval" i]')) return false;
        let block=b.parentElement;
        for(let i=0;i<4 && block && !block.matches('main,body,html,[role=main]');i++,block=block.parentElement){
          if(reject.some(r=>r!==b && block.contains(r))) return true;
        }
        return false;
      });
      w.wait=wait;
      const action=w.action; w.action=null;
      if(action==='stopped') w.cancelled=true;
      if(!running && !wait) w.cancelled=false;
      if(w.cancelled || action==='stopped') return 'stopped';
      if(action==='answered' && !wait && !running) return 'answered';
      return wait?'waiting':running?'running':'idle';
    })()
    """#
}
