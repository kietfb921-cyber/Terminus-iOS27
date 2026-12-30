import SwiftUI
import Combine

final class AstraHUDModel: ObservableObject {
    @Published var phase: AstraPhase = .idle
    @Published var statusText: String = "Đang chuẩn bị khởi chạy..."
    @Published var deviceLabel: String = "Tự động nhận diện Kernel iOS 27"
    @Published var offsetSource: String = "Động (Metadata Live)"
    @Published var inMatch: Bool = false
    @Published var enemyCount: Int32 = 0
    @Published var liveFOV: Float = 60.0
    @Published var floatingVisible: Bool = true
    @Published var showLogs: Bool = false
    @Published var logs: [String] = []

    // Feature toggles mirrored bi-directionally with SpringBoard floating menu
    @Published var espEnabled: Bool = true { didSet { pushConfig() } }
    @Published var showLine: Bool = true { didSet { pushConfig() } }
    @Published var showBox: Bool = true { didSet { pushConfig() } }
    @Published var showHP: Bool = true { didSet { pushConfig() } }
    @Published var showName: Bool = true { didSet { pushConfig() } }
    @Published var showDistance: Bool = true { didSet { pushConfig() } }
    @Published var showSkeleton: Bool = true { didSet { pushConfig() } }
    @Published var wideCamEnabled: Bool = false { didSet { pushConfig() } }
    @Published var wideCamFOV: Double = 60.0 { didSet { pushConfig() } }

    private var suppressSync = false
    private var didAutoLaunch = false

    func makeConfig() -> AstraHUDConfig {
        AstraHUDConfig(
            espEnabled: espEnabled,
            showLine: showLine,
            showBox: showBox,
            showHP: showHP,
            showName: showName,
            showDistance: showDistance,
            showSkeleton: showSkeleton,
            wideCamEnabled: wideCamEnabled,
            wideCamFOV: Float(wideCamFOV)
        )
    }

    private func pushConfig() {
        guard !suppressSync else { return }
        AstraHUDUpdateConfig(makeConfig())
    }

