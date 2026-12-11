# AegisIQ — Automated Edge Gate Identification System with Intelligent Queuing

**AegisIQ** is an IoT-based dual-gate attendance and access control platform built using **ESP32**, **MFRC522 RFID readers**, **Firebase**, and a **Flutter** companion mobile application.

The system handles physical gate actuation, offline card verification, and intelligent log queuing at the edge while syncing live telemetry, session durations, and student rosters to the mobile app.

---

## Key Features

- **Dual-Gate Hardware Control:** Single ESP32 DevKit V1 drives two independent RFID readers, servo barriers, status LEDs, and buzzers over a shared VSPI bus.
- **Offline-First Edge Execution & Intelligent Queuing:** Stores student UIDs (`/students.json`) and queues offline scan logs (`/offline_logs.txt`) on internal SPIFFS flash. Automatically calibrates timestamps via NTP and flushes queued logs once Wi-Fi reconnects.
- **BLE Provisioning & Wi-Fi Reconfiguration:** Ephemeral NimBLE GATT service allows pairing new terminals or updating Wi-Fi credentials without erasing local student data. Bluetooth RAM is reclaimed immediately after provisioning.
- **Multi-Card Debounce:** 10-slot circular ring buffer prevents duplicate scans within a 60-second window per gate without blocking the other gate.
- **Role-Based Access Control (RBAC):** Supports primary terminal owners (`ownerUid`) and delegated operators (`authorizedViewers`) via Firestore Security Rules.
- **Quick Enrollment & Session Pairing:** Unregistered card taps (`DENIED`) can be enrolled directly from the mobile app, retroactively resolving past scan logs in an atomic batch write.

---

## Hardware Pinout (ESP32 DevKit V1)

Both MFRC522 readers share the standard VSPI bus (`SCK = GPIO 18`, `MISO = GPIO 19`, `MOSI = GPIO 23`).

| Component               | Gate 1 Pin | Gate 2 Pin | Notes                                             |
| :---------------------- | :--------: | :--------: | :------------------------------------------------ |
| **RFID SDA (CS)**       |   GPIO 5   |  GPIO 15   | SPI Chip Select                                   |
| **RFID RST**            |   GPIO 4   |  GPIO 27   | Hardware Reset                                    |
| **Servo Barrier**       |  GPIO 16   |  GPIO 32   | 50Hz PWM (0° Closed, 90° Open)                    |
| **Green LED (Granted)** |  GPIO 22   |  GPIO 33   | Active HIGH pulse                                 |
| **Red LED (Denied)**    |  GPIO 17   |  GPIO 25   | Active HIGH alert                                 |
| **Buzzer**              |  GPIO 21   |  GPIO 26   | Active HIGH on unauthorized tap                   |
| **BOOT Button**         |   GPIO 0   |     —      | Hold 2s: BLE Wi-Fi Setup / Hold 6s: Factory Reset |

---

## Project Structure

```text
AegisIQ/
├── android/                  # Android native configuration & manifest
├── firmware/                 # PlatformIO / Arduino C++ source for ESP32
│   ├── include/
│   │   └── secrets.h.example # Template for Firebase edge credentials
│   └── src/
│       └── main.cpp          # Core state machine, SPIFFS, BLE & RFID logic
├── lib/                      # Flutter application source (Riverpod architecture)
│   ├── firebase_options.dart.example
│   └── src/
│       ├── features/         # Auth, Home, Dashboard, Profile & Student Directory UI
│       ├── models/           # AccessLog, UserProfile & ClaimToken models
│       ├── providers/        # Riverpod state notifiers & Firestore streams
│       ├── services/         # BLE, Auth, CSV Export & Local Cache services
│       └── utils/            # Session pairing engine & form validators
├── firestore.rules           # Role-based Firestore security rules
├── SETUP_GUIDE.md            # Step-by-step installation & deployment guide
└── pubspec.yaml              # Flutter dependencies
```
