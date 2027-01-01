import SwiftUI
import Combine
import UIKit

struct AstraLogEntry: Identifiable {
    let id: Int
    let text: String
}

struct AstraSettingsSignature: Equatable {
    var espEnabled: Bool
    var showBots: Bool
    var showLine: Bool
    var showBox: Bool
    var showHP: Bool
    var showName: Bool
    var showDistance: Bool
    var showSkeleton: Bool
    var espMaxDistance: Double
    var wideCamEnabled: Bool
    var wideCamFOV: Double
    var aimEnabled: Bool
    var silentAimEnabled: Bool
    var speedFireEnabled: Bool
    var noRecoilEnabled: Bool
    var noSpreadEnabled: Bool
    var noReloadEnabled: Bool
    var hideFromCapture: Bool
    var showAimFov: Bool
    var aimIgnoreBots: Bool
    var aimFovRadius: Double
    var aimBone: Int32
    var aimTrigger: Int32
    var randomBoneEnabled: Bool
    var orientationMode: Int
}

final class AstraHUDModel: ObservableObject {
    @Published var phase: AstraPhase = .idle
    @Published var progress: Float = 0.0
    @Published var statusText: String = "Sẵn sàng • Nhấn Khởi Chạy ESP Overlay để bắt đầu"
    @Published var deviceLabel: String = "Chờ khởi tạo KRW"
    @Published var offsetSource: String = "Động (Metadata Live)"
    @Published var inMatch: Bool = false
    @Published var enemyCount: Int32 = 0
    @Published var liveFOV: Float = 60.0
    @Published var floatingVisible: Bool = false
    @Published var logs: [AstraLogEntry] = [
        AstraLogEntry(id: 0, text: "[AstraHUD] Sẵn sàng. Nhấn \"Khởi Chạy ESP Overlay\" khi bạn muốn bật.")
    ]
    @Published var logSerial: Int = 1

    // Persistent HUD presets stored via UserDefaults
    @Published var espEnabled: Bool = true
    @Published var showBots: Bool = false
    @Published var showLine: Bool = true
    @Published var showBox: Bool = true
    @Published var showHP: Bool = true
    @Published var showName: Bool = true
    @Published var showDistance: Bool = true
    @Published var showSkeleton: Bool = true
    @Published var espMaxDistance: Double = 300.0
    @Published var wideCamEnabled: Bool = false
    @Published var wideCamFOV: Double = 60.0
    @Published var aimEnabled: Bool = false
    @Published var silentAimEnabled: Bool = false
    @Published var speedFireEnabled: Bool = false
    @Published var noRecoilEnabled: Bool = false
    @Published var noSpreadEnabled: Bool = false
    @Published var noReloadEnabled: Bool = false
    @Published var hideFromCapture: Bool = true
    @Published var showAimFov: Bool = true
    @Published var aimIgnoreBots: Bool = false
    @Published var aimFovRadius: Double = 110.0
    @Published var aimBone: Int32 = 0
    @Published var aimTrigger: Int32 = 3
    @Published var randomBoneEnabled: Bool = false
    @Published var orientationMode: Int = 0

    private var isRestoringSettings: Bool = false

    private enum DefaultsKey {
        static let espEnabled      = "AstraHUD.espEnabled"
        static let showBots        = "AstraHUD.showBots"
        static let showLine        = "AstraHUD.showLine"
        static let showBox         = "AstraHUD.showBox"
        static let showHP          = "AstraHUD.showHP"
        static let showName        = "AstraHUD.showName"
        static let showDistance    = "AstraHUD.showDistance"
        static let showSkeleton    = "AstraHUD.showSkeleton"
        static let espMaxDistance  = "AstraHUD.espMaxDistance"
        static let wideCamEnabled  = "AstraHUD.wideCamEnabled"
        static let wideCamFOV      = "AstraHUD.wideCamFOV"
        static let aimEnabled       = "AstraHUD.aimEnabled"
        static let silentAimEnabled = "AstraHUD.silentAimEnabled"
        static let speedFireEnabled = "AstraHUD.speedFireEnabled"
        static let noRecoilEnabled  = "AstraHUD.noRecoilEnabled"
        static let noSpreadEnabled  = "AstraHUD.noSpreadEnabled"
        static let noReloadEnabled  = "AstraHUD.noReloadEnabled"
        static let hideFromCapture  = "AstraHUD.hideFromCapture"
        static let showAimFov      = "AstraHUD.showAimFov"
        static let aimIgnoreBots   = "AstraHUD.aimIgnoreBots"
        static let aimFovRadius    = "AstraHUD.aimFovRadius"
        static let aimBone         = "AstraHUD.aimBone"
        static let aimTrigger      = "AstraHUD.aimTrigger"
        static let randomBoneEnabled = "AstraHUD.randomBoneEnabled"
        static let orientationMode = "AstraHUD.orientationMode"
    }

