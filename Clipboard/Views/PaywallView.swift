//
//  PaywallView.swift
//  Clipboard
//
//  SwiftUI paywall view replacing PaywallViewController
//

import SwiftUI
import StoreKit
import AppKit

@available(macOS 12.0, *)
struct PaywallView: View {
    @State private var isProcessing = false
    @State private var priceText = "Loading..."
    @State private var errorMessage: String?

    private let features: [(icon: String, text: String)] = [
        ("checkmark.circle.fill", "Unlimited clipboard history"),
        ("checkmark.circle.fill", "Pin important items"),
        ("checkmark.circle.fill", "Smart search"),
        ("checkmark.circle.fill", "Support for images, files, and rich text"),
        ("checkmark.circle.fill", "Lightning-fast access with shortcuts"),
        ("checkmark.circle.fill", "One-time payment, yours forever")
    ]

    private var purchaseButtonTitle: String {
        priceText == "Loading..." ? "Purchase" : "Purchase for \(priceText)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // App icon or SF Symbol
                Group {
                    if let appIcon = NSImage(named: "AppIcon") {
                        Image(nsImage: appIcon)
                            .resizable()
                    } else {
                        Image(systemName: "clipboard.fill")
                            .font(.system(size: 64))
                            .foregroundColor(.accentColor)
                    }
                }
                .frame(width: 80, height: 80)
                .padding(.top, 40)

                Text("Unlock ClipShelf")
                    .font(.system(size: 32, weight: .bold))
                    .padding(.top, 24)

                Text("Your 7-day trial has ended")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)

                // Features list
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(0..<features.count, id: \.self) { index in
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: features[index].icon)
                                .font(.system(size: 22))
                                .foregroundColor(.accentColor)
                            Text(features[index].text)
                                .font(.system(size: 15, weight: .medium))
                        }
                    }
                }
                .frame(maxWidth: 400)
                .padding(.top, 40)

                // Price
                Text(priceText)
                    .font(.system(size: 24, weight: .semibold))
                    .padding(.top, 40)

                // Purchase button
                Button {
                    purchaseTapped()
                } label: {
                    Text(purchaseButtonTitle)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(width: 200)
                .disabled(isProcessing)
                .opacity(isProcessing ? 0.6 : 1)
                .padding(.top, 16)
                .overlay {
                    if isProcessing {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }

                // Restore button
                Button("Restore Purchases") {
                    restoreTapped()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(isProcessing)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
        }
        .frame(width: 500, height: 700)
        .task {
            await loadProducts()
        }
        .onReceive(NotificationCenter.default.publisher(for: .purchaseCompleted)) { _ in
            handlePurchaseSuccess()
        }
        .alert("Error", isPresented: .init(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func loadProducts() async {
        do {
            _ = try await StoreManager.shared.fetchProducts()
            await MainActor.run {
                priceText = StoreManager.shared.getFormattedPrice() ?? "€6.00"
            }
        } catch {
            await MainActor.run {
                errorMessage = "Failed to load price: \(error.localizedDescription)"
            }
        }
    }

    private func purchaseTapped() {
        guard !isProcessing else { return }
        isProcessing = true

        Task { @MainActor in
            do {
                _ = try await StoreManager.shared.purchaseLifetime()
                handlePurchaseSuccess()
            } catch let error as StoreError where error == .purchaseCancelled {
                // Silently handle cancellation
            } catch {
                errorMessage = "Purchase failed: \(error.localizedDescription)"
            }
            isProcessing = false
        }
    }

    private func restoreTapped() {
        guard !isProcessing else { return }
        isProcessing = true

        Task { @MainActor in
            do {
                let restored = try await StoreManager.shared.restorePurchases()
                if restored {
                    handlePurchaseSuccess()
                } else {
                    errorMessage = "No purchases found to restore"
                }
            } catch {
                errorMessage = "Restore failed: \(error.localizedDescription)"
            }
            isProcessing = false
        }
    }

    private func handlePurchaseSuccess() {
        TrialManager.shared.markAsPurchased()
        NSApp.keyWindow?.close()

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            let alert = NSAlert()
            alert.messageText = "Welcome to ClipShelf!"
            alert.informativeText = "Thank you for your purchase. Enjoy unlimited clipboard management."
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Start Using")
            alert.runModal()
        }
    }
}
