import SwiftUI

/// Нативная SwiftUI-версия утверждённой анимации `jarvis_companion_animation_v3.html`.
///
/// Экран ожидания: звёздное поле и единственная надпись «Поднеси телефон к Джарвис Станции».
/// При обнаружении станции надпись уходит вверх и растворяется, у верхнего края (у «чёлки»
/// iPhone XR) появляется синяя светящаяся органическая форма, задерживается наверху, плавно
/// летит в центр, затем начинает мягко «дышать». После этого вызывается `onFinished`, и
/// `ContentView` плавно показывает экран JARVIS DROP (WKWebView).
struct ProximityAnimationView: View {
    /// Если true — анимация запускается сама (станция уже обнаружена). Иначе показывается
    /// только экран ожидания.
    let autoStart: Bool
    /// Вызывается после завершения полёта и короткой паузы, когда можно открывать JARVIS DROP.
    let onFinished: () -> Void

    @State private var started = false
    @State private var settled = false
    @State private var promptVisible = true
    @State private var blobVisible = false
    @State private var blobOffsetY: CGFloat = 0
    @State private var blobScale: CGFloat = 1
    @State private var blobRotation: Double = 0
    @State private var floating = false
    @State private var finished = false

    private let stars = ProximityStars.all

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let blobW = min(max(142, w * 0.41), 178)
            let blobH = blobW / 1.3

            ZStack {
                Color(red: 0.008, green: 0.012, blue: 0.031)
                    .ignoresSafeArea()

                // Мягкое радиальное свечение фона, как в CSS-прототипе.
                RadialGradient(
                    colors: [
                        Color(red: 0.047, green: 0.094, blue: 0.192).opacity(0.16),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: max(w, h) * 0.52
                )
                .ignoresSafeArea()

                ForEach(stars) { star in
                    StarView(star: star, started: started, canvas: geo.size)
                }

                Text("Поднеси телефон\nк Джарвис Станции")
                    .font(.system(size: min(max(26, w * 0.073), 35), weight: .bold))
                    .tracking(-0.8)
                    .multilineTextAlignment(.center)
                    .foregroundColor(Color(red: 0.96, green: 0.965, blue: 0.98))
                    .frame(width: min(w * 0.88, 430))
                    .opacity(promptVisible ? 1 : 0)
                    .offset(y: promptVisible ? 0 : -h * 0.07)
                    .animation(.easeInOut(duration: 0.42), value: promptVisible)
                    .allowsHitTesting(false)

                JarvisBlobView()
                    .frame(width: blobW, height: blobH)
                    .scaleEffect(blobScale)
                    .rotationEffect(.degrees(blobRotation))
                    .offset(y: blobOffsetY + (floating ? -8 : 0))
                    .opacity(blobVisible ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
            .onAppear {
                // Исходное состояние формы до старта: маленькая точка над верхним краем экрана.
                blobOffsetY = -h * 0.48
                blobScale = 0.045
                blobRotation = -12
                guard autoStart else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    startSequence(height: h)
                }
            }
        }
        .ignoresSafeArea()
    }

    /// Тайминг повторяет CSS-кейфрейм `smoothFlight` (2.75 с) и `gentleFloat` (5.2 с).
    private func startSequence(height h: CGFloat) {
        guard !started else { return }
        started = true
        promptVisible = false

        // 0% -> 9%: форма проявляется у верхнего края рядом с вырезом.
        withAnimation(.easeOut(duration: 0.25)) {
            blobVisible = true
            blobOffsetY = -h * 0.47
            blobScale = 0.12
            blobRotation = -5
        }

        // 9% -> 33%: задержка наверху (~0.66 с), затем плавный полёт в центр (1.84 с).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.91) {
            withAnimation(.timingCurve(0.2, 0.72, 0.18, 1, duration: 1.84)) {
                blobOffsetY = 0
                blobScale = 1
                blobRotation = 0
            }
        }

        // 2.8 с: форма «успокоилась» и начинает мягко плавать в центре.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            settled = true
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                floating = true
                blobRotation = 3
                blobScale = 1.025
            }
        }

        // Даём форме немного поплавать и плавно переходим к JARVIS DROP.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            guard !finished else { return }
            finished = true
            onFinished()
        }
    }
}

// MARK: - Звёздное поле

private struct Star: Identifiable {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let dx: CGFloat
    let dy: CGFloat
    let size: CGFloat
    let opacity: Double
    let twinkle: Double
    let delay: Double
}

/// Детерминированный генератор звёзд: тот же LCG и тот же порядок вызовов, что в HTML-прототипе
/// (`seed = 12021926`, `seed = seed * 1664525 + 1013904223 mod 2^32`), поэтому картинка совпадает.
private enum ProximityStars {
    static let all: [Star] = {
        var seed: UInt32 = 12021926
        func random() -> Double {
            seed = seed &* 1664525 &+ 1013904223
            return Double(seed) / 4294967296.0
        }

        var result: [Star] = []
        for index in 0..<38 {
            let x = random() * 100
            let y = random() * 100
            let dx = (x - 50) * (0.18 + random() * 0.18)
            let dy = (y - 50) * (0.18 + random() * 0.18)
            let size = 1 + random() * 2.1
            let opacity = 0.25 + random() * 0.48
            let twinkle = 3.4 + random() * 4.8
            let delay = -random() * 6
            result.append(
                Star(
                    id: index,
                    x: CGFloat(x / 100),
                    y: CGFloat(y / 100),
                    dx: CGFloat(dx / 100),
                    dy: CGFloat(dy / 100),
                    size: CGFloat(size),
                    opacity: opacity,
                    twinkle: twinkle,
                    delay: delay
                )
            )
        }
        return result
    }()
}

