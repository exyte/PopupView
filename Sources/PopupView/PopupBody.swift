//
//  PopupView.swift
//  PopupView
//
//  Created by Alisa Mylnikova on 23/04/2020.
//  Copyright © 2020 Exyte. All rights reserved.
//

import SwiftUI

struct PopupBody<PopupContent: View>: View {

    // MARK: - Public Properties

    /// Trigger popup showing/hiding animations and...
    @Binding var shouldShowContent: Bool
    /// ... once hiding animation is finished remove popup from the memory using this flag
    @Binding var showContent: Bool

    // these are bindings to pass updates even through UIWindow
    @Binding var presenterContentRect: CGRect
    @Binding var sheetContentRect: CGRect

    @Binding var isDragging: Bool
    @Binding var timeToHide: Bool

    var params: Popup.BasePopupParameters

    var popupBodyBuilder: () -> PopupContent

    /// Call dismiss callback with dismiss source
    var dismissCallback: (Popup.DismissSource)->()

    // MARK: - Private Properties

    @StateObject private var keyboardHeightHelper = KeyboardHeightHelper()
    @StateObject private var dragToDismissManager = DragToDismissHelper()

    /// Variables used to control what is animated and what is not
    @State private var actualCurrentOffset = CGPoint.pointFarAwayFromScreen
    @State private var actualScale = 1.0
    @State private var actualOpacity = 1.0
    @State private var hasBeenInitiallyPositioned = false
    /// Cached copy of the device's safe area, refreshed only from safe callback contexts
    /// (task/orientation change) — never read live from UIKit during body construction,
    /// which causes a SwiftUI AttributeGraph cycle (and the popup silently never rendering at all).
    @State private var safeAreaInsets = EdgeInsets()
#if os(iOS)
    @State private var isLandscape: Bool = UIDevice.current.orientation.isLandscape
#endif

    // MARK: - Convenience getters

    var typeParams: Popup.PopupTypeParameters? { params as? Popup.PopupTypeParameters }
    var scrollParams: Popup.ScrollPopupParameters? { params as? Popup.ScrollPopupParameters }

    var isScrollPopup: Bool { scrollParams != nil }

    var type: Popup.PopupType {
        typeParams?.type ?? .default
    }

    var position: Popup.Position {
        if let scrollParams { return scrollParams.position.toPopupPosition() }
        return typeParams?.position ?? type.defaultPosition
    }

    var useSafeAreaInset: Bool { type.useSafeAreaInset }
    var verticalPadding: CGFloat { type.verticalPadding }
    var horizontalPadding: CGFloat { type.horizontalPadding }

    // MARK: - Position calculations

    private var presenterRect: CGRect {
#if os(iOS)
        params.displayMode == .overlay ? presenterContentRect : ScreenUtils.bounds
#else
        // on non-iOS platforms the popup is always rendered in a ZStack within the presenter
        presenterContentRect
#endif
    }

    /// The offset when the popup is displayed
    private var displayedOffsetY: CGFloat {
        if position.isTop {
            return presenterRect.minY - sheetContentRect.minY
            + verticalPadding
            + (useSafeAreaInset ? safeAreaInsets.top : 0)
        }
        if position.isVerticalCenter {
            return 0
        }
        if position.isBottom {
            return presenterRect.maxY - sheetContentRect.maxY
            - verticalPadding
            - (useSafeAreaInset ? safeAreaInsets.bottom : 0)
            - (params.useKeyboardSafeArea ? keyboardHeightHelper.keyboardHeight : 0)
        }

        return 0
    }

    /// The offset when the popup is displayed
    private var displayedOffsetX: CGFloat {
        if position.isLeading {
            return presenterRect.minX - sheetContentRect.minX
            + horizontalPadding
            + (useSafeAreaInset ? safeAreaInsets.leading : 0)
        }
        if position.isHorizontalCenter {
            return 0
        }
        if position.isTrailing {
            return presenterRect.maxX - sheetContentRect.maxX
            - horizontalPadding
            - (useSafeAreaInset ? safeAreaInsets.trailing : 0)
        }

        return 0
    }

