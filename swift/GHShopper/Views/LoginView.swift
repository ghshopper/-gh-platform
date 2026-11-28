import SwiftUI
import LocalAuthentication

struct LoginView: View {
    @EnvironmentObject var api: Api
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 60)
                Image("Logo").resizable().scaledToFit().frame(height: 90)
                Text("GH SHOPPER").font(.ghBrand).tracking(6).foregroundStyle(GH.burgundy)
                Text("سجّل دخول لإدارة الطلبات").font(.ghSub).foregroundStyle(GH.secondary)
                VStack(spacing: 12) {
                    field("الإيميل أو رقم الهاتف", text: $email, secure: false)
                    field("كلمة السر", text: $password, secure: true)
                }
                PrimaryButton(title: "دخول", busy: busy) { Task { await login() } }
            }
            .padding(24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .ghPage()
        .errorAlert($error)
    }

    private func field(_ placeholder: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure { SecureField(placeholder, text: text) }
            else { TextField(placeholder, text: text).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled() }
        }
        .font(Font_.plex(17))
        .padding(14)
        .background(GH.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(GH.border, lineWidth: 0.7))
    }

    private func login() async {
        guard !email.isEmpty, !password.isEmpty else { error = "اكتب الإيميل وكلمة السر"; return }
        busy = true
        defer { busy = false }
        do { try await api.login(email, password: password) } catch { self.error = error.localizedDescription }
    }
}

/// Optional Face ID / passcode lock when opening the app.
enum AppLock {
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "gh_face_id") }
        set { UserDefaults.standard.set(newValue, forKey: "gh_face_id") }
    }
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
    static func unlock() async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "افتح GH Shopper")) ?? false
    }
}

struct LockGate<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var unlocked = !AppLock.enabled
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            content
            if !unlocked {
                VStack(spacing: 18) {
                    Image("Logo").resizable().scaledToFit().frame(height: 80)
                    Button { Task { unlocked = await AppLock.unlock() } } label: {
                        Label("افتح", systemImage: "faceid").font(.ghHeadline)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GH.bg)
                .task { unlocked = await AppLock.unlock() }
            }
        }
        .onChange(of: phase) { _, p in if p == .background && AppLock.enabled { unlocked = false } }
    }
}
