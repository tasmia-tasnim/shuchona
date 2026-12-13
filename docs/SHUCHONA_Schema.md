# SHUCHONA (সূচনা) — Database & App Schema Diagram

This document illustrates the complete data schema for **SHUCHONA**, covering the **Google Sheets Database** (`1IOXbPoLL0WFBYmyNXorz0thZGcVqJk4CLMWH7Z_Z-_M` via [`google_apps_script/Code.gs`](../google_apps_script/Code.gs)), the **Local Offline Hive Boxes**, and the **External AI & Free Map API Flows**.

- **Editable draw.io Schema:** [`SHUCHONA_Schema.drawio`](SHUCHONA_Schema.drawio)
- **Wireframe Image:** [`SHUCHONA_Wireframe.jpg`](SHUCHONA_Wireframe.jpg)
- **Editable draw.io Wireframe:** [`SHUCHONA_Wireframe.drawio`](SHUCHONA_Wireframe.drawio)

---

## 1. Entity-Relationship (ER) Schema Diagram

```mermaid
erDiagram
    USERS ||--o| HABITS : "tracks (userId)"
    USERS ||--o| MOODS : "logs (userId)"
    USERS ||--o| REMINDERS : "schedules (userId)"
    USERS ||--o{ CHATS : "converses (userId)"
    USERS ||--o{ PRESCRIPTIONS : "scans (userId)"

    HABITS ||--o{ HABIT_ITEM : "habitsJson[]"
    MOODS ||--o{ MOOD_LOG_ENTRY : "moodsJson[]"
    REMINDERS ||--o{ REMINDER_ITEM : "remindersJson[]"
    PRESCRIPTIONS ||--o{ EXTRACTED_MED : "medicinesJson[]"

    USERS {
        string userId PK "usr_xxxxxxxx"
        string fullName
        string identifier UK "email or phone (lowercase)"
        string passwordHash "salted SHA-256"
        string upazila
        number cumulativeBdtSaved
        number prescriptionsScannedCount
        datetime createdAt
        string address "Foodpanda-style saved address"
        number latitude
        number longitude
        datetime lastLoginAt
    }

    HABITS {
        string userId PK, FK
        json habitsJson "Array of HabitItem"
        datetime updatedAt
    }

    HABIT_ITEM {
        string id PK "UUID"
        string titleBn
        string titleEn
        string subtitleBn
        string subtitleEn
        string emoji
        string kind "buildHealthy | quitHarmful"
        number streakDays "breaks on 2 consecutive missed days"
        boolean completedToday
        string reminderTime
        json completedDates "YYYY-MM-DD[]"
        json weeklyHistory "7-day bool[]"
        string createdAtIso
        boolean aiSuggested
    }

    MOODS {
        string userId PK, FK
        json moodsJson "Last 7 days MoodLogEntry[]"
        datetime updatedAt
    }

    MOOD_LOG_ENTRY {
        string dayLabelBn
        string dayLabelEn
        number score "1 (very low) to 5 (great)"
        number habitCompletionRate "0.0 to 1.0"
        string note "YYYY-MM-DD"
    }

    CHATS {
        string id PK "chat_timestamp"
        string userId FK
        string userMessage
        string aiReply
        datetime createdAt
    }

    REMINDERS {
        string userId PK, FK
        json remindersJson "Array of ScheduledVoiceReminder"
        datetime updatedAt
    }

    REMINDER_ITEM {
        number id PK
        string titleBn
        string titleEn
        string spokenMessageBn
        string spokenMessageEn
        number hour
        number minute
        string category "medication | habit | wellness"
        boolean enabled
    }

    PRESCRIPTIONS {
        string id PK "rx_timestamp"
        string userId FK
        string doctorName
        number medicineCount
        number savedBdt
        string summary
        json medicinesJson "Array of DecodedMedicationItem"
        datetime createdAt
    }

    EXTRACTED_MED {
        string brandName
        string genericName
        string dosageForm
        string strength
        string scheduleCode "e.g. 1+0+1"
        string mealInstruction "before_meal | after_meal | at_night | any_time"
        number durationDays
        number ocrConfidence "0.0 to 1.0 (<0.85 pharmacist gate)"
        string basicDescriptionBn
        string basicDescriptionEn
    }
```

---

## 2. Offline-First Storage & External API Architecture

```mermaid
flowchart LR
    subgraph App["SHUCHONA Flutter App (Android)"]
        UI["UI Screens (Home, Chat, Rx, Habits, Wellness, Find Care, Account)"]
        RP["Riverpod Providers (Session, Chatbot, Habits, Moods, FindCare)"]
        Hive["Local Hive Boxes (Offline-First Per-User Cache)"]
    end

    subgraph CloudDB["Google Sheets Database"]
        GAS["Google Apps Script Web App (Code.gs)"]
        Sheet["Google Sheet Tabs (users, habits, moods, chats, reminders, prescriptions)"]
    end

    subgraph FreeAPIs["AI & Free Map APIs"]
        Groq["Groq API (Chat, Mood Support, Rx Vision OCR, AI Habits, Dept Finder)"]
        OSM["OpenStreetMap + Nominatim + Overpass (Map Tiles, Address Search, Nearby Hospitals)"]
        OSRM["OSRM Free Routing (Car & Foot Travel Time + Street Polylines)"]
    end

    UI <--> RP
    RP <--> Hive
    RP <-->|"POST JSON (register, login, sync_all, save_chat...)"| GAS
    GAS <--> Sheet
    RP <-->|"HTTPS Chat / Vision / JSON"| Groq
    RP <-->|"Free Map & Hospital Queries"| OSM
    RP <-->|"Free Driving & Walking ETA"| OSRM
```
