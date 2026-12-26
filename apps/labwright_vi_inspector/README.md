# labwright_vi_inspector

Flutter-based clean-room VI viewer. Supports the full gamut of RSRC files (`.vi`, `.ctl`, etc.) as well as LabVIEW project files. 

## Features
- A hex viewer so you can see under the hood how the format works
- Block diagram viewing that is faithful to the original
- A built-in search tool for finding and loading a variety of open-source VI's
- And more

## Running Locally

```sh
cd apps/labwright_vi_inspector
flutter pub get
flutter run -d linux  # (or -d macos / -d windows / -d chrome)
flutter analyze
flutter test
```

## Roadmap

- [x] Hex viewers
- [ ] IN PROGRESS: Block diagram viewing
  - [ ] IN PROGRESS (near) Pixel perfect rendering
  - [ ] IN PROGRESS sub-vi traversal
  - [ ] equivalent bundled `<vilib>`
- [ ] Front panel viewing
- [ ] Both of the above but from a `.lvproj` perspective
- [ ] Block diagram editing
- [ ] Front panel editing

## Trademarks

LabVIEW™ is a trademark of National Instruments. Neither Labwright, nor any software programs
or other goods or services offered by Labwright, are affiliated with, endorsed by, or sponsored
by National Instruments. This app is not an NI product.

## License
BSD-3-Clause.
