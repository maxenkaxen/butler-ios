import MetalKit
import SwiftUI

/// Vart kameran tittar. Alla lägen delar samma himmel, så att den kan åka mellan dem.
struct SkyScene: Equatable {
    enum Place { case chat, new, voice, code, beach }
    var place = Place.chat
    /// Staden i chatten. Nil är huvudchatten, där himlen ligger över havet.
    var city: City?
    /// Hur långt sidomenyn är framdragen, 0 till 1.
    var menu: Double = 0
    /// Tangentbordet är uppe. Då lyfts horisonten så att staden inte göms bakom det.
    var typing = false
    /// Sant i en bots chatt. Stranden ligger då suddig bakom orden.
    var talking = false
    /// Vad som händer i Kod. Galaxen bakom byggs medan jobbet går.
    var work = Galaxy.Work.none
    /// Sant när Butlern tänker i Chatt. Då andas horisonten med en varm glöd.
    var thinking = false
    var splash: Beach.Splash?
    var orkan = false
    var windPull = 0.0

    var shore: Double { place == .beach ? 1 - menu : 0 }
    var talk: Double { place == .beach && talking ? 1 - menu : 0 }
    var northern: Double { place == .code ? 1 : 0 }
    var energy: Double {
        place == .chat && thinking ? 1 : 0
    }
    var pan: Double { -0.42 * menu }

    func pitch(_ light: Daylight) -> Double {
        let here: Double = switch place {
        case .new: 0.98
        case .voice: 1.10
        case .beach: 0.105
        case .code: typing ? 0.02 : 0.27
        case .chat: city == nil ? 0.50 + ((typing ? 0.03 : 0.245) - 0.50) * Double(light.view) : typing ? -0.03 : 0.134
        }
        return here + (0.86 - here) * menu
    }

    /// Hur mycket himlen tonas ner bakom texten.
    var dim: Double {
        let here: Double = place == .chat ? 1 : 0.35
        return here + (0.45 - here) * menu
    }
}

/// En kamera på en mjuk fjäder: den startar lugnt, landar lugnt och kan byta mål mitt i en rörelse.
struct Camera {
    struct Axis {
        var value: Double
        var speed = 0.0

        mutating func follow(_ target: Double, pace: Double, _ dt: Double) {
            speed += (pace * pace * (target - value) - 2 * pace * speed) * dt
            value += speed * dt
        }
    }

    var pitch = Axis(value: 0.9)
    var pan = Axis(value: 0)
    var dim = Axis(value: 0.35)
    var northern = Axis(value: 0)
    var shore = Axis(value: 0)
    var talk = Axis(value: 0)
    var energy = Axis(value: 0)

    mutating func move(to scene: SkyScene, light: Daylight, seconds: Double) {
        let pace = scene.menu > 0 ? 6.5 : scene.typing && (scene.place == .chat || scene.place == .code) ? 5 : 2.3
        let energyPace = scene.energy > energy.value ? 1.8 : 1.2
        var left = min(0.25, seconds)
        while left > 0 {
            let dt = min(left, 1 / 120)
            pitch.follow(scene.pitch(light), pace: pace, dt)
            pan.follow(scene.pan, pace: pace, dt)
            dim.follow(scene.dim, pace: pace, dt)
            northern.follow(scene.northern, pace: 10, dt)
            shore.follow(scene.shore, pace: 10, dt)
            talk.follow(scene.talk, pace: 6, dt)
            energy.follow(scene.energy, pace: energyPace, dt)
            left -= dt
        }
    }

    mutating func jump(to scene: SkyScene, light: Daylight) {
        pitch = Axis(value: scene.pitch(light))
        pan = Axis(value: scene.pan)
        dim = Axis(value: scene.dim)
        northern = Axis(value: scene.northern)
        shore = Axis(value: scene.shore)
        talk = Axis(value: scene.talk)
        energy = Axis(value: scene.energy)
    }

    /// Så högt att ingen del av staden syns. Då går den att byta.
    var aboveTown: Bool { pitch.value > 0.82 }
    func resting(at scene: SkyScene, light: Daylight) -> Bool {
        abs(pitch.value - scene.pitch(light)) < 0.001 && abs(pan.value - scene.pan) < 0.001 &&
            abs(pitch.speed) < 0.001 && abs(northern.value - scene.northern) < 0.001 &&
            abs(shore.value - scene.shore) < 0.001 && abs(talk.value - scene.talk) < 0.001 && abs(energy.value - scene.energy) < 0.001
    }
}

