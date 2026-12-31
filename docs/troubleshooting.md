# Troubleshooting Hand Lens

## The camera sees my hand but the pointer stays still

Look at the status line first.

| Status | What to do |
| --- | --- |
| Mouse access required | Choose **Mouse access…** and allow the running copy. See below if it already appears enabled. |
| Return to Hand Lens | Bring the app window to the foreground to finish the pending request. |
| Hand preview | Select **Hand control**. Preview alone cannot move the pointer. |
| Checking hand identity | Separate your hands and keep your palms in view. Use **Swap labels** if left and right are reversed. |
| Open fingers | Spread your thumb and index finger until you see **Ready**, then pinch. |
| Ready | Touch the tips of your thumb and index finger. If the status never changes to **Pinched**, try **Easy** sensitivity. |
| Pinched | Move the entire hand sideways while keeping the fingertips together. Check pointer speed. |

## Mouse access after an update

An older local build can appear enabled while the current one lacks access. macOS ties [ad hoc signatures to specific builds](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/).

1. Choose **Show this app** to find the exact copy running.
2. Open **Mouse access…** and locate Hand Lens in Privacy & Security.
3. If a stale entry is enabled, remove only that Hand Lens entry. Add the current copy and authorize it.
4. Return to the app. If prompted by macOS, quit and reopen it.

## Camera or preview is blank

Check camera permission under Privacy & Security → Camera. Enable **Show preview** and bring the window into view. Stop and restart the camera if necessary. Hiding the preview leaves the camera active.

## Verify a download

For the original 1.8.3 download linked in the README, run this command in your download folder.

```sh
echo "b3d5940f80cef2aaa00d0aa4ae20ce75bde843d69a0dbf0d9b44d940f5d9fa23  Hand Lens.app.zip" | shasum -a 256 -c -
```

For [GitHub Releases](https://github.com/VahidTaghiyev/Mac-Hand-Control/releases), download both the versioned ZIP and its matching .sha256 file. In that directory, substitute your version for 1.8.3.

```sh
shasum -a 256 -c Hand-Lens-1.8.3-arm64.zip.sha256
```

Expect an OK result. A matching checksum confirms file integrity. It does not establish Apple notarization.

## Diagnostics

Run the installed executable from Terminal to see aggregate timing and frame counts.

```sh
"/Applications/Hand Lens.app/Contents/MacOS/HandLens" --diagnostics
```

When reporting an issue, share the app version, macOS version, selected mode, status text and steps to reproduce it. Leave out video, face images and personal file paths.
