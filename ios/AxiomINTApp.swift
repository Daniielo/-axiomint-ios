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

    var body: some View {
        NavigationStack {
            Form {
                if workspace.signedIn {
                    summary
                } else {
                    Section("Acceso Owner") {
                        TextField("Servidor Tailscale (.ts.net)", text: $host)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        SecureField("Contraseña Owner", text: $password)
                        Button("Entrar") {
                            let entered = password
                            password = ""
                            Task { await workspace.signIn(host: host, password: entered) }
                        }
                        .disabled(host.isEmpty || password.isEmpty || workspace.working)
                    }
                }
                if workspace.working { ProgressView("Consultando AxiomINT") }
                if let message = workspace.message { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle("AxiomINT")
            .refreshable { await workspace.refresh() }
            .toolbar {
                if workspace.signedIn {
                    Button("Salir") { Task { await workspace.signOut() } }
                        .disabled(workspace.working)
                }
            }
        }
        .privacySensitive()
        .overlay {
            if scenePhase != .active {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                    .overlay { Text("AxiomINT").font(.headline) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await workspace.refresh() } }
        }
    }

    private var summary: some View {
        Group {
            if let overview = workspace.overview {
                Section("Operación") {
                    LabeledContent("Estado", value: overview.decision)
                    LabeledContent("Próxima apertura", value: dateLabel(overview.market.nextOpen))
                    LabeledContent("Datos al", value: dateLabel(overview.asOf))
                }
            }
            Section {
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
            }
            if let finance = workspace.finance {
                Section("Alpaca \(workspace.mode.title)") {
                    LabeledContent("Conexión", value: statusLabel(finance.status))
                    LabeledContent("Último saldo válido", value: dateLabel(finance.balancesAt))
                    metric("Balance", "portfolio_value", finance)
                    metric("Efectivo", "cash", finance)
                    metric("Poder de compra", "buying_power", finance)
                    metric("P/G no realizada", "unrealized", finance)
                }
                if let positions = finance.balances?.positions {
                    Section("Posiciones") {
                        if positions.isEmpty { Text("Sin posiciones abiertas") }
                        ForEach(Array(positions.enumerated()), id: \.offset) { item in
                            let position = item.element
                            LabeledContent {
                                VStack(alignment: .trailing) {
                                    Text(currency(position.value))
                                    Text("P/G: \(currency(position.pnl))").foregroundStyle(.secondary)
                                }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(position.symbol).font(.headline)
                                    Text("Cantidad: \(position.qty)").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            Button("Actualizar") { Task { await workspace.refresh() } }
                .disabled(workspace.working)
        }
    }

    private func metric(_ label: String, _ key: String, _ finance: Finance) -> some View {
        LabeledContent(label, value: currency(finance.balances?.totals[key] ?? nil))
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
        guard let raw else { return "No disponible" }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let precise = parser.date(from: raw)
        parser.formatOptions = [.withInternetDateTime]
        guard let date = precise ?? parser.date(from: raw) else { return "No disponible" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
