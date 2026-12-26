# What Notewake for Windows is built on

Included in the download:
- sherpa-onnx 1.13.8, Apache 2.0, https://github.com/k2-fsa/sherpa-onnx
- ONNX Runtime, MIT, https://github.com/microsoft/onnxruntime
- WebView2Loader.dll, Microsoft WebView2 SDK license (BSD style), https://www.nuget.org/packages/Microsoft.Web.WebView2
- Tauri and other Rust crates, MIT or Apache 2.0 (Symphonia: MPL 2.0), listed in Cargo.lock

Downloaded only when you choose a speech model:
- Parakeet TDT 0.6B v3 by NVIDIA, CC BY 4.0, https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3, converted to int8 ONNX by the sherpa-onnx project
- Whisper base.en and small by OpenAI, MIT, https://github.com/openai/whisper, converted by the sherpa-onnx project
- Silero VAD, MIT, https://github.com/snakers4/silero-vad
