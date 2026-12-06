import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/app.dart';
import 'package:shuchona/core/offline_sync/firebase_bootstrap_service.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/core/offline_sync/hive_storage_service.dart';
import 'package:shuchona/core/offline_sync/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 0. Load local gitignored API keys (assets/config/api_keys.json) if present
  await GeminiAiService.instance.loadLocalApiKeys();

  // 1. Offline-first Hive local cache (users, habits, moods, alarms, sync queue)
  await HiveStorageService.instance.init();

  // 1b. Load Google Sheets Web App backend URL (from env, gitignored config, or Hive)
  await GoogleSheetsDbService.instance.loadConfig();

  // 2. Graceful Firebase Core + Offline Firestore init with DemoFallbackService
  await DemoFallbackService.instance.initialize();

  // 3. Local voice-assisted notification engine (Asia/Dhaka timezone)
  await NotificationService.instance.init();

  runApp(const ProviderScope(child: ShuchonaApp()));
}
