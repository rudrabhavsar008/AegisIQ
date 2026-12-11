# AegisIQ — Complete Setup & Deployment Guide

This guide covers the step-by-step process to clone, configure, and run the **AegisIQ** IoT Smart Campus Attendance & Access Control System.

---

## Prerequisites

Before starting, make sure you have the following installed on your machine:

- **Git** (for cloning the repository)
- **Flutter SDK** (`>= 3.2.0`) & **Android Studio / VS Code**
- **Firebase CLI** (`npm install -g firebase-tools`) & **FlutterFire CLI** (`dart pub global activate flutterfire_cli`)
- **VS Code with PlatformIO Extension** (or **Arduino IDE** with ESP32 board support)
- **Hardware Components:**
  - 1x ESP32 DevKit V1
  - 2x MFRC522 RFID Readers (13.56 MHz)
  - 2x SG90/MG996R Servo Motors
  - 2x Green LEDs, 2x Red LEDs, 2x Active Buzzers, and Jumper Wires

---

## Step 1: Clone the Repository

Open your terminal or command prompt and clone the repository to your local machine:

```bash
git clone https://github.com/YOUR_USERNAME/AegisIQ.git
cd AegisIQ
```

---

## Step 2: Firebase Project & Backend Setup

1. **Create a Firebase Project:**
   - Go to the [Firebase Console](https://console.firebase.google.com/) and click **Add project**.
   - Enter a project name (e.g., `aegisiq-campus`) and complete the setup wizard.

2. **Configure Authentication:**
   - Navigate to **Build → Authentication → Sign-in method**.
   - Enable **Email/Password** (used for both operator login and the ESP32 hardware service account).
   - Enable **Google** (select a project support email and save).
   - Go to the **Users** tab and click **Add user** to create a dedicated service account for your ESP32 board (e.g., `edge-node@yourdomain.com` with a strong password). Keep these credentials handy for Step 4.

3. **Initialize Cloud Firestore & Security Rules:**
   - Navigate to **Build → Firestore Database** and click **Create database** (start in production mode).
   - Login to Firebase CLI from your project root and deploy the included security rules:

```bash
firebase login
firebase init firestore
# Select your newly created Firebase project and accept 'firestore.rules' as the rules file
firebase deploy --only firestore:rules
```

---

## Step 3: Flutter Mobile App Configuration

Because sensitive Firebase keys are excluded from version control, you need to link your own Firebase apps:

1. **Generate Firebase Config Files:**
   Run the FlutterFire CLI inside the project root:

```bash
flutterfire configure
```

   - Select your Firebase project and target platforms (Android / iOS).
   - This automatically generates `lib/firebase_options.dart`, `android/app/google-services.json`, and `ios/Runner/GoogleService-Info.plist`.
   *(Alternatively, copy `lib/firebase_options.dart.example` to `lib/firebase_options.dart` and manually paste your API keys from the Firebase Project Settings.)*

2. **Configure Google Sign-In SHA-1 (Android):**
   - Get your debug SHA-1 fingerprint:

```bash
cd android
./gradlew signingReport
cd ..
```

   - Copy the `SHA1` key under `Variant: debug` and add it in **Firebase Console → Project Settings → Your Android App → Add fingerprint**.

3. **Install Dependencies & Run the App:**

```bash
flutter pub get
flutter run
```

---

## Step 4: ESP32 Hardware Wiring & Firmware Setup

### 1. Hardware Wiring

Both MFRC522 readers share the standard ESP32 VSPI bus (`SCK = GPIO 18`, `MISO = GPIO 19`, `MOSI = GPIO 23`, `3.3V`, `GND`). Wire the remaining pins as follows:

| Peripheral | Gate 1 (Entry/Main) | Gate 2 (Exit/Secondary) |
| :--- | :--- | :--- |
| **RFID SDA (CS)** | GPIO 5 | GPIO 15 |
| **RFID RST** | GPIO 4 | GPIO 27 |
| **Servo Signal** | GPIO 16 | GPIO 32 |
| **Green LED (+)** | GPIO 22 | GPIO 33 |
| **Red LED (+)** | GPIO 17 | GPIO 25 |
| **Buzzer (+)** | GPIO 21 | GPIO 26 |

> **Note:** Power the servo motors using an external 5V supply sharing a common `GND` with the ESP32 to avoid voltage drops.

### 2. Firmware Credentials & Flashing

1. Navigate to the firmware include folder and create your local `secrets.h` file from the template:

```bash
cp firmware/include/secrets.h.example firmware/include/secrets.h
```

2. Open `firmware/include/secrets.h` and fill in your project details:

```cpp
#define FIREBASE_PROJECT_ID "your-firebase-project-id"
#define FIREBASE_API_KEY "your-firebase-web-api-key"
#define FIREBASE_EMAIL "edge-node@yourdomain.com"
#define FIREBASE_PASSWORD "your-edge-account-password"
```

3. Open the `firmware/` folder in **VS Code (PlatformIO)** or **Arduino IDE**.
4. Ensure the following libraries are installed:
   - **MFRC522** by GithubCommunity
   - **ArduinoJson (v7+)** by Benoit Blanchon
   - **NimBLE-Arduino** by h2zero
   - **ESP32Servo** by Kevin Harrington
5. Connect your ESP32 DevKit V1 via USB and upload `src/main.cpp`.

---

## Step 5: Terminal Provisioning & First Scan

1. **Power On:** When the ESP32 boots for the first time without saved Wi-Fi credentials, both green LEDs will blink continuously (BLE Provisioning Mode).
2. **Pair via Mobile App:**
   - Open the AegisIQ app and log in with your operator account.
   - Go to the **Profile** tab and tap **Pair New Terminal**.
   - Select your terminal (`AEGIS-XXXXXX`), enter your 2.4 GHz Wi-Fi SSID and password, and submit.
3. **Ready for Operation:** Once connected, the terminal claims ownership under your account, syncs the NTP clock, turns off the blinking LEDs, and begins listening for RFID card taps.
4. **Enrolling Cards:** Tap any unregistered RFID card on Gate 1 or Gate 2. It will log as `DENIED` in the app's live feed—tap the log entry and select **Quick Enroll** to assign a student profile to that card UID.