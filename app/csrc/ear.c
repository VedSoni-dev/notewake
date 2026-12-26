// A thin layer over sherpa-onnx's C API. The library is opened when a recording starts, from an exact path, so the app
// still starts without it and Windows' own older onnxruntime.dll is never picked up. Types come from the real header.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "c-api.h"
#ifdef _WIN32
#include <windows.h>
static void *lib_open(const char *p) { wchar_t w[2048]; if (!MultiByteToWideChar(CP_UTF8, 0, p, -1, w, 2048)) return NULL; return (void *)LoadLibraryExW(w, NULL, LOAD_WITH_ALTERED_SEARCH_PATH); }
static void *lib_find(void *l, const char *n) { return (void *)GetProcAddress((HMODULE)l, n); }
static const char *lib_why(char *b, int n) { snprintf(b, n, "Windows error %lu", GetLastError()); return b; }
#else
#include <dlfcn.h>
static void *lib_open(const char *p) { return dlopen(p, RTLD_NOW | RTLD_GLOBAL); }
static void *lib_find(void *l, const char *n) { return dlsym(l, n); }
static const char *lib_why(char *b, int n) { snprintf(b, n, "%s", dlerror()); return b; }
#endif

#define EACH(X) X(CreateOfflineRecognizer) X(DestroyOfflineRecognizer) X(CreateOfflineStream) X(DestroyOfflineStream) X(AcceptWaveformOffline) X(DecodeOfflineStream) \
  X(GetOfflineStreamResult) X(DestroyOfflineRecognizerResult) X(CreateVoiceActivityDetector) X(DestroyVoiceActivityDetector) X(VoiceActivityDetectorAcceptWaveform) \
  X(VoiceActivityDetectorEmpty) X(VoiceActivityDetectorDetected) X(VoiceActivityDetectorPop) X(VoiceActivityDetectorFront) X(DestroySpeechSegment) X(VoiceActivityDetectorFlush)
#define DECLARE(n) static __typeof__(&SherpaOnnx##n) p##n;
EACH(DECLARE)
static int loaded = 0;

// Returns 0 on success. Callers hold a lock.
int nw_load(const char *runtime, const char *api, char *err, int n) {
  char why[256];
  if (loaded) return 0;
  if (!lib_open(runtime)) { snprintf(err, n, "%s: %s", runtime, lib_why(why, 256)); return 1; }
  void *l = lib_open(api);
  if (!l) { snprintf(err, n, "%s: %s", api, lib_why(why, 256)); return 1; }
#define FIND(f) if (!(p##f = (__typeof__(p##f))lib_find(l, "SherpaOnnx" #f))) { snprintf(err, n, "SherpaOnnx" #f " is missing"); return 1; }
  EACH(FIND)
  loaded = 1; return 0;
}

const void *nw_recognizer(int whisper, const char *encoder, const char *decoder, const char *joiner, const char *tokens, const char *language, int threads) {
  SherpaOnnxOfflineRecognizerConfig c; memset(&c, 0, sizeof c);
  c.feat_config.sample_rate = 16000; c.feat_config.feature_dim = 80;
  c.model_config.tokens = tokens; c.model_config.num_threads = threads; c.model_config.provider = "cpu"; c.decoding_method = "greedy_search";
  if (whisper) {
    c.model_config.whisper.encoder = encoder; c.model_config.whisper.decoder = decoder; c.model_config.whisper.language = language; c.model_config.whisper.task = "transcribe";
  } else {
    c.model_config.transducer.encoder = encoder; c.model_config.transducer.decoder = decoder; c.model_config.transducer.joiner = joiner; c.model_config.model_type = "nemo_transducer";
  }
  return pCreateOfflineRecognizer(&c);
}
void nw_recognizer_free(const void *r) { pDestroyOfflineRecognizer(r); }

typedef void (*nw_text)(void *ctx, const char *text, const char *const *tokens, const float *times, int count);
void nw_decode(const void *r, const float *samples, int n, nw_text give, void *ctx) {
  const SherpaOnnxOfflineStream *s = pCreateOfflineStream(r); if (!s) return;
  pAcceptWaveformOffline(s, 16000, samples, n); pDecodeOfflineStream(r, s);
  const SherpaOnnxOfflineRecognizerResult *o = pGetOfflineStreamResult(s);
  if (o) { give(ctx, o->text ? o->text : "", o->tokens_arr, o->timestamps, o->tokens_arr && o->timestamps ? o->count : 0); pDestroyOfflineRecognizerResult(o); }
  pDestroyOfflineStream(s);
}

const void *nw_vad(const char *model) {
  SherpaOnnxVadModelConfig c; memset(&c, 0, sizeof c);
  c.silero_vad.model = model; c.silero_vad.threshold = 0.5f; c.silero_vad.min_silence_duration = 0.5f; c.silero_vad.min_speech_duration = 0.2f; c.silero_vad.window_size = 512; c.silero_vad.max_speech_duration = 15.0f;
  c.sample_rate = 16000; c.num_threads = 1; c.provider = "cpu";
  return pCreateVoiceActivityDetector(&c, 60);
}
void nw_vad_free(const void *v) { pDestroyVoiceActivityDetector(v); }
void nw_vad_feed(const void *v, const float *s, int n) { pVoiceActivityDetectorAcceptWaveform(v, s, n); }
int nw_vad_speaking(const void *v) { return pVoiceActivityDetectorDetected(v); }
void nw_vad_flush(const void *v) { pVoiceActivityDetectorFlush(v); }
typedef void (*nw_speech)(void *ctx, int start, const float *samples, int n);
int nw_vad_next(const void *v, nw_speech give, void *ctx) {
  if (pVoiceActivityDetectorEmpty(v)) return 0;
  const SherpaOnnxSpeechSegment *s = pVoiceActivityDetectorFront(v);
  if (s) { give(ctx, s->start, s->samples, s->n); pDestroySpeechSegment(s); }
  pVoiceActivityDetectorPop(v); return 1;
}
