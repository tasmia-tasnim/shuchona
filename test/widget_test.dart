import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shuchona/app.dart';
import 'package:shuchona/core/localization/app_locale.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/seed_data/blood_donors_seed.dart';
import 'package:shuchona/core/seed_data/dgda_dims_drug_dataset.dart';
import 'package:shuchona/core/seed_data/red_flag_rules.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_engine.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_models.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';

void main() {
  group('SHUCHONA Clinical Safety & PrescribeSafe AI Engine', () {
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

      // Duplicate Paracetamol (Napa Extend + Ace Plus) caught deterministically
      expect(
        result.ddiAlerts.any((a) => a.isDuplicateIngredient),
        isTrue,
      );
      // Fesol-Z at 74% triggers <85% Amber Pharmacist Verification Gate
      expect(result.lowConfidenceCount, equals(1));
      // Generic savings in BDT ৳ should be positive
      expect(result.totalSavingsBdt, greaterThan(50));

      // Voice dosage scheduler must NOT auto-schedule <85% unverified drugs
      final alarms = PrescribeSafeEngine.buildVoiceDosageAlarms(result);
      expect(alarms.isNotEmpty, isTrue);
      expect(
        alarms.any((a) => a.titleEn.contains('Fesol-Z')),
        isFalse,
      );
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
      // High-confidence medicine outside local DGDA table should NOT be flagged low OCR
      expect(med.needsPharmacistVerification, isFalse);
      expect(med.durationDays, equals(30));
      expect(med.basicDescriptionEn, contains('hair'));
      expect(med.dosageInstructionEn, contains('30 days'));
      expect(result.totalSavingsBdt, equals(0));
    });

    test('Blood donor network enforces 90-day medical cooldown', () {
      final inCooldown = BloodDonorsSeed.donors.where((d) => !d.isEligible);
      final eligible = BloodDonorsSeed.donors.where((d) => d.isEligible);
      expect(inCooldown.isNotEmpty, isTrue);
      expect(eligible.isNotEmpty, isTrue);
      for (final d in inCooldown) {
        expect(d.daysSinceLastDonation, lessThan(90));
      }
    });

    test('Chatbot welcome message localizes between Bangla and English', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initialMsg = container.read(chatbotProvider).messages.first;
      expect(initialMsg.localizedText(AppLocale.bn), contains('সূচনা'));
      expect(initialMsg.localizedText(AppLocale.en), contains('SHUCHONA'));
    });
  });

  testWidgets(
      'SHUCHONA auto-logs into Demo Mode and omits removed Leaderboard & NGO features',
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

    // Testers land directly on Home Dashboard without credentials
    expect(find.textContaining('সূচনা'), findsWidgets);
    expect(find.text('কথা বলে সাহায্য নিন'), findsOneWidget);

    // Removed features must not appear on Home Dashboard
    expect(find.text('দলের অগ্রগতি'), findsNothing);
    expect(find.text('এনজিও প্রতিবেদন'), findsNothing);

    // Signing out opens the Audio-Visual Onboarding & Consent flow cleanly
    await container.read(userSessionProvider.notifier).signOutToOnboarding();
    await tester.pumpAndSettle();

    expect(find.text('অফলাইন ডেমো মোডে সরাসরি শুরু করুন'), findsOneWidget);

    await tester.tap(find.text('অফলাইন ডেমো মোডে সরাসরি শুরু করুন'));
    await tester.pumpAndSettle();

    expect(find.text('তথ্য গোপনীয়তা ও অবহিত সম্মতি'), findsOneWidget);
    expect(find.text('আমি সম্মত ও এগিয়ে যান'), findsOneWidget);
  });
}
