import Charts
import Foundation
import SwiftUI

private struct Overview: Decodable {
    struct Market: Decodable {
        let nextOpen: String?
    }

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

    func request(_ route: String, method: String = "GET", password: String? = nil) async throws -> Data {
        var request = URLRequest(url: base.appending(path: "mobile/api/\(route)"))
        request.httpMethod = method
        if method != "GET" {
            request.setValue(base.absoluteString, forHTTPHeaderField: "Origin")
        }
        if let password {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["password": password])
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
            let response = try await connection.request("session", method: "POST", password: password)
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
    @Environment(\.scenePhase) private var scenePhase

    private let ink = Color(red: 0.035, green: 0.063, blue: 0.092)
    private let panel = Color(red: 0.072, green: 0.111, blue: 0.155)
    private let mint = Color(red: 0.48, green: 0.95, blue: 0.80)
    @ScaledMetric(relativeTo: .largeTitle) private var balanceSize = 44

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if workspace.signedIn {
                    summary
                } else {
                    signInCard
                }
                if workspace.working {
                    ProgressView("Consultando AxiomINT").tint(mint)
                }
                if let message = workspace.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout)
                }
            }
            .padding(20)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await workspace.refresh() }
        .background(ink.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .privacySensitive()
        .overlay {
            if scenePhase != .active {
                ink.ignoresSafeArea().overlay { Text("AxiomINT").font(.headline) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await workspace.refresh() } }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.path")
                .font(.title3.weight(.semibold))
                .foregroundStyle(ink)
                .frame(width: 40, height: 40)
                .background(mint, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text("AxiomINT").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if workspace.signedIn {
                Button {
                    Task { await workspace.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Actualizar")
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
                Text("Entrar")
                    .fontWeight(.semibold)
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

    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            }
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
            }
        }
    }

    private func portfolioCard(_ finance: Finance) -> some View {
        let history = (finance.equitySeries ?? []).compactMap { point -> (date: Date, value: Double)? in
            guard let date = parseDate(point.at), let value = Double(point.value), value.isFinite else {
                return nil
            }
            return (date, value)
        }.sorted { $0.date < $1.date }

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
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 112)
                .accessibilityLabel("Historial de patrimonio observado")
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
}