/// Fingret styr molnen ända tills det släpper. En godkänd gest ger en enda ljusvåg.
/// Ingen tidsstyrd återställning som kan råka avbryta nästa drag.
struct Cyclone {
    private(set) var amount = 0.0
    private(set) var angle = 0.0
    private(set) var light = 0.0
    private var center = 0.65
    private var wasOn = false
    private var age = 2.0
    private(set) var moving = false

    mutating func update(_ scene: SkyScene, seconds: Double, still: Bool) -> SIMD4<Float> {
        let dt = min(0.10, max(0, seconds))
        let allowed = scene.place == .new || scene.place == .chat || (scene.place == .beach && scene.talking)
        let active = allowed && scene.orkan
        let pull = allowed ? min(1, max(0, scene.windPull)) : 0
        let focus = scene.typing ? 0.706 : 0.59
        if active && !wasOn { age = 0 }
        if !active || still { age = 2 }
        wasOn = active
        age = min(2, age + dt)
        light = age < 1.65 ? pow(sin(.pi * pow(age / 1.65, 0.65)), 2) : 0
        let level = scene.place == .new ? 0.87 : 0.71
        let target = (active ? level + light * (1 - level) : pull * 0.92) * max(0, 1 - scene.menu)
        if still {
            angle = 0
            amount = target
            center = focus
        } else {
            if amount < 0.001 { center = focus }
            center += (focus - center) * (1 - exp(-6 * dt))
            let pace = pull > 0 ? 32.0 : active ? 13.0 : 7.0
            amount += (target - amount) * (1 - exp(-pace * dt))
            if amount < 0.001 && target == 0 { amount = 0 }
            if amount > 0 { angle += dt * (0.127 + 0.26 * pull + 1.46 * light) }
        }
        moving = !still && (abs(amount - target) > 0.009 || age < 1.65 || pull > 0)
        return SIMD4(Float(amount), Float(angle), Float(light), Float(center))
    }
}

/// Himlen som ligger längst bak i hela appen.
struct SkyView: UIViewRepresentable {
    let scene: SkyScene
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    func makeCoordinator() -> SkyRenderer? { SkyRenderer(source: skySource) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator?.device)
        view.delegate = context.coordinator
        view.colorPixelFormat = .bgra8Unorm
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.clearColor = MTLClearColor(red: 0.09, green: 0.2, blue: 0.34, alpha: 1)
        view.backgroundColor = UIColor(red: 0.09, green: 0.2, blue: 0.34, alpha: 1)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let active = phase == .active
        let changed = context.coordinator?.scene != scene || context.coordinator?.still != still
        let resumed = context.coordinator?.active != true && active
        context.coordinator?.scene = scene
        context.coordinator?.still = still
        context.coordinator?.active = active
        view.enableSetNeedsDisplay = still
        view.isPaused = !active || still
        context.coordinator?.clock(for: view, enabled: active && still)
        if active, still, changed || resumed { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: SkyRenderer?) {
        coordinator?.clock(for: view, enabled: false)
        view.isPaused = true
        view.delegate = nil
    }
}

/// Ritar himlen i två steg: luften och havet i låg upplösning, staden och stjärnorna i full skärpa.
@MainActor
final class SkyRenderer: NSObject, MTKViewDelegate {
    struct Values {
        var view = SIMD4<Float>() // bredd, höjd, tid, lutning
        var look = SIMD4<Float>() // panorering, nedtoning, stad, mark
        var mood = SIMD4<Float>() // natt, glöd, norrsken
        var zenith = SIMD4<Float>()
        var middle = SIMD4<Float>()
        var horizon = SIMD4<Float>()
        var lit = SIMD4<Float>()
        var shade = SIMD4<Float>()
        var town = SIMD4<Float>()
        var life = SIMD4<Float>() // byggt, ljusvåg, vila, hur mycket av Kod som syns
        var wind = SIMD4<Float>() // styrka, vridning, ljus, höjd
    }

    let device: MTLDevice
    var scene = SkyScene()
    var still = false
    var active = true
    private weak var stillView: MTKView?
    private var daylightTimer: Task<Void, Never>?

