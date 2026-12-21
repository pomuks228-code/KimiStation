import Foundation
import CoreBluetooth
import Combine

/// BLE-связь с Джарвис Станцией.
///
///  - Central: сканирует рекламу станции по кастомному UUID `6B1A0002-...` (его рекламирует
///    Android-приложение в KimaService/PresenceManager). Как только станция найдена, публикует
///    `stationDetected = true` (запускает анимацию поднесения).
///  - В manufacturer data той же рекламы станция передаёт адрес своего сайта JARVIS DROP:
///    company ID `0x4A56` (JARVIS, в эфире little-endian `56 4A`) + 6 байт
///    `[port hi, port lo, ip0, ip1, ip2, ip3]`. Из них получается `http://<ip>:<port>/`
///    (обычно `http://192.168.31.228:4444/`), который открывается в WKWebView после анимации.
///  - Peripheral: рекламирует сервис присутствия `6B1A0001-...`, чтобы Android-станция могла
///    заметить iPhone. MAC-адрес iPhone рандомизируется системой, поэтому станция матчит именно
///    этот Service UUID, а не адрес.
///
/// Важно об ограничениях iOS:
///  - iOS не позволяет произвольно рекламировать BLE в фоне и не запускает стороннее приложение
///    по BLE-сигналу. В фоне (с включённым background mode `bluetooth-peripheral`) реклама
///    продолжается ограниченно и обычно без local name; сервисный UUID при этом сохраняется,
///    поэтому станция может обнаружить iPhone по UUID, пока приложение живо и не выгружено.
///  - Если пользователь принудительно закрыл приложение или система его выгрузила, реклама
///    прекращается до следующего запуска.
final class JarvisBLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate {

    static let stationServiceUUID = CBUUID(string: "6B1A0002-5C3E-4E0A-9F6D-4A5247495354")
    static let presenceServiceUUID = CBUUID(string: "6B1A0001-5C3E-4E0A-9F6D-4A5247495354")
    /// Company ID производителя в BLE-рекламе станции (0x4A56 = «JV»).
    static let jarvisCompanyId: UInt16 = 0x4A56

    @Published var stationDetected = false
    @Published var stationName: String = ""
    /// Адрес сайта JARVIS DROP, полученный от станции по BLE (например, `http://192.168.31.228:4444/`).
    @Published var stationDropURL: String?
    @Published var bluetoothStatus: String = "Bluetooth: инициализация..."

    private var central: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var isScanning = false
    private var isAdvertising = false
    private var started = false
    private var scanStopWorkItem: DispatchWorkItem?

