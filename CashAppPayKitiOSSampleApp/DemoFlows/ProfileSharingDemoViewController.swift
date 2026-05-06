//
//  ProfileSharingDemoViewController.swift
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

/// Demo entry for the CUSTOMER_PROFILE_SHARING + ON_FILE_PAYMENT flow used
/// by Real Money Gaming partners. Themed as a sportsbook onboarding step.
/// The CTA runs the full grant flow inline — spinner in the button,
/// deeplink straight to Cash App, polling, and then a result screen on
/// approval.
final class ProfileSharingDemoViewController: UIViewController {

    private let api = RawCustomerRequestAPI()
    private let viewState = RmgOnboardingView.ViewState()
    private var flowTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Connect Cash App"
        view.backgroundColor = Asset.Colors.background.color

        let host = UIHostingController(rootView: RmgOnboardingView(state: viewState, onConnect: { [weak self] in
            self?.startGrant()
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

    private func startGrant() {
        flowTask?.cancel()
        viewState.statusBanner = nil
        viewState.isProcessing = true
        viewState.statusText = "Creating request…"

        let brandID = RawCustomerRequestAPI.sandboxBrandID
        flowTask = Task { [weak self] in
            guard let self else { return }
            do {
                let create = try await api.createRequest(
                    actions: [
                        .onFilePayment(scopeID: brandID),
                        .customerProfileSharing(scopeID: brandID),
                    ],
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
                        title: "Profile sharing request failed",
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
            let brandID = RawCustomerRequestAPI.sandboxBrandID
            let profileGrantID = request.grants?
                .first(where: { $0.action?.type == "CUSTOMER_PROFILE_SHARING" })?.id ?? "GRG_*"
            let customerID = request.customer_profile?.id ?? "CST_*"
            let nextStep = DemoResultViewController.Configuration.NextStep(
                title: "Next: backend retrieves the customer profile snapshot",
                path: "network/v1/customers/\(customerID)/snapshot",
                body: [
                    "idempotency_key": UUID().uuidString,
                    "snapshot_access": [
                        "grant_id": profileGrantID,
                        "scope_id": brandID,
                    ],
                ],
                scopesNote: "Requires API key with CUSTOMER_PROFILE_READ scope. The snapshot is single-use and the grant is consumed after a successful redemption."
            )
            let resultVC = DemoResultViewController(
                request: request,
                sentBody: sentBody,
                configuration: .init(title: "Profile Sharing Granted", nextStep: nextStep)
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

// MARK: - SwiftUI screen

private struct RmgOnboardingView: View {

    final class ViewState: ObservableObject {
        @Published var isProcessing: Bool = false
        @Published var statusText: String?
        @Published var statusBanner: StatusBanner?

        enum StatusBanner: Equatable {
            case declined
            case error(String)
        }
    }

    @ObservedObject var state: ViewState
    var onConnect: () -> Void

    private let benefits: [(icon: String, title: String, body: String)] = [
        ("bolt.fill", "Instant deposits",
         "Fund your account in seconds straight from your Cash App balance."),
        ("checkmark.shield.fill", "Verified once",
         "Share your verified Cash App profile so we can skip ID upload."),
        ("lock.fill", "You stay in control",
         "Approve every deposit in Cash App. Disconnect any time."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heroCard
                    if let banner = state.statusBanner {
                        statusBanner(banner)
                    }
                    benefitsList
                    legalCopy
                }
                .padding()
            }
            VStack(spacing: 8) {
                if let statusText = state.statusText, state.isProcessing {
                    Text(statusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                connectButton
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Verify your account")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.85))
            Text("Connect Cash App to start playing")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Text("One-tap deposits, no card or routing number required.")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.18, blue: 0.45),
                    Color(red: 0.05, green: 0.08, blue: 0.25),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(16)
    }

    private var benefitsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What we'll set up").font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(benefits.enumerated()), id: \.offset) { idx, item in
                    benefitRow(icon: item.icon, title: item.title, body: item.body)
                    if idx < benefits.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemBackground))
            .cornerRadius(12)
        }
    }

    private func benefitRow(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.10, green: 0.18, blue: 0.45).opacity(0.12))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .foregroundColor(Color(red: 0.10, green: 0.18, blue: 0.45))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).bold()
                Text(body).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private var legalCopy: some View {
        Text("By continuing, you'll share your Cash App profile (name, date of birth, address) with this app and authorize on-file deposits.")
            .font(.caption2)
            .foregroundColor(.secondary)
    }

    private func statusBanner(_ banner: ViewState.StatusBanner) -> some View {
        let (text, bg, fg): (String, Color, Color) = {
            switch banner {
            case .declined:
                return ("You declined the request. Tap Connect to try again.",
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

    private var connectButton: some View {
        Button(action: onConnect) {
            HStack(spacing: 10) {
                if state.isProcessing {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text("Connect")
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
        .accessibilityLabel("Connect Cash App")
    }
}
