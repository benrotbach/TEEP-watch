# TEEP for Apple Watch

An early prototype of a watch app for [TEEP](https://teepapp.com/), a Hebrew training planner. It shows gym mode on the wrist: the set, the rest and the end of the workout.

- The iPhone app shows teepapp.com and passes today's workout to the watch. The sets come back the same way. Everything stays on the two devices; there is no server.
- The workout in the tests and pictures is invented.
- Every push checks the rules of the workout. Builds started by hand on a Mac in the cloud (`codemagic.yaml`) go through a whole workout and a whole run on a simulated Apple Watch Ultra, and save pictures of the screens.
- The Xcode project is made from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

All rights reserved.
