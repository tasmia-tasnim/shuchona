/**
 * SHUCHONA Google Sheets Database Backend (Google Apps Script Web App)
 *
 * Spreadsheet:
 * https://docs.google.com/spreadsheets/d/1IOXbPoLL0WFBYmyNXorz0thZGcVqJk4CLMWH7Z_Z-_M/edit
 *
 * Setup (takes ~60 seconds):
 * 1. Open your Google Sheet above -> Extensions -> Apps Script.
 * 2. Replace any code in Code.gs with this entire file and press Save.
 * 3. Click Deploy -> New deployment -> Select type: Web app.
 *    - Execute as: Me
 *    - Who has access: Anyone
 * 4. Authorize & copy the Web App URL (ends with /exec).
 * 5. Put that URL in assets/config/api_keys.json under "GOOGLE_SHEETS_WEBAPP_URL"
 *    (or paste it inside SHUCHONA's "Connect Google Sheets" box).
 */

const SPREADSHEET_ID = '1IOXbPoLL0WFBYmyNXorz0thZGcVqJk4CLMWH7Z_Z-_M';

function getSpreadsheet_() {
  try {
    const active = SpreadsheetApp.getActiveSpreadsheet();
    if (active) return active;
  } catch (_) {}
  return SpreadsheetApp.openById(SPREADSHEET_ID);
}

function getOrCreateSheet_(name, headers) {
  const ss = getSpreadsheet_();
  let sheet = ss.getSheetByName(name);
  if (!sheet) {
    sheet = ss.insertSheet(name);
  }
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(headers);
    sheet.setFrozenRows(1);
  }
  return sheet;
}

function jsonOut_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(
    ContentService.MimeType.JSON
  );
}

function doGet(e) {
  return jsonOut_({
    ok: true,
    service: 'SHUCHONA Google Sheets Database',
    spreadsheetId: SPREADSHEET_ID,
    timestamp: new Date().toISOString(),
  });
}

function doPost(e) {
  const lock = LockService.getScriptLock();
  lock.waitLock(15000);
  try {
    const raw = (e && e.postData && e.postData.contents) ? e.postData.contents : '{}';
    const body = JSON.parse(raw);
    const action = String(body.action || '').trim();

    if (action === 'register') return handleRegister_(body);
    if (action === 'login') return handleLogin_(body);
    if (action === 'get_user_data') return handleGetUserData_(body);
    if (action === 'sync_habits') return handleSyncHabits_(body);
    if (action === 'sync_moods') return handleSyncMoods_(body);
    if (action === 'sync_reminders') return handleSyncReminders_(body);
    if (action === 'save_prescription') return handleSavePrescription_(body);
    if (action === 'save_chat') return handleSaveChat_(body);
    if (action === 'update_profile') return handleUpdateProfile_(body);
    if (action === 'sync_all') return handleSyncAll_(body);

    return jsonOut_({ ok: false, error: 'Unknown action: ' + action });
  } catch (err) {
    return jsonOut_({ ok: false, error: String(err) });
  } finally {
    lock.releaseLock();
  }
}

function usersSheet_() {
  const sheet = getOrCreateSheet_('users', [
    'userId',
    'fullName',
    'identifier',
    'passwordHash',
    'upazila',
    'cumulativeBdtSaved',
    'prescriptionsScannedCount',
    'createdAt',
    'address',
    'latitude',
    'longitude',
    'lastLoginAt',
  ]);
  // Upgrade existing 8-column header cleanly if needed
  if (sheet.getLastColumn() < 12) {
    sheet.getRange(1, 9, 1, 4).setValues([['address', 'latitude', 'longitude', 'lastLoginAt']]);
  }
  return sheet;
}

function habitsSheet_() {
  return getOrCreateSheet_('habits', ['userId', 'habitsJson', 'updatedAt']);
}

function moodsSheet_() {
  return getOrCreateSheet_('moods', ['userId', 'moodsJson', 'updatedAt']);
}

function remindersSheet_() {
  return getOrCreateSheet_('reminders', ['userId', 'remindersJson', 'updatedAt']);
}

function prescriptionsSheet_() {
  return getOrCreateSheet_('prescriptions', [
    'id',
    'userId',
    'doctorName',
    'medicineCount',
    'savedBdt',
    'summary',
    'medicinesJson',
    'createdAt',
  ]);
}

function chatsSheet_() {
  return getOrCreateSheet_('chats', [
    'id',
    'userId',
    'userMessage',
    'aiReply',
    'createdAt',
  ]);
}

function findUserRowByIdentifier_(sheet, identifier) {
  const rows = sheet.getDataRange().getValues();
  const target = String(identifier || '').trim().toLowerCase();
  for (let i = 1; i < rows.length; i++) {
    if (String(rows[i][2] || '').trim().toLowerCase() === target) {
      return { rowIndex: i + 1, row: rows[i] };
    }
  }
  return null;
}

function findUserRowById_(sheet, userId) {
  const rows = sheet.getDataRange().getValues();
  for (let i = 1; i < rows.length; i++) {
    if (String(rows[i][0] || '') === String(userId)) {
      return { rowIndex: i + 1, row: rows[i] };
    }
  }
  return null;
}

