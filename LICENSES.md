# RecognizeMe Component Licenses (`LICENSES.md`)

RecognizeMe uses a **per-component licensing model** (an aggregate of independent source code, runtime-loaded machine learning weights, and reference UI/audio assets). No single license blankets the entire repository.

> **Overall Distribution Notice (Non-Commercial Only)**  
> Because prebuilt releases and full-repository builds bundle two **non-commercial research** face/anti-spoofing model weights, **the combined RecognizeMe-piano release (`.app` / `.prefPane`) is strictly restricted to personal, educational, and non-commercial research use**.  
> All Swift, Python, Shell, workflow source code, and clean-room icon/ring visuals added in this fork are licensed under `GPL-3.0-only`. All 7 upstream `All Rights Reserved` UI/audio/icon archive paths have been permanently removed from this fork. Anyone forking the codebase for commercial use **must remove and replace** both model weight packages below.

---

## Path-by-Path License Index

| Repository Path | Applicable License | Provenance & Redistribution Terms |
|---|---|---|
| `RecognizeMe/**/*.swift` (excluding asset catalogs/icons)<br>`RecognizeMeSettings/*.swift`<br>`RecognizeMeShared/*.swift`<br>`Packaging/**/*.{sh,swift,py}`<br>`Tools/**/*.{swift,py,sh}` | **`GPL-3.0-only`** ([LICENSE](LICENSE)) | Original application, preference pane, pipeline, packaging, and verification source code copyright © 2026 Ryo (`RyouDYFZ`). |
| `Models/AntiSpoofLiveness/AntiSpoofLiveness.mlpackage/`<br>`Models/AntiSpoofLiveness/AntiSpoofLiveness_fp32.mlpackage/`<br>`Models/AntiSpoofLiveness/manifest.json` | **Custom Non-Commercial Research License** ([Models/AntiSpoofLiveness/LICENSE](Models/AntiSpoofLiveness/LICENSE)) + `Apache-2.0` architecture notice | **Not GPL-3.0.** Fine-tuned on **CelebA-Spoof** (`ZhangYuanhan-AI/CelebA-Spoof`, non-commercial research only) from **ImageNet-1K** pretrained `tf_efficientnetv2_b0.in1k` via `timm` (`Ross Wightman` / `Google LLC`, `Apache-2.0`). Commercial use is prohibited. |
| `Models/AntiSpoofLiveness/scripts/*.py` | **`GPL-3.0-only`** ([Models/AntiSpoofLiveness/scripts/LICENSE](Models/AntiSpoofLiveness/scripts/LICENSE)) | Model training, calibration, export, and evaluation scripts (`eval_minifasnet.py` interfaces with external `Silent-Face-Anti-Spoofing`, `Apache-2.0`). |
| `Resources/Models/FacePrintArcFace.mlmodelc/`<br>`Resources/Models/calibration_lut.json` | **MIT** (architecture code) + **WebFace4M Academic / Non-Commercial Terms** (weights) ([Resources/Models/LICENSE.md](Resources/Models/LICENSE.md)) | **Not GPL-3.0.** Converted from [`minchul/cvlface_adaface_ir50_webface4m`](https://huggingface.co/minchul/cvlface_adaface_ir50_webface4m) ([`mk-minchul/CVLface`](https://github.com/mk-minchul/CVLface), `MIT License`, Copyright © 2022 Minchul Kim; trained on **WebFace4M / WebFace260M** under academic non-commercial terms). Commercial use of these weights is prohibited. |
| `RecognizeMe/Assets.xcassets/RecognizeMe.appiconset/`<br>`RecognizeMeSettings/Icons/PianoFaceID.icns`<br>`Packaging/generate_piano_faceid_icon.py` | **`GPL-3.0-only`** ([LICENSE](LICENSE)) | Clean-room procedurally generated green gradient squircle + Face ID wireframe icons created specifically for this fork. Zero third-party assets. |
| `RecognizeMeShared/Localizable.xcstrings`<br>`RecognizeMe/InfoPlist.xcstrings` | **Mixed: Original/Rewritten (`GPL-3.0-only`) + Verbatim System UI Terms (Rights Reserved by Apple Inc.)** | Security-sensitive descriptions are original or rewritten; verbatim macOS/iOS UI labels and enrollment guidance prompts remain the property of Apple Inc. and are excluded from GPL-3.0 relicensing. RecognizeMe is not affiliated with or endorsed by Apple Inc. |
| `Sparkle.framework` (Swift Package Dependency: `sparkle-project/Sparkle`) | **`MIT` + Bundled BSD/MIT/zlib Notices** ([Resources/Licenses/Sparkle-LICENSE.txt](Resources/Licenses/Sparkle-LICENSE.txt)) | Embedded macOS software update framework (<https://github.com/sparkle-project/Sparkle>); GPL-3.0 compatible permissive license. |
| `Resources/Licenses/` | Bundled license texts & notices | Shipped inside `RecognizeMe.app/Contents/Resources/Licenses/` in release packages. |
