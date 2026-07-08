import SwiftUI

struct CallScreen: View {
    @EnvironmentObject private var session: CallSession

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 22) {
                topBar
                guidancePanel
                captionPanel
                recentPanel
                controlBar
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .task {
            session.prepare()
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor)
                .frame(width: 11, height: 11)
            Text(statusText)
                .font(.headline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            Spacer()
            Text("通话字幕助手")
                .font(.title3.weight(.bold))
        }
        .foregroundStyle(.white.opacity(0.72))
    }

    private var guidancePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("电话 / 微信外放实时字幕")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            Text("先把通话切到扬声器，再点开始字幕。当前版本通过麦克风听外放声音，不读取其他 App 的通话音频。")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white.opacity(0.58))
                .lineLimit(4)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var captionPanel: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            Text(session.latestText)
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .lineLimit(5)
                .minimumScaleFactor(0.32)
                .frame(maxWidth: .infinity, minHeight: 300)

            HStack(spacing: 10) {
                Image(systemName: session.isMicrophoneEnabled ? "mic.fill" : "mic.slash.fill")
                Text("\(session.routeStatus)，音量 \(inputPercent)%")
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer()
                LevelMeter(level: session.inputLevel)
                    .frame(width: 92, height: 12)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white.opacity(0.62))
        }
        .frame(maxHeight: .infinity)
    }

    private var recentPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(session.recentLines) { line in
                HStack(alignment: .top, spacing: 8) {
                    Text(line.speaker.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(line.speaker == .system ? .yellow.opacity(0.8) : .green.opacity(0.8))
                        .frame(width: 38, alignment: .leading)
                    Text(line.text)
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: 150, alignment: .topLeading)
    }

    private var controlBar: some View {
        HStack(spacing: 12) {
            Button {
                session.toggleMicrophone()
            } label: {
                Label(primaryButtonTitle, systemImage: session.isMicrophoneEnabled ? "mic.fill" : "mic.slash.fill")
            }
            .buttonStyle(CallButtonStyle())
            .disabled(session.state == .starting)

            Button {
                session.startCaptioning()
            } label: {
                Label("开始字幕", systemImage: "captions.bubble.fill")
            }
            .buttonStyle(CallButtonStyle())
            .disabled(session.state == .starting || session.state == .listening)

            Button {
                session.stopCaptioning()
            } label: {
                Label("结束", systemImage: "xmark.circle.fill")
            }
            .buttonStyle(CallButtonStyle())
        }
    }

    private var statusText: String {
        switch session.state {
        case .idle: "待命"
        case .ready: session.permissionStatus
        case .starting: "正在启动字幕"
        case .listening: "正在生成字幕"
        case .muted: "麦克风已关闭"
        case .failed(let message): message
        }
    }

    private var statusColor: Color {
        switch session.state {
        case .listening: .green
        case .starting: .orange
        case .failed: .red
        default: .white.opacity(0.45)
        }
    }

    private var primaryButtonTitle: String {
        switch session.state {
        case .starting: "启动中"
        case .listening: "麦克风关"
        default: "麦克风开"
        }
    }

    private var inputPercent: Int {
        Int((session.inputLevel * 100).rounded())
    }
}

private struct CallButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.bold))
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(.white.opacity(configuration.isPressed ? 0.22 : 0.14), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct LevelMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule()
                    .fill(.green.opacity(0.8))
                    .frame(width: max(6, proxy.size.width * CGFloat(level)))
            }
        }
    }
}
