//
//  CashAppDeeplink.swift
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

/// Helpers for routing a customer-request `mobile_url` straight into the
/// installed Cash App (or sandbox Cash App) via custom URL schemes, with
/// a fallback to the original https URL when the scheme isn't registered.
enum CashAppDeeplink {

    /// Opens the given `mobile_url` in the most direct way possible:
    /// 1. If the URL is `https://sandbox.api.cash.app/...`, rewrites the
    ///    scheme to `cashsandbox://` to deeplink into the sandbox app.
    /// 2. If the URL is `https://api.cash.app/...`, rewrites the scheme to
    ///    `cashapp://` to deeplink into the production app.
    /// 3. Falls back to opening the original https URL (Universal Link or
    ///    web liaison) if the rewritten URL can't be opened.
    /// Calls `onFailure` if no path could open the URL.
    static func open(_ url: URL, onFailure: @escaping () -> Void) {
        let candidate = deeplink(from: url) ?? url
        UIApplication.shared.open(candidate, options: [:]) { success in
            if success { return }
            if candidate != url {
                UIApplication.shared.open(url, options: [:]) { fallbackOK in
                    if !fallbackOK { onFailure() }
                }
            } else {
                onFailure()
            }
        }
    }

    private static func deeplink(from url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "https",
              let host = components.host else {
            return nil
        }
        if host.contains("sandbox.api.cash.app") {
            components.scheme = "cashsandbox"
        } else if host.contains("api.cash.app") {
            components.scheme = "cashapp"
        } else {
            return nil
        }
        return components.url
    }
}
