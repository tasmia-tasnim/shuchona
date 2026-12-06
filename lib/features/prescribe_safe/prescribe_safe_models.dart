import 'dart:typed_data';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/seed_data/ddi_matrix.dart';
import 'package:shuchona/core/seed_data/dgda_dims_drug_dataset.dart';

/// Raw medication item extracted from any prescription image by AI Vision OCR.
class RawExtractedMed {
  const RawExtractedMed({
    required this.brandName,
    required this.dosageForm,
    required this.strength,
    required this.scheduleCode,
    required this.mealInstruction,
    required this.durationDays,
    required this.ocrConfidence,
    this.genericName = '',
    this.durationTextBn = '',
    this.durationTextEn = '',
    this.basicDescriptionBn = '',
    this.basicDescriptionEn = '',
    this.specialInstructionsBn = '',
    this.specialInstructionsEn = '',
  });

  final String brandName;
  final String genericName;
  final String dosageForm;
  final String strength;
  final String scheduleCode;
  final String mealInstruction; // before_meal | after_meal | at_night | any_time
  final int durationDays;
  final double ocrConfidence;
  final String durationTextBn;
  final String durationTextEn;
  final String basicDescriptionBn;
  final String basicDescriptionEn;
  final String specialInstructionsBn;
  final String specialInstructionsEn;
}

/// A single decoded medication item with AI description, dosage schedule,
/// duration, and optional DGDA/DIMS local price & DDI grounding.
class DecodedMedicationItem {
  const DecodedMedicationItem({
    required this.rawBrandName,
    required this.genericName,
    required this.dosageForm,
    required this.strength,
    required this.scheduleCode,
    required this.mealInstruction,
    required this.durationDays,
    required this.ocrConfidence,
    required this.matchedDrug,
    required this.cheaperGeneric,
    required this.dosageInstructionBn,
    required this.dosageInstructionEn,
    required this.basicDescriptionBn,
    required this.basicDescriptionEn,
    required this.specialInstructionsBn,
    required this.specialInstructionsEn,
    required this.totalUnitsRequired,
    required this.brandCourseCostBdt,
    required this.genericCourseCostBdt,
  });

  final String rawBrandName;
  final String genericName;
  final String dosageForm;
  final String strength;
  final String scheduleCode; // e.g., 1+0+1
  final String mealInstruction; // before_meal | after_meal | at_night | any_time
  final int durationDays;
  final double ocrConfidence;
  final DgdaDrugEntry? matchedDrug;
  final DgdaDrugEntry? cheaperGeneric;
  final String dosageInstructionBn;
  final String dosageInstructionEn;
  final String basicDescriptionBn;
  final String basicDescriptionEn;
  final String specialInstructionsBn;
  final String specialInstructionsEn;
  final int totalUnitsRequired;
  final double brandCourseCostBdt;
  final double genericCourseCostBdt;

  /// Confidence Gate (< 85% triggers Amber "Verify with Local Pharmacist").
  /// Works for any medicine worldwide — does not falsely flag valid medicines
  /// just because they aren't in the offline 42-drug Bangladeshi price list.
  bool get needsPharmacistVerification =>
      ocrConfidence < AppConstants.ocrConfidenceThreshold;

  double get savingsBdt =>
      (brandCourseCostBdt - genericCourseCostBdt).clamp(0, double.infinity);

  int get savingsPercent {
    if (brandCourseCostBdt <= 0 || savingsBdt <= 0) return 0;
    return ((savingsBdt / brandCourseCostBdt) * 100).round();
  }
}

/// Complete analyzed result of any uploaded prescription image.
class PrescriptionAnalysisResult {
  const PrescriptionAnalysisResult({
    required this.id,
    required this.doctorName,
    required this.clinicName,
    required this.patientInfo,
    required this.clinicalNotes,
    required this.items,
    required this.ddiAlerts,
    required this.usedLiveVisionApi,
    required this.analyzedAt,
    this.overallSummaryBn = '',
    this.overallSummaryEn = '',
    this.capturedImageBytes,
  });

  final String id;
  final String doctorName;
  final String clinicName;
  final String patientInfo;
  final String clinicalNotes;
  final String overallSummaryBn;
  final String overallSummaryEn;
  final List<DecodedMedicationItem> items;
  final List<DdiAlert> ddiAlerts;
  final bool usedLiveVisionApi;
  final DateTime analyzedAt;
  final Uint8List? capturedImageBytes;

  double get totalBrandCostBdt =>
      items.fold(0.0, (sum, item) => sum + item.brandCourseCostBdt);

  double get totalGenericCostBdt =>
      items.fold(0.0, (sum, item) => sum + item.genericCourseCostBdt);

  double get totalSavingsBdt =>
      (totalBrandCostBdt - totalGenericCostBdt).clamp(0, double.infinity);

  int get overallSavingsPercent {
    if (totalBrandCostBdt <= 0) return 0;
    return ((totalSavingsBdt / totalBrandCostBdt) * 100).round();
  }

  int get lowConfidenceCount =>
      items.where((i) => i.needsPharmacistVerification).length;
}
