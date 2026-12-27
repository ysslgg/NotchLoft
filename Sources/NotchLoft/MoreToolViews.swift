import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Batterie et système

enum SystemMetric: String, CaseIterable, Identifiable {
    case battery, cpu, memory, pressure, disk
    var id: String { rawValue }
    var title: String {
        switch self {
        case .battery: tr("Battery")
        case .cpu: tr("CPU")
        case .memory: tr("Memory")
        case .pressure: tr("Memory pressure")
        case .disk: tr("Disk")
        }
    }
}

struct SystemPage: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var ui: NotchUIState
    @ObservedObject private var settings = Settings.shared
    let accent: Color
    @Environment(\.theme) private var theme

    /// L'info en grand ; la batterie est écartée sur un Mac sans batterie.
    private var hero: SystemMetric {
        let m = SystemMetric(rawValue: settings.systemHero) ?? .battery
        return m == .battery && !monitor.battery.hasBattery ? .cpu : m
    }

    private var others: [SystemMetric] {
        SystemMetric.allCases.filter { $0 != hero && ($0 != .battery || monitor.battery.hasBattery) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .system, subtitle: monitor.thermal == "" ? nil : tr("Thermal pressure: %@", monitor.thermal),
                       actions: {
                IconMenu {
                    Button(tr("Open Activity Monitor")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                    }
                    if monitor.battery.hasBattery {
                        Button(tr("Battery settings")) {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                                NSWorkspace.shared.open(u)
                            }
                        }
                    }
                }
            }, extra: {
                // Choix de l'info affichée en grand : un symbole par mesure, celle en grand prend la couleur d'accent.
                MetricPicker(metrics: SystemMetric.allCases.filter { $0 != .battery || monitor.battery.hasBattery },
                             selected: hero, symbol: symbol) { show($0) }
            })
            heroView
                .id(hero)
                .transition(.notchPage(theme.motion))
                .frame(height: 56)
                .padding(.horizontal, ToolStyle.inset)
                .padding(.top, 14)
                .notchAppear(2)
            HStack(spacing: 8) {
                ForEach(others) { m in
                    MetricTile(title: m.title, symbol: symbol(m), value: m == .pressure ? pressureName : percent(fraction(m)),
                               detail: detail(m)) { show(m) } graph: {
                        if let h = history(m) {
                            Sparkline(values: h, color: color(m), lineWidth: 1.3)
                        } else {
                            GeometryReader { g in capacity(fraction(m), color(m), width: g.size.width, height: 4) }
                                .frame(height: 4).frame(maxHeight: .infinity)
                        }
                    }
                }
            }
            // Toute la rangée fond d'un coup : les tuiles qui restent ne se croisent pas en changeant de place.
            .id(hero)
            .transition(.notchPage(theme.motion))
            .padding(.horizontal, ToolStyle.inset)
            .padding(.top, 14)
            .notchAppear(3)
            Spacer(minLength: 0)
        }
        .animation(theme.motion.pageIn, value: hero)
        .onChange(of: hero) { _, h in monitor.trackHistory = (h == .cpu) }
        .onAppear {
            // La première mesure se pose sans s'animer : sinon les anciennes valeurs se mêlent aux nouvelles pendant le fondu.
            var still = Transaction(); still.disablesAnimations = true
            withTransaction(still) {
                monitor.trackHistory = (hero == .cpu)
                if ui.expanded { monitor.start() }
            }
        }
        .onChange(of: ui.expanded) { _, open in open ? monitor.start() : monitor.stop() }
        .onDisappear { monitor.stop() }
    }

    private func show(_ m: SystemMetric) { settings.systemHero = m.rawValue }

    // MARK: Valeurs

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }

    private func fraction(_ m: SystemMetric) -> Double {
        switch m {
        case .battery: return Double(monitor.battery.percent) / 100
        case .cpu: return monitor.cpu
        case .memory: return monitor.memoryUsed
        case .pressure: return monitor.pressure
        case .disk: return monitor.diskUsed
        }
    }

    private func detail(_ m: SystemMetric) -> String {
        switch m {
        case .battery:
            let b = monitor.battery
            if b.isCharging { return tr("Charging") + (b.chargeWatts.map { " · \($0) W" } ?? "") }
            return b.isPluggedIn ? tr("Plugged in") : tr("On battery")
        case .cpu: return tr("Current load")
        case .memory: return tr("%.1f / %.0f GB", monitor.memoryUsedGB, monitor.memoryTotalGB)
        case .pressure: return tr("%.0f%% in use", monitor.pressure * 100)
        case .disk: return tr("%.0f GB free", monitor.diskFreeGB)
        }
    }

    /// Niveau donné par macOS : 1 normal, 2 avertissement, 4 critique.
    private var pressureName: String {
        switch monitor.pressureLevel {
        case 2: return tr("Elevated")
        case 4: return tr("Critical")
        default: return tr("Normal")
        }
    }

    private var pressureColor: Color {
        switch monitor.pressureLevel {
        case 2: return Palette.amber
        case 4: return Palette.coral
        default: return Palette.mint
        }
    }

    private func color(_ m: SystemMetric) -> Color {
        if m == .battery { return batteryColor }
        if m == .pressure { return pressureColor }
        let v = fraction(m)
        return v > 0.9 ? Palette.coral : (v > 0.75 ? Palette.amber : theme.text)
    }

    private var batteryColor: Color {
        let b = monitor.battery
        if b.isCharging || b.isPluggedIn { return Palette.mint }
        return b.percent <= 20 ? Palette.coral : theme.text
    }

    private func duration(_ minutes: Int) -> String {
        minutes >= 60 ? tr("%d h %02d", minutes / 60, minutes % 60) : tr("%d min", minutes)
    }

    private var batteryStatus: String {
        let b = monitor.battery
        if b.isFull && b.isPluggedIn { return tr("Charged · plugged in") }
        if b.isCharging { return tr("Charging") + (b.minutes.map { " · " + tr("%@ until full", duration($0)) } ?? "") }
        if b.isPluggedIn { return tr("Plugged in") }
        return tr("On battery") + (b.minutes.map { " · " + tr("%@ left", duration($0)) } ?? "")
    }

    // MARK: Info en grand

    private func history(_ m: SystemMetric) -> [Double]? {
        switch m {
        case .cpu: return monitor.cpuHistory
        case .memory: return monitor.memoryHistory
        case .pressure: return monitor.pressureHistory
        default: return nil
        }
    }

    @ViewBuilder private var heroView: some View {
        switch hero {
        case .battery: batteryHero
        case .cpu:
            bigNumber(percent(monitor.cpu), tr("CPU · load")) { chart(.cpu) }
        case .memory:
            bigNumber(percent(monitor.memoryUsed),
                      tr("%.1f of %.0f GB used", monitor.memoryUsedGB, monitor.memoryTotalGB)) { chart(.memory) }
        case .pressure:
            bigNumber(pressureName, tr("%.0f%% of memory unavailable", monitor.pressure * 100)) { chart(.pressure) }
        case .disk:
            bigNumber(tr("%.0f GB", monitor.diskFreeGB),
                      tr("free of %.0f GB · %.0f%% used", monitor.diskTotalGB, monitor.diskUsed * 100)) { capacity(monitor.diskUsed, color(.disk), width: 260, height: 8) }
        }
    }

    /// Grande courbe des 80 dernières secondes, entre deux repères à 0 et 100 %.
    private func chart(_ m: SystemMetric) -> some View {
        ZStack {
            VStack(spacing: 0) {
                Rectangle().fill(theme.line).frame(height: 1)
                Spacer()
                Rectangle().fill(theme.line).frame(height: 1)
            }
            Sparkline(values: history(m) ?? [], color: color(m))
        }
        .frame(width: 260, height: 48)
    }

    /// Barre de capacité : partie utilisée pleine, reste en gris.
    private func capacity(_ value: Double, _ c: Color, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.12))
            Capsule().fill(c).frame(width: max(height, width * max(0.02, min(1, value))))
        }
        .frame(width: width, height: height)
        .animation(theme.motion.gauge, value: value)
    }

    private func bigNumber<T: View>(_ value: String, _ caption: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: Space.m) {
            HeroText(value: value, caption: caption)
            Spacer(minLength: 0)
            trailing()
        }
    }

    @ViewBuilder private var batteryHero: some View {
        let b = monitor.battery
        HStack(spacing: Space.l) {
            BatteryGlyph(percent: b.percent, charging: b.isCharging || b.isPluggedIn, color: batteryColor)
            HeroText(value: "\(b.percent) %", caption: batteryStatus)
            Spacer(minLength: 0)
            if b.isPluggedIn, b.chargeWatts != nil || b.adapterWatts != nil { chargePower(b) }
            VStack(alignment: .trailing, spacing: 4) {
                if let h = b.health { Text(tr("Health %d%%", h)) }
                if let c = b.cycles { Text(tr("%d cycles", c)) }
            }
            .font(.nlMeta).foregroundStyle(theme.textSecondary)
        }
    }

    /// En charge : la puissance qui entre dans la batterie, sa vitesse, et ce que le chargeur peut fournir.
    private func chargePower(_ b: BatteryInfo) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let w = b.chargeWatts {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill").font(.system(size: 10))
                    Text("\(w) W")
                        .font(.system(size: 15).monospacedDigit())
                        .contentTransition(.numericText(value: Double(w)))
                        .animation(theme.motion.gauge, value: w)
                }
                .foregroundStyle(Palette.mint)
                .help(tr("Power going into the battery"))
            }
            Text([b.chargeRate.map { tr("+%d %%/h", $0) }, b.adapterWatts.map { tr("%d W charger", $0) }]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(.nlMeta).foregroundStyle(theme.textSecondary).lineLimit(1)
        }
    }

    // MARK: Jauges (cliquables)

    private func symbol(_ m: SystemMetric) -> String {
        switch m {
        case .battery: return monitor.battery.isCharging ? "battery.100percent.bolt" : "battery.75percent"
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .pressure: return "gauge.with.dots.needle.33percent"
        case .disk: return "internaldrive"
        }
    }
}

