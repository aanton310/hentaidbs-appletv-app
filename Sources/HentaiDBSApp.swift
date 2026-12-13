import SwiftUI
import UIKit

enum HDBSTab: Hashable {
    case home
    case search
    case catalog
    case library
    case account

    var rootReturnTitle: String {
        switch self {
        case .home: return "Inicio"
        case .search: return "Buscar"
        case .catalog: return "Catálogo"
        case .library: return "Biblioteca"
        case .account: return "Cuenta"
        }
    }
}

private struct HDBSConfiguracionBloqueo {
    static let nombreAppOriginal = "HS"
    static let contrasenaCorrecta = "HSTV"
}

@main
struct HentaiDBSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var estaDesbloqueada = false
    @State private var contrasenaIngresada = ""
    @State private var errorContrasena = false

    private var inicialesDisfraz: String {
        let limpio = HDBSConfiguracionBloqueo.nombreAppOriginal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let primera = limpio.first, let ultima = limpio.last, limpio.count > 1 else {
            return limpio.uppercased()
        }
        return "\(primera)\(ultima)".uppercased()
    }

    var body: some Scene {
        WindowGroup {
            if estaDesbloqueada {
                HDBSRootTabContainer()
            } else {
                HDBSPantallaBloqueoNativaView(
                    iniciales: inicialesDisfraz,
                    contrasenaIngresada: $contrasenaIngresada,
                    errorContrasena: $errorContrasena,
                    validarAction: verificarContrasena
                )
            }
        }
        .onChange(of: scenePhase) { _, nuevaFase in
            if nuevaFase == .background || nuevaFase == .inactive {
                estaDesbloqueada = false
                contrasenaIngresada = ""
                errorContrasena = false
            }
        }
    }

    private func verificarContrasena() {
        if contrasenaIngresada == HDBSConfiguracionBloqueo.contrasenaCorrecta {
            errorContrasena = false
            estaDesbloqueada = true
        } else {
            errorContrasena = true
            contrasenaIngresada = ""
        }
    }
}

struct HDBSPantallaBloqueoNativaView: View {
    let iniciales: String
    @Binding var contrasenaIngresada: String
    @Binding var errorContrasena: Bool
    var validarAction: () -> Void

    @State private var mayusculasActivas = false
    @State private var modoSimbolos = false

    private var filasTeclado: [[String]] {
        if modoSimbolos {
            return [
                ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
                [".", ",", "?", "!", "'", "_", "#", "%", "*", "+"]
            ]
        } else {
            let base = [
                ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
                ["a", "s", "d", "f", "g", "h", "j", "k", "l", "ñ"],
                ["z", "x", "c", "v", "b", "n", "m"]
            ]
            return mayusculasActivas
                ? base.map { $0.map { $0.uppercased() } }
                : base
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 32) {
                VStack(spacing: 10) {
                    Text(iniciales)
                        .font(.caption.monospaced())
                        .foregroundColor(Color.white.opacity(0.25))

                    Image(systemName: "lock.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.gray)
                }

                HStack(spacing: 12) {
                    if contrasenaIngresada.isEmpty {
                        Text("Ingresa la contraseña")
                            .font(.headline)
                            .foregroundColor(Color.white.opacity(0.3))
                    } else {
                        ForEach(0..<contrasenaIngresada.count, id: \.self) { _ in
                            Circle()
                                .fill(Color.white)
                                .frame(width: 14, height: 14)
                        }
                    }
                }
                .frame(height: 36)
                .padding(.horizontal, 30)
                .background(Color.white.opacity(0.08))
                .cornerRadius(12)

                if errorContrasena {
                    Text("Contraseña incorrecta")
                        .foregroundColor(.red)
                        .font(.callout)
                }

                VStack(spacing: 14) {
                    ForEach(filasTeclado, id: \.self) { fila in
                        HStack(spacing: 14) {
                            ForEach(fila, id: \.self) { tecla in
                                Button {
                                    errorContrasena = false
                                    contrasenaIngresada.append(tecla)
                                } label: {
                                    Text(tecla)
                                        .font(.title3.weight(.medium))
                                        .frame(width: 58, height: 58)
                                }
                                .buttonStyle(.card)
                            }
                        }
                    }

                    HStack(spacing: 16) {
                        if !modoSimbolos {
                            Button {
                                mayusculasActivas.toggle()
                            } label: {
                                Image(systemName: mayusculasActivas ? "shift.fill" : "shift")
                                    .frame(width: 80, height: 58)
                            }
                            .buttonStyle(.card)
                            .accessibilityIdentifier("lock_shift_button")
                        }

                        Button {
                            modoSimbolos.toggle()
                        } label: {
                            Text(modoSimbolos ? "ABC" : "123 / #")
                                .font(.callout.bold())
                                .frame(width: 110, height: 58)
                        }
                        .buttonStyle(.card)

                        Button {
                            errorContrasena = false
                            contrasenaIngresada.append(" ")
                        } label: {
                            Text("Espacio")
                                .font(.callout)
                                .frame(width: 180, height: 58)
                        }
                        .buttonStyle(.card)

                        Button {
                            if !contrasenaIngresada.isEmpty {
                                contrasenaIngresada.removeLast()
                            }
                        } label: {
                            Image(systemName: "delete.left")
                                .frame(width: 80, height: 58)
                        }
                        .buttonStyle(.card)

                        Button {
                            validarAction()
                        } label: {
                            Text("Entrar")
                                .font(.callout.bold())
                                .foregroundColor(.green)
                                .frame(width: 130, height: 58)
                        }
                        .buttonStyle(.card)
                        .accessibilityIdentifier("lock_enter_button")
                    }
                    .padding(.top, 6)
                }
            }
            .padding()
        }
    }
}

