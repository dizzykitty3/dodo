import SwiftUI

struct TaskSectionBar: View {
    let sections: [TaskSection]
    @Binding var selection: TaskSection.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 10) {
                        chip("All", id: nil)
                        ForEach(sections) { section in
                            chip(section.title, id: section.id)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onChange(of: selection) { _, value in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    proxy.scrollTo(value, anchor: .center)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ title: String, id: TaskSection.ID?) -> some View {
        let selected = selection == id
        let button = Button {
            selection = selected ? nil : id
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 2)
        }
        return Group {
            if selected {
                button.buttonStyle(.glassProminent)
            } else {
                button.buttonStyle(.glass)
            }
        }
        .controlSize(.regular)
        .buttonBorderShape(.capsule)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(id)
    }
}
