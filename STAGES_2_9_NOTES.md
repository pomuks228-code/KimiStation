# Этапы 2–6, 8, 9 — что сделано и как проверять

Документ фиксирует изменения в «Станции Джарвис» после этапа 1 (`build.ps1`). Этап 7 в старом виде (JARVIS DROP отдельным этапом) и этап 10 (мини-дисплей) в задачу не входили. Позже, 21.12.2026, JARVIS DROP реализован в новой связке **BLE + Wi‑Fi-хостинг на станции** — см. раздел «JARVIS DROP: BLE + Wi‑Fi» в конце документа. `jarvis_drop_reference_v12.html` не изменялся; его вёрстка использована в `KimiStationApp/app/src/main/assets/drop/index.html`. В `jarvis_companion_animation_v3.html` по просьбе пользователя (21.12.2026, вечер) изменено поведение: анимация запускается только автоматически (без нажатия) и затем открывает сайт станции; копия синхронизирована в `assets/drop/animation.html`.

## Статус проверки (честно)

| Что | Статус |
| --- | --- |
| Сборка Android (`gradle assembleDebug --offline`) | Проходит, 0 ошибок и 0 предупреждений Kotlin |
| Юнит-проверка `AsrFusion`/`TextNormalizer`/`WakeWords` (25 проверок, отдельный запуск компилятором Kotlin) | Все 25 прошли |
| Синтаксис `build.ps1` (парсер PowerShell 5.1), уникальность маркеров, совпадение `$CleanBlock` | Проверено |
| `AndroidManifest.xml` / `Info.plist` (XML) | Валидны |
| Запуск на Doogee Smini (микрофон, Piper, Vosk+sherpa, BLE, музыка) | Проверено на устройстве (см. разделы ниже) |
| AirPlay с iPhone | Проверено на iPhone 21.12.2026: приёмник на порту 5000, два сеанса с метаданными, звук идёт (со слов пользователя — «работает, не рябит») |
| MP3Party: поток | **Не получен** — сервер отдаёт `failed to get file info: nil` вместо аудио (см. ниже) |
| JARVIS DROP на Android (`DropServer`, порт 4444, приём музыки/мемов) | Проверено с ПК по Wi‑Fi 21.12.2026 (см. раздел «JARVIS DROP: BLE + Wi‑Fi»); голосовые команды речью не проверялись |
| iPhone: приём адреса JARVIS DROP из BLE и загрузка через сайт станции | **Не проверялось** — нужен реальный iPhone с собранным приложением |
| Сборка iOS-приложения (`ios/`) | Проходит в GitHub Actions 21.12.2026 (runner `macos-15`, Xcode 16.4): симулятор и устройство arm64 (Release, ad-hoc) — `** BUILD SUCCEEDED **`; неподписанный IPA опубликован в Release (108 833 байт, min iOS 15.0); установка через TrollStore и запуск на iPhone не проверялись |

## Этап 2–4. Голосовой движок, Piper, контекст

- `KimaService.kt` переписан с сохранением прежних функций (мемы, `tryLocalCommand` дословно в `$CleanBlock`, `startMusicWithBeat`, `LedController`, `WolSender`, `BootReceiver`, `MainActivity.logCallback`).
- Состояния: `INITIALIZING → LISTENING_FOR_WAKE_WORD → WAKE_WORD_DETECTED → LISTENING_FOR_COMMAND → RECOGNIZING → PROCESSING → SPEAKING → LISTENING_FOR_WAKE_WORD` (плюс `ERROR` для перегрева/ошибок).
- Очередь команд (`MAX_QUEUE = 5`), стоп-слова очищают очередь; `finishQuery()` единая точка завершения, без рекурсии `finishQuery → processQuery` в стеке.
- `speak()`: `isSpeaking` снимается в `finally`, на время речи ASR замьючен (`DualAsrEngine.setMuted(true)`), после речи стримы Vosk/sherpa сбрасываются. Barge-in (перебивание) не реализовано — по ТЗ.
- Watchdog 5 с на ожидание команды; таймаут/ошибка больше не оставляют станцию без прослушивания.
- Thermal guard — один цикл на сервис; на перегреве ASR ставится на паузу (`setPaused`), после остывания возвращается.
- Piper и ASR инициализируются независимо; при отсутствии `voice.onnx`/`tokens.txt`/`espeak-ng-data` станция работает без голоса, а не падает.
- `build.ps1` теперь копирует на телефон `piper_arm\piper\espeak-ng-data` → `/sdcard/kima/piper/espeak-ng-data/`, модель sherpa → `/sdcard/kima/sherpa-asr/`, `presence.example.json` → `/sdcard/kima/presence.example.json` (рабочий `presence.json` не перезаписывается).
- `MainActivity`: проверка Qwen GGUF больше не блокирует запуск (предупреждение), запрашиваются BLE-разрешения; проверяются пути Vosk, Piper, espeak, sherpa.
- `ConversationMemory` (`ConversationMemory.kt`): история текущего разговора в памяти до перезапуска сервиса; в запрос уходят system + последние реплики (лимит 24 сообщения / 8000 символов) + новый запрос; неудачные запросы в историю не попадают. Команда «забудь всё» / «очисти контекст» очищает память.
- `errNet`: «Нет подключения к интернету, проверь подключение.» (сначала проигрывается `err_no_internet.wav`, если есть).

