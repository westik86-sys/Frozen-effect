import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    private enum Persistence {
        static let presetKey = "shader.selectedPreset"
        static let settingsKey = "shader.savedSettings"
        static let imageFilename = "last-selected-image.jpg"
    }

    private struct PersistedShaderSettings: Codable {
        var frostTint: [Float]
        var frostAlpha: Float
        var baseFrozenOpacity: Float
        var rimIntensity: Float
        var noiseScale: Float
        var crystalScale: Float
        var crystalStrength: Float
        var edgeIntensity: Float
        var edgeSoftness: Float
        var shimmerStrength: Float
        var revealStart: Float
        var revealEnd: Float
        var edgeRoughness: Float
        var residualFrostAmount: Float
        var thawVariationAmount: Float
        var brushRadius: Float
        var brushStrength: Float
        var heatDiffusion: Float
        var heatDecay: Float
        var holdHeatStrength: Float
        var initialTouchStrength: Float
        var repeatedPassStrength: Float
        var fastSwipeStrength: Float
    }

    @State private var selectedPreset: ShaderPreset
    @State private var shaderSettings: ShaderSettings
    @State private var showsControls = true
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedUIImage: UIImage?
    @State private var activeHelpKey: String?

    init() {
        let preset = Self.loadPreset()
        let settings = Self.loadSettings() ?? preset.settings
        let savedImage = Self.loadSavedImage()
        _selectedPreset = State(initialValue: preset)
        _shaderSettings = State(initialValue: settings)
        _selectedUIImage = State(initialValue: savedImage)
    }

    var body: some View {
        ZStack {
            baseImageView

            FrozenMetalView(settings: shaderSettings, sourceImage: selectedUIImage)
                .ignoresSafeArea()

            controlsOverlay
        }
        .onChange(of: selectedPreset) { _, newPreset in
            shaderSettings = newPreset.settings
            Self.savePreset(newPreset)
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task {
                await loadSelectedImage(from: newItem)
            }
        }
        .onChange(of: shaderSettings) { _, newSettings in
            Self.saveSettings(newSettings)
        }
    }

    private var controlsOverlay: some View {
        VStack {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Shader Settings")
                        .font(.headline)

                    Spacer()

                    Button(showsControls ? "Hide" : "Show") {
                        showsControls.toggle()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if showsControls {
                    HStack(spacing: 10) {
                        Picker("Preset", selection: $selectedPreset) {
                            ForEach(ShaderPreset.allCases) { preset in
                                Text(preset.rawValue).tag(preset)
                            }
                        }
                        .pickerStyle(.segmented)

                        Button("Reset to Preset") {
                            shaderSettings = selectedPreset.settings
                            Self.clearSavedSettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack(spacing: 10) {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Text("Choose Image")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("Use Default PNG") {
                            selectedPhotoItem = nil
                            selectedUIImage = nil
                            Self.clearSavedImage()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ScrollView {
                        VStack(spacing: 12) {
                            sectionTitle("Visual")
                            slider("Frost Alpha (Recom)", help: "Общая сила верхнего слоя инея. Чем выше значение, тем менее прозрачным выглядит frozen overlay.", value: $shaderSettings.frostAlpha, range: 0.2...1.4)
                            slider("Base Opacity (Recom)", help: "Базовая плотность замороженной области. Это одна из главных ручек для ощущения массы наледи.", value: $shaderSettings.baseFrozenOpacity, range: 0.0...1.0)
                            slider("Crystal Scale (Recom)", help: "Масштаб кристаллического рисунка. Больше значение — мельче и чаще фактура, меньше значение — крупнее узор.", value: $shaderSettings.crystalScale, range: 12.0...48.0)
                            slider("Crystal Strength", help: "Насколько сильно кристаллическая структура влияет на внешний вид слоя.", value: $shaderSettings.crystalStrength, range: 0.0...0.2)
                            slider("Noise Scale", help: "Масштаб мягкой шумовой подложки, которая влияет на неоднородность инея и общее распределение покрытия.", value: $shaderSettings.noiseScale, range: 1.0...8.0)
                            slider("Edge Softness (Recom)", help: "Мягкость перехода между frozen и thawed зонами. Меньше — край резче, больше — край шире и мягче.", value: $shaderSettings.edgeSoftness, range: 0.02...0.25)
                            slider("Edge Roughness", help: "Неровность кромки таяния. Чем выше, тем менее математическим и более живым выглядит край.", value: $shaderSettings.edgeRoughness, range: 0.0...0.5)
                            slider("Reveal Start", help: "Порог, с которого начинает заметно проявляться таяние.", value: $shaderSettings.revealStart, range: 0.0...0.4)
                            slider("Reveal End", help: "Порог, к которому область становится почти полностью очищенной. Вместе с Reveal Start задаёт характер перехода.", value: $shaderSettings.revealEnd, range: 0.4...1.0)
                            slider("Residual Frost", help: "Количество остаточного инея возле кромки таяния и в частично очищенных местах.", value: $shaderSettings.residualFrostAmount, range: 0.0...0.2)
                            slider("Rim Intensity", help: "Сила мягкой подсветки вдоль границы thaw. Лучше держать умеренной, чтобы не получить искусственное свечение.", value: $shaderSettings.rimIntensity, range: 0.0...0.25)
                            slider("Shimmer", help: "Очень тонкая микроподсветка в холодных участках. Низкие значения выглядят аккуратнее и натуральнее.", value: $shaderSettings.shimmerStrength, range: 0.0...0.08)
                            slider("Thaw Variation", help: "Локальная неоднородность таяния. Делает так, что разные участки очищаются чуть по-разному.", value: $shaderSettings.thawVariationAmount, range: 0.0...0.2)

                            sectionTitle("Touch Heat")
                            slider("Brush Radius", help: "Размер области, которую прогревает палец. Больше значение — шире пятно нагрева.", value: $shaderSettings.brushRadius, range: 0.02...0.12)
                            slider("Brush Strength", help: "Базовая сила тепла от касания. Влияет на то, как быстро в целом накапливается heat.", value: $shaderSettings.brushStrength, range: 0.02...0.25)
                            slider("Heat Diffusion", help: "Насколько тепло растекается вокруг точки касания. Больше значение — мягче и шире прогрев.", value: $shaderSettings.heatDiffusion, range: 0.02...0.25)
                            slider("Heat Decay", help: "Как долго тепло сохраняется после касания. Чем ближе к 1, тем медленнее остывание.", value: $shaderSettings.heatDecay, range: 0.97...0.999)
                            slider("Hold Heat (Recom)", help: "Сила нагрева при удержании пальца на месте. Важный параметр для реалистичного таяния от тепла.", value: $shaderSettings.holdHeatStrength, range: 0.02...0.35)
                            slider("Initial Touch", help: "Тепло, которое вносится в момент первого касания. Обычно лучше держать умеренным.", value: $shaderSettings.initialTouchStrength, range: 0.01...0.2)
                            slider("Repeated Pass (Recom)", help: "Сила нагрева при повторных проходах по одному месту. Чем выше, тем заметнее эффект накопления.", value: $shaderSettings.repeatedPassStrength, range: 0.01...0.2)
                            slider("Fast Swipe (Recom)", help: "Сила нагрева от быстрого свайпа. Если хочешь, чтобы быстрые движения почти не таяли иней, держи это значение низким.", value: $shaderSettings.fastSwipeStrength, range: 0.0...0.12)
                        }
                    }
                    .frame(maxHeight: 280)
                }
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding()
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.top, 4)
    }

    private func slider(_ title: String, help: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.caption.weight(.semibold))

                    Button {
                        activeHelpKey = title
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: Binding(
                        get: { activeHelpKey == title },
                        set: { if !$0 { activeHelpKey = nil } }
                    ), attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title)
                                .font(.headline)
                            Text(help)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding()
                        .frame(width: 280)
                        .presentationCompactAdaptation(.popover)
                    }
                }
                Spacer()
                Text(String(format: "%.3f", value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Float($0) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
        }
    }

    @ViewBuilder
    private var baseImageView: some View {
        if let selectedUIImage {
            Image(uiImage: selectedUIImage)
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()
        } else {
            Image("BaseScreenshot")
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()
        }
    }

    private func loadSelectedImage(from item: PhotosPickerItem?) async {
        guard let item else { return }

        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            return
        }

        await MainActor.run {
            selectedUIImage = image
            Self.saveImage(image)
        }
    }

    private static func loadPreset() -> ShaderPreset {
        guard let rawValue = UserDefaults.standard.string(forKey: Persistence.presetKey),
              let preset = ShaderPreset(rawValue: rawValue) else {
            return .glassFrost
        }

        return preset
    }

    private static func savePreset(_ preset: ShaderPreset) {
        UserDefaults.standard.set(preset.rawValue, forKey: Persistence.presetKey)
    }

    private static func loadSettings() -> ShaderSettings? {
        guard let data = UserDefaults.standard.data(forKey: Persistence.settingsKey),
              let persisted = try? JSONDecoder().decode(PersistedShaderSettings.self, from: data),
              persisted.frostTint.count == 3 else {
            return nil
        }

        return ShaderSettings(
            frostTint: SIMD3<Float>(persisted.frostTint[0], persisted.frostTint[1], persisted.frostTint[2]),
            frostAlpha: persisted.frostAlpha,
            baseFrozenOpacity: persisted.baseFrozenOpacity,
            rimIntensity: persisted.rimIntensity,
            noiseScale: persisted.noiseScale,
            crystalScale: persisted.crystalScale,
            crystalStrength: persisted.crystalStrength,
            edgeIntensity: persisted.edgeIntensity,
            edgeSoftness: persisted.edgeSoftness,
            shimmerStrength: persisted.shimmerStrength,
            revealStart: persisted.revealStart,
            revealEnd: persisted.revealEnd,
            edgeRoughness: persisted.edgeRoughness,
            residualFrostAmount: persisted.residualFrostAmount,
            thawVariationAmount: persisted.thawVariationAmount,
            brushRadius: persisted.brushRadius,
            brushStrength: persisted.brushStrength,
            heatDiffusion: persisted.heatDiffusion,
            heatDecay: persisted.heatDecay,
            holdHeatStrength: persisted.holdHeatStrength,
            initialTouchStrength: persisted.initialTouchStrength,
            repeatedPassStrength: persisted.repeatedPassStrength,
            fastSwipeStrength: persisted.fastSwipeStrength
        )
    }

    private static func saveSettings(_ settings: ShaderSettings) {
        let persisted = PersistedShaderSettings(
            frostTint: [settings.frostTint.x, settings.frostTint.y, settings.frostTint.z],
            frostAlpha: settings.frostAlpha,
            baseFrozenOpacity: settings.baseFrozenOpacity,
            rimIntensity: settings.rimIntensity,
            noiseScale: settings.noiseScale,
            crystalScale: settings.crystalScale,
            crystalStrength: settings.crystalStrength,
            edgeIntensity: settings.edgeIntensity,
            edgeSoftness: settings.edgeSoftness,
            shimmerStrength: settings.shimmerStrength,
            revealStart: settings.revealStart,
            revealEnd: settings.revealEnd,
            edgeRoughness: settings.edgeRoughness,
            residualFrostAmount: settings.residualFrostAmount,
            thawVariationAmount: settings.thawVariationAmount,
            brushRadius: settings.brushRadius,
            brushStrength: settings.brushStrength,
            heatDiffusion: settings.heatDiffusion,
            heatDecay: settings.heatDecay,
            holdHeatStrength: settings.holdHeatStrength,
            initialTouchStrength: settings.initialTouchStrength,
            repeatedPassStrength: settings.repeatedPassStrength,
            fastSwipeStrength: settings.fastSwipeStrength
        )

        guard let data = try? JSONEncoder().encode(persisted) else { return }
        UserDefaults.standard.set(data, forKey: Persistence.settingsKey)
    }

    private static func clearSavedSettings() {
        UserDefaults.standard.removeObject(forKey: Persistence.settingsKey)
    }

    private static func loadSavedImage() -> UIImage? {
        guard let url = savedImageURL(),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }

        return image
    }

    private static func saveImage(_ image: UIImage) {
        guard let url = savedImageURL() else { return }

        let data = image.jpegData(compressionQuality: 0.95) ?? image.pngData()
        guard let data else { return }

        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }

    private static func clearSavedImage() {
        guard let url = savedImageURL() else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func savedImageURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent(Persistence.imageFilename)
    }
}

#Preview {
    ContentView()
}
