/* Host bindings for the unmodified Bergamot Emscripten runtime. */
var Module = {
    instantiateWasm(imports, accept) {
        const fallback = Object.fromEntries([
            ["int8_prepare_a", "int8PrepareAFallback"],
            ["int8_prepare_b", "int8PrepareBFallback"],
            ["int8_prepare_b_from_transposed", "int8PrepareBFromTransposedFallback"],
            ["int8_prepare_b_from_quantized_transposed", "int8PrepareBFromQuantizedTransposedFallback"],
            ["int8_prepare_bias", "int8PrepareBiasFallback"],
            ["int8_multiply_and_add_bias", "int8MultiplyAndAddBiasFallback"],
            ["int8_select_columns_of_b", "int8SelectColumnsOfBFallback"],
        ].map(([name, implementation]) => [name, (...args) => Module.asm[implementation](...args)]));
        const module = new WebAssembly.Module(runtimeBytes);
        const instance = new WebAssembly.Instance(module, { ...imports, wasm_gemm: fallback });
        accept(instance);
        return instance.exports;
    },
};

const models = new Map();
let service;

function alignedMemory(buffer, alignment) {
    const bytes = new Int8Array(buffer);
    const memory = new Module.AlignedMemory(bytes.length, alignment);
    memory.getByteArrayView().set(bytes);
    return memory;
}

function installModel(identifier, modelBytes, shortlistBytes, vocabularyBytes) {
    const vocabs = new Module.AlignedMemoryList();
    for (const bytes of vocabularyBytes) vocabs.push_back(alignedMemory(bytes, 64));
    const config = [
        "beam-size: 1", "normalize: 1.0", "word-penalty: 0", "cpu-threads: 0",
        "gemm-precision: int8shiftAlphaAll", "skip-cost: true", "alignment: soft",
        "quiet: true", "quiet-translation: true", "max-length-break: 128",
        "mini-batch-words: 512", "workspace: 96", "max-length-factor: 2.0",
    ].join("\n");
    try {
        models.set(identifier, new Module.TranslationModel(config, alignedMemory(modelBytes, 256),
            alignedMemory(shortlistBytes, 64), vocabs, null));
        return true;
    } finally {
        vocabs.delete();
    }
}

function translateBatch(texts, chinese) {
    service ??= new Module.BlockingService({ cacheSize: 0 });
    const input = new Module.VectorString();
    const options = new Module.VectorResponseOptions();
    let output;
    try {
        for (const text of texts) {
            input.push_back(text);
            options.push_back({ alignment: false, html: false, qualityScores: false });
        }
        const japanese = models.get("ja-en");
        output = chinese
            ? service.translateViaPivoting(japanese, models.get("en-zh"), input, options)
            : service.translate(japanese, input, options);
        return texts.map((_, index) => {
            const response = output.get(index);
            try { return response.getTranslatedText(); } finally { response.delete(); }
        });
    } finally {
        output?.delete();
        options.delete();
        input.delete();
    }
}