    func autoStartIfNeeded() {
        guard !didAutoLaunch else { return }
        didAutoLaunch = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.launchHUD()
        }
    }

    func launchHUD() {
        floatingVisible = true
        AstraHUDLaunch(
            makeConfig(),
            { [weak self] phase, status, inMatch, enemies, liveFOV, offSrc in
                guard let self = self else { return }
                self.phase = phase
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
                self.suppressSync = true
                self.espEnabled = updated.espEnabled
                self.showLine = updated.showLine
                self.showBox = updated.showBox
                self.showHP = updated.showHP
                self.showName = updated.showName
                self.showDistance = updated.showDistance
                self.showSkeleton = updated.showSkeleton
                self.wideCamEnabled = updated.wideCamEnabled
                self.wideCamFOV = Double(updated.wideCamFOV)
                self.suppressSync = false
            },
            { [weak self] line in
                guard let self = self else { return }
                self.logs.append(line)
                if self.logs.count > 120 {
                    self.logs.removeFirst(self.logs.count - 120)
                }
            }
        )
    }

    func toggleFloatingVisibility() {
        floatingVisible.toggle()
        AstraHUDSetFloatingVisible(floatingVisible)
    }

    func shutdownSafely() {
        AstraHUDShutdown()
        phase = .idle
        floatingVisible = false
        statusText = "Đã dừng sạch • Sẵn sàng khởi chạy lại"
    }

    func respring() {
        AstraHUDTriggerRespring { [weak self] ok, msg in
            self?.statusText = msg
            if ok { self?.phase = .idle }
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
            // Deep Obsidian Ambient Canvas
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

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    heroHeader
                    statusTelemetryCard
                    featuresGridCard
                    wideCamSliderCard
                    actionStrip
                    if model.showLogs {
                        logConsoleCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                pulse = true
            }
            model.autoStartIfNeeded()
        }
    }

    private var heroHeader: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(accentGrad.opacity(0.18))
                        .frame(width: 58, height: 58)
                        .scaleEffect(pulse ? 1.08 : 0.96)
                    Circle()
                        .stroke(accentGrad, lineWidth: 2)
                        .frame(width: 54, height: 54)
                    Image(systemName: "scope")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(accentGrad)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("ASTRA HUD")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("FF VN")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.cyan.opacity(0.22)))
                            .overlay(Capsule().stroke(Color.cyan.opacity(0.5), lineWidth: 0.8))
                            .foregroundColor(Color(red: 0.45, green: 0.92, blue: 1.0))
                    }
                    Text("External PMAP Telemetry • Dynamic Offsets")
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
                    Image(systemName: model.phase == .running ? (model.floatingVisible ? "checkmark.circle.fill" : "eye.fill") : "play.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text(primaryButtonTitle)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Spacer()
                    if model.phase == .initializing || model.phase == .preparingSB {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .opacity(0.75)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(primaryButtonFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.white.opacity(0.22), lineWidth: 1)
                )
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(glassCardBackground)
    }

    private var primaryButtonTitle: String {
        switch model.phase {
        case .idle, .failed: return "Khởi Chạy Icon Nổi & Menu"
        case .initializing: return "Đang khởi tạo Kernel Read/Write..."
        case .preparingSB: return "Đang gắn Menu Nổi SpringBoard..."
        case .running: return model.floatingVisible ? "Menu Nổi Đang Bật • Nhấn Để Ẩn" : "Đang Tạm Ẩn • Nhấn Để Hiện"
        case .paused: return "Đã Ẩn • Nhấn Để Hiện Menu Nổi"
        @unknown default: return "Khởi Chạy"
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

    private var statusTelemetryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(model.statusText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                if model.inMatch {
                    Text("\(model.enemyCount) Địch")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.green.opacity(0.25)))
                        .foregroundColor(.green)
                }
            }

            Divider().overlay(.white.opacity(0.08))

            HStack(spacing: 12) {
                statPill(icon: "cpu", title: "Kernel", val: model.deviceLabel)
                statPill(icon: "wand.and.stars", title: "Offsets", val: model.offsetSource)
            }
        }
        .padding(14)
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
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.05)))
    }

    private var featuresGridCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("HIỂN THỊ OVERLAY (ESP)")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.0)
                    .foregroundColor(.white.opacity(0.55))
                Spacer()
                Text("Đồng bộ trực tiếp với Menu Nổi")
                    .font(.system(size: 11))
                    .foregroundColor(.cyan.opacity(0.85))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                featureTile("Bật ESP", sub: "Công tắc chính", icon: "eye.fill", on: $model.espEnabled)
                featureTile("Đường Kẻ", sub: "Top Center trắng", icon: "line.diagonal", on: $model.showLine)
                featureTile("Khung 2D", sub: "Box viền trắng", icon: "viewfinder", on: $model.showBox)
                featureTile("Thanh Máu", sub: "Trái Box (>75% xanh)", icon: "heart.text.square.fill", on: $model.showHP)
                featureTile("Tên Player", sub: "Hiển thị biệt danh", icon: "person.text.rectangle", on: $model.showName)
                featureTile("Khoảng Cách", sub: "Đơn vị mét (m)", icon: "ruler.fill", on: $model.showDistance)
                featureTile("Xương (Skeleton)", sub: "Lộ trắng • Khuất đỏ", icon: "figure.stand", on: $model.showSkeleton)
                featureTile("Cam Xa (FOV)", sub: "Kéo tầm nhìn", icon: "camera.metering.center.weighted", on: $model.wideCamEnabled)
            }
        }
        .padding(14)
        .background(glassCardBackground)
    }

    private func featureTile(_ title: String, sub: String, icon: String, on: Binding<Bool>) -> some View {
        Button {
            on.wrappedValue.toggle()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(on.wrappedValue ? .cyan : .white.opacity(0.45))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(sub)
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Circle()
                    .fill(on.wrappedValue ? Color.green : Color.white.opacity(0.18))
                    .frame(width: 8, height: 8)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(on.wrappedValue ? Color.cyan.opacity(0.14) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(on.wrappedValue ? Color.cyan.opacity(0.45) : Color.white.opacity(0.07), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var wideCamSliderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle(isOn: $model.wideCamEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cam Xa (Camera FOV)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                        Text("Điều chỉnh tầm nhìn trực tiếp trong trận")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.55))
                    }
                }
                .tint(.cyan)
            }

            HStack {
                Text("50°")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
                Slider(value: $model.wideCamFOV, in: 50...115, step: 1)
                    .tint(.cyan)
                Text("115°")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.5))
            }

            HStack(spacing: 8) {
                ForEach([60.0, 80.0, 95.0, 115.0], id: \.self) { preset in
                    Button {
                        model.wideCamFOV = preset
                        if preset > 62 { model.wideCamEnabled = true }
                    } label: {
                        Text("\(Int(preset))°")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Int(model.wideCamFOV) == Int(preset) ? Color.cyan.opacity(0.32) : Color.white.opacity(0.06))
                            )
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(glassCardBackground)
    }

    private var actionStrip: some View {
        HStack(spacing: 10) {
            Button {
                model.showLogs.toggle()
            } label: {
                Label(model.showLogs ? "Ẩn Log" : "Xem Log", systemImage: "terminal")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.07)))
                    .foregroundColor(.white)
            }

            Button {
                model.shutdownSafely()
            } label: {
                Label("Dừng Sạch", systemImage: "stop.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.18)))
                    .foregroundColor(.orange)
            }

            Button {
                model.respring()
            } label: {
                Label("Respring", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.18)))
                    .foregroundColor(.red)
            }
        }
    }

    private var logConsoleCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("NHẬT KÝ HỆ THỐNG")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.5))
                Spacer()
                Button("Xoá") { model.logs.removeAll() }
                    .font(.system(size: 11))
                    .foregroundColor(.cyan)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(model.logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(.white.opacity(0.82))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 150)
        }
        .padding(12)
        .background(glassCardBackground)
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
