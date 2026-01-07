# ExecTracker - Setup & Build Guide

## Prerequisites

1. **Flutter SDK** (3.16.0 or higher)
   ```bash
   # Check version
   flutter --version

   # Install from https://flutter.dev/docs/get-started/install
   ```

2. **Android Studio** (with Android SDK 34)
   - Install Android SDK via SDK Manager
   - Install Android SDK Build-Tools
   - Accept licenses: `flutter doctor --android-licenses`

3. **Java JDK 17**
   ```bash
   java -version
   ```

---

## Step 1: Configure Salesforce Connected App

### Create Connected App in Salesforce:

1. Go to **Setup** > **Apps** > **App Manager**
2. Click **New Connected App**
3. Fill in:
   - **Connected App Name**: ExecTracker Mobile
   - **API Name**: ExecTracker_Mobile
   - **Contact Email**: your-email@company.com

4. **Enable OAuth Settings**:
   - Check "Enable OAuth Settings"
   - **Callback URL**: `exectracker://oauth-callback`
   - **Selected OAuth Scopes**:
     - Access the identity URL service (id)
     - Perform requests at any time (refresh_token, offline_access)
     - Access and manage your data (api)

5. Click **Save** (wait 2-10 minutes for activation)

6. Click **Manage Consumer Details**:
   - Copy the **Consumer Key**
   - Copy the **Consumer Secret**

### Update App Configuration:

Edit `lib/services/auth_service.dart` and replace:

```dart
static const String clientId = 'YOUR_CONSUMER_KEY_HERE';
static const String clientSecret = 'YOUR_CONSUMER_SECRET_HERE';
```

Or update `lib/config/salesforce_config.dart` with your values.

---

## Step 2: Create Keystore for Release APK

```bash
# Create a keystore (run once)
keytool -genkey -v -keystore ~/exec-tracker-key.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias exec-tracker

# Remember the passwords you set!
```

Create `android/key.properties`:

```properties
storePassword=YOUR_KEYSTORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=exec-tracker
storeFile=/path/to/exec-tracker-key.jks
```

**IMPORTANT**: Never commit `key.properties` to version control!

---

## Step 3: Build the APK

```bash
# Navigate to project directory
cd LocationTrackingMobileApp

# Get dependencies
flutter pub get

# Build release APK
flutter build apk --release

# The APK will be at:
# build/app/outputs/flutter-apk/app-release.apk
```

### Alternative: Build Debug APK (for testing)

```bash
flutter build apk --debug
# Output: build/app/outputs/flutter-apk/app-debug.apk
```

---

## Step 4: Install on Device

### Option A: ADB Install
```bash
# Enable USB debugging on device
# Connect device via USB

adb install build/app/outputs/flutter-apk/app-release.apk
```

### Option B: Direct APK Transfer
1. Copy the APK to the device (USB, cloud storage, etc.)
2. Open the APK on the device
3. Allow "Install from unknown sources" when prompted
4. Complete installation

---

## Step 5: Post-Installation Setup

### On First Launch:

1. **Grant Permissions**:
   - Location: "Allow all the time" (REQUIRED for background tracking)
   - Notifications: Allow (for foreground service)

2. **Disable Battery Optimization**:
   - Go to Settings > Apps > ExecTracker
   - Battery > Unrestricted
   - OR use the in-app button to open settings

3. **Login to Salesforce**:
   - Tap "Login with Salesforce"
   - Enter Salesforce credentials
   - Authorize the app

4. **Enable Tracking**:
   - Toggle the tracking switch ON
   - Verify the status shows "ACTIVE"

---

## Troubleshooting

### App Not Tracking in Background

1. Ensure "Location: Allow all the time" is enabled
2. Disable battery optimization for the app
3. Check if the notification shows "ExecTracker Active"

### Login Fails

1. Verify Connected App is activated (wait 10 mins after creation)
2. Check Consumer Key/Secret are correct
3. Ensure Callback URL matches exactly: `exectracker://oauth-callback`

### Sync Fails

1. Check internet connectivity
2. Verify Salesforce session is active
3. Check the Apex REST endpoint is deployed and accessible

### Device-Specific Issues

**Samsung Devices**: Disable "Put unused apps to sleep" in Device Care
**Xiaomi/MIUI**: Enable "Autostart" for ExecTracker
**Huawei/EMUI**: Add to "Protected Apps"
**OnePlus**: Disable "Optimize" in Battery settings

---

## Architecture Overview

```
lib/
├── main.dart                 # App entry point
├── config/
│   └── salesforce_config.dart # Salesforce settings
├── database/
│   └── database_helper.dart   # SQLite operations
├── models/
│   └── location_record.dart   # Data model
├── providers/
│   └── app_state_provider.dart # State management
├── screens/
│   └── home_screen.dart       # Main UI
├── services/
│   ├── auth_service.dart      # OAuth 2.0
│   ├── location_service.dart  # GPS + Background
│   └── sync_service.dart      # API sync
└── utils/
    └── battery_optimization_helper.dart
```

---

## Security Notes

1. **Never commit** `key.properties` or keystores
2. **Never commit** actual Salesforce credentials
3. Use `.gitignore` to exclude sensitive files
4. Consider using environment variables for CI/CD