function readJsonForUser_(sheet, userId) {
  const rows = sheet.getDataRange().getValues();
  for (let i = 1; i < rows.length; i++) {
    if (String(rows[i][0] || '') === String(userId)) {
      try {
        return JSON.parse(String(rows[i][1] || '[]'));
      } catch (_) {
        return [];
      }
    }
  }
  return [];
}

function upsertJsonForUser_(sheet, userId, jsonString) {
  const rows = sheet.getDataRange().getValues();
  const now = new Date().toISOString();
  for (let i = 1; i < rows.length; i++) {
    if (String(rows[i][0] || '') === String(userId)) {
      sheet.getRange(i + 1, 2, 1, 2).setValues([[jsonString, now]]);
      return;
    }
  }
  sheet.appendRow([userId, jsonString, now]);
}

function readChatsForUser_(sheet, userId) {
  const rows = sheet.getDataRange().getValues();
  const out = [];
  for (let i = 1; i < rows.length; i++) {
    if (String(rows[i][1] || '') === String(userId)) {
      const ts = String(rows[i][4] || new Date().toISOString());
      const userMsg = String(rows[i][2] || '').trim();
      const aiReply = String(rows[i][3] || '').trim();
      if (userMsg) {
        out.push({ id: String(rows[i][0]) + '_u', isUser: true, text: userMsg, timestamp: ts });
      }
      if (aiReply) {
        out.push({ id: String(rows[i][0]) + '_a', isUser: false, text: aiReply, timestamp: ts });
      }
    }
  }
  return out.slice(-40);
}

function handleRegister_(body) {
  const fullName = String(body.fullName || '').trim();
  const identifier = String(body.identifier || '').trim().toLowerCase();
  const passwordHash = String(body.passwordHash || '').trim();
  const upazila = String(body.upazila || 'Savar, Dhaka').trim();
  const address = String(body.address || '').trim();
  const latitude = Number(body.latitude || 0);
  const longitude = Number(body.longitude || 0);

  if (!fullName || !identifier || !passwordHash) {
    return jsonOut_({ ok: false, error: 'Missing required registration fields.' });
  }

  const sheet = usersSheet_();
  const existing = findUserRowByIdentifier_(sheet, identifier);
  if (existing) {
    return jsonOut_({
      ok: false,
      code: 'USER_EXISTS',
      error: 'An account with this email or phone already exists.',
    });
  }

  const userId = String(body.userId || ('usr_' + Date.now()));
  const createdAt = new Date().toISOString();
  sheet.appendRow([
    userId,
    fullName,
    identifier,
    passwordHash,
    upazila,
    0,
    0,
    createdAt,
    address,
    latitude,
    longitude,
    createdAt,
  ]);

  return jsonOut_({
    ok: true,
    user: {
      userId: userId,
      fullName: fullName,
      identifier: identifier,
      upazila: upazila,
      address: address,
      latitude: latitude,
      longitude: longitude,
      cumulativeBdtSaved: 0,
      prescriptionsScannedCount: 0,
    },
    habits: [],
    moods: [],
    reminders: [],
    chats: [],
  });
}

function handleLogin_(body) {
  const identifier = String(body.identifier || '').trim().toLowerCase();
  const passwordHash = String(body.passwordHash || '').trim();

  const sheet = usersSheet_();
  const found = findUserRowByIdentifier_(sheet, identifier);
  if (!found) {
    return jsonOut_({
      ok: false,
      code: 'NOT_FOUND',
      error: 'No account found with this email or phone.',
    });
  }

  const row = found.row;
  if (String(row[3] || '') !== passwordHash) {
    return jsonOut_({
      ok: false,
      code: 'WRONG_PASSWORD',
      error: 'Incorrect password.',
    });
  }

  sheet.getRange(found.rowIndex, 12).setValue(new Date().toISOString());

  const userId = String(row[0]);
  return jsonOut_({
    ok: true,
    user: {
      userId: userId,
      fullName: String(row[1] || ''),
      identifier: String(row[2] || ''),
      upazila: String(row[4] || 'Savar, Dhaka'),
      cumulativeBdtSaved: Number(row[5] || 0),
      prescriptionsScannedCount: Number(row[6] || 0),
      address: String(row[8] || ''),
      latitude: Number(row[9] || 0),
      longitude: Number(row[10] || 0),
    },
    habits: readJsonForUser_(habitsSheet_(), userId),
    moods: readJsonForUser_(moodsSheet_(), userId),
    reminders: readJsonForUser_(remindersSheet_(), userId),
    chats: readChatsForUser_(chatsSheet_(), userId),
  });
}

