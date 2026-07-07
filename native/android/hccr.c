// Minimal C wrapper around ONNX Runtime for Chinese handwritten character
// recognition, designed for trivial LuaJIT FFI binding.
//
//   int  hccr_init(const void* model_data, size_t model_len);
//   int  hccr_classify(const float* img96x96, int k, int* out_idx, float* out_scores);
//   const char* hccr_last_error(void);
//
// hccr_classify input: 96*96 floats, row-major, ink=255.0, background=0.0.
// Output: top-k class indices + probabilities.

#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include "onnxruntime_c_api.h"

#define IMG 96

static const OrtApi* g_ort = NULL;
static OrtEnv* g_env = NULL;
static OrtSession* g_session = NULL;
static OrtMemoryInfo* g_meminfo = NULL;
static char g_input_name[256] = "input";
static char g_output_name[256] = "output";
static char g_err[512] = "";
static int g_num_classes = 0;

static int check(OrtStatus* st, const char* where) {
    if (st == NULL) return 0;
    snprintf(g_err, sizeof(g_err), "%s: %s", where, g_ort->GetErrorMessage(st));
    g_ort->ReleaseStatus(st);
    return -1;
}

const char* hccr_last_error(void) { return g_err; }

int hccr_num_classes(void) { return g_num_classes; }

int hccr_init(const void* model_data, size_t model_len) {
    g_err[0] = 0;
    if (g_session) return 0;

    g_ort = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (!g_ort) {
        snprintf(g_err, sizeof(g_err), "OrtGetApiBase()->GetApi(%d) returned NULL", ORT_API_VERSION);
        return -1;
    }

    if (check(g_ort->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "hccr", &g_env), "CreateEnv")) return -1;

    OrtSessionOptions* opts = NULL;
    if (check(g_ort->CreateSessionOptions(&opts), "CreateSessionOptions")) return -1;
    g_ort->SetIntraOpNumThreads(opts, 2);
    g_ort->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL);

    int rc = check(g_ort->CreateSessionFromArray(g_env, model_data, model_len, opts, &g_session),
                   "CreateSessionFromArray");
    g_ort->ReleaseSessionOptions(opts);
    if (rc) return -1;

    OrtAllocator* alloc = NULL;
    if (check(g_ort->GetAllocatorWithDefaultOptions(&alloc), "GetAllocator")) return -1;

    char* name = NULL;
    if (check(g_ort->SessionGetInputName(g_session, 0, alloc, &name), "GetInputName")) return -1;
    snprintf(g_input_name, sizeof(g_input_name), "%s", name);
    alloc->Free(alloc, name);

    if (check(g_ort->SessionGetOutputName(g_session, 0, alloc, &name), "GetOutputName")) return -1;
    snprintf(g_output_name, sizeof(g_output_name), "%s", name);
    alloc->Free(alloc, name);

    /* class count = last dim of output 0 */
    OrtTypeInfo* tinfo = NULL;
    if (check(g_ort->SessionGetOutputTypeInfo(g_session, 0, &tinfo), "GetOutputTypeInfo")) return -1;
    const OrtTensorTypeAndShapeInfo* sinfo = NULL;
    if (check(g_ort->CastTypeInfoToTensorInfo(tinfo, &sinfo), "CastTypeInfo")) return -1;
    size_t ndims = 0;
    g_ort->GetDimensionsCount(sinfo, &ndims);
    int64_t dims[8] = {0};
    g_ort->GetDimensions(sinfo, dims, ndims > 8 ? 8 : ndims);
    g_num_classes = (int)dims[ndims - 1];
    g_ort->ReleaseTypeInfo(tinfo);
    if (g_num_classes <= 0) {
        snprintf(g_err, sizeof(g_err), "bad output class count: %d", g_num_classes);
        return -1;
    }

    if (check(g_ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &g_meminfo),
              "CreateCpuMemoryInfo")) return -1;
    return 0;
}

int hccr_classify(const float* img, int k, int* out_idx, float* out_scores) {
    g_err[0] = 0;
    if (!g_session) {
        snprintf(g_err, sizeof(g_err), "hccr_init not called");
        return -1;
    }
    if (k < 1) k = 1;
    if (k > g_num_classes) k = g_num_classes;

    int64_t shape[4] = {1, IMG, IMG, 1};
    OrtValue* input = NULL;
    if (check(g_ort->CreateTensorWithDataAsOrtValue(
                  g_meminfo, (void*)img, IMG * IMG * sizeof(float), shape, 4,
                  ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input),
              "CreateTensor")) return -1;

    const char* in_names[1] = {g_input_name};
    const char* out_names[1] = {g_output_name};
    OrtValue* output = NULL;
    int rc = check(g_ort->Run(g_session, NULL, in_names, (const OrtValue* const*)&input, 1,
                              out_names, 1, &output),
                   "Run");
    g_ort->ReleaseValue(input);
    if (rc) return -1;

    float* probs = NULL;
    if (check(g_ort->GetTensorMutableData(output, (void**)&probs), "GetTensorData")) {
        g_ort->ReleaseValue(output);
        return -1;
    }

    // simple top-k selection
    for (int i = 0; i < k; i++) {
        out_idx[i] = -1;
        out_scores[i] = -1.0f;
    }
    for (int c = 0; c < g_num_classes; c++) {
        float p = probs[c];
        if (p <= out_scores[k - 1]) continue;
        int j = k - 1;
        while (j > 0 && out_scores[j - 1] < p) {
            out_scores[j] = out_scores[j - 1];
            out_idx[j] = out_idx[j - 1];
            j--;
        }
        out_scores[j] = p;
        out_idx[j] = c;
    }

    g_ort->ReleaseValue(output);
    return k;
}
