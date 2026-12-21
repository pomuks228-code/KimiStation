import SwiftUI
import WebKit

/// Ошибка загрузки страницы станции в WKWebView.
struct DropWebFailure {
    /// Понятное описание для пользователя.
    let summary: String
    /// Технические детали для диагностики: домен, код, исходное описание.
    let technical: String
}

/// События WKWebView для экрана JARVIS DROP.
enum DropWebEvent {
    case loaded
    case failed(DropWebFailure)
}

/// Состояние загрузки страницы станции.
private enum DropLoadState {
    case loading
    case loaded
    case failed(DropWebFailure)
}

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

    @State private var loadState: DropLoadState = .loading
    @State private var reloadToken = 0
    @Environment(\.openURL) private var openURL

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
                // Сайт станции открывается на весь экран: без верхней панели и без отступов
                // под статус-бар и «домашнюю» полоску.
                DropWebView(
                    url: url,
                    reloadToken: reloadToken,
                    onEvent: handleWebEvent
                )
                .ignoresSafeArea()

                switch loadState {
                case .loading:
                    loadingOverlay(url: url)
                case .failed(let failure):
                    failureOverlay(url: url, failure: failure)
                case .loaded:
                    EmptyView()
                }
            } else {
                notConfiguredView
            }
        }
        .statusBarHidden(validURL != nil)
        .modifier(PersistentOverlaysModifier(hidden: validURL != nil))
        .onChange(of: urlString) { _ in
            loadState = .loading
            reloadToken += 1
        }
    }

    private func handleWebEvent(_ event: DropWebEvent) {
        switch event {
        case .loaded:
            loadState = .loaded
        case .failed(let failure):
            loadState = .failed(failure)
        }
    }

    private func retry() {
        loadState = .loading
        reloadToken += 1
    }

    private func openInSafari(_ url: URL) {
        openURL(url)
    }

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    // MARK: - Загрузка

    private func loadingOverlay(url: URL) -> some View {
        VStack(spacing: 16) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                .scaleEffect(1.15)

            Text("Открываю JARVIS DROP…")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.white.opacity(0.92))

            Text(url.absoluteString)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundColor(Color(red: 0.55, green: 0.8, blue: 1.0).opacity(0.9))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 24)

            Text("Если страница не откроется за 10 секунд, появится причина и кнопка «Повторить».")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.45))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Text("Jarvis Companion \(appVersionText)")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.008, green: 0.012, blue: 0.031).ignoresSafeArea())
    }

    // MARK: - Ошибка загрузки

    private func failureOverlay(url: URL, failure: DropWebFailure) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 42, weight: .light))
                    .foregroundColor(Color(red: 1.0, green: 0.72, blue: 0.45))
                    .padding(.bottom, 2)

                Text("Страница станции не открылась")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)

                Text(failure.summary)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.86))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)

                Text(url.absoluteString)
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundColor(Color(red: 0.55, green: 0.8, blue: 1.0))
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)

                Text(failure.technical)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .padding(.horizontal, 6)

                VStack(alignment: .leading, spacing: 8) {
                    hintRow("1. iPhone и станция должны быть в одной сети Wi‑Fi.")
                    hintRow("2. Настройки → Jarvis Companion → «Локальная сеть» — включить.")
                    hintRow("3. Если не помогло — открой этот адрес в Safari кнопкой ниже.")
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(spacing: 10) {
                    primaryButton("Повторить") { retry() }
                    secondaryButton("Открыть в Safari") { openInSafari(url) }
                    secondaryButton("Указать адрес вручную") { onSettings() }
                }
                .padding(.top, 4)

                Text("Jarvis Companion \(appVersionText) · станция: \(stationName)")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 22)
            .padding(.top, 64)
            .padding(.bottom, 36)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.008, green: 0.012, blue: 0.031).ignoresSafeArea())
    }

    private func hintRow(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(.white.opacity(0.72))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Кнопки

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color(red: 0.45, green: 0.78, blue: 1.0))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white.opacity(0.88))
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Нет адреса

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

/// `.persistentSystemOverlays` есть только с iOS 16. На iOS 15 оставляем системные элементы как есть
/// (статус-бар всё равно скрывается через `.statusBarHidden`).
private struct PersistentOverlaysModifier: ViewModifier {
    let hidden: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.persistentSystemOverlays(hidden ? .hidden : .automatic)
        } else {
            content
        }
    }
}