## Этап 5. Два распознавателя

- `DualAsrEngine.kt`: один `AudioRecord` (16 кГц, моно, PCM 16 бит, `VOICE_RECOGNITION` → fallback `MIC`), один и тот же поток идёт в Vosk (`Recognizer.acceptWaveForm`) и sherpa-onnx (`OnlineStream.acceptWaveform` + `decode`/`isReady`/`isEndpoint`/`getResult`), модель `sherpa-onnx-streaming-zipformer-small-ru-vosk-int8-2025-08-16`, `modelType = "zipformer2"`.
- Границы фразы: endpoint-сигналы движков + запасной детектор тишины по RMS (1,2 с) + жёсткий предел 12 с.
- `AsrFusion.kt`: сырые confidence не сравниваются напрямую — у каждого движка своя калибровка, приор за длину, группировка одинаковых текстов и бонус за согласие движков. Калибровочные коэффициенты начальные, их стоит уточнить по логам на реальных фразах.
- Wake word «Джарвис» (варианты `джарвис/джарвиз/жарвис/жарвиз/jarvis`, в том числе «джар вис» и «jar vis») ищется в partial-результатах обоих движков. Отдельной модели keyword spotting нет — это осознанное упрощение, честно зафиксировано в коде.
- В `KimaService` команда, сказанная без «Джарвис», игнорируется, если станция не в режиме ожидания команды.

## Этап 6. JARVIS PRESENCE

- `PresenceManager.kt`: BLE-сканирование по доверенным устройствам из `/sdcard/kima/presence.json` (см. `presence.example.json`), матчинг по MAC-адресу и/или Service UUID; неизвестные устройства игнорируются.
- Сглаживание RSSI: EMA (α = 0.3) + медиана окна 5; состояния `NOT_NEARBY → DETECTED → APPROACHING → NEARBY → LEAVING → LOST` с гистерезисом и таймаутами (время удержания `NEARBY` 2,5 с и т.д.).
- Несколько доверенных устройств, агрегатное состояние, история в памяти и в `/sdcard/kima/presence_history.log`.
- Голосовое приветствие при переходе агрегата в `NEARBY`, cooldown 120 с; если станция занята (обработка команды/речь/перегрев/режим команды), приветствие пропускается с записью в лог.
- Станция рекламирует сервис `6b1a0002-5c3e-4e0a-9f6d-4a5247495354` (для iPhone Companion), iPhone рекламирует `6b1a0001-5c3e-4e0a-9f6d-4a5247495354` (его и надо указывать в `serviceUuids` для iPhone, т.к. MAC в iOS рандомизируется).
- Голосовые команды: «кто рядом», «статус присутствия», «перечитай присутствие».
- Ограничения iOS: реклама в фоне ограничена, автозапуск приложения по BLE невозможен, после выгрузки приложения реклама прекращается.

## Этап 8. iOS Companion (`ios/`)

- SwiftUI-приложение `JarvisCompanion` (iOS 15+, iPhone, проект XcodeGen `ios/project.yml`, workflow `.github/workflows/ios-build.yml`).
- `JarvisBLEManager.swift`: Central ищет станцию по `6B1A0002-…`, Peripheral рекламирует `6B1A0001-…`.
- `ProximityAnimationView.swift`: нативная SwiftUI-версия `jarvis_companion_animation_v3.html` — экран ожидания с единственной надписью «Поднеси телефон к Джарвис Станции», звёздное поле с тем же LCG, синяя форма появляется у верхнего края (у «чёлки» iPhone XR), задерживается, летит в центр и мягко плавает. Анимация запускается только автоматически при обнаружении станции по BLE; нажатия на экран её не запускают.
- `DropScreen.swift`: после анимации сайт станции JARVIS DROP открывается на весь экран (без верхней панели; статус-бар скрыт всегда, нижняя полоска — на iOS 16+ через `persistentSystemOverlays`, на iOS 15 — только статус-бар); адрес берётся из BLE-рекламы станции. Если адреса нет совсем — подсказка и ручной ввод.
- Подробности и ограничения — в `ios/README.md`. **В GitHub Actions (21.12.2026) проходят сборка для симулятора и сборка под устройство (arm64, ad-hoc) с публикацией неподписанного IPA для TrollStore; на реальном iPhone приложение не запускалось.**

## Этап 9. Музыка и AirPlay

