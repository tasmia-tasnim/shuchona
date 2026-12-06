import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/offline_sync/google_sheets_db_service.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_engine.dart';
import 'package:shuchona/features/prescribe_safe/prescribe_safe_models.dart';

class PrescribeSafeState {
  const PrescribeSafeState({
    this.isAnalyzing = false,
    this.currentResult,
    this.isPregnantToggle = false,
    this.alarmsScheduledForId,
    this.errorMessageBn,
    this.errorMessageEn,
  });

  final bool isAnalyzing;
  final PrescriptionAnalysisResult? currentResult;
  final bool isPregnantToggle;
  final String? alarmsScheduledForId;
  final String? errorMessageBn;
  final String? errorMessageEn;

  bool get hasError =>
      (errorMessageBn != null && errorMessageBn!.isNotEmpty) ||
      (errorMessageEn != null && errorMessageEn!.isNotEmpty);

  PrescribeSafeState copyWith({
    bool? isAnalyzing,
    PrescriptionAnalysisResult? currentResult,
    bool clearResult = false,
    bool? isPregnantToggle,
    String? alarmsScheduledForId,
    String? errorMessageBn,
    String? errorMessageEn,
    bool clearError = false,
  }) {
    return PrescribeSafeState(
      isAnalyzing: isAnalyzing ?? this.isAnalyzing,
      currentResult: clearResult ? null : (currentResult ?? this.currentResult),
      isPregnantToggle: isPregnantToggle ?? this.isPregnantToggle,
      alarmsScheduledForId: alarmsScheduledForId ?? this.alarmsScheduledForId,
      errorMessageBn: clearError ? null : (errorMessageBn ?? this.errorMessageBn),
      errorMessageEn: clearError ? null : (errorMessageEn ?? this.errorMessageEn),
    );
  }
}

class PrescribeSafeNotifier extends StateNotifier<PrescribeSafeState> {
  PrescribeSafeNotifier(this._ref) : super(const PrescribeSafeState());

  final Ref _ref;

  void togglePregnancyContext(bool value) {
    state = state.copyWith(isPregnantToggle: value);
    // Re-evaluate current result if already loaded so pregnancy contraindications update live
    final cur = state.currentResult;
    if (cur != null) {
      final rawItems = cur.items
          .map(
            (i) => RawExtractedMed(
              brandName: i.rawBrandName,
              genericName: i.genericName,
              dosageForm: i.dosageForm,
              strength: i.strength,
              scheduleCode: i.scheduleCode,
              mealInstruction: i.mealInstruction,
              durationDays: i.durationDays,
              durationTextBn: i.dosageInstructionBn,
              durationTextEn: i.dosageInstructionEn,
              basicDescriptionBn: i.basicDescriptionBn,
              basicDescriptionEn: i.basicDescriptionEn,
              specialInstructionsBn: i.specialInstructionsBn,
              specialInstructionsEn: i.specialInstructionsEn,
              ocrConfidence: i.ocrConfidence,
            ),
          )
          .toList();
      final updated = PrescribeSafeEngine.analyzeExtracted(
        doctorName: cur.doctorName,
        clinicName: cur.clinicName,
        patientInfo: cur.patientInfo,
        clinicalNotes: cur.clinicalNotes,
        overallSummaryBn: cur.overallSummaryBn,
        overallSummaryEn: cur.overallSummaryEn,
        rawItems: rawItems,
        usedLiveVisionApi: cur.usedLiveVisionApi,
        isPregnantContext: value,
        capturedImageBytes: cur.capturedImageBytes,
      );
      state = state.copyWith(currentResult: updated);
    }
  }

  /// Runs live AI Vision OCR (Groq `qwen/qwen3.8-27b`) on ANY prescription photo
  /// taken from Camera or Gallery. Never returns dummy data on failure.
  Future<PrescriptionAnalysisResult?> analyzeCapturedImage(
    Uint8List imageBytes,
  ) async {
    state = state.copyWith(
      isAnalyzing: true,
      clearError: true,
      clearResult: true,
    );
    final allowNetwork = !_ref.read(offlineSyncProvider).simulatedOffline;

    final extracted = await GeminiAiService.instance.extractPrescriptionFromImage(
      imageBytes: imageBytes,
      isOnline: allowNetwork,
    );

    if (extracted.items.isEmpty || extracted.errorMessageEn != null) {
      state = state.copyWith(
        isAnalyzing: false,
        errorMessageBn:
            extracted.errorMessageBn ??
            'প্রেসক্রিপশনটি পড়া যায়নি। অনুগ্রহ করে আরও পরিষ্কার ছবি দিন।',
        errorMessageEn:
            extracted.errorMessageEn ??
            'Could not read this prescription. Please try a clearer photo.',
      );
      return null;
    }

    final result = PrescribeSafeEngine.analyzeExtracted(
      doctorName: extracted.doctorName,
      clinicName: extracted.clinicName,
      patientInfo: extracted.patientInfo,
      clinicalNotes: extracted.clinicalNotes,
      overallSummaryBn: extracted.overallSummaryBn,
      overallSummaryEn: extracted.overallSummaryEn,
      rawItems: extracted.items,
      usedLiveVisionApi: extracted.usedLiveVisionApi,
      isPregnantContext: state.isPregnantToggle,
      capturedImageBytes: imageBytes,
    );

    state = state.copyWith(isAnalyzing: false, currentResult: result);
    _recordAnonymizedSavings(result);
    return result;
  }

  /// Converts decoded prescription into local Bangla voice dosage reminders!
  Future<int> scheduleVoiceDosageAlarms() async {
    final result = state.currentResult;
    if (result == null) return 0;

    final alarms = PrescribeSafeEngine.buildVoiceDosageAlarms(result);
    if (alarms.isEmpty) return 0;

    await _ref.read(remindersProvider.notifier).addOrUpdateReminders(alarms);
    state = state.copyWith(alarmsScheduledForId: result.id);
    return alarms.length;
  }

  void _recordAnonymizedSavings(PrescriptionAnalysisResult result) {
    if (_ref.read(shgGuestModeProvider)) return;
    _ref
        .read(userSessionProvider.notifier)
        .recordPrescriptionSavings(result.totalSavingsBdt);

    final userId = _ref.read(userSessionProvider).userId;
    if (userId.isNotEmpty) {
      GoogleSheetsDbService.instance.savePrescription(
        userId: userId,
        id: result.id,
        doctorName: result.doctorName,
        medicineCount: result.items.length,
        savedBdt: result.totalSavingsBdt,
        summary: result.overallSummaryEn.isNotEmpty
            ? result.overallSummaryEn
            : result.overallSummaryBn,
        medicines: result.items
            .map(
              (i) => {
                'brand': i.rawBrandName,
                'generic': i.genericName,
                'schedule': i.scheduleCode,
                'days': i.durationDays,
              },
            )
            .toList(),
      );
    }
  }

  void clearResult() {
    state = state.copyWith(clearResult: true, clearError: true);
  }
}

final prescribeSafeProvider =
    StateNotifierProvider<PrescribeSafeNotifier, PrescribeSafeState>((ref) {
  return PrescribeSafeNotifier(ref);
});
