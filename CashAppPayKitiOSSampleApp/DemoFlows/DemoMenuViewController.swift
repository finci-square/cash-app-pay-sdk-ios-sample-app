//
//  DemoMenuViewController.swift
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

import UIKit

final class DemoMenuViewController: UIViewController {

    private enum Demo: CaseIterable {
        case oneTimePayment
        case payouts
        case profileSharing

        var title: String {
            switch self {
            case .oneTimePayment: return "Coffee Shop Checkout"
            case .payouts: return "Gig App Earnings"
            case .profileSharing: return "Customer Profile Sharing (RMG)"
            }
        }

        var subtitle: String {
            switch self {
            case .oneTimePayment:
                return "ONE_TIME_PAYMENT — original PayKit SDK demo"
            case .payouts:
                return "ON_FILE_PAYOUT — partner pays out to a Cash App customer"
            case .profileSharing:
                return "CUSTOMER_PROFILE_SHARING + ON_FILE_PAYMENT — RMG flow"
            }
        }
    }

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Cash App Pay Demos"
        view.backgroundColor = Asset.Colors.background.color

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Asset.Colors.background.color
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
}

extension DemoMenuViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Demo.allCases.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let demo = Demo.allCases[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = UIListContentConfiguration.subtitleCell()
        config.text = demo.title
        config.secondaryText = demo.subtitle
        config.textProperties.font = .preferredFont(forTextStyle: .headline)
        config.secondaryTextProperties.font = .preferredFont(forTextStyle: .footnote)
        config.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = config
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Demo.allCases[indexPath.row] {
        case .oneTimePayment:
            navigationController?.pushViewController(
                ProductDetailsViewController(product: Product.Stubs.smallCoffee),
                animated: true
            )
        case .payouts:
            navigationController?.pushViewController(PayoutsDemoViewController(), animated: true)
        case .profileSharing:
            navigationController?.pushViewController(ProfileSharingDemoViewController(), animated: true)
        }
    }
}
