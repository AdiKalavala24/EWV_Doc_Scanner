AI enhanced document scanner for mobile (iOS/Android)

  Mobile_Document_Scanner/
  ├── pubspec.yaml              # Flutter package + file_picker dep
  ├── analysis_options.yaml
  ├── lib/main.dart             # Flutter UI: pick file → invoke method channel → show text
  ├── setup.sh                  # Mac bootstrap script (this turn)
  ├── tool/ios_runner/          # staged native files
  │   ├── AppDelegate.swift     # wires docscanner/vision MethodChannel
  │   ├── DocAnalyzer.swift     # rewritten Vision/ANE backend
  │   └── InfoPlistAdditions.plist
  ├── ios/                      # old SwiftPM stub — setup.sh cleans this up
  └── shared/, android/         # untouched

  On Mac

  ./setup.sh
  open ios/Runner.xcworkspace

  run on simulator. The script is idempotent — re-run it after a flutter clean and it'll skip the steps already done.

  A couple of caveats worth flagging

  - Simulator vs ANE. The Apple Neural Engine is hardware that doesn't exist on simulators, so on the iOS 26.3 sim Vision will fall back to CPU/GPU. Recognition still works correctly —
   just slower than it'll be on a real iPhone. Plan to test on a device when you want to validate the ANE path specifically.
  - flutter create will also (re)write ios/Runner/Info.plist, the launch storyboard, and Assets.xcassets. The script only overwrites AppDelegate.swift and adds DocAnalyzer.swift after
  that, so the rest of Flutter's scaffold stays canonical.
  - First Xcode build will prompt you to pick a development team for code signing. Simulator builds don't strictly require it, but Xcode sometimes nags — set it once in the Runner
  target's Signing & Capabilities tab.

  If pod install complains about the deployment target on first run, it's almost always because a pod requires iOS 18+; bump IOS_DEPLOYMENT_TARGET at the top of setup.sh to "18.0" and
  re-run.

