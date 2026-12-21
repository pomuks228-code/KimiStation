import SwiftUI
import WebKit

/// Экран JARVIS DROP внутри приложения.
///
/// Станция хостит страницу DROP сама — `http://<ip>:4444/` (Android-приложение, `DropServer`).
/// Адрес станция передаёт по BLE в manufacturer data рекламы; `JarvisBLEManager` разбирает его
/// в `stationDropURL`, и `ContentView` подставляет сюда автоматически. Ручной адрес из настроек —
/// запасной вариант (например, если станция ещё не обновилась или BLE-данные не пришли).
/// Если адреса нет совсем, показывается подсказка проверить общую Wi‑Fi-сеть.
struct DropScreen: View {
    let urlString: String
    let stationName: String
    let onReplay: () -> Void
    let onSettings: () -> Void

    private var validURL: URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }

    var body: some View {
        ZStack {
            Color(red: 0.008, green: 0.012, blue: 0.031)
                .ignoresSafeArea()

            if let url = validURL {
                DropWebView(url: url)
                    .ignoresSafeArea(.container, edges: .bottom)
            } else {
                notConfiguredView
            }
        }
        .overlay(alignment: .top) {
            topBar
        }
    }

    private var subtitle: String {
        let station = stationName.isEmpty ? "Jarvis Station" : stationName
        if let url = validURL, let host = url.host, !host.isEmpty {
            let address = url.port.map { "\(host):\($0)" } ?? host
            return "\(station) · \(address)"
        }
        return station
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("JARVIS DROP")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer()
            Button(action: onReplay) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Повторить анимацию")
            Button(action: onSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Настройки адреса JARVIS DROP")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.04, green: 0.06, blue: 0.11).opacity(0.82))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var notConfiguredView: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(Color(red: 0.33, green: 0.73, blue: 1.0))
                .padding(.bottom, 2)

            Text("Станция не передала адрес JARVIS DROP")
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            Text("Обычно адрес сайта станции приходит по Bluetooth вместе с сигналом «поднеси телефон» — и страница JARVIS DROP открывается сама. Проверь, что iPhone и станция подключены к одной сети Wi‑Fi, и поднеси телефон к станции ещё раз. Если адрес станции известен, его можно указать вручную.")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.horizontal, 8)

            VStack(spacing: 10) {
                Button(action: onSettings) {
                    Text("Указать адрес вручную")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Color(red: 0.45, green: 0.78, blue: 1.0))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Button(action: onReplay) {
                    Text("Повторить анимацию")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 28)
        .padding(.top, 56)
        .frame(maxWidth: 460)
    }
}

/// WKWebView-обёртка для страницы JARVIS DROP.
struct DropWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.008, green: 0.012, blue: 0.031, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 0.008, green: 0.012, blue: 0.031, alpha: 1)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if webView.url?.absoluteString != url.absoluteString {
            webView.load(URLRequest(url: url))
        }
    }
}

/// Настройки адреса JARVIS DROP.
struct DropSettingsView: View {
    @Binding var urlString: String
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("http://192.168.31.228:4444/", text: $draft)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .foregroundColor(.white)
                } header: {
                    Text("Адрес JARVIS DROP (запасной)")
                } footer: {
                    Text("Обычно адрес не нужен: станция сама передаёт его по Bluetooth, и открывается её страница http://<ip>:4444/. Ручной адрес используется, только если станция адрес не передала. Указывай полный адрес со схемой http:// (например, http://192.168.31.228:4444/). iPhone и станция должны быть в одной сети Wi‑Fi.")
                }

                Section {
                    Button("Сохранить") {
                        urlString = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        dismiss()
                    }
                    .foregroundColor(Color(red: 0.45, green: 0.78, blue: 1.0))

                    Button("Очистить адрес") {
                        draft = ""
                        urlString = ""
                    }
                    .foregroundColor(.red.opacity(0.85))
                }
            }
            .navigationTitle("JARVIS DROP")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .onAppear { draft = urlString }
        }
        .preferredColorScheme(.dark)
    }
}
