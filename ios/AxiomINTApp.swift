import Charts
import Foundation
import SwiftUI

private func dateLabel(_ raw: String?) -> String {
    guard let raw, let date = parseDate(raw) else { return "No disponible" }
    return date.formatted(date: .abbreviated, time: .shortened)
}

private func parseDate(_ raw: String) -> Date? {
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = parser.date(from: raw) { return date }
    parser.formatOptions = [.withInternetDateTime]
    return parser.date(from: raw)
}

private struct Overview: Decodable {
    struct Market: Decodable {
        let nextOpen: String?
    }

    struct Headline: Decodable {
        let title: String
        let source: String
        let when: String?
    }

    let news: [Headline]?
    let asOf: String
    let decision: String
    let market: Market
}

private enum AccountMode: String, CaseIterable {
    case live
    case paper

    var title: String { self == .live ? "Live" : "Paper · Simulado" }
}

private struct Finance: Decodable {
    struct Movement: Decodable {
        let kind: String?
        let symbol: String?
        let at: String?
        let amount: String?
        let qty: String?
        let price: String?

        var title: String {
            switch kind {
            case "CSD": "Depósito"
            case "CSW": "Retiro"
            default: [kind, symbol].compactMap { $0 }.joined(separator: " · ")
            }
        }
    }

    struct EquityPoint: Decodable {
        let at: String
        let value: String
    }

    struct Position: Decodable {
        let symbol: String
        let qty: String
        let value: String
        let pnl: String?
    }

    struct Balances: Decodable {
        let totals: [String: String?]
        let positions: [Position]
    }

    let status: String
    let balancesAt: String?
    let balances: Balances?
    let equitySeries: [EquityPoint]?
    let movements: [Movement]?
    let movementsAt: String?
}

private enum SectionID: String, CaseIterable, Identifiable {
    case radar, watchlist, learning, strategies, shadow, readiness, notifications, resources, approvals
    case liveJournal = "journal-live"
    case paperJournal = "journal-paper"
    case development = "development-center"
    case history = "assistant-history"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .radar: "Radar"
        case .watchlist: "Seguimiento"
        case .learning: "Aprendizaje"
        case .strategies: "Strategy Lab"
        case .shadow: "Shadow"
        case .readiness: "Preparación operativa"
        case .notifications: "Avisos"
        case .resources: "Recursos"
        case .approvals: "Ensayos"
        case .liveJournal: "Diario Live"
        case .paperJournal: "Diario Paper · Simulado"
        case .development: "Centro de Desarrollo"
        case .history: "Assistant"
        }
    }
}

private struct WorkspaceSection: Decodable {
    struct Row: Decodable {
        let title: String
        let detail: String?
        let at: String?
    }

    let source: String?
    let scope: String?
    let asOf: String?
    let rows: [Row]
    let count: Int?
    let step: Int?
}

private struct LiveTrialStatus: Decodable {
    struct Observation: Decodable {
        let at: String?
        let reconciledQtyPricePosition: Bool?
        let filledQty: String?
        let averagePrice: String?
        let grossUnrealizedUsd: String?
        let grossRealizedUsd: String?
        let grossReturnPct: String?
        let exitReview: String?
    }

    struct Proposal: Decodable {
        let id: String
        let fingerprint: String
        let symbol: String
        let state: String
        let qty: String
        let limit: String
        let feeCents: Int
        let totalCents: Int
        let expires: String
        let quoteAt: String
        let fundsAsOf: String
        let observation: Observation?
    }

    let armed: Bool
    let proposal: Proposal?
}

private enum LiveDecision: String {
    case approve, revoke
}

private struct LiveReviewReceipt: Decodable {
    let recorded: Bool
}

private struct Owner: Decodable {
    let role: String
}

private enum AccessError: LocalizedError {
    case invalidHost, unauthorized, unavailable, rateLimited

