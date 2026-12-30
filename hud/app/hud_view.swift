import SwiftUI
import Combine
import UIKit

struct AstraLogEntry: Identifiable {
    let id: Int
    let text: String
}

final class AstraHUDModel: ObservableObject {
    @Published var phase: AstraPhase = .idle
    @Published var progress: Float = 0.0
    @Published var statusText: String = "Sẵn sàng • Nhấn Khởi Chạy Menu Nổi để bắt đầu"
    @Published var deviceLabel: String = "Chờ khởi tạo KRW"
    @Published var offsetSource: String = "Động (Metadata Live)"
    @Published var inMatch: Bool = false
    @Published var enemyCount: Int32 = 0
    @Published var liveFOV: Float = 60.0
    @Published var floatingVisible: Bool = false
    @Published var logs: [AstraLogEntry] = [
        AstraLogEntry(id: 0, text: "[AstraHUD] Sẵn sàng. Nhấn \"Khởi Chạy Menu Nổi\" khi bạn muốn bật.")
    ]
    @Published var logSerial: Int = 1

    // Default telemetry presets controlled live from the SpringBoard Floating Menu
    @Published var espEnabled: Bool = true
    @Published var showBots: Bool = false
    @Published var showLine: Bool = true
    @Published var showBox: Bool = true
    @Published var showHP: Bool = true
    @Published var showName: Bool = true
    @Published var showDistance: Bool = true
    @Published var showSkeleton: Bool = true
    @Published var wideCamEnabled: Bool = false
    @Published var wideCamFOV: Double = 60.0
    @Published var aimEnabled: Bool = false
    @Published var showAimFov: Bool = true
    @Published var aimFovRadius: Double = 110.0
    @Published var aimBone: Int32 = 0
    @Published var aimTrigger: Int32 = 3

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
            wideCamEnabled: wideCamEnabled,
            wideCamFOV: Float(wideCamFOV),
            aimEnabled: aimEnabled,
            showAimFov: showAimFov,
            aimFovRadius: Float(aimFovRadius),
            aimBone: aimBone,
            aimTrigger: aimTrigger
        )
    }

    func launchHUD() {
        guard phase != .initializing && phase != .preparingSB else { return }
        floatingVisible = true
        progress = 0.04
        appendLog("[UI] Bắt đầu khởi chạy Icon Nổi & Menu...")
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
                self.espEnabled = updated.espEnabled
                self.showBots = updated.showBots
                self.showLine = updated.showLine
                self.showBox = updated.showBox
                self.showHP = updated.showHP
                self.showName = updated.showName
                self.showDistance = updated.showDistance
                self.showSkeleton = updated.showSkeleton
                self.wideCamEnabled = updated.wideCamEnabled
                self.wideCamFOV = Double(updated.wideCamFOV)
                self.aimEnabled = updated.aimEnabled
                self.showAimFov = updated.showAimFov
                self.aimFovRadius = Double(updated.aimFovRadius)
                self.aimBone = updated.aimBone
                self.aimTrigger = updated.aimTrigger
            },
            { [weak self] line in
                self?.appendLog(line)
            }
        )
    }

    func toggleFloatingVisibility() {
        floatingVisible.toggle()
        AstraHUDSetFloatingVisible(floatingVisible)
        appendLog(floatingVisible ? "[UI] Đã bật lại Icon Nổi" : "[UI] Đã tạm ẩn Icon Nổi")
    }

    func shutdownSafely() {
        AstraHUDShutdown()
        phase = .idle
        progress = 0.0
        floatingVisible = false
        statusText = "Đã tắt sạch • Sẵn sàng khởi chạy lại"
        appendLog("[UI] Đã tắt menu nổi và giải phóng KRW an toàn")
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
                    Text("Tùy chỉnh ESP & Cam Xa trong Menu Nổi")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.62))
                }
                Spacer()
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
                    model.shutdownSafely()
                } label: {
                    Label("Tắt Menu & Dừng", systemImage: "power")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.20)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.orange.opacity(0.42), lineWidth: 0.8))
                        .foregroundColor(.orange)
                }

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
        case .idle, .failed: return "Khởi Chạy Menu Nổi"
        case .initializing: return "Đang khởi tạo KRW... \(pct)%"
        case .preparingSB: return "Đang gắn Icon Nổi... \(pct)%"
        case .running: return model.floatingVisible ? "Menu Nổi Đang Bật • Nhấn Để Ẩn" : "Đang Tạm Ẩn • Nhấn Để Hiện"
        case .paused: return "Hiện Lại Menu Nổi"
        @unknown default: return "Khởi Chạy Menu Nổi"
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