    init() {
        loadSavedConfig()
    }

    private static func loadBool(_ key: String, defaultVal: Bool) -> Bool {
        let ud = UserDefaults.standard
        return ud.object(forKey: key) != nil ? ud.bool(forKey: key) : defaultVal
    }

    private static func loadDouble(_ key: String, defaultVal: Double, minVal: Double, maxVal: Double) -> Double {
        let ud = UserDefaults.standard
        guard let num = ud.object(forKey: key) as? NSNumber else { return defaultVal }
        let v = num.doubleValue
        guard v.isFinite else { return defaultVal }
        return min(max(v, minVal), maxVal)
    }

    private static func loadInt(_ key: String, defaultVal: Int, minVal: Int, maxVal: Int) -> Int {
        let ud = UserDefaults.standard
        guard let num = ud.object(forKey: key) as? NSNumber else { return defaultVal }
        return min(max(num.intValue, minVal), maxVal)
    }

    private func loadSavedConfig() {
        isRestoringSettings = true
        defer { isRestoringSettings = false }
        espEnabled      = Self.loadBool(DefaultsKey.espEnabled, defaultVal: true)
        showBots        = Self.loadBool(DefaultsKey.showBots, defaultVal: false)
        showLine        = Self.loadBool(DefaultsKey.showLine, defaultVal: true)
        showBox         = Self.loadBool(DefaultsKey.showBox, defaultVal: true)
        showHP          = Self.loadBool(DefaultsKey.showHP, defaultVal: true)
        showName        = Self.loadBool(DefaultsKey.showName, defaultVal: true)
        showDistance    = Self.loadBool(DefaultsKey.showDistance, defaultVal: true)
        showSkeleton    = Self.loadBool(DefaultsKey.showSkeleton, defaultVal: true)
        espMaxDistance  = Self.loadDouble(DefaultsKey.espMaxDistance, defaultVal: 300.0, minVal: 50.0, maxVal: 500.0)
        wideCamEnabled  = Self.loadBool(DefaultsKey.wideCamEnabled, defaultVal: false)
        wideCamFOV      = Self.loadDouble(DefaultsKey.wideCamFOV, defaultVal: 60.0, minVal: 50.0, maxVal: 115.0)
        aimEnabled       = Self.loadBool(DefaultsKey.aimEnabled, defaultVal: false)
        silentAimEnabled = Self.loadBool(DefaultsKey.silentAimEnabled, defaultVal: false)
        if aimEnabled && silentAimEnabled {
            silentAimEnabled = false
        }
        speedFireEnabled = Self.loadBool(DefaultsKey.speedFireEnabled, defaultVal: false)
        noRecoilEnabled  = Self.loadBool(DefaultsKey.noRecoilEnabled, defaultVal: false)
        noSpreadEnabled  = Self.loadBool(DefaultsKey.noSpreadEnabled, defaultVal: false)
        noReloadEnabled  = Self.loadBool(DefaultsKey.noReloadEnabled, defaultVal: false)
        hideFromCapture  = Self.loadBool(DefaultsKey.hideFromCapture, defaultVal: true)
        showAimFov      = Self.loadBool(DefaultsKey.showAimFov, defaultVal: true)
        aimIgnoreBots   = Self.loadBool(DefaultsKey.aimIgnoreBots, defaultVal: false)
        aimFovRadius    = Self.loadDouble(DefaultsKey.aimFovRadius, defaultVal: 110.0, minVal: 40.0, maxVal: 260.0)
        aimBone         = Int32(Self.loadInt(DefaultsKey.aimBone, defaultVal: 0, minVal: 0, maxVal: 2))
        aimTrigger      = Int32(Self.loadInt(DefaultsKey.aimTrigger, defaultVal: 3, minVal: 0, maxVal: 3))
        randomBoneEnabled = Self.loadBool(DefaultsKey.randomBoneEnabled, defaultVal: false)
        orientationMode = Self.loadInt(DefaultsKey.orientationMode, defaultVal: 0, minVal: 0, maxVal: 3)
    }

