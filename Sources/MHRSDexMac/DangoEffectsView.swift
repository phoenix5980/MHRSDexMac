import SwiftUI
import DexCore

struct DangoEffectsView: View {
    let effect: DangoEffect

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("各等级效果", systemImage: "chart.bar.xaxis").font(DexStyle.heading)
            Text(DangoEffects.levelGuide)
                .font(DexStyle.secondary).foregroundStyle(.secondary).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                comparisonTable.frame(minWidth: 640)
                levelCards
            }
            if !effect.notes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(effect.notes, id: \.self) { Text($0) }
                }.font(DexStyle.secondary).lineSpacing(4)
            }
            if !effect.caveats.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("资料说明", systemImage: "info.circle").font(DexStyle.secondary.weight(.semibold))
                    ForEach(effect.caveats, id: \.self) { Text($0).font(DexStyle.secondary).lineSpacing(4) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16).background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("等级效果来源").font(DexStyle.caption).foregroundStyle(.secondary)
                ForEach(effect.sources, id: \.self) { source in
                    Link(destination: source.url) {
                        Label(source.title, systemImage: "arrow.up.right.square")
                    }.font(DexStyle.secondary)
                }
            }
        }.textSelection(.enabled)
    }

    private var comparisonTable: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
            GridRow {
                Text("效果").foregroundStyle(.secondary).frame(width: 136, alignment: .leading)
                ForEach(1...4, id: \.self) { level in
                    Text("Lv.\(level)").foregroundStyle(DexStyle.accent)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }.font(DexStyle.secondary.weight(.semibold)).padding(.vertical, 16)
            ForEach(effect.metrics.indices, id: \.self) { index in
                Divider().gridCellColumns(5)
                GridRow(alignment: .center) {
                    Text(effect.metrics[index].label)
                        .font(DexStyle.secondary).frame(width: 136, alignment: .leading)
                    ForEach(0..<4, id: \.self) { level in
                        Text(effect.metrics[index].values[level])
                            .font(DexStyle.body.weight(.medium)).monospacedDigit()
                            .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    }
                }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 15)
            }
        }.padding(.horizontal, 18).dexCard()
    }

    // Keep full-size text on narrower detail panes instead of compressing five columns.
    private var levelCards: some View {
        VStack(spacing: 14) {
            ForEach(0..<4, id: \.self) { level in
                VStack(alignment: .leading, spacing: 14) {
                    Text("Lv.\(level + 1)").font(DexStyle.heading).foregroundStyle(DexStyle.accent)
                    ForEach(effect.metrics.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 24) {
                            Text(effect.metrics[index].label).font(DexStyle.secondary).foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Text(effect.metrics[index].values[level])
                                .font(DexStyle.body.weight(.medium)).monospacedDigit().multilineTextAlignment(.trailing)
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading).dexCard()
            }
        }
    }
}
