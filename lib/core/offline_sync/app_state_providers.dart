import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/localization/app_locale.dart';
import 'package:shuchona/core/offline_sync/firebase_bootstrap_service.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/core/offline_sync/notification_service.dart';

/// Runtime language state — Defaults to Bangla (বাংলা).
class LocaleNotifier extends StateNotifier<AppLocale> {
  LocaleNotifier() : super(_loadInitial());

  static AppLocale _loadInitial() {
    final saved = HiveStorageService.instance.read<String>(
      AppConstants.boxProfile,
      'locale',
      defaultValue: 'bn',
    );
    return saved == 'en' ? AppLocale.en : AppLocale.bn;
  }

  void toggle() {
    state = state.toggled;
    HiveStorageService.instance
        .write(AppConstants.boxProfile, 'locale', state.name);
  }

  void setLocale(AppLocale locale) {
    state = locale;
    HiveStorageService.instance
        .write(AppConstants.boxProfile, 'locale', locale.name);
  }
}

final localeProvider = StateNotifierProvider<LocaleNotifier, AppLocale>((ref) {
  return LocaleNotifier();
});

/// One-tap High-Contrast / Dark Mode toggle (#090D16 pitch-slate + #38BDF8 electric blue).
class HighContrastNotifier extends StateNotifier<bool> {
  HighContrastNotifier()
      : super(
          HiveStorageService.instance.read<bool>(
                AppConstants.boxProfile,
                'high_contrast_dark',
                defaultValue: false,
              ) ??
              false,
        );

  void toggle() {
    state = !state;
    HiveStorageService.instance
        .write(AppConstants.boxProfile, 'high_contrast_dark', state);
  }
}

final highContrastDarkProvider =
    StateNotifierProvider<HighContrastNotifier, bool>((ref) {
  return HighContrastNotifier();
});

/// Zero-Trace Guest Mode — lets someone assist another person on a shared phone
/// without saving chat/prescription logs to the signed-in account.
final shgGuestModeProvider = StateProvider<bool>((ref) => false);

/// Offline-First Connectivity & Sync Queue State.
class OfflineSyncState {
  const OfflineSyncState({
    required this.isOnline,
    required this.simulatedOffline,
    required this.pendingQueueCount,
    required this.isSyncing,
    this.lastSyncedAt,
  });

  final bool isOnline;
  final bool simulatedOffline;
  final int pendingQueueCount;
  final bool isSyncing;
  final DateTime? lastSyncedAt;

  bool get effectivelyOnline => isOnline && !simulatedOffline;

  OfflineSyncState copyWith({
    bool? isOnline,
    bool? simulatedOffline,
    int? pendingQueueCount,
    bool? isSyncing,
    DateTime? lastSyncedAt,
  }) {
    return OfflineSyncState(
      isOnline: isOnline ?? this.isOnline,
      simulatedOffline: simulatedOffline ?? this.simulatedOffline,
      pendingQueueCount: pendingQueueCount ?? this.pendingQueueCount,
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }
}

class OfflineSyncNotifier extends StateNotifier<OfflineSyncState> {
  OfflineSyncNotifier()
      : super(
          OfflineSyncState(
            isOnline: true,
            simulatedOffline: false,
            pendingQueueCount:
                HiveStorageService.instance.getPendingSyncCount(),
            isSyncing: false,
            lastSyncedAt: DateTime.now(),
          ),
        ) {
    _listenConnectivity();
  }

  StreamSubscription<List<ConnectivityResult>>? _sub;

  void _listenConnectivity() {
    try {
      _sub = Connectivity().onConnectivityChanged.listen((results) {
        final connected = results.any((r) => r != ConnectivityResult.none);
        if (!mounted) return;
        state = state.copyWith(isOnline: connected);
        if (connected &&
            !state.simulatedOffline &&
            state.pendingQueueCount > 0) {
          syncNow();
        }
      });
    } catch (_) {}
  }

  void toggleSimulatedOffline() {
    final nextOffline = !state.simulatedOffline;
    state = state.copyWith(simulatedOffline: nextOffline);
    if (!nextOffline && state.isOnline && state.pendingQueueCount > 0) {
      syncNow();
    }
  }

