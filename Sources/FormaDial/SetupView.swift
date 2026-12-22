import SwiftUI
import DialKit

struct SetupView: View {
    let grant: () -> Void
    let finish: () -> Void
    let tryFile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Удерживайте файл в Finder").font(.system(size: 21, weight: .bold))
                    Text("FormaDial работает из строки меню").foregroundStyle(Color.muted)
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 13) {
                row("cursorarrow.click", "Удерживайте один из выделенных файлов \(DialPreferences(defaults: .standard).seconds) с.")
                row("circle.dotted", "Проведите к нужному формату и отпустите кнопку.")
                row("doc.on.doc", "Копии появятся рядом с оригиналами.")
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
            Text("Для жеста включите FormaDial в разделе «Конфиденциальность и безопасность» → «Универсальный доступ». Помощник определяет файл под указателем в Finder. Нажатия клавиш он не запрашивает.")
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Попробовать на файле…", action: tryFile).buttonStyle(.plain)
                    .foregroundStyle(Color.iris)
                Spacer()
                Button("Позже", action: finish).buttonStyle(ActionStyle())
                Button("Настроить доступ", action: grant).buttonStyle(ActionStyle(primary: true))
            }
        }
        .font(.system(size: 14))
        .padding(24).frame(width: 510).foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea()).preferredColorScheme(.light)
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 21).font(.system(size: 17)).foregroundStyle(Color.iris)
            Text(text)
        }
    }
}
