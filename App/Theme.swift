import SwiftUI

struct PhotoTheme {
    let image:UIImage?
    let hue:Double?
    static let basic = PhotoTheme(image:nil,hue:nil)
    var accent:Color {
        if let hue { return Color(hue:hue,saturation:0.43,brightness:1) }
        return image == nil ? Color(red:0.52,green:0.75,blue:1) : Color(white:0.93)
    }
    var solid:Color {
        guard let hue else { return image == nil ? blue : Color(white:0.33) }
        // Keep white labels readable even on yellow and green selections.
        let value = UIColor(hue:hue,saturation:0.78,brightness:1,alpha:1)
        var r:CGFloat = 0,g:CGFloat = 0,b:CGFloat = 0,a:CGFloat = 0
        value.getRed(&r,green:&g,blue:&b,alpha:&a)
        let luma = sqrt(0.2126*r*r+0.7152*g*g+0.0722*b*b)
        return Color(hue:hue,saturation:0.78,brightness:min(0.9,0.43/luma))
    }
    var base:Color { hue.map { Color(hue:$0,saturation:0.65,brightness:0.14) } ?? ink }
    static func read(_ name:String) -> Self {
        guard !name.isEmpty,let image = thumbnail(media(name),size:520),let cg = image.cgImage else { return .basic }
        let n = 48
        var rgba = [UInt8](repeating:0,count:n*n*4)
        rgba.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data:raw.baseAddress,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,
                space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(cg,in:CGRect(x:0,y:0,width:n,height:n))
        }
        return PhotoTheme(image:image,hue:Palette.hue(rgba))
    }
}

struct PhotoBackdrop:View {
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.accessibilityReduceMotion) var still
    var body:some View {
        let theme = store.theme
        GeometryReader { geo in
            ZStack {
                theme.base
                if let image = theme.image,!opaque {
                    Image(uiImage:image).resizable().scaledToFill()
                        .frame(width:geo.size.width,height:geo.size.height)
                        .scaleEffect(1.13).blur(radius:15,opaque:true)
                        .id(store.look.background).transition(.opacity)
                    LinearGradient(colors:[.black.opacity(0.47),.black.opacity(0.54),theme.base.opacity(0.83)],startPoint:.top,endPoint:.bottom)
                }
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
                .animation(still ? nil : .easeInOut(duration:0.36),value:store.look.background)
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}
struct PhotoSurface:ViewModifier {
    @EnvironmentObject var store:Store
    func body(content:Content) -> some View {
        content.scrollContentBackground(.hidden).background { PhotoBackdrop() }
            .toolbarBackground(.hidden,for:.navigationBar).tint(store.theme.accent)
    }
}
struct GlassPanel:ViewModifier {
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceTransparency) var opaque
    let radius:CGFloat
    func body(content:Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        if opaque { content.background(panel,in:shape) }
        else { content.glassEffect(.regular.tint(store.theme.base.opacity(0.35)),in:shape) }
    }
}
extension View {
    func photoSurface() -> some View { modifier(PhotoSurface()) }
    func glassPanel(_ radius:CGFloat = 24) -> some View { modifier(GlassPanel(radius:radius)) }
}
extension Store {
    func updateColors() {
        themeTask?.cancel()
        let name = look.background
        guard !name.isEmpty else {
            theme = .basic
            if look.photoHue != nil { look.photoHue = nil }
            return
        }
        themeTask = Task { [weak self] in
            let result = await Task.detached(priority:.userInitiated) { PhotoTheme.read(name) }.value
            guard !Task.isCancelled,let self,self.look.background == name else { return }
            self.theme = result
            if self.look.photoHue != result.hue { self.look.photoHue = result.hue }
        }
    }
}
