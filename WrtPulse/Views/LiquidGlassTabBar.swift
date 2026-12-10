import SwiftUI
import UIKit

/// Tracks scroll direction cleanly across iOS 17+ ScrollViews to shrink/expand the Liquid Glass bar.
struct ScrollDirectionDetector: ViewModifier {
    let onScrollDown: () -> Void
    let onScrollUp: () -> Void
    @State private var lastDragY: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        let dy = value.translation.height
                        if dy < -18 {
                            onScrollDown()
                        } else if dy > 18 {
                            onScrollUp()
                        }
                    }
            )
    }
}

extension View {
    func trackLiquidBarShrink(isCompact: Binding<Bool>) -> some View {
        modifier(
            ScrollDirectionDetector(
                onScrollDown: {
                    if !isCompact.wrappedValue {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                            isCompact.wrappedValue = true
                        }
                    }
                },
                onScrollUp: {
                    if isCompact.wrappedValue {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                            isCompact.wrappedValue = false
                        }
                    }
                }
            )
        )
    }
}

/// Floating iOS 26 / Liquid Glass pill tab bar that shrinks cleanly when scrolling down.
struct LiquidGlassTabBar: View {
    @Binding var selectedTab: AppTab
    @Binding var isCompact: Bool
    @Namespace private var glassNamespace

    var body: some View {
        HStack(spacing: isCompact ? 2 : 4) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    let impact = UIImpactFeedbackGenerator(style: .light)
                    impact.impactOccurred()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                        selectedTab = tab
                        isCompact = false
                    }
                } label: {
                    VStack(spacing: isCompact ? 0 : 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: isCompact ? 15 : 18, weight: isSelected ? .semibold : .regular))
                        if !isCompact {
                            Text(tab.title)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .transition(.opacity.combined(with: .scale(scale: 0.8)))
                        }
                    }
                    .foregroundStyle(isSelected ? .blue : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, isCompact ? 7 : 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(.white.opacity(0.15))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [.white.opacity(0.45), .white.opacity(0.08)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            lineWidth: 0.8
                                        )
                                )
                                .matchedGeometryEffect(id: "liquidGlassPill", in: glassNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, isCompact ? 10 : 8)
        .padding(.vertical, isCompact ? 4 : 6)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.32), .white.opacity(0.06), .white.opacity(0.18)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.45), radius: isCompact ? 10 : 18, x: 0, y: isCompact ? 5 : 10)
        }
        .padding(.horizontal, isCompact ? 46 : 14)
        .padding(.bottom, isCompact ? 2 : 6)
        .opacity(isCompact ? 0.88 : 1.0)
    }
}
