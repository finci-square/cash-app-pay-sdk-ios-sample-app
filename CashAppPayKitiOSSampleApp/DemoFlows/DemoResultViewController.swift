//
//  DemoResultViewController.swift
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

final class DemoResultViewController: UIViewController {

    struct Configuration {
        let title: String
        /// Description of the next backend step (label + JSON body).
        let nextStep: NextStep?

        struct NextStep {
            let title: String
            let path: String
            let body: [String: Any]
            let scopesNote: String?
        }
    }

    private let configuration: Configuration
    private let request: RawCustomerRequest
    private let sentBody: [String: Any]?

    init(request: RawCustomerRequest, sentBody: [String: Any]?, configuration: Configuration) {
        self.request = request
        self.sentBody = sentBody
        self.configuration = configuration
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = configuration.title
        view.backgroundColor = Asset.Colors.background.color
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Done",
                                                            style: .done,
                                                            target: self,
                                                            action: #selector(done))

        let host = UIHostingController(rootView: DemoResultView(request: request,
                                                                sentBody: sentBody,
                                                                nextStep: configuration.nextStep))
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

    @objc private func done() {
        navigationController?.popToRootViewController(animated: true)
    }
}

private struct DemoResultView: View {
    let request: RawCustomerRequest
    let sentBody: [String: Any]?
    let nextStep: DemoResultViewController.Configuration.NextStep?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                approvedHeader

                section(title: "Customer profile") {
                    keyValue("Customer ID", request.customer_profile?.id ?? "—")
                    keyValue("Cashtag", request.customer_profile?.cashtag ?? "—")
                }

                if let grants = request.grants, !grants.isEmpty {
                    section(title: "Grants") {
                        ForEach(grants, id: \.id) { grant in
                            VStack(alignment: .leading, spacing: 4) {
                                keyValue("Grant ID", grant.id)
                                keyValue("Action", grant.action?.type ?? "—")
                                keyValue("Status", grant.status)
                                if let exp = grant.expires_at {
                                    keyValue("Expires", exp)
                                }
                            }
                            .padding(.bottom, 6)
                        }
                    }
                }

                if let sentBody {
                    section(title: "Request you sent") {
                        codeBlock("POST /customer-request/v1/requests")
                        codeBlock(JSON.pretty(sentBody))
                    }
                }

                if let nextStep {
                    section(title: nextStep.title) {
                        if let scopes = nextStep.scopesNote {
                            Text(scopes)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        codeBlock("POST \(nextStep.path)")
                        codeBlock(JSON.pretty(nextStep.body))
                        Text("This call must be made from your backend with a server-side API key. The mobile app only collects the customer's grant.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding()
        }
    }

    private var approvedHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title)
                .foregroundColor(.green)
            VStack(alignment: .leading) {
                Text("Customer authorized").font(.headline)
                Text("Status: \(request.status)").font(.footnote).foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(Color.green.opacity(0.12))
        .cornerRadius(12)
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }

    private func keyValue(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(.footnote, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func codeBlock(_ text: String) -> some View {
        Text(text)
            .font(.system(.footnote, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(Color(uiColor: .secondarySystemBackground))
            .cornerRadius(6)
    }
}
