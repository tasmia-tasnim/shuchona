import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/location/location_picker_sheet.dart';
import 'package:shuchona/core/location/osm_service.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/notification_service.dart';
import 'package:shuchona/core/seed_data/upazila_clinics_seed.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/tts_stt/tts_listen_button.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';
import 'package:shuchona/features/find_care/find_care_provider.dart';

/// Nearby Healthcare / Hospital Finder (FREE OpenStreetMap + OSRM + Groq AI):
/// - Interactive embedded map showing user location, nearby hospitals/clinics, and
///   live street route polylines (Foot & Car ETA)
/// - Search by disease / symptoms -> AI recommends hospital departments & ranks
///   matching nearby hospitals
/// - Tab 2: Smart Local Voice Reminders Manager + Offline Sync
class FindCareScreen extends ConsumerStatefulWidget {
  const FindCareScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<FindCareScreen> createState() => _FindCareScreenState();
}

class _FindCareScreenState extends ConsumerState<FindCareScreen> {
  late int _selectedTab;
  final _symptomCtrl = TextEditingController();
  final _mapController = MapController();

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(findCareProvider.notifier).loadNearbyForCurrentLocation();
      }
    });
  }

  @override
  void didUpdateWidget(covariant FindCareScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _selectedTab = widget.initialTab;
    }
  }

  @override
  void dispose() {
    _symptomCtrl.dispose();
    super.dispose();
  }

  String _formatEta(double minutes, AppStrings s) {
    final rounded = minutes.round().clamp(1, 999);
    if (rounded >= 60) {
      final h = rounded ~/ 60;
      final m = rounded % 60;
      return s.tr(
        '${s.formatDigits("$h")} ঘণ্টা ${s.formatDigits("$m")} মি.',
        '${h}h ${m}m',
      );
    }
    return s.tr('${s.formatDigits("$rounded")} মি.', '$rounded min');
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;
    final gutter = ((MediaQuery.sizeOf(context).width - 820) / 2).clamp(
      16.0,
      double.infinity,
    );

    return Scaffold(
      appBar: ShuchonaAppBar(
        title: s.tr('নিকটস্থ হাসপাতাল ও অ্যালার্ম', 'Nearby Care & Alarms'),
        showBackButton: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 6),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    selected: _selectedTab == 0,
                    showCheckmark: false,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    label: Center(
                      child: Text(
                        s.tr('🏥 হাসপাতাল ও ম্যাপ', '🏥 Hospitals & Map'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    onSelected: (_) => setState(() => _selectedTab = 0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ChoiceChip(
                    selected: _selectedTab == 1,
                    showCheckmark: false,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    label: Center(
                      child: Text(
                        s.tr('⏰ ভয়েস অ্যালার্ম', '⏰ Voice Alarms'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    onSelected: (_) => setState(() => _selectedTab = 1),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _selectedTab == 0
                ? _buildClinicsMapTab(context, s, primary, isDark, gutter)
                : _buildRemindersSettingsTab(context, s, primary, isDark, gutter),
          ),
        ],
      ),
    );
  }

  Widget _buildClinicsMapTab(
    BuildContext context,
    AppStrings s,
    Color primary,
    bool isDark,
    double gutter,
  ) {
    final care = ref.watch(findCareProvider);
    final ranked = care.rankedFacilities;
    final selected = care.selectedFacility;
    final activeRoute = care.activeRoute;
    final helplines = UpazilaClinicsSeed.facilities
        .where((f) => f.type == CareFacilityType.nationalHelpline)
        .toList();

    final quickSymptoms = s.isBn
        ? ['বুকে ব্যথা', 'মাসিকের সমস্যা', 'চোখ ব্যথা', 'চুল পড়া ও ত্বক', 'দাঁত ব্যথা', 'জ্বর ও কাশি']
        : ['Chest pain', 'Irregular periods', 'Eye pain', 'Hair fall & skin', 'Tooth pain', 'Fever & cough'];

    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 96),
      children: [
        // 1. User Location Strip (Foodpanda-style editable + GPS)
        AccessibleCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.location_on_rounded, color: primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final changed = await showFoodpandaLocationPicker(context, ref);
                    if (changed && mounted) {
                      await ref
                          .read(findCareProvider.notifier)
                          .loadNearbyForCurrentLocation();
                      try {
                        _mapController.move(
                          ref.read(findCareProvider).userLocation,
                          14.0,
                        );
                      } catch (_) {}
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.tr('আপনার লোকেশন (বদলাতে ট্যাপ করুন)', 'Your Location (Tap to change)'),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        care.userAddressLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: care.isLocating
                    ? null
                    : () async {
                        await ref
                            .read(findCareProvider.notifier)
                            .refreshGpsProximity();
                        try {
                          _mapController.move(
                            ref.read(findCareProvider).userLocation,
                            14.0,
                          );
                        } catch (_) {}
                      },
                icon: care.isLocating
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_rounded, size: 17),
                label: const Text('GPS'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Disease / Symptom Search -> AI Department Recommendation
        AccessibleCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: primary, size: 20),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.tr(
                        'রোগ বা লক্ষণ লিখে উপযুক্ত বিভাগ ও হাসপাতাল খুঁজুন',
                        'Search by Disease or Symptoms (AI Department Finder)',
                      ),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _symptomCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (v) => ref
                          .read(findCareProvider.notifier)
                          .searchByDiseaseOrSymptom(v),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.medical_services_outlined),
                        suffixIcon: _symptomCtrl.text.isNotEmpty
                            ? IconButton(
                                onPressed: () {
                                  _symptomCtrl.clear();
                                  ref
                                      .read(findCareProvider.notifier)
                                      .clearSymptomSearch();
                                },
                                icon: const Icon(Icons.close_rounded),
                              )
                            : null,
                        hintText: s.tr(
                          'যেমন: বুকে ব্যথা, মাসিকের সমস্যা, চোখ ব্যথা...',
                          'e.g. chest pain, irregular periods, eye pain...',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(54, 52),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: care.isSearchingDepartments
                        ? null
                        : () => ref
                            .read(findCareProvider.notifier)
                            .searchByDiseaseOrSymptom(_symptomCtrl.text),
                    child: care.isSearchingDepartments
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.search_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: quickSymptoms.map((q) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        label: Text(q),
                        onPressed: () {
                          _symptomCtrl.text = q;
                          ref
                              .read(findCareProvider.notifier)
                              .searchByDiseaseOrSymptom(q);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),

        // AI Department Recommendation Card
        if (care.departmentRec != null) ...[
          const SizedBox(height: 10),
          AccessibleCard(
            backgroundColor: care.departmentRec!.isEmergency
                ? (isDark ? AppColors.darkAlertBg : AppColors.alertCrimsonLight)
                : (isDark ? AppColors.darkTealBg : AppColors.primaryTealLight),
            borderColor: care.departmentRec!.isEmergency
                ? AppColors.alertCrimson
                : primary.withValues(alpha: 0.45),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      care.departmentRec!.isEmergency
                          ? Icons.emergency_rounded
                          : Icons.local_hospital_rounded,
                      color: care.departmentRec!.isEmergency
                          ? AppColors.alertCrimson
                          : primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.tr(
                          'AI প্রস্তাবিত বিভাগ (ডাক্তারি নির্ণয় নয়)',
                          'AI Suggested Departments (Not a medical diagnosis)',
                        ),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _symptomCtrl.clear();
                        ref.read(findCareProvider.notifier).clearSymptomSearch();
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: care.departmentRec!.departments.map((d) {
                    return SeverityBadge(
                      label: '🏥 ${s.tr(d.nameBn, d.nameEn)}',
                      tone: care.departmentRec!.isEmergency
                          ? BadgeTone.crimsonAlert
                          : BadgeTone.clinicalTeal,
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                Text(
                  s.tr(
                    care.departmentRec!.reasonBn,
                    care.departmentRec!.reasonEn,
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),

        // 3. Google Maps-Style Free OpenStreetMap with Pins & OSRM Route Polyline
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            height: 270,
            decoration: BoxDecoration(
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: care.userLocation,
                    initialZoom: 13.8,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'bd.org.shuchona.shuchona',
                    ),
                    if (activeRoute != null && activeRoute.points.length >= 2)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: activeRoute.points,
                            strokeWidth: 4.5,
                            color: care.travelMode == TravelMode.foot
                                ? AppColors.secondaryEmeraldDark
                                : AppColors.primaryTeal,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        // User location pin
                        Marker(
                          point: care.userLocation,
                          width: 44,
                          height: 44,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.blue.withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.my_location_rounded,
                                color: Colors.blue,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                        // Nearby hospital & clinic pins
                        ...ranked.take(20).map((entry) {
                          final f = entry.facility;
                          final isSel = selected?.id == f.id;
                          return Marker(
                            point: f.point,
                            width: isSel ? 46 : 36,
                            height: isSel ? 46 : 36,
                            child: GestureDetector(
                              onTap: () async {
                                await ref
                                    .read(findCareProvider.notifier)
                                    .selectFacilityAndRoute(f);
                                try {
                                  _mapController.move(f.point, 14.5);
                                } catch (_) {}
                              },
                              child: Icon(
                                Icons.local_hospital_rounded,
                                size: isSel ? 38 : 28,
                                color: isSel
                                    ? AppColors.alertCrimson
                                    : (entry.departmentScore == 2
                                          ? AppColors.secondaryEmeraldDark
                                          : AppColors.primaryTeal),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ],
                ),

                // Top status pill on map
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      care.isLoadingNearby
                          ? s.tr('নিকটস্থ হাসপাতাল খোঁজা হচ্ছে...', 'Loading nearby hospitals...')
                          : s.tr(
                              '${s.formatDigits("${ranked.length}")}টি হাসপাতাল ও ক্লিনিক পাওয়া গেছে',
                              '${ranked.length} nearby hospitals & clinics',
                            ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),

                // Floating Route ETA Bar when a hospital is selected
                if (selected != null)
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(14),
                      color: isDark ? AppColors.darkCard : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selected.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            if (care.isLoadingRoute)
                              Row(
                                children: [
                                  const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    s.tr('রুট ও সময় হিসাব হচ্ছে...', 'Calculating foot & car route...'),
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                ],
                              )
                            else
                              Row(
                                children: [
                                  ChoiceChip(
                                    selected: care.travelMode == TravelMode.car,
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      '🚗 ${_formatEta(care.carRoute?.durationMin ?? OsmService.estimateMinutes(selected.distanceKm, TravelMode.car), s)}',
                                    ),
                                    onSelected: (_) => ref
                                        .read(findCareProvider.notifier)
                                        .setTravelMode(TravelMode.car),
                                  ),
                                  const SizedBox(width: 6),
                                  ChoiceChip(
                                    selected: care.travelMode == TravelMode.foot,
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      '🚶 ${_formatEta(care.footRoute?.durationMin ?? OsmService.estimateMinutes(selected.distanceKm, TravelMode.foot), s)}',
                                    ),
                                    onSelected: (_) => ref
                                        .read(findCareProvider.notifier)
                                        .setTravelMode(TravelMode.foot),
                                  ),
                                  const Spacer(),
                                  TextButton.icon(
                                    onPressed: () =>
                                        FindCareNotifier.openExternalDirections(
                                      from: care.userLocation,
                                      to: selected.point,
                                      mode: care.travelMode,
                                    ),
                                    icon: const Icon(Icons.directions_rounded, size: 18),
                                    label: Text(s.tr('ম্যাপ', 'Go')),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 4. Nearby Hospitals & Clinics Cards
        if (care.isLoadingNearby)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          ...ranked.map((entry) {
            final f = entry.facility;
            final isSel = selected?.id == f.id;
            final carMin = isSel && care.carRoute != null
                ? care.carRoute!.durationMin
                : OsmService.estimateMinutes(f.distanceKm, TravelMode.car);
            final footMin = isSel && care.footRoute != null
                ? care.footRoute!.durationMin
                : OsmService.estimateMinutes(f.distanceKm, TravelMode.foot);
            final distText =
                '${s.formatDigits(f.distanceKm.toStringAsFixed(1))} ${s.tr("কি.মি.", "km")}';

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AccessibleCard(
                onTap: () async {
                  await ref
                      .read(findCareProvider.notifier)
                      .selectFacilityAndRoute(f);
                  try {
                    _mapController.move(f.point, 14.5);
                  } catch (_) {}
                },
                borderColor: isSel
                    ? AppColors.alertCrimson
                    : (entry.departmentScore == 2
                          ? AppColors.secondaryEmerald
                          : null),
                borderWidth: isSel || entry.departmentScore == 2 ? 2 : 1,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            f.isHospital
                                ? Icons.local_hospital_rounded
                                : Icons.medical_services_rounded,
                            color: primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                f.name,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (f.address.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  f.address,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                        ),
                        SeverityBadge(
                          label: distText,
                          tone: BadgeTone.clinicalTeal,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Estimated travel times by Car & Foot + Department match badge
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        SeverityBadge(
                          label: '🚗 ${_formatEta(carMin, s)}',
                          tone: BadgeTone.neutral,
                        ),
                        SeverityBadge(
                          label: '🚶 ${_formatEta(footMin, s)}',
                          tone: BadgeTone.neutral,
                        ),
                        if (entry.departmentScore == 2 &&
                            entry.matchedDepartmentEn != null)
                          SeverityBadge(
                            label:
                                '✓ ${s.tr(entry.matchedDepartmentBn!, entry.matchedDepartmentEn!)}',
                            tone: BadgeTone.emeraldSafe,
                          )
                        else if (entry.departmentScore == 1 &&
                            entry.matchedDepartmentEn != null)
                          SeverityBadge(
                            label: s.tr('পূর্ণাঙ্গ হাসপাতাল (বিভাগসমূহ)', 'Full Hospital'),
                            tone: BadgeTone.clinicalTeal,
                          ),
                        if (f.open24x7 || f.emergency)
                          SeverityBadge(
                            label: s.tr('২৪/৭ জরুরি', '24/7 Emergency'),
                            tone: BadgeTone.amberCaution,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(56, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: () async {
                            await ref
                                .read(findCareProvider.notifier)
                                .selectFacilityAndRoute(f);
                            try {
                              _mapController.move(f.point, 14.5);
                            } catch (_) {}
                          },
                          icon: const Icon(Icons.route_rounded, size: 17),
                          label: Text(s.tr('ম্যাপে রুট দেখুন', 'Show Route')),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(56, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: () => FindCareNotifier.openExternalDirections(
                            from: care.userLocation,
                            to: f.point,
                            mode: care.travelMode,
                          ),
                          icon: const Icon(Icons.directions_rounded, size: 17),
                          label: Text(s.tr('দিকনির্দেশনা', 'Directions')),
                        ),
                        if (f.phone.isNotEmpty)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(56, 38),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            onPressed: () =>
                                FindCareNotifier.dialPhoneNumber(f.phone),
                            icon: const Icon(Icons.call_rounded, size: 17),
                            label: Text(s.tr('কল', 'Call')),
                          ),
                        TtsListenButton(
                          textToSpeak:
                              '${f.name}। দূরত্ব $distText। গাড়িতে ${_formatEta(carMin, s)}, হেঁটে ${_formatEta(footMin, s)}।',
                          compact: true,
                          tag: 'hosp_${f.id}',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),

        // 5. National 24/7 Helplines Strip
        const SizedBox(height: 8),
        Text(
          s.tr('📞 ২৪/৭ জরুরি হেল্পলাইন', '📞 24/7 National Helplines'),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        ...helplines.map((h) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AccessibleCard(
              borderColor: AppColors.alertCrimson.withValues(alpha: 0.45),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(
                    Icons.support_agent_rounded,
                    color: AppColors.alertCrimson,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.tr(h.nameBn, h.nameEn),
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          s.tr(h.addressBn, h.addressEn),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.alertCrimson,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(56, 38),
                    ),
                    onPressed: () => FindCareNotifier.dialPhoneNumber(h.phone),
                    child: Text(h.phone),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildRemindersSettingsTab(
    BuildContext context,
    AppStrings s,
    Color primary,
    bool isDark,
    double gutter,
  ) {
    final reminders = ref.watch(remindersProvider);
    final sync = ref.watch(offlineSyncProvider);

    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 96),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                s.tr(
                  'স্মার্ট বাংলা ভয়েস রিমাইন্ডার (${s.formatDigits(reminders.length.toString())})',
                  'Smart Voice Reminders (${reminders.length})',
                ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(56, 44)),
              onPressed: () => _showAddReminderSheet(context, s),
              icon: const Icon(Icons.add_alarm_rounded, size: 20),
              label: Text(s.tr('যোগ করুন', 'Add')),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...reminders.map((r) {
          final title = s.tr(r.titleBn, r.titleEn);
          final speech = s.tr(r.spokenMessageBn, r.spokenMessageEn);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AccessibleCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: (r.category == 'medication'
                                  ? AppColors.secondaryEmerald
                                  : primary)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          r.formattedTime,
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: r.category == 'medication'
                                ? AppColors.secondaryEmeraldDark
                                : primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: r.enabled,
                        onChanged: (_) => ref
                            .read(remindersProvider.notifier)
                            .toggleReminder(r.id),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(speech, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TtsListenButton(
                        textToSpeak: speech,
                        compact: true,
                        tag: 'rem_${r.id}',
                        labelOverride:
                            s.tr('🔊 অ্যালার্ম টেস্ট শুনুন', '🔊 Test Voice'),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: s.tr('মুছুন', 'Delete'),
                        onPressed: () => ref
                            .read(remindersProvider.notifier)
                            .removeReminder(r.id),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 16),
        AccessibleCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.tr('অফলাইন সিঙ্ক সেটিংস', 'Offline Sync Settings'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: sync.simulatedOffline,
                onChanged: (_) => ref
                    .read(offlineSyncProvider.notifier)
                    .toggleSimulatedOffline(),
                title: Text(
                  s.tr(
                    'অফলাইন মোড টেস্ট করুন (লোকাল Hive কিউ)',
                    'Simulate Offline Mode (Test Local Hive Queue)',
                  ),
                ),
                subtitle: Text(
                  s.tr(
                    'অপেক্ষমাণ সিঙ্ক আইটেম: ${s.formatDigits(sync.pendingQueueCount.toString())}',
                    'Pending sync queue items: ${sync.pendingQueueCount}',
                  ),
                ),
              ),
              if (sync.pendingQueueCount > 0 && sync.effectivelyOnline)
                OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(offlineSyncProvider.notifier).syncNow(),
                  icon: const Icon(Icons.sync_rounded),
                  label: Text(s.tr('এখনই সিঙ্ক করুন', 'Flush Sync Queue Now')),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showAddReminderSheet(BuildContext context, AppStrings s) async {
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    var selectedTime = const TimeOfDay(hour: 9, minute: 0);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.tr('নতুন ভয়েস রিমাইন্ডার যোগ করুন', 'Add Smart Voice Reminder'),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                  labelText: s.tr('শিরোনাম', 'Title'),
                  hintText: s.tr('যেমন: বিকালের হাঁটার সময়', 'e.g. Evening Walk'),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: msgCtrl,
                decoration: InputDecoration(
                  labelText: s.tr('ভয়েস বার্তা', 'Spoken Voice Message'),
                  hintText: s.tr(
                    '২০ মিনিট হাঁটার সময় হয়েছে!',
                    'Time for your 20-minute healthy walk!',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showTimePicker(
                    context: ctx,
                    initialTime: selectedTime,
                  );
                  if (picked != null) {
                    setModalState(() => selectedTime = picked);
                  }
                },
                icon: const Icon(Icons.access_time_rounded),
                label: Text(
                  '${s.tr("সময় নির্বাচন", "Time")}: ${selectedTime.format(ctx)}',
                ),
              ),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () {
                  final title = titleCtrl.text.trim();
                  if (title.isEmpty) return;
                  final msg = msgCtrl.text.trim().isEmpty
                      ? title
                      : msgCtrl.text.trim();
                  ref.read(remindersProvider.notifier).addOrUpdateReminders([
                    ScheduledVoiceReminder(
                      id: DateTime.now().millisecondsSinceEpoch % 100000,
                      titleBn: title,
                      titleEn: title,
                      spokenMessageBn: msg,
                      spokenMessageEn: msg,
                      hour: selectedTime.hour,
                      minute: selectedTime.minute,
                      category: 'habit',
                    ),
                  ]);
                  Navigator.of(ctx).pop();
                },
                child: Text(s.tr('রিমাইন্ডার সেভ করুন', 'Save Voice Reminder')),
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    msgCtrl.dispose();
  }
}