    var errorDescription: String? {
        switch self {
        case .invalidHost: "Escribe el nombre de tu servidor privado, terminado en .ts.net."
        case .unauthorized: "No se pudo validar la sesión Owner."
        case .unavailable: "AxiomINT no está disponible. Comprueba Tailscale y vuelve a intentar."
        case .rateLimited: "Demasiados intentos. Espera antes de volver a iniciar sesión."
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct AxiomClient {
    let base: URL
    let session: URLSession

    init(host: String) throws {
        let name = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let label = "[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
        guard name.range(of: #"^\#(label)\.\#(label)\.ts\.net$"#, options: .regularExpression) != nil,
              let base = URL(string: "https://\(name)") else {
            throw AccessError.invalidHost
        }
        self.base = base
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        settings.timeoutIntervalForRequest = 12
        session = URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
    }

    func request(
        _ route: String, method: String = "GET", body: [String: String]? = nil,
        query: [URLQueryItem] = [], turnID: String? = nil
    ) async throws -> Data {
        var url = base.appending(path: "mobile/api/\(route)")
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if method != "GET" {
            request.setValue(base.absoluteString, forHTTPHeaderField: "Origin")
        }
        if let turnID { request.setValue(turnID, forHTTPHeaderField: "Idempotency-Key") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200, 204: return data
        case 401, 403: throw AccessError.unauthorized
        case 429: throw AccessError.rateLimited
        default: throw AccessError.unavailable
        }
    }

    func read<Value: Decodable>(_ route: String, as type: Value.Type) async throws -> Value {
        try decode(type, from: await request(route))
    }

    func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }
}

@MainActor
private final class Workspace: ObservableObject {
    @Published private(set) var overview: Overview?
    @Published private(set) var finance: Finance?
    @Published private(set) var mode: AccountMode = .live
    @Published private(set) var signedIn = false
    @Published private(set) var working = false
    @Published private(set) var message: String?
    private var client: AxiomClient?

    func signIn(host: String, password: String) async {
        guard !working else { return }
        working = true
        defer { working = false }
        message = nil
        do {
            let connection = try AxiomClient(host: host)
            let response = try await connection.request("session", method: "POST", body: ["password": password])
            guard try connection.decode(Owner.self, from: response).role == "Owner" else {
                throw AccessError.unauthorized
            }
            client = connection
            signedIn = true
            await load(connection)
        } catch {
            message = readable(error)
        }
    }

    func refresh() async {
        guard let client, !working else { return }
        working = true
        defer { working = false }
        await load(client)
    }

    func select(_ requested: AccountMode) async {
        guard requested != mode, !working, signedIn else { return }
        finance = nil
        mode = requested
        await refresh()
    }

    func signOut() async {
        guard let client, !working else { return }
        working = true
        defer { working = false }
        do {
            _ = try await client.request("session", method: "DELETE")
            clear()
        } catch AccessError.unauthorized {
            clear()
        } catch {
            clear()
            message = "Sesión cerrada en este iPhone. No se pudo confirmar la revocación en el servidor."
        }
    }

    func section(_ section: SectionID) async throws -> WorkspaceSection {
        try await privateCall {
            let data = try await $0.request(
                "workspace/\(section.rawValue)", query: [URLQueryItem(name: "lang", value: "es")]
            )
            return try $0.decode(WorkspaceSection.self, from: data)
        }
    }

    func liveTrialStatus() async throws -> LiveTrialStatus {
        try await privateCall { try await $0.read("live-trial", as: LiveTrialStatus.self) }
    }

    func review(_ proposal: LiveTrialStatus.Proposal, decision: LiveDecision) async throws {
        try await privateCall { client in
            let response = try await client.request("live-trial/review", method: "POST", body: [
                "id": proposal.id,
                "fingerprint": proposal.fingerprint,
                "decision": decision.rawValue
            ])
            guard try client.decode(LiveReviewReceipt.self, from: response).recorded else {
                throw AccessError.unavailable
            }
        }
    }

    func ask(_ question: String, turnID: String) async throws {
        try await privateCall {
            _ = try await $0.request("chat", method: "POST", body: ["question": question],
                                     query: [URLQueryItem(name: "lang", value: "es")], turnID: turnID)
        }
    }

    func clearHistory() async throws {
        try await privateCall { _ = try await $0.request("chat/history", method: "DELETE") }
    }

    func replay(symbol: String, start: Date, end: Date, minutes: Int, step: Int) async throws -> WorkspaceSection {
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let query = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "start", value: format.string(from: start)),
            URLQueryItem(name: "end", value: format.string(from: end)),
            URLQueryItem(name: "minutes", value: String(minutes)),
            URLQueryItem(name: "step", value: String(step))
        ]
        return try await privateCall {
            let data = try await $0.request("replay", query: query)
            return try $0.decode(WorkspaceSection.self, from: data)
        }
    }

    private func privateCall<Result>(_ call: (AxiomClient) async throws -> Result) async throws -> Result {
        guard let client else { throw AccessError.unauthorized }
        do {
            let result = try await call(client)
            guard self.client?.session === client.session else { throw AccessError.unauthorized }
            return result
        } catch AccessError.unauthorized {
            if self.client?.session === client.session { clear() }
            throw AccessError.unauthorized
        }
    }

    private func load(_ connection: AxiomClient) async {
        message = nil
        do {
            async let summary = connection.read("overview", as: Overview.self)
            async let balances = connection.read("finance/\(mode.rawValue)", as: Finance.self)
            (overview, finance) = try await (summary, balances)
        } catch is CancellationError {
            return
        } catch AccessError.unauthorized {
            clear()
            message = "Tu sesión expiró o el acceso privado no está disponible."
        } catch {
            overview = nil
            finance = nil
            message = readable(error)
        }
    }

    private func clear() {
        client?.session.invalidateAndCancel()
        client = nil
        overview = nil
        finance = nil
        signedIn = false
        mode = .live
        message = nil
    }

    private func readable(_ error: Error) -> String {
        (error as? AccessError)?.errorDescription ?? AccessError.unavailable.localizedDescription
    }
}

@main
struct AxiomINTApp: App {
    var body: some Scene {
        WindowGroup { Home() }
    }
}

@MainActor
private struct Home: View {
    @StateObject private var workspace = Workspace()
    @AppStorage("privateHost") private var host = ""
    @State private var password = ""
    private enum Screen: Hashable {
        case home, portfolio, assistant, approvals, explore
    }