    private func saveConfig() {
        let ud = UserDefaults.standard
        ud.set(espEnabled, forKey: DefaultsKey.espEnabled)
        ud.set(showBots, forKey: DefaultsKey.showBots)
        ud.set(showLine, forKey: DefaultsKey.showLine)
        ud.set(showBox, forKey: DefaultsKey.showBox)
        ud.set(showHP, forKey: DefaultsKey.showHP)
        ud.set(showName, forKey: DefaultsKey.showName)
        ud.set(showDistance, forKey: DefaultsKey.showDistance)
        ud.set(showSkeleton, forKey: DefaultsKey.showSkeleton)
        ud.set(espMaxDistance, forKey: DefaultsKey.espMaxDistance)
        ud.set(wideCamEnabled, forKey: DefaultsKey.wideCamEnabled)
        ud.set(wideCamFOV, forKey: DefaultsKey.wideCamFOV)
        ud.set(aimEnabled, forKey: DefaultsKey.aimEnabled)
        ud.set(silentAimEnabled, forKey: DefaultsKey.silentAimEnabled)
        ud.set(speedFireEnabled, forKey: DefaultsKey.speedFireEnabled)
        ud.set(noRecoilEnabled, forKey: DefaultsKey.noRecoilEnabled)
        ud.set(noSpreadEnabled, forKey: DefaultsKey.noSpreadEnabled)
        ud.set(noReloadEnabled, forKey: DefaultsKey.noReloadEnabled)
        ud.set(hideFromCapture, forKey: DefaultsKey.hideFromCapture)
        ud.set(showAimFov, forKey: DefaultsKey.showAimFov)
        ud.set(aimIgnoreBots, forKey: DefaultsKey.aimIgnoreBots)
        ud.set(aimFovRadius, forKey: DefaultsKey.aimFovRadius)
        ud.set(Int(aimBone), forKey: DefaultsKey.aimBone)
        ud.set(Int(aimTrigger), forKey: DefaultsKey.aimTrigger)
        ud.set(randomBoneEnabled, forKey: DefaultsKey.randomBoneEnabled)
        ud.set(orientationMode, forKey: DefaultsKey.orientationMode)
    }

    var settingsSignature: AstraSettingsSignature {
        AstraSettingsSignature(
            espEnabled: espEnabled,
            showBots: showBots,
            showLine: showLine,
            showBox: showBox,
            showHP: showHP,
            showName: showName,
            showDistance: showDistance,
            showSkeleton: showSkeleton,
            espMaxDistance: espMaxDistance,
            wideCamEnabled: wideCamEnabled,
            wideCamFOV: wideCamFOV,
            aimEnabled: aimEnabled,
            silentAimEnabled: silentAimEnabled && !aimEnabled,
            speedFireEnabled: speedFireEnabled,
            noRecoilEnabled: noRecoilEnabled,
            noSpreadEnabled: noSpreadEnabled,
            noReloadEnabled: noReloadEnabled,
            hideFromCapture: hideFromCapture,
            showAimFov: showAimFov,
            aimIgnoreBots: aimIgnoreBots,
            aimFovRadius: aimFovRadius,
            aimBone: aimBone,
            aimTrigger: aimTrigger,
            randomBoneEnabled: randomBoneEnabled,
            orientationMode: orientationMode
        )
    }

    func setAimEnabled(_ enabled: Bool) {
        aimEnabled = enabled
        if enabled && silentAimEnabled {
            silentAimEnabled = false
        }
        pushConfigLive()
    }

