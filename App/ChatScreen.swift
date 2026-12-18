import SwiftUI
import SwiftData

struct ChatScreen: View {
    @Bindable var model: ChatModel
    @State private var showingHistory = false
    @FocusState private var composing: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let chat = model.selected {
                    Transcript(chat: chat, retry: model.retry)
                        .id(chat.id)
                } else {
                    WelcomeView { prompt in
                        model.draft = prompt
                        composing = true
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .navigationTitle(model.selected?.title ?? "Элена")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("История", systemImage: "clock.arrow.circlepath") {
                        composing = false
                        showingHistory = true
                    }
                    .accessibilityIdentifier("history")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Новый чат", systemImage: "square.and.pencil") {
                        model.select(nil)
                        model.draft = ""
                        composing = true
                    }
                    .accessibilityIdentifier("new")
                }
            }
            .sheet(isPresented: $showingHistory) {
                HistorySheet(model: model)
            }
            .alert("Не удалось сохранить историю", isPresented: $model.storageProblem) {
                Button("Повторить", action: model.save)
                Button("Закрыть", role: .cancel) {}
            } message: {
                Text("Проверьте свободное место на устройстве.")
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField("Спросите Элену", text: $model.draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($composing)
                .accessibilityIdentifier("input")
                .padding(.vertical, 11)
                .padding(.leading, 13)
            if model.active != nil {
                Button(action: model.stop) {
                    Label("Стоп", systemImage: "stop.fill")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 13)
                        .frame(minHeight: 40)
                        .background(Color.primary, in: Capsule())
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }
                .accessibilityIdentifier("stop")
            } else {
                let empty = model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    composing = false
                    model.send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.title3.bold())
                        .frame(width: 40, height: 40)
                        .background(empty ? Color.secondary.opacity(0.45) : .indigo, in: Circle())
                        .foregroundStyle(.white)
                }
                .disabled(empty)
                .accessibilityLabel("Отправить")
                .accessibilityIdentifier("send")
            }
        }
        .padding(6)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(.secondary.opacity(0.18), lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct HistorySheet: View {
    let model: ChatModel
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Conversation.updated, order: .reverse) private var chats: [Conversation]

    var body: some View {
        NavigationStack {
            List(chats) { chat in
                Button {
                    model.select(chat)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(chat.title).lineLimit(2).foregroundStyle(.primary)
                            Text(chat.updated, format: .dateTime.day().month().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if chat.id == model.selected?.id {
                            Image(systemName: "checkmark").foregroundStyle(.indigo)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if chats.isEmpty {
                    ContentUnavailableView("Здесь будут ваши чаты", systemImage: "bubble.left.and.bubble.right",
                                           description: Text("Отправьте первое сообщение."))
                }
            }
            .navigationTitle("История")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
