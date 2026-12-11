#include <Arduino.h>
#include <SPI.h>
#include <MFRC522.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include <NimBLEDevice.h>
#include <ESP32Servo.h>
#include "esp_bt.h"
#include "FS.h"
#include "SPIFFS.h"
#include <time.h>
#include <vector>
#include "soc/soc.h"
#include "soc/rtc_cntl_reg.h"
#include "secrets.h"

// ==========================================
// 1. PIN DEFINITIONS & HARDWARE ROUTING
// ==========================================
// Shared Hardware VSPI Bus: SCK=18, MISO=19, MOSI=23
#define NUM_READERS 2

// --- GATE 1 HARDWARE PINS ---
#define SS_1_PIN 5          // Reader 1 Chip Select
#define RST_1_PIN 4         // Reader 1 Reset
#define PIN_SERVO_GATE_1 16 // Gate 1 Servo PWM (RX2)
#define PIN_LED_GREEN_1 22  // Gate 1 Green LED (Granted)
#define PIN_LED_RED_1 17    // Gate 1 Red LED (Denied) (TX2)
#define PIN_BUZZER_1 21     // Gate 1 Buzzer Alert

// --- GATE 2 HARDWARE PINS ---
#define SS_2_PIN 15         // Reader 2 Chip Select
#define RST_2_PIN 27        // Reader 2 Reset
#define PIN_SERVO_GATE_2 32 // Gate 2 Servo PWM (D32)
#define PIN_LED_GREEN_2 33  // Gate 2 Green LED (Granted) (D33)
#define PIN_LED_RED_2 25    // Gate 2 Red LED (Denied) (D25)
#define PIN_BUZZER_2 26     // Gate 2 Buzzer Alert (D26)

// System Control
#define PIN_BOOT_BTN 0 // On-Board BOOT Button

// Timings & Limits
#define WIFI_RECONFIG_HOLD_MS 2000    // 2s hold: Enter BLE Wi-Fi Setup
#define RESET_HOLD_TIME_MS 6000       // 6s hold: Full Factory Wipe
#define CARD_DEBOUNCE_TIME_MS 60000   // 60-second card debounce window
#define WIFI_CONNECT_TIMEOUT_MS 12000 // 12-second Wi-Fi connection timeout
#define STUDENT_SYNC_INTERVAL 300000  // Poll Firestore every 5 minutes
#define GATE_OPEN_DURATION_MS 3500    // Gate stays open 3.5 seconds
#define DEBOUNCE_CACHE_SIZE 10        // Multi-card ring buffer capacity

// Servo Angles
#define SERVO_ANGLE_CLOSED 0
#define SERVO_ANGLE_OPEN 90

// ==========================================
// 2. NVS & BLE GATT SERVICE DEFINITIONS
// ==========================================
#define NVS_NAMESPACE "aegis"
#define NVS_KEY_SSID "wifi_ssid"
#define NVS_KEY_PASS "wifi_pass"
#define NVS_KEY_DEVICE_ID "device_id"
#define NVS_KEY_OWNER_UID "owner_uid"
#define NVS_KEY_CLAIM_TOK "claim_token"

#define SERVICE_UUID_PROVISIONING "AE615100-0001-1000-8000-00805F9B34FB"
#define CHAR_UUID_CREDENTIAL_WRITE "AE615101-0001-1000-8000-00805F9B34FB"
#define CHAR_UUID_STATUS_NOTIFY "AE615102-0001-1000-8000-00805F9B34FB"

// Firebase Endpoint Construction from secrets.h
const String FIREBASE_BASE_URL = "https://firestore.googleapis.com/v1/projects/" + String(FIREBASE_PROJECT_ID) + "/databases/(default)/documents";
String firebaseIdToken = "";

// Auth Expiration Tracking (50-minute renewal)
unsigned long lastAuthTime = 0;
const unsigned long AUTH_REFRESH_INTERVAL = 50 * 60 * 1000UL;

// Real-Time Clock Sync Status Flag
bool g_isTimeSynced = false;

// ==========================================
// 3. HARDWARE INSTANCES & DATA STRUCTURES
// ==========================================
enum SystemState
{
    STATE_UNPROVISIONED_BLE,
    STATE_CONNECTING_WIFI,
    STATE_OPERATIONAL_LOOP,
    STATE_FACTORY_RESETTING
};

volatile SystemState currentState = STATE_UNPROVISIONED_BLE;

Preferences preferences;

Servo gateServo1;
Servo gateServo2;

MFRC522 mfrc522[NUM_READERS] = {
    MFRC522(SS_1_PIN, RST_1_PIN),
    MFRC522(SS_2_PIN, RST_2_PIN)};

struct Student
{
    String uid;
    String name;
    String enrollment;
    String department;
    int semester;
    bool isInside;
};

std::vector<Student> g_studentDB;

const char *LOG_FILE = "/offline_logs.txt";
const char *STUDENTS_FILE = "/students.json";

String g_deviceId = "";
String g_ownerUid = "";
String g_wifiSSID = "";
String g_wifiPass = "";
String g_claimToken = "";

// Gate-Isolated Multi-Card Debounce Ring Buffer
struct DebounceRecord
{
    String uid;
    uint8_t gateIndex;
    unsigned long timestamp;
};

DebounceRecord g_debounceHistory[DEBOUNCE_CACHE_SIZE];
uint8_t g_debounceHead = 0;

NimBLEServer *pBleServer = nullptr;
NimBLECharacteristic *pNotifyChar = nullptr;
bool bleClientConnected = false;
bool credentialsReceived = false;

enum GateFeedbackState
{
    FB_IDLE,
    FB_GRANTED_PULSE,
    FB_DENIED_ALERT
};

GateFeedbackState gate1FeedbackState = FB_IDLE;
unsigned long gate1FeedbackTimer = 0;

GateFeedbackState gate2FeedbackState = FB_IDLE;
unsigned long gate2FeedbackTimer = 0;

unsigned long lastBleBlinkTime = 0;
bool bleBlinkState = false;

enum GateServoState
{
    SERVO_CLOSED,
    SERVO_HOLDING_OPEN
};

GateServoState gate1ServoState = SERVO_CLOSED;
unsigned long gate1ServoTimer = 0;

GateServoState gate2ServoState = SERVO_CLOSED;
unsigned long gate2ServoTimer = 0;

// Forward Declarations
bool authenticateFirebase();
bool syncStudentsFromCloud();
void saveLogLocally(const String &jsonPayload);

