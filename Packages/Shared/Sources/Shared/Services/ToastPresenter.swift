//
//  ToastPresenter.swift
//  Shared
//
//  Provides a simple toast presentation service that can be injected and
//  observed by SwiftUI views for lightweight notifications.
//

import Combine
import Foundation
import Observation
import SwiftUI

public enum ToastKind: Sendable, Equatable {
    case success
    case failure
    case neutral
}

public struct ToastAction: Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let accessibilityIdentifier: String?
    private let handler: @MainActor @Sendable () -> Void

    public init(
        title: String,
        accessibilityIdentifier: String? = nil,
        handler: @escaping @MainActor @Sendable () -> Void
    ) {
        id = UUID()
        self.title = title
        self.accessibilityIdentifier = accessibilityIdentifier
        self.handler = handler
    }

    @MainActor
    public func perform() {
        handler()
    }

    public static func == (lhs: ToastAction, rhs: ToastAction) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.accessibilityIdentifier == rhs.accessibilityIdentifier
    }
}

public struct ToastMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let kind: ToastKind
    public let action: ToastAction?

    public init(text: String, kind: ToastKind = .neutral, action: ToastAction? = nil) {
        id = UUID()
        self.text = text
        self.kind = kind
        self.action = action
    }
}

@MainActor
@Observable
public final class ToastPresenter {
    public private(set) var message: ToastMessage?

    private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(_ toast: ToastMessage, duration: Duration = .seconds(2)) {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            message = toast
        }

        dismissTask = Task { [toastID = toast.id] in
            do {
                try await Task.sleep(for: duration)
            } catch {
                return
            }

            await MainActor.run { [weak self] in
                guard let self, message?.id == toastID else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    self.message = nil
                }
                dismissTask = nil
            }
        }
    }

    public func show(
        text: String,
        kind: ToastKind = .neutral,
        action: ToastAction? = nil,
        duration: Duration? = nil
    ) {
        let effectiveDuration = duration ?? (action == nil ? .seconds(2) : .seconds(5))
        show(ToastMessage(text: text, kind: kind, action: action), duration: effectiveDuration)
    }

    public func performAction(for toastID: UUID) {
        guard let current = message, current.id == toastID, let action = current.action else { return }
        dismiss()
        action.perform()
    }

    public func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        withAnimation(.easeInOut(duration: 0.3)) {
            message = nil
        }
    }
}