    @State private var screen: Screen = .home
    @State private var selectedEquityDate: Date?
    @Environment(\.scenePhase) private var scenePhase

    private let ink = Color(red: 0.035, green: 0.063, blue: 0.092)
    private let panel = Color(red: 0.072, green: 0.111, blue: 0.155)
    private let mint = Color(red: 0.48, green: 0.95, blue: 0.80)
    @ScaledMetric(relativeTo: .largeTitle) private var balanceSize = 44

    var body: some View {
        Group {
            if workspace.signedIn {
                TabView(selection: $screen) {
                    canvas { homeDashboard }
                        .tabItem { Label("Inicio", systemImage: "house") }
                        .tag(Screen.home)

                    canvas { portfolio }
                        .tabItem { Label("Cartera", systemImage: "chart.pie") }
                        .tag(Screen.portfolio)

                    NavigationStack {
                        SectionPage(workspace: workspace, section: .history)
                    }
                    .tabItem { Label("Assistant", systemImage: "bubble.left.and.text.bubble.right") }
                    .tag(Screen.assistant)

                    NavigationStack {
                        TrialStatusPage(workspace: workspace)
                    }
                    .tabItem { Label("Aprobaciones", systemImage: "checkmark.shield") }
                    .tag(Screen.approvals)

                    ResearchHub(workspace: workspace)
                        .tabItem { Label("Explorar", systemImage: "square.grid.2x2") }
                        .tag(Screen.explore)
                }
                .tint(mint)
            } else {
                canvas { signInCard }
            }
        }
        .background(ink.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .privacySensitive()
        .onChange(of: workspace.signedIn) { _, signedIn in
            if !signedIn { screen = .home }
        }
        .overlay {
            if scenePhase != .active {
                ink.ignoresSafeArea().overlay { Text("AxiomINT").font(.headline) }
            }
        }
        .onChange(of: workspace.mode) { _, _ in selectedEquityDate = nil }
        .onChange(of: screen) { _, _ in selectedEquityDate = nil }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await workspace.refresh() } }
        }
    }

    private func canvas<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let message = workspace.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(panel, in: RoundedRectangle(cornerRadius: 12))
                }
                content()
            }
            .padding(20)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await workspace.refresh() }
        .background(ink.ignoresSafeArea())
    }

    private var homeDashboard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Resumen").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let finance = workspace.finance {
                Text("Alpaca \(workspace.mode.title)").font(.subheadline).foregroundStyle(.secondary)
                portfolioCard(finance)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                shortcut("Cartera", icon: "chart.pie", destination: .portfolio)
                shortcut("Assistant", icon: "bubble.left.and.text.bubble.right", destination: .assistant)
                shortcut("Aprobaciones", icon: "checkmark.shield", destination: .approvals)
                shortcut("Explorar", icon: "square.grid.2x2", destination: .explore)
            }
            operations
        }
    }

    private func shortcut(_ title: String, icon: String, destination: Screen) -> some View {
        Button {
            screen = destination
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.title3).foregroundStyle(mint)
                    .accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            .background(panel, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(mint.opacity(0.35))
                }
                .accessibilityHidden(true)
            Text("AxiomINT").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if workspace.signedIn {
                Button {
                    Task { await workspace.refresh() }
                } label: {
                    Group {
                        if workspace.working {
                            ProgressView().tint(mint)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .accessibilityLabel(workspace.working ? "Actualizando AxiomINT" : "Actualizar")
                .disabled(workspace.working)
                Menu {
                    Button("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right") {
                        Task { await workspace.signOut() }
                    }
                    .disabled(workspace.working)
                } label: {
                    Image(systemName: "person.crop.circle").font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Cuenta Owner")
            } else {
                Image(systemName: "lock.shield").foregroundStyle(mint)
                    .accessibilityLabel("Acceso privado")
            }
        }
        .tint(mint)
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tu cartera privada").font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Conéctate con tu cuenta Owner a través de Tailscale.")
                .foregroundStyle(.secondary)
            TextField("Servidor Tailscale (.ts.net)", text: $host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(14)
                .background(ink, in: RoundedRectangle(cornerRadius: 12))
            SecureField("Contraseña Owner", text: $password)
                .padding(14)
                .background(ink, in: RoundedRectangle(cornerRadius: 12))
            Button {
                let entered = password
                password = ""
                Task { await workspace.signIn(host: host, password: entered) }
            } label: {
                Label {
                    Text(workspace.working ? "Iniciando sesión…" : "Entrar")
                        .fontWeight(.semibold)
                } icon: {
                    if workspace.working { ProgressView().tint(ink) }
                }
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .tint(mint)
            .foregroundStyle(ink)
            .disabled(host.isEmpty || password.isEmpty || workspace.working)
        }
        .padding(20)
        .background(panel, in: RoundedRectangle(cornerRadius: 24))
    }

    private var portfolio: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Cartera").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Picker("Cuenta", selection: Binding(
                get: { workspace.mode },
                set: { mode in Task { await workspace.select(mode) } }
            )) {
                ForEach(AccountMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(workspace.working)

            if let finance = workspace.finance {
                portfolioCard(finance)
                VStack(spacing: 1) {
                    metric("Efectivo", "cash", finance)
                    metric("Poder de compra", "buying_power", finance)
                    metric("P/G no realizada", "unrealized", finance)
                }
                .background(panel, in: RoundedRectangle(cornerRadius: 18))
                if let holdings = finance.balances?.positions {
                    positions(holdings)
                }
                if let movements = finance.movements {
                    movementList(movements, at: finance.movementsAt)
                }
            }
        }
    }

    @ViewBuilder
    private var operations: some View {
        if let overview = workspace.overview {
            VStack(alignment: .leading, spacing: 10) {
                Label("Operación", systemImage: "clock").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                LabeledContent("Estado", value: overview.decision)
                LabeledContent("Próxima apertura", value: dateLabel(overview.market.nextOpen))
                LabeledContent("Datos al", value: dateLabel(overview.asOf))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(panel, in: RoundedRectangle(cornerRadius: 18))
            if let news = overview.news, !news.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Noticias recientes").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(Array(news.enumerated()), id: \.offset) { item in
                        if item.offset > 0 { Divider() }
                        Text(item.element.title)
                        Text("\(item.element.source) · \(dateLabel(item.element.when))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(panel, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    private func movementList(_ items: [Finance.Movement], at: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Movimientos recientes").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Última sincronización: \(dateLabel(at))")
                .font(.caption).foregroundStyle(.secondary)
            if items.isEmpty { Text("Sin movimientos recientes").foregroundStyle(.secondary) }
            ForEach(Array(items.enumerated()), id: \.offset) { item in
                let movement = item.element
                if item.offset > 0 { Divider() }
                LabeledContent {
                    if let qty = movement.qty, let price = movement.price {
                        Text("\(qty) × \(currency(price))").monospacedDigit()
                    } else {
                        Text(currency(movement.amount)).monospacedDigit()
                    }
                } label: {
                    VStack(alignment: .leading) {
                        Text(movement.title.isEmpty ? "Movimiento" : movement.title)
                        Text(dateLabel(movement.at)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private func portfolioCard(_ finance: Finance) -> some View {
        let history = (finance.equitySeries ?? []).compactMap { point -> (date: Date, value: Double)? in
            guard let date = parseDate(point.at), let value = Double(point.value), value.isFinite else {
                return nil
            }
            return (date, value)
        }.sorted { $0.date < $1.date }

        let selected = selectedEquityDate.flatMap { target in
            history.min { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }
        }

        return VStack(alignment: .leading, spacing: 10) {
            Label(statusLabel(finance.status),
                  systemImage: finance.status == "connected" ? "checkmark.circle.fill" : "clock")
                .font(.caption.weight(.semibold))
                .foregroundStyle(finance.status == "connected" ? mint : Color.orange)
            Text("Balance de cartera").font(.subheadline).foregroundStyle(.secondary)
            Text(currency(finance.balances?.totals["portfolio_value"] ?? nil))
                .font(.system(size: balanceSize, weight: .semibold, design: .monospaced))
                .minimumScaleFactor(0.55)
                .lineLimit(1)
                .accessibilityLabel("Balance de cartera")
                .accessibilityValue(currency(finance.balances?.totals["portfolio_value"] ?? nil))
            if history.count >= 2 {
                Chart {
                    ForEach(Array(history.enumerated()), id: \.offset) { point in
                        LineMark(
                            x: .value("Fecha", point.element.date),
                            y: .value("Patrimonio", point.element.value)
                        )
                        .foregroundStyle(mint)
                    }
                    if let selected {
                        RuleMark(x: .value("Corte seleccionado", selected.date))
                            .foregroundStyle(mint.opacity(0.45))
                        PointMark(x: .value("Fecha", selected.date), y: .value("Patrimonio", selected.value))
                            .foregroundStyle(mint)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXSelection(value: $selectedEquityDate)
                .frame(height: 112)
                .accessibilityLabel("Historial de patrimonio observado")
                if let selected {
                    LabeledContent(
                        selected.date.formatted(date: .abbreviated, time: .shortened),
                        value: selected.value.formatted(.currency(code: "USD"))
                    )
                    .font(.caption).monospacedDigit()
                }
                Text("Patrimonio observado · incluye movimientos de efectivo")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Último saldo válido: \(dateLabel(finance.balancesAt))")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.095, green: 0.22, blue: 0.20), panel],
                           startPoint: .topTrailing, endPoint: .bottomLeading),
            in: RoundedRectangle(cornerRadius: 24)
        )
    }

    private func positions(_ positions: [Finance.Position]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Posiciones").font(.headline).accessibilityAddTraits(.isHeader)
            if positions.isEmpty {
                Text("Sin posiciones abiertas").foregroundStyle(.secondary)
            }
            ForEach(Array(positions.enumerated()), id: \.offset) { item in
                let position = item.element
                if item.offset > 0 { Divider() }
                LabeledContent {
                    VStack(alignment: .trailing) {
                        Text(currency(position.value)).monospacedDigit()
                        Text("P/G: \(currency(position.pnl))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } label: {
                    VStack(alignment: .leading) {
                        Text(position.symbol).font(.headline)
                        Text("Cantidad: \(position.qty)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private func metric(_ label: String, _ key: String, _ finance: Finance) -> some View {
        LabeledContent {
            Text(currency(finance.balances?.totals[key] ?? nil)).monospacedDigit()
        } label: {
            Text(label).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func currency(_ raw: String?) -> String {
        guard let raw, let value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) else {
            return "No disponible"
        }
        return value.formatted(.currency(code: "USD"))
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "connected": "En línea"
        case "refreshing": "Actualizando"
        case "stale": "Desactualizado"
        default: "No disponible"
        }
    }


}

@MainActor
private struct ResearchHub: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section("Mercados e investigación") {
                    link(.radar, icon: "scope")
                    link(.watchlist, icon: "list.bullet")
                    link(.strategies, icon: "chart.bar.xaxis")
                    link(.learning, icon: "brain")
                    link(.shadow, icon: "waveform.path")
                    NavigationLink {
                        ReplayPage(workspace: workspace)
                    } label: {
                        Label("Market Replay", systemImage: "clock.arrow.circlepath")
                    }
                }
                Section("Actividad") {
                    link(.liveJournal, icon: "book.closed")
                    link(.paperJournal, icon: "book.closed")
                    link(.approvals, icon: "checklist")
                    link(.readiness, icon: "shield")
                    link(.notifications, icon: "bell")
                }
                Section("Sistema") {
                    link(.resources, icon: "cpu")
                    link(.development, icon: "hammer")
                }
            }
            .navigationTitle("Explorar")
        }
        .privacySensitive()
        .overlay {
            if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() }
        }
    }

    private func link(_ section: SectionID, icon: String) -> some View {
        NavigationLink {
            SectionPage(workspace: workspace, section: section)
        } label: {
            Label(section.title, systemImage: icon)
        }
    }
}

@MainActor
private struct SectionPage: View {
    @ObservedObject var workspace: Workspace
    let section: SectionID
    @State private var data: WorkspaceSection?
    @State private var draft = ""
    @State private var pending: (question: String, id: String)?
    @State private var sending = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingDelete = false
    @State private var suggestingSymbol = false
    @State private var symbolDraft = ""
    @State private var researchingExit = false

    var body: some View {
        ScrollViewReader { scroll in
            List {
                if let data {
                    if section == .history { conversation(data.rows) }
                    else { EvidenceRows(data: data) }
                }
                if sending, let pending {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(pending.question).foregroundStyle(.secondary)
                        ProgressView("Esperando al Assistant…")
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                } else if busy {
                    ProgressView(section == .history ? "Cargando conversación…" : "Cargando…")
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                    Button(section == .history ? "Actualizar historial" : "Actualizar") {
                        Task { await refresh() }
                    }
                    .disabled(busy)
                }
                if section == .history {
                    Color.clear.frame(height: 1)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .accessibilityHidden(true)
                        .id("latest-message")
                }
            }
            .onChange(of: data?.rows.first.map { [$0.title, $0.at ?? ""] }, initial: true) { _, _ in
                if section == .history { scroll.scrollTo("latest-message", anchor: .bottom) }
            }
            .onChange(of: sending) { _, active in
                if active {
                    withAnimation { scroll.scrollTo("latest-message", anchor: .bottom) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if section == .history { composer }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(section.title)
        .task { await refresh() }
        .refreshable { await refresh() }
        .toolbar {
            if section == .history {
                Button {
                    symbolDraft = ""
                    researchingExit = false
                    suggestingSymbol = true
                } label: {
                    Label("Sugerir símbolo", systemImage: "plus.bubble")
                }
                .disabled(busy)
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("Borrar historial", systemImage: "trash")
                }
                .disabled(busy || data?.rows.isEmpty != false)
            }
        }
        .sheet(isPresented: $suggestingSymbol) {
            NavigationStack {
                Form {
                    Section("Símbolo") {
                        TextField("Ej. SPY", text: $symbolDraft)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .onSubmit(addSymbolToDraft)
                        Picker("Qué quieres revisar", selection: $researchingExit) {
                            Text("Posible compra").tag(false)
                            Text("Posible salida").tag(true)
                        }
                    }
                    Text("El Assistant analizará la idea cuando envíes la pregunta. No se crea ninguna orden.")
                        .foregroundStyle(.secondary)
                }
                .navigationTitle("Sugerir un activo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { suggestingSymbol = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Usar en el chat", action: addSymbolToDraft)
                            .disabled(!symbolIsValid)
                    }
                }
            }
        }
        .confirmationDialog("¿Borrar la conversación de Mobile?", isPresented: $confirmingDelete) {
            Button("Borrar historial", role: .destructive) {
                Task {
                    await run {
                        try await workspace.clearHistory()
                        pending = nil
                        data = nil
                        data = try await workspace.section(section)
                    }
                }
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Pregúntame sobre tu cartera o el mercado", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(12)
                .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))
                .disabled(busy)
            Button {
                send()
            } label: {
                Image(systemName: pending?.question == trimmedDraft ? "arrow.clockwise.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(pending?.question == trimmedDraft ? "Reintentar pregunta" : "Enviar pregunta")
            .disabled(busy || trimmedDraft.isEmpty || trimmedDraft.utf16.count > 600)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestedSymbol: String {
        symbolDraft.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private var symbolIsValid: Bool {
        suggestedSymbol.range(of: "^[A-Z]{1,5}$", options: .regularExpression) != nil
    }

    private func addSymbolToDraft() {
        guard symbolIsValid else { return }
        let intent = researchingExit ? "una posible salida de" : "una posible compra de"
        draft = "Quiero investigar \(intent) \(suggestedSymbol). ¿Qué muestran el precio reciente y las noticias, con fecha y fuente? ¿Qué riesgos o datos faltantes debería revisar antes de decidir?"
        suggestingSymbol = false
    }

    private var chatStarters: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("¿Qué quieres revisar hoy?", systemImage: "bubble.left.and.text.bubble.right")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Puedes empezar con una pregunta y seguir con otra en la misma conversación.")
                .foregroundStyle(.secondary)
            ForEach([
                "¿Cómo va mi cartera Live?",
                "¿Qué vigila el radar del mercado?",
                "¿Qué riesgos debería revisar hoy?"
            ], id: \.self) { question in
                Button {
                    draft = question
                } label: {
                    HStack {
                        Text(question)
                        Spacer()
                        Image(systemName: "pencil").accessibilityHidden(true)
                    }
                    .padding(12)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityHint("Coloca la pregunta en el cuadro de texto sin enviarla")
            }
        }
        .padding(.vertical, 12)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func conversation(_ rows: [WorkspaceSection.Row]) -> some View {
        Group {
            if rows.isEmpty {
                chatStarters
            }
            ForEach(Array(rows.reversed().enumerated()), id: \.offset) { item in
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.element.title)
                        .padding(12)
                        .background(Color.accentColor.opacity(0.17), in: RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    if let reply = item.element.detail {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("Assistant", systemImage: "sparkle")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                if let at = item.element.at, let timestamp = parseDate(at) {
                                    Text(timestamp, style: .time)
                                        .font(.caption.monospacedDigit())
                                }
                            }
                            .foregroundStyle(.secondary)
                            Text(reply)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                        }
                        .padding(12)
                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
    }

    private func send() {
        Task {
            await run {
                let question = trimmedDraft
                guard !question.isEmpty, question.utf16.count <= 600 else { return }
                if pending?.question != question {
                    pending = (question, UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())
                }
                guard let turn = pending else { return }
                sending = true
                defer { sending = false }
                do {
                    try await workspace.ask(turn.question, turnID: turn.id)
                } catch is CancellationError {
                    return
                } catch {
                    self.error = "No se confirmó el envío. Puedes reintentar la misma pregunta sin duplicarla."
                    return
                }
                pending = nil
                draft = ""
                do {
                    data = try await workspace.section(section)
                } catch is CancellationError {
                    return
                } catch {
                    self.error = "La pregunta se guardó, pero no pude cargar la respuesta. Actualiza el historial."
                }
            }
        }
    }

    private func refresh() async {
        await run { data = try await workspace.section(section) }
    }

    private func run(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await operation()
        } catch is CancellationError {
            return
        } catch let failure {
            if section != .history { data = nil }
            error = (failure as? AccessError)?.localizedDescription ?? "No se pudo cargar esta sección."
        }
    }
}

private struct EvidenceRows: View {
    let data: WorkspaceSection

    var body: some View {
        Section {
            if let source = data.source { LabeledContent("Fuente", value: source) }
            if let scope = data.scope { Text(scope) }
            if let asOf = data.asOf { LabeledContent("Corte", value: asOf) }
        }
        Section {
            if data.rows.isEmpty { Text("No hay registros disponibles.").foregroundStyle(.secondary) }
            ForEach(Array(data.rows.enumerated()), id: \.offset) { item in
                let row = item.element
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.title).font(.headline)
                    if let detail = row.detail { Text(detail) }
                    if let at = row.at { Text(at).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.vertical, 4)
                .textSelection(.enabled)
            }
        }
    }
}

@MainActor
private struct ReplayPage: View {
    @ObservedObject var workspace: Workspace
    @State private var symbol = "SPY"
    @State private var start = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var end = Date()
    @State private var minutes = 0
    @State private var data: WorkspaceSection?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        List {
            Section("Archivo histórico · NO TRADE") {
                TextField("Símbolo", text: $symbol)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                DatePicker("Inicio", selection: $start, displayedComponents: .date)
                DatePicker("Fin", selection: $end, displayedComponents: .date)
                Picker("Intervalo", selection: $minutes) {
                    Text("Diario").tag(0)
                    Text("15 min").tag(15)
                }
                Button("Abrir archivo guardado") { Task { await load(0) } }
                    .disabled(busy || start > end || symbol.uppercased().range(
                        of: "^[A-Z]{1,5}$", options: .regularExpression
                    ) == nil)
            }
            if let data {
                if let step = data.step, let count = data.count {
                    Section {
                        LabeledContent("Vela", value: "\(step + 1) / \(count)")
                        HStack {
                            Button("Anterior") { Task { await load(step - 1) } }
                                .disabled(step == 0 || busy)
                            Spacer()
                            Button("Siguiente") { Task { await load(step + 1) } }
                                .disabled(step >= min(count - 1, 200) || busy)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                EvidenceRows(data: data)
            }
            if busy { ProgressView() }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
        .navigationTitle("Market Replay")
        .onChange(of: symbol) { _, _ in data = nil }
        .onChange(of: start) { _, _ in data = nil }
        .onChange(of: end) { _, _ in data = nil }
        .onChange(of: minutes) { _, _ in data = nil }
    }

    private func load(_ step: Int) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        let current = (symbol, start, end, minutes)
        do {
            let reply = try await workspace.replay(
                symbol: current.0.uppercased(), start: current.1, end: current.2, minutes: current.3, step: step
            )
            if current == (symbol, start, end, minutes) { data = reply }
        } catch is CancellationError {
            return
        } catch {
            data = nil
            self.error = "No se pudo abrir el archivo. Comprueba el intervalo y las fechas."
        }
    }
}

@MainActor
private struct TrialStatusPage: View {
    private struct Review {
        let proposal: LiveTrialStatus.Proposal
        let decision: LiveDecision

        var title: String {
            decision == .approve ? "¿Autorizar una compra real?" : "¿Revocar antes del envío?"
        }
    }

    @ObservedObject var workspace: Workspace
    @Environment(\.scenePhase) private var phase
    @State private var status: LiveTrialStatus?
    @State private var pending: Review?
    @State private var confirming = false
    @State private var loading = false
    @State private var reviewing = false
    @State private var failed = false
    @State private var reviewMessage: String?

    var body: some View {
        List {
            Section("Alpaca Live · Cuenta real") {
                Text("Una compra técnica. No autoriza ventas ni compras futuras.")
            }
            if let status {
                if let proposal = status.proposal {
                    Section {
                        orderSummary(proposal)
                    }
                    Section("Detalles de la orden") {
                        proposalRows(proposal, armed: status.armed)
                    }
                    if let observation = proposal.observation {
                        Section("Seguimiento de la operación") {
                            observationRows(observation)
                        }
                    }
                } else {
                    ContentUnavailableView("Sin propuesta", systemImage: "checkmark.shield",
                                           description: Text("Las propuestas vigentes aparecerán aquí."))
                }
                LabeledContent("Ejecutor", value: status.armed ? "Armado" : "Desarmado")
                Section("Automatización Live") {
                    LabeledContent("Compras", value: "Aprobación individual")
                    LabeledContent("Ventas automáticas", value: "No habilitadas")
                }
            } else if !failed {
                ProgressView()
            }
            if failed { Text("No se pudo verificar el estado actual.") }
            if let reviewMessage { Text(reviewMessage) }
            Button("Actualizar estado") { Task { await load() } }
                .disabled(loading || reviewing)
        }
        .navigationTitle("Aprobaciones")
        .task(id: phase) {
            guard phase == .active else { return }
            await load()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) }
                catch { break }
                await load()
            }
        }
        .refreshable { await load() }
        .confirmationDialog(pending?.title ?? "", isPresented: $confirming, titleVisibility: .visible,
                            presenting: pending) { review in
            Button(review.decision == .approve ? "Autorizar compra real" : "Revocar", role: .destructive) {
                Task { await submit(review) }
            }
        } message: { review in
            let order = review.proposal
            if review.decision == .approve {
                Text("\(order.symbol) · \(order.qty) acciones · límite USD \(order.limit) por acción. Total máximo \(money(order.totalCents)), cargos incluidos. El desembolso completo está en riesgo.")
            } else {
                Text("Esto no cancela una orden que ya empezó a enviarse al bróker.")
            }
        }
    }

    private func orderSummary(_ proposal: LiveTrialStatus.Proposal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(label(proposal.state), systemImage: "circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(proposal.state == "pending" ? Color.orange : Color.secondary)
            Text("Compra de \(proposal.symbol)").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(money(proposal.totalCents)).font(.largeTitle.monospacedDigit().weight(.semibold))
                .accessibilityLabel("Máximo con cargos")
                .accessibilityValue(money(proposal.totalCents))
            Text("Total máximo, cargos incluidos").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func proposalRows(_ proposal: LiveTrialStatus.Proposal, armed: Bool) -> some View {
        LabeledContent("Cantidad", value: proposal.qty)
        LabeledContent("Límite por acción", value: "USD \(proposal.limit)")
        LabeledContent("Cargos reservados", value: money(proposal.feeCents))
        LabeledContent("Vence", value: dateLabel(proposal.expires))
        LabeledContent("Cotización · Alpaca IEX", value: dateLabel(proposal.quoteAt))
        LabeledContent("Comprobación de fondos", value: dateLabel(proposal.fundsAsOf))
        if armed && proposal.state == "pending" {
            Button("Revisar compra real") { confirm(proposal, .approve) }
                .disabled(loading || reviewing || failed)
        }
        if ["pending", "approved", "reserved"].contains(proposal.state) {
            Button("Revocar antes del envío", role: .destructive) { confirm(proposal, .revoke) }
                .disabled(loading || reviewing || failed)
        }
    }

    @ViewBuilder
    private func observationRows(_ observation: LiveTrialStatus.Observation) -> some View {
        if let at = observation.at {
            LabeledContent("Última observación", value: dateLabel(at))
        }
        if let qty = observation.filledQty {
            LabeledContent("Cantidad ejecutada", value: qty)
        }
        if let price = observation.averagePrice {
            LabeledContent("Precio medio", value: "USD \(price)")
        }
        if observation.reconciledQtyPricePosition == true {
            Label("Posición conciliada con el bróker", systemImage: "checkmark.circle")
        }
        if let gross = observation.grossUnrealizedUsd {
            let percentage = observation.grossReturnPct.map { " (\($0) %)" } ?? ""
            LabeledContent("P/G bruta no realizada", value: "USD \(gross)\(percentage)")
        }
        if let realized = observation.grossRealizedUsd {
            LabeledContent("P/G bruta realizada", value: "USD \(realized)")
        }
        if let reason = observation.exitReview {
            Label(exitReason(reason), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.orange)
        }
    }

    private func exitReason(_ code: String) -> String {
        switch code {
        case "reconciliation": "Revisión: la posición y el diario no coinciden."
        case "loss_threshold": "Revisión: se alcanzó el umbral de pérdida."
        case "time_horizon": "Revisión: se alcanzó el horizonte de seguimiento."
        default: "La posición requiere revisión."
        }
    }

    private func money(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "USD"))
    }

    private func label(_ state: String) -> String {
        switch state {
        case "pending": "Pendiente de aprobación"
        case "approved": "Autorizada · no enviada"
        case "reserved": "Reservada · no enviada"
        case "sending": "Envío en curso"
        case "uncertain": "Envío incierto · no repetir"
        case "submitted": "Aceptada por Alpaca"
        case "partially_filled": "Ejecutada parcialmente"
        case "filled": "Ejecutada"
        case "closed": "Posición cerrada"
        case "expired": "Vencida"
        case "canceled": "Cancelada"
        case "revoked": "Revocada"
        case "rejected": "Rechazada"
        case "blocked": "Bloqueada"
        default: "Estado no reconocido"
        }
    }

    private func confirm(_ proposal: LiveTrialStatus.Proposal, _ decision: LiveDecision) {
        pending = Review(proposal: proposal, decision: decision)
        confirming = true
    }

    private func submit(_ review: Review) async {
        guard !reviewing, !loading, !failed, phase == .active,
              let current = status?.proposal,
              current.id == review.proposal.id,
              current.fingerprint == review.proposal.fingerprint,
              current.state == review.proposal.state else {
            reviewMessage = "La propuesta cambió. Revisa el estado actualizado."
            return
        }
        if review.decision == .approve, status?.armed != true || current.state != "pending" {
            return
        }
        reviewing = true
        defer { reviewing = false }
        do {
            try await workspace.review(review.proposal, decision: review.decision)
            reviewMessage = review.decision == .approve
                ? "Aprobación registrada. No confirma que Alpaca haya ejecutado la compra."
                : "Revocación registrada."
        } catch {
            reviewMessage = "No se confirmó la decisión. Comprueba el estado antes de volver a actuar."
        }
        await fetchStatus()
    }

    private func load() async {
        guard !loading, !reviewing else { return }
        await fetchStatus()
    }

    private func fetchStatus() async {
        loading = true
        defer { loading = false }
        do {
            status = try await workspace.liveTrialStatus()
            failed = false
        } catch is CancellationError {
            return
        } catch {
            status = nil
            failed = true
        }
    }
}
