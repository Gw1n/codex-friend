import SwiftUI

struct PermissionCardData: Equatable {
    let id: UUID
    let project: String
    let title: String
    let detail: String
    let note: String?
    let more: Int
}

/// Карточка «можно?» с полной командой и кнопками. Работает и на чёрном острове, и в свободном режиме.
struct PermissionCard: View {
    let ask: PermissionCardData
    let dark: Bool
    let onAction: (PermissionAction) -> Void

    private var primary: Color { dark ? .white : .primary }
    private var secondary: Color { dark ? .white.opacity(0.55) : .secondary }
    private var codeBackground: Color { dark ? .white.opacity(0.1) : .black.opacity(0.06) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("\(ask.project) · \(ask.title)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(primary)
                Spacer(minLength: 0)
                if ask.more > 0 {
                    Text("ещё \(ask.more)")
                        .font(.system(size: 10))
                        .foregroundColor(secondary)
                }
            }
            if let note = ask.note, !note.isEmpty {
                Text(note)
                    .font(.system(size: 10))
                    .foregroundColor(secondary)
                    .lineLimit(1)
            }
            // команду показываем целиком, длинную можно прокрутить
            ScrollView(.vertical) {
                Text(ask.detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 58)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(codeBackground))

            HStack(spacing: 6) {
                CardButton(title: "Разрешить", color: Color(red: 0.30, green: 0.70, blue: 0.42)) { onAction(.allow) }
                CardButton(title: "Нет", color: Color(red: 0.80, green: 0.32, blue: 0.30)) { onAction(.deny) }
                Spacer(minLength: 0)
                Button { onAction(.handOff) } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 13))
                        .foregroundColor(secondary)
                }
                .buttonStyle(.plain)
                .help("Ответить в редакторе")
            }
        }
    }
}

struct CardButton: View {
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(color))
        }
        .buttonStyle(.plain)
    }
}
