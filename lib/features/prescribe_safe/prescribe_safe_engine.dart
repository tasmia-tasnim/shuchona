import 'dart:typed_data';
import 'package:shuchona/core/offline_sync/notification_service.dart';
import 'package:shuchona/core/seed_data/ddi_matrix.dart';
import 'package:shuchona/core/seed_data/dgda_dims_drug_dataset.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_models.dart';
import 'package:uuid/uuid.dart';

/// Pipeline A: PrescribeSafe AI Engine
/// 1. Accepts extracted medicines from ANY prescription via live Vision AI
/// 2. Preserves AI plain-language medicine descriptions & prescription-specific notes
/// 3. Parses clinical shorthand (`1+0+1`, `before_meal`, days) into Bangla/English guidance
/// 4. Grounds matched drugs in DGDA/DIMS dataset for DDI checks & BDT generic savings
/// 5. Applies <85% OCR Confidence Gate -> Pharmacist Verification Flag
/// 6. Generates Bangla & English Voice Dosage Reminder schedules
abstract final class PrescribeSafeEngine {
  static const _uuid = Uuid();

  static PrescriptionAnalysisResult analyzeExtracted({
    required String doctorName,
    required String clinicName,
    required String patientInfo,
    required String clinicalNotes,
    required List<RawExtractedMed> rawItems,
    required bool usedLiveVisionApi,
    String overallSummaryBn = '',
    String overallSummaryEn = '',
    bool isPregnantContext = false,
    Uint8List? capturedImageBytes,
  }) {
    final decodedItems = <DecodedMedicationItem>[];
    final matchedDrugs = <DgdaDrugEntry>[];

    for (final raw in rawItems) {
      var matched = DgdaDimsDrugDataset.findByBrandOrGeneric(raw.brandName);
      if (matched == null && raw.genericName.trim().isNotEmpty) {
        matched = DgdaDimsDrugDataset.findByBrandOrGeneric(raw.genericName);
      }
      if (matched != null) {
        matchedDrugs.add(matched);
      }
      final cheaper = matched != null
          ? DgdaDimsDrugDataset.findCheaperGenericAlternative(matched)
          : null;

      final effectiveDays = raw.durationDays > 0 ? raw.durationDays : 1;
      final dailyUnits = _parseDailyUnits(raw.scheduleCode);
      final totalUnits = (dailyUnits * effectiveDays).clamp(1, 360);

      // Only compute BDT course cost when the drug exists in our verified price list
      final brandUnitPrice = matched?.unitPriceBdt ?? 0.0;
      final genericUnitPrice = cheaper?.unitPriceBdt ?? brandUnitPrice;

      final (fallbackBn, fallbackEn) = buildSpokenDosageInstruction(
        brandName: raw.brandName,
        dosageForm: raw.dosageForm,
        scheduleCode: raw.scheduleCode,
        mealInstruction: raw.mealInstruction,
        durationDays: raw.durationDays,
      );

      final dosageBn = raw.durationTextBn.trim().isNotEmpty
          ? raw.durationTextBn.trim()
          : fallbackBn;
      final dosageEn = raw.durationTextEn.trim().isNotEmpty
          ? raw.durationTextEn.trim()
          : fallbackEn;

      final descBn = raw.basicDescriptionBn.trim().isNotEmpty
          ? raw.basicDescriptionBn.trim()
          : (matched?.purposeBn ??
              'এই ওষুধটির বিস্তারিত জানতে আপনার ডাক্তার বা ফার্মাসিস্টের সাথে কথা বলুন।');
      final descEn = raw.basicDescriptionEn.trim().isNotEmpty
          ? raw.basicDescriptionEn.trim()
          : (matched?.purposeEn ??
              'Consult your doctor or pharmacist for details about this medicine.');

      final resolvedGeneric = raw.genericName.trim().isNotEmpty
          ? raw.genericName.trim()
          : (matched?.genericName ?? '');

      decodedItems.add(
        DecodedMedicationItem(
          rawBrandName: raw.brandName,
          genericName: resolvedGeneric,
          dosageForm: raw.dosageForm,
          strength: raw.strength.isNotEmpty
              ? raw.strength
              : (matched?.strength ?? ''),
          scheduleCode: raw.scheduleCode,
          mealInstruction: raw.mealInstruction,
          durationDays: raw.durationDays,
          ocrConfidence: raw.ocrConfidence,
          matchedDrug: matched,
          cheaperGeneric: cheaper,
          dosageInstructionBn: dosageBn,
          dosageInstructionEn: dosageEn,
          basicDescriptionBn: descBn,
          basicDescriptionEn: descEn,
          specialInstructionsBn: raw.specialInstructionsBn.trim(),
          specialInstructionsEn: raw.specialInstructionsEn.trim(),
          totalUnitsRequired: totalUnits,
          brandCourseCostBdt: brandUnitPrice * totalUnits,
          genericCourseCostBdt: genericUnitPrice * totalUnits,
        ),
      );
    }

    final alerts = DdiMatrix.analyzeDrugs(
      matchedDrugs,
      isPregnant: isPregnantContext,
    );

    return PrescriptionAnalysisResult(
      id: _uuid.v4(),
      doctorName: doctorName,
      clinicName: clinicName,
      patientInfo: patientInfo,
      clinicalNotes: clinicalNotes,
      overallSummaryBn: overallSummaryBn,
      overallSummaryEn: overallSummaryEn,
      items: decodedItems,
      ddiAlerts: alerts,
      usedLiveVisionApi: usedLiveVisionApi,
      analyzedAt: DateTime.now(),
      capturedImageBytes: capturedImageBytes,
    );
  }

