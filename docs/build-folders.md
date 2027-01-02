# Build folders that Sweep suggests

Sweep suggests a build folder only when its contents show which tool wrote it, the project is quiet (no work for 30 days), has nothing uncommitted, and the folder is not tracked by git. The tools recognized so far are Xcode, Swift Package Manager, Cargo, Next.js, CocoaPods and Python.

## Gradle: left out

Gradle's `build` folder is not suggested. This is the last row of #223 and was researched, not built.

What was checked:

- Gradle writes its output into `build/`: compiled classes, `tmp`, reports, test results and, for Android projects, `outputs/apk` and `outputs/bundle`.
- Release APK and AAB files are written to the same folder as debug output. Their contents are signed, but nothing in the folder records whether the file was uploaded to a store or kept elsewhere.
- Gradle does not write a marker file at the top of `build/` comparable to `CACHEDIR.TAG` (Cargo) or `BUILD_ID` (Next.js).
- Dependency locking is optional in Gradle (`gradle.lockfile`, enabled per project), so a build is not always repeatable from a lockfile, which the other tools require.

Conclusion: there is no safe evidence that a Gradle `build` folder holds no store release. The issue says to leave the tool out in that case. This was checked from Gradle's documentation and the Android Gradle Plugin's output layout (via web search), not by building a real Gradle project; a future part could revisit it with a locked project and a check of `outputs/` for store artifacts.

## App Store edition

Not checked in this part. Folders inside granted folders have not been verified in the App Store build; see the Cargo, Next.js, CocoaPods and Python parts for the test coverage, which runs in the default edition only.
