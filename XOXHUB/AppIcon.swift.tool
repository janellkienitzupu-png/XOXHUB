import AppKit
let dir=CommandLine.arguments[1]
for k in [16,32,128,256,512] {
    for scale in 1...2 {
        let px=k*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let g=NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=g
        g.cgContext.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
        let b=NSBezierPath(roundedRect:NSRect(x:85,y:85,width:854,height:854),xRadius:194,yRadius:194)
        NSGradient(colors:[NSColor(red:0.065,green:0.085,blue:0.13,alpha:1),NSColor(red:0.015,green:0.023,blue:0.035,alpha:1)])!.draw(in:b,angle:-75)
        NSColor.white.withAlphaComponent(0.14).setStroke();b.lineWidth=7;b.stroke()
        for i in 0..<3 {
            let y=CGFloat(345+140*i)
            let p=NSBezierPath();p.move(to:NSPoint(x:239,y:y))
            p.curve(to:NSPoint(x:785,y:y+54),controlPoint1:NSPoint(x:452,y:y+259),controlPoint2:NSPoint(x:582,y:y-186))
            p.lineWidth=69;p.lineCapStyle = .round
            NSColor(red:0.2+CGFloat(i)*0.16,green:0.67+CGFloat(i)*0.15,blue:0.92-CGFloat(i)*0.055,alpha:1).setStroke()
            p.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let file="icon_\(k)x\(k)"+(scale==2 ? "@2x":"")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir+"/"+file))
    }
}
func length(_ n:Int)->Data {var be=UInt32(n).bigEndian;return withUnsafeBytes(of:&be){Data($0)}}
var chunks=Data()
for (n,code) in [(16,"icp4"),(32,"icp5"),(64,"icp6"),(128,"ic07"),(256,"ic08"),(512,"ic09"),(1024,"ic10")] {
    let file=(n==64 || n==1024) ? "icon_\(n/2)x\(n/2)@2x.png" : "icon_\(n)x\(n).png"
    let png=try Data(contentsOf:URL(fileURLWithPath:dir+"/"+file))
    chunks.append(Data(code.utf8));chunks.append(length(png.count+8));chunks.append(png)
}
let icns=Data("icns".utf8)+length(chunks.count+8)+chunks
try icns.write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
