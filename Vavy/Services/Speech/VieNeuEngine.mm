#import "VieNeuEngine.h"
#define ACCELERATE_NEW_LAPACK
#import <Accelerate/Accelerate.h>
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdocumentation"
#include <onnxruntime/onnxruntime_cxx_api.h>
#pragma clang diagnostic pop
#include <algorithm>
#include <array>
#include <cmath>
#include <numeric>
#include <random>
#include <stdexcept>

namespace {
constexpr int width = 768, vocabulary = 419, channels = 16, bins = 1024;
constexpr int naturalStyle = 16, startText = 3, endText = 4, startSpeech = 5, endSpeech = 6;
using Values = std::vector<Ort::Value>;
using Vector = std::vector<float>;

template<typename T>
Ort::Value tensor(T *data, std::initializer_list<int64_t> shape) {
    static const auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    size_t count = std::accumulate(shape.begin(), shape.end(), size_t{1}, std::multiplies<>());
    return Ort::Value::CreateTensor<T>(memory, data, count, shape.begin(), shape.size());
}

// All graphs use exporter order. For both transformers the first output is
// the hidden state, followed by all key tensors and then all value tensors.
struct Graph {
    Ort::Session session;
    std::vector<std::string> inputNames, outputNames;
    std::vector<const char *> inputs, outputs;

    Graph(Ort::Env &env, const Ort::SessionOptions &options, const std::string &path)
        : session(env, path.c_str(), options),
          inputNames(session.GetInputNames()), outputNames(session.GetOutputNames()) {
        for (auto &s : inputNames) inputs.push_back(s.c_str());
        for (auto &s : outputNames) outputs.push_back(s.c_str());
    }

    Values run(Values &values) {
        if (inputs.size() != values.size()) throw std::runtime_error("Invalid VieNeu graph inputs");
        return session.Run(Ort::RunOptions{nullptr}, inputs.data(), values.data(), values.size(),
                           outputs.data(), outputs.size());
    }

    Values advance(float *embedding, int64_t *positions, int length, Values &past) {
        Values values;
        values.reserve(inputs.size());
        values.push_back(tensor(embedding, {1, length, width}));
        values.push_back(tensor(positions, {1, length}));
        if (past.empty()) {
            // The first acoustic step has no cached positions.
            for (int i = 0; i < 2; ++i) values.push_back(tensor(embedding, {1, 8, 0, 96}));
        } else {
            for (size_t i = 1; i < past.size(); ++i) values.push_back(std::move(past[i]));
        }
        return run(values);
    }
};

NSData *mapped(NSString *directory, NSString *name) {
    NSData *file = [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:name]
                                         options:NSDataReadingMappedIfSafe error:nil];
    if (!file.length || file.length % (sizeof(float) * width)) throw std::runtime_error("Invalid voice data");
    return file;
}

Ort::SessionOptions options() {
    Ort::SessionOptions opts;
    opts.SetIntraOpNumThreads(2);
    opts.SetInterOpNumThreads(1);
    opts.AddConfigEntry("session.intra_op.allow_spinning", "0");
    opts.DisableMemPattern(); // Growing key/value caches have a different shape at every step.
    opts.SetGraphOptimizationLevel(ORT_ENABLE_ALL);
    return opts;
}

struct Sampler {
    std::mt19937 random{42}; // Repeatable readings for practice and comparison.
    std::array<std::array<unsigned char, bins>, channels> counts{};

