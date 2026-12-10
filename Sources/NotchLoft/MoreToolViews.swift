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
                RoundButton(symbol: "waveform.path.ecg", help: tr("Open Activity Monitor")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
                if monitor.battery.hasBattery {
                    RoundButton(symbol: "battery.100percent", help: tr("Battery settings")) {
                        if let u = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                            NSWorkspace.shared.open(u)
                        }
                    }
                }
            }, extra: {
                // Choix de l'info affichée en grand : un bouton rond par mesure (celle en grand en blanc).
                Capsule().fill(.white.opacity(0.18)).frame(width: 1.5, height: 18).padding(.horizontal, 2)
                MetricPicker(metrics: SystemMetric.allCases.filter { $0 != .battery || monitor.battery.hasBattery },
                             selected: hero, symbol: symbol) { m in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { settings.systemHero = m.rawValue }
                }
            })
            VStack(spacing: 8) {
                heroView
                    .id(hero)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .frame(height: 50)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: ToolStyle.panelRadius, style: .continuous).fill(ToolStyle.panel))
                    .notchAppear(2)
                HStack(spacing: 8) {
                    ForEach(others) { m in
                        gauge(m)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ToolStyle.panel))
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { settings.systemHero = m.rawValue } }
                            .help(tr("Show “%@” in large", m.title))
                            .notchAppear(3 + (others.firstIndex { $0.id == m.id } ?? 0))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: hero)
        .onChange(of: hero) { _, h in monitor.trackHistory = (h == .cpu) }
        .onAppear { monitor.trackHistory = (hero == .cpu); if ui.expanded { monitor.start() } }
        .onChange(of: ui.expanded) { _, open in open ? monitor.start() : monitor.stop() }
        .onDisappear { monitor.stop() }
    }

    // MARK: Valeurs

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
        case .cpu: return String(format: "%.0f %%", monitor.cpu * 100)
        case .memory: return tr("%.1f / %.0f GB", monitor.memoryUsedGB, monitor.memoryTotalGB)
        case .pressure: return pressureName
        case .disk: return tr("%.0f GB free", monitor.diskFreeGB)
        }
    }

    /// Niveau donné par macOS : 1 normal (vert), 2 avertissement (orange), 4 critique (rouge).
    private var pressureName: String {
        switch monitor.pressureLevel {
        case 2: return tr("Elevated")
        case 4: return tr("Critical")
        default: return tr("Normal")
        }
    }

    private var pressureColor: Color {
        switch monitor.pressureLevel {
        case 2: return Color(red: 1, green: 0.7, blue: 0.3)
        case 4: return Color(red: 1, green: 0.4, blue: 0.4)
        default: return Color(red: 0.35, green: 0.85, blue: 0.5)
        }
    }

    private func color(_ m: SystemMetric) -> Color {
        if m == .battery { return batteryColor }
        if m == .pressure { return pressureColor }
        let v = fraction(m)
        return v > 0.9 ? Color(red: 1, green: 0.4, blue: 0.4) : (v > 0.75 ? Color(red: 1, green: 0.7, blue: 0.3) : .white)
    }

    private var batteryColor: Color {
        let b = monitor.battery
        if b.isCharging || b.isPluggedIn { return Color(red: 0.35, green: 0.85, blue: 0.5) }
        return b.percent <= 20 ? Color(red: 1, green: 0.4, blue: 0.4) : .white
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
            bigNumber(String(format: "%.0f %%", monitor.cpu * 100), tr("CPU · load"),
                      color: color(.cpu)) { chart(.cpu) }
        case .memory:
            bigNumber(String(format: "%.0f %%", monitor.memoryUsed * 100),
                      tr("%.1f of %.0f GB used", monitor.memoryUsedGB, monitor.memoryTotalGB),
                      color: color(.memory)) { chart(.memory) }
        case .pressure:
            bigNumber(pressureName, tr("%.0f%% of memory unavailable", monitor.pressure * 100),
                      color: pressureColor) { chart(.pressure) }
        case .disk:
            bigNumber(tr("%.0f GB", monitor.diskFreeGB),
                      tr("free of %.0f GB · %.0f%% used", monitor.diskTotalGB, monitor.diskUsed * 100),
                      color: color(.disk)) { capacity(monitor.diskUsed, color(.disk), width: 260, height: 14) }
        }
    }

    /// Grande courbe des 80 dernières secondes, avec repères à 50 et 100 %.
    private func chart(_ m: SystemMetric) -> some View {
        ZStack {
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                Spacer()
                Rectangle().fill(.white.opacity(0.05)).frame(height: 1)
                Spacer()
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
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
        .animation(.easeOut(duration: 0.5), value: value)
    }

    private func bar(_ value: Double, _ c: Color) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.15))
            Capsule().fill(c).frame(width: 150 * max(0.02, min(1, value)))
        }
        .frame(width: 150, height: 8)
        .animation(.easeOut(duration: 0.5), value: value)
    }

    private func bigNumber<T: View>(_ value: String, _ caption: String, color: Color,
                                    @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .animation(.smooth(duration: 0.4), value: value)
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            trailing()
        }
    }

    @ViewBuilder private var batteryHero: some View {
        let b = monitor.battery
        HStack(spacing: 12) {
            BatteryGlyph(percent: b.percent, charging: b.isCharging || b.isPluggedIn, color: batteryColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(b.percent) %")
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(b.percent)))
                    .animation(.smooth(duration: 0.4), value: b.percent)
                Text(batteryStatus)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if b.isPluggedIn, b.chargeWatts != nil || b.adapterWatts != nil {
                chargePower(b)
            }
            VStack(alignment: .trailing, spacing: 3) {
                if let h = b.health {
                    Label(tr("Health %d%%", h), systemImage: "heart.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                if let c = b.cycles {
                    Text(tr("%d cycles", c))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }

    /// En charge : la puissance qui entre dans la batterie, sa vitesse, et ce que le chargeur peut fournir.
    private func chargePower(_ b: BatteryInfo) -> some View {
        let green = Color(red: 0.35, green: 0.85, blue: 0.5)
        return VStack(alignment: .trailing, spacing: 2) {
            if let w = b.chargeWatts {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold))
                    Text("\(w) W")
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText(value: Double(w)))
                        .animation(.smooth(duration: 0.4), value: w)
                }
                .foregroundStyle(green)
                .help(tr("Power going into the battery"))
            }
            Text([b.chargeRate.map { tr("+%d %%/h", $0) }, b.adapterWatts.map { tr("%d W charger", $0) }]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
        .padding(.trailing, 6)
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

    /// Tuile : nom, valeur en grand, puis une petite courbe (ou une barre pour la batterie et le disque).
    private func gauge(_ m: SystemMetric) -> some View {
        let value = fraction(m)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol(m)).font(.system(size: 9.5, weight: .semibold))
                Text(m.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.55))
            Text(m == .pressure ? pressureName : "\(Int((value * 100).rounded())) %")
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .contentTransition(.numericText(value: value))
                .animation(.smooth(duration: 0.4), value: value)
            Group {
                if let h = history(m) {
                    Sparkline(values: h, color: color(m), lineWidth: 1.3)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Spacer(minLength: 0)
                        GeometryReader { g in capacity(value, color(m), width: g.size.width, height: 6) }
                            .frame(height: 6)
                    }
                }
            }
            .frame(height: 20)
            Text(detail(m)).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sélecteur de l'info affichée en grand : une pastille groupant une petite icône par mesure.
private struct MetricPicker: View {
    let metrics: [SystemMetric]
    let selected: SystemMetric
    let symbol: (SystemMetric) -> String
    let pick: (SystemMetric) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(metrics) { m in
                Button { pick(m) } label: {
                    Image(systemName: symbol(m))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(m == selected ? Color.black : .white.opacity(0.8))
                        .frame(width: 30, height: 24)
                        .background(Capsule().fill(m == selected ? Color.white : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
                .hoverLabel(m.title)
            }
        }
        .padding(2)
        .background(Capsule().fill(ClipStyle.chipFill))
        .animation(.easeOut(duration: 0.15), value: selected)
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

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.white.opacity(0.55), lineWidth: 1.5)
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(color)
                    .frame(width: max(5, 42 * CGFloat(min(100, max(0, percent))) / 100), height: 17)
                    .padding(.leading, 3)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black.opacity(0.75))
                        .frame(width: 48)
                }
            }
            .frame(width: 48, height: 24)
            Capsule().fill(.white.opacity(0.55)).frame(width: 3, height: 9)
        }
    }
}