    func start() {
        guard !started else { return }
        started = true
        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [CBCentralManagerOptionShowPowerAlertKey: true]
        )
        peripheralManager = CBPeripheralManager(
            delegate: self,
            queue: nil,
            options: [CBPeripheralManagerOptionShowPowerAlertKey: true]
        )
    }

    deinit {
        scanStopWorkItem?.cancel()
        if isScanning { central?.stopScan() }
        if isAdvertising { peripheralManager?.stopAdvertising() }
    }

    // MARK: - Central (поиск станции)

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            bluetoothStatus = "Bluetooth: включён, ищу станцию..."
            startScanningIfNeeded()
        case .poweredOff:
            bluetoothStatus = "Bluetooth: выключен"
            resetScanState()
        case .unauthorized:
            bluetoothStatus = "Bluetooth: нет разрешения"
            resetScanState()
        case .unsupported:
            bluetoothStatus = "Bluetooth: не поддерживается"
            resetScanState()
        case .resetting:
            bluetoothStatus = "Bluetooth: сброс..."
            resetScanState()
        case .unknown:
            bluetoothStatus = "Bluetooth: неизвестное состояние"
        @unknown default:
            bluetoothStatus = "Bluetooth: неизвестное состояние"
        }
    }

    private func resetScanState() {
        scanStopWorkItem?.cancel()
        scanStopWorkItem = nil
        isScanning = false
    }

    private func startScanningIfNeeded() {
        guard let central, central.state == .poweredOn, !isScanning, !stationDetected else { return }
        isScanning = true
        central.scanForPeripherals(
            withServices: [Self.stationServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertised = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = localName ?? peripheral.name ?? ""
        let uuidMatches = advertised.contains(Self.stationServiceUUID)
        let nameMatches = name.lowercased().contains("jarvis")
        guard uuidMatches || nameMatches else { return }

        // Адрес сайта JARVIS DROP приходит в manufacturer data (в основном пакете или в scan response).
        if let url = Self.parseDropURL(from: advertisementData) {
            if stationDropURL != url {
                stationDropURL = url
            }
        }

        let firstDetection = !stationDetected
        if firstDetection {
            stationName = name.isEmpty ? "Jarvis Station" : name
            stationDetected = true
        }

        // Как только адрес получен — сканирование останавливаем. Если в этом пакете manufacturer
        // data ещё не было, продолжаем слушать дубликаты (следующий пакет/scan response), но не
        // дольше 8 секунд после первого обнаружения станции.
        if stationDropURL != nil {
            stopScanning()
        } else if firstDetection {
            scheduleScanStopFallback()
        }

        bluetoothStatus = dropStatusText(rssi: RSSI.intValue)
    }

    /// Разбор manufacturer data станции: company ID 0x4A56 (little-endian `56 4A`) + 6 байт
    /// `[port hi, port lo, ip0, ip1, ip2, ip3]`. Возвращает `http://<ip>:<port>/`.
    static func parseDropURL(from advertisementData: [String: Any]) -> String? {
        guard let raw = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              raw.count >= 8 else { return nil }
        let bytes = [UInt8](raw)
        let companyId = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        guard companyId == jarvisCompanyId else { return nil }
        let port = (Int(bytes[2]) << 8) | Int(bytes[3])
        let ipOctets = Array(bytes[4..<8])
        guard port > 0, port <= 65535, ipOctets[0] != 0 else { return nil }
        let ip = ipOctets.map { String($0) }.joined(separator: ".")
        return "http://\(ip):\(port)/"
    }

    private func dropStatusText(rssi: Int) -> String {
        let base = "Станция найдена: \(stationName) (RSSI \(rssi) дБм)"
        if let url = stationDropURL {
            return base + ", JARVIS DROP: \(url)"
        }
        return base
    }

    private func scheduleScanStopFallback() {
        guard scanStopWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scanStopWorkItem = nil
            if self.isScanning {
                self.stopScanning()
                self.bluetoothStatus = "Станция найдена: \(self.stationName) — адрес JARVIS DROP по BLE не получен. Проверь Wi‑Fi или укажи адрес вручную в настройках."
            }
        }
        scanStopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: work)
    }

    private func stopScanning() {
        scanStopWorkItem?.cancel()
        scanStopWorkItem = nil
        if isScanning {
            isScanning = false
            central?.stopScan()
        }
    }

    // MARK: - Peripheral (реклама присутствия iPhone)

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            startAdvertisingIfNeeded()
        case .unauthorized:
            bluetoothStatus = "Bluetooth: нет разрешения на рекламу присутствия"
        case .unsupported:
            bluetoothStatus = "Bluetooth: реклама присутствия не поддерживается"
        default:
            break
        }
    }

    private func startAdvertisingIfNeeded() {
        guard let peripheralManager, peripheralManager.state == .poweredOn, !isAdvertising else { return }
        isAdvertising = true
        peripheralManager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [Self.presenceServiceUUID],
            CBAdvertisementDataLocalNameKey: "Jarvis Companion"
        ])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            isAdvertising = false
            bluetoothStatus = "Bluetooth: реклама присутствия не запустилась (\(error.localizedDescription))"
        }
    }
}