- `MusicLibrary.kt`: рекурсивный индекс `/sdcard/Music` (mp3/wav/m4a/ogg/flac/aac/opus), метаданные через `MediaMetadataRetriever`, нормализация, транслитерация, стемминг, алиасы (`dynasty → династия → dinastiya`), нечёткий поиск по названию/исполнителю/альбому/имени файла.
- `MusicController.kt`: единый `MediaPlayer` для локальных файлов и потоков, очередь, история, пауза/продолжение, следующий/предыдущий, авто-переход, `Visualizer` → `LedController.beatLevel` (RGB-бит). Мемы играют через этот же плеер (`isMeme = true`, в историю не попадают).
- Голосовые команды: «включи/поставь <название>», «включи музыку», «поставь на паузу»/«пауза», «продолжи», «следующий трек»/«предыдущий трек», «что играет», «очередь», «история музыки», «выключи музыку»/«стоп», «громкость 50»/«поставь громкость 50»/«громче»/«тише». Управление локальным плеером имеет приоритет над AirPlay; если играет AirPlay — команды уходят через DACP `sendRemote`.
- `Mp3PartySource` (в `MusicLibrary.kt`): поиск `GET https://mp3party.net/search?q=…` работает, парсер извлекает `data-js-artist-name`, `data-js-song-title`, `data-js-id`, `data-js-url`. Но прямой поток `https://dl1.mp3party.net/online/<id>.mp3` в проверке с этого компьютера отдавал HTTP 200 `audio/mpeg` с телом `failed to get file info: nil` (29 байт) — поэтому `resolve()` реально проверяет поток и при отказе возвращает `playable=false`. Станция в этом случае честно говорит: «Нашёл на MP3Party „…“, но сервис не отдаёт аудиопоток. Локально этого трека нет». Никакого обхода рекламы/DRM/ограничений нет.
- AirPlay: вендорен MIT-проект crosscast `receiver-core` (`KimiStationApp/app/src/main/java/dev/suryansh/crosscast/core/`, 26 файлов) как `dev.suryansh.crosscast.core`; `Logs.kt` переписан на `android.util.Log`, в `DacpClient.kt` `readNBytes` заменён на ручной цикл чтения. Лицензии — в `licenses/crosscast-LICENSE.txt` и `licenses/crosscast-THIRD_PARTY_NOTICES.md`. `AirPlayController.kt` поднимает `ReceiverEngine` на порту 5000, регистрирует `_raop._tcp` через `RaopAdvertiser`/NsdManager, держит `MulticastLock`, перезапускает движок при падении и смене сети, отдаёт состояние в лог/команды. Голосовые команды: «статус airplay», «airplay пауза/продолжить», «airplay следующий/предыдущий», «airplay громче/тише». **Реальное подключение iPhone к AirPlay не проверялось.**

## Новые и изменённые файлы

Новые Kotlin-файлы в `KimiStationApp/app/src/main/java/com/kimistation/assistant/`:
`AsrFusion.kt`, `ConversationMemory.kt`, `DualAsrEngine.kt`, `MusicLibrary.kt`, `MusicController.kt`, `PresenceManager.kt`, `AirPlayController.kt`; позже добавлен `DropServer.kt`.

Ассеты JARVIS DROP (добавлены 21.12.2026): `KimiStationApp/app/src/main/assets/drop/index.html` (рабочая страница DROP по дизайну `jarvis_drop_reference_v12.html`, с JS-загрузчиком) и `KimiStationApp/app/src/main/assets/drop/animation.html` (копия `jarvis_companion_animation_v3.html`; с 21.12.2026, вечер, — с автозапуском и переходом на сайт).

Изменены: `KimaService.kt` (переписан, API-ключ оставлен прежний — см. предупреждение ниже), `MainActivity.kt`, `BootReceiver.kt`, `AndroidManifest.xml`.

Вендорено: `KimiStationApp/app/src/main/java/dev/suryansh/crosscast/core/**`, `licenses/**`.

Корень проекта: `build.ps1` (пуш espeak-ng-data, sherpa-модели, presence.example.json; `$CleanBlock` не менялся), `presence.example.json`, `STAGES_2_9_NOTES.md`, `models/sherpa-asr-ru/**`.

iOS: `ios/project.yml`, `ios/README.md`, `ios/JarvisCompanion/*`, `.github/workflows/ios-build.yml`.

## Что сделать на телефоне

1. Подключить Doogee Smini с разрешённой USB-отладкой и запустить из корня проекта:
   ```powershell
   .\build.ps1
   ```
   Скрипт проверит ADB, зальёт мемы, `espeak-ng-data`, модель sherpa и пример `presence.example.json`, соберёт APK и установит его. Если Gradle или ADB упадут — скрипт остановится с ошибкой и не установит старый APK.
2. При первом запуске выдать приложению разрешения: микрофон, уведомления, «Все файлы», Bluetooth (Scan/Connect/Advertise) — на Android 12+; на Android 11 и ниже — геолокацию.
3. Для JARVIS PRESENCE скопировать пример в рабочий конфиг и отредактировать под свои устройства (например, через файловый менеджер или `adb pull/push`):
   ```powershell
   adb shell "cp /sdcard/kima/presence.example.json /sdcard/kima/presence.json"
   ```
   Для iPhone оставить `address` пустым и указать `serviceUuids: ["6b1a0001-5c3e-4e0a-9f6d-4a5247495354"]`; для Android-устройств с постоянным MAC можно вписать `address`. После правки сказать «Джарвис, перечитай присутствие» (или перезапустить сервис).