  Future<void> recordSyncableAction({
    required String actionType,
    required Map<String, dynamic> anonymizedPayload,
  }) async {
    await HiveStorageService.instance.enqueueSyncAction(
      actionType: actionType,
      anonymizedPayload: anonymizedPayload,
    );
    final pending = HiveStorageService.instance.getPendingSyncCount();
    state = state.copyWith(pendingQueueCount: pending);
    if (state.effectivelyOnline) {
      await syncNow();
    }
  }

  Future<void> syncNow() async {
    if (!state.effectivelyOnline || state.isSyncing) return;
    state = state.copyWith(isSyncing: true);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await DemoFallbackService.instance.pushAnonymizedTelemetry(
      'shuchona_anonymized_events',
      {
        'syncedItems': state.pendingQueueCount,
        'piiStrippedOnDevice': true,
        'timestamp': DateTime.now().toIso8601String(),
      },
    );
    await HiveStorageService.instance.flushSyncQueue();
    if (mounted) {
      state = state.copyWith(
        pendingQueueCount: 0,
        isSyncing: false,
        lastSyncedAt: DateTime.now(),
      );
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final offlineSyncProvider =
    StateNotifierProvider<OfflineSyncNotifier, OfflineSyncState>((ref) {
  return OfflineSyncNotifier();
});

/// Real Authenticated User Session State (zero dummy data; persisted per user).
class UserSessionState {
  const UserSessionState({
    required this.isAuthenticated,
    required this.hasGivenInformedConsent,
    required this.userId,
    required this.fullName,
    required this.displayIdentifier,
    required this.upazila,
    required this.cumulativeBdtSaved,
    required this.prescriptionsScannedCount,
    this.address = '',
    this.latitude = 0.0,
    this.longitude = 0.0,
    this.syncedWithSheets = false,
  });

  final bool isAuthenticated;
  final bool hasGivenInformedConsent;
  final String userId;
  final String fullName;
  final String displayIdentifier;
  final String upazila;
  final double cumulativeBdtSaved;
  final int prescriptionsScannedCount;
  final String address;
  final double latitude;
  final double longitude;
  final bool syncedWithSheets;

  bool get isOnboardingComplete => isAuthenticated && hasGivenInformedConsent;
  bool get hasSetLocation =>
      address.trim().isNotEmpty && (latitude != 0.0 || longitude != 0.0);

  UserSessionState copyWith({
    bool? isAuthenticated,
    bool? hasGivenInformedConsent,
    String? userId,
    String? fullName,
    String? displayIdentifier,
    String? upazila,
    double? cumulativeBdtSaved,
    int? prescriptionsScannedCount,
    String? address,
    double? latitude,
    double? longitude,
    bool? syncedWithSheets,
  }) {
    return UserSessionState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      hasGivenInformedConsent:
          hasGivenInformedConsent ?? this.hasGivenInformedConsent,
      userId: userId ?? this.userId,
      fullName: fullName ?? this.fullName,
      displayIdentifier: displayIdentifier ?? this.displayIdentifier,
      upazila: upazila ?? this.upazila,
      cumulativeBdtSaved: cumulativeBdtSaved ?? this.cumulativeBdtSaved,
      prescriptionsScannedCount:
          prescriptionsScannedCount ?? this.prescriptionsScannedCount,
      address: address ?? this.address,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      syncedWithSheets: syncedWithSheets ?? this.syncedWithSheets,
    );
  }
}

class UserSessionNotifier extends StateNotifier<UserSessionState> {
  UserSessionNotifier() : super(_load());

  /// Bump when auth/session schema changes so upgrading an existing APK install
  /// always starts cleanly on the Login / Register screen without deleting
  /// registered users or their saved per-user data.
  static const int _currentAuthSchemaVersion = 3;

  static UserSessionState _load() {
    final s = HiveStorageService.instance;
    final schemaVer =
        s.read<int>(AppConstants.boxProfile, 'auth_schema_version') ?? 0;
    final savedAuth = s.read<bool>(AppConstants.boxProfile, 'is_auth') ?? false;
    final savedConsent =
        s.read<bool>(AppConstants.boxProfile, 'has_consent') ?? false;
    final userId = s.read<String>(AppConstants.boxProfile, 'user_id') ?? '';
    final identifier =
        s.read<String>(AppConstants.boxProfile, 'identifier') ?? '';

    if (schemaVer != _currentAuthSchemaVersion ||
        !savedAuth ||
        !savedConsent ||
        !userId.startsWith('usr_') ||
        identifier.trim().isEmpty) {
      return const UserSessionState(
        isAuthenticated: false,
        hasGivenInformedConsent: false,
        userId: '',
        fullName: '',
        displayIdentifier: '',
        upazila: 'Savar, Dhaka',
        cumulativeBdtSaved: 0,
        prescriptionsScannedCount: 0,
      );
    }

    return UserSessionState(
      isAuthenticated: true,
      hasGivenInformedConsent: savedConsent,
      userId: userId,
      fullName: s.read<String>(AppConstants.boxProfile, 'full_name') ?? '',
      displayIdentifier: identifier,
      upazila:
          s.read<String>(AppConstants.boxProfile, 'upazila') ?? 'Savar, Dhaka',
      cumulativeBdtSaved:
          (s.read<num>(AppConstants.boxProfile, 'bdt_saved_$userId') ?? 0)
              .toDouble(),
      prescriptionsScannedCount:
          (s.read<num>(AppConstants.boxProfile, 'rx_count_$userId') ?? 0)
              .toInt(),
      address: s.read<String>(AppConstants.boxProfile, 'address_$userId') ?? '',
      latitude:
          (s.read<num>(AppConstants.boxProfile, 'lat_$userId') ?? 0).toDouble(),
      longitude:
          (s.read<num>(AppConstants.boxProfile, 'lng_$userId') ?? 0).toDouble(),
      syncedWithSheets:
          s.read<bool>(AppConstants.boxProfile, 'synced_sheets') ?? false,
    );
  }

  /// Registers a real new user (Google Sheets DB + local Hive persistence).
  Future<AuthResult> register({
    required String fullName,
    required String identifier,
    required String password,
    required String upazila,
  }) async {
    final res = await GoogleSheetsDbService.instance.register(
      fullName: fullName,
      identifier: identifier,
      password: password,
      upazila: upazila,
    );
    if (!res.success || res.user == null) {
      return res;
    }

    await _applyAuthenticatedUser(
      res.user!,
      syncedWithSheets: res.syncedWithSheets,
      remoteHabits: res.remoteHabits,
      remoteMoods: res.remoteMoods,
      remoteReminders: res.remoteReminders,
      remoteChats: res.remoteChats,
    );
    return res;
  }

  /// Logs in an existing user against Google Sheets DB (or local registered store).
  Future<AuthResult> login({
    required String identifier,
    required String password,
  }) async {
    final res = await GoogleSheetsDbService.instance.login(
      identifier: identifier,
      password: password,
    );
    if (!res.success || res.user == null) {
      return res;
    }

    await _applyAuthenticatedUser(
      res.user!,
      syncedWithSheets: res.syncedWithSheets,
      remoteHabits: res.remoteHabits,
      remoteMoods: res.remoteMoods,
      remoteReminders: res.remoteReminders,
      remoteChats: res.remoteChats,
    );
    return res;
  }

  Future<void> _applyAuthenticatedUser(
    AuthAccountRecord user, {
    required bool syncedWithSheets,
    List<dynamic>? remoteHabits,
    List<dynamic>? remoteMoods,
    List<dynamic>? remoteReminders,
    List<dynamic>? remoteChats,
  }) async {
    final s = HiveStorageService.instance;

    // Seed per-user local cache with remote Google Sheets data when present
    if (remoteHabits != null) {
      await s.write(
        AppConstants.boxHabits,
        'habit_list_${user.userId}',
        remoteHabits,
      );
    }
    if (remoteMoods != null) {
      await s.write(
        AppConstants.boxMoods,
        'mood_logs_${user.userId}',
        remoteMoods,
      );
    }
    if (remoteReminders != null) {
      await s.write(
        AppConstants.boxReminders,
        'items_${user.userId}',
        remoteReminders,
      );
    }
    if (remoteChats != null && remoteChats.isNotEmpty) {
      await s.write(
        AppConstants.boxChats,
        'chats_${user.userId}',
        remoteChats,
      );
    }

    final savedBdt = syncedWithSheets
        ? user.cumulativeBdtSaved
        : (s.read<num>(AppConstants.boxProfile, 'bdt_saved_${user.userId}') ??
                user.cumulativeBdtSaved)
            .toDouble();
    final savedRx = syncedWithSheets
        ? user.prescriptionsScannedCount
        : (s.read<num>(AppConstants.boxProfile, 'rx_count_${user.userId}') ??
                user.prescriptionsScannedCount)
            .toInt();

    final resolvedAddress = user.address.isNotEmpty
        ? user.address
        : (s.read<String>(AppConstants.boxProfile, 'address_${user.userId}') ??
            '');
    final resolvedLat = user.latitude != 0.0
        ? user.latitude
        : (s.read<num>(AppConstants.boxProfile, 'lat_${user.userId}') ?? 0)
            .toDouble();
    final resolvedLng = user.longitude != 0.0
        ? user.longitude
        : (s.read<num>(AppConstants.boxProfile, 'lng_${user.userId}') ?? 0)
            .toDouble();

    await s.write(
      AppConstants.boxProfile,
      'auth_schema_version',
      _currentAuthSchemaVersion,
    );
    await s.write(AppConstants.boxProfile, 'is_auth', true);
    await s.write(AppConstants.boxProfile, 'has_consent', true);
    await s.write(AppConstants.boxProfile, 'user_id', user.userId);
    await s.write(AppConstants.boxProfile, 'full_name', user.fullName);
    await s.write(AppConstants.boxProfile, 'identifier', user.identifier);
    await s.write(AppConstants.boxProfile, 'upazila', user.upazila);
    await s.write(AppConstants.boxProfile, 'address_${user.userId}', resolvedAddress);
    await s.write(AppConstants.boxProfile, 'lat_${user.userId}', resolvedLat);
    await s.write(AppConstants.boxProfile, 'lng_${user.userId}', resolvedLng);
    await s.write(AppConstants.boxProfile, 'synced_sheets', syncedWithSheets);
    await s.write(
      AppConstants.boxProfile,
      'bdt_saved_${user.userId}',
      savedBdt,
    );
    await s.write(
      AppConstants.boxProfile,
      'rx_count_${user.userId}',
      savedRx,
    );

    state = UserSessionState(
      isAuthenticated: true,
      hasGivenInformedConsent: true,
      userId: user.userId,
      fullName: user.fullName,
      displayIdentifier: user.identifier,
      upazila: user.upazila,
      address: resolvedAddress,
      latitude: resolvedLat,
      longitude: resolvedLng,
      cumulativeBdtSaved: savedBdt,
      prescriptionsScannedCount: savedRx,
      syncedWithSheets: syncedWithSheets,
    );
  }

  Future<void> updateLocation({
    required String address,
    required double latitude,
    required double longitude,
    String? upazila,
  }) async {
    final nextUpazila =
        (upazila != null && upazila.trim().isNotEmpty) ? upazila.trim() : state.upazila;
    state = state.copyWith(
      address: address.trim(),
      latitude: latitude,
      longitude: longitude,
      upazila: nextUpazila,
    );
    if (state.userId.isNotEmpty) {
      final s = HiveStorageService.instance;
      await s.write(AppConstants.boxProfile, 'address_${state.userId}', address.trim());
      await s.write(AppConstants.boxProfile, 'lat_${state.userId}', latitude);
      await s.write(AppConstants.boxProfile, 'lng_${state.userId}', longitude);
      await s.write(AppConstants.boxProfile, 'upazila', nextUpazila);
      await GoogleSheetsDbService.instance.updateUserLocation(
        userId: state.userId,
        address: address.trim(),
        latitude: latitude,
        longitude: longitude,
        upazila: nextUpazila,
      );
    }
  }

  Future<void> updateUpazila(String upazila) async {
    state = state.copyWith(upazila: upazila);
    await HiveStorageService.instance
        .write(AppConstants.boxProfile, 'upazila', upazila);
    if (state.userId.isNotEmpty) {
      await GoogleSheetsDbService.instance
          .updateProfileUpazila(state.userId, upazila);
    }
  }

  Future<void> recordPrescriptionSavings(double savedBdt) async {
    final total = state.cumulativeBdtSaved + savedBdt;
    final count = state.prescriptionsScannedCount + 1;
    state = state.copyWith(
      cumulativeBdtSaved: total,
      prescriptionsScannedCount: count,
    );
    if (state.userId.isNotEmpty) {
      await HiveStorageService.instance
          .write(AppConstants.boxProfile, 'bdt_saved_${state.userId}', total);
      await HiveStorageService.instance
          .write(AppConstants.boxProfile, 'rx_count_${state.userId}', count);
    }
  }

  Future<void> signOutToOnboarding() async {
    state = const UserSessionState(
      isAuthenticated: false,
      hasGivenInformedConsent: false,
      userId: '',
      fullName: '',
      displayIdentifier: '',
      upazila: 'Savar, Dhaka',
      cumulativeBdtSaved: 0,
      prescriptionsScannedCount: 0,
    );
    await HiveStorageService.instance
        .write(AppConstants.boxProfile, 'is_auth', false);
    await HiveStorageService.instance
        .write(AppConstants.boxProfile, 'has_consent', false);
    await HiveStorageService.instance
        .write(AppConstants.boxProfile, 'user_id', '');
  }
}

final userSessionProvider =
    StateNotifierProvider<UserSessionNotifier, UserSessionState>((ref) {
  return UserSessionNotifier();
});

/// Tracks whether the startup "Set your address?" prompt has already been shown
/// in the current app session so we don't nag repeatedly.
final locationPromptShownProvider = StateProvider<bool>((ref) => false);

/// Dynamic per-user Smart Voice Reminders Provider (starts empty — zero dummy reminders!).
class RemindersNotifier extends StateNotifier<List<ScheduledVoiceReminder>> {
  RemindersNotifier(this._userId) : super(_loadInitial(_userId));

  final String _userId;

  String get _storageKey =>
      _userId.isEmpty ? 'items_guest' : 'items_$_userId';

  static List<ScheduledVoiceReminder> _loadInitial(String userId) {
    if (userId.isEmpty) return const [];
    final saved = HiveStorageService.instance
        .read<List<dynamic>>(AppConstants.boxReminders, 'items_$userId');
    if (saved != null && saved.isNotEmpty) {
      return saved
          .whereType<Map<dynamic, dynamic>>()
          .map(ScheduledVoiceReminder.fromMap)
          .toList();
    }
    return const [];
  }

  Future<void> _persist() async {
    if (_userId.isEmpty) return;
    final serialized = state.map((r) => r.toMap()).toList();
    await HiveStorageService.instance.write(
      AppConstants.boxReminders,
      _storageKey,
      serialized,
    );
    await GoogleSheetsDbService.instance.syncReminders(_userId, serialized);
  }

  Future<void> addOrUpdateReminders(
    List<ScheduledVoiceReminder> newItems,
  ) async {
    final map = {for (final r in state) r.id: r};
    for (final item in newItems) {
      map[item.id] = item;
      await NotificationService.instance.scheduleDailyReminder(item);
    }
    state = map.values.toList()
      ..sort(
        (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
    await _persist();
  }

  Future<void> toggleReminder(int id) async {
    state = [
      for (final r in state)
        if (r.id == id) r.copyWith(enabled: !r.enabled) else r,
    ];
    final target = state.firstWhere((r) => r.id == id);
    if (target.enabled) {
      await NotificationService.instance.scheduleDailyReminder(target);
    } else {
      await NotificationService.instance.cancelReminder(id);
    }
    await _persist();
  }

  Future<void> removeReminder(int id) async {
    state = state.where((r) => r.id != id).toList();
    await NotificationService.instance.cancelReminder(id);
    await _persist();
  }
}

final remindersProvider =
    StateNotifierProvider<RemindersNotifier, List<ScheduledVoiceReminder>>((ref) {
  final userId = ref.watch(userSessionProvider.select((s) => s.userId));
  return RemindersNotifier(userId);
});