// ==========================================
// 4. DEBOUNCE RING BUFFER LOGIC
// ==========================================
bool isScanDebounced(const String &uid, uint8_t gateIndex)
{
    unsigned long now = millis();
    for (uint8_t i = 0; i < DEBOUNCE_CACHE_SIZE; i++)
    {
        if (g_debounceHistory[i].uid.length() > 0 &&
            g_debounceHistory[i].uid == uid &&
            g_debounceHistory[i].gateIndex == gateIndex)
        {
            if (now - g_debounceHistory[i].timestamp < CARD_DEBOUNCE_TIME_MS)
            {
                return true;
            }
        }
    }

    g_debounceHistory[g_debounceHead].uid = uid;
    g_debounceHistory[g_debounceHead].gateIndex = gateIndex;
    g_debounceHistory[g_debounceHead].timestamp = now;
    g_debounceHead = (g_debounceHead + 1) % DEBOUNCE_CACHE_SIZE;
    return false;
}

// ==========================================
// 5. NON-BLOCKING DUAL SERVO CONTROLLER
// ==========================================
void openGateBarrier(uint8_t gateIndex)
{
    if (gateIndex == 0)
    {
        gateServo1.write(SERVO_ANGLE_OPEN);
        gate1ServoState = SERVO_HOLDING_OPEN;
        gate1ServoTimer = millis();
        Serial.println("[ACTUATOR] Gate 1 Barrier OPENED (90 deg).");
    }
    else if (gateIndex == 1)
    {
        gateServo2.write(SERVO_ANGLE_OPEN);
        gate2ServoState = SERVO_HOLDING_OPEN;
        gate2ServoTimer = millis();
        Serial.println("[ACTUATOR] Gate 2 Barrier OPENED (90 deg).");
    }
}

void updateGateBarriers()
{
    unsigned long now = millis();

    if (gate1ServoState == SERVO_HOLDING_OPEN && (now - gate1ServoTimer >= GATE_OPEN_DURATION_MS))
    {
        gateServo1.write(SERVO_ANGLE_CLOSED);
        gate1ServoState = SERVO_CLOSED;
        Serial.println("[ACTUATOR] Gate 1 Barrier CLOSED (0 deg).");
    }

    if (gate2ServoState == SERVO_HOLDING_OPEN && (now - gate2ServoTimer >= GATE_OPEN_DURATION_MS))
    {
        gateServo2.write(SERVO_ANGLE_CLOSED);
        gate2ServoState = SERVO_CLOSED;
        Serial.println("[ACTUATOR] Gate 2 Barrier CLOSED (0 deg).");
    }
}

// ==========================================
// 6. ISOLATED SENSORY FEEDBACK (PER GATE)
// ==========================================
void triggerGateFeedback(uint8_t gateIndex, bool accessGranted)
{
    if (gateIndex == 0)
    {
        if (accessGranted)
        {
            digitalWrite(PIN_BUZZER_1, LOW);
            digitalWrite(PIN_LED_GREEN_1, HIGH);
            digitalWrite(PIN_LED_RED_1, LOW);
            gate1FeedbackState = FB_GRANTED_PULSE;
            gate1FeedbackTimer = millis();
            openGateBarrier(0);
        }
        else
        {
            digitalWrite(PIN_LED_GREEN_1, LOW);
            digitalWrite(PIN_LED_RED_1, HIGH);
            digitalWrite(PIN_BUZZER_1, HIGH);
            gate1FeedbackState = FB_DENIED_ALERT;
            gate1FeedbackTimer = millis();
        }
    }
    else if (gateIndex == 1)
    {
        if (accessGranted)
        {
            digitalWrite(PIN_BUZZER_2, LOW);
            digitalWrite(PIN_LED_GREEN_2, HIGH);
            digitalWrite(PIN_LED_RED_2, LOW);
            gate2FeedbackState = FB_GRANTED_PULSE;
            gate2FeedbackTimer = millis();
            openGateBarrier(1);
        }
        else
        {
            digitalWrite(PIN_LED_GREEN_2, LOW);
            digitalWrite(PIN_LED_RED_2, HIGH);
            digitalWrite(PIN_BUZZER_2, HIGH);
            gate2FeedbackState = FB_DENIED_ALERT;
            gate2FeedbackTimer = millis();
        }
    }
}

void triggerErrorAlert(uint8_t gateIndex)
{
    if (gateIndex == 0)
    {
        digitalWrite(PIN_LED_GREEN_1, LOW);
        digitalWrite(PIN_LED_RED_1, HIGH);
        digitalWrite(PIN_BUZZER_1, HIGH);
        gate1FeedbackState = FB_DENIED_ALERT;
        gate1FeedbackTimer = millis();
    }
    else
    {
        digitalWrite(PIN_LED_GREEN_2, LOW);
        digitalWrite(PIN_LED_RED_2, HIGH);
        digitalWrite(PIN_BUZZER_2, HIGH);
        gate2FeedbackState = FB_DENIED_ALERT;
        gate2FeedbackTimer = millis();
    }
}

void updateFeedbackSystem()
{
    unsigned long now = millis();

    switch (gate1FeedbackState)
    {
    case FB_GRANTED_PULSE:
        digitalWrite(PIN_BUZZER_1, LOW);
        if (now - gate1FeedbackTimer >= 500)
        {
            digitalWrite(PIN_LED_GREEN_1, LOW);
            gate1FeedbackState = FB_IDLE;
        }
        break;

    case FB_DENIED_ALERT:
        if (now - gate1FeedbackTimer >= 450)
        {
            digitalWrite(PIN_BUZZER_1, LOW);
            digitalWrite(PIN_LED_RED_1, LOW);
            gate1FeedbackState = FB_IDLE;
        }
        break;

    case FB_IDLE:
    default:
        digitalWrite(PIN_BUZZER_1, LOW);
        break;
    }

    switch (gate2FeedbackState)
    {
    case FB_GRANTED_PULSE:
        digitalWrite(PIN_BUZZER_2, LOW);
        if (now - gate2FeedbackTimer >= 500)
        {
            digitalWrite(PIN_LED_GREEN_2, LOW);
            gate2FeedbackState = FB_IDLE;
        }
        break;

    case FB_DENIED_ALERT:
        if (now - gate2FeedbackTimer >= 450)
        {
            digitalWrite(PIN_BUZZER_2, LOW);
            digitalWrite(PIN_LED_RED_2, LOW);
            gate2FeedbackState = FB_IDLE;
        }
        break;

    case FB_IDLE:
    default:
        digitalWrite(PIN_BUZZER_2, LOW);
        break;
    }
}

