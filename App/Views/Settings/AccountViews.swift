import SwiftUI
import AuthenticationServices
import CryptoKit

// MARK: - Ayarlar › Hesap

struct AccountSection: View {
    @Environment(AppState.self) private var app
    @State private var showAuth = false
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var deleting = false

    private var cloud: CloudService { CloudService.shared }

    var body: some View {
        Section {
            if let user = cloud.user, !user.isAnonymous {
                HStack(spacing: 14) {
                    Text(initials(user))
                        .font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Color.accentFill, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.displayName ?? app.profile?.name ?? user.email ?? "").font(.headline)
                        Text([user.email, user.providerLabel].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        syncLabel
                    }
                }
                .padding(.vertical, 4)
                Button(T("Çıkış yap", "Sign Out")) { confirmSignOut = true }
                Button(role: .destructive) { confirmDelete = true } label: {
                    HStack { Text(T("Hesabı sil", "Delete Account")); if deleting { Spacer(); ProgressView() } }
                }
                .disabled(deleting)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(cloud.user == nil ? T("Yerel mod", "Local mode") : T("Misafir", "Guest")).font(.headline)
                    Text(T("İlerlemeni kaybetmemek ve diğer cihazlarında (web dahil) kullanmak için bir hesap oluştur.",
                           "Create an account to keep your progress and use it on your other devices, including the web."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if cloud.user != nil { syncLabel }
                }
                .padding(.vertical, 4)
                Button { showAuth = true } label: {
                    Label(T("Hesap oluştur veya giriş yap", "Create Account or Sign In"), systemImage: "person.crop.circle.badge.plus")
                }
            }
        } header: {
            Text(T("Hesap", "Account"))
        }
        .sheet(isPresented: $showAuth) { AuthSheet() }
        .confirmationDialog(T("Çıkış yapılsın mı? Bu cihazdaki veriler silinir, hesabında kalır.", "Sign out? Data on this device is removed but stays in your account."),
                            isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(T("Çıkış yap", "Sign Out"), role: .destructive) { app.signOut() }
        }
        .confirmationDialog(T("Hesabın ve buluttaki tüm verilerin kalıcı olarak silinecek. Bu geri alınamaz.", "Your account and all cloud data will be permanently deleted. This can't be undone."),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(T("Hesabı kalıcı olarak sil", "Delete Account Permanently"), role: .destructive) {
                deleting = true
                Task {
                    do { try await app.deleteAccount() } catch { app.toast = error.localizedDescription }
                    deleting = false
                }
            }
        }
    }

    @ViewBuilder private var syncLabel: some View {
        if cloud.syncing {
            Label(T("Eşitleniyor…", "Syncing…"), systemImage: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(.secondary)
        } else if let error = cloud.lastError {
            Label(error, systemImage: "exclamationmark.icloud").font(.footnote).foregroundStyle(Color.warning).lineLimit(2)
        } else if let last = cloud.lastSync {
            Label(T("Eşitlendi · \(last.formatted(.relative(presentation: .named)))", "Synced · \(last.formatted(.relative(presentation: .named)))"),
                  systemImage: "checkmark.icloud").font(.footnote).foregroundStyle(Color.success)
        }
    }

    private func initials(_ u: CloudUser) -> String {
        let source = u.displayName ?? app.profile?.name ?? u.email ?? "?"
        return String(source.prefix(1)).uppercased()
    }
}

// MARK: - Giriş sayfası (managing-accounts.md › Best practices: girişi geciktir; misafir verisi korunur)

struct AuthSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    enum Mode: Hashable { case signIn, signUp }
    @State private var mode: Mode = .signUp
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var busy = false
    @State private var error: String?
    @State private var info: String?
    @State private var nonce = ""

