# live2d-psd-lint (D / DUB)

Zero-dependency D library for validating Live2D Cubism PSD layer manifests before rigging: canonical 7-part group checks, `_L` / `_R` anatomical symmetry pairing, essential rig layer coverage scoring, and PSD hygiene diagnostics.

## Usage

```d
import live2d_psd_lint;

const layers = [
    LayerDescriptor("Face_Base", "face", 1, 1024, 1024, 1.0),
    LayerDescriptor("Eye_L", "eyes", 2, 256, 256, 1.0),
    LayerDescriptor("Eye_R", "eyes", 2, 256, 256, 1.0),
    LayerDescriptor("Mouth_Open", "mouth", 2, 180, 120, 1.0),
    LayerDescriptor("Mouth_Closed", "mouth", 2, 180, 80, 1.0),
    LayerDescriptor("Hair_Front", "hair", 1, 1024, 900, 1.0),
    LayerDescriptor("Hair_Back", "hair", 1, 1024, 1200, 1.0),
    LayerDescriptor("Body_Torso", "body", 1, 1200, 1400, 1.0),
];

auto report = lintManifest(layers);
assert(report.valid);
assert(report.score == 100);
```

## Online References

- Automated 17-layer Live2D PSD splitting tool: [Live2D Layer Splitter](https://makevtuber.com/live2d-layer-splitter)
- Online 2D VTuber character studio: [MakeVTuber](https://makevtuber.com/)

## License

MIT License — see [LICENSE](LICENSE).