4. Проверить по логам (`adb logcat -s KimaService KimaAsr KimaMusic KimaPresence KimaAirPlay`): загрузку обеих ASR-моделей, Piper, регистрацию AirPlay, BLE-сканирование/рекламу.
5. Прогнать сценарии: 10–20 команд подряд с «Джарвис …», wake word без команды, стоп-слова, «включи <песня>» из локальной музыки, пауза/продолжение/следующий/предыдущий/очередь/история, «что играет», «громкость 40», «кто рядом», «статус airplay», «диагностика», потерю интернета.

## Важные ограничения и предупреждения

- **API-ключ.** Ключ из прежнего `KimaService.kt` по-прежнему находится в исходнике в открытом виде (он нужен приложению для работы). Считайте его раскрытым и перевыпустите у провайдера; после перевыпуска замените значение `apiKey` в `KimaService.kt`. В ответах, логах и скриптах ключ не выводится.
- **GitHub-токен.** PAT, переданный в чат для сборки iOS, использовался для создания приватного репозитория `pomuks228-code/KimiStation` и запуска GitHub Actions (в исходники и коммиты не попал, временный файл с токеном удалён). Токен попал в переписку — считайте его раскрытым и отзовите/перевыпустите его в GitHub.
- **Root-команды зарядки** (`startThermalAndBatteryGuard`) перенесены из прежней версии без изменений и **не аудировались**. На повреждённой плате экспериментировать с ними и с зарядкой нельзя; безопасность платы должен оценить квалифицированный специалист. Отсутствие нагрева не доказывает исправность.
- **MP3Party** не отдаёт поток в проверке — интеграция честно сообщает об этом; если сайт начнёт отдавать настоящий аудиопоток, воспроизведение заработает без правок кода.
- **AirPlay** — вендоренный crosscast; 21.12.2026 проверен на реальном iPhone: воспроизведение идёт, «не рябит» (со слов пользователя). Правки playback не вносились; возможны особенности NsdManager/сети на других прошивках.
- **iOS Companion** собирается в GitHub Actions для симулятора (`** BUILD SUCCEEDED **`, 21.12.2026, без подписи — только проверка компиляции). На реальном iPhone не запускался. Экран DROP открывает страницу станции `http://<ip>:4444/` на весь экран (адрес приходит по BLE, ручной адрес в настройках — запасной); на iPhone это не проверялось.
- **Лимит памяти диалога** — 24 сообщения / 8000 символов (осознанное ограничение, чтобы не раздувать запрос); при перезапуске сервиса история очищается.
- **Wake word** определяется по partial-текстам, а не отдельной моделью KWS — возможны ложные срабатывания на похожие слова; это стоит проверить на практике.

## Исправления после первого запуска на устройстве (21.12.2026)

Первый запуск новой сборки на Doogee Smini выявил краш `MainActivity` и три бага; что сделано:

1. **Краш `StackOverflowError` при старте.** `MainActivity.checkAll()` вызывал `requestMissingPermissions()`, а `onRequestPermissionsResult()` снова вызывал `checkAll()` — на Android 13 это зациклилось. Теперь есть флаг `permRequestInFlight`, `checkAll(allowPermissionRequest)` (запрос только из `onCreate`, не из `onResume` и не из колбэка), однократные переходы в настройки (`openedMicSettings`/`openedAllFilesSettings`). Проверено на устройстве: `MainActivity` не падает, `KimaService` стартует, все модели загружаются.
2. **«Слушает самого себя».** Введена единая точка `setAsrMute(reason, on)` с причинами `tts`, `sfx`, `sfx_sync`, `meme`; `DualAsrEngine.setMuted(true)` выбрасывает сэмплы, после снятия мьюта сбрасывает стримы Vosk/sherpa. Озвучка (`speak`) заглушена на всю длительность и хвост, `unlisten.mp3` и `err_no_internet.wav` — тоже; мемы глушатся на время воспроизведения (`onTrackStarted`/`onPlaybackStateChanged`). После TTS/речевых звуков/мемов — Guard 700 мс (`lastSpeechEndedAt`), в котором колбэки ASR отбрасываются (`onAsrPartial`/`onAsrUtterance`). На `AudioRecord` включается `AcousticEchoCanceler` (на Smini доступен, `aec=true`). Обычная музыка и AirPlay оставляют wake word активным (иначе нельзя сказать «Джарвис» во время музыки); от эха там работает AEC. `listen.mp3` не глушится, чтобы не терять начало команды, сказанной сразу после «Джарвис».
3. **Отключение через 5 секунд во время речи.** `DualAsrEngine` обновляет `lastVoiceActivityAt` при voiced-кадре и при изменении partial-текста; watchdog в `KimaService` проверяет `now - max(listenStartTime, lastSfxEndAt, lastVoiceActivityAt) >= 5000 мс` и перепроверяет перед срабатыванием. `listenStartTime` сбрасывается при входе в режим команды и при wake-only utterance; отсчёт идёт от окончания `listen.mp3` (`lastSfxEndAt`). На устройстве в логах 16:46–16:47 успешно обработаны фразы длительностью 5.3 с, 5.4 с, 5.9 с и 7.3 с без обрыва; после тишины срабатывает `unlisten.mp3` + лог «Команда не поступила».
4. **Идентичность «Джарвис», а не «Кими».** `sysPrompt` жёстко задаёт имя Джарвис и запрещает называть себя Ким/Кими; локальные ответы на «кто ты / как тебя зовут / ты Кими?» → «Я Джарвис, голосовой ассистент станции.»; `sanitizeIdentity()` страхует ответы LLM; `errApi` без «Кими-Станции»; `android:label="Джарвис"`, канал уведомлений `jarvis_ch` («Джарвис», старый `kima_ch` удаляется); исправлены женские формы («Не понял», «Нашёл», «Не нашёл»). Подтверждено логом 16:47:38: «Приятно познакомиться, Алиса! Джарвис на связи…» и 16:47:56: «…Я Джарвис — голосовой ассистент станции…».
5. **JARVIS DROP.** В первом запуске LLM на «принимай файлы» ответила «Приём файлов открыт. Отправляй.» (этап 7 исключён). Добавлены локальный отказ («JARVIS DROP пока не реализован: приём файлов на станцию отключён.») и запрет в `sysPrompt` обещать приём файлов.
6. **Громкость в длинной фразе.** Ветка громкости в `trySmartCommand` теперь срабатывает на любую фразу с «громкость/громче/тише/не слышу/плохо слышно» и стоит до `tryLocalCommand` (тот на любое «громкость» ставил 30 %). Явное число имеет приоритет; «выше/громче/не слышу» → +20 %, «ниже/тише» → −10 %, «какая громкость» → текущее значение (новый `currentVolumeSummary()`).