struct HDBSRootTabContainer: View {
    @State private var selectedTab: HDBSTab = .home
    @State private var homePath: [HDBSAppDestination] = []
    @State private var searchPath: [HDBSAppDestination] = []
    @State private var catalogPath: [HDBSAppDestination] = []
    @State private var libraryPath: [HDBSAppDestination] = []
    @State private var searchResetCounter: Int = 0
    @State private var lastTabReselectAt: Date = .distantPast

    private var tabSelection: Binding<HDBSTab> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                if newTab == selectedTab {
                    handleTabReselect(newTab)
                } else {
                    selectedTab = newTab
                }
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            NavigationStack(path: $homePath) {
                HDBSHomeView(
                    onOpenMedia: { card in homePath.append(.media(card)) },
                    onWatchEpisode: { req in homePath.append(.watchEpisode(req)) }
                )
                .navigationDestination(for: HDBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $homePath, tab: .home)
                }
            }
            .background(HDBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem { Label("Inicio", systemImage: "house.fill") }
            .tag(HDBSTab.home)

            NavigationStack(path: $searchPath) {
                HDBSSearchView(
                    onOpenMedia: { card in searchPath.append(.media(card)) },
                    resetTrigger: searchResetCounter
                )
                .navigationDestination(for: HDBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $searchPath, tab: .search)
                }
            }
            .background(HDBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem { Label("Buscar", systemImage: "magnifyingglass") }
            .tag(HDBSTab.search)

            NavigationStack(path: $catalogPath) {
                HDBSCatalogView { card in
                    catalogPath.append(.media(card))
                }
                .navigationDestination(for: HDBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $catalogPath, tab: .catalog)
                }
            }
            .background(HDBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem { Label("Catálogo", systemImage: "square.grid.2x2.fill") }
            .tag(HDBSTab.catalog)

            NavigationStack(path: $libraryPath) {
                HDBSLibraryView(
                    onOpenMedia: { card in libraryPath.append(.media(card)) },
                    onWatchEpisode: { req in libraryPath.append(.watchEpisode(req)) }
                )
                .navigationDestination(for: HDBSAppDestination.self) { dest in
                    destinationView(for: dest, path: $libraryPath, tab: .library)
                }
            }
            .background(HDBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem { Label("Biblioteca", systemImage: "books.vertical.fill") }
            .tag(HDBSTab.library)

            NavigationStack {
                HDBSAccountView()
            }
            .background(HDBSTabReselectBridge { handleTabReselect(selectedTab) })
            .tabItem { Label("Cuenta", systemImage: "person.crop.circle.fill") }
            .tag(HDBSTab.account)
        }
    }

    @ViewBuilder
    private func destinationView(
        for dest: HDBSAppDestination,
        path: Binding<[HDBSAppDestination]>,
        tab: HDBSTab
    ) -> some View {
        Group {
            switch dest {
            case .media(let card):
                HDBSDetailView(seedCard: card)
            case .watchEpisode(let req):
                HDBSEpisodePlayerEntryView(request: req) { seriesCard in
                    path.wrappedValue.append(.media(seriesCard))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    path.wrappedValue.removeAll()
                    if tab == .search { searchResetCounter += 1 }
                } label: {
                    Label("Volver", systemImage: "chevron.backward")
                }
                .accessibilityIdentifier("root_return_button")
            }
        }
    }

    private func handleTabReselect(_ tab: HDBSTab) {
        let now = Date()
        guard now.timeIntervalSince(lastTabReselectAt) > 0.35 else { return }
        lastTabReselectAt = now

        switch tab {
        case .home: homePath.removeAll()
        case .search:
            if !searchPath.isEmpty { searchPath.removeAll() } else { searchResetCounter += 1 }
        case .catalog: catalogPath.removeAll()
        case .library: libraryPath.removeAll()
        case .account: break
        }
    }
}

