import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16,32,64,128,256,512,1024] {
 let image = NSImage(size: NSSize(width: size,height: size))
 image.lockFocus()
 let s = CGFloat(size); let bounds = NSRect(x: 0,y: 0,width:s,height:s)
 let path = NSBezierPath(roundedRect: bounds.insetBy(dx:s*0.05,dy:s*0.05), xRadius:s*0.22,yRadius:s*0.22)
 NSGradient(starting: NSColor(calibratedRed:0.16,green:0.65,blue:0.64,alpha:1),ending:NSColor(calibratedRed:0.08,green:0.31,blue:0.43,alpha:1))!.draw(in:path,angle:-60)
 NSColor.white.withAlphaComponent(0.95).setFill()
 let paper=NSBezierPath(roundedRect:NSRect(x:s*0.28,y:s*0.21,width:s*0.44,height:s*0.58),xRadius:s*0.07,yRadius:s*0.07);paper.fill()
 NSColor(calibratedRed:0.12,green:0.49,blue:0.53,alpha:1).setFill()
 for (i,h) in [0.11,0.23,0.32,0.18,0.09].enumerated(){let height=s*h;NSBezierPath(roundedRect:NSRect(x:s*(0.34+Double(i)*0.065),y:s*0.5-height/2,width:s*0.035,height:height),xRadius:s*0.018,yRadius:s*0.018).fill()}
 image.unlockFocus()
 let png=NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
 let name: String
 switch size {case 16:name="icon_16x16.png";case 32:name="icon_16x16@2x.png";case 64:name="icon_32x32@2x.png";case 128:name="icon_128x128.png";case 256:name="icon_128x128@2x.png";case 512:name="icon_256x256@2x.png";default:name="icon_512x512@2x.png"}
 try png.write(to:folder.appendingPathComponent(name))
 if size==32 {try png.write(to:folder.appendingPathComponent("icon_32x32.png"))}
 if size==256 {try png.write(to:folder.appendingPathComponent("icon_256x256.png"))}
 if size==512 {try png.write(to:folder.appendingPathComponent("icon_512x512.png"))}
}