    /// En stillbild behöver bara förnyas när scenen eller dagsljuset ändras.
    func clock(for view: MTKView, enabled: Bool) {
        guard enabled else {
            daylightTimer?.cancel()
            daylightTimer = nil
            stillView = nil
            return
        }
        stillView = view
        guard daylightTimer == nil else { return }
        daylightTimer = Task { [weak view] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard let view else { return }
                view.setNeedsDisplay()
            }
        }
    }
    private let queue: MTLCommandQueue
    private let airPass: MTLRenderPipelineState
    private let townPass: MTLRenderPipelineState
    private let starPass: MTLRenderPipelineState
    private let stars: MTLBuffer
    private let blank: MTLTexture
    private var air: MTLTexture?
    private var camera: Camera?
    private var galaxy = Galaxy()
    private var cyclone = Cyclone()
    private var towns: [City: MTLTexture] = [:]
    private var loading: Set<City> = []
    private var shown: City?
    private var presence: Float = 0
    private let began = CACurrentMediaTime() - .random(in: 100...900)
    private var previous = CACurrentMediaTime()
    private var light = Daylight.at(Daylight.hour())
    private var lightAt = -Double.infinity

    init?(source: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: source, options: nil)
            func pass(_ name: String, _ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
                let pipeline = MTLRenderPipelineDescriptor()
                pipeline.vertexFunction = library.makeFunction(name: "whole")
                pipeline.fragmentFunction = library.makeFunction(name: name)
                pipeline.colorAttachments[0].pixelFormat = format
                return try device.makeRenderPipelineState(descriptor: pipeline)
            }
            airPass = try pass("air", .rgba16Float)
            townPass = try pass("town", .bgra8Unorm)
            let shine = MTLRenderPipelineDescriptor()
            shine.vertexFunction = library.makeFunction(name: "star")
            shine.fragmentFunction = library.makeFunction(name: "spark")
            // Stjärnornas ljus läggs på himlen.
            let light = shine.colorAttachments[0]
            light?.pixelFormat = .bgra8Unorm
            light?.isBlendingEnabled = true
            light?.sourceRGBBlendFactor = .one
            light?.destinationRGBBlendFactor = .one
            light?.sourceAlphaBlendFactor = .zero
            light?.destinationAlphaBlendFactor = .one
            starPass = try device.makeRenderPipelineState(descriptor: shine)
        } catch {
            print("HIMMEL \(error)")
            return nil
        }
        let empty = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let all = GalaxyStar.all
        guard let blank = device.makeTexture(descriptor: empty),
              let stars = device.makeBuffer(bytes: all, length: all.count * MemoryLayout<GalaxyStar>.stride) else { return nil }
        self.stars = stars
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        self.blank = blank
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if active && still { view.setNeedsDisplay() }
    }

    func draw(in view: MTKView) {
        let size = view.drawableSize
        guard active, size.width > 8, size.height > 8, let target = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime()
        let values = step(now, size: size)
        render(commands, to: target, size: size, values)
        commands.present(drawable)
        commands.commit()
        // Molnen driver långsamt och klarar sig med en lägre takt. Kameran får hela.
        let moving = camera.map { !$0.resting(at: scene, light: light) } ?? true
        let glow = cyclone.moving || (camera?.energy.value ?? 0) > 0.01 || scene.place == .code && galaxy.moving(scene.work)
        let info = ProcessInfo.processInfo
        let tired = info.isLowPowerModeEnabled || info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        guard !still else { return }
        let pace = moving ? (tired ? 60 : 120) : glow ? (tired ? 30 : 60) : tired ? 15 : 30
        let frames = cyclone.amount > 0.001 ? min(pace, tired ? 30 : 60) : pace
        if view.preferredFramesPerSecond != frames { view.preferredFramesPerSecond = frames }
    }

    /// Flyttar kameran, byter stad och räknar ut allt som skuggorna behöver.
    private func step(_ now: Double, size: CGSize) -> Values {
        let seconds = now - previous
        previous = now
        if now - lightAt > 5 {
            light = Daylight.at(Daylight.hour())
            lightAt = now
        }
        var camera = self.camera ?? Camera()
        if still { camera.jump(to: scene, light: light) } else { camera.move(to: scene, light: light, seconds: seconds) }
        self.camera = camera
        if still { galaxy.jump(to: scene.work, now: .now) } else { galaxy.follow(scene.work, now: .now, seconds: seconds) }

        if let city = scene.city { load(city) }
        if scene.city != shown, still || shown == nil || presence < 0.02 || camera.aboveTown {
            shown = scene.city
            presence = 0
        }
        let ready = shown.map { towns[$0] != nil } ?? false
        let wanted: Float = shown != nil && shown == scene.city && ready ? 1 : 0
        if still { presence = wanted }
        else { presence += (wanted - presence) * Float(1 - exp(-7 * min(0.25, seconds))) }

        var values = Values()
        values.view = SIMD4(Float(size.width), Float(size.height), Float(still ? 300 : now - began), Float(camera.pitch.value))
        let north = Float(camera.northern.value)
        let energy = Float(camera.energy.value)
        let shore = Float(camera.shore.value)
        let town = ready ? presence * (1 - north) * (1 - shore) : 0
        values.look = SIMD4(Float(camera.pan.value), Float(camera.dim.value), town, shown?.ground ?? 0)
        values.mood = SIMD4(light.night + (1 - light.night) * north, light.glow, north, energy)
        values.zenith = SIMD4(light.zenith, shore)
        values.middle = SIMD4(light.middle, Float(camera.talk.value))
        values.horizon = SIMD4(light.horizon, 0)
        values.lit = SIMD4(light.lit, 0)
        values.shade = SIMD4(light.shade, 0)
        if let splash = scene.splash, !still, now - splash.at < 2.4 {
            values.horizon.w = Float(splash.x)
            values.lit.w = Float(1 - splash.y)
            values.shade.w = Float(max(0, now - splash.at))
        }
        values.town = SIMD4(light.town, 0)
        values.life = Self.life(galaxy, shown: north * (1 - shore))
        values.wind = cyclone.update(scene, seconds: seconds, still: still)
        return values
    }

    private static func life(_ galaxy: Galaxy, shown: Float) -> SIMD4<Float> {
        SIMD4(Float(galaxy.growth), Float(galaxy.wave), Float(galaxy.rest), shown)
    }

    /// Kod-himlen som bild, för testerna.
    func picture(of galaxy: Galaxy, width: Int, height: Int) -> UIImage? {
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        format.usage = [.renderTarget, .shaderRead]
        format.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: format), let commands = queue.makeCommandBuffer() else { return nil }
        let target = MTLRenderPassDescriptor()
        target.colorAttachments[0].texture = texture
        target.colorAttachments[0].loadAction = .clear
        target.colorAttachments[0].storeAction = .store
        let size = CGSize(width: width, height: height)
        var values = Values()
        values.view = SIMD4(Float(width), Float(height), 300, 0.27)
        values.look = SIMD4(0, 0.35, 0, 0)
        values.mood = SIMD4(1, 0, 1, 0)
        values.life = Self.life(galaxy, shown: 1)
        render(commands, to: target, size: size, values)
        commands.commit()
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let order = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: order), provider: data,
                                  decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }

    private func render(_ commands: MTLCommandBuffer, to target: MTLRenderPassDescriptor, size: CGSize, _ values: Values) {
        var values = values
        let (w, h) = (max(8, Int(size.width * 0.42)), max(8, Int(size.height * 0.42)))
        if air?.width != w || air?.height != h {
            let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            format.usage = [.renderTarget, .shaderRead]
            format.storageMode = .private
            air = device.makeTexture(descriptor: format)
        }
        guard let air else { return }
        let first = MTLRenderPassDescriptor()
        first.colorAttachments[0].texture = air
        first.colorAttachments[0].loadAction = .dontCare
        first.colorAttachments[0].storeAction = .store
        if let encoder = commands.makeRenderCommandEncoder(descriptor: first) {
            encoder.setRenderPipelineState(airPass)
            encoder.setFragmentBytes(&values, length: MemoryLayout<Values>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        if let encoder = commands.makeRenderCommandEncoder(descriptor: target) {
            encoder.setRenderPipelineState(townPass)
            encoder.setFragmentBytes(&values, length: MemoryLayout<Values>.stride, index: 0)
            encoder.setFragmentTexture(air, index: 0)
            encoder.setFragmentTexture(shown.flatMap { towns[$0] } ?? blank, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if values.life.w > 0.002 {
                encoder.setRenderPipelineState(starPass)
                encoder.setVertexBytes(&values, length: MemoryLayout<Values>.stride, index: 0)
                encoder.setVertexBuffer(stars, offset: 0, index: 1)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: GalaxyStar.all.count)
            }
            encoder.endEncoding()
        }
    }

    // MARK: Städerna

    private func load(_ city: City) {
        guard towns[city] == nil, !loading.contains(city) else { return }
        loading.insert(city)
        let (device, queue) = (device, queue)
        Task {
            let texture = await Task.detached(priority: .userInitiated) { Self.texture(city, device: device, queue: queue) }.value
            loading.remove(city)
            guard let texture else { return }
            // Varje stad tar ungefär 16 MB, så bara den som syns och den nya är kvar.
            towns = towns.filter { $0.key == shown }
            towns[city] = texture
            if scene.city == city { stillView?.setNeedsDisplay() }
        }
    }

    nonisolated static func texture(_ city: City, device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        guard let url = Bundle.main.url(forResource: city.rawValue, withExtension: "webp"),
              let image = UIImage(contentsOfFile: url.path)?.cgImage else { return nil }
        let (w, h) = (image.width, image.height)
        guard let context = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        guard let pixels = context.data, let texture = device.makeTexture(descriptor: format) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
        // De mindre stegen används när staden ska vara suddig bakom texten.
        guard let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return texture
    }
}