    private var cloud: CloudService { CloudService.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(T("Planın, ilerlemen ve sohbetlerin hesabında saklanır ve web dahil tüm cihazlarında eşitlenir.",
                           "Your plan, progress and chats are saved to your account and synced across your devices, including the web."))
                        .font(.body).foregroundStyle(.secondary)
                        .padding(.bottom, 8)

                    SignInWithAppleButton(.continue) { request in
                        nonce = Self.randomNonce()
                        request.requestedScopes = [.fullName, .email]
                        request.nonce = Self.sha256(nonce)
                    } onCompletion: { result in
                        Task { await handleApple(result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                    .disabled(busy)

                    HStack {
                        VStack { Divider() }
                        Text(T("veya e-posta ile", "or with email")).font(.footnote).foregroundStyle(.secondary)
                        VStack { Divider() }
                    }
                    .padding(.vertical, 8)

                    Picker("", selection: $mode) {
                        Text(T("Hesap oluştur", "Create Account")).tag(Mode.signUp)
                        Text(T("Giriş yap", "Sign In")).tag(Mode.signIn)
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 0) {
                        if mode == .signUp {
                            field { TextField(T("Adın", "Your name"), text: $name).textContentType(.givenName) }
                            Divider().padding(.leading, 16)
                        }
                        field {
                            TextField(T("E-posta", "Email"), text: $email)
                                .textContentType(.emailAddress).keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                        Divider().padding(.leading, 16)
                        field {
                            SecureField(T("Şifre", "Password"), text: $password)
                                .textContentType(mode == .signUp ? .newPassword : .password)
                        }
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))

                    if let error { Text(error).font(.subheadline).foregroundStyle(Color.danger).padding(.horizontal, 4) }
                    if let info { Text(info).font(.subheadline).foregroundStyle(Color.success).padding(.horizontal, 4) }

                    Button { Task { await submit() } } label: {
                        if busy { ProgressView().tint(.white) } else { Text(mode == .signUp ? T("Hesap oluştur", "Create Account") : T("Giriş yap", "Sign In")) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                    .padding(.top, 4)

                    if mode == .signIn {
                        Button(T("Şifremi unuttum", "Forgot Password")) { Task { await reset() } }
                            .font(.body).tint(Color.brand).frame(maxWidth: .infinity, minHeight: 44)
                    }

                    Text(T("Misafir olarak yaptığın her şey hesabına taşınır.", "Everything you did as a guest moves to your account."))
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .background(Color.groupedBackground)
            .navigationTitle(T("İlerlemeni kaydet", "Save Your Progress"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(T("Kapat", "Close")) { dismiss() }
                }
            }
            .onChange(of: mode) { _, _ in error = nil; info = nil }
        }
        .presentationDetents([.large])
    }

    private func field<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().padding(.horizontal, 16).frame(minHeight: 50)
    }

    private func submit() async {
        let mail = email.trimmingCharacters(in: .whitespaces)
        guard !mail.isEmpty else { error = T("E-posta adresini yaz.", "Enter your email address."); return }
        guard !password.isEmpty else { error = T("Şifreni yaz.", "Enter your password."); return }
        await run {
            if mode == .signUp {
                try await cloud.signUp(email: mail, password: password, name: name.trimmingCharacters(in: .whitespaces))
            } else {
                try await cloud.signIn(email: mail, password: password)
            }
        }
    }

    private func reset() async {
        let mail = email.trimmingCharacters(in: .whitespaces)
        guard !mail.isEmpty else { error = T("Önce e-posta adresini yaz.", "Enter your email first."); return }
        do {
            try await cloud.sendPasswordReset(email: mail)
            error = nil
            info = T("Şifre sıfırlama bağlantısı gönderildi.", "Password reset link sent.")
        } catch { self.error = error.localizedDescription }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = e.localizedDescription }
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
                error = CloudError.message("unknown"); return
            }
            let fullName = [cred.fullName?.givenName, cred.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
            await run { try await cloud.signInWithApple(identityToken: token, rawNonce: nonce, fullName: fullName) }
        }
    }

    private func run(_ op: () async throws -> Void) async {
        busy = true; error = nil; info = nil
        defer { busy = false }
        do {
            try await op()
            Haptics.success()
            await app.didSignIn()
            if let n = cloud.user?.displayName, !n.isEmpty, var p = app.profile, p.name.isEmpty {
                p.name = String(n.split(separator: " ").first ?? "")
                app.updateProfile(p)
            }
            dismiss()
        } catch {
            Haptics.error()
            self.error = error.localizedDescription
        }
    }

    static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Ayarlar › Görünüm

struct AppearanceSection: View {
    @AppStorage(AppearancePrefs.themeKey) private var theme = AppTheme.system.rawValue
    @AppStorage(AppearancePrefs.glassKey) private var glass = GlassStyle.regular.rawValue

    var body: some View {
        Section {
            Picker(T("Görünüm", "Appearance"), selection: $theme) {
                ForEach(AppTheme.allCases) { Label($0.title, systemImage: $0.icon).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            Picker(T("Cam görünümü", "Glass Look"), selection: $glass) {
                ForEach(GlassStyle.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            GlassPreview()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } header: {
            Text(T("Görünüm", "Appearance"))
        } footer: {
            Text(T("Cam görünümü uygulamanın kendi yüzen düğmelerine ve panellerine uygulanır. Sekme çubuğu ve sistem çubukları iOS'un Ayarlar › Ekran ve Parlaklık › Liquid Glass seçimini izler. “Şeffaflığı azalt” açıksa cam opak olur.",
                   "Glass Look applies to the app's own floating buttons and panels. The tab bar and system bars follow iOS Settings › Display & Brightness › Liquid Glass. With Reduce Transparency on, glass turns opaque."))
        }
    }
}

/// Renkli içerik üstünde sürüklenebilir cam kapsül: parmağı 1:1 izler, bırakınca hızını koruyarak yayla oturur.
struct GlassPreview: View {
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize = .zero
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let maxX = (geo.size.width - 140) / 2, maxY = (geo.size.height - 56) / 2
            ZStack {
                HStack(spacing: 0) {
                    ForEach(Skill.allCases) { $0.color }
                }
                .rotationEffect(.degrees(-18)).scaleEffect(1.6)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Liquid Glass").font(.title2.weight(.bold))
                    Text(T("Kapsülü sürükle", "Drag the capsule")).font(.subheadline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(16)

                Label(T("Sürükle", "Drag"), systemImage: "drop.fill")
                    .font(.body.weight(.semibold))
                    .frame(width: 140, height: 56)
                    .liquidGlass(Capsule(), interactive: true)
                    .scaleEffect(dragging ? 1.06 : 1)
                    .offset(offset)
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                dragging = true
                                offset = CGSize(width: rubber(dragStart.width + v.translation.width, maxX),
                                                height: rubber(dragStart.height + v.translation.height, maxY))
                            }
                            .onEnded { v in
                                dragging = false
                                // Apple'ın momentum izdüşümü, sonra hız aktarımlı yay
                                let project = { (vel: CGFloat) in (vel / 1000) * 0.99 / (1 - 0.99) }
                                let target = CGSize(width: min(maxX, max(-maxX, offset.width + project(v.velocity.width))),
                                                    height: min(maxY, max(-maxY, offset.height + project(v.velocity.height))))
                                withAnimation(reduceMotion ? nil : .interpolatingSpring(duration: 0.45, bounce: 0.15, initialVelocity: 0)) {
                                    offset = target
                                }
                                dragStart = target
                            }
                    )
                    .animation(.spring(response: 0.3, dampingFraction: 1), value: dragging)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        }
        .frame(height: 160)
        .accessibilityHidden(true)
    }

    private func rubber(_ v: CGFloat, _ limit: CGFloat) -> CGFloat {
        guard abs(v) > limit else { return v }
        let over = abs(v) - limit
        return (limit + over * 0.35) * (v < 0 ? -1 : 1)
    }
}
