import SwiftUI

struct DialogAction {
    let title: String
    var variant = ButtonVariant.outline
    var isDisabled = false
    let perform: () -> Void
}

/// The contents of a dialog: a title, fields, and a footer with actions. The last action is the main one.
struct ThemeDialog<Content: View>: View {
    let title: String
    let message: String
    let actions: [DialogAction]
    let close: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.isCompactLayout) private var isCompact
    @Environment(\.isMenuOpen) private var isMenuOpen
    /// The fields scroll only when the window is too low for them, such as above a keyboard.
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .textStyle(.title, .semibold)
                    .foregroundStyle(ThemeColor.foreground)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .textStyle(.small)
                    .foregroundStyle(ThemeColor.mutedForeground)
            }
            // Long text wraps instead of being cut off.
            .fixedSize(horizontal: false, vertical: true)
            .padding([.horizontal, .top], 24)
            .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight)
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            Button("Close", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(CloseButtonStyle())
                .accessibilityLabel("Close")
                .keyboardShortcut(isMenuOpen ? nil : .cancelAction)
                .padding(8)
        }
    }

    private var footer: some View {
        // Side by side with the main action last, or stacked with it first.
        let layout = isCompact ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        let ordered = isCompact ? Array(actions.indices.reversed()) : Array(actions.indices)
        return layout {
            ForEach(ordered, id: \.self) { index in
                Button(actions[index].title, action: actions[index].perform)
                    .buttonStyle(.theme(actions[index].variant, fillsWidth: isCompact))
                    .keyboardShortcut(index == actions.indices.last && !isMenuOpen ? .defaultAction : nil)
                    .disabled(actions[index].isDisabled)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(ThemeColor.muted.opacity(0.72))
        .overlay(alignment: .top) { Rectangle().fill(ThemeColor.border).frame(height: 1) }
    }
}

private struct CloseButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) { Icon(.close) }
            .buttonStyle(.theme(.ghost, size: .icon))
    }
}

extension View {
    /// Shows a dialog over the nearest `dialogHost()` while `isPresented` is true.
    func themeDialog(isPresented: Bool, @ViewBuilder content: @escaping () -> some View) -> some View {
        preference(key: OpenDialogKey.self, value: isPresented ? OpenDialog(content: { AnyView(content()) }) : nil)
    }

    /// Draws the dialogs opened inside this view on top of it. Apply it to a view that fills the window.
    func dialogHost() -> some View {
        modifier(DialogHost())
    }
}

private struct OpenDialog {
    let content: () -> AnyView
}

private struct OpenDialogKey: PreferenceKey {
    static var defaultValue: OpenDialog? { nil }
    static func reduce(value: inout OpenDialog?, nextValue: () -> OpenDialog?) {
        value = value ?? nextValue()
    }
}

private struct DialogHost: ViewModifier {
    @State private var isOpen = false

    func body(content: Content) -> some View {
        content
            .disabled(isOpen)
            .accessibilityHidden(isOpen)
            .compositingGroup()
            .blur(radius: isOpen ? 4 : 0)
            // Fills the window's edges, which the blur makes translucent.
            .background { Rectangle().fill(ThemeColor.background).ignoresSafeArea() }
            .overlayPreferenceValue(OpenDialogKey.self) { dialog in
                DialogOverlay(dialog: dialog)
                    .onChange(of: dialog != nil, initial: true) { _, isPresented in isOpen = isPresented }
            }
    }
}

private struct DialogOverlay: View {
    let dialog: OpenDialog?
    @Environment(\.isCompactLayout) private var isCompact
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: isCompact ? .bottom : .center) {
            if let dialog {
                Rectangle().fill(ThemeColor.dialogBackdrop)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
                    .transition(.opacity)
                dialog.content()
                    .frame(maxWidth: isCompact ? .infinity : Metrics.dialogMaxWidth)
                    .dialogSurface(cornerRadius: isCompact ? 0 : Radius.doubleExtraLarge)
                    .padding(isCompact ? 0 : 16)
                    #if os(macOS)
                    // Keeps a dialog in a low window clear of the window buttons.
                    .padding(.top, isCompact ? Metrics.topBarHeight : 0)
                    #endif
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .transition(.opacity.combined(with: .scale(reduceMotion ? 1 : 0.98)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCompact ? .bottom : .center)
        .menuHost()
        .animation(.easeOut(duration: 0.15), value: dialog != nil)
    }
}
