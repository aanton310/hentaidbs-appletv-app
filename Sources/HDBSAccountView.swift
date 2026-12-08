import SwiftUI

struct HDBSAccountView: View {
    @ObservedObject private var session = HDBSSessionStore.shared
    @ObservedObject private var favorites = HDBSFavoritesStore.shared
    @ObservedObject private var history = HDBSHistoryStore.shared

    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 16) {
                    Text("Cuenta de HentaiDBS")
                        .font(.title2.weight(.bold))
                    Spacer()
                }
                .padding(.horizontal, 60)

                if let profile = session.profile {
                    signedInCard(profile)
                        .padding(.horizontal, 60)
                } else {
                    signInCard
                        .padding(.horizontal, 60)
                }
            }
            .padding(.top, 52)
            .padding(.bottom, 90)
        }
        .scrollClipDisabled()
    }

    private func signedInCard(_ profile: HDBSUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 22) {
                ZStack {
                    Color.accentColor.opacity(0.24)
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(profile.displayName)
                        .font(.title2.weight(.bold))
                    Label("Sesión activa en HentaiDBS", systemImage: "checkmark.seal.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.green)
                    Text("\(favorites.items.count) series en Favoritos · \(history.items.count) episodios vistos")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            if let err = errorMessage ?? session.lastError {
                Text(err)
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 18) {
                Button {
                    Task {
                        errorMessage = nil
                        await session.verifySession()
                        if session.lastError == nil && session.isSignedIn {
                            statusMessage = "Sesión verificada correctamente en hentaidbs.com."
                        }
                    }
                } label: {
                    if session.isChecking {
                        ProgressView()
                    } else {
                        Label("Verificar sesión", systemImage: "checkmark.shield")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.isChecking)

                Button(role: .destructive) {
                    session.signOut()
                    statusMessage = nil
                    errorMessage = nil
                } label: {
                    Label("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(32)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Inicia sesión con tu cuenta de hentaidbs.com")
                .font(.title3.weight(.bold))

            Text("Ingresa tu correo electrónico y contraseña registrados en HentaiDBS.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 14) {
                TextField("Correo de HentaiDBS", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("login_email_field")
                    .frame(maxWidth: 640)

                SecureField("Contraseña", text: $password)
                    .textContentType(.password)
                    .accessibilityIdentifier("login_password_field")
                    .frame(maxWidth: 640)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.orange)
            }

            Button {
                Task { await submitLogin() }
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Label("Entrar", systemImage: "person.badge.key.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("login_submit_button")
            .disabled(isSubmitting)
        }
        .padding(32)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func submitLogin() async {
        errorMessage = nil
        statusMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await session.signIn(email: email, password: password)
            password = ""
            statusMessage = "Sesión iniciada correctamente."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
