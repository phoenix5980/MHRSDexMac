import SwiftUI
import DexCore

struct SkillEffectsView: View {
    let effect: SkillEffect
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("各等级数值与效果", systemImage: "chart.bar.xaxis").font(DexStyle.heading)
            Text("按曙光版本整理，包含崛起本体技能。").font(DexStyle.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(effect.levels.indices, id: \.self) { index in
                    if index > 0 { Divider() }
                    HStack(alignment: .top, spacing: 20) {
                        Text("Lv.\(index + 1)").font(DexStyle.body.weight(.semibold))
                            .foregroundStyle(DexStyle.accent).frame(width: 52, alignment: .leading)
                        Text(effect.levels[index]).font(DexStyle.body).lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }.padding(18)
                }
            }.dexCard()
            ForEach(effect.notes, id: \.self) { Text($0).font(DexStyle.secondary).lineSpacing(4) }
            if !effect.caveats.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("资料说明", systemImage: "info.circle").font(DexStyle.secondary.weight(.semibold))
                    ForEach(effect.caveats, id: \.self) { Text($0).font(DexStyle.secondary).lineSpacing(4) }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 8) {
                Link(effect.referenceTitle, destination: effect.referenceURL)
                Link("交叉参考 · kuroyonhon 技能数据", destination: SkillEffect.supplementalURL)
            }.font(DexStyle.caption)
        }.textSelection(.enabled)
    }
}