  static int _parseDailyUnits(String scheduleCode) {
    final parts = scheduleCode
        .split(RegExp(r'[+\-\s]+'))
        .map((p) => int.tryParse(p.trim()) ?? 0)
        .toList();
    final sum = parts.fold<int>(0, (a, b) => a + b);
    return sum > 0 ? sum : 1;
  }

  static (int morning, int noon, int night) parseSlots(String scheduleCode) {
    final parts = scheduleCode
        .split(RegExp(r'[+\-\s]+'))
        .map((p) => int.tryParse(p.trim()) ?? 0)
        .toList();
    if (parts.length >= 3 && (parts[0] + parts[1] + parts[2]) > 0) {
      return (parts[0], parts[1], parts[2]);
    }
    if (parts.length == 2 && (parts[0] + parts[1]) > 0) {
      return (parts[0], 0, parts[1]);
    }
    final lower = scheduleCode.toLowerCase();
    if (lower.contains('three') || lower.contains('tds') || lower.contains('tid')) {
      return (1, 1, 1);
    }
    if (lower.contains('twice') || lower.contains('bd') || lower.contains('bid')) {
      return (1, 0, 1);
    }
    if (lower.contains('night') || lower.contains('hs') || lower.contains('bedtime')) {
      return (0, 0, 1);
    }
    return (1, 0, 0);
  }

  static (String bn, String en) _dosageFormLabels(String dosageForm) {
    final f = dosageForm.toLowerCase();
    if (f.contains('cap')) return ('ক্যাপসুল', 'capsule');
    if (f.contains('syp') || f.contains('syrup') || f.contains('susp')) {
      return ('সিরাপ', 'syrup');
    }
    if (f.contains('inj')) return ('ইনজেকশন', 'injection');
    if (f.contains('drop')) return ('ড্রপ', 'drops');
    if (f.contains('cream') || f.contains('oint')) return ('ক্রিম/মলম', 'cream');
    if (f.contains('gel')) return ('জেল', 'gel');
    if (f.contains('inhaler') || f.contains('spray')) return ('ইনহেলার/স্প্রে', 'inhaler');
    if (f.contains('powder') || f.contains('sachet')) return ('পাউডার', 'powder');
    return ('ট্যাবলেট', 'tablet');
  }

