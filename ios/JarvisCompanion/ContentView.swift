import SwiftUI

/// Три состояния companion-приложения:
///  - `waiting`   — экран ожидания с единственной надписью «Поднеси телефон к Джарвис Станции»;
///  - `animating` — станция найдена по BLE, проигрывается анимация появления формы;
///  - `drop`      — JARVIS DROP: WKWebView со страницей станции `http://<ip>:4444/`
///                  (адрес приходит по BLE вместе с рекламой станции; ручной адрес — запасной).
enum CompanionScreen {
    case waiting
    case animating
    case drop
}

struct ContentView: View {
    @StateObject private var ble = JarvisBLEManager()
    @AppStorage("jarvisDropURL") private var dropURLString = ""
    @State private var screen: CompanionScreen = .waiting
    @State private var showSettings = false

    /// Адрес JARVIS DROP: сначала тот, что станция передала по BLE; ручной адрес из настроек — запасной.
    private var effectiveDropURLString: String {
        if let auto = ble.stationDropURL, !auto.isEmpty { return auto }
        return dropURLString
    }

    var body: some View {
        ZStack {
            Color(red: 0.008, green: 0.012, blue: 0.031)
                .ignoresSafeArea()

            switch screen {
            case .waiting:
                ProximityAnimationView(autoStart: false, onFinished: {})
                    .transition(.opacity)
            case .animating:
                ProximityAnimationView(
                    autoStart: true,
                    onFinished: {
                        // Переход на сайт станции — без SwiftUI-анимации и без transition(.opacity):
                        // WKWebView не должен попадать под анимируемый переход, иначе экран
                        // может остаться чёрным.
                        screen = .drop
                    }
                )
                .transition(.opacity)
            case .drop:
                DropScreen(
                    urlString: effectiveDropURLString,
                    stationName: ble.stationName,
                    onReplay: {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            screen = .animating
                        }
                    },
                    onSettings: { showSettings = true }
                )
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            ble.start()
        }
        .onChange(of: ble.stationDetected) { detected in
            guard detected, screen == .waiting else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                screen = .animating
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
