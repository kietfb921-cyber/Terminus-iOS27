import SwiftUI
import UIKit

struct ContentView: View {
    @State private var phase: DemoPhase = .idle
    @State private var statusText: String = "Sẵn Sàng — Chọn Tác Vụ Bên Dưới"
    @State private var busy: Bool = false
    @State private var autoGoHome: Bool = true
    @State private var logs: [String] = []

    private var statusColor: Color {
        switch phase {
        case .warmReady, .done:
            return .green
        case .failed:
            return .red
        case .idle:
            return .blue
        default:
            return .orange
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                if busy {
                    ProgressView()
                        .tint(statusColor)
                } else {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 10, height: 10)
                }
                Text(statusText)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(2)
                Spacer()
            }
            .padding(14)
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)

            VStack(spacing: 12) {
                Button(action: showOverlay) {
                    HStack {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                        Text("Bật Overlay")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(busy ? Color.blue.opacity(0.4) : Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(busy)

                Button(action: hideOverlay) {
                    HStack {
                        Image(systemName: "eye.slash.fill")
                        Text("Tắt Overlay")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(busy ? Color.red.opacity(0.4) : Color.red)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(busy)

                Button(action: respringDevice) {
                    HStack {
                        Image(systemName: "arrow.clockwise.circle")
                        Text("Respring Nhanh (Khởi Động Lại SpringBoard)")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color(UIColor.tertiarySystemFill))
                    .foregroundColor(.primary)
                    .cornerRadius(10)
                }
                .disabled(busy)
            }

            Toggle("Tự Ra Màn Hình Chính Sau Khi Bật", isOn: $autoGoHome)
                .font(.system(size: 14))
                .padding(.horizontal, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(logs.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.green.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .cornerRadius(12)
                .onChange(of: logs.count) { _ in
                    if !logs.isEmpty {
                        proxy.scrollTo(logs.count - 1, anchor: .bottom)
                    }
                }
            }
        }
        .padding(16)
        .navigationTitle("Terminus Demo")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if CommandLine.arguments.contains("--krw-self-test") {
                UIApplication.shared.isIdleTimerDisabled = true
                KRWSelfTestRun { passed in
                    DispatchQueue.main.async {
                        UIApplication.shared.isIdleTimerDisabled = false
                        exit(passed ? 0 : 1)
                    }
                }
                return
            }
            if CommandLine.arguments.contains("--rc-getpid-only") {
                UIApplication.shared.isIdleTimerDisabled = true
                RCGetPIDSelfTestRun { passed in
                    DispatchQueue.main.async {
                        UIApplication.shared.isIdleTimerDisabled = false
                        exit(passed ? 0 : 1)
                    }
                }
                return
            }
            if CommandLine.arguments.contains("--auto-run") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    showOverlay()
                }
            }
        }
    }

    private func appendLog(_ line: String) {
        DispatchQueue.main.async {
            logs.append(line)
            if logs.count > 120 {
                logs.removeFirst(logs.count - 120)
            }
        }
    }

    private func updateStatus(_ newPhase: DemoPhase, _ text: String) {
        DispatchQueue.main.async {
            phase = newPhase
            statusText = text
        }
    }

    private func beginProtectedTask() -> () -> Void {
        let app = UIApplication.shared
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        let finish = {
            if bgTask != .invalid {
                let id = bgTask
                bgTask = .invalid
                app.endBackgroundTask(id)
            }
        }
        bgTask = app.beginBackgroundTask {
            DispatchQueue.main.async { finish() }
        }
        return finish
    }

    private func showOverlay() {
        guard !busy else { return }
        busy = true
        UIApplication.shared.isIdleTimerDisabled = true
        let endBg = beginProtectedTask()
        DemoShowOverlay({ p, s in
            updateStatus(p, s ?? "")
        }, { line in
            if let line = line { appendLog(line) }
        }, { ok, _ in
            DispatchQueue.main.async {
                busy = false
                UIApplication.shared.isIdleTimerDisabled = false
                endBg()
                if ok && autoGoHome {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        UIApplication.shared.perform(NSSelectorFromString("suspend"))
                    }
                }
            }
        })
    }

    private func hideOverlay() {
        guard !busy else { return }
        busy = true
        UIApplication.shared.isIdleTimerDisabled = true
        let endBg = beginProtectedTask()
        DemoHideOverlay({ p, s in
            updateStatus(p, s ?? "")
        }, { line in
            if let line = line { appendLog(line) }
        }, { _, _ in
            DispatchQueue.main.async {
                busy = false
                UIApplication.shared.isIdleTimerDisabled = false
                endBg()
            }
        })
    }

    private func respringDevice() {
        guard !busy else { return }
        busy = true
        UIApplication.shared.isIdleTimerDisabled = true
        let endBg = beginProtectedTask()
        DemoRespringSpringBoard({ p, s in
            updateStatus(p, s ?? "")
        }, { line in
            if let line = line { appendLog(line) }
        }, { _, _ in
            DispatchQueue.main.async {
                busy = false
                UIApplication.shared.isIdleTimerDisabled = false
                endBg()
            }
        })
    }
}