  /// Converts prescription shorthand (`1+0+1`, `before_meal`) into
  /// clear spoken Bangla & English dosage instructions.
  static (String bn, String en) buildSpokenDosageInstruction({
    required String brandName,
    required String dosageForm,
    required String scheduleCode,
    required String mealInstruction,
    required int durationDays,
  }) {
    final (m, n, e) = parseSlots(scheduleCode);
    final (formBn, formEn) = _dosageFormLabels(dosageForm);

    final bnParts = <String>[];
    final enParts = <String>[];
    if (m > 0) {
      bnParts.add('সকালে ${_bnNum(m)}টি');
      enParts.add('$m in the morning');
    }
    if (n > 0) {
      bnParts.add('দুপুরে ${_bnNum(n)}টি');
      enParts.add('$n at noon');
    }
    if (e > 0) {
      bnParts.add('রাতে ${_bnNum(e)}টি');
      enParts.add('$e at night');
    }

    final mealBn = switch (mealInstruction) {
      'before_meal' => 'খাওয়ার ৩০ মিনিট আগে',
      'at_night' => 'রাতে ঘুমানোর আগে',
      'any_time' => 'যেকোনো সময়',
      _ => 'খাওয়ার পরে (ভরা পেটে)',
    };

    final mealEn = switch (mealInstruction) {
      'before_meal' => '30 minutes before meals',
      'at_night' => 'at bedtime',
      'any_time' => 'any time',
      _ => 'after meals',
    };

    final durationBn = durationDays > 0
        ? 'মোট ${_bnNum(durationDays)} দিন'
        : 'ডাক্তারের পরামর্শ অনুযায়ী';
    final durationEn = durationDays > 0
        ? 'for $durationDays days'
        : 'as advised by your doctor';

    final bn =
        '$brandName ($formBn): ${bnParts.join(", ")} — $mealBn, $durationBn।';
    final en =
        '$brandName ($formEn): ${enParts.join(", ")} — $mealEn, $durationEn.';

    return (bn, en);
  }

  /// Converts all high-confidence prescription items into local Bangla voice alarms.
  static List<ScheduledVoiceReminder> buildVoiceDosageAlarms(
    PrescriptionAnalysisResult result,
  ) {
    final reminders = <ScheduledVoiceReminder>[];
    var baseId = 400;

    for (final item in result.items) {
      // Never auto-schedule unverified <85% drugs until pharmacist confirms!
      if (item.needsPharmacistVerification) continue;

      final (m, n, e) = parseSlots(item.scheduleCode);
      final mealBn = item.mealInstruction == 'before_meal'
          ? 'খাওয়ার আগে'
          : 'খাওয়ার পরে';
      final mealEn = item.mealInstruction == 'before_meal'
          ? 'before meals'
          : 'after meals';
      final (formBn, _) = _dosageFormLabels(item.dosageForm);

      if (m > 0) {
        reminders.add(
          ScheduledVoiceReminder(
            id: baseId++,
            titleBn: 'সকালের ওষুধ: ${item.rawBrandName}',
            titleEn: 'Morning Dose: ${item.rawBrandName}',
            spokenMessageBn:
                'সকালের ওষুধ খাওয়ার সময় হয়েছে — ${item.rawBrandName} ${_bnNum(m)}টি $formBn $mealBn।',
            spokenMessageEn:
                'Time for your morning dose — take $m ${item.rawBrandName} $mealEn.',
            hour: item.mealInstruction == 'before_meal' ? 7 : 8,
            minute: 30,
            category: 'medication',
          ),
        );
      }
      if (n > 0) {
        reminders.add(
          ScheduledVoiceReminder(
            id: baseId++,
            titleBn: 'দুপুরের ওষুধ: ${item.rawBrandName}',
            titleEn: 'Noon Dose: ${item.rawBrandName}',
            spokenMessageBn:
                'দুপুরের ওষুধ খাওয়ার সময় হয়েছে — ${item.rawBrandName} ${_bnNum(n)}টি $formBn $mealBn।',
            spokenMessageEn:
                'Time for your afternoon dose — take $n ${item.rawBrandName} $mealEn.',
            hour: 13,
            minute: 30,
            category: 'medication',
          ),
        );
      }
      if (e > 0) {
        reminders.add(
          ScheduledVoiceReminder(
            id: baseId++,
            titleBn: 'রাতের ওষুধ: ${item.rawBrandName}',
            titleEn: 'Night Dose: ${item.rawBrandName}',
            spokenMessageBn:
                'রাতের ওষুধ খাওয়ার সময় হয়েছে — ${item.rawBrandName} ${_bnNum(e)}টি $formBn $mealBn।',
            spokenMessageEn:
                'Time for your night dose — take $e ${item.rawBrandName} $mealEn.',
            hour: item.mealInstruction == 'before_meal' ? 20 : 21,
            minute: 30,
            category: 'medication',
          ),
        );
      }
    }

    return reminders;
  }

  static String _bnNum(int n) {
    const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const bn = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    var s = n.toString();
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(en[i], bn[i]);
    }
    return s;
  }
}