    func setSilentAimEnabled(_ enabled: Bool) {
        silentAimEnabled = enabled
        if enabled && aimEnabled {
            aimEnabled = false
        }
        pushConfigLive()
    }

    func setAimMode(_ mode: Int) {
        switch mode {
        case 1:
            aimEnabled = true
            silentAimEnabled = false
        case 2:
            aimEnabled = false
            silentAimEnabled = true
        default:
            aimEnabled = false
            silentAimEnabled = false
        }
        pushConfigLive()
    }

    func pushConfigLive() {
        guard !isRestoringSettings else { return }
        saveConfig()
        AstraHUDUpdateConfig(makeConfig())
        AstraHUDSetOrientationMode(orientationMode)
    }

    func makeConfig() -> AstraHUDConfig {
        AstraHUDConfig(
            espEnabled: espEnabled,
            showBots: showBots,
            showLine: showLine,
            showBox: showBox,
            showHP: showHP,
            showName: showName,
            showDistance: showDistance,
            showSkeleton: showSkeleton,
            espMaxDistance: Float(espMaxDistance),
            wideCamEnabled: wideCamEnabled,
            wideCamFOV: Float(wideCamFOV),
            aimEnabled: aimEnabled,
            silentAimEnabled: silentAimEnabled && !aimEnabled,
            speedFireEnabled: speedFireEnabled,
            noRecoilEnabled: noRecoilEnabled,
            noSpreadEnabled: noSpreadEnabled,
            noReloadEnabled: noReloadEnabled,
            hideFromCapture: hideFromCapture,
            showAimFov: showAimFov,
            aimIgnoreBots: aimIgnoreBots,
            aimFovRadius: Float(aimFovRadius),
            aimBone: aimBone,
            aimTrigger: aimTrigger,
            randomBoneEnabled: randomBoneEnabled
        )
    }

    func launchHUD() {
        guard phase != .initializing && phase != .preparingSB else { return }
        floatingVisible = true
        progress = 0.04
        appendLog("[UI] Bắt đầu khởi chạy ESP Overlay...")
        AstraHUDLaunch(
            makeConfig(),
            { [weak self] phase, progress, status, inMatch, enemies, liveFOV, offSrc in
                guard let self = self else { return }
                self.phase = phase
                self.progress = progress
                self.statusText = status
                self.inMatch = inMatch
                self.enemyCount = enemies
                self.liveFOV = liveFOV
                self.offsetSource = offSrc
                let lbl = AstraHUDDeviceLabel()
                if !lbl.isEmpty { self.deviceLabel = lbl }
            },
            { [weak self] updated in
                guard let self = self else { return }
                self.isRestoringSettings = true
                self.espEnabled = updated.espEnabled
                self.showBots = updated.showBots
                self.showLine = updated.showLine
                self.showBox = updated.showBox
                self.showHP = updated.showHP
                self.showName = updated.showName
                self.showDistance = updated.showDistance
                self.showSkeleton = updated.showSkeleton
                self.espMaxDistance = Double(updated.espMaxDistance)
                self.wideCamEnabled = updated.wideCamEnabled
                self.wideCamFOV = Double(updated.wideCamFOV)
                self.aimEnabled = updated.aimEnabled
                self.silentAimEnabled = updated.silentAimEnabled && !updated.aimEnabled
                self.speedFireEnabled = updated.speedFireEnabled
                self.noRecoilEnabled = updated.noRecoilEnabled
                self.noSpreadEnabled = updated.noSpreadEnabled
                self.noReloadEnabled = updated.noReloadEnabled
                self.hideFromCapture = updated.hideFromCapture
                self.showAimFov = updated.showAimFov
                self.aimIgnoreBots = updated.aimIgnoreBots
                self.aimFovRadius = Double(updated.aimFovRadius)
                self.aimBone = updated.aimBone
                self.aimTrigger = updated.aimTrigger
                self.randomBoneEnabled = updated.randomBoneEnabled
                self.isRestoringSettings = false
                self.saveConfig()
            },
            { [weak self] line in
                self?.appendLog(line)
            }
        )
        AstraHUDSetOrientationMode(orientationMode)
    }

