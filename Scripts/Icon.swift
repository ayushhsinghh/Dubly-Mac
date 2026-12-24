import AppKit
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let px = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
        NSGraphicsContext.current!.cgContext.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
        let box = NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:203,yRadius:203)
        NSGradient(starting:NSColor(srgbRed:0.015,green:0.19,blue:0.24,alpha:1),ending:NSColor(srgbRed:0.01,green:0.67,blue:0.57,alpha:1))!.draw(in:box,angle:65)
        for (i,h) in [126,294,476,244,396,206,94].enumerated() {
            (i<4 ? NSColor.white : NSColor(srgbRed:0.56,green:1,blue:0.84,alpha:1)).setFill()
            NSBezierPath(roundedRect:NSRect(x:210+90*i,y:512-h/2,width:64,height:h),xRadius:32,yRadius:32).fill()
        }
        NSGraphicsContext.current = nil
        let name = "icon_\(size)x\(size)" + (scale==2 ? "@2x" : "") + ".png"
        try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/Dubly.iconset/"+name))
    }
}
