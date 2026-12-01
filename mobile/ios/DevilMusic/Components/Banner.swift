import SwiftUI

extension View {
    /// A short message that slides in at the top and goes away by itself ("Signed in to YouTube Music").
    func banner(text: String?, onDismiss: @escaping () -> Void) -> some View {
        overlay(alignment: .top) {
            if let text {
                Label(text, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .floatingSurface(cornerRadius: 22)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: text) {
                        try? await Task.sleep(nanoseconds: 2_800_000_000)
                        onDismiss()
                    }
                    .onTapGesture(perform: onDismiss)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: text)
    }
}
