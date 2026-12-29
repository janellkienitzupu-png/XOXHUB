import SwiftUI

/// A frosted channel, rolled glass edge and moving lens. All layers stay inside
/// the original 36 × 17 pt footprint and do not receive pointer events.
struct GlassSwitch:View {
    let on:Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue=Color(red:0.48,green:0.65,blue:0.89)
    private var edge:LinearGradient {
        LinearGradient(stops:[
            .init(color:.white.opacity(0.91),location:0),
            .init(color:.white.opacity(0.19),location:0.23),
            .init(color:.white.opacity(0.43),location:0.53),
            .init(color:.white.opacity(0.14),location:0.73),
            .init(color:.white.opacity(0.95),location:1)
        ],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    private var channel:some View {
        let silver=on ? Color(red:0.85,green:0.87,blue:0.91):Color(red:0.28,green:0.30,blue:0.34)
        return ZStack {
            Capsule().fill(silver.opacity(on ? 0.91:0.8)
                .shadow(.inner(color:.black.opacity(0.42),radius:2.2,y:1.6))
                .shadow(.inner(color:.white.opacity(0.55),radius:1,y:-1)))
            Capsule().strokeBorder(edge,lineWidth:0.85)
            Capsule().inset(by:1.35).strokeBorder(
                LinearGradient(colors:[.black.opacity(0.14),.clear,.white.opacity(0.64)],
                               startPoint:.top,endPoint:.bottom),lineWidth:0.55)
            Capsule().strokeBorder(LinearGradient(colors:[.clear,.clear,on ? blue:.white.opacity(0.25)],
                startPoint:.leading,endPoint:.trailing),lineWidth:1.1)
        }
    }
    private var lens:some View {
        let top=on ? Color(red:0.64,green:0.78,blue:1):Color(white:0.99)
        let mid=on ? blue:Color(red:0.82,green:0.85,blue:0.89)
        let bottom=on ? Color(red:0.33,green:0.50,blue:0.77):Color(red:0.59,green:0.63,blue:0.70)
        return Capsule()
            .fill(LinearGradient(stops:[.init(color:top,location:0),.init(color:mid,location:0.32),
                    .init(color:mid,location:0.76),.init(color:bottom,location:1)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(Capsule().strokeBorder(edge,lineWidth:0.6))
            .frame(width:17.5,height:14.5)
            .shadow(color:Color(red:0.05,green:0.10,blue:0.24).opacity(0.65),radius:0.6,y:0.9)
            .shadow(color:.black.opacity(0.34),radius:1.6,x:on ? -0.8:0.8,y:1)
            .offset(x:on ? 8:-8)
    }
    var body:some View {
        ZStack {
            channel
            lens
            if contrast == .increased {
                Image(systemName:on ? "checkmark":"minus").font(.system(size:8,weight:.bold))
                    .foregroundStyle(on ? Color.black:Color.white).offset(x:on ? -8:8)
            }
        }.frame(width:36,height:17)
    }
}
