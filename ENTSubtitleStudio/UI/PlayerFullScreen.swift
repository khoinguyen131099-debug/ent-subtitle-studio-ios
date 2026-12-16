// Xem toàn màn hình cho khung video ở bước 1, 2, 4: dùng chung trình phát của khung nhỏ,
// có phụ đề, tua 5 giây, thanh thời gian; iPhone tự xoay ngang.
import SwiftUI
import AVFoundation

struct PlayerFullScreen: View {
    @ObservedObject var player: PlayerModel
    var cueText: (Double) -> String
    var onClose: () -> Void

    @State private var controls = true
    @State private var playing = false
    @State private var rotated = false
    @State private var scrubbing = false
    @State private var scrub: Double = 0
    @State private var hideTask: Task<Void, Never>? = nil
    @State private var closed = false

    /// Mở toàn màn hình phủ lên mọi thứ.
    static func present(_ player: PlayerModel, cueText: @escaping (Double) -> String) {
        withAnimation(.easeInOut(duration: 0.25)) {
            FullScreenPresenter.shared.content = AnyView(
                PlayerFullScreen(player: player, cueText: cueText) {
                    withAnimation(.easeInOut(duration: 0.25)) { FullScreenPresenter.shared.content = nil }
                }
            )
        }
    }

    private var duration: Double {
        let d = player.player.currentItem?.duration.seconds ?? 0
        return d.isFinite && d > 0 ? d : 0
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                PlayerSurface(player: player.player, fill: false)
                subtitle(g)
                Color.clear.contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) { controls.toggle() }
                        scheduleHide()
                    }
                if controls { controlsView(g).transition(.opacity) }
            }
        }
        .ignoresSafeArea()
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onReceive(player.player.publisher(for: \.timeControlStatus)) { s in
            playing = s != .paused
            if playing { scheduleHide() }
        }
        .onAppear {
            rotated = PhoneOrientation.landscape()
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
            if !closed && AppDelegate.orientationLock != nil { PhoneOrientation.restore(toPortrait: rotated) }
        }
    }

    @ViewBuilder
    private func subtitle(_ g: GeometryProxy) -> some View {
        let text = cueText(player.time)
        if !text.isEmpty {
            VStack {
                Spacer()
                Text(text)
                    .font(.system(size: max(17, min(g.size.height * 0.052, 36)), weight: .semibold))
                    .multilineTextAlignment(.center)
                    .shadow(color: .black, radius: 2, y: 1)
                    .shadow(color: .black.opacity(0.9), radius: 5)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.3)))
                    .frame(maxWidth: g.size.width * 0.86)
                    .padding(.bottom, (controls ? 96 : 28) + g.safeAreaInsets.bottom)
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
        }
    }

    private func controlsView(_ g: GeometryProxy) -> some View {
        let ins = g.safeAreaInsets
        let side = 16 + max(ins.leading, ins.trailing) * 0.6
        return ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).frame(height: 110)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).frame(height: 140)
            }
            .allowsHitTesting(false)
            VStack(spacing: 0) {
                HStack {
                    Button { close() } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .accessibilityLabel("Thoát toàn màn hình")
                    Spacer()
                }
                .padding(.horizontal, side).padding(.top, max(ins.top, 12))
                Spacer()
                HStack(spacing: 64) {
                    Button { player.skip(by: -5); scheduleHide() } label: {
                        Image(systemName: "gobackward.5").font(.system(size: 34))
                    }
                    .accessibilityLabel("Tua lùi 5 giây")
                    Button {
                        if playing { player.player.pause() } else { player.player.play() }
                        scheduleHide()
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 50)).frame(width: 70, height: 70)
                    }
                    .accessibilityLabel(playing ? "Tạm dừng" : "Phát")
                    Button { player.skip(by: 5); scheduleHide() } label: {
                        Image(systemName: "goforward.5").font(.system(size: 34))
                    }
                    .accessibilityLabel("Tua tới 5 giây")
                }
                .buttonStyle(.plain)
                Spacer()
                HStack(spacing: 12) {
                    Text(VideoLibrary.timeText(scrubbing ? scrub : player.time))
                        .font(.system(size: 14, weight: .medium).monospacedDigit())
                    Slider(value: Binding(get: { scrubbing ? scrub : min(player.time, max(duration, 1)) }, set: { scrub = $0 }),
                           in: 0...max(duration, 1), onEditingChanged: { editing in
                        if editing {
                            scrub = player.time
                            scrubbing = true
                            hideTask?.cancel()
                        } else {
                            player.time = scrub
                            player.seek(scrub)
                            scrubbing = false
                            scheduleHide()
                        }
                    })
                    .tint(.white)
                    Text(VideoLibrary.timeText(duration))
                        .font(.system(size: 14, weight: .medium).monospacedDigit())
                }
                .padding(.horizontal, side + 4).padding(.bottom, max(ins.bottom, 16))
            }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            if playing && !scrubbing { withAnimation(.easeInOut(duration: 0.2)) { controls = false } }
        }
    }

    private func close() {
        closed = true
        if AppDelegate.orientationLock != nil { PhoneOrientation.restore(toPortrait: rotated) }
        onClose()
    }
}
