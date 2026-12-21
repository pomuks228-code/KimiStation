import SwiftUI

/// Три состояния companion-приложения:
///  - `waiting`   — экран ожидания с единственной надписью «Поднеси телефон к Джарвис Станции»;
///  - `animating` — телефон поднесли к станции (вырос RSSI), проигрывается анимация появления формы;
///  - `drop`      — JARVIS DROP: WKWebView со страницей станции `http://<ip>:4444/`
///                  (адрес приходит по BLE вместе с рекламой станции; ручной адрес — запасной).
enum CompanionScreen {
    case waiting
    case animating
    case drop
}

struct ContentView: View {
    @StateObject private var ble = JarvisBLEManager()
    /// Общий браузер DROP: живёт всё время работы приложения, поэтому страница станции грузится
    /// в фоне сразу при открытии (пока идут ожидание и анимация), а после анимации открывается сразу.
    @StateObject private var dropBrowser = DropBrowserModel()
    @AppStorage("jarvisDropURL") private var dropURLString = ""
    @State private var screen: CompanionScreen = .waiting
    @State private var showSettings = false

    /// Адрес JARVIS DROP: сначала тот, что станция передала по BLE; ручной адрес из настроек — запасной.
    private var effectiveDropURLString: String {
        if let auto = ble.stationDropURL, !auto.isEmpty { return auto }
        return dropURLString
    }

    private var effectiveDropURL: URL? {
        dropValidURL(from: effectiveDropURLString)
    }

    var body: some View {
        ZStack {
            Color(red: 0.008, green: 0.012, blue: 0.031)
                .ignoresSafeArea()

            // Страница станции начинается грузиться сразу при открытии приложения, как только
            // появился адрес (из BLE или из запасных настроек). Пока идут ожидание и анимация,
            // WKWebView скрыт; в состоянии `.drop` показывается без анимации.
            DropWebView(model: dropBrowser)
                .ignoresSafeArea()
                .opacity(screen == .drop && effectiveDropURL != nil ? 1 : 0)
                .allowsHitTesting(screen == .drop && effectiveDropURL != nil)
                .accessibilityHidden(screen != .drop)

            if screen == .drop {
                DropScreen(
                    urlString: effectiveDropURLString,
                    loadState: dropBrowser.loadState,
                    stationName: ble.stationName,
                    onRetry: { dropBrowser.retry() },
                    onSettings: { showSettings = true },
                    onReplay: {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            screen = .animating
                        }
                    }
                )
            }

            switch screen {
            case .waiting:
                ProximityAnimationView(autoStart: false, onFinished: {})
                    .transition(.opacity)
            case .animating:
                ProximityAnimationView(
                    autoStart: true,
                    onFinished: {
                        // Если фоновая загрузка не удалась (например, до разрешения «Локальной
                        // сети»), пробуем ещё раз прямо перед открытием DROP. Переход на сайт —
                        // без SwiftUI-анимации: WKWebView уже в иерархии и обычно загружен,
                        // поэтому сайт открывается сразу.
                        dropBrowser.retryIfFailedOnPresent()
                        screen = .drop
                    }
                )
                .transition(.opacity)
            case .drop:
                EmptyView()
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            dropBrowser.prepare(url: effectiveDropURL)
            ble.start()
        }
        .onChange(of: effectiveDropURL) { newURL in
            dropBrowser.prepare(url: newURL)
        }
        // Анимация запускается только по подносу телефона к станции (рост RSSI), а не по самому
        // факту видимости станции при запуске приложения.
        .onChange(of: ble.approachCount) { count in
            guard count > 0, screen == .waiting else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                screen = .animating
            }
        }
        .onChange(of: screen) { newScreen in
            // Как только анимация запущена, дальнейшее сканирование не нужно.
            if newScreen != .waiting {
                ble.pauseScanning()
            }
        }
        .sheet(isPresented: $showSettings) {
            DropSettingsView(urlString: $dropURLString)
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