**Статус сборки и установки:** `gradle assembleDebug --offline` — `BUILD SUCCESSFUL`, 0 ошибок/предупреждений Kotlin; `KimiStation.apk` в корне обновлён (37 492 812 байт, 35.76 МБ, 19:50:06). `check_build_ps1.ps1`: `parseErrors=0`, маркеры по 1, `cleanBlockEqual=True`. **На телефон последняя сборка ещё не установлена:** после 16:47 связь по Wi-Fi ADB с `192.168.31.228:5555` пропала (ping не отвечает). Как только телефон снова появится в сети — `adb connect 192.168.31.228:5555` и `adb install -r KimiStation.apk` (или `.\build.ps1`). Проверено на устройстве до этого момента: сборка/установка 16:45, отсутствие краша, загрузка Piper/Vosk/sherpa, `aec=true`, AirPlay-приёмник запущен на порту 5000 и зарегистрирован как «Jarvis Station» (`192.168.31.228:5000`), BLE-реклама запущена, голосовые команды и длинные фразы обрабатываются.

## JARVIS DROP: BLE + Wi‑Fi (21.12.2026, вечер)

Старый этап 7 (отдельный JARVIS DROP) и этап 10 (мини-дисплей) исключены. Вместо них сделана связка: **BLE открывает анимацию поднесения и сайт станции, Wi‑Fi передаёт файлы** (только музыка и мемы). Направление — iPhone → станция; сайт хостит Android-приложение станции на порту 4444.

### Что сделано