// ==========================================
// 7. HELPER FUNCTIONS
// ==========================================
String formatIso8601FromEpoch(time_t epochTime)
{
    struct tm timeinfo;
    gmtime_r(&epochTime, &timeinfo);
    char buf[30];
    strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &timeinfo);
    return String(buf);
}

String getIso8601UtcTimestamp()
{
    if (!g_isTimeSynced)
    {
        return "";
    }
    time_t now = time(nullptr);
    return formatIso8601FromEpoch(now);
}

String cleanUID(String raw)
{
    String clean = "";
    for (size_t i = 0; i < raw.length(); i++)
    {
        char c = raw.charAt(i);
        if (c != ' ' && c != ':' && c != '-')
        {
            c = (char)toupper(c);
            if (c == 'O')
                c = '0';
            clean += c;
        }
    }
    return clean;
}

String computeDeviceId()
{
    uint8_t mac[6];
    WiFi.macAddress(mac);
    char idBuf[18];
    snprintf(idBuf, sizeof(idBuf), "AEGIS-%02X%02X%02X", mac[3], mac[4], mac[5]);
    return String(idBuf);
}

// ==========================================
// 8. LOCAL FLASH STORAGE (SPIFFS)
// ==========================================
bool saveStudentDBToFlash()
{
    File file = SPIFFS.open(STUDENTS_FILE, FILE_WRITE);
    if (!file)
    {
        Serial.println("[STORAGE] Error opening /students.json for writing.");
        return false;
    }

    JsonDocument doc;
    JsonArray arr = doc.to<JsonArray>();

    for (const auto &s : g_studentDB)
    {
        JsonObject obj = arr.add<JsonObject>();
        obj["uid"] = s.uid;
        obj["name"] = s.name;
        obj["enrollment"] = s.enrollment;
        obj["department"] = s.department;
        obj["sem"] = s.semester;
        obj["isInside"] = s.isInside;
    }

    if (serializeJson(doc, file) == 0)
    {
        Serial.println("[STORAGE] Error writing student JSON to SPIFFS.");
        file.close();
        return false;
    }

    file.close();
    Serial.printf("[STORAGE] Committed %d students to local SPIFFS flash.\n", g_studentDB.size());
    return true;
}

void loadStudentDBFromFlash()
{
    g_studentDB.clear();

    if (!SPIFFS.exists(STUDENTS_FILE))
    {
        Serial.println("[STORAGE] /students.json missing. Initializing empty cache...");
        saveStudentDBToFlash();
        return;
    }

    File file = SPIFFS.open(STUDENTS_FILE, FILE_READ);
    if (!file || file.size() == 0)
    {
        if (file)
            file.close();
        saveStudentDBToFlash();
        return;
    }

    JsonDocument doc;
    DeserializationError err = deserializeJson(doc, file);
    file.close();

    if (err)
    {
        Serial.printf("[STORAGE] Parse error: %s. Re-initializing cache.\n", err.c_str());
        saveStudentDBToFlash();
        return;
    }

    JsonArray arr = doc.as<JsonArray>();
    if (!arr.isNull() && arr.size() > 0)
    {
        for (JsonObject obj : arr)
        {
            Student s;
            s.uid = obj["uid"].as<String>();
            s.name = obj["name"].as<String>();
            s.enrollment = obj["enrollment"].as<String>();
            s.department = obj["department"].as<String>();

            if (obj["sem"].is<int>())
            {
                s.semester = obj["sem"].as<int>();
            }
            else if (obj["semester"].is<int>())
            {
                s.semester = obj["semester"].as<int>();
            }
            else
            {
                s.semester = 0;
            }

            s.isInside = obj["isInside"].as<bool>();
            s.uid.trim();
            s.uid.toUpperCase();
            g_studentDB.push_back(s);
        }
    }

    Serial.printf("[STORAGE] Active students loaded into RAM: %d\n", g_studentDB.size());
}

// ==========================================
// 9. BLE PROVISIONING ENGINE
// ==========================================
void sendBleStatus(const char *status, int statusCode, const String &details = "")
{
    if (pNotifyChar != nullptr && bleClientConnected)
    {
        JsonDocument doc;
        doc["status"] = status;
        doc["code"] = statusCode;
        if (details.length() > 0)
        {
            doc["details"] = details;
        }
        String outJson;
        serializeJson(doc, outJson);
        pNotifyChar->setValue((uint8_t *)outJson.c_str(), outJson.length());
        pNotifyChar->notify();
    }
}

class ServerCallbacks : public NimBLEServerCallbacks
{
    void onConnect(NimBLEServer *pServer) override
    {
        bleClientConnected = true;
        Serial.println("[BLE] Mobile client connected.");
    }

    void onDisconnect(NimBLEServer *pServer) override
    {
        bleClientConnected = false;
        Serial.println("[BLE] Mobile client disconnected.");
    }
};

class ProvisioningCallbacks : public NimBLECharacteristicCallbacks
{
    void onWrite(NimBLECharacteristic *pCharacteristic) override
    {
        std::string rxData = pCharacteristic->getValue();
        if (rxData.empty())
            return;

        Serial.printf("[BLE] Received %d bytes payload.\n", rxData.length());

        JsonDocument doc;
        DeserializationError err = deserializeJson(doc, rxData.c_str());
        if (err)
        {
            sendBleStatus("ERR_JSON_PARSE", 400);
            return;
        }

        if (!doc["wifi_ssid"].is<const char *>())
        {
            sendBleStatus("ERR_INVALID_SCHEMA", 422);
            return;
        }

        g_wifiSSID = doc["wifi_ssid"].as<String>();
        g_wifiPass = doc["wifi_pass"].is<const char *>() ? doc["wifi_pass"].as<String>() : "";

        if (doc["owner_uid"].is<const char *>())
        {
            g_ownerUid = doc["owner_uid"].as<String>();
        }
        if (doc["claim_token"].is<const char *>())
        {
            g_claimToken = doc["claim_token"].as<String>();
        }

        sendBleStatus("CONNECTING_WIFI", 102);
        credentialsReceived = true;
    }
};

static ServerCallbacks g_serverCallbacks;
static ProvisioningCallbacks g_provisioningCallbacks;

