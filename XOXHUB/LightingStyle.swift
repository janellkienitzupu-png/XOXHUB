import SwiftUI

enum LightingStyle:String,CaseIterable,Identifiable {
    case pearl,neon,ice,amber
    var id:String {rawValue}
    var label:String {
        switch self {case .pearl:return "紫白";case .neon:return "霓虹";case .ice:return "冰蓝";case .amber:return "暖金"}
    }
    var colors:[Color] {
        switch self {
        case .pearl:return [Color(red:0.2,green:0.16,blue:1),Color(red:0.71,green:0.23,blue:1),.white,Color(red:0.56,green:0.33,blue:1),.indigo]
        case .neon:return [.orange,.pink,.purple,.blue]
        case .ice:return [.blue,.cyan,.white,.cyan,.blue]
        case .amber:return [Color(red:1,green:0.48,blue:0.05),Color(red:1,green:0.71,blue:0.18),Color(red:1,green:0.95,blue:0.68),.orange]
        }
    }
    static func saved(_ defaults:UserDefaults = .standard)->LightingStyle {
        defaults.string(forKey:"lightingStyle").flatMap(Self.init(rawValue:)) ?? .pearl
    }
}

// Small native controls keep selection inside the hover panel, so no external
// popover can trigger the panel's mouse-leave timer.
struct LightingOptions:View {
    @ObservedObject var store:Store
    var body:some View {
        HStack(spacing:5) {
            ForEach(LightingStyle.allCases) { choice in
                let selected=store.glow && store.style==choice
                Button{
                    store.style=choice
                    if !store.glow {store.glow=true}
                } label:{
                    VStack(spacing:4) {
                        Capsule().fill(LinearGradient(colors:choice.colors,startPoint:.leading,endPoint:.trailing))
                            .frame(width:36,height:3)
                            .shadow(color:choice.colors[1].opacity(0.88),radius:3)
                        Text(choice.label).font(.system(size:10.5,weight:selected ? .semibold:.medium))
                            .foregroundStyle(Color(white:selected ? 1:0.7))
                    }.frame(maxWidth:.infinity).frame(height:35)
                    .background(RoundedRectangle(cornerRadius:8).fill(.white.opacity(selected ? 0.13:0.045)))
                    .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.white.opacity(selected ? 0.54:0),lineWidth:0.8))
                }.buttonStyle(Rollover()).accessibilityLabel(choice.label+"背光")
                    .accessibilityAddTraits(selected ? .isSelected:[])
            }
        }
    }
}

extension LightField {
    // An asymmetric white glint, a short violet tail and a quieter glint across
    // the rim. The second accent stays visible when the first crosses the notch.
    static func glint(_ phase:Double,_ size:CGSize,bright:Bool)->GraphicsContext.Shading {
        let base=phase-0.35
        let start=angle(base,size)
        let ink=Color(red:0.18,green:0.13,blue:0.76).opacity(bright ? 0.055:0.018)
        let violet=Color(red:0.35,green:0.12,blue:1)
        let orchid=Color(red:0.76,green:0.20,blue:1)
        let lilac=Color(red:0.76,green:0.55,blue:1)
        let cold=Color(red:0.14,green:0.10,blue:1)
        let hot=bright ? Color.white:Color(red:0.89,green:0.83,blue:1)
        let pale=bright ? Color(red:0.84,green:0.78,blue:1):Color(red:0.47,green:0.25,blue:1)
        let stops:[(Double,Color)]=[
            (0,orchid.opacity(0.81)),(0.055,violet.opacity(0.62)),(0.11,cold.opacity(0.15)),(0.17,ink),
            (0.28,ink),(0.354,cold.opacity(0.17)),(0.408,violet.opacity(0.64)),(0.448,orchid),
            (0.466,lilac),(0.489,hot),(0.510,hot),(0.535,pale),(0.567,violet.opacity(0.8)),
            (0.614,cold.opacity(0.08)),(0.65,ink),(0.83,ink),(0.907,cold.opacity(0.32)),
            (0.971,violet.opacity(0.68)),(1,orchid.opacity(0.81))
        ]
        let gradient=Gradient(stops:stops.map{offset,c in
            .init(color:c,location:max(0,min(1,angle(base+offset,size)-start)))
        })
        return .conicGradient(gradient,center:CGPoint(x:size.width/2,y:size.height/2),angle:.radians(start*2*Double.pi))
    }
    func shading(_ size:CGSize,bright:Bool)->GraphicsContext.Shading {
        switch style {
        case .pearl:return Self.glint(phase,size,bright:bright)
        case .neon:return Self.paint(phase,size,bright:bright)
        case .ice,.amber:
            let cool=style == .ice
            let position=cool ? 0.5+0.43*sin(2*Double.pi*phase):0.5
            let center=CGPoint(x:position*size.width,y:size.height)
            let colors=style.colors
            let start=bright ? colors[2]:colors[1]
            let radius=size.width*(cool ? 0.62:0.68+0.1*cos(phase*2*Double.pi))
            return .radialGradient(Gradient(colors:[start,colors[1],colors[0].opacity(0.9),colors[0].opacity(cool ? 0.16:0.48)]),center:center,startRadius:0,endRadius:radius)
        }
    }
}