/// WKWebView-обёртка для страницы JARVIS DROP: сообщает о загрузке, ошибках, HTTP-статусе и таймауте.
struct DropWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    let onEvent: (DropWebEvent) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.008, green: 0.012, blue: 0.031, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 0.008, green: 0.012, blue: 0.031, alpha: 1)
        // Страница DROP рисуется от края до края (viewport-fit=cover, тёмный фон под статус-баром).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        context.coordinator.load(url: url, token: reloadToken, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastURL != url || context.coordinator.lastToken != reloadToken {
            context.coordinator.load(url: url, token: reloadToken, in: webView)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: DropWebView
        private(set) var lastURL: URL?
        private(set) var lastToken = -1
        private var awaitingFinish = false
        private var timeoutWork: DispatchWorkItem?

        private static let loadTimeout: TimeInterval = 10.0

        init(_ parent: DropWebView) {
            self.parent = parent
        }

        func load(url: URL, token: Int, in webView: WKWebView) {
            lastURL = url
            lastToken = token
            awaitingFinish = true
            scheduleTimeout(url: url, webView: webView)
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            webView.load(request)
        }

        // MARK: Таймаут

        private func scheduleTimeout(url: URL, webView: WKWebView) {
            timeoutWork?.cancel()
            let work = DispatchWorkItem { [weak self, weak webView] in
                guard let self, let webView, self.awaitingFinish else { return }
                self.awaitingFinish = false
                self.timeoutWork = nil
                webView.stopLoading()
                self.parent.onEvent(.failed(DropWebFailure(
                    summary: "Станция не ответила за 10 секунд.",
                    technical: "timeout 10s · \(url.absoluteString)"
                )))
            }
            timeoutWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadTimeout, execute: work)
        }

        private func cancelTimeout() {
            timeoutWork?.cancel()
            timeoutWork = nil
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            awaitingFinish = false
            cancelTimeout()
            parent.onEvent(.loaded)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if navigationResponse.isForMainFrame,
               let http = navigationResponse.response as? HTTPURLResponse,
               http.statusCode >= 400 {
                awaitingFinish = false
                cancelTimeout()
                decisionHandler(.cancel)
                parent.onEvent(.failed(DropWebFailure(
                    summary: "Станция ответила ошибкой HTTP \(http.statusCode).",
                    technical: "HTTP \(http.statusCode) · \(http.url?.absoluteString ?? lastURL?.absoluteString ?? "")"
                )))
                return
            }
            decisionHandler(.allow)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            awaitingFinish = false
            cancelTimeout()
            parent.onEvent(.failed(DropWebFailure(
                summary: "Процесс отображения страницы завершился. Нажми «Повторить».",
                technical: "webContentProcessDidTerminate · \(lastURL?.absoluteString ?? "")"
            )))
        }

        private func handleFailure(_ error: Error) {
            let ns = error as NSError
            // -999 (NSURLErrorCancelled) приходит при повторной загрузке/остановке — не показываем.
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
            guard awaitingFinish else { return }
            awaitingFinish = false
            cancelTimeout()
            parent.onEvent(.failed(Self.makeFailure(from: ns)))
        }

        private static func makeFailure(from ns: NSError) -> DropWebFailure {
            let technical = "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
            guard ns.domain == NSURLErrorDomain else {
                return DropWebFailure(
                    summary: "Страница станции не загрузилась: \(ns.localizedDescription)",
                    technical: technical
                )
            }
            let summary: String
            switch ns.code {
            case NSURLErrorTimedOut:
                summary = "Станция не ответила вовремя."
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                 NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet,
                 NSURLErrorDNSLookupFailed, NSURLErrorInternationalRoamingOff,
                 NSURLErrorDataNotAllowed:
                summary = "Не удалось подключиться к станции. Проверь Wi‑Fi и доступ к локальной сети."
            case NSURLErrorAppTransportSecurityRequiresSecureConnection:
                summary = "iOS заблокировала HTTP-запрос к станции (ATS)."
            default:
                summary = "Страница станции не загрузилась: \(ns.localizedDescription)"
            }
            return DropWebFailure(summary: summary, technical: technical)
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
