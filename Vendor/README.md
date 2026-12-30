# ONNX Runtime for iOS

The static framework comes from Microsoft's [Microsoft.ML.OnnxRuntime 1.30.0](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.30.0).
Vavy links the matching iOS or Simulator slice at build time. The app includes the MIT
license and third-party notices in `Vavy/Resources/Speech/VieNeuNotices.txt`.

To reproduce the framework on macOS, use a fresh temporary directory and run

```sh
curl -fLSs https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.30.0/microsoft.ml.onnxruntime.1.30.0.nupkg -o ort.zip
echo "30df119bd9164eaa187666d93147448fdd4a9a1a3caf83f1505daf7af2d1c5d2  ort.zip" | shasum -a 256 -c -
unzip -p ort.zip runtimes/ios/native/onnxruntime.xcframework.zip > ios.zip
unzip ios.zip 'onnxruntime.xcframework/Info.plist' 'onnxruntime.xcframework/ios-arm64/*' 'onnxruntime.xcframework/ios-arm64_x86_64-simulator/*'
plutil -remove AvailableLibraries.2 onnxruntime.xcframework/Info.plist
```

Copy the resulting `onnxruntime.xcframework` directory here. Only the unused Mac Catalyst
slice is omitted. When updating versions, check the slice order and refresh the notices
from the NuGet archive's `LICENSE` and `ThirdPartyNotices.txt`.
