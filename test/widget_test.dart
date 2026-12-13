import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shuchona/app.dart';
import 'package:shuchona/core/localization/app_locale.dart';
import 'package:shuchona/core/location/osm_service.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/seed_data/dgda_dims_drug_dataset.dart';
import 'package:shuchona/core/seed_data/habits_seed.dart';
import 'package:shuchona/core/seed_data/red_flag_rules.dart';
import 'package:shuchona/features/habit_tracker/habit_tracker_provider.dart';
import 'package:shuchona/features/mental_wellness/mental_wellness_provider.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_engine.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_models.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';

void main() {
  group('SHUCHONA Clinical Safety, AI PrescribeSafe & Dynamic Auth', () {
    test('DGDA/DIMS dataset contains at least 35 Bangladeshi drugs', () {
      expect(DgdaDimsDrugDataset.drugs.length, greaterThanOrEqualTo(35));
    });

    test('Tier 1 Red-Flag Engine intercepts Bangla & English emergency inputs', () {
      final bnMatch = RedFlagEngine.evaluate('আমার অতিরিক্ত রক্তপাত হচ্ছে');
      expect(bnMatch, isNotNull);
      expect(bnMatch!.ruleId, equals('severe_hemorrhage'));

      final enMatch =
          RedFlagEngine.evaluate('Hard fixed breast lump with skin dimpling');
      expect(enMatch, isNotNull);
      expect(enMatch!.ruleId, equals('breast_red_flag'));

      final safeMatch = RedFlagEngine.evaluate('Mild headache after walking');
      expect(safeMatch, isNull);
    });

    test('PrescribeSafe flags duplicate Paracetamol, <85% OCR gate, and BDT savings', () {
      final result = PrescribeSafeEngine.analyzeExtracted(
        doctorName: 'Dr. M. A. Rahman',
        clinicName: 'Savar Health Care',
        patientInfo: 'Age 28Y (Female)',
        clinicalNotes: 'Fever & acidity',
        rawItems: const [
          RawExtractedMed(
            brandName: 'Nexum',
            genericName: 'Esomeprazole',
            dosageForm: 'Tab',
            strength: '20mg',
            scheduleCode: '1+0+1',
            mealInstruction: 'before_meal',
            durationDays: 14,
            ocrConfidence: 0.96,
          ),
          RawExtractedMed(
            brandName: 'Napa Extend',
            genericName: 'Paracetamol',
            dosageForm: 'Tab',
            strength: '665mg',
            scheduleCode: '1+0+1',
            mealInstruction: 'after_meal',
            durationDays: 5,
            ocrConfidence: 0.95,
          ),
          RawExtractedMed(
            brandName: 'Ace Plus',
            genericName: 'Paracetamol + Caffeine',
            dosageForm: 'Tab',
            strength: '500mg+65mg',
            scheduleCode: '1+1+1',
            mealInstruction: 'after_meal',
            durationDays: 5,
            ocrConfidence: 0.93,
          ),
          RawExtractedMed(
            brandName: 'Fesol-Z',
            genericName: 'Iron + Folic Acid + Zinc',
            dosageForm: 'Cap',
            strength: '50mg',
            scheduleCode: '0+1+0',
            mealInstruction: 'after_meal',
            durationDays: 30,
            ocrConfidence: 0.74,
          ),
        ],
        usedLiveVisionApi: true,
      );

      expect(result.ddiAlerts.any((a) => a.isDuplicateIngredient), isTrue);
      expect(result.lowConfidenceCount, equals(1));
      expect(result.totalSavingsBdt, greaterThan(50));

      final alarms = PrescribeSafeEngine.buildVoiceDosageAlarms(result);
      expect(alarms.isNotEmpty, isTrue);
      expect(alarms.any((a) => a.titleEn.contains('Fesol-Z')), isFalse);
    });

    test('PrescribeSafe works for arbitrary non-DGDA medicines with AI description & duration', () {
      final result = PrescribeSafeEngine.analyzeExtracted(
        doctorName: 'Dr. Sarah Khan',
        clinicName: 'City Dermatology Clinic',
        patientInfo: 'Age 26Y',
        clinicalNotes: 'Follow up after 1 month',
        overallSummaryBn: 'চুল পড়া ও ভিটামিনের ঘাটতির জন্য প্রেসক্রিপশন।',
        overallSummaryEn: 'Prescription for hair fall and vitamin support.',
        rawItems: const [
          RawExtractedMed(
            brandName: 'Biotin Forte',
            genericName: 'Biotin',
            dosageForm: 'Tab',
            strength: '5mg',
            scheduleCode: '0+1+0',
            mealInstruction: 'after_meal',
            durationDays: 30,
            durationTextBn: 'মোট ৩০ দিন — প্রতিদিন দুপুরে খাওয়ার পরে ১টি',
            durationTextEn: 'For 30 days — 1 tablet daily after lunch',
            basicDescriptionBn: 'চুল ও নখের স্বাস্থ্য ভালো রাখতে ব্যবহৃত ভিটামিন।',
            basicDescriptionEn: 'A B-vitamin supplement supporting hair and nail health.',
            specialInstructionsBn: 'প্রচুর পানি পান করুন',
            specialInstructionsEn: 'Drink plenty of water',
            ocrConfidence: 0.94,
          ),
        ],
        usedLiveVisionApi: true,
      );

      expect(result.items.length, equals(1));
      final med = result.items.first;
      expect(med.needsPharmacistVerification, isFalse);
      expect(med.durationDays, equals(30));
      expect(med.basicDescriptionEn, contains('hair'));
      expect(med.dosageInstructionEn, contains('30 days'));
      expect(result.totalSavingsBdt, equals(0));
    });

    test('Real dynamic register & login validates credentials and starts with zero dummy data', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Fresh app starts unauthenticated (no fake auto-demo user)
      expect(container.read(userSessionProvider).isAuthenticated, isFalse);

      // Login with unregistered user fails
      final badLogin = await container.read(userSessionProvider.notifier).login(
            identifier: 'nobody@example.com',
            password: 'secret',
          );
      expect(badLogin.success, isFalse);

      // Register real new user succeeds
      final reg = await container.read(userSessionProvider.notifier).register(
            fullName: 'Tasmia Tasnim',
            identifier: 'tasmia@example.com',
            password: 'mypassword',
            upazila: 'Savar, Dhaka',
          );
      expect(reg.success, isTrue);
      expect(container.read(userSessionProvider).fullName, equals('Tasmia Tasnim'));
      expect(container.read(userSessionProvider).cumulativeBdtSaved, equals(0));
      expect(container.read(userSessionProvider).prescriptionsScannedCount, equals(0));

      // Zero dummy habits, moods, or reminders for a fresh registered user
      expect(container.read(habitTrackerProvider), isEmpty);
      expect(container.read(mentalWellnessProvider).sevenDayMoods, isEmpty);
      expect(container.read(remindersProvider), isEmpty);

      // Sign out and verify wrong password is rejected, right password succeeds
      await container.read(userSessionProvider.notifier).signOutToOnboarding();
      final wrongPass = await container.read(userSessionProvider.notifier).login(
            identifier: 'tasmia@example.com',
            password: 'wrongpassword',
          );
      expect(wrongPass.success, isFalse);

      final goodLogin = await container.read(userSessionProvider.notifier).login(
            identifier: 'tasmia@example.com',
            password: 'mypassword',
          );
      expect(goodLogin.success, isTrue);
      expect(container.read(userSessionProvider).fullName, equals('Tasmia Tasnim'));

      // Reset session cleanly for subsequent widget tests
      await container.read(userSessionProvider.notifier).signOutToOnboarding();
    });

    test('Habit streak maintains across 1 missed day and breaks after 2 days missed in a row', () {
      final today = DateTime(2026, 12, 6);

      // Consecutive 3 days -> streak 3
      final s1 = HabitStreakCalculator.compute(
        ['2026-12-04', '2026-12-05', '2026-12-06'],
        today: today,
      );
      expect(s1.streakDays, equals(3));
      expect(s1.completedToday, isTrue);
      expect(s1.streakBroken, isFalse);

      // Missed 1 single day (Dec 5) then checked in Dec 6 -> streak maintained (2)
      final s2 = HabitStreakCalculator.compute(
        ['2026-12-04', '2026-12-06'],
        today: today,
      );
      expect(s2.streakDays, equals(2));
      expect(s2.streakBroken, isFalse);

      // Missed yesterday (Dec 5), today (Dec 6) still open -> streak maintained + warning
      final s3 = HabitStreakCalculator.compute(
        ['2026-12-03', '2026-12-04'],
        today: today,
      );
      expect(s3.streakDays, equals(2));
      expect(s3.missedOneDayWarning, isTrue);
      expect(s3.streakBroken, isFalse);

      // Missed 2 consecutive days (Dec 4 & Dec 5), today Dec 6 not checked in -> broken (0)
      final s4 = HabitStreakCalculator.compute(
        ['2026-12-02', '2026-12-03'],
        today: today,
      );
      expect(s4.streakDays, equals(0));
      expect(s4.streakBroken, isTrue);

      // Missed 2 consecutive days (Dec 4 & Dec 5), then checked in Dec 6 -> fresh streak (1)
      final s5 = HabitStreakCalculator.compute(
        ['2026-12-02', '2026-12-03', '2026-12-06'],
        today: today,
      );
      expect(s5.streakDays, equals(1));
      expect(s5.completedToday, isTrue);
      expect(s5.streakBroken, isFalse);
    });

    test('AI habit suggestion parser extracts Bangla & English habits from Groq JSON', () {
      const sampleJson = '''
      {
        "habits": [
          {
            "titleBn": "প্রতিদিন শাকসবজি ও ডিম খাওয়া",
            "titleEn": "Eat iron-rich greens and eggs daily",
            "reasonBn": "চুল পড়া কমাতে আয়রন ও প্রোটিন সাহায্য করে।",
            "reasonEn": "Iron and protein help reduce hair thinning.",
            "emoji": "🥬",
            "kind": "buildHealthy"
          }
        ]
      }
      ''';
      final parsed = GeminiAiService.instance.parseSuggestedHabitsJson(sampleJson);
      expect(parsed.length, equals(1));
      expect(parsed.first.titleEn, contains('iron-rich'));
      expect(parsed.first.emoji, equals('🥬'));
      expect(parsed.first.isQuitHabit, isFalse);
    });

    test('Chatbot welcome message localizes between Bangla and English', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initialMsg = container.read(chatbotProvider).messages.first;
      expect(initialMsg.localizedText(AppLocale.bn), contains('সূচনা'));
      expect(initialMsg.localizedText(AppLocale.en), contains('SHUCHONA'));
    });

    test('Mood-support chat comforts user and mood re-check updates logged mood', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Start mood-support chat after a low mood check-in (score 1)
      container.read(chatbotProvider.notifier).startMoodSupportSession(moodScore: 1);
      final started = container.read(chatbotProvider);
      expect(started.moodSupportScore, equals(1));
      expect(started.messages.last.isUser, isFalse);
      expect(started.messages.last.localizedText(AppLocale.en), contains('wrong'));

      // Submit improved mood re-check (score 4)
      await container.read(chatbotProvider.notifier).submitMoodRecheck(4);
      final updated = container.read(chatbotProvider);
      expect(updated.showMoodRecheckCard, isFalse);
      expect(updated.moodSupportScore, isNull);
      expect(container.read(mentalWellnessProvider).todayMoodScore, equals(4));
      expect(updated.messages.last.isUser, isFalse);
      expect(updated.messages.last.localizedText(AppLocale.en), contains('lighter'));
      expect(
        updated.messages.last.localizedText(AppLocale.en),
        contains('updated your mood'),
      );
    });

    test('HabitTracker supports manual creation, AI suggestion start, multi-day streak & deletion', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(userSessionProvider.notifier).register(
            fullName: 'Habit Tester',
            identifier: 'habits.test@example.com',
            password: 'password123',
            upazila: 'Savar, Dhaka',
          );

      final notifier = container.read(habitTrackerProvider.notifier);

      // 1. Manually create a habit and track streak across days
      await notifier.addCustomHabit(
        titleBn: 'পানি পান',
        titleEn: 'Drink 8 glasses of water',
        emoji: '💧',
        kind: HabitKind.buildHealthy,
      );
      expect(container.read(habitTrackerProvider).length, equals(1));
      final customId = container.read(habitTrackerProvider).first.id;

      // Day 1 & Day 2 check-in -> streak == 2
      await notifier.toggleHabitToday(
        customId,
        nowOverride: DateTime(2026, 12, 11),
      );
      await notifier.toggleHabitToday(
        customId,
        nowOverride: DateTime(2026, 12, 12),
      );
      final day2Habit =
          container.read(habitTrackerProvider).firstWhere((h) => h.id == customId);
      expect(day2Habit.streakDays, equals(2));

      // 2. Start an AI-suggested habit
      await notifier.startSuggestedHabit(
        const SuggestedHabit(
          id: 'ai_1',
          titleBn: 'শাকসবজি ও ডিম খাওয়া',
          titleEn: 'Eat iron-rich greens & eggs',
          reasonBn: 'চুল পড়া কমাতে সাহায্য করে।',
          reasonEn: 'Helps reduce hair thinning.',
          emoji: '🥬',
          isQuitHabit: false,
        ),
      );
      expect(container.read(habitTrackerProvider).length, equals(2));
      expect(
        container.read(habitTrackerProvider).any((h) => h.aiSuggested),
        isTrue,
      );

      // 3. Delete custom habit
      await notifier.removeHabit(customId);
      expect(container.read(habitTrackerProvider).length, equals(1));

      await container.read(userSessionProvider.notifier).signOutToOnboarding();
    });

    test('OsmService parses hospitals, computes foot & car ETA, and AI dept matcher works', () async {
      final parsed = OsmService.instance.parseNominatimFacilities(
        [
          {
            'place_id': 101,
            'name': 'Square Hospital',
            'display_name': 'Square Hospital, Panthapath, Dhanmondi, Dhaka',
            'lat': '23.7528',
            'lon': '90.3816',
            'type': 'hospital',
            'extratags': {
              'healthcare:speciality': 'cardiology;gynecology',
              'emergency': 'yes',
            },
          },
        ],
        originLat: 23.7461,
        originLng: 90.3742,
      );
      expect(parsed.length, equals(1));
      expect(parsed.first.isHospital, isTrue);
      expect(parsed.first.specialities, contains('cardiology'));

      final carMin = OsmService.estimateMinutes(2.0, TravelMode.car);
      final footMin = OsmService.estimateMinutes(2.0, TravelMode.foot);
      expect(footMin, greaterThan(carMin));

      final dept = await GeminiAiService.instance.suggestDepartmentsForQuery(
        query: 'chest pain',
        isOnline: false,
      );
      expect(dept.isEmergency, isTrue);
      expect(
        dept.departments.any((d) => d.nameEn.toLowerCase().contains('cardiology')),
        isTrue,
      );
    });

    test('UserSessionNotifier persists user address & coordinates cleanly', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(userSessionProvider.notifier).register(
            fullName: 'Location Tester',
            identifier: 'loc.test@example.com',
            password: 'password123',
            upazila: 'Savar, Dhaka',
          );
      expect(container.read(userSessionProvider).hasSetLocation, isFalse);

      await container.read(userSessionProvider.notifier).updateLocation(
            address: 'Road 4, Dhanmondi, Dhaka',
            latitude: 23.7461,
            longitude: 90.3742,
          );
      final updated = container.read(userSessionProvider);
      expect(updated.hasSetLocation, isTrue);
      expect(updated.address, equals('Road 4, Dhanmondi, Dhaka'));

      await container.read(userSessionProvider.notifier).signOutToOnboarding();
    });

    test('Multi-user register & login keeps each individual user completely isolated', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Register User A and add a habit
      final regA = await container.read(userSessionProvider.notifier).register(
            fullName: 'User Alpha',
            identifier: 'alpha@example.com',
            password: 'passA',
            upazila: 'Savar, Dhaka',
          );
      expect(regA.success, isTrue);
      await container.read(habitTrackerProvider.notifier).addCustomHabit(
            titleBn: 'আলফা অভ্যাস',
            titleEn: 'Alpha Habit',
            emoji: '💧',
            kind: HabitKind.buildHealthy,
          );
      expect(container.read(habitTrackerProvider).length, equals(1));

      // Sign out and register User B -> must see ZERO of User A's habits
      await container.read(userSessionProvider.notifier).signOutToOnboarding();
      expect(container.read(userSessionProvider).isAuthenticated, isFalse);

      final regB = await container.read(userSessionProvider.notifier).register(
            fullName: 'User Beta',
            identifier: 'beta@example.com',
            password: 'passB',
            upazila: 'Cumilla Sadar, Cumilla',
          );
      expect(regB.success, isTrue);
      expect(container.read(userSessionProvider).fullName, equals('User Beta'));
      expect(container.read(habitTrackerProvider), isEmpty);

      // Sign out and log back in as User A -> User A's habit is restored
      await container.read(userSessionProvider.notifier).signOutToOnboarding();
      final loginA = await container.read(userSessionProvider.notifier).login(
            identifier: 'alpha@example.com',
            password: 'passA',
          );
      expect(loginA.success, isTrue);
      expect(container.read(userSessionProvider).fullName, equals('User Alpha'));
      expect(container.read(habitTrackerProvider).length, equals(1));

      await container.read(userSessionProvider.notifier).signOutToOnboarding();
    });
  });

  testWidgets(
      'SHUCHONA prompts for address when unset, shows Account tab, and omits removed features',
      (WidgetTester tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ShuchonaApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Unauthenticated users land on Login / Register screen
    expect(find.text('লগইন'), findsOneWidget);
    expect(find.text('নতুন নিবন্ধন'), findsOneWidget);

    // Register programmatically -> lands on Home and prompts to set address
    await container.read(userSessionProvider.notifier).register(
          fullName: 'Tasmia',
          identifier: 'tasmia.ui@example.com',
          password: 'password123',
          upazila: 'Savar, Dhaka',
        );
    await tester.pumpAndSettle();

    // Startup "Set your address?" prompt appears when address is not set
    expect(find.text('আপনার ঠিকানা সেট করতে চান?'), findsOneWidget);
    await tester.tap(find.text('পরে করবো'));
    await tester.pumpAndSettle();

    expect(find.text('সূচনা আপনার পাশে আছে'), findsOneWidget);
    expect(find.text('সূচনার সাথে চ্যাট করুন'), findsOneWidget);
    // Account tab is visible in navigation
    expect(find.text('অ্যাকাউন্ট'), findsOneWidget);

    // Removed features must NOT appear anywhere
    expect(find.text('নারী স্বাস্থ্য গাইড'), findsNothing);
    expect(find.text('জরুরি রক্তের সহায়তা'), findsNothing);
    expect(find.text('দলের অগ্রগতি'), findsNothing);
    expect(find.text('এনজিও প্রতিবেদন'), findsNothing);
  });
}