1. **`DropServer.kt` (новый)** — HTTP-сервер на `java.net.ServerSocket`, слушает `0.0.0.0:4444`, пул из 4 потоков, без новых зависимостей.
   - `GET /` (и `/drop`, `/index.html`) — рабочая страница DROP из `assets/drop/index.html`; `GET /animation` — страница анимации поднесения из `assets/drop/animation.html`; `GET /api/status` — JSON (running, accepting, ip, port, url, счётчики, лимит, расширения); `/favicon.ico` — 204; остальное — 404.
   - `POST /api/upload?type=music|memes&name=<имя>` — тело запроса и есть файл (потоково, `Content-Length` обязателен; `Expect: 100-continue` поддерживается).
   - **Музыка**: `mp3, wav, flac, m4a, ogg, aac, opus` → `/sdcard/Music`, после успешной загрузки вызывается `musicLibrary.refresh()` в `scope`.
   - **Мемы**: `mp3, wav, ogg, m4a` → `/sdcard/kima/audio/memes`.
   - Лимит 512 МБ на файл; проверка свободного места (нужно ≥ размер + 32 МБ); запись во временный `.drop-*.part` в целевой папке и переименование только после получения всех байт; при обрыве `.part` удаляется.
   - Без перезаписи: при совпадении имени добавляется ` (1)`, ` (2)` и т. д. (до 9999).
   - Имя файла очищается: берётся только базовое имя (без `/` и `\`), удаляются управляющие символы, запрещённые символы заменяются на `_`, расширение — только `[a-z0-9]` и из белого списка раздела.
   - Коды ошибок: 400 (тип/имя/обрыв), 411 (нет Content-Length), 413 (>512 МБ), 415 (формат не для этого раздела), 500 (ошибка записи), 503 (приём остановлен голосом), 507 (мало места). Ответы — JSON `{"ok":true,...}` / `{"ok":false,"error":"..."}`.
2. **`assets/drop/index.html`** — дизайн, CSS и таймлайн анимации взяты из `jarvis_drop_reference_v12.html` (сам прототип не изменялся); добавлен рабочий JS: выбор файлов (`#fileInput`), «Отправить» → «Музыка»/«Мемы», реальная загрузка через XHR с `upload.onprogress` (вместо декоративных процентов показывается реальный процент), проверка формата/пустого файла/512 МБ до отправки, анимация сборки частиц 10.4 с (при `prefers-reduced-motion` — 0.45 с), «Отправлено!» появляется только после завершения и анимации, и загрузки; при ошибке — окно с текстом ошибки и кнопками «Понятно»/повтор.
3. **`assets/drop/animation.html`** — копия `jarvis_companion_animation_v3.html` (исходный прототип изменён по просьбе пользователя 21.12.2026, вечер: автозапуск без нажатия и переход на `/`; см. п. 7 ниже).
4. **`KimaService.kt`** — `DropServer` создаётся и запускается в `onCreate` (сразу после `presence`), останавливается в `onDestroy`; в `onMusicChanged` — `musicLibrary.refresh()`.
   - Голосовые команды в `trySmartCommand` (до веток музыки/громкости): «принимай файлы/музыку/мемы», «включи/открой приём», «включи/открой drop/дроп», «открой файл», «jarvis drop», «джарвис дроп», «airdrop/аирдроп/эйрдроп/air drop» → `openForTransfer()` (включает приём, отвечает адресом по Wi‑Fi и портом 4444); «останови/выключи/закрой/прекрати/отключи приём/drop/дроп» → `closeForTransfer()` (сервер работает, загрузки отклоняются с 503); «статус drop/дроп/приёма», «drop», «дроп», «приём файлов/музыки/мемов» → `statusText()`. `TextNormalizer` режет «ё» на отдельный токен («приём» → «при ем»), поэтому для этих команд `ld = l.replace("при ем", "прием")`.
   - `sysPrompt`: вместо запрета — описание, что приём музыки и мемов по Wi‑Fi на порту 4444 работает, команды открытия/остановки/статуса; другие типы файлов не обещать.
   - «Помощь» и «диагностика» (`systemStatusSummary`) дополнены приёмом файлов / `summaryShort()`.
   - `powerReceiver` (по согласованию): `getStreamVolume`/`setStreamVolume` обёрнуты в `runCatching`; при `SecurityException` (Android 13, Do Not Disturb) сервис не падает, анимация зарядки вызывается, системный звук не глушится.
5. **`PresenceManager.kt` (BLE)** — в рекламу станции добавлена manufacturer data: company ID `0x4A56` + 6 байт `[port hi, port lo, ip0, ip1, ip2, ip3]` (порт 4444 = `0x115C`; для `192.168.31.228` payload `11 5C C0 A8 1F E4`, в эфире с company ID little-endian: `56 4A 11 5C C0 A8 1F E4`).
   - Основной legacy-пакет ровно 31 байт (предел): flags 3 (длина+тип+значение) + UUID128 18 (длина+тип+16) + manufacturer data 10 (длина 1 + тип 0xFF 1 + company ID 2 + payload 6). Если адаптер всё же отвечает `ADVERTISE_FAILED_DATA_TOO_LARGE`, данные автоматически переносятся в scan response (там же лежит имя устройства).
   - На каждом тике (1 с) сверяется текущий Wi‑Fi IP через `DropServer.currentWifiIp`; при изменении IP (или появлении/исчезновении Wi‑Fi) реклама останавливается и на следующем тике перезапускается с новыми данными. Без Wi‑Fi реклама идёт без manufacturer data.
   - GATT-сервер не добавлялся: iPhone узнаёт адрес из рекламы и сам открывает HTTP-страницу.
6. **iOS (`ios/JarvisCompanion/`)**:
   - `JarvisBLEManager.swift`: читает `CBAdvertisementDataManufacturerDataKey`, проверяет company ID `0x4A56`, разбирает порт и IPv4 → публикует `stationDropURL` (`http://<ip>:<port>/`). После первого обнаружения станции продолжает слушать дубликаты до получения адреса, но не дольше 8 с, затем останавливает сканирование с подсказкой про Wi‑Fi/ручной адрес.
   - `ContentView.swift`: на экран DROP передаётся `effectiveDropURLString` — сначала адрес из BLE, затем ручной `jarvisDropURL` (запасной).
   - `DropScreen.swift`: убрана заглушка «JARVIS DROP пока не запущен (этап 7)»; при наличии адреса сайт станции открывается на весь экран (верхняя панель убрана, `.statusBarHidden(true)`, `.persistentSystemOverlays(.hidden)` под `#available(iOS 16.0, *)`, `contentInsetAdjustmentBehavior = .never`); при отсутствии адреса — подсказка «Станция не передала адрес JARVIS DROP…» и кнопка ручного ввода; placeholder настроек — `http://192.168.31.228:4444/`.
   - `Info.plist`: обновлён текст `NSLocalNetworkUsageDescription`; ATS уже разрешал web-контент и локальную сеть (`NSAllowsArbitraryLoadsInWebContent`, `NSAllowsLocalNetworking`).
   - `ios/README.md` обновлён (описание BLE-адреса, автоподключения и статуса проверки).
7. **Анимация поднесения и полноэкранный сайт (21.12.2026, вечер, по просьбе пользователя)**:
   - `jarvis_companion_animation_v3.html` и синхронизированная копия `assets/drop/animation.html` (7727 байт, sha256 `fcc5404a83f2f95a…`): убраны обработчики `click`/`keydown` — нажатие, касание и клавиши анимацию больше не запускают; при открытии страница сама запускает анимацию через 0.25 с и через 4.0 с (при `prefers-reduced-motion` — 0.6 с) на `http(s)` делает `window.location.replace('/')` — открывается сайт станции. На `file://` остаётся только анимация. `?autostart=0` отключает автозапуск (для отладки), `window.JarvisProximity.start()` запускает вручную. `jarvis_drop_reference_v12.html` не изменялся.
   - iOS: `ProximityAnimationView` запускается только при `ble.stationDetected` (`autoStart: true` в состоянии `.animating`, в `.waiting` — `false`; нажатий на экране ожидания нет); после анимации `DropScreen` показывает `WKWebView` на весь экран, без верхней панели и системных полос.
   - GitHub Actions: создан репозиторий `pomuks228-code/KimiStation` (по просьбе пользователя открыт публичный доступ; в рабочей папке проекта git не инициализировался — исходники `ios/**`, workflow и этот файл отправлены из временной копии). Прогон #1 отменён: runner `macos-14` не поддерживается; workflow переведён на `macos-15`. Прогон #2: `** BUILD SUCCEEDED **` (Xcode 16.4, XcodeGen 2.49.1, `-sdk iphonesimulator`, `CODE_SIGNING_ALLOWED=NO`). После правок анимации/DropScreen — прогон #3: `** BUILD SUCCEEDED **`.
   - Неподписанный IPA для TrollStore (21.12.2026, по просьбе пользователя): workflow дополнен сборкой под устройство (`-configuration Release -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""`), ad-hoc подписью (`codesign --force --sign - --timestamp=none --deep`), проверкой `codesign --verify --deep --strict`, упаковкой `Payload/JarvisCompanion.app` в `JarvisCompanion-unsigned.ipa` и публикацией в GitHub Release `ios-unsigned-latest` (прямая ссылка без логина: `https://github.com/pomuks228-code/KimiStation/releases/latest/download/JarvisCompanion-unsigned.ipa`). Минимальная версия iOS снижена с 16.0 до 15.0 (`.persistentSystemOverlays` обёрнут в `#available(iOS 16.0, *)`), чтобы IPA ставился на большее число устройств с TrollStore. Прогон #5 (после снижения до iOS 15): `** BUILD SUCCEEDED **` для симулятора и устройства; IPA 108 833 байт, sha256 `d70707db904b0f3c935fa864e1fac291f15714492c34bead51dbc2d7144d829e`, `MinimumOSVersion=15.0`, Mach-O arm64, ad-hoc подпись (`_CodeSignature/CodeResources`, `LC_CODE_SIGNATURE`), без `embedded.mobileprovision`.

### Проверено на устройстве (Doogee Smini, Android 13, `192.168.31.228`)

- Сборка: `gradle assembleDebug --offline` — `EXIT=0`; `KimiStation.apk` = 37 514 737 байт (21.12.2026 20:26:42). Установка `adb -s 192.168.31.228:5555 install -r KimiStation.apk` — `Success`; после запуска сервис PID 8921.
- Старт: в логах `KimaService: DROP: сервер запущен — http://192.168.31.228:4444/ (слушает 0.0.0.0:4444)` и `KimaPresence: BLE advertising started (Jarvis Station, data=192.168.31.228|false)` — Bluetooth-стек принял основной пакет с manufacturer data (fallback в scan response не потребовался).
- HTTP с ПК по Wi‑Fi (`curl.exe`, Python-сокеты): `GET /` → 200 (30 482 байта), `GET /animation` → 200 (6 539 байт), `GET /api/status` → 200 JSON, `GET /nope` → 404.
- Загрузка: музыка 40 000 байт «Тест Дроп.mp3» → `savedAs: "Тест Дроп.mp3"`, в `/sdcard/Music`; повторная загрузка → `"Тест Дроп (1).mp3"`; после каждой загрузки музыки в логах виден запуск переиндексации `KimaMusic` (на тестовых байтах `metadata failed` — ожидаемо, это не настоящий mp3). Мем 12 345 байт «тест мем.mp3» → `/sdcard/kima/audio/memes/тест мем.mp3`.
- Безопасность имени: `name=..\..\path_test.mp3` → `savedAs: "path_test.mp3"` в `/sdcard/Music` (за пределы папки не вышло).
- Отказы: `.txt` в «Музыку» → 415 с текстом про допустимые форматы; `type=photos` → 400; без `name` → 400; без `Content-Length` → 411; `Content-Length: 600000000` → 413 «максимум 512 МБ» (без чтения тела); обрыв передачи (заявлено 40 000, отправлено 10 000) → 400 «Передача файла «trunc.mp3» прервана: получено 10000 из 40000 байт», временный `.part` не остался; `Expect: 100-continue` → сначала `100 Continue`, затем 200.
- Тестовые файлы удалены; в `/sdcard/Music` снова 1 файл (`Emin ft. Jony - Камин.mp3`), в `/sdcard/kima/audio/memes` — 12 мемов.
- `powerReceiver`: `cmd battery unplug -f` + `cmd battery set ac 1 -f` вызвали системный `ACTION_POWER_CONNECTED`; PID 8921 не изменился, `SecurityException`/`FATAL EXCEPTION` в logcat нет (до правки такой же broadcast в 19:57 ронял сервис).
- `check_build_ps1.ps1`: `parseErrors=0`, маркеры по 1, `cleanBlockEqual=True` (`$CleanBlock` в `build.ps1` не менялся).
- Пересборка после правок анимации/DropScreen (21.12.2026 20:38): `gradle assembleDebug --offline` — `EXIT=0`; `KimiStation.apk` 37 514 737 байт, установлен (`Success`), сервис PID 10941; `GET /animation` → 200, 7727 байт, содержит `JarvisProximity`, не содержит `addEventListener('click'`.
- HTML-анимация проверена в headless Microsoft Edge на ПК: `GET http://192.168.31.228:4444/animation` без параметров через ~9 с виртуального времени уже на странице `<title>JARVIS DROP</title>` (автозапуск без нажатия + переход на `/`); `GET /animation?autostart=0` остаётся на странице анимации (перехода нет, обработчика `click` нет). Это Chromium на ПК, а не iOS Safari/iPhone.
- iOS-сборка в GitHub Actions: прогон #2 и #3 (после правок анимации) — `** BUILD SUCCEEDED **`; лог прогона #3: Xcode 16.4, XcodeGen 2.49.1, одно предупреждение `appintentsmetadataprocessor` (нет AppIntents.framework), ошибок компиляции Swift нет.
- Неподписанный IPA (21.12.2026 20:55, прогон #5, коммит `2541e98`): Release-сборка под устройство — `** BUILD SUCCEEDED **`; `codesign --verify --deep --strict` — `valid on disk`, `satisfies its Designated Requirement`; бинарник `Mach-O 64-bit executable arm64`; IPA 108 833 байт, sha256 `d70707db904b0f3c935fa864e1fac291f15714492c34bead51dbc2d7144d829e`; в `Info.plist` `MinimumOSVersion=15.0`, `CFBundleIdentifier=com.kimistation.jarviscompanion`, `UIBackgroundModes=[bluetooth-central, bluetooth-peripheral]`; внутри только `Payload/JarvisCompanion.app` (`Info.plist`, `PkgInfo`, `JarvisCompanion`, `_CodeSignature/CodeResources`), без provisioning profile. Прямая ссылка `https://github.com/pomuks228-code/KimiStation/releases/latest/download/JarvisCompanion-unsigned.ipa` без авторизации отдаёт HTTP 200 `application/octet-stream`, размер и sha256 скачанного файла совпадают. Сборка в Release `ios-unsigned-latest`; ассет обновляется при каждом прогоне (`gh release upload --clobber`).

### Не проверено (честно)

- **Голосовые команды** «принимай файлы», «останови приём файлов», «статус drop» речью на устройстве не проверялись (через adb речь не подать); логика проверена чтением кода. Ветка `accepting=false` (ответ 503 «Приём файлов остановлен на станции») вживую не проверялась по той же причине.
- **Реальный iPhone / TrollStore**: IPA собран и опубликован, но установка через TrollStore и запуск на iPhone не проверялись; не проверены приём manufacturer data, автозапуск анимации при поднесении, полноэкранный `WKWebView` (на iOS 16+ скрываются статус-бар и нижняя полоска, на iOS 15 — только статус-бар), поведение страницы DROP в iOS (выбор файлов, `:has()` в CSS — нужен iOS 15.4+/16+) и загрузка с iPhone. Текущий IPA требует iOS 15.0+; на iOS 14 он не установится. Обычная установка без TrollStore требует подписи (сертификат/provisioning).
- **Сама страница DROP в браузере** (визуальная анимация, вёрстка, прогресс-бар) вручную не проверялась — проверены выдача HTTP, API загрузки и автопереход с `/animation` на `/` в headless Edge на ПК. Открыть `http://192.168.31.228:4444/` с телефона/ПК в той же Wi‑Fi и пройти сценарий вручную.
- **Смена Wi‑Fi IP** и перезапуск BLE-рекламы при смене IP на устройстве не воспроизводились (код есть).
- Переполнение `AudioRecord` в `DualAsrEngine` (overrun'ы) остаётся известным неисправленным багом — отдельная задача.