/// La mesure choisie, en grand, à même la page.
private struct HeroText: View {
    let value: String
    let caption: String
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 32).monospacedDigit())
                .foregroundStyle(theme.text)
                .contentTransition(.numericText())
                .animation(theme.motion.gauge, value: value)
            Text(caption).font(.nlBody).foregroundStyle(theme.textSecondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Une autre mesure : son nom, sa valeur et une petite courbe. Un clic l'affiche en grand.
private struct MetricTile<Graph: View>: View {
    let title: String
    let symbol: String
    let value: String
    let detail: String
    let action: () -> Void
    @ViewBuilder let graph: () -> Graph
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: symbol).font(.system(size: 10))
                    Text(title).minimumScaleFactor(0.9)
                }
                .font(.nlMeta).foregroundStyle(theme.textSecondary)
                Text(value)
                    .font(.system(size: 17).monospacedDigit()).foregroundStyle(theme.text)
                    .contentTransition(.numericText())
                    .animation(theme.motion.gauge, value: value)
                graph().frame(height: 18)
                Text(detail).font(.nlMeta).foregroundStyle(theme.textSecondary)
            }
            .lineLimit(1)
            .padding(.horizontal, Space.m).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CardSurface(hover: hover.on))
            .overlay(CardEdge())
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .hoverAlways { hover.on = $0 }
        .animation(theme.motion.hover, value: hover.on)
        .hoverLabel(tr("Show “%@” in large", title))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value + ", " + detail)
        .accessibilityHint(tr("Show “%@” in large", title))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// Sélecteur de l'info affichée en grand : un symbole par mesure.
