# Connect SHUCHONA to Your Google Sheet Database (60-Second Setup)

Your Google Sheet:
`https://docs.google.com/spreadsheets/d/1IOXbPoLL0WFBYmyNXorz0thZGcVqJk4CLMWH7Z_Z-_M/edit`

Google Sheets blocks anonymous writes from apps unless you deploy a Google Apps Script Web App on the sheet. Once deployed, both the **Web version** and **Android APK** will read & write real users, habits, moods, reminders, prescriptions, and chats directly to your sheet.

## Steps
1. Open your Google Sheet above.
2. In the top menu, click **Extensions → Apps Script**.
3. Delete any default code in `Code.gs`, paste the entire contents of `google_apps_script/Code.gs`, and click **Save** (`Ctrl+S`).
4. Click **Deploy → New deployment**:
   - Click the gear icon → select **Web app**
   - **Execute as:** `Me`
   - **Who has access:** `Anyone`
   - Click **Deploy** and authorize permissions when prompted.
5. Copy the generated **Web app URL** (it looks like `https://script.google.com/macros/s/.../exec`).
6. Either:
   - Paste it into the gitignored `assets/config/api_keys.json` under `"GOOGLE_SHEETS_WEBAPP_URL"`, **OR**
   - Paste it directly into SHUCHONA's **"Connect Google Sheets"** option on the Login screen!

The script automatically creates the `users`, `habits`, `moods`, `reminders`, `prescriptions`, and `chats` tabs on the very first registration.
