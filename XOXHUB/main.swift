import AppKit
import SwiftUI

signal(SIGPIPE,SIG_IGN)
let arguments=CommandLine.arguments
if arguments.count==3 && arguments[1]=="--agent-event" && ["Kimi","Gemini"].contains(arguments[2]) {
    _=Link.receiveCustom(arguments[2])
    if arguments[2]=="Gemini" {print("{}")}
    exit(0)
}
if arguments.count==2 && arguments[1]=="--agent-event" {exit(Link.receiveCustom() ? 0:1)}
if arguments.count==3,let s=Service(rawValue:arguments[2]),["--status","--finished"].contains(arguments[1]){
    Link.receive(s,asStatus:arguments[1]=="--status")
    exit(0)
}
if arguments.count==3,let s=Service(rawValue:arguments[2]),["--enable","--disable"].contains(arguments[1]) {
    let on=arguments[1]=="--enable"
    do {
        if on != Link.enabled(s) || (on && Link.needsUpdate(s)) {try Link.change(s,enable:on)}
        print(s.title,Link.enabled(s) ? "connected":"disconnected")
    }catch {print(error.localizedDescription);exit(1)}
    exit(0)
}
if arguments.count==3 && arguments[1]=="--check",let s=Service(rawValue:arguments[2]),!s.web {
    do {let snap=try ProviderCLI.query(s);for c in snap.cells{print(s.title,c.name,c.percent,c.absolute(Date()))}}
    catch {print(error.localizedDescription);exit(1)}
    exit(0)
}
#if TESTING
if arguments.contains("--notice-qa"){do {try checkChallenges();exit(0)} catch {print(error);exit(1)}}
if arguments.contains("--model-qa"){do {try checkLocalModel();exit(0)} catch {print(error);exit(1)}}
if arguments.contains("--gravity-replay"){
    do {try gravityReplay();exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--alerts-qa"){
    do {try MainActor.assumeIsolated{try checkAlerts()};exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--toolbar-qa"){
    do {try MainActor.assumeIsolated{try checkToolbar()};exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--resets-qa"){
    do {try MainActor.assumeIsolated{try checkResetPair()};exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--toast-qa"){
    do {try MainActor.assumeIsolated{try checkToastMotion()};exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--jelly-qa"){
    do {try MainActor.assumeIsolated{try checkHoverBounce()};exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--lighting-qa"){
    do {try MainActor.assumeIsolated{try LightingChecks.run()};exit(0)}
    catch {print(error.localizedDescription);exit(1)}
}
if arguments.contains("--poll-test"){try checkPublicationFallback();exit(0)}
if arguments.contains("--preview-codex"){try MainActor.assumeIsolated{try previewCodexCompletion()};exit(0)}
if arguments.contains("--replay"){try replayCompletion();exit(0)}
if arguments.contains("--signal-test"){try signalTest();exit(0)}
if arguments.contains("--tests"){try runTests();exit(0)}
if arguments.contains("--verify"){try MainActor.assumeIsolated{try verifyDesktop();try LightingChecks.run()};exit(0)}
if arguments.contains("--render"){try MainActor.assumeIsolated{try render()};exit(0)}
#endif
let app=NSApplication.shared
let delegate=Desktop()
app.setActivationPolicy(.accessory);app.delegate=delegate
app.run()
