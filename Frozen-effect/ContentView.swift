import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    private enum Persistence {
        static let presetKey = "shader.selectedPreset"
        static let settingsKey = "shader.savedSettings"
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

    init() {
        let preset = Self.loadPreset()
        let settings = Self.loadSettings() ?? preset.settings
        _selectedPreset = State(initialValue: preset)
        _shaderSettings = State(initialValue: settings)
    }

    var body: some View {
        ZStack {
            baseImageView

            FrozenMetalView(settings: shaderSettings)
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
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ScrollView {
                        VStack(spacing: 12) {
                            sectionTitle("Visual")
                            slider("Frost Alpha", value: $shaderSettings.frostAlpha, range: 0.2...1.4)
                            slider("Base Opacity", value: $shaderSettings.baseFrozenOpacity, range: 0.0...1.0)
                            slider("Crystal Scale", value: $shaderSettings.crystalScale, range: 12.0...48.0)
                            slider("Crystal Strength", value: $shaderSettings.crystalStrength, range: 0.0...0.2)
                            slider("Noise Scale", value: $shaderSettings.noiseScale, range: 1.0...8.0)
                            slider("Edge Softness", value: $shaderSettings.edgeSoftness, range: 0.02...0.25)
                            slider("Edge Roughness", value: $shaderSettings.edgeRoughness, range: 0.0...0.5)
                            slider("Reveal Start", value: $shaderSettings.revealStart, range: 0.0...0.4)
                            slider("Reveal End", value: $shaderSettings.revealEnd, range: 0.4...1.0)
                            slider("Residual Frost", value: $shaderSettings.residualFrostAmount, range: 0.0...0.2)
                            slider("Rim Intensity", value: $shaderSettings.rimIntensity, range: 0.0...0.25)
                            slider("Shimmer", value: $shaderSettings.shimmerStrength, range: 0.0...0.08)
                            slider("Thaw Variation", value: $shaderSettings.thawVariationAmount, range: 0.0...0.2)

                            sectionTitle("Touch Heat")
                            slider("Brush Radius", value: $shaderSettings.brushRadius, range: 0.02...0.12)
                            slider("Brush Strength", value: $shaderSettings.brushStrength, range: 0.02...0.25)
                            slider("Heat Diffusion", value: $shaderSettings.heatDiffusion, range: 0.02...0.25)
                            slider("Heat Decay", value: $shaderSettings.heatDecay, range: 0.97...0.999)
                            slider("Hold Heat", value: $shaderSettings.holdHeatStrength, range: 0.02...0.35)
                            slider("Initial Touch", value: $shaderSettings.initialTouchStrength, range: 0.01...0.2)
                            slider("Repeated Pass", value: $shaderSettings.repeatedPassStrength, range: 0.01...0.2)
                            slider("Fast Swipe", value: $shaderSettings.fastSwipeStrength, range: 0.0...0.12)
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

    private func slider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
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
}

#Preview {
    ContentView()
}