private struct MetricPicker: View {
    let metrics: [SystemMetric]
    let selected: SystemMetric
    let symbol: (SystemMetric) -> String
    let pick: (SystemMetric) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(metrics) { m in
                Button { pick(m) } label: {
                    Image(systemName: symbol(m))
                        .font(.system(size: 13))
                        .foregroundStyle(m == selected ? theme.accent : theme.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
                .hoverLabel(m.title)
                .accessibilityLabel(m.title)
                .accessibilityAddTraits(m == selected ? .isSelected : [])
            }
        }
        .offset(x: 6)
        .animation(theme.motion.selection, value: selected)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let color: Color
    var lineWidth: CGFloat = 1.8

    var body: some View {
        GeometryReader { g in
            // La mesure la plus récente est à droite. Tant que l'historique est court, la courbe s'étire sur
            // toute la largeur (une seule mesure donne une ligne plate) ; ensuite elle défile vers la gauche.
            let vals = values.count == 1 ? [values[0], values[0]] : values
            let step = g.size.width / CGFloat(max(1, vals.count - 1))
            let pts = vals.enumerated().map { i, v in
                CGPoint(x: g.size.width - CGFloat(vals.count - 1 - i) * step,
                        y: max(1, g.size.height * (1 - CGFloat(min(1, max(0, v))))))
            }
            ZStack {
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: CGPoint(x: f.x, y: g.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.32), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                // Dernière mesure
                if let last = pts.last {
                    Circle().fill(color).frame(width: lineWidth * 3, height: lineWidth * 3).position(last)
                }
            }
        }
    }
}

private struct BatteryGlyph: View {
    let percent: Int
    let charging: Bool
    let color: Color
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(theme.textSecondary, lineWidth: 1.25)
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(color)
                    .frame(width: max(5, 42 * CGFloat(min(100, max(0, percent))) / 100), height: 17)
                    .padding(.leading, 3)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 48)
                }
            }
            .frame(width: 48, height: 24)
            Capsule().fill(theme.textSecondary).frame(width: 2.5, height: 8)
        }
    }
}