    int sample(const float *weights, const float *hidden, int channel, const std::vector<int32_t> &codes) {
        std::array<float, bins> logits;
        cblas_sgemv(CblasRowMajor, CblasNoTrans, bins, width, 1, weights, width,
                    hidden, 1, 0, logits.data(), 1);
        auto &seen = counts[channel];
        for (int i = 0; i < bins; ++i) {
            if (seen[i]) logits[i] *= logits[i] < 0 ? 1.2f : 1 / 1.2f;
        }
        constexpr int k = 25;
        std::array<int, bins> candidates;
        std::iota(candidates.begin(), candidates.end(), 0);
        std::partial_sort(candidates.begin(), candidates.begin() + k, candidates.end(),
                          [&](int a, int b) { return logits[a] > logits[b]; });
        std::array<float, k> cumulative;
        float sum = 0;
        for (int i = 0; i < k; ++i) {
            sum += std::exp((logits[candidates[i]] - logits[candidates[0]]) / 0.6f);
            cumulative[i] = sum;
        }
        if (!std::isfinite(sum)) throw std::runtime_error("Invalid acoustic distribution");
        auto last = std::lower_bound(cumulative.begin(), cumulative.end(), sum * 0.95f);
        float draw = std::uniform_real_distribution<float>(0, *last)(random);
        int code = candidates[std::lower_bound(cumulative.begin(), last + 1, draw) - cumulative.begin()];
        if (codes.size() >= 64 * channels) --seen[codes[codes.size() - 64 * channels]];
        ++seen[code];
        return code;
    }
};