private struct StarView: View {
    let star: Star
    let started: Bool
    let canvas: CGSize

    @State private var twinkleOn = false

    var body: some View {
        Circle()
            .fill(Color(red: 0.773, green: 0.667, blue: 0.263))
            .frame(width: max(1, star.size), height: max(1, star.size))
            .shadow(color: Color(red: 0.886, green: 0.745, blue: 0.263).opacity(0.34), radius: 2.5)
            .opacity(star.opacity * (twinkleOn ? 1.0 : 0.55))
            .position(x: star.x * canvas.width, y: star.y * canvas.height)
            .offset(
                x: started ? star.dx * canvas.width : 0,
                y: started ? star.dy * canvas.height : 0
            )
            .scaleEffect(started ? 0.6 : 1.0)
            .animation(
                .timingCurve(0.16, 0.72, 0.25, 1, duration: 1.05).delay(0.48),
                value: started
            )
            .onAppear {
                // Отрицательную задержку CSS заменяем разными фазами мерцания.
                twinkleOn = star.id % 2 == 0
                let phase = abs(star.delay) * 0.15
                let animation = Animation
                    .easeInOut(duration: star.twinkle)
                    .repeatForever(autoreverses: true)
                    .delay(phase)
                withAnimation(animation) {
                    twinkleOn.toggle()
                }
            }
    }
}

// MARK: - Синяя светящаяся форма

/// Органическая капсула, приближающая CSS-форму
/// `border-radius: 58% 42% 39% 61% / 46% 43% 57% 54%`.
struct BlobShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let x0 = rect.minX
        let y0 = rect.minY
        var p = Path()
        p.move(to: CGPoint(x: x0 + w * 0.50, y: y0))
        p.addCurve(
            to: CGPoint(x: x0 + w, y: y0 + h * 0.46),
            control1: CGPoint(x: x0 + w * 0.80, y: y0),
            control2: CGPoint(x: x0 + w, y: y0 + h * 0.18)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.61, y: y0 + h),
            control1: CGPoint(x: x0 + w, y: y0 + h * 0.75),
            control2: CGPoint(x: x0 + w * 0.86, y: y0 + h)
        )
        p.addCurve(
            to: CGPoint(x: x0, y: y0 + h * 0.54),
            control1: CGPoint(x: x0 + w * 0.36, y: y0 + h),
            control2: CGPoint(x: x0, y: y0 + h * 0.80)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.50, y: y0),
            control1: CGPoint(x: x0, y: y0 + h * 0.20),
            control2: CGPoint(x: x0 + w * 0.22, y: y0)
        )
        p.closeSubpath()
        return p
    }
}

struct JarvisBlobView: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let radius = max(w, h)

            ZStack {
                // Внешнее голубое свечение.
                BlobShape()
                    .fill(Color(red: 0.14, green: 0.50, blue: 1.0).opacity(0.36))
                    .frame(width: w * 0.94, height: h * 0.94)
                    .blur(radius: 20)

                // Основной объём: блик сверху-слева, глубокий синий снизу-справа.
                BlobShape()
                    .fill(
                        RadialGradient(
                            gradient: Gradient(colors: [
                                Color(red: 0.40, green: 0.80, blue: 1.0),
                                Color(red: 0.33, green: 0.73, blue: 1.0),
                                Color(red: 0.15, green: 0.54, blue: 0.96),
                                Color(red: 0.08, green: 0.35, blue: 0.80),
                                Color(red: 0.035, green: 0.14, blue: 0.37),
                                Color(red: 0.024, green: 0.075, blue: 0.20)
                            ]),
                            center: UnitPoint(x: 0.36, y: 0.26),
                            startRadius: 1,
                            endRadius: radius * 0.82
                        )
                    )
                    .frame(width: w, height: h)

                // Мягкий блик-«облако» в верхней левой части.
                Ellipse()
                    .fill(Color.white.opacity(0.42))
                    .frame(width: w * 0.46, height: h * 0.26)
                    .blur(radius: 8)
                    .rotationEffect(.degrees(-17))
                    .offset(x: -w * 0.12, y: -h * 0.22)

                // Яркое точечное пятно света.
                Ellipse()
                    .fill(Color(red: 0.92, green: 0.98, blue: 1.0).opacity(0.78))
                    .frame(width: w * 0.24, height: h * 0.12)
                    .blur(radius: 5)
                    .rotationEffect(.degrees(-29))
                    .offset(x: -w * 0.20, y: -h * 0.26)
            }
            .frame(width: w, height: h)
            .shadow(color: Color(red: 0.37, green: 0.73, blue: 1.0).opacity(0.42), radius: 10)
            .shadow(color: Color(red: 0.14, green: 0.50, blue: 1.0).opacity(0.32), radius: 26)
            .shadow(color: Color(red: 0.0, green: 0.33, blue: 1.0).opacity(0.22), radius: 52)
        }
    }
}