    /// The offset when the popup is hidden
    private var hiddenOffset: CGPoint {
        if sheetContentRect.isEmpty {
            return CGPoint.pointFarAwayFromScreen
        }

        // appearing animation
        if shouldShowContent {
            return hiddenOffset(calculatedAppearFrom)
        }
        // hiding animation
        return hiddenOffset(calculatedDisappearTo)
    }

    func hiddenOffset(_ appearAnimation: Popup.AppearAnimation) -> CGPoint {
        switch appearAnimation {
        case .topSlide:
            return CGPoint(x: displayedOffsetX, y: presenterRect.minY - sheetContentRect.maxY)
        case .bottomSlide:
            return CGPoint(x: displayedOffsetX, y: presenterRect.maxY - sheetContentRect.minY)
        case .leftSlide:
            return CGPoint(x: presenterRect.minX - sheetContentRect.maxX, y: displayedOffsetY)
        case .rightSlide:
            return CGPoint(x: presenterRect.maxX - sheetContentRect.minX, y: displayedOffsetY)
        case .centerScale, .fade, .none:
            return CGPoint(x: displayedOffsetX, y: displayedOffsetY)
        }
    }

    /// Passes the desired position to actualCurrentOffset allowing to animate selectively
    private var targetCurrentOffset: CGPoint {
        shouldShowContent ? CGPoint(x: displayedOffsetX, y: displayedOffsetY) : hiddenOffset
    }

    // MARK: - Scale calculations

    /// The scale when the popup is displayed
    private var displayedScale: CGFloat {
        1
    }

    /// The scale when the popup is hidden
    private var hiddenScale: CGFloat {
        if shouldShowContent, calculatedAppearFrom == .centerScale {
            return 0
        }
        else if !shouldShowContent, calculatedDisappearTo == .centerScale {
            return 0
        }
        return 1
    }

    /// Passes the desired scale to actualScale allowing to animate selectively
    private var targetScale: CGFloat {
        shouldShowContent ? displayedScale : hiddenScale
    }

    // MARK: - Opacity calculations

    /// The opacity when the popup is hidden
    private var hiddenOpacity: CGFloat {
        let animation = shouldShowContent ? calculatedAppearFrom : calculatedDisappearTo
        return animation == .fade ? 0 : 1
    }

    // MARK: - Appear position direction calculations

    private var calculatedAppearFrom: Popup.AppearAnimation {
        let from: Popup.AppearAnimation
        if let appearFrom = typeParams?.appearFrom {
            from = appearFrom
        } else if position.isLeading {
            from = .leftSlide
        } else if position.isTrailing {
            from = .rightSlide
        } else if position == .top {
            from = .topSlide
        } else {
            from = .bottomSlide
        }
        return from
    }

    private var calculatedDisappearTo: Popup.AppearAnimation {
        let to: Popup.AppearAnimation
        if let disappearTo = typeParams?.disappearTo {
            to = disappearTo
        } else if let appearFrom = typeParams?.appearFrom {
            to = appearFrom
        } else if position.isLeading {
            to = .leftSlide
        } else if position.isTrailing {
            to = .rightSlide
        } else if position == .top {
            to = .topSlide
        } else {
            to = .bottomSlide
        }
        return to
    }

    // MARK: - Content Builders