    func toggleFloatingVisibility() {
        floatingVisible.toggle()
        AstraHUDSetFloatingVisible(floatingVisible)
        appendLog(floatingVisible ? "[UI] Đã bật lại ESP Overlay" : "[UI] Đã tạm ẩn ESP Overlay")
    }

    func shutdownSafely() {
        AstraHUDShutdown()
        phase = .idle
        progress = 0.0
        floatingVisible = false
        statusText = "Đã tắt sạch • Sẵn sàng khởi chạy lại"
        appendLog("[UI] Đã tắt ESP Overlay và giải phóng KRW an toàn")
    }

    func respring() {
        appendLog("[UI] Yêu cầu Respring...")
        AstraHUDTriggerRespring { [weak self] ok, msg in
            self?.statusText = msg
            self?.appendLog("[UI] \(msg)")
            if ok { self?.phase = .idle }
        }
    }

    func copyLogs() {
        UIPasteboard.general.string = logs.map(\.text).joined(separator: "\n")
        appendLog("[UI] Đã sao chép toàn bộ log")
    }

    func saveLogsToFile() {
        let content = logs.map(\.text).joined(separator: "\n")
        guard !content.isEmpty else {
            appendLog("[UI] Log đang trống, chưa có dữ liệu để lưu")
            return
        }
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            appendLog("[UI] Không tìm thấy thư mục Documents để lưu log")
            return
        }
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        let fname = "AstraHUD_Log_\(df.string(from: Date())).txt"
        let fileURL = docs.appendingPathComponent(fname)
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            appendLog("[UI] Đã lưu log ra file: \(fname) (\(logs.count) dòng)")
            presentShareSheet(for: fileURL)
        } catch {
            appendLog("[UI] Lỗi lưu log ra file: \(error.localizedDescription)")
        }
    }

    func runTestAndDump() {
        appendLog("[UI] Đang đọc RAM SpringBoard & FF VN ([RAM-DUMP])...")
        AstraHUDRunDiagnosticsAndTestOverlay()
    }

    func clearLogs() {
        logs.removeAll()
    }

    private func presentShareSheet(for url: URL) {
        DispatchQueue.main.async {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
            guard let rootVC = activeScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
                    ?? activeScene?.windows.first?.rootViewController else {
                return
            }
            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }
            let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let pop = av.popoverPresentationController {
                pop.sourceView = topVC.view
                pop.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 1, height: 1)
                pop.permittedArrowDirections = []
            }
            topVC.present(av, animated: true)
        }
    }

    private func appendLog(_ line: String) {
        logSerial += 1
        logs.append(AstraLogEntry(id: logSerial, text: line))
        if logs.count > 2000 {
            logs.removeFirst(logs.count - 2000)
        }
    }
}

struct HUDView: View {
    @StateObject private var model = AstraHUDModel()
    @State private var pulse = false
    @State private var showSettings = false

