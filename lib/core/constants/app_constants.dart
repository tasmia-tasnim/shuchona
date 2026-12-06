/// App-wide constants, helplines, Upazila list, and configuration keys.
abstract final class AppConstants {
  /// Passed via: flutter run --dart-define=GROQ_API_KEY=your_key
  /// Or loaded automatically from gitignored assets/config/api_keys.json
  static const String groqApiKey = String.fromEnvironment(
    'GROQ_API_KEY',
    defaultValue: '',
  );

  static const String groqChatEndpoint =
      'https://api.groq.com/openai/v1/chat/completions';

  /// Prioritized Groq multilingual chat models (automatic fallback if rate-limited)
  static const List<String> groqChatModels = [
    'openai/gpt-oss-120b',
    'qwen/qwen3.8-27b',
    'openai/gpt-oss-20b',
  ];

  /// Groq multimodal vision model used for reading ANY prescription photo
  static const String groqVisionModel = 'qwen/qwen3.8-27b';

  /// Google Sheets Database Spreadsheet ID
  static const String googleSheetId =
      '1IOXbPoLL0WFBYmyNXorz0thZGcVqJk4CLMWH7Z_Z-_M';

  /// Deployed Google Apps Script Web App URL for live read/write to Google Sheets
  /// Passed via --dart-define=GOOGLE_SHEETS_WEBAPP_URL=... or gitignored assets/config/api_keys.json
  static const String googleSheetsWebAppUrl = String.fromEnvironment(
    'GOOGLE_SHEETS_WEBAPP_URL',
    defaultValue: '',
  );

  /// Passed via: flutter run --dart-define=GEMINI_API_KEY=your_key
  static const String geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );

  static const String geminiModel = 'gemini-2.0-flash';

  /// National Bangladesh Emergency & Health Helplines
  static const String shasthoBatayonHelpline = '16263';
  static const String nationalEmergencyHelpline = '999';
  static const String womenChildrenHelpline = '109';
  static const String kaanPeteRoiHelpline = '01779554391';
  static const String monerBondhuHelpline = '01776632344';

  /// PrescribeSafe confidence gate threshold (85%)
  static const double ocrConfidenceThreshold = 0.85;

  /// Supported Upazilas / Districts across Bangladesh
  static const List<String> bangladeshUpazilas = [
    'Savar, Dhaka',
    'Dhamrai, Dhaka',
    'Cumilla Sadar, Cumilla',
    'Bogura Sadar, Bogura',
    'Rangpur Sadar, Rangpur',
    'Sylhet Sadar, Sylhet',
    'Mymensingh Sadar, Mymensingh',
    'Jessore Sadar, Jashore',
  ];

  static const Map<String, String> upazilaBanglaNames = {
    'Savar, Dhaka': 'সাভার, ঢাকা',
    'Dhamrai, Dhaka': 'ধামরাই, ঢাকা',
    'Cumilla Sadar, Cumilla': 'কুমিল্লা সদর, কুমিল্লা',
    'Bogura Sadar, Bogura': 'বগুড়া সদর, বগুড়া',
    'Rangpur Sadar, Rangpur': 'রংপুর সদর, রংপুর',
    'Sylhet Sadar, Sylhet': 'সিলেট সদর, সিলেট',
    'Mymensingh Sadar, Mymensingh': 'ময়মনসিংহ সদর, ময়মনসিংহ',
    'Jessore Sadar, Jashore': 'যশোর সদর, যশোর',
  };

  /// Hive Box Names
  static const String boxProfile = 'shuchona_profile';
  static const String boxUsers = 'shuchona_users';
  static const String boxHabits = 'shuchona_habits';
  static const String boxMoods = 'shuchona_moods';
  static const String boxSyncQueue = 'shuchona_sync_queue';
  static const String boxPrescriptions = 'shuchona_prescriptions';
  static const String boxReminders = 'shuchona_reminders';
  static const String boxChats = 'shuchona_chats';
}
