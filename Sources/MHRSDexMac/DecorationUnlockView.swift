import SwiftUI
import DexCore

struct DecorationUnlockView: View {
    @EnvironmentObject var model: AppModel
    let unlock: DecorationUnlock

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("解锁条件", systemImage: "lock.open").font(DexStyle.heading)
            Text("满足以下条件后，可在加工店制作。所需材料与数量见下方。")
                .font(DexStyle.secondary).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(unlock.requirements.indices, id: \.self) { index in
                let requirement = unlock.requirements[index]
                VStack(alignment: .leading, spacing: 9) {
                    Text(requirement.kind.title).font(DexStyle.caption.weight(.semibold)).foregroundStyle(DexStyle.accent)
                    Text(requirement.text).font(DexStyle.body).textSelection(.enabled)
                    if let target = requirement.target, let entry = model.catalog?.entry(target) {
                        Button { model.navigate(target) } label: {
                            HStack(spacing: 8) {
                                Text(entry.name).font(DexStyle.body.weight(.semibold))
                                Image(systemName: "arrow.up.right").font(DexStyle.caption)
                            }.multilineTextAlignment(.leading)
                        }.buttonStyle(.plain).foregroundStyle(DexStyle.accent)
                            .help("查看" + entry.name)
                    }
                    if let note = requirement.note {
                        Text(note).font(DexStyle.secondary).foregroundStyle(.secondary).lineSpacing(4)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if index < unlock.requirements.count - 1 { Divider() }
            }
            if !unlock.notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(unlock.notes, id: \.self) { note in Text(note).lineSpacing(4) }
                }.font(DexStyle.secondary).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                ForEach(unlock.sources.indices, id: \.self) { index in
                    Link(unlock.sources[index].title, destination: unlock.sources[index].url)
                }
            }.font(DexStyle.caption)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).dexCard()
    }
}