struct Engine {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "VieNeu"};
    Ort::SessionOptions config = options();
    Graph prefill, decode, acoustic, codec;
    NSData *heads;
    const float *text, *audio;

    Engine(NSString *directory, const std::string &base)
        : prefill(env.DisableTelemetryEvents(), config, base + "vieneu_prefill.onnx"),
          decode(env, config, base + "vieneu_decode_step.onnx"),
          acoustic(env, config, base + "vieneu_acoustic_cached.onnx"),
          codec(env, config, base + "moss_audio_tokenizer_decode_full.onnx"),
          heads(mapped(directory, @"VieNeuHeads.bin")) {
        if (heads.length != (vocabulary + channels * bins) * width * sizeof(float))
            throw std::runtime_error("Invalid VieNeu embeddings");
        text = static_cast<const float *>(heads.bytes);
        audio = text + vocabulary * width;
    }

    // One backbone step predicts a frame. A small second transformer predicts
    // the 16 residual codebooks for that frame, conditioned on earlier slots.
    bool frame(const float *hidden, Sampler &sampler, std::vector<int32_t> &codes, float *next) {
        std::array<float, 2 * width> slot;
        std::copy_n(hidden, width, slot.data());
        std::copy_n(text + startSpeech * width, width, slot.data() + width);
        int64_t positions[] = {0, 1};
        Values state;
        state = acoustic.advance(slot.data(), positions, 2, state);
        std::array<float, vocabulary> stop;
        cblas_sgemv(CblasRowMajor, CblasNoTrans, vocabulary, width, 1, text, width,
                    state[0].GetTensorData<float>(), 1, 0, stop.data(), 1);
        for (int ch = 0; ch < channels; ++ch) {
            int64_t position = ch + 1;
            if (ch) state = acoustic.advance(slot.data(), &position, 1, state);
            const float *weights = audio + ch * bins * width;
            const float *vector = state[0].GetTensorData<float>() + (ch ? 0 : width);
            int code = sampler.sample(weights, vector, ch, codes);
            codes.push_back(code);
            std::copy_n(weights + code * width, width, slot.data());
            vDSP_vadd(next, 1, slot.data(), 1, next, 1, width);
        }
        return std::max_element(stop.begin(), stop.end()) == stop.begin() + endSpeech;
    }

    NSData *waveform(std::vector<int32_t> &codes) {
        int32_t frames = static_cast<int32_t>(codes.size() / channels);
        Values inputs;
        inputs.push_back(tensor(codes.data(), {1, frames, channels}));
        inputs.push_back(tensor(&frames, {1}));
        auto result = codec.run(inputs);
        auto shape = result[0].GetTensorTypeAndShapeInfo().GetShape();
        if (shape.size() != 3 || shape[0] != 1 || shape[1] < 1 || shape[1] > 2 ||
            shape[2] <= 0 || shape[2] > 48000 * 30) throw std::runtime_error("Invalid waveform");
        const float *samples = result[0].GetTensorData<float>();
        const auto count = shape[2];
        NSMutableData *pcm = [NSMutableData dataWithLength:count * sizeof(int16_t)];
        auto out = static_cast<int16_t *>(pcm.mutableBytes);
        float peak = 0;
        for (int i = 0; i < count; ++i) {
            float x = shape[1] == 1 ? samples[i] : (samples[i] + samples[i + count]) * 0.5f;
            if (!std::isfinite(x)) throw std::runtime_error("Invalid sample");
            peak = std::max(peak, std::abs(x));
            out[i] = static_cast<int16_t>(std::clamp(x, -1.f, 1.f) * 32767);
        }
        if (peak < 0.001f) throw std::runtime_error("No speech generated");
        return pcm;
    }

    NSData *render(NSArray<NSNumber *> *tokens, NSData *preset, int limit, BOOL (^cancelled)()) {
        const float *anchor = static_cast<const float *>(preset.bytes);
        int64_t rows = preset.length / (width * sizeof(float));
        if (rows < 2 || rows > 256 || !tokens.count || tokens.count > 512 || limit < 1 || limit > 300)
            throw std::runtime_error("Invalid VieNeu prompt");
        Vector prompt;
        auto append = [&](int id) {
            if (id < 0 || id >= vocabulary) throw std::runtime_error("Invalid phone");
            const float *embedding = text + id * width;
            for (int i = 0; i < width; ++i) prompt.push_back(embedding[i] + anchor[i]);
        };
        append(naturalStyle);
        append(startText);
        for (NSNumber *token in tokens) append(token.intValue);
        append(endText);
        prompt.insert(prompt.end(), anchor + width, anchor + rows * width);
        int64_t length = prompt.size() / width;
        Values input;
        input.push_back(tensor(prompt.data(), {1, length, width}));
        if (cancelled()) throw std::runtime_error("Cancelled");
        auto state = prefill.run(input);
        auto hidden = state[0].GetTensorData<float>() + (length - 1) * width;
        std::vector<int32_t> codes;
        Sampler sampler;
        for (int t = 0; t < limit; ++t) {
            if (cancelled()) throw std::runtime_error("Cancelled");
            std::array<float, width> next;
            std::copy_n(text + startSpeech * width, width, next.data());
            if (frame(hidden, sampler, codes, next.data())) break;
            vDSP_vadd(next.data(), 1, anchor, 1, next.data(), 1, width);
            int64_t position = length + t;
            state = decode.advance(next.data(), &position, 1, state);
            hidden = state[0].GetTensorData<float>();
        }
        if (cancelled()) throw std::runtime_error("Cancelled");
        return waveform(codes);
    }
};

void report(NSError **error, const std::exception &exception) {
    if (error) *error = [NSError errorWithDomain:@"VieNeu" code:1
                                        userInfo:@{NSLocalizedDescriptionKey: @(exception.what())}];
}
} // namespace

@implementation VieNeuEngine {
    std::unique_ptr<Engine> _engine;
    NSString *_directory;
}

- (instancetype)initWithDirectory:(NSString *)directory error:(NSError **)error {
    if ((self = [super init])) {
        try {
            _directory = [directory copy];
            _engine = std::make_unique<Engine>(directory, std::string(directory.fileSystemRepresentation) + "/");
        } catch (const std::exception &exception) {
            report(error, exception);
            return nil;
        }
    }
    return self;
}

- (NSData *)render:(NSArray<NSNumber *> *)tokens preset:(NSString *)preset maxFrames:(NSInteger)maxFrames
         cancelled:(BOOL (^)(void))cancelled error:(NSError **)error {
    try {
        return _engine->render(tokens, mapped(_directory, preset), (int)maxFrames, cancelled);
    } catch (const std::exception &exception) {
        report(error, exception);
        return nil;
    }
}
@end
