// Khung chính: thanh tiêu đề + thanh 4 bước như bản Windows.
import SwiftUI

enum AppStep: Int, CaseIterable, Identifiable {
    case capture = 1, translate, voice, video
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .capture: return "1. Lấy phụ đề"
        case .translate: return "2. Dịch SRT"
        case .voice: return "3. Giọng đọc"
        case .video: return "4. Xuất video"
        }
    }

    var icon: String {
        switch self {
        case .capture: return "captions.bubble"
        case .translate: return "character.bubble"
        case .voice: return "waveform"
        case .video: return "film"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var engine: TranslationEngine
    @State private var step: AppStep = .translate
    @State private var showKeys = false
    @State private var showAbout = false
    @State private var visited: Set<AppStep> = [.translate]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Theme.border)
            // Giữ các bước đã mở (như các tab của bản Windows): đổi tab không mất việc đang chạy.
            ZStack {
                ForEach(AppStep.allCases) { s in
                    if visited.contains(s) {
                        stepView(s)
                            .opacity(step == s ? 1 : 0)
                            .allowsHitTesting(step == s)
                            .accessibilityHidden(step != s)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundColor(Theme.text)
        .onChange(of: step) { s in visited.insert(s) }
        .sheet(isPresented: $showKeys) { KeysSheet() }
        .alert("ENT Subtitle Studio", isPresented: $showAbout) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Phiên bản 5.0 cho iPad và iPhone.\nBản dịch y khoa cần người có chuyên môn rà soát.")
        }
    }

    @ViewBuilder
    private func stepView(_ s: AppStep) -> some View {
        switch s {
        case .capture: CaptureView(step: $step)
        case .translate: TranslateView()
        case .voice: VoiceView(step: $step)
        case .video: RenderView(step: $step)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "ear").font(.system(size: 20, weight: .semibold)).foregroundColor(Theme.primary)
                Text("ENT Subtitle Studio").font(.system(size: 18, weight: .bold))
                Spacer()
                Menu {
                    Button { showKeys = true } label: { Label("Khóa API…", systemImage: "key") }
                    Button { showAbout = true } label: { Label("Giới thiệu", systemImage: "info.circle") }
                } label: {
                    Label("Cài đặt", systemImage: "gearshape").labelStyle(.titleAndIcon)
                }
                .buttonStyle(SoftButtonStyle())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AppStep.allCases) { s in
                        Button { step = s } label: {
                            Label(s.title, systemImage: s.icon)
                                .font(.system(size: 15, weight: step == s ? .semibold : .regular))
                                .foregroundColor(step == s ? Theme.selectedTabText : Theme.muted)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(step == s ? Theme.selectedTab : Color.clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 6)
        .background(Theme.panel)
    }
}
