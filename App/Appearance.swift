import SwiftUI
import PhotosUI
import ImageIO

func thumbnail(_ url: URL, size: Int) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
    return resized(source,size:size)
}
func resized(_ source: CGImageSource,size:Int) -> UIImage? {
    let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                   kCGImageSourceCreateThumbnailWithTransform:true,
                   kCGImageSourceThumbnailMaxPixelSize:size] as CFDictionary
    guard let img = CGImageSourceCreateThumbnailAtIndex(source,0,options) else { return nil }
    return UIImage(cgImage:img)
}
struct Wallpaper: View {
    let name: String
    let size: Int
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors:[blue,.indigo,ink],startPoint:.topTrailing,endPoint:.bottomLeading)
                if let image {
                    Image(uiImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height)
                } else {
                    Image(systemName:"sunrise.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.35)).padding()
                }
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
        }.task(id:name) {
            guard !name.isEmpty else { image = nil; return }
            let pic = await Task.detached { thumbnail(media(name),size:size) }.value
            if !Task.isCancelled { image = pic }
        }
    }
}
struct ClockPanel: View {
    @EnvironmentObject var store: Store
    var height: CGFloat = 300
    var body: some View {
        let look = store.look
        TabView(selection:$store.look.background) {
            ForEach(store.backgrounds.isEmpty ? [""] : store.backgrounds,id:\.self) { name in
                Wallpaper(name:name,size:1240).tag(name)
            }
        }.tabViewStyle(.page(indexDisplayMode:.never)).frame(height:height)
        .overlay {
            LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom).allowsHitTesting(false)
        }.overlay(alignment:.bottomLeading) {
            TimelineView(.everyMinute) { ctx in
                VStack(alignment:.leading,spacing:2) {
                    Text(ctx.date,format:.dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits))
                        .font(look.font(height > 200 ? 77 : 55)).foregroundStyle(store.look.color).lineLimit(1).minimumScaleFactor(0.55)
                    Text(ctx.date,format:.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier:"ru_RU")))
                        .font(.system(size:17,weight:.medium,design:look.design))
                }.padding(20).shadow(radius:4)
            }.allowsHitTesting(false)
        }.clipShape(RoundedRectangle(cornerRadius:28))
        if store.backgrounds.count > 1 {
            HStack(spacing:5) {
                if store.backgrounds.count <= 12 {
                    ForEach(store.backgrounds,id:\.self) { path in
                        Capsule().fill(.white.opacity(path == look.background ? 1 : 0.3)).frame(width:path == look.background ? 18 : 6,height:6)
                    }
                } else {
                    Text("\((store.backgrounds.firstIndex(of:look.background) ?? 0)+1) / \(store.backgrounds.count)").font(.caption)
                }
            }
        }
    }
}
struct Appearance: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var picks = [PhotosPickerItem]()
    @State private var removing = false
    @State private var importing = false
    @State private var error = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:16) {
                    ClockPanel(height:170)
                    ScrollView(.horizontal,showsIndicators:false) {
                        LazyHStack(spacing:10) {
                            PhotosPicker(selection:$picks,maxSelectionCount:12,matching:.images) {
                                Image(systemName:"plus").font(.title2).frame(width:64,height:64).glassEffect(.regular.interactive(),in:RoundedRectangle(cornerRadius:14))
                            }.disabled(importing)
                            ForEach(store.backgrounds,id:\.self) { name in
                                Button { store.look.background = name } label: {
                                    Wallpaper(name:name,size:200).frame(width:64,height:64).clipShape(RoundedRectangle(cornerRadius:14))
                                        .overlay(RoundedRectangle(cornerRadius:14).stroke(store.look.background == name ? store.theme.accent : Color.clear,lineWidth:3))
                                }.accessibilityLabel("Выбрать фон")
                            }
                        }.padding(3)
                    }
                    if importing { ProgressView() }
                    VStack(alignment:.leading,spacing:14) {
                    HStack {
                        Label("Стиль часов",systemImage:"textformat").font(.headline)
                        Spacer()
                        Circle().fill(store.theme.accent).frame(width:12,height:12)
                        Text("Автоцвет").font(.caption.weight(.medium)).foregroundStyle(store.theme.accent)
                    }
                    HStack {
                        ForEach(0..<4,id:\.self) { i in
                            Button { store.look.face = i } label: {
                                Text("Aa").font(ClockLook(face:i).font(25)).foregroundStyle(.white)
                                    .frame(maxWidth:.infinity,minHeight:48).background(store.look.face == i ? store.theme.solid : .black.opacity(0.22),in:RoundedRectangle(cornerRadius:14))
                                    .overlay(RoundedRectangle(cornerRadius:14).stroke(store.look.face == i ? store.theme.accent : .clear,lineWidth:1.5))
                            }
                        }
                    }
                    Picker("Начертание",selection:$store.look.bold) {
                        Text("Тонкий").tag(false)
                        Text("Жирный").tag(true)
                    }.pickerStyle(.segmented)
                    }.padding(16).glassPanel()
                    if !store.look.background.isEmpty {
                        Button(role:.destructive) { removing = true } label: { Label("Удалить фон",systemImage:"trash").font(.subheadline) }.buttonStyle(.glass).disabled(importing)
                    }
                    if store.hasWidget {
                        VStack(alignment:.leading,spacing:10) {
                            Label("Виджеты",systemImage:"square.grid.2x2").font(.headline)
                            Text(store.widgetIssue.isEmpty ? "Подготовка данных…" : store.widgetIssue).font(.footnote)
                            Text("Обновление автоматическое").font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding().glassPanel()
                    }
                }.padding()
            }.photoSurface().navigationTitle("Оформление").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
        .confirmationDialog("Удалить фон из Wake Up?",isPresented:$removing) {
            Button("Удалить",role:.destructive) {
                do { try files.removeItem(at:media(store.look.background)); store.reloadPhotos() }
                catch { self.error = error.localizedDescription }
            }
        }
        .onChange(of:picks) { _,items in
            guard !items.isEmpty else { return }
            importing = true
            Task {
                defer { importing = false; picks = [] }
                for item in items {
                    do {
                        guard let data = try await item.loadTransferable(type:Data.self) else { throw issue("Не удалось загрузить фото") }
                        let name = "wall-" + UUID().uuidString + ".jpg"
                        try await Task.detached {
                            guard let source = CGImageSourceCreateWithData(data as CFData,nil),
                                  let bytes = resized(source,size:2000)?.jpegData(compressionQuality:0.9) else { throw issue("Не удалось открыть фото") }
                            try bytes.write(to:media(name),options:.atomic)
                        }.value
                        store.reloadPhotos()
                        store.look.background = name
                    } catch { self.error = error.localizedDescription }
                }
            }
        }.alert("Фон",isPresented:Binding(get:{!error.isEmpty},set:{_ in error = ""})) { Button("Закрыть") {} } message: { Text(error) }
    }
}
