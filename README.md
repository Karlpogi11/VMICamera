# VMI Camera — iOS SwiftUI App

Local-only camera app for VMI inspections. Auto-names and organizes files into folders.

---

## Xcode Setup

### 1. Create the project
- Xcode → **File > New > Project**
- Choose **iOS → App**
- Product Name: `VMICamera`
- Interface: `SwiftUI` | Language: `Swift`
- Uncheck "Include Tests"

### 2. Add all Swift files
Drag these into the Xcode project navigator (check "Copy items if needed"):
- `VMICameraApp.swift`
- `VMISession.swift`
- `RootView.swift`
- `SetupView.swift`
- `CameraController.swift`
- `CameraPreview.swift`
- `CameraView.swift`
- `FilesView.swift`

### 3. Add Info.plist entries
In Xcode, select `Info.plist` → add these keys:
- `NSCameraUsageDescription` → "VMI Camera needs camera access..."
- `NSMicrophoneUsageDescription` → "VMI Camera needs microphone..."

Or replace the auto-generated Info.plist with the one provided.

### 4. Signing
- Select your project → **Signing & Capabilities**
- Set your **Team** (your Apple ID)
- Bundle ID: `com.yourname.VMICamera`

### 5. Run on your iPhone
- Connect iPhone via USB → select it as the run target
- `Cmd + R`
- On iPhone: **Settings → General → VPN & Device Management** → Trust your Apple ID

---

## How It Works

### Setup Screen
1. Enter **AR / Reference Number** (e.g. `20012345`)
2. Pick or create **date**
3. Select or create **Parent Folder** (e.g. `PMG`)
4. Select or create **User Subfolder** (e.g. `Karl`)
5. Tap **Start Capture**

### Camera Screen
- **Photo mode**: tap shutter → saves as `20012345_05-09-26_1.jpg`, `_2.jpg`, etc.
- **Video mode**: tap to start/stop recording → saves as `.mp4`
- **Pinch** to zoom
- **Flash** toggle (auto/on/off)
- **Flip** camera (front/back)
- **Thumbnail** (bottom left) → tap to see all captured files
- **×** button → end session, return to setup

### File Location
All files saved to:
`Files app → On My iPhone → VMICamera → PMG → Karl → 20012345_05-09-26_1.jpg`

Accessible via **Files app → Browse → On My iPhone → VMICamera**

---

## Folder Management
- Parent folders and user subfolders are **remembered** across sessions
- Tap **+** to add new ones
- Swipe to delete saved folders from the list