function handleGetUserData_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });
  const sheet = usersSheet_();
  const found = findUserRowById_(sheet, userId);
  if (!found) return jsonOut_({ ok: false, error: 'User not found' });
  const row = found.row;
  return jsonOut_({
    ok: true,
    user: {
      userId: userId,
      fullName: String(row[1] || ''),
      identifier: String(row[2] || ''),
      upazila: String(row[4] || 'Savar, Dhaka'),
      cumulativeBdtSaved: Number(row[5] || 0),
      prescriptionsScannedCount: Number(row[6] || 0),
      address: String(row[8] || ''),
      latitude: Number(row[9] || 0),
      longitude: Number(row[10] || 0),
    },
    habits: readJsonForUser_(habitsSheet_(), userId),
    moods: readJsonForUser_(moodsSheet_(), userId),
    reminders: readJsonForUser_(remindersSheet_(), userId),
    chats: readChatsForUser_(chatsSheet_(), userId),
  });
}

function handleSyncHabits_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });
  upsertJsonForUser_(habitsSheet_(), userId, JSON.stringify(body.habits || []));
  return jsonOut_({ ok: true });
}

function handleSyncMoods_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });
  upsertJsonForUser_(moodsSheet_(), userId, JSON.stringify(body.moods || []));
  return jsonOut_({ ok: true });
}

function handleSyncReminders_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });
  upsertJsonForUser_(remindersSheet_(), userId, JSON.stringify(body.reminders || []));
  return jsonOut_({ ok: true });
}

function handleSavePrescription_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });

  prescriptionsSheet_().appendRow([
    String(body.id || ('rx_' + Date.now())),
    userId,
    String(body.doctorName || ''),
    Number(body.medicineCount || 0),
    Number(body.savedBdt || 0),
    String(body.summary || ''),
    JSON.stringify(body.medicines || []),
    new Date().toISOString(),
  ]);

  // Update user's cumulative savings & prescription count
  const uSheet = usersSheet_();
  const found = findUserRowById_(uSheet, userId);
  if (found) {
    const prevSaved = Number(found.row[5] || 0);
    const prevCount = Number(found.row[6] || 0);
    uSheet
      .getRange(found.rowIndex, 6, 1, 2)
      .setValues([[prevSaved + Number(body.savedBdt || 0), prevCount + 1]]);
  }

  return jsonOut_({ ok: true });
}

function handleSaveChat_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });
  chatsSheet_().appendRow([
    'chat_' + Date.now(),
    userId,
    String(body.userMessage || ''),
    String(body.aiReply || ''),
    new Date().toISOString(),
  ]);
  return jsonOut_({ ok: true });
}

function handleUpdateProfile_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });
  const sheet = usersSheet_();
  const found = findUserRowById_(sheet, userId);
  if (!found) return jsonOut_({ ok: false, error: 'User not found' });
  if (body.upazila) {
    sheet.getRange(found.rowIndex, 5).setValue(String(body.upazila));
  }
  if (body.address !== undefined) {
    sheet.getRange(found.rowIndex, 9).setValue(String(body.address || ''));
  }
  if (body.latitude !== undefined && body.longitude !== undefined) {
    sheet
      .getRange(found.rowIndex, 10, 1, 2)
      .setValues([[Number(body.latitude || 0), Number(body.longitude || 0)]]);
  }
  return jsonOut_({ ok: true });
}

function handleSyncAll_(body) {
  const userId = String(body.userId || '').trim();
  if (!userId) return jsonOut_({ ok: false, error: 'Missing userId' });

  // Ensure user row exists (upsert if user registered offline before connecting Sheets)
  const uSheet = usersSheet_();
  let found = findUserRowById_(uSheet, userId);
  const now = new Date().toISOString();
  if (!found && body.user) {
    uSheet.appendRow([
      userId,
      String(body.user.fullName || ''),
      String(body.user.identifier || '').trim().toLowerCase(),
      String(body.user.passwordHash || ''),
      String(body.user.upazila || 'Savar, Dhaka'),
      Number(body.user.cumulativeBdtSaved || 0),
      Number(body.user.prescriptionsScannedCount || 0),
      now,
      String(body.user.address || ''),
      Number(body.user.latitude || 0),
      Number(body.user.longitude || 0),
      now,
    ]);
  } else if (found && body.user) {
    uSheet.getRange(found.rowIndex, 5, 1, 3).setValues([[
      String(body.user.upazila || found.row[4] || 'Savar, Dhaka'),
      Number(body.user.cumulativeBdtSaved || found.row[5] || 0),
      Number(body.user.prescriptionsScannedCount || found.row[6] || 0),
    ]]);
    uSheet.getRange(found.rowIndex, 9, 1, 4).setValues([[
      String(body.user.address || ''),
      Number(body.user.latitude || 0),
      Number(body.user.longitude || 0),
      now,
    ]]);
  }

  if (Array.isArray(body.habits)) {
    upsertJsonForUser_(habitsSheet_(), userId, JSON.stringify(body.habits));
  }
  if (Array.isArray(body.moods)) {
    upsertJsonForUser_(moodsSheet_(), userId, JSON.stringify(body.moods));
  }
  if (Array.isArray(body.reminders)) {
    upsertJsonForUser_(remindersSheet_(), userId, JSON.stringify(body.reminders));
  }

  return jsonOut_({ ok: true, syncedAt: now });
}
