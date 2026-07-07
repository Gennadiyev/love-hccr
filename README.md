# love-hccr

A mobile LÖVE dictation game with an offline handwritten Chinese character recognizer. The checkpoint, labels, fonts, and Android native runtime pieces are included directly in this repository.

The model recognizes the GB2312 level-1 vocabulary in `model/labels.txt` and expects one handwritten character at a time.

## Repository Layout

```text
main.lua                       LÖVE game entry point
conf.lua                       LÖVE game configuration
lib/                           game code, including the Lua FFI recognizer
questions/                     bundled dictation question bank
assets/fonts/Kaiti.ttf         handwriting/display font
assets/fonts/Cubic_11.ttf      game UI font
model/hccr_full_int8.onnx      int8 handwritten character model
model/labels.txt               class index to character mapping
native/android/hccr.c          small C ABI over ONNX Runtime
native/android/arm64-v8a/      prebuilt Android shared libraries
```

## Android Game Packaging

For a LÖVE Android embed build, put the game files at the root of the LÖVE asset bundle and put the native libraries in the Android `jniLibs` folder:

```text
app/src/embed/assets/main.lua
app/src/embed/assets/conf.lua
app/src/embed/assets/lib/...
app/src/embed/assets/model/hccr_full_int8.onnx
app/src/embed/assets/model/labels.txt
app/src/embed/assets/assets/fonts/Kaiti.ttf
app/src/embed/assets/assets/fonts/Cubic_11.ttf
app/src/embed/jniLibs/arm64-v8a/libhccr.so
app/src/embed/jniLibs/arm64-v8a/libonnxruntime.so
```

`lib/recognizer.lua` loads `libonnxruntime.so`, loads `libhccr.so`, reads `model/hccr_full_int8.onnx` from the LÖVE asset filesystem, and calls the recognizer through LuaJIT FFI.

## Use The Model On Mobile

The mobile runtime has a small C interface in `native/android/hccr.c`:

```c
int hccr_init(const void* model_data, size_t model_len);
int hccr_classify(const float* img96x96, int k, int* out_idx, float* out_scores);
int hccr_num_classes(void);
const char* hccr_last_error(void);
```

Call flow:

1. Load `model/hccr_full_int8.onnx` into memory.
2. Call `hccr_init(model_bytes, model_length)` once.
3. Convert one handwritten character to a `96 * 96` float buffer.
4. Call `hccr_classify(img, k, out_idx, out_scores)`.
5. Map each returned index through `model/labels.txt`.

Input format:

```text
shape: 1 x 96 x 96 x 1, passed as 9216 row-major floats
ink: 255.0
background: 0.0
preprocess: crop to ink bounding box, pad to square, scale into 88x88, add a 4 px border
```

The game implementation of this preprocessing is in `lib/ink.lua` (`toImageData`). The Lua FFI caller is in `lib/recognizer.lua`.

## Android App Integration

For a non-LÖVE Android app, place the native libraries here:

```text
app/src/main/jniLibs/arm64-v8a/libhccr.so
app/src/main/jniLibs/arm64-v8a/libonnxruntime.so
```

Place the model and labels in your app assets or raw resources:

```text
model/hccr_full_int8.onnx
model/labels.txt
```

Then expose `hccr_init` and `hccr_classify` from your JNI layer. A minimal native call shape looks like this:

```c
#include <jni.h>
#include <stdlib.h>

int hccr_init(const void* model_data, size_t model_len);
int hccr_classify(const float* img96x96, int k, int* out_idx, float* out_scores);
const char* hccr_last_error(void);

JNIEXPORT jint JNICALL
Java_com_example_hccr_Hccr_nativeInit(JNIEnv* env, jclass cls, jbyteArray model) {
    jsize len = (*env)->GetArrayLength(env, model);
    jbyte* bytes = (*env)->GetByteArrayElements(env, model, NULL);
    int rc = hccr_init(bytes, (size_t)len);
    (*env)->ReleaseByteArrayElements(env, model, bytes, JNI_ABORT);
    return rc;
}

JNIEXPORT jint JNICALL
Java_com_example_hccr_Hccr_nativeClassify(JNIEnv* env, jclass cls,
                                          jfloatArray image,
                                          jintArray outIdx,
                                          jfloatArray outScores,
                                          jint k) {
    jfloat* img = (*env)->GetFloatArrayElements(env, image, NULL);
    jint* idx = (*env)->GetIntArrayElements(env, outIdx, NULL);
    jfloat* scores = (*env)->GetFloatArrayElements(env, outScores, NULL);

    int n = hccr_classify(img, k, idx, scores);

    (*env)->ReleaseFloatArrayElements(env, image, img, JNI_ABORT);
    (*env)->ReleaseIntArrayElements(env, outIdx, idx, 0);
    (*env)->ReleaseFloatArrayElements(env, outScores, scores, 0);
    return n;
}
```

Load the libraries before calling JNI methods:

```kotlin
System.loadLibrary("onnxruntime")
System.loadLibrary("hccr")
```

## Compile `libhccr.so`

The checked-in shared libraries are under `native/android/arm64-v8a/`. To rebuild them:

```sh
cd native/android
export ANDROID_NDK_HOME=/path/to/android-ndk
./build_libhccr_android.sh
```

The script downloads the ONNX Runtime Android AAR, extracts the headers and `libonnxruntime.so`, compiles `hccr.c`, and writes:

```text
native/android/arm64-v8a/libhccr.so
native/android/arm64-v8a/libonnxruntime.so
```

Optional knobs:

```sh
API=23 ORT_VERSION=1.27.0 ./build_libhccr_android.sh
```

## Licenses

The recognizer checkpoint is derived from Melnyk-Net, licensed under MIT; see `licenses/Melnyk-Net-MIT.txt`. ONNX Runtime is distributed by Microsoft under MIT; see `licenses/ONNX-Runtime-MIT.txt`.