    private var accentGrad: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.18, green: 0.86, blue: 1.0),
                     Color(red: 0.44, green: 0.46, blue: 1.0)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.043, blue: 0.075).ignoresSafeArea()
            RadialGradient(
                colors: [Color(red: 0.10, green: 0.42, blue: 0.65).opacity(0.28), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 380
            ).ignoresSafeArea()
            RadialGradient(
                colors: [Color(red: 0.36, green: 0.22, blue: 0.72).opacity(0.22), .clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 360
            ).ignoresSafeArea()

            VStack(spacing: 14) {
                controlHeaderCard
                statusCard
                logConsoleCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .sheet(isPresented: $showSettings) {
            AstraSettingsSheet(model: model)
        }
    }

    private var controlHeaderCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(accentGrad.opacity(0.18))
                        .frame(width: 56, height: 56)
                        .scaleEffect(pulse ? 1.08 : 0.96)
                    Circle()
                        .stroke(accentGrad, lineWidth: 2)
                        .frame(width: 52, height: 52)
                    Image(systemName: "scope")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(accentGrad)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("ASTRA HUD")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("FF VN")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.cyan.opacity(0.22)))
                            .overlay(Capsule().stroke(Color.cyan.opacity(0.5), lineWidth: 0.8))
                            .foregroundColor(Color(red: 0.45, green: 0.92, blue: 1.0))
                    }
                    Text("Chế độ siêu mượt 60Hz • Chỉnh tính năng trong Cài Đặt")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.62))
                }
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Color(red: 0.45, green: 0.94, blue: 1.0))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.cyan.opacity(0.16)))
                        .overlay(Circle().stroke(Color.cyan.opacity(0.45), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Button {
                if model.phase == .running || model.phase == .paused {
                    model.toggleFloatingVisibility()
                } else {
                    model.launchHUD()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: primaryButtonIcon)
                        .font(.system(size: 18, weight: .semibold))
                    Text(primaryButtonTitle)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Spacer()
                    if model.phase == .initializing || model.phase == .preparingSB {
                        Text("\(Int((model.progress * 100).rounded()))%")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.white.opacity(0.20)))
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .opacity(0.75)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(primaryButtonFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(.white.opacity(0.22), lineWidth: 1)
                )
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                Button {
                    showSettings = true
                } label: {
                    Label("Cài Đặt", systemImage: "gearshape.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.cyan.opacity(0.20)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.cyan.opacity(0.45), lineWidth: 0.8))
                        .foregroundColor(Color(red: 0.45, green: 0.94, blue: 1.0))
                }
                .buttonStyle(.plain)

                Button {
                    model.shutdownSafely()
                } label: {
                    Label("Tắt & Dừng", systemImage: "power")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.20)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.orange.opacity(0.42), lineWidth: 0.8))
                        .foregroundColor(.orange)
                }
                .buttonStyle(.plain)

                Button {
                    model.respring()
                } label: {
                    Label("Respring", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.red.opacity(0.18)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.red.opacity(0.38), lineWidth: 0.8))
                        .foregroundColor(.red)
                }
                .buttonStyle(.plain)
            }

            Button {
                model.runTestAndDump()
            } label: {
                Label("Dump RAM & Kiểm Tra Overlay ([RAM-DUMP])", systemImage: "stethoscope")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.cyan.opacity(0.16)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.cyan.opacity(0.42), lineWidth: 0.8))
                    .foregroundColor(Color(red: 0.45, green: 0.94, blue: 1.0))
            }
            .buttonStyle(.plain)
        }
        .padding(15)
        .background(glassCardBackground)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(model.statusText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Spacer()
                if model.phase == .initializing || model.phase == .preparingSB {
                    Text("\(Int((model.progress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.cyan.opacity(0.24)))
                        .foregroundColor(.cyan)
                } else if model.inMatch {
                    Text("\(model.enemyCount) Địch")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.green.opacity(0.25)))
                        .foregroundColor(.green)
                }
            }

            if model.phase == .initializing || model.phase == .preparingSB {
                ProgressView(value: Double(model.progress), total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(Color(red: 0.20, green: 0.88, blue: 1.0))
                    .animation(.easeOut(duration: 0.2), value: model.progress)
            }

            Divider().overlay(.white.opacity(0.08))

            HStack(spacing: 10) {
                statPill(icon: "cpu", title: "Kernel", val: model.deviceLabel)
                statPill(icon: "wand.and.stars", title: "Offsets", val: model.offsetSource)
            }
        }
        .padding(13)
        .background(glassCardBackground)
    }

    private func statPill(icon: String, title: String, val: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.cyan)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.5))
                Text(val)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.05)))
    }

    private var logConsoleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.cyan)
                Text("NHẬT KÝ HỆ THỐNG (LOG)")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                Button("Copy") { model.copyLogs() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.cyan)
                Button("Lưu File") { model.saveLogsToFile() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.green)
                Button("Xoá") { model.clearLogs() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.55))
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if model.logs.isEmpty {
                            Text("Đang chờ log từ hệ thống...")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.white.opacity(0.4))
                        } else {
                            ForEach(model.logs) { item in
                                Text(item.text)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(logColor(for: item.text))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                    .id(item.id)
                            }
                        }
                    }
                    .padding(10)
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.38)))
                .onChange(of: model.logSerial) { _, _ in
                    if let lastID = model.logs.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(glassCardBackground)
    }

    private func logColor(for line: String) -> Color {
        let lower = line.lowercased()
        if lower.contains("lỗi") || lower.contains("fail") || lower.contains("error") {
            return Color(red: 1.0, green: 0.42, blue: 0.46)
        }
        if lower.contains("thành công") || lower.contains("initialized") || lower.contains("sẵn sàng") {
            return Color(red: 0.35, green: 0.94, blue: 0.62)
        }
        return .white.opacity(0.84)
    }

    private var primaryButtonIcon: String {
        switch model.phase {
        case .running: return model.floatingVisible ? "eye.slash.fill" : "eye.fill"
        case .paused: return "eye.fill"
        default: return "play.circle.fill"
        }
    }

    private var primaryButtonTitle: String {
        let pct = Int((model.progress * 100).rounded())
        switch model.phase {
        case .idle, .failed: return "Khởi Chạy ESP Overlay"
        case .initializing: return "Đang khởi tạo KRW... \(pct)%"
        case .preparingSB: return "Đang gắn Overlay... \(pct)%"
        case .running: return model.floatingVisible ? "ESP Overlay Đang Bật • Nhấn Để Ẩn" : "Đang Tạm Ẩn • Nhấn Để Hiện"
        case .paused: return "Hiện Lại ESP Overlay"
        @unknown default: return "Khởi Chạy ESP Overlay"
        }
    }

    private var primaryButtonFill: AnyShapeStyle {
        if model.phase == .failed {
            return AnyShapeStyle(Color(red: 0.78, green: 0.20, blue: 0.26))
        }
        if model.phase == .running && model.floatingVisible {
            return AnyShapeStyle(LinearGradient(colors: [Color(red: 0.08, green: 0.54, blue: 0.44),
                                                         Color(red: 0.10, green: 0.46, blue: 0.68)],
                                                startPoint: .leading, endPoint: .trailing))
        }
        return AnyShapeStyle(LinearGradient(colors: [Color(red: 0.12, green: 0.52, blue: 0.88),
                                                     Color(red: 0.36, green: 0.34, blue: 0.86)],
                                            startPoint: .leading, endPoint: .trailing))
    }

    private var glassCardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.white.opacity(0.055))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 1)
            )
    }

    private var statusDotColor: Color {
        switch model.phase {
        case .running: return .green
        case .initializing, .preparingSB: return .cyan
        case .paused: return .orange
        case .failed: return .red
        default: return .gray
        }
    }
}

