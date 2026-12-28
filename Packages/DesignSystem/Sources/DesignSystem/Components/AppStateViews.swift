//
//  AppStateViews.swift
//  DesignSystem
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Shared
import Observation
import SwiftUI

public struct AppLoadingStateView: View {
    private let message: String?
    private let fillsSpace: Bool

    public init(message: String? = nil, fillsSpace: Bool = true) {
        self.message = message
        self.fillsSpace = fillsSpace
    }

    public var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(nil)
            if let message {
                Text(message)
                    .scaledFont(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .frame(maxHeight: fillsSpace ? .infinity : nil)
    }
}

public struct AppEmptyStateView: View {
    private let iconSystemName: String?
    private let title: String
    private let subtitle: String?
    private let fillsSpace: Bool

    public init(iconSystemName: String? = nil, title: String, subtitle: String? = nil, fillsSpace: Bool = true) {
        self.iconSystemName = iconSystemName
        self.title = title
        self.subtitle = subtitle
        self.fillsSpace = fillsSpace
    }

    public var body: some View {
        VStack(spacing: 12) {
            if let iconSystemName {
                Image(systemName: iconSystemName)
                    .scaledFont(.title2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }

            Text(title)
                .scaledFont(.headline)
                .multilineTextAlignment(.center)

            if let subtitle {
                Text(subtitle)
                    .scaledFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .frame(maxHeight: fillsSpace ? .infinity : nil)
    }
}

public struct ToastBanner: View {
    private let toast: ToastMessage
    private let onAction: (() -> Void)?

    public init(message: ToastMessage, onAction: (() -> Void)? = nil) {
        toast = message
        self.onAction = onAction
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let iconName {
                Image(systemName: iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .accessibilityHidden(true)
            }

            Text(toast.text)
                .scaledFont(.callout)
                .bold()
                .foregroundStyle(.primary)

            if let action = toast.action {
                Button {
                    onAction?()
                } label: {
                    Text(action.title)
                        .scaledFont(.callout)
                        .bold()
                        .foregroundStyle(AppColors.appTintColor)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(action.accessibilityIdentifier ?? AccessibilityIdentifier.Toast.action)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect()
        .accessibilityElement(children: toast.action == nil ? .combine : .contain)
        .accessibilityIdentifier(AccessibilityIdentifier.Toast.banner)
    }

    private var iconName: String? {
        switch toast.kind {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.circle.fill"
        case .neutral: nil
        }
    }

    private var iconColor: Color {
        switch toast.kind {
        case .success: AppColors.success
        case .failure: AppColors.danger
        case .neutral: .secondary
        }
    }
}

private struct ToastOverlayModifier: ViewModifier {
    private let isActive: Bool
    @Bindable private var presenter: ToastPresenter

    init(presenter: ToastPresenter, isActive: Bool) {
        _presenter = Bindable(wrappedValue: presenter)
        self.isActive = isActive
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isActive, let toast = presenter.message {
                    ToastBanner(message: toast) {
                        presenter.performAction(for: toast.id)
                    }
                    .padding(.horizontal)
                    .padding(.top, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(toast.action != nil)
                    .zIndex(1)
                }
            }
    }
}

public extension View {
    func toastOverlay(_ presenter: ToastPresenter, isActive: Bool = true) -> some View {
        modifier(ToastOverlayModifier(presenter: presenter, isActive: isActive))
    }
}
