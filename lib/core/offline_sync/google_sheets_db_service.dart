import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:uuid/uuid.dart';

class AuthAccountRecord {
  const AuthAccountRecord({
    required this.userId,
    required this.fullName,
    required this.identifier,
    required this.upazila,
    this.address = '',
    this.latitude = 0.0,
    this.longitude = 0.0,
    this.cumulativeBdtSaved = 0,
    this.prescriptionsScannedCount = 0,
  });

  final String userId;
  final String fullName;
  final String identifier;
  final String upazila;
  final String address;
  final double latitude;
  final double longitude;
  final double cumulativeBdtSaved;
  final int prescriptionsScannedCount;

  bool get hasLocation =>
      address.trim().isNotEmpty || (latitude != 0.0 && longitude != 0.0);

  factory AuthAccountRecord.fromMap(Map<dynamic, dynamic> m) {
    return AuthAccountRecord(
      userId: (m['userId'] as String? ?? '').trim(),
      fullName: (m['fullName'] as String? ?? '').trim(),
      identifier: (m['identifier'] as String? ?? '').trim(),
      upazila: (m['upazila'] as String? ?? 'Savar, Dhaka').trim(),
      address: (m['address'] as String? ?? '').trim(),
      latitude: (m['latitude'] as num? ?? 0).toDouble(),
      longitude: (m['longitude'] as num? ?? 0).toDouble(),
      cumulativeBdtSaved: (m['cumulativeBdtSaved'] as num? ?? 0).toDouble(),
      prescriptionsScannedCount:
          (m['prescriptionsScannedCount'] as num? ?? 0).toInt(),
    );
  }

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'fullName': fullName,
        'identifier': identifier,
        'upazila': upazila,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'cumulativeBdtSaved': cumulativeBdtSaved,
        'prescriptionsScannedCount': prescriptionsScannedCount,
      };
}

class AuthResult {
  const AuthResult({
    required this.success,
    this.user,
    this.syncedWithSheets = false,
    this.errorBn,
    this.errorEn,
    this.remoteHabits,
    this.remoteMoods,
    this.remoteReminders,
    this.remoteChats,
  });

  final bool success;
  final AuthAccountRecord? user;
  final bool syncedWithSheets;
  final String? errorBn;
  final String? errorEn;
  final List<dynamic>? remoteHabits;
  final List<dynamic>? remoteMoods;
  final List<dynamic>? remoteReminders;
  final List<dynamic>? remoteChats;
}

/// Real dynamic backend service connecting SHUCHONA to the user's Google Sheet
/// (`1IOXbPoLL0WFBYmyNXorz0thZGcVqJk4CLMWH7Z_Z-_M`) via Google Apps Script Web App,
/// with per-user local Hive persistence and real SHA-256 password verification.
class GoogleSheetsDbService {
  GoogleSheetsDbService._();

  static final GoogleSheetsDbService instance = GoogleSheetsDbService._();
  static const _uuid = Uuid();
  static const _hashSalt = 'shuchona_bd_v1_salt:';

  String _runtimeWebAppUrl = '';
  bool _configLoaded = false;

