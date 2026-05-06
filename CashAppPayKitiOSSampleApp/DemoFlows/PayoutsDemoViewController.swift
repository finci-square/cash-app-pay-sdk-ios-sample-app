//
//  PayoutsDemoViewController.swift
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import SwiftUI
import UIKit

/// Demo entry for the ON_FILE_PAYOUT customer-request flow, themed to look
/// like a gig-economy earnings screen. The flow runs entirely from this
/// screen — the button shows a spinner while the customer request is created
/// and polled, the deeplink is opened in Cash App, and on approval the user
/// is pushed into the result screen.
final class PayoutsDemoViewController: UIViewController {

    private let earnings = GigEarnings.sample
    private let api = RawCustomerRequestAPI()
    private let viewState = GigEarningsView.ViewState()
    private var flowTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Earnings"
        view.backgroundColor = Asset.Colors.background.color
        viewState.earnings = earnings

        let host = UIHostingController(rootView: GigEarningsView(state: viewState, onPayout: { [weak self] in
            self?.startPayout()
        }))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        host.didMove(toParent: self)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        flowTask?.cancel()
    }

    private func startPayout() {
        flowTask?.cancel()
        viewState.statusBanner = nil
        viewState.isProcessing = true
        viewState.statusText = "Creating request…"

        flowTask = Task { [weak self] in
            guard let self else { return }
            do {
                let create = try await api.createRequest(
                    actions: [.onFilePayout(scopeID: RawCustomerRequestAPI.sandboxBrandID)],
                    channel: .IN_APP,
                    redirectURL: URL(string: "CashAppPayKitiOSSampleApp://callback")
                )
                let mobileURL = create.request.auth_flow_triggers?.mobile_url
                await MainActor.run {
                    self.viewState.statusText = "Opening Cash App…"
                    if let mobileURL { self.openMobileURL(mobileURL) }
                }
                let final = try await api.pollUntilTerminal(id: create.request.id)
                await MainActor.run { self.handleTerminal(final, sentBody: create.sentBody) }
            } catch {
                await MainActor.run {
                    self.viewState.isProcessing = false
                    self.viewState.statusText = nil
                    let alert = UIAlertController(
                        title: "Payout request failed",
                        message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }

    private func handleTerminal(_ request: RawCustomerRequest, sentBody: [String: Any]) {
        viewState.isProcessing = false
        viewState.statusText = nil
        switch request.status {
        case "APPROVED":
            let grantID = request.grants?.first?.id ?? "GRG_*"
            let amountCents = NSDecimalNumber(decimal: earnings.balance * 100).uintValue
            let nextStep = DemoResultViewController.Configuration.NextStep(
                title: "Next: backend creates the payout",
                path: "network/v1/payouts",
                body: [
                    "idempotency_key": UUID().uuidString,
                    "payout": [
                        "amount": amountCents,
                        "currency": "USD",
                        "merchant_id": "MMI_*",
                        "grant_id": grantID,
                        "purpose": "SERVICES",
                        "capture": true,
                        "note": "Weekly earnings payout",
                    ],
                ],
                scopesNote: "Requires API key with PAYMENTS_WRITE scope."
            )
            let resultVC = DemoResultViewController(
                request: request,
                sentBody: sentBody,
                configuration: .init(title: "Payout Granted", nextStep: nextStep)
            )
            navigationController?.pushViewController(resultVC, animated: true)
        case "DECLINED":
            viewState.statusBanner = .declined
        default:
            viewState.statusBanner = .error("Unexpected status: \(request.status)")
        }
    }

    private func openMobileURL(_ url: URL) {
        CashAppDeeplink.open(url) { [weak self] in
            self?.viewState.statusBanner = .error("Couldn't open Cash App. Is it installed?")
        }
    }
}

// MARK: - Mock data

struct GigEarnings {
    struct Gig: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let date: String
        let amount: Decimal
    }

    let balance: Decimal
    let payPeriod: String
    let gigs: [Gig]

    static let sample = GigEarnings(
        balance: 247.50,
        payPeriod: "May 1 – May 6",
        gigs: [
            Gig(title: "Downtown delivery", subtitle: "12 stops · 3.2 hrs", date: "Today", amount: 78.40),
            Gig(title: "Airport run", subtitle: "1 trip · 47 min", date: "Yesterday", amount: 42.10),
            Gig(title: "Grocery run", subtitle: "Costco · 22 items", date: "Mon", amount: 31.85),
            Gig(title: "Furniture delivery", subtitle: "2 stops · 1.5 hrs", date: "Sun", amount: 64.00),
            Gig(title: "Lunch rush", subtitle: "8 stops · 2.1 hrs", date: "Sat", amount: 31.15),
        ]
    )
}

// MARK: - SwiftUI screen

private struct GigEarningsView: View {

    final class ViewState: ObservableObject {
        @Published var earnings: GigEarnings = .sample
        @Published var isProcessing: Bool = false
        @Published var statusText: String?
        @Published var statusBanner: StatusBanner?

        enum StatusBanner: Equatable {
            case declined
            case error(String)
        }
    }

    @ObservedObject var state: ViewState
    var onPayout: () -> Void

    private static let currencyFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    balanceCard
                    if let banner = state.statusBanner {
                        statusBanner(banner)
                    }
                    gigList
                }
                .padding()
            }
            VStack(spacing: 8) {
                if let statusText = state.statusText, state.isProcessing {
                    Text(statusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                payoutButton
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Available balance")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.85))
            Text(formatted(state.earnings.balance))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Text("Pay period · \(state.earnings.payPeriod)")
                .font(.caption)
                .foregroundColor(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.55, blue: 0.36),
                    Color(red: 0.04, green: 0.30, blue: 0.20),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(16)
    }

    private func statusBanner(_ banner: ViewState.StatusBanner) -> some View {
        let (text, bg, fg): (String, Color, Color) = {
            switch banner {
            case .declined:
                return ("You declined the payout request. Tap Pay out to try again.",
                        Color.orange.opacity(0.15), .orange)
            case .error(let msg):
                return (msg, Color.red.opacity(0.15), .red)
            }
        }()
        return HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(fg)
            Text(text).font(.footnote).foregroundColor(.primary)
            Spacer()
        }
        .padding(12)
        .background(bg)
        .cornerRadius(10)
    }

    private var gigList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent gigs").font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(state.earnings.gigs.enumerated()), id: \.element.id) { idx, gig in
                    gigRow(gig)
                    if idx < state.earnings.gigs.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemBackground))
            .cornerRadius(12)
        }
    }

    private func gigRow(_ gig: GigEarnings.Gig) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.07, green: 0.55, blue: 0.36).opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: "shippingbox.fill")
                    .foregroundColor(Color(red: 0.07, green: 0.55, blue: 0.36))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(gig.title).font(.subheadline).bold()
                Text(gig.subtitle).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("+\(formatted(gig.amount))")
                    .font(.subheadline)
                    .bold()
                    .foregroundColor(Color(red: 0.07, green: 0.55, blue: 0.36))
                Text(gig.date).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var payoutButton: some View {
        Button(action: onPayout) {
            HStack(spacing: 10) {
                if state.isProcessing {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text("Pay out to")
                        .font(.headline)
                        .foregroundColor(.white)
                    Image("cashAppPayLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 22)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.black)
            .cornerRadius(28)
        }
        .disabled(state.isProcessing)
        .accessibilityLabel("Pay out to Cash App")
    }

    private func formatted(_ value: Decimal) -> String {
        Self.currencyFormatter.string(from: value as NSDecimalNumber) ?? "$\(value)"
    }
}