private struct HDBSTabReselectBridge: UIViewControllerRepresentable {
    let onReselect: () -> Void

    func makeUIViewController(context: Context) -> HDBSTabBridgeViewController {
        let vc = HDBSTabBridgeViewController()
        vc.onReselect = onReselect
        return vc
    }

    func updateUIViewController(_ uiViewController: HDBSTabBridgeViewController, context: Context) {
        uiViewController.onReselect = onReselect
        uiViewController.attachIfPossible()
    }
}

private final class HDBSTabBridgeViewController: UIViewController {
    var onReselect: (() -> Void)?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachIfPossible()
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        attachIfPossible()
    }

    func attachIfPossible() {
        guard let tbc = tabBarController, let onReselect else { return }
        HDBSTabBarBridgeCoordinator.install(on: tbc, onReselect: onReselect)
    }
}

private final class HDBSTabBarBridgeCoordinator: NSObject, UITabBarControllerDelegate, UIGestureRecognizerDelegate {
    private static var associatedKey: UInt8 = 0

    weak var tabBarController: UITabBarController?
    weak var originalDelegate: UITabBarControllerDelegate?
    var onReselect: () -> Void
    private var lastTrigger: Date = .distantPast

    private init(tabBarController: UITabBarController, onReselect: @escaping () -> Void) {
        self.tabBarController = tabBarController
        self.onReselect = onReselect
        super.init()
    }

    static func install(on tbc: UITabBarController, onReselect: @escaping () -> Void) {
        if let existing = objc_getAssociatedObject(tbc, &associatedKey) as? HDBSTabBarBridgeCoordinator {
            existing.onReselect = onReselect
            if tbc.delegate !== existing {
                existing.originalDelegate = tbc.delegate
                tbc.delegate = existing
            }
            return
        }

        let coordinator = HDBSTabBarBridgeCoordinator(tabBarController: tbc, onReselect: onReselect)
        if tbc.delegate !== coordinator {
            coordinator.originalDelegate = tbc.delegate
            tbc.delegate = coordinator
        }

        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(handleSelectPress(_:)))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = coordinator
        tbc.view.addGestureRecognizer(tap)

        objc_setAssociatedObject(tbc, &associatedKey, coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    @objc private func handleSelectPress(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let tbc = tabBarController else { return }
        let focusedView = (UIFocusSystem.focusSystem(for: tbc.view)?.focusedItem as? UIView)
            ?? (tbc.view.window?.windowScene?.focusSystem?.focusedItem as? UIView)
        guard let focusedView, Self.isFocusedInTabBar(focusedView, in: tbc) else { return }
        triggerReselect()
    }

    private func triggerReselect() {
        let now = Date()
        guard now.timeIntervalSince(lastTrigger) > 0.25 else { return }
        lastTrigger = now
        DispatchQueue.main.async { self.onReselect() }
    }

    private static func isFocusedInTabBar(_ focusedView: UIView, in tbc: UITabBarController) -> Bool {
        if focusedView.isDescendant(of: tbc.tabBar) { return true }
        var cursor: UIView? = focusedView
        while let view = cursor {
            let className = NSStringFromClass(type(of: view))
            if className.contains("TabBar") || className.contains("_UITab") { return true }
            if view === tbc.view { break }
            cursor = view.superview
        }
        if let selectedView = tbc.selectedViewController?.view,
           focusedView.isDescendant(of: tbc.view),
           !focusedView.isDescendant(of: selectedView) {
            return true
        }
        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        let allowed = originalDelegate?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
        if allowed && viewController === tabBarController.selectedViewController { triggerReselect() }
        return allowed
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        originalDelegate?.tabBarController?(tabBarController, didSelect: viewController)
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (originalDelegate?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let originalDelegate, originalDelegate.responds(to: aSelector) { return originalDelegate }
        return super.forwardingTarget(for: aSelector)
    }
}