  Future<void> loadConfig() async {
    if (_configLoaded) return;
    _configLoaded = true;

    // 1. Check user-saved URL in Hive (set via in-app connector)
    final savedUrl = HiveStorageService.instance.read<String>(
      AppConstants.boxProfile,
      'gsheets_webapp_url',
      defaultValue: '',
    );
    if (savedUrl != null && savedUrl.trim().startsWith('https://')) {
      _runtimeWebAppUrl = savedUrl.trim();
    }

    // 2. Check gitignored assets/config/api_keys.json if not already set
    if (_runtimeWebAppUrl.isEmpty) {
      try {
        final raw = await rootBundle.loadString('assets/config/api_keys.json');
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final url =
              (decoded['GOOGLE_SHEETS_WEBAPP_URL'] as String? ?? '').trim();
          if (url.startsWith('https://') && !url.contains('YOUR_')) {
            _runtimeWebAppUrl = url;
          }
        }
      } catch (_) {}
    }
  }

  String get webAppUrl {
    final envUrl = AppConstants.googleSheetsWebAppUrl.trim();
    return envUrl.isNotEmpty ? envUrl : _runtimeWebAppUrl;
  }

  bool get isGoogleSheetsConnected =>
      webAppUrl.startsWith('https://script.google.com/');

  Future<void> setWebAppUrl(String url) async {
    final clean = url.trim();
    _runtimeWebAppUrl = clean;
    await HiveStorageService.instance.write(
      AppConstants.boxProfile,
      'gsheets_webapp_url',
      clean,
    );
  }

  String hashPassword(String rawPassword) {
    final bytes = utf8.encode('$_hashSalt${rawPassword.trim()}');
    return sha256.convert(bytes).toString();
  }

  String _normalizeIdentifier(String identifier) =>
      identifier.trim().toLowerCase();

  Future<Map<String, dynamic>?> _postToSheets(
    Map<String, dynamic> payload,
  ) async {
    await loadConfig();
    if (!isGoogleSheetsConnected) return null;

    try {
      // Using text/plain avoids CORS preflight OPTIONS on Flutter Web while
      // Apps Script parses JSON cleanly from e.postData.contents!
      var response = await http
          .post(
            Uri.parse(webAppUrl),
            headers: {'Content-Type': 'text/plain;charset=utf-8'},
            body: utf8.encode(jsonEncode(payload)),
          )
          .timeout(const Duration(seconds: 20));

      // Google Apps Script doPost returns HTTP 302 redirecting to script.googleusercontent.com
      if (response.statusCode == 301 ||
          response.statusCode == 302 ||
          response.statusCode == 303) {
        final loc = response.headers['location'];
        if (loc != null && loc.startsWith('http')) {
          response = await http
              .get(Uri.parse(loc))
              .timeout(const Duration(seconds: 20));
        }
      }

      if (response.statusCode == 200) {
        final text = utf8.decode(response.bodyBytes).trim();
        if (text.startsWith('{')) {
          return jsonDecode(text) as Map<String, dynamic>;
        }
      }
      debugPrint(
        'SHUCHONA Google Sheets HTTP ${response.statusCode}: ${response.body}',
      );
    } catch (e) {
      debugPrint('SHUCHONA Google Sheets request failed: $e');
    }
    return null;
  }

  Map<String, dynamic> _readLocalUsersMap() {
    final raw = HiveStorageService.instance.read<Map<dynamic, dynamic>>(
      AppConstants.boxUsers,
      'registered_users',
    );
    if (raw == null) return {};
    return Map<String, dynamic>.from(raw);
  }

  Future<void> _saveLocalUser(
    AuthAccountRecord user,
    String passwordHash,
  ) async {
    final map = _readLocalUsersMap();
    map[_normalizeIdentifier(user.identifier)] = {
      ...user.toMap(),
      'passwordHash': passwordHash,
    };
    await HiveStorageService.instance.write(
      AppConstants.boxUsers,
      'registered_users',
      map,
    );
  }

  /// Registers a brand-new user in Google Sheets (when connected) + local Hive cache.
  Future<AuthResult> register({
    required String fullName,
    required String identifier,
    required String password,
    required String upazila,
  }) async {
    await loadConfig();
    final normId = _normalizeIdentifier(identifier);
    final passHash = hashPassword(password);
    final newUserId = 'usr_${_uuid.v4().substring(0, 8)}';

    // 1. Live Google Sheets Backend
    if (isGoogleSheetsConnected) {
      final remote = await _postToSheets({
        'action': 'register',
        'userId': newUserId,
        'fullName': fullName.trim(),
        'identifier': normId,
        'passwordHash': passHash,
        'upazila': upazila,
      });

      if (remote != null) {
        if (remote['ok'] == true && remote['user'] is Map) {
          final record = AuthAccountRecord.fromMap(
            remote['user'] as Map<dynamic, dynamic>,
          );
          await _saveLocalUser(record, passHash);
          return AuthResult(
            success: true,
            user: record,
            syncedWithSheets: true,
            remoteHabits: const [],
            remoteMoods: const [],
            remoteReminders: const [],
          );
        }
        final code = remote['code'] as String? ?? '';
        if (code == 'USER_EXISTS') {
          return const AuthResult(
            success: false,
            errorBn: 'এই ইমেইল বা ফোন নম্বর দিয়ে আগেই অ্যাকাউন্ট তৈরি করা আছে। অনুগ্রহ করে লগইন করুন।',
            errorEn: 'An account with this email or phone already exists. Please log in.',
          );
        }
        return AuthResult(
          success: false,
          errorBn: 'নিবন্ধন করা যায়নি: ${remote['error'] ?? 'আবার চেষ্টা করুন'}',
          errorEn: 'Registration failed: ${remote['error'] ?? 'Please try again'}',
        );
      }
    }

    // 2. Local dynamic registration (strict duplicate check, zero dummy data)
    final localUsers = _readLocalUsersMap();
    if (localUsers.containsKey(normId)) {
      return const AuthResult(
        success: false,
        errorBn: 'এই ইমেইল বা ফোন নম্বর দিয়ে আগেই অ্যাকাউন্ট তৈরি করা আছে। অনুগ্রহ করে লগইন করুন।',
        errorEn: 'An account with this email or phone already exists. Please log in.',
      );
    }

    final record = AuthAccountRecord(
      userId: newUserId,
      fullName: fullName.trim(),
      identifier: normId,
      upazila: upazila,
    );
    await _saveLocalUser(record, passHash);
    return AuthResult(
      success: true,
      user: record,
      syncedWithSheets: false,
      remoteHabits: const [],
      remoteMoods: const [],
      remoteReminders: const [],
    );
  }

  /// Logs in an existing user by verifying real credentials against Google Sheets
  /// (when connected) or local Hive registered accounts.
  Future<AuthResult> login({
    required String identifier,
    required String password,
  }) async {
    await loadConfig();
    final normId = _normalizeIdentifier(identifier);
    final passHash = hashPassword(password);

    // 1. Live Google Sheets Backend
    if (isGoogleSheetsConnected) {
      final remote = await _postToSheets({
        'action': 'login',
        'identifier': normId,
        'passwordHash': passHash,
      });

      if (remote != null) {
        if (remote['ok'] == true && remote['user'] is Map) {
          final record = AuthAccountRecord.fromMap(
            remote['user'] as Map<dynamic, dynamic>,
          );
          await _saveLocalUser(record, passHash);
          return AuthResult(
            success: true,
            user: record,
            syncedWithSheets: true,
            remoteHabits: remote['habits'] as List<dynamic>?,
            remoteMoods: remote['moods'] as List<dynamic>?,
            remoteReminders: remote['reminders'] as List<dynamic>?,
            remoteChats: remote['chats'] as List<dynamic>?,
          );
        }
        final code = remote['code'] as String? ?? '';
        if (code == 'NOT_FOUND') {
          return const AuthResult(
            success: false,
            errorBn: 'এই ইমেইল বা ফোন নম্বরে কোনো অ্যাকাউন্ট পাওয়া যায়নি। আগে নিবন্ধন করুন।',
            errorEn: 'No account found for this email or phone. Please register first.',
          );
        }
        if (code == 'WRONG_PASSWORD') {
          return const AuthResult(
            success: false,
            errorBn: 'পাসওয়ার্ড ভুল হয়েছে। আবার চেষ্টা করুন।',
            errorEn: 'Incorrect password. Please try again.',
          );
        }
      }
    }

    // 2. Local Hive verification
    final localUsers = _readLocalUsersMap();
    final found = localUsers[normId];
    if (found is! Map) {
      return const AuthResult(
        success: false,
        errorBn: 'এই ইমেইল বা ফোন নম্বরে কোনো অ্যাকাউন্ট পাওয়া যায়নি। আগে নিবন্ধন করুন।',
        errorEn: 'No account found for this email or phone. Please register first.',
      );
    }

    if ((found['passwordHash'] as String? ?? '') != passHash) {
      return const AuthResult(
        success: false,
        errorBn: 'পাসওয়ার্ড ভুল হয়েছে। আবার চেষ্টা করুন।',
        errorEn: 'Incorrect password. Please try again.',
      );
    }

    return AuthResult(
      success: true,
      user: AuthAccountRecord.fromMap(found),
      syncedWithSheets: false,
    );
  }

  Future<void> syncHabits(String userId, List<Map<String, dynamic>> habits) async {
    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'sync_habits',
      'userId': userId,
      'habits': habits,
    });
  }

  Future<void> syncMoods(String userId, List<Map<String, dynamic>> moods) async {
    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'sync_moods',
      'userId': userId,
      'moods': moods,
    });
  }

  Future<void> syncReminders(
    String userId,
    List<Map<String, dynamic>> reminders,
  ) async {
    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'sync_reminders',
      'userId': userId,
      'reminders': reminders,
    });
  }

  Future<void> savePrescription({
    required String userId,
    required String id,
    required String doctorName,
    required int medicineCount,
    required double savedBdt,
    required String summary,
    required List<Map<String, dynamic>> medicines,
  }) async {
    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'save_prescription',
      'id': id,
      'userId': userId,
      'doctorName': doctorName,
      'medicineCount': medicineCount,
      'savedBdt': savedBdt,
      'summary': summary,
      'medicines': medicines,
    });
  }

  Future<void> saveChatTurn({
    required String userId,
    required String userMessage,
    required String aiReply,
  }) async {
    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'save_chat',
      'userId': userId,
      'userMessage': userMessage,
      'aiReply': aiReply,
    });
  }

  Future<void> updateProfileUpazila(String userId, String upazila) async {
    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'update_profile',
      'userId': userId,
      'upazila': upazila,
    });
  }

  Future<void> updateUserLocation({
    required String userId,
    required String address,
    required double latitude,
    required double longitude,
    String? upazila,
  }) async {
    // Also update local registered user record so re-login preserves location offline
    final localUsers = _readLocalUsersMap();
    for (final entry in localUsers.entries) {
      if (entry.value is Map && (entry.value as Map)['userId'] == userId) {
        final updated = Map<String, dynamic>.from(entry.value as Map);
        updated['address'] = address;
        updated['latitude'] = latitude;
        updated['longitude'] = longitude;
        if (upazila != null && upazila.isNotEmpty) {
          updated['upazila'] = upazila;
        }
        localUsers[entry.key] = updated;
        await HiveStorageService.instance.write(
          AppConstants.boxUsers,
          'registered_users',
          localUsers,
        );
        break;
      }
    }

    if (userId.isEmpty || !isGoogleSheetsConnected) return;
    await _postToSheets({
      'action': 'update_profile',
      'userId': userId,
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
      if (upazila != null && upazila.isNotEmpty) 'upazila': upazila,
    });
  }

  /// Pushes the entire user profile (including address/coords), habits, moods,
  /// and reminders to Google Sheets in a single call.
  Future<bool> syncAllUserData({
    required String userId,
    required String fullName,
    required String identifier,
    required String upazila,
    required String address,
    required double latitude,
    required double longitude,
    required double cumulativeBdtSaved,
    required int prescriptionsScannedCount,
    required List<Map<String, dynamic>> habits,
    required List<Map<String, dynamic>> moods,
    required List<Map<String, dynamic>> reminders,
  }) async {
    await loadConfig();
    if (userId.isEmpty || !isGoogleSheetsConnected) return false;

    String passwordHash = '';
    final localUsers = _readLocalUsersMap();
    final found = localUsers[_normalizeIdentifier(identifier)];
    if (found is Map) {
      passwordHash = (found['passwordHash'] as String? ?? '');
    }

    final res = await _postToSheets({
      'action': 'sync_all',
      'userId': userId,
      'user': {
        'fullName': fullName,
        'identifier': _normalizeIdentifier(identifier),
        'passwordHash': passwordHash,
        'upazila': upazila,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'cumulativeBdtSaved': cumulativeBdtSaved,
        'prescriptionsScannedCount': prescriptionsScannedCount,
      },
      'habits': habits,
      'moods': moods,
      'reminders': reminders,
    });
    return res != null && res['ok'] == true;
  }
}