void startBleProvisioningServer()
{
    Serial.println("[BLE] Initializing Ephemeral Provisioning Service...");

    NimBLEDevice::init(g_deviceId.c_str());
    NimBLEDevice::setPower(ESP_PWR_LVL_P9);

    pBleServer = NimBLEDevice::createServer();
    pBleServer->setCallbacks(&g_serverCallbacks);

    NimBLEService *pService = pBleServer->createService(SERVICE_UUID_PROVISIONING);

    NimBLECharacteristic *pWriteChar = pService->createCharacteristic(
        CHAR_UUID_CREDENTIAL_WRITE,
        NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
    pWriteChar->setCallbacks(&g_provisioningCallbacks);

    pNotifyChar = pService->createCharacteristic(
        CHAR_UUID_STATUS_NOTIFY,
        NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY);

    pService->start();

    NimBLEAdvertising *pAdvertising = NimBLEDevice::getAdvertising();
    pAdvertising->addServiceUUID(SERVICE_UUID_PROVISIONING);
    pAdvertising->setName(g_deviceId.c_str());
    pAdvertising->setScanResponse(true);
    pAdvertising->setMinPreferred(0x06);
    pAdvertising->start();

    Serial.printf("[BLE] Advertising setup beacon: %s\n", g_deviceId.c_str());
}

void shutdownBleAndReclaimRAM()
{
    Serial.println("[BLE] Tearing down BLE stack...");
    if (pBleServer != nullptr)
    {
        NimBLEDevice::deinit(true);
        pBleServer = nullptr;
        pNotifyChar = nullptr;
    }
    esp_err_t err = esp_bt_controller_mem_release(ESP_BT_MODE_BTDM);
    if (err == ESP_OK)
    {
        Serial.printf("[SYSTEM] BTDM heap reclaimed. Free Heap: %d bytes\n", ESP.getFreeHeap());
    }
}

// ==========================================
// 10. NVS PERSISTENCE OPERATIONS
// ==========================================
bool loadStoredCredentials()
{
    preferences.begin(NVS_NAMESPACE, true);
    g_wifiSSID = preferences.getString(NVS_KEY_SSID, "");
    g_wifiPass = preferences.getString(NVS_KEY_PASS, "");
    g_ownerUid = preferences.getString(NVS_KEY_OWNER_UID, "");

    String storedDevId = preferences.getString(NVS_KEY_DEVICE_ID, "");
    if (storedDevId.length() > 0)
    {
        g_deviceId = storedDevId;
    }
    else if (g_deviceId.length() == 0)
    {
        g_deviceId = computeDeviceId();
    }

    preferences.end();
    return (g_wifiSSID.length() > 0 && g_ownerUid.length() > 0);
}

void commitCredentialsToNVS()
{
    preferences.begin(NVS_NAMESPACE, false);
    preferences.putString(NVS_KEY_SSID, g_wifiSSID);
    preferences.putString(NVS_KEY_PASS, g_wifiPass);
    preferences.putString(NVS_KEY_OWNER_UID, g_ownerUid);
    preferences.putString(NVS_KEY_DEVICE_ID, g_deviceId);
    preferences.putString(NVS_KEY_CLAIM_TOK, g_claimToken);
    preferences.end();
    Serial.println("[NVS] Credentials committed to flash.");
}

void executeFactoryReset()
{
    currentState = STATE_FACTORY_RESETTING;
    Serial.println("\n[FACTORY RESET] BOOT button held >6s! Clearing NVS & flash...");

    preferences.begin(NVS_NAMESPACE, false);
    preferences.clear();
    preferences.end();

    if (SPIFFS.exists(LOG_FILE))
        SPIFFS.remove(LOG_FILE);
    if (SPIFFS.exists(STUDENTS_FILE))
        SPIFFS.remove(STUDENTS_FILE);

    for (int i = 0; i < 15; i++)
    {
        digitalWrite(PIN_LED_GREEN_1, !digitalRead(PIN_LED_GREEN_1));
        digitalWrite(PIN_LED_RED_1, !digitalRead(PIN_LED_RED_1));
        digitalWrite(PIN_LED_GREEN_2, !digitalRead(PIN_LED_GREEN_2));
        digitalWrite(PIN_LED_RED_2, !digitalRead(PIN_LED_RED_2));
        digitalWrite(PIN_BUZZER_1, HIGH);
        digitalWrite(PIN_BUZZER_2, HIGH);
        delay(40);
        digitalWrite(PIN_BUZZER_1, LOW);
        digitalWrite(PIN_BUZZER_2, LOW);
        delay(40);
    }
    digitalWrite(PIN_LED_GREEN_1, LOW);
    digitalWrite(PIN_LED_RED_1, LOW);
    digitalWrite(PIN_LED_GREEN_2, LOW);
    digitalWrite(PIN_LED_RED_2, LOW);

    Serial.println("[FACTORY RESET] Device reset complete. Rebooting...");
    ESP.restart();
}

// ==========================================
// 11. NETWORKING, OFFLINE LOGS & FIRESTORE
// ==========================================
void saveLogLocally(const String &jsonPayload)
{
    File file = SPIFFS.open(LOG_FILE, FILE_APPEND);
    if (!file)
    {
        Serial.println("[SPIFFS] Error opening log file for offline storage.");
        return;
    }
    file.println(jsonPayload);
    file.close();
    Serial.println("[STORAGE] Log saved locally in SPIFFS.");
}

void syncOfflineLogs()
{
    if (!SPIFFS.exists(LOG_FILE) || !g_isTimeSynced)
        return;

    File file = SPIFFS.open(LOG_FILE, FILE_READ);
    if (!file || file.size() == 0)
    {
        if (file)
            file.close();
        return;
    }

    Serial.println("\n[SYNC] Found offline logs. Calibrating real timestamps & syncing...");
    bool allSynced = true;
    String scopedLogUrl = FIREBASE_BASE_URL + "/devices/" + g_deviceId + "/logs";

    time_t currentEpoch = time(nullptr);
    unsigned long currentMillis = millis();

    while (file.available())
    {
        String logLine = file.readStringUntil('\n');
        logLine.trim();

        if (logLine.length() > 0)
        {
            JsonDocument doc;
            DeserializationError err = deserializeJson(doc, logLine);
            if (err)
                continue;

            if (doc["meta"]["synced"].as<bool>() == false)
            {
                unsigned long tapMillis = doc["meta"]["bootMillis"].as<unsigned long>();
                unsigned long deltaMs = (currentMillis >= tapMillis) ? (currentMillis - tapMillis) : 0;
                time_t realTapEpoch = currentEpoch - (deltaMs / 1000UL);

                doc["fields"]["timestamp"]["timestampValue"] = formatIso8601FromEpoch(realTapEpoch);
            }

            doc.remove("meta");

            String finalPayload;
            serializeJson(doc, finalPayload);

            WiFiClientSecure localSecureClient;
            localSecureClient.setInsecure();

            HTTPClient http;
            http.setReuse(false);
            http.begin(localSecureClient, scopedLogUrl);
            http.addHeader("Content-Type", "application/json");
            http.addHeader("Authorization", "Bearer " + firebaseIdToken);

            int httpResponseCode = http.POST(finalPayload);

            if (httpResponseCode == 200)
            {
                Serial.println(" -> Synced calibrated offline log to Cloud!");
            }
            else
            {
                Serial.printf("[SYNC] Push Failed (Code: %d). Keeping backlog.\n", httpResponseCode);
                allSynced = false;
                http.end();
                break;
            }
            http.end();
            delay(100);
        }
    }
    file.close();

    if (allSynced)
    {
        SPIFFS.remove(LOG_FILE);
        Serial.println("[SYNC] All offline logs synced and cleared from SPIFFS.\n");
    }
}

bool authenticateFirebase()
{
    if (WiFi.status() != WL_CONNECTED)
        return false;

    Serial.print("[AUTH] Authenticating with Firebase...");
    WiFiClientSecure authClient;
    authClient.setInsecure();
    authClient.setHandshakeTimeout(30000);

    String authUrl = "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=" + String(FIREBASE_API_KEY);
    String payload = "{\"email\":\"" + String(FIREBASE_EMAIL) + "\",\"password\":\"" + String(FIREBASE_PASSWORD) + "\",\"returnSecureToken\":true}";

    int attempts = 0;
    int httpCode = -1;
    HTTPClient http;

    while (attempts < 3 && httpCode <= 0)
    {
        if (attempts > 0)
        {
            delay(1000);
        }
        http.setReuse(false);
        http.begin(authClient, authUrl);
        http.addHeader("Content-Type", "application/json");
        httpCode = http.POST(payload);
        attempts++;
    }

    if (httpCode == 200)
    {
        String response = http.getString();
        JsonDocument doc;
        deserializeJson(doc, response);
        firebaseIdToken = doc["idToken"].as<String>();
        lastAuthTime = millis();
        Serial.println(" Success!");
        http.end();
        return true;
    }
    else
    {
        Serial.printf(" Failed! Code: %d\n", httpCode);
        http.end();
        return false;
    }
}

// ==========================================
// 12. DYNAMIC STUDENT CLOUD SYNC
// ==========================================
bool syncStudentsFromCloud()
{
    if (WiFi.status() != WL_CONNECTED)
        return false;

    if (millis() - lastAuthTime >= AUTH_REFRESH_INTERVAL || firebaseIdToken.length() == 0)
    {
        Serial.println("[SYNC] Token expired before sync. Refreshing...");
        if (!authenticateFirebase())
            return false;
    }

    WiFiClientSecure client;
    client.setInsecure();
    client.setHandshakeTimeout(15000);

    String url = FIREBASE_BASE_URL + "/devices/" + g_deviceId + "/students";

    HTTPClient http;
    http.setReuse(false);
    http.begin(client, url);
    http.addHeader("Authorization", "Bearer " + firebaseIdToken);

    int httpCode = http.GET();
    if (httpCode == 401 || httpCode == 403)
    {
        Serial.printf("[SYNC] Auth error (%d). Re-authenticating...\n", httpCode);
        http.end();
        if (authenticateFirebase())
        {
            http.begin(client, url);
            http.addHeader("Authorization", "Bearer " + firebaseIdToken);
            httpCode = http.GET();
        }
    }

    if (httpCode == 404)
    {
        http.end();
        return true;
    }

    if (httpCode != 200)
    {
        Serial.printf("[SYNC] Students fetch status: %d\n", httpCode);
        http.end();
        return false;
    }

    String response = http.getString();
    http.end();

    JsonDocument doc;
    DeserializationError err = deserializeJson(doc, response);
    if (err)
    {
        Serial.printf("[SYNC] JSON parse error: %s\n", err.c_str());
        return false;
    }

    JsonArray documents = doc["documents"].as<JsonArray>();
    if (documents.isNull() || documents.size() == 0)
    {
        return true;
    }

    bool hasUpdates = false;

    for (JsonObject docItem : documents)
    {
        JsonObject fields = docItem["fields"];

        String uid = "";
        if (fields["uid"]["stringValue"].is<const char *>())
        {
            uid = fields["uid"]["stringValue"].as<String>();
        }
        else if (fields["cardUid"]["stringValue"].is<const char *>())
        {
            uid = fields["cardUid"]["stringValue"].as<String>();
        }

        uid.trim();
        if (uid.length() == 0)
            continue;

        String cleanIncoming = cleanUID(uid);
        String newName = fields["name"]["stringValue"].as<String>();

        String newEnroll = "";
        if (fields["studentId"]["stringValue"].is<const char *>())
        {
            newEnroll = fields["studentId"]["stringValue"].as<String>();
        }
        else if (fields["enrollment"]["stringValue"].is<const char *>())
        {
            newEnroll = fields["enrollment"]["stringValue"].as<String>();
        }

        String newDept = fields["department"]["stringValue"].as<String>();

        int newSem = 0;
        if (fields["sem"]["integerValue"].is<const char *>())
        {
            newSem = fields["sem"]["integerValue"].as<int>();
        }
        else if (fields["semester"]["integerValue"].is<const char *>())
        {
            newSem = fields["semester"]["integerValue"].as<int>();
        }

        bool found = false;
        for (auto &existing : g_studentDB)
        {
            if (cleanUID(existing.uid).equalsIgnoreCase(cleanIncoming))
            {
                if (existing.name != newName || existing.enrollment != newEnroll || existing.semester != newSem)
                {
                    existing.name = newName;
                    existing.enrollment = newEnroll;
                    existing.department = newDept;
                    existing.semester = newSem;
                    hasUpdates = true;
                    Serial.printf("[SYNC] Updated Student: %s (%s, Sem: %d)\n", existing.name.c_str(), existing.uid.c_str(), existing.semester);
                }
                found = true;
                break;
            }
        }

        if (!found)
        {
            Student newStudent;
            newStudent.uid = uid;
            newStudent.name = newName;
            newStudent.enrollment = newEnroll;
            newStudent.department = newDept;
            newStudent.semester = newSem;
            newStudent.isInside = false;
            g_studentDB.push_back(newStudent);
            hasUpdates = true;
            Serial.printf("[SYNC] New Student Ingested: %s (%s, Enroll: %s, Sem: %d)\n",
                          newStudent.name.c_str(), uid.c_str(), newStudent.enrollment.c_str(), newStudent.semester);
        }
    }

    if (hasUpdates)
    {
        saveStudentDBToFlash();
    }
    return true;
}

// ==========================================
// 13. CLAIM TOKEN & WI-FI HANDSHAKE
// ==========================================
bool claimDeviceInFirestore()
{
    if (!authenticateFirebase())
        return false;

    WiFiClientSecure secureClient;
    secureClient.setInsecure();
    HTTPClient http;

    if (g_claimToken.length() > 0)
    {
        String tokenPatchUrl = FIREBASE_BASE_URL + "/claim_tokens/" + g_claimToken + "?updateMask.fieldPaths=status";
        JsonDocument tokenDoc;
        tokenDoc["fields"]["status"]["stringValue"] = "CLAIMED";
        String tokenJson;
        serializeJson(tokenDoc, tokenJson);

        http.setReuse(false);
        http.begin(secureClient, tokenPatchUrl);
        http.addHeader("Content-Type", "application/json");
        http.addHeader("Authorization", "Bearer " + firebaseIdToken);
        http.PATCH(tokenJson);
        http.end();
    }

    String devicePatchUrl = FIREBASE_BASE_URL + "/devices/" + g_deviceId + "?updateMask.fieldPaths=deviceId&updateMask.fieldPaths=ownerUid&updateMask.fieldPaths=isOnline";
    JsonDocument devDoc;
    devDoc["fields"]["deviceId"]["stringValue"] = g_deviceId;
    devDoc["fields"]["ownerUid"]["stringValue"] = g_ownerUid;
    devDoc["fields"]["isOnline"]["booleanValue"] = true;

    String devJson;
    serializeJson(devDoc, devJson);

    http.setReuse(false);
    http.begin(secureClient, devicePatchUrl);
    http.addHeader("Content-Type", "application/json");
    http.addHeader("Authorization", "Bearer " + firebaseIdToken);
    http.PATCH(devJson);
    http.end();

    return true;
}

bool syncNtpClock()
{
    configTime(0, 0, "pool.ntp.org", "time.google.com");
    time_t now = time(nullptr);
    unsigned long startNtp = millis();

    while (now < 1700000000 && (millis() - startNtp < 6000))
    {
        delay(200);
        now = time(nullptr);
    }

    if (now >= 1700000000)
    {
        g_isTimeSynced = true;
        Serial.println("[WIFI] NTP Time Synced Successfully.");
        return true;
    }
    Serial.println("[WIFI] Warning: NTP Time Sync timed out.");
    return false;
}

bool connectToWiFi(unsigned long timeoutMs)
{
    WiFi.disconnect(true);
    delay(100);
    WiFi.mode(WIFI_STA);
    WiFi.setTxPower(WIFI_POWER_11dBm); // Mitigate brownout spikes during RF TX
    WiFi.begin(g_wifiSSID.c_str(), g_wifiPass.c_str());

    Serial.printf("[WIFI] Connecting to '%s'...\n", g_wifiSSID.c_str());
    unsigned long startAttemptTime = millis();

    while (WiFi.status() != WL_CONNECTED && (millis() - startAttemptTime < timeoutMs))
    {
        if (digitalRead(PIN_BOOT_BTN) == LOW)
            return false;
        delay(250);
        Serial.print(".");
    }

    if (WiFi.status() == WL_CONNECTED)
    {
        Serial.printf("\n[WIFI] Connected! Assigned IP: %s\n", WiFi.localIP().toString().c_str());
        syncNtpClock();
        return true;
    }

    Serial.println("\n[WIFI] Connection Failed.");
    return false;
}

// ==========================================
// 14. LOG EMISSION WITH CALIBRATION & ISOLATED FEEDBACK
// ==========================================
void handleAccessEvent(String name, String enrollment, String dept, int sem, String action, String gateScanned, String uid, bool isRegistered, uint8_t readerIndex)
{
    triggerGateFeedback(readerIndex, isRegistered);

    if (isRegistered)
    {
        if (readerIndex == 0)
            digitalWrite(PIN_BUZZER_1, LOW);
        if (readerIndex == 1)
            digitalWrite(PIN_BUZZER_2, LOW);
    }

    unsigned long currentBootMillis = millis();
    String isoTimestamp = getIso8601UtcTimestamp();

    JsonDocument doc;
    doc["fields"]["name"]["stringValue"] = name;
    doc["fields"]["enrollment"]["stringValue"] = enrollment;
    doc["fields"]["department"]["stringValue"] = dept;
    doc["fields"]["sem"]["integerValue"] = sem;
    doc["fields"]["action"]["stringValue"] = action;
    doc["fields"]["status"]["stringValue"] = isRegistered ? "GRANTED" : "DENIED";
    doc["fields"]["gate"]["stringValue"] = gateScanned;
    doc["fields"]["uid"]["stringValue"] = uid;
    doc["fields"]["isRegistered"]["booleanValue"] = isRegistered;
    doc["fields"]["deviceId"]["stringValue"] = g_deviceId;
    doc["fields"]["ownerUid"]["stringValue"] = g_ownerUid;

    if (g_isTimeSynced && isoTimestamp.length() > 0)
    {
        doc["fields"]["timestamp"]["timestampValue"] = isoTimestamp;
        doc["meta"]["synced"] = true;
    }
    else
    {
        doc["fields"]["timestamp"]["timestampValue"] = "PENDING_CALIBRATION";
        doc["meta"]["synced"] = false;
        doc["meta"]["bootMillis"] = currentBootMillis;
    }

    String jsonString;
    serializeJson(doc, jsonString);

    Serial.println("\n==============================================");
    Serial.println("Gate Scanned : " + gateScanned);
    Serial.println("Action       : " + action);
    Serial.println("Scanned UID  : " + uid);
    Serial.println("Student Name : " + name);
    Serial.println("Status       : " + String(isRegistered ? "GRANTED" : "DENIED"));
    Serial.println("==============================================");

    if (WiFi.status() == WL_CONNECTED && g_isTimeSynced)
    {
        doc.remove("meta");
        String cloudPayload;
        serializeJson(doc, cloudPayload);

        if (millis() - lastAuthTime >= AUTH_REFRESH_INTERVAL || firebaseIdToken.length() == 0)
        {
            authenticateFirebase();
        }

        WiFiClientSecure localSecureClient;
        localSecureClient.setInsecure();

        String scopedLogUrl = FIREBASE_BASE_URL + "/devices/" + g_deviceId + "/logs";

        HTTPClient http;
        http.setReuse(false);
        http.begin(localSecureClient, scopedLogUrl);
        http.addHeader("Content-Type", "application/json");
        http.addHeader("Authorization", "Bearer " + firebaseIdToken);

        int httpResponseCode = http.POST(cloudPayload);

        if (httpResponseCode == 401 || httpResponseCode == 403)
        {
            http.end();
            if (authenticateFirebase())
            {
                http.begin(localSecureClient, scopedLogUrl);
                http.addHeader("Content-Type", "application/json");
                http.addHeader("Authorization", "Bearer " + firebaseIdToken);
                httpResponseCode = http.POST(cloudPayload);
            }
        }

        if (httpResponseCode == 200)
        {
            Serial.println("[FIREBASE] Published to Scoped Log: " + uid);
        }
        else
        {
            Serial.printf("[FIREBASE] Push Failed (%d). Buffering to SPIFFS...\n", httpResponseCode);
            saveLogLocally(jsonString);
            triggerErrorAlert(readerIndex);
        }
        http.end();
    }
    else
    {
        Serial.println("[OFFLINE] Buffering log to flash with relative timestamp...");
        saveLogLocally(jsonString);
    }

    if (isRegistered)
    {
        if (readerIndex == 0)
            digitalWrite(PIN_BUZZER_1, LOW);
        if (readerIndex == 1)
            digitalWrite(PIN_BUZZER_2, LOW);
    }
}

// ==========================================
// 15. SETUP & INITIALIZATION
// ==========================================
void setup()
{
    WRITE_PERI_REG(RTC_CNTL_BROWN_OUT_REG, 0);
    Serial.begin(115200);
    delay(500);

    pinMode(PIN_LED_GREEN_1, OUTPUT);
    pinMode(PIN_LED_RED_1, OUTPUT);
    pinMode(PIN_BUZZER_1, OUTPUT);

    pinMode(PIN_LED_GREEN_2, OUTPUT);
    pinMode(PIN_LED_RED_2, OUTPUT);
    pinMode(PIN_BUZZER_2, OUTPUT);

    pinMode(PIN_BOOT_BTN, INPUT_PULLUP);

    digitalWrite(PIN_LED_GREEN_1, LOW);
    digitalWrite(PIN_LED_RED_1, LOW);
    digitalWrite(PIN_BUZZER_1, LOW);

    digitalWrite(PIN_LED_GREEN_2, LOW);
    digitalWrite(PIN_LED_RED_2, LOW);
    digitalWrite(PIN_BUZZER_2, LOW);

    ESP32PWM::allocateTimer(0);
    ESP32PWM::allocateTimer(1);
    ESP32PWM::allocateTimer(2);
    ESP32PWM::allocateTimer(3);

    gateServo1.setPeriodHertz(50);
    gateServo1.attach(PIN_SERVO_GATE_1, 500, 2400);

    gateServo2.setPeriodHertz(50);
    gateServo2.attach(PIN_SERVO_GATE_2, 500, 2400);

    Serial.println("[ACTUATOR] Running Dual Gate Power-on Sweep Test...");
    gateServo1.write(SERVO_ANGLE_CLOSED);
    gateServo2.write(SERVO_ANGLE_CLOSED);
    delay(250);
    gateServo1.write(SERVO_ANGLE_OPEN);
    gateServo2.write(SERVO_ANGLE_OPEN);
    delay(400);
    gateServo1.write(SERVO_ANGLE_CLOSED);
    gateServo2.write(SERVO_ANGLE_CLOSED);
    delay(250);

    digitalWrite(PIN_LED_GREEN_1, HIGH);
    digitalWrite(PIN_LED_RED_1, HIGH);
    digitalWrite(PIN_LED_GREEN_2, HIGH);
    digitalWrite(PIN_LED_RED_2, HIGH);
    delay(120);
    digitalWrite(PIN_LED_GREEN_1, LOW);
    digitalWrite(PIN_LED_RED_1, LOW);
    digitalWrite(PIN_LED_GREEN_2, LOW);
    digitalWrite(PIN_LED_RED_2, LOW);

    g_deviceId = computeDeviceId();
    Serial.println("\n----------------------------------------------");
    Serial.printf("  AegisIQ Terminal Starting: %s\n", g_deviceId.c_str());
    Serial.println("----------------------------------------------");

    if (!SPIFFS.begin(true))
    {
        Serial.println("[SPIFFS] Mount Failed!");
    }
    else
    {
        Serial.println("[SPIFFS] Flash Storage Ready.");
    }

    loadStudentDBFromFlash();

    SPI.begin();

    for (uint8_t reader = 0; reader < NUM_READERS; reader++)
    {
        mfrc522[reader].PCD_Init();
        byte version = mfrc522[reader].PCD_ReadRegister(mfrc522[reader].VersionReg);
        Serial.printf("Reader %d [SS=GPIO %d, RST=GPIO %d] Firmware: 0x%02X\n",
                      reader + 1,
                      (reader == 0 ? SS_1_PIN : SS_2_PIN),
                      (reader == 0 ? RST_1_PIN : RST_2_PIN),
                      version);
    }

    if (loadStoredCredentials())
    {
        Serial.printf("[CONFIG] Found Credentials for '%s'\n", g_wifiSSID.c_str());
        currentState = STATE_CONNECTING_WIFI;
        if (connectToWiFi(WIFI_CONNECT_TIMEOUT_MS))
        {
            authenticateFirebase();
            syncOfflineLogs();
            syncStudentsFromCloud();

            digitalWrite(PIN_LED_GREEN_1, LOW);
            digitalWrite(PIN_LED_RED_1, LOW);
            digitalWrite(PIN_LED_GREEN_2, LOW);
            digitalWrite(PIN_LED_RED_2, LOW);

            currentState = STATE_OPERATIONAL_LOOP;
            Serial.println("[SYSTEM] Ready. All LEDs OFF. Waiting for card taps...");
            return;
        }
        else
        {
            Serial.println("[WIFI] Stored AP unreachable. Operating in Offline Mode...");
            digitalWrite(PIN_LED_GREEN_1, LOW);
            digitalWrite(PIN_LED_RED_1, LOW);
            digitalWrite(PIN_LED_GREEN_2, LOW);
            digitalWrite(PIN_LED_RED_2, LOW);
            currentState = STATE_OPERATIONAL_LOOP;
            return;
        }
    }

    currentState = STATE_UNPROVISIONED_BLE;
    startBleProvisioningServer();
}

// ==========================================
// 16. SUPERVISOR LOOP & BUTTON CONTROLS
// ==========================================
void loop()
{
    updateFeedbackSystem();
    updateGateBarriers();

    if (digitalRead(PIN_BOOT_BTN) == LOW)
    {
        unsigned long pressStart = millis();
        Serial.println("[BTN] BOOT button held. Timing hold duration...");

        while (digitalRead(PIN_BOOT_BTN) == LOW)
        {
            unsigned long elapsed = millis() - pressStart;
            if (elapsed >= RESET_HOLD_TIME_MS)
            {
                executeFactoryReset();
            }
            else if (elapsed >= WIFI_RECONFIG_HOLD_MS)
            {
                digitalWrite(PIN_LED_GREEN_1, (millis() / 100) % 2);
            }
            delay(20);
        }

        unsigned long totalHold = millis() - pressStart;
        digitalWrite(PIN_LED_GREEN_1, LOW);

        if (totalHold >= WIFI_RECONFIG_HOLD_MS && totalHold < RESET_HOLD_TIME_MS)
        {
            Serial.println("[CONFIG] 2s hold detected: Entering BLE Wi-Fi Setup Mode (Data preserved)...");
            currentState = STATE_UNPROVISIONED_BLE;
            startBleProvisioningServer();
        }
    }

    switch (currentState)
    {
    case STATE_UNPROVISIONED_BLE:
    {
        if (millis() - lastBleBlinkTime >= 250)
        {
            lastBleBlinkTime = millis();
            bleBlinkState = !bleBlinkState;
            digitalWrite(PIN_LED_GREEN_1, bleBlinkState ? HIGH : LOW);
            digitalWrite(PIN_LED_GREEN_2, bleBlinkState ? HIGH : LOW);
        }

        if (credentialsReceived)
        {
            credentialsReceived = false;
            Serial.println("[PROV] Testing received Wi-Fi credentials...");

            if (connectToWiFi(WIFI_CONNECT_TIMEOUT_MS))
            {
                sendBleStatus("WIFI_CONNECTED", 100);

                claimDeviceInFirestore();
                sendBleStatus("CLAIM_OK", 200, WiFi.localIP().toString());
                delay(600);

                commitCredentialsToNVS();
                shutdownBleAndReclaimRAM();

                syncOfflineLogs();
                syncStudentsFromCloud();

                digitalWrite(PIN_LED_GREEN_1, LOW);
                digitalWrite(PIN_LED_GREEN_2, LOW);
                currentState = STATE_OPERATIONAL_LOOP;
            }
            else
            {
                sendBleStatus("ERR_WIFI_AUTH", 401);
                WiFi.disconnect(true);
            }
        }
        break;
    }

    case STATE_OPERATIONAL_LOOP:
    {
        static unsigned long lastStudentSync = 0;
        if (WiFi.status() == WL_CONNECTED && (millis() - lastStudentSync > STUDENT_SYNC_INTERVAL))
        {
            lastStudentSync = millis();
            syncStudentsFromCloud();
        }

        if (WiFi.status() != WL_CONNECTED)
        {
            static unsigned long lastReconnect = 0;
            if (millis() - lastReconnect > 10000)
            {
                lastReconnect = millis();
                if (WiFi.reconnect())
                {
                    syncNtpClock();
                    authenticateFirebase();
                    syncOfflineLogs();
                    syncStudentsFromCloud();
                }
            }
        }

        for (uint8_t reader = 0; reader < NUM_READERS; reader++)
        {
            if (mfrc522[reader].PICC_IsNewCardPresent() && mfrc522[reader].PICC_ReadCardSerial())
            {
                String scannedUID = "";
                for (byte i = 0; i < mfrc522[reader].uid.size; i++)
                {
                    if (mfrc522[reader].uid.uidByte[i] < 0x10)
                        scannedUID += "0";
                    scannedUID += String(mfrc522[reader].uid.uidByte[i], HEX);
                    if (i < mfrc522[reader].uid.size - 1)
                        scannedUID += " ";
                }
                scannedUID.toUpperCase();

                if (isScanDebounced(scannedUID, reader))
                {
                    Serial.printf("[RFID] Gate %d Debounced: %s (Ignored)\n", reader + 1, scannedUID.c_str());
                }
                else
                {
                    String cleanScanned = cleanUID(scannedUID);
                    int matchedIndex = -1;

                    for (size_t i = 0; i < g_studentDB.size(); i++)
                    {
                        if (cleanUID(g_studentDB[i].uid).equalsIgnoreCase(cleanScanned))
                        {
                            matchedIndex = i;
                            break;
                        }
                    }

                    String gateName = (reader == 0) ? "GATE_1" : "GATE_2";

                    if (matchedIndex != -1)
                    {
                        g_studentDB[matchedIndex].isInside = !g_studentDB[matchedIndex].isInside;
                        String action = g_studentDB[matchedIndex].isInside ? "ENTRY" : "EXIT";

                        handleAccessEvent(g_studentDB[matchedIndex].name,
                                          g_studentDB[matchedIndex].enrollment,
                                          g_studentDB[matchedIndex].department,
                                          g_studentDB[matchedIndex].semester,
                                          action,
                                          gateName,
                                          scannedUID,
                                          true,
                                          reader);
                    }
                    else
                    {
                        handleAccessEvent("UNKNOWN", "N/A", "N/A", 0, "DENIED", gateName, scannedUID, false, reader);
                    }
                }

                mfrc522[reader].PICC_HaltA();
                mfrc522[reader].PCD_StopCrypto1();
            }
        }
        break;
    }

    default:
        break;
    }
}