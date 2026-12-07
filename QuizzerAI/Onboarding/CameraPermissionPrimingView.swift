import SwiftUI
import AVFoundation

/// Screen 8 — camera permission priming.
/// Explains WHY camera access is needed before the one-shot system dialog appears.
/// "Not now" skips without triggering the dialog — iOS will prompt in-context later.
struct CameraPermissionPrimingView: View {
    var onContinue: () -> Void

    @State private var appeared = false
    @State private var isRequesting = false
    /// Retained so the task can be cancelled if the view disappears (e.g. user
    /// taps "Not now") before `requestAccess` resolves — prevents a stale
    /// `onContinue()` call arriving after the view has already moved on.
    @State private var permissionTask: Task<Void, Never>?
    /// `true` when the user denied camera access — shows an alert with a Settings
    /// deep-link instead of silently advancing onboarding without camera permission.
    @State private var showDeniedAlert = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(UIColor.systemBackground).ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                // ── Icon ──────────────────────────────────────────────
                ZStack {
                    Circle()
                        .fill(AppColor.brand.opacity(0.10))
                        .frame(width: 120, height: 120)
                    Circle()
                        .fill(AppColor.brand.opacity(0.18))
                        .frame(width: 88, height: 88)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(AppColor.brand)
                }
                .scaleEffect(appeared ? 1 : 0.7)
                .opacity(appeared ? 1 : 0)
                .animation(.spring(response: 0.55, dampingFraction: 0.7).delay(0.05), value: appeared)

                Spacer().frame(height: 32)

                // ── Headline ──────────────────────────────────────────
                Text("Scan any page\nin seconds")
                    .font(.system(size: 26, weight: .black))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 12)
                    .animation(.easeOut(duration: 0.4).delay(0.15), value: appeared)

                Spacer().frame(height: 12)

                Text("Point your camera at any textbook or notes and get flashcards instantly — nothing ever leaves your device.")
                    .font(.system(size: 16))
                    .foregroundStyle(AppColor.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)
                    .animation(.easeOut(duration: 0.38).delay(0.22), value: appeared)

                Spacer().frame(height: 36)

                // ── Benefits list ─────────────────────────────────────
                VStack(alignment: .leading, spacing: 14) {
                    BenefitRow(icon: "camera.viewfinder",  text: "Scan any page in seconds")
                    BenefitRow(icon: "lock.fill",          text: "Images stay on your device")
                    BenefitRow(icon: "cpu",                text: "AI runs locally — no upload needed")
                }
                .padding(.horizontal, 40)
                .opacity(appeared ? 1 : 0)
                .animation(.easeOut(duration: 0.38).delay(0.3), value: appeared)

                Spacer()
            }

            // ── Buttons ───────────────────────────────────────────────
            VStack(spacing: 10) {
                // Primary — triggers system dialog
                Button {
                    isRequesting = true
                    permissionTask = Task {
                        let granted = await AVCaptureDevice.requestAccess(for: .video)
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            isRequesting = false
                            if granted {
                                onContinue()
                            } else {
                                // User denied — show alert with Settings link.
                                // Do NOT call onContinue: advancing without camera access
                                // silently blocks the core scan feature with no explanation.
                                showDeniedAlert = true
                            }
                        }
                    }
                } label: {
                    ZStack {
                        if isRequesting {
                            ProgressView().tint(.white)
                        } else {
                            Text("Enable Camera")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(AppColor.onBrand)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppColor.brand, in: Capsule())
                }
                .disabled(isRequesting)
                .padding(.horizontal, 24)

                // Secondary — skip without prompting
                Button("Not now", action: onContinue)
                    .font(.system(size: 15))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.bottom, 6)
            }
            .padding(.bottom, 40)
            .opacity(appeared ? 1 : 0)
            .animation(.easeOut(duration: 0.35).delay(0.4), value: appeared)
        }
        .onAppear { appeared = true }
        .onDisappear {
            permissionTask?.cancel()
            permissionTask = nil
        }
        .alert("Camera Access Required", isPresented: $showDeniedAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Continue Anyway", role: .cancel) {
                // Allow the user to proceed — they can grant permission later
                // from the in-app settings or when the scanner is first opened.
                onContinue()
            }
        } message: {
            Text("QuizzerAI needs camera access to scan pages into flashcards. Enable it in Settings → QuizzerAI → Camera.")
        }
    }
}

// MARK: - Benefit Row

private struct BenefitRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.brand)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(AppColor.textPrimary)
        }
    }
}

#Preview {
    CameraPermissionPrimingView(onContinue: {})
}