struct AstraSettingsSheet: View {
    @ObservedObject var model: AstraHUDModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.04, green: 0.05, blue: 0.09).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        espSection
                        aimbotSection
                        captureSection
                        wideCamSection
                        orientationSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Cài Đặt Astra HUD")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Xong") {
                        model.pushConfigLive()
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: model.settingsSignature) { _, _ in
            model.pushConfigLive()
        }
    }

    private var espSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("ESP HIỂN THỊ", icon: "eye.fill", color: .cyan)
            toggleRow("Bật ESP", isOn: $model.espEnabled)
            toggleRow("Hiện Bot (Tắt = Chỉ Địch Thật)", isOn: $model.showBots)
            toggleRow("Đường Kẻ (Line)", isOn: $model.showLine)
            toggleRow("Khung 2D (Box)", isOn: $model.showBox)
            toggleRow("Thanh Máu (HP)", isOn: $model.showHP)
            toggleRow("Tên Player", isOn: $model.showName)
            toggleRow("Khoảng Cách", isOn: $model.showDistance)
            toggleRow("Xương (Skeleton)", isOn: $model.showSkeleton)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Khoảng Cách Hiện ESP")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.86))
                    Spacer()
                    Text("\(Int(model.espMaxDistance.rounded())) m")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.cyan)
                }
                Slider(value: $model.espMaxDistance, in: 50...500, step: 10)
                    .tint(.cyan)
            }
        }
        .padding(14)
        .background(cardBg)
    }

    private var aimModeBinding: Binding<Int> {
        Binding(
            get: {
                if model.aimEnabled { return 1 }
                if model.silentAimEnabled { return 2 }
                return 0
            },
            set: { model.setAimMode($0) }
        )
    }

    private var aimbotSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("AIMBOT & VŨ KHÍ (RAM AN TOÀN)", icon: "scope", color: Color(red: 1.0, green: 0.35, blue: 0.42))
            VStack(alignment: .leading, spacing: 6) {
                Text("Chế Độ Hỗ Trợ Ngắm")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.65))
                Picker("Chế Độ Ngắm", selection: aimModeBinding) {
                    Text("Tắt").tag(0)
                    Text("Aimbot").tag(1)
                    Text("Silent Aim").tag(2)
                }
                .pickerStyle(.segmented)
            }
            toggleRow("Tốc Độ Bắn (Speed Fire X2)", isOn: $model.speedFireEnabled)
            toggleRow("Không Giật (No Recoil)", isOn: $model.noRecoilEnabled)
            toggleRow("Đạn Thẳng (No Spread)", isOn: $model.noSpreadEnabled)
            toggleRow("Vô Hạn Đạn / No Reload", isOn: $model.noReloadEnabled)
            toggleRow("Hiện Vòng FOV", isOn: $model.showAimFov)
            toggleRow("Bỏ Qua Bot", isOn: $model.aimIgnoreBots)
            toggleRow("Ngẫu Nhiên Xương (Random Bone)", isOn: $model.randomBoneEnabled)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Bán Kính Vòng FOV")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.86))
                    Spacer()
                    Text("\(Int(model.aimFovRadius.rounded())) px")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.cyan)
                }
                Slider(value: $model.aimFovRadius, in: 40...260, step: 1)
                    .tint(.cyan)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Vị Trí Ngắm")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.65))
                Picker("Vị Trí Ngắm", selection: $model.aimBone) {
                    Text("Đầu").tag(Int32(0))
                    Text("Cổ").tag(Int32(1))
                    Text("Bụng").tag(Int32(2))
                }
                .pickerStyle(.segmented)
                .disabled(model.randomBoneEnabled)
                .opacity(model.randomBoneEnabled ? 0.45 : 1.0)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Chế Độ Kích Hoạt Aim")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.65))
                Picker("Chế Độ Aim", selection: $model.aimTrigger) {
                    Text("Luôn").tag(Int32(0))
                    Text("Bắn").tag(Int32(1))
                    Text("Ngắm").tag(Int32(2))
                    Text("Bắn+Ngắm").tag(Int32(3))
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(14)
        .background(cardBg)
    }

    private var captureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("BẢO MẬT QUAY & CHỤP", icon: "eye.slash.fill", color: .purple)
            toggleRow("Ẩn Quay Màn Hình/Ảnh/Stream", isOn: $model.hideFromCapture)
        }
        .padding(14)
        .background(cardBg)
    }

    private var wideCamSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("CAM XA (FOV)", icon: "camera.metering.wide", color: .mint)
            toggleRow("Bật Cam Xa", isOn: $model.wideCamEnabled)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Tầm Nhìn Camera")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.86))
                    Spacer()
                    Text("\(Int(model.wideCamFOV.rounded()))°")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(.cyan)
                }
                Slider(value: $model.wideCamFOV, in: 50...115, step: 1)
                    .tint(.cyan)
            }
        }
        .padding(14)
        .background(cardBg)
    }

    private var orientationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("HƯỚNG MÀN HÌNH", icon: "rotate.right", color: .indigo)
            Picker("Hướng Màn Hình", selection: $model.orientationMode) {
                Text("Tự Động").tag(0)
                Text("Ngang Trái").tag(1)
                Text("Ngang Phải").tag(2)
                Text("Dọc").tag(3)
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(cardBg)
    }

    private func sectionTitle(_ title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.82))
        }
    }

    private func toggleRow(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
        }
        .tint(Color(red: 0.16, green: 0.86, blue: 0.56))
    }

    private var cardBg: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 1)
            )
    }
}