    var body: some View {
        bodyWithGestures()
            .background {
#if os(iOS)
                if params.displayMode == .window {
                    PopupHitRegion() // apply here, because offset doesn't actually change popup's position, effectively breaking expected behaviour
                }
#endif
            }
            .scaleEffect(actualScale)
            .opacity(actualOpacity)
            .offset(x: actualCurrentOffset.x, y: actualCurrentOffset.y)

            .onChange(of: shouldShowContent) {
                // perform initial off screen positioning without animation
                if !hasBeenInitiallyPositioned {
                    actualCurrentOffset = hiddenOffset
                    actualScale = hiddenScale
                    actualOpacity = hiddenOpacity
                    hasBeenInitiallyPositioned = true
                }

                changeParamsWithAnimation(shouldShowContent)
            }

            .onChange(of: showContent) {
                // Keep the drag offset during the closing animation to avoid a
                // visible bounce, then clear it after the popup is unloaded.
                if !showContent {
                    dragToDismissManager.resetDragTranslation()
                }
            }

            .onChange(of: keyboardHeightHelper.keyboardHeight) {
                if shouldShowContent {
                    changeParamsWithAnimation(true)
                }
            }

            .onChange(of: sheetContentRect.size) {
                if shouldShowContent, !sheetContentRect.isEmpty {
                    actualCurrentOffset = targetCurrentOffset
                }
            }

            .task {
                refreshSafeAreaInsets()
                let actualCurrentOffset = $actualCurrentOffset
                let dismissCallback = dismissCallback
                dragToDismissManager.configure(
                    sheetContentRect: $sheetContentRect,
                    isDragging: $isDragging,
                    timeToHide: $timeToHide,
                    params: params,
                    appearFrom: calculatedAppearFrom,
                    shouldDismiss: { [weak dragToDismissManager] in
                        guard let dragToDismissManager else { return }
                        let translation = dragToDismissManager.dragTranslation
                        actualCurrentOffset.wrappedValue.x += translation.width
                        actualCurrentOffset.wrappedValue.y += translation.height
                        dragToDismissManager.resetDragTranslation()
                        dismissCallback(.drag)
                    }
                )
            }

#if os(iOS)
            .onOrientationChange(isLandscape: $isLandscape) {
                refreshSafeAreaInsets()
                actualCurrentOffset = targetCurrentOffset
            }
#endif
    }

    private func refreshSafeAreaInsets() {
        let insets = ScreenUtils.safeAreaInsets
        safeAreaInsets = EdgeInsets(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right)
    }

    func changeParamsWithAnimation(_ isDisplayAnimation: Bool) {
        withAnimation(params.animation) {
            self.actualCurrentOffset = isDisplayAnimation ? CGPointMake(displayedOffsetX, displayedOffsetY) : hiddenOffset
            self.actualScale = isDisplayAnimation ? displayedScale : hiddenScale
            self.actualOpacity = isDisplayAnimation ? 1 : hiddenOpacity
        }
    }

    /// Bakes a live drag offset into `actualCurrentOffset` so a subsequent hide animation
    /// covers only the remaining distance instead of restarting from the displayed position
    /// on top of the still-applied drag offset.
    private func consolidateDragOffset(_ translation: CGSize) {
        actualCurrentOffset.x += translation.width
        actualCurrentOffset.y += translation.height
    }

    /// This is the builder for the sheet content
    @ViewBuilder
    func bodyWithGestures() -> some View {
        if showContent, presenterContentRect != .zero {
            popupBodyBuilder()
                .environment(\.popupSafeAreaInsets, safeAreaInsets)
                // Padding both sides re-centers the content within the safe rect instead of the raw one.
                .applyIf(useSafeAreaInset && position.isHorizontalCenter) { view in
                    view.padding(.leading, safeAreaInsets.leading)
                        .padding(.trailing, safeAreaInsets.trailing)
                }
                .applyIf(useSafeAreaInset && position.isVerticalCenter) { view in
                    view.padding(.top, safeAreaInsets.top)
                        .padding(.bottom, safeAreaInsets.bottom)
                }
#if os(iOS)
                .applyIfNotNil(scrollParams) { view, params in
                    view.modifier(ScrollPopupModifier(
                        dragToDismissManager: dragToDismissManager,
                        sheetContentRect: $sheetContentRect,
                        scrollParams: params,
                        shouldDismiss: { dragOffset in
                            consolidateDragOffset(CGSize(width: 0, height: dragOffset))
                            dismissCallback(.drag)
                        }
                    ))
                }
#endif
                // scroll popup will attach this gesture on its own
                .applyIfNotTV(if: params.dragToDismiss && !isScrollPopup) { view in
                    view.simultaneousGesture(dragToDismissManager.dragGesture)
                        .offset(dragToDismissManager.dragTranslation)
                }
                .addTapIfNotTV(if: params.closeOnTap) {
                    if params.dismissEnabled.wrappedValue {
                        dismissCallback(.tapInside)
                    }
                }
        }
    }
}
