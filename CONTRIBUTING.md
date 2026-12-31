# Contributing to Hand Lens

For a bug, please include a short reproduction and the status shown by Hand Lens. For a gesture change, explain which hand controls the action and how the user cancels it.

## Development

1. Create a branch from main. Read the [source map](docs/architecture.md).
2. Run `zsh scripts/build.command` on Apple Silicon with Apple Command Line Tools installed. The output is under `build/`.
3. Run `"./build/Hand Lens.app/Contents/MacOS/HandLens" --self-test`. The tests use generated inputs and intercepted mouse events. They need no camera or mouse permissions.
4. Add a regression case under Tests for behavior changes and call it from SelfTests.swift. Update documentation and the changelog as needed.

For input changes, check real hardware when available. Test both steering modes, losing a hand mid-drag, Escape, hiding the preview and restarting the camera. Report what you tested and what remains unverified. Do not commit camera recordings or generated builds.

## Maintainer release checklist

- Set the version and build in Resources/Info.plist. Add a matching version section to CHANGELOG.md.
- Run `zsh scripts/package.zsh v1.8.3` with the intended version tag. This builds, tests, extracts, verifies and checksums the download.
- For local development, set HAND_LENS_SIGN_IDENTITY to a consistent signing identity if available. GitHub builds use ad hoc signing.
- After verifying main, push an annotated tag matching the version. GitHub Actions builds the tagged source and publishes the ZIP and SHA-256 file under Releases. Check both assets. Do not move an existing release tag.

If GitHub skips a tag event, rerun **Build and test** on main. Publication requires the tagged source, resources, tests and build scripts to match. An existing release is left intact.
