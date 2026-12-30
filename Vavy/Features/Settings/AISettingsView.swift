import SwiftUI

struct AISettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LLMService.self) private var llm

    @State private var apiKey = ""
    @State private var models: [String] = []
    @State private var loadingModels = false
    @State private var testState: TestState = .idle

    private enum TestState: Equatable {
        case idle, running
        case success(String, Duration)
        case failure(String)
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker("Provider", selection: $settings.llmProvider) {
                    ForEach(LLMProviderKind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("AI powers free conversation, word explanations, “Ask why” and lesson generation. Everything else works without it.")
            }

            switch settings.llmProvider {
            case .off:
                EmptyView()
            case .appleOnDevice:
                Section("Apple Intelligence") {
                    statusRow
                    Text("Runs privately on this iPhone with no API key. Needs a device with Apple Intelligence turned on and a model that supports Vietnamese.")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
            case .openAICompatible:
                openAISections
            }

            if settings.llmProvider != .off {
                Section {
                    VStack(alignment: .leading) {
                        Text("Creativity (temperature): \(settings.llmTemperature, format: .number.precision(.fractionLength(1)))")
                        Slider(value: $settings.llmTemperature, in: 0...1.2, step: 0.1) { Text("Temperature") }
                    }
                    Button {
                        Task { await test() }
                    } label: {
                        HStack {
                            Text("Test connection")
                            Spacer()
                            if testState == .running { ProgressView() }
                        }
                    }
                    .disabled(testState == .running)
                    switch testState {
                    case .success(let reply, let time):
                        Label("“\(reply)” in \(time.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow)))", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Palette.greenText)
                    case .failure(let message):
                        Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(Palette.clayText)
                    default:
                        EmptyView()
                    }
                }
            }
        }
        .navigationTitle("AI")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { apiKey = llm.apiKey }
        .onChange(of: settings.llmProvider) { testState = .idle; Task { await llm.refresh() } }
        .onChange(of: settings.llmBaseURL) { Task { await llm.refresh() } }
        .onChange(of: settings.llmModel) { Task { await llm.refresh() } }
        .task { await llm.refresh() }
    }

    @ViewBuilder private var openAISections: some View {
        @Bindable var settings = settings
        Section {
            Picker("Preset", selection: $settings.llmPreset) {
                ForEach(OpenAICompatibleClient.presets) { Text($0.name).tag($0.id) }
            }
            .onChange(of: settings.llmPreset) { _, id in
                guard let preset = OpenAICompatibleClient.presets.first(where: { $0.id == id }), id != "custom" else { return }
                settings.llmBaseURL = preset.baseURL
                settings.llmModel = preset.model
                models = []
            }
            TextField("Base URL", text: $settings.llmBaseURL, prompt: Text("https://api.openai.com/v1"))
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("API key", text: $apiKey, prompt: Text(currentPreset?.needsKey == false ? "Not needed" : "sk-…"))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onSubmit { llm.apiKey = apiKey }
                .onChange(of: apiKey) { _, value in llm.apiKey = value }
            HStack {
                TextField("Model", text: $settings.llmModel, prompt: Text("gpt-4o-mini"))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if loadingModels {
                    ProgressView()
                } else {
                    Menu {
                        Button("Load models from server") { Task { await loadModels() } }
                        if !models.isEmpty {
                            Divider()
                            ForEach(models, id: \.self) { model in Button(model) { settings.llmModel = model } }
                        }
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel("Choose a model")
                }
            }
            statusRow
        } header: {
            Text("OpenAI-compatible server")
        } footer: {
            Text("Works with any /chat/completions server: OpenAI, OpenRouter, Groq, Mistral, Ollama, LM Studio and others. The key is stored in the Keychain. Your messages and lesson text are sent to this server.")
        }
    }

    private var currentPreset: OpenAICompatibleClient.Preset? {
        OpenAICompatibleClient.presets.first { $0.id == settings.llmPreset }
    }

    private var statusRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Status")
            Spacer(minLength: 0)
            if llm.availability.isAvailable {
                Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.greenText)
            } else {
                Text(llm.availability.message ?? "")
                    .font(.subheadline)
                    .foregroundStyle(Palette.clayText)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func loadModels() async {
        loadingModels = true
        defer { loadingModels = false }
        let client = OpenAICompatibleClient(baseURL: settings.llmBaseURL, apiKey: apiKey, model: settings.llmModel)
        do {
            models = try await client.listModels()
            if models.isEmpty { testState = .failure("The server returned no models.") }
        } catch {
            testState = .failure(error.localizedDescription)
        }
    }

    private func test() async {
        testState = .running
        await llm.refresh()
        if let message = llm.availability.message { testState = .failure(message); return }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let reply = try await llm.complete([.user("Reply with exactly: Xin chào!")], temperature: 0)
            testState = .success(String(reply.prefix(60)), clock.now - start)
        } catch {
            testState = .failure(error.localizedDescription)
        }
    }
}
