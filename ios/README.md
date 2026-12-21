# Jarvis Companion (iOS)

Нативное iOS-приложение-компаньон для «Станции Джарвис» (этап 8 плана). Написано на SwiftUI + CoreBluetooth, проект для Xcode генерируется через [XcodeGen](https://github.com/yonaskolb/XcodeGen) из `project.yml`.

> **Статус проверки.** Исходники написаны и вычитаны вручную, но **не собирались и не запускались**: в окружении разработки Windows без Xcode и macOS. Сборка выполняется на macOS или в GitHub Actions (`.github/workflows/ios-build.yml`). Поведение на реальном iPhone XR тоже не проверялось (включая приём адреса JARVIS DROP из BLE-рекламы станции).

## Что делает приложение

1. **Экран ожидания** — звёздное поле и единственная надпись «Поднеси телефон к Джарвис Станции».
2. **Поиск станции по BLE (Central)** — сканирует рекламу с сервисным UUID `6B1A0002-5C3E-4E0A-9F6D-4A5247495354` (его рекламирует Android-приложение, `PresenceManager`/`JarvisUuids.STATION_SERVICE`). Дополнительно допускается совпадение по имени, содержащему `jarvis`.
   - В manufacturer data той же рекламы станция передаёт адрес своего сайта JARVIS DROP: company ID `0x4A56` (в эфире little-endian `56 4A`) + 6 байт `[port hi, port lo, ip0, ip1, ip2, ip3]`. `JarvisBLEManager` разбирает их в `stationDropURL` (`http://<ip>:<port>/`, обычно `http://192.168.31.228:4444/`).
   - Если manufacturer data не поместились в основной пакет, Android переносит их в scan response; iOS отдаёт их в том же словаре `advertisementData`, поэтому парсер работает в обоих случаях. Если адрес так и не пришёл за 8 секунд после обнаружения станции, сканирование останавливается, а адрес можно задать вручную в настройках (запасной вариант).
3. **Реклама присутствия iPhone (Peripheral)** — рекламирует сервис `6B1A0001-5C3E-4E0A-9F6D-4A5247495354` (`JarvisUuids.PRESENCE_SERVICE`), чтобы Android-станция могла заметить iPhone. MAC-адрес iPhone в iOS рандомизируется, поэтому в `presence.json` на станции для iPhone нужно указывать именно `serviceUuids`, а не `address` (см. `presence.example.json` в корне проекта).
4. **Анимация обнаружения** — нативная SwiftUI-версия `jarvis_companion_animation_v3.html`:
   - надпись исчезает;
   - у верхнего края экрана (у «чёлки» iPhone XR) появляется синяя светящаяся органическая форма;
   - форма задерживается наверху, плавно летит в центр, затем мягко «дышит»;
   - после этого открывается экран JARVIS DROP.
   Генератор звёзд повторяет LCG из HTML-прототипа (тот же seed и порядок вызовов), поэтому звёздное поле совпадает с утверждённым прототипом. Файл `jarvis_companion_animation_v3.html` в корне проекта не изменялся.
5. **JARVIS DROP внутри приложения** — `WKWebView` со страницей станции `http://<ip>:4444/` (Android-приложение, `DropServer`: дизайн `jarvis_drop_reference_v12.html` + рабочий JS загрузки музыки и мемов по Wi‑Fi). Адрес автоматически берётся из BLE-рекламы станции (`ble.stationDropURL`); ручной адрес (`@AppStorage("jarvisDropURL")`, кнопка с шестерёнкой на экране JARVIS DROP) используется только как запасной, если станция адрес не передала. Заглушки «сервер не реализован» больше нет: если адреса нет совсем, экран подсказывает проверить общую Wi‑Fi-сеть и предлагает указать адрес вручную.
   - На экране DROP доступны выбор файлов, выбор раздела «Музыка»/«Мемы», реальный прогресс загрузки и понятные ошибки (неподходящий формат, слишком большой файл, нет связи со станцией).

## Ограничения iOS, о которых нужно знать

- Стороннее iOS-приложение **не может** рисовать произвольный overlay поверх других приложений и **не может** автоматически запуститься от произвольного BLE-сигнала. Анимация работает только когда приложение открыто.
- В фоне iOS ограничивает BLE-рекламу: при включённом background mode `bluetooth-peripheral` реклама обычно продолжается без local name, но сервисный UUID сохраняется. Если пользователь принудительно закрыл приложение или система его выгрузила, реклама прекращается до следующего запуска.
- Пока приложение открыто, оно одновременно ищет станцию (Central) и рекламирует присутствие (Peripheral).
- `NSAllowsArbitraryLoadsInWebContent` и `NSAllowsLocalNetworking` включены в `Info.plist`, чтобы WKWebView мог открывать локальный HTTP-адрес станции. Это ослабление ATS только для web-контента; для продакшена лучше HTTPS.

## Сборка

### Вариант 1. Локально на macOS

```bash
brew install xcodegen
cd ios
xcodegen generate
open JarvisCompanion.xcodeproj
```

В Xcode выберите свою команду подписи (Signing & Capabilities → Team) и запустите на подключённом iPhone. Для фоновой BLE-работы в `Info.plist` уже указаны `UIBackgroundModes: bluetooth-central, bluetooth-peripheral`.

### Вариант 2. GitHub Actions

Workflow `.github/workflows/ios-build.yml` запускается вручную (`workflow_dispatch`) или при push в `ios/`. На `macos-14` он ставит XcodeGen, генерирует проект и собирает **неподписанную** сборку под симулятор (`generic/platform=iOS Simulator`) — это проверка компиляции. Для сборки под устройство нужен сертификат и provisioning profile, которых в репозитории нет.

## Файлы

| Файл | Назначение |
| --- | --- |
| `project.yml` | Спецификация XcodeGen |
| `JarvisCompanion/Info.plist` | Разрешения Bluetooth, локальной сети, фон |
| `JarvisCompanion/JarvisCompanionApp.swift` | Точка входа SwiftUI |
| `JarvisCompanion/ContentView.swift` | Переключение экранов: ожидание → анимация → JARVIS DROP |
| `JarvisCompanion/JarvisBLEManager.swift` | CoreBluetooth: поиск станции, разбор адреса JARVIS DROP из manufacturer data и реклама присутствия |
| `JarvisCompanion/ProximityAnimationView.swift` | Нативная анимация по `jarvis_companion_animation_v3.html` |
| `JarvisCompanion/DropScreen.swift` | WKWebView JARVIS DROP, подсказка при отсутствии адреса и настройки запасного адреса |
