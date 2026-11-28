import SwiftUI

// MARK: - Cards & sections

/// A white rounded card with the soft brand shadow.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GH.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 12, y: 5)
    }
}

/// A titled group of rows inside a card.
struct Section_<Content: View>: View {
    var header: String?
    var footer: String? = nil
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header {
                HStack {
                    Text(header).font(.ghSmall).foregroundStyle(GH.secondary)
                    Spacer()
                    trailing
                }
                .padding(.horizontal, 6)
            }
            Card { VStack(spacing: 0) { content } }
            if let footer {
                Text(footer).font(.ghSmall).foregroundStyle(GH.tertiary).padding(.horizontal, 6)
            }
        }
    }
}

/// A row with optional leading view, title, subtitle, value and chevron.
struct Tile<Leading: View, Trailing: View>: View {
    var title: String
    var subtitle: String? = nil
    var value: String? = nil
    var valueColor: Color = GH.label
    var showChevron = true
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ghHeadline).foregroundStyle(GH.label).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.ghSub).foregroundStyle(GH.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            if let value { Text(value).font(.ghMoney).foregroundStyle(valueColor) }
            trailing
            if showChevron {
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(GH.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

extension Tile where Leading == EmptyView, Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, value: String? = nil, valueColor: Color = GH.label, showChevron: Bool = true) {
        self.init(title: title, subtitle: subtitle, value: value, valueColor: valueColor, showChevron: showChevron,
                  leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension Tile where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, value: String? = nil, valueColor: Color = GH.label, showChevron: Bool = true,
         @ViewBuilder leading: () -> Leading) {
        self.init(title: title, subtitle: subtitle, value: value, valueColor: valueColor, showChevron: showChevron,
                  leading: leading, trailing: { EmptyView() })
    }
}

/// Thin separator between rows inside a card.
struct RowDivider: View {
    var inset: CGFloat = 14
    var body: some View { Rectangle().fill(GH.separator).frame(height: 0.5).padding(.leading, inset) }
}

/// Rows separated by dividers.
struct Rows<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let data: Data
    @ViewBuilder var row: (Data.Element) -> Row
    var body: some View {
        ForEach(Array(data.enumerated()), id: \.element.id) { i, e in
            if i > 0 { RowDivider() }
            row(e)
        }
    }
}

// MARK: - Small pieces

struct Avatar: View {
    let name: String
    var size: CGFloat = 36
    var body: some View {
        let initial = name.trimmingCharacters(in: .whitespaces).first.map(String.init) ?? "؟"
        Circle().fill(GH.avatar(for: name))
            .frame(width: size, height: size)
            .overlay(Text(initial).font(Font_.plex(size * 0.42, .semibold)).foregroundStyle(.white))
    }
}

struct IconBox: View {
    let icon: String
    var color: Color = GH.burgundy
    var size: CGFloat = 34
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(color.opacity(0.13))
            .frame(width: size, height: size)
            .overlay(Image(systemName: icon).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(color))
    }
}

struct Badge: View {
    let text: String
    var color: Color = GH.burgundy
    init(_ text: String, color: Color = GH.burgundy) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.ghSmall).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct StatusBadge: View {
    let status: ItemStatus
    var body: some View { Badge(status.label, color: status.color) }
}

struct Chip: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label).font(.ghSub.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(selected ? Color.white : GH.label)
                .background(selected ? GH.burgundy : GH.card, in: Capsule())
                .overlay(Capsule().stroke(selected ? .clear : GH.border, lineWidth: 0.7))
        }
        .buttonStyle(.plain)
    }
}

struct StatCard: View {
    let icon: String
    var color: Color = GH.burgundy
    let label: String
    let value: String
    var hero = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(hero ? GH.goldLight : color)
                Text(label).font(.ghSmall).foregroundStyle(hero ? .white.opacity(0.8) : GH.secondary).lineLimit(1)
            }
            Text(value).font(Font_.plex(19, .bold).monospacedDigit())
                .foregroundStyle(hero ? .white : GH.label)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hero ? AnyShapeStyle(GH.burgundyDeep) : AnyShapeStyle(GH.card),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 12, y: 5)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    var message: String? = nil
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 38, weight: .light)).foregroundStyle(GH.tertiary)
            Text(title).font(.ghHeadline).foregroundStyle(GH.label)
            if let message { Text(message).font(.ghSub).foregroundStyle(GH.secondary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var busy = false
    var color: Color = GH.burgundy
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                else if let icon { Image(systemName: icon) }
                Text(title).font(.ghHeadline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background(color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

/// A private photo from the server (signed link fetched on demand).
struct Thumb: View {
    let path: String
    var size: CGFloat = 44
    @State private var url: URL?
    var body: some View {
        AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { GH.imageBg }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .task(id: path) { url = try? await URL(string: Store.shared.photoUrl(path)) }
    }
}

// MARK: - Page background

extension View {
    /// The warm cream page background used on every screen.
    func ghPage() -> some View {
        self.background(GH.bg.ignoresSafeArea())
            .scrollContentBackground(.hidden)
    }

    /// Runs an async action and shows its error in an alert.
    func errorAlert(_ error: Binding<String?>) -> some View {
        alert("تنبيه", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("حسناً", role: .cancel) {}
        } message: { Text(error.wrappedValue ?? "") }
    }
}

/// Opens a URL (WhatsApp, phone, links).
@MainActor func openURL(_ s: String) {
    if let u = URL(string: s) { UIApplication.shared.open(u) }
}

/// wa.me link for a phone with optional prefilled text.
func whatsappURL(_ phone: String?, text: String? = nil) -> String? {
    guard let p = Fmt.waPhone(phone) else { return nil }
    var s = "https://wa.me/\(p)"
    if let text, let e = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) { s += "?text=\(e)" }
    return s
}
