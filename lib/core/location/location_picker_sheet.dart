import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/location/osm_service.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/theme/app_colors.dart';

class _PresetArea {
  const _PresetArea(this.labelBn, this.labelEn, this.lat, this.lng);
  final String labelBn;
  final String labelEn;
  final double lat;
  final double lng;
}

const _bangladeshQuickAreas = <_PresetArea>[
  _PresetArea('ধানমন্ডি, ঢাকা', 'Dhanmondi, Dhaka', 23.7461, 90.3742),
  _PresetArea('সাভার, ঢাকা', 'Savar, Dhaka', 23.8583, 90.2667),
  _PresetArea('উত্তরা, ঢাকা', 'Uttara, Dhaka', 23.8759, 90.3795),
  _PresetArea('মিরপুর, ঢাকা', 'Mirpur, Dhaka', 23.8069, 90.3687),
  _PresetArea('গুলশান, ঢাকা', 'Gulshan, Dhaka', 23.7925, 90.4078),
  _PresetArea('চট্টগ্রাম', 'Chattogram', 22.3569, 91.7832),
  _PresetArea('সিলেট', 'Sylhet', 24.8949, 91.8687),
  _PresetArea('কুমিল্লা', 'Cumilla', 23.4607, 91.1809),
];

/// Opens the Foodpanda-style interactive address & map pin picker sheet.
Future<bool> showFoodpandaLocationPicker(
  BuildContext context,
  WidgetRef ref,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const LocationPickerSheet(),
  );
  return saved == true;
}

/// On app open, if the user has not set their address yet, gently asks whether
/// they would like to set it (Foodpanda / PharmaBondhu style).
Future<void> promptSetAddressOnLaunchIfNeeded(
  BuildContext context,
  WidgetRef ref,
) async {
  final session = ref.read(userSessionProvider);
  if (!session.isOnboardingComplete ||
      session.hasSetLocation ||
      ref.read(locationPromptShownProvider)) {
    return;
  }
  ref.read(locationPromptShownProvider.notifier).state = true;

  final s = AppStrings(ref.read(localeProvider));
  final isDark = ref.read(highContrastDarkProvider);
  final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

  final wantToSet = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(Icons.location_on_rounded, color: primary, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.tr('আপনার ঠিকানা সেট করতে চান?', 'Set your address?'),
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.tr(
                        'নিকটস্থ হাসপাতাল, ক্লিনিক এবং হাঁটা/গাড়ির সময় দেখাতে ঠিকানা সাহায্য করবে।',
                        'Helps SHUCHONA find nearby hospitals, clinics, and walking/car travel times.',
                      ),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.my_location_rounded),
            label: Text(
              s.tr('হ্যাঁ, এখনই ঠিকানা সেট করুন', 'Yes, Set Address Now'),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.tr('পরে করবো', 'Not Now')),
          ),
        ],
      ),
    ),
  );

  if (wantToSet == true && context.mounted) {
    await showFoodpandaLocationPicker(context, ref);
  }
}

/// Interactive Foodpanda-style address picker using FREE OpenStreetMap tiles
/// + Nominatim search/reverse-geocoding + live GPS.
class LocationPickerSheet extends ConsumerStatefulWidget {
  const LocationPickerSheet({super.key});

  @override
  ConsumerState<LocationPickerSheet> createState() =>
      _LocationPickerSheetState();
}

class _LocationPickerSheetState extends ConsumerState<LocationPickerSheet> {
  final _mapController = MapController();
  final _searchCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _detailCtrl = TextEditingController();

