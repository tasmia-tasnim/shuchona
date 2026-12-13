<p align="center">
  <img src="shuchona_logo.png" alt="SHUCHONA (সূচনা) Official Logo" width="128" />
</p>

# SHUCHONA (সূচনা)

**AI Healthcare, Mental Support, Prescription Photo Reader, and Personal Wellness Companion for Women**

Built with **Flutter (Material 3)**, **Riverpod**, **GoRouter**, **Hive**, **Google Sheets Database (Apps Script)**, and **Groq Multimodal AI**.

---

## Download & Install on Android (Direct APK)

[![Download SHUCHONA Android APK](https://img.shields.io/badge/Download_APK-SHUCHONA_v1.0.0_(41.0_MB)-0D6E6E?style=for-the-badge&logo=android&logoColor=white)](https://github.com/tasmia-tasnim/shuchona/raw/main/releases/SHUCHONA-v1.0.0.apk)

- **Direct APK Link:** [releases/SHUCHONA-v1.0.0.apk](https://github.com/tasmia-tasnim/shuchona/raw/main/releases/SHUCHONA-v1.0.0.apk)
- **Compatibility:** Android 7.0+ (`minSdk 24`, `targetSdk 36` — supports both 64-bit `arm64-v8a` and 32-bit `armeabi-v7a`)
- **SHA-256:** `b0f6d6586743d7aa4ed060cfa48bc35d987c3244112801ee317bf24987f91f44`

### Installation Steps on Any Android Phone
1. Tap the **Download APK** button above on your Android device to download `SHUCHONA-v1.0.0.apk`.
2. Open the downloaded file from your browser or **Files** app. If prompted by Android, tap **Settings → Allow from this source**, then tap **Install**.
3. Open **SHUCHONA (সূচনা)**, register a new account (or log in), and start chatting or scanning prescriptions right away.

---

## Key Features
- **SHUCHONA AI Chat (Bangla & English):** Real multi-turn AI companion focused strictly on healthcare, symptoms, mental stress, friendly emotional support, and pleasantries—asks follow-up questions before offering a possible AI assessment (always noting it is an AI diagnosis, not a real medical diagnosis). Includes a **top-of-chat Female Voice Aloud toggle** that auto-detects Bangla and English.
- **Any-Prescription Photo Reader (AI Vision):** Upload any handwritten or printed prescription photo to get a basic plain-language description of each medicine, how many days to take it, dosage schedule, DDI safety checks, and one-tap voice dosage reminders.
- **Dynamic Accounts & Google Sheets Database:** Real Register & Login with SHA-256 password hashing and zero dummy data. Connect your Google Sheet in 60 seconds using [google_apps_script/Code.gs](google_apps_script/Code.gs) (see [google_apps_script/SETUP.md](google_apps_script/SETUP.md)).
- **AI-Powered Habit Tracker, Mental Wellness & Stress SOS:** Dynamically suggests personalized daily habits from your AI chats (via Groq API), lets you manually create or delete habits, maintains real calendar streaks (breaking only if missed 2 days in a row), logs real daily moods, and offers both **4-4-6 calming breathing exercises** and a **"Talk with SHUCHONA"** comforting AI chat that listens, comforts you, and checks if your mood improved afterward.
- **Foodpanda-Style Address Picker, Account Tab & Free Map Hospital Finder:** Set your address via GPS, search, or interactive OpenStreetMap pin-drop (prompted automatically on launch if unset), search by disease or symptoms so AI recommends hospital departments, view nearby hospitals on a free OpenStreetMap view with live **Foot & Car** route ETAs (OSRM), and sync all user data (login, address, chats, mental health moods, habits, reminders) with your Google Sheet from the bottom **Account** tab.

---

## Running Locally
1. Copy `assets/config/api_keys.example.json` to `assets/config/api_keys.json` *(gitignored)* and add your `GROQ_API_KEY` (and optional `GOOGLE_SHEETS_WEBAPP_URL`).
2. Run:
   ```bash
   flutter pub get
   flutter run
   ```