  late LatLng _pin;
  List<PlaceResult> _searchResults = const [];
  bool _searching = false;
  bool _locatingGps = false;
  bool _reversing = false;
  bool _saving = false;
  String? _statusMsg;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    final session = ref.read(userSessionProvider);
    if (session.latitude != 0.0 || session.longitude != 0.0) {
      _pin = LatLng(session.latitude, session.longitude);
    } else {
      // Default center: Dhaka, Bangladesh
      _pin = const LatLng(23.7461, 90.3742);
    }
    _addressCtrl.text = session.address;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _addressCtrl.dispose();
    _detailCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      setState(() {
        _searchResults = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 420), () async {
      final results = await OsmService.instance.searchPlaces(q);
      if (!mounted) return;
      setState(() {
        _searchResults = results;
        _searching = false;
      });
    });
  }

  Future<void> _movePinTo(LatLng point, {String? knownAddress}) async {
    setState(() {
      _pin = point;
      _searchResults = const [];
      _statusMsg = null;
    });
    try {
      _mapController.move(point, 15.5);
    } catch (_) {}

    if (knownAddress != null && knownAddress.isNotEmpty) {
      _addressCtrl.text = knownAddress;
      return;
    }

    setState(() => _reversing = true);
    final resolved = await OsmService.instance.reverseGeocode(
      point.latitude,
      point.longitude,
    );
    if (!mounted) return;
    setState(() {
      _reversing = false;
      if (resolved != null && resolved.isNotEmpty) {
        _addressCtrl.text = resolved;
      } else if (_addressCtrl.text.trim().isEmpty) {
        _addressCtrl.text =
            '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}';
      }
    });
  }

  Future<void> _useCurrentGps() async {
    final s = AppStrings(ref.read(localeProvider));
    setState(() {
      _locatingGps = true;
      _statusMsg = null;
    });

    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        setState(() {
          _locatingGps = false;
          _statusMsg = s.tr(
            'অনুগ্রহ করে ফোনের লোকেশন (GPS) চালু করুন অথবা ম্যাপে ট্যাপ করে ঠিকানা বাছাই করুন।',
            'Please turn on GPS Location or tap on the map to pick your address.',
          );
        });
        return;
      }

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        setState(() {
          _locatingGps = false;
          _statusMsg = s.tr(
            'লোকেশন অনুমতি দেওয়া হয়নি — নিচে সার্চ করে বা ম্যাপে ট্যাপ করে ঠিকানা সেট করুন।',
            'Location permission denied — search or tap on the map below to set your address.',
          );
        });
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 10),
        ),
      );

      if (!mounted) return;
      setState(() => _locatingGps = false);
      await _movePinTo(LatLng(pos.latitude, pos.longitude));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locatingGps = false;
        _statusMsg = s.tr(
          'GPS পাওয়া যায়নি — ম্যাপে ট্যাপ করুন বা এলাকার নাম সার্চ করুন।',
          'Could not get GPS fix — tap on the map or search your area below.',
        );
      });
    }
  }

  Future<void> _saveLocation() async {
    final s = AppStrings(ref.read(localeProvider));
    final base = _addressCtrl.text.trim();
    final detail = _detailCtrl.text.trim();
    if (base.isEmpty) {
      setState(() {
        _statusMsg = s.tr(
          'অনুগ্রহ করে একটি ঠিকানা বাছাই করুন বা লিখুন।',
          'Please pick a location on the map or type your address.',
        );
      });
      return;
    }

    final fullAddress = detail.isNotEmpty ? '$detail, $base' : base;
    setState(() => _saving = true);

    await ref.read(userSessionProvider.notifier).updateLocation(
          address: fullAddress,
          latitude: _pin.latitude,
          longitude: _pin.longitude,
        );

    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.location_on_rounded, color: primary, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.tr('আপনার ঠিকানা সেট করুন', 'Choose Your Address'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Search bar (Free OpenStreetMap Nominatim)
            TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchResults = const []);
                            },
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                hintText: s.tr(
                  'এলাকা বা রাস্তার নাম লিখুন (যেমন: ধানমন্ডি, সাভার)...',
                  'Search area, road, or city (e.g. Dhanmondi, Savar)...',
                ),
              ),
            ),

            if (_searchResults.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 170),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _searchResults.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final place = _searchResults[i];
                    return ListTile(
                      dense: true,
                      leading: Icon(Icons.place_rounded, color: primary),
                      title: Text(
                        place.shortName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        place.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        _searchCtrl.text = place.shortName;
                        _movePinTo(place.point, knownAddress: place.shortName);
                      },
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 10),

            // Use Current GPS Location Button (Foodpanda-style)
            OutlinedButton.icon(
              onPressed: _locatingGps ? null : _useCurrentGps,
              icon: _locatingGps
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.my_location_rounded, color: primary),
              label: Text(
                _locatingGps
                    ? s.tr('বর্তমান লোকেশন খোঁজা হচ্ছে...', 'Finding your GPS location...')
                    : s.tr('আমার বর্তমান GPS লোকেশন ব্যবহার করুন', 'Use My Current GPS Location'),
              ),
            ),
            const SizedBox(height: 10),

            // Interactive Free OpenStreetMap Pin Drop
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 210,
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: _pin,
                        initialZoom: 14.5,
                        onTap: (_, point) => _movePinTo(point),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'bd.org.shuchona.shuchona',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: _pin,
                              width: 48,
                              height: 48,
                              child: const Icon(
                                Icons.location_pin,
                                color: AppColors.alertCrimson,
                                size: 46,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          s.tr(
                            'ম্যাপে যেকোনো জায়গায় ট্যাপ করে পিন বসান',
                            'Tap anywhere on map to place pin',
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // Quick Area Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _bangladeshQuickAreas.map((area) {
                  final label = s.tr(area.labelBn, area.labelEn);
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      avatar: const Icon(Icons.near_me_rounded, size: 15),
                      label: Text(label),
                      onPressed: () => _movePinTo(
                        LatLng(area.lat, area.lng),
                        knownAddress: label,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),

            // Selected Address Field + Optional House/Road Detail
            TextField(
              controller: _addressCtrl,
              decoration: InputDecoration(
                labelText: s.tr('নির্বাচিত ঠিকানা', 'Selected Address'),
                suffixIcon: _reversing
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _detailCtrl,
              decoration: InputDecoration(
                labelText: s.tr(
                  'বাসা / ফ্ল্যাট / ল্যান্ডমার্ক (ঐচ্ছিক)',
                  'House / Flat / Landmark (Optional)',
                ),
                hintText: s.tr(
                  'যেমন: বাড়ি ১২, রোড ৪, তলা ৩',
                  'e.g. House 12, Road 4, Floor 3',
                ),
              ),
            ),

            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMsg!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.alertCrimson,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 14),

            FilledButton.icon(
              onPressed: _saving ? null : _saveLocation,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_rounded),
              label: Text(
                s.tr('ঠিকানা নিশ্চিত ও সংরক্ষণ করুন', 'Confirm & Save Address'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
