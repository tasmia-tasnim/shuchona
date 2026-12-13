import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shuchona/core/location/osm_service.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/offline_sync/gemini_ai_service.dart';
import 'package:shuchona/core/seed_data/upazila_clinics_seed.dart';
import 'package:url_launcher/url_launcher.dart';

class ScoredFacility {
  const ScoredFacility({
    required this.facility,
    required this.departmentScore,
    this.matchedDepartmentEn,
    this.matchedDepartmentBn,
  });

  final NearbyFacility facility;

  /// 2 = exact specialty match, 1 = full hospital (multi-department), 0 = general nearby
  final int departmentScore;
  final String? matchedDepartmentEn;
  final String? matchedDepartmentBn;
}

class FindCareState {
  const FindCareState({
    required this.userLocation,
    required this.userAddressLabel,
    required this.facilities,
    this.isLoadingNearby = false,
    this.isLocating = false,
    this.usedLiveOsm = false,
    this.statusNote,
    this.symptomQuery = '',
    this.isSearchingDepartments = false,
    this.departmentRec,
    this.selectedFacility,
    this.travelMode = TravelMode.car,
    this.carRoute,
    this.footRoute,
    this.isLoadingRoute = false,
  });

  final LatLng userLocation;
  final String userAddressLabel;
  final List<NearbyFacility> facilities;
  final bool isLoadingNearby;
  final bool isLocating;
  final bool usedLiveOsm;
  final String? statusNote;

  final String symptomQuery;
  final bool isSearchingDepartments;
  final DepartmentRecommendation? departmentRec;

  final NearbyFacility? selectedFacility;
  final TravelMode travelMode;
  final RouteInfo? carRoute;
  final RouteInfo? footRoute;
  final bool isLoadingRoute;

  RouteInfo? get activeRoute =>
      travelMode == TravelMode.foot ? footRoute : carRoute;

  FindCareState copyWith({
    LatLng? userLocation,
    String? userAddressLabel,
    List<NearbyFacility>? facilities,
    bool? isLoadingNearby,
    bool? isLocating,
    bool? usedLiveOsm,
    String? statusNote,
    String? symptomQuery,
    bool? isSearchingDepartments,
    DepartmentRecommendation? departmentRec,
    bool clearDepartmentRec = false,
    NearbyFacility? selectedFacility,
    bool clearSelectedFacility = false,
    TravelMode? travelMode,
    RouteInfo? carRoute,
    RouteInfo? footRoute,
    bool clearRoutes = false,
    bool? isLoadingRoute,
  }) {
    return FindCareState(
      userLocation: userLocation ?? this.userLocation,
      userAddressLabel: userAddressLabel ?? this.userAddressLabel,
      facilities: facilities ?? this.facilities,
      isLoadingNearby: isLoadingNearby ?? this.isLoadingNearby,
      isLocating: isLocating ?? this.isLocating,
      usedLiveOsm: usedLiveOsm ?? this.usedLiveOsm,
      statusNote: statusNote ?? this.statusNote,
      symptomQuery: symptomQuery ?? this.symptomQuery,
      isSearchingDepartments:
          isSearchingDepartments ?? this.isSearchingDepartments,
      departmentRec:
          clearDepartmentRec ? null : (departmentRec ?? this.departmentRec),
      selectedFacility: clearSelectedFacility
          ? null
          : (selectedFacility ?? this.selectedFacility),
      travelMode: travelMode ?? this.travelMode,
      carRoute: clearRoutes ? null : (carRoute ?? this.carRoute),
      footRoute: clearRoutes ? null : (footRoute ?? this.footRoute),
      isLoadingRoute: isLoadingRoute ?? this.isLoadingRoute,
    );
  }

  /// Scores and sorts nearby facilities against AI-suggested departments when active.
  List<ScoredFacility> get rankedFacilities {
    final rec = departmentRec;
    if (rec == null || rec.departments.isEmpty) {
      return facilities
          .map((f) => ScoredFacility(facility: f, departmentScore: 0))
          .toList();
    }

    final scored = facilities.map((f) {
      final hay =
          '${f.name} ${f.kind} ${f.specialities.join(" ")} ${f.address}'
              .toLowerCase();
      for (final dept in rec.departments) {
        for (final kw in dept.keywords) {
          if (kw.length >= 3 && kw != 'hospital' && kw != 'clinic' && hay.contains(kw)) {
            return ScoredFacility(
              facility: f,
              departmentScore: 2,
              matchedDepartmentBn: dept.nameBn,
              matchedDepartmentEn: dept.nameEn,
            );
          }
        }
      }
      if (f.isHospital || hay.contains('medical college') || hay.contains('health complex')) {
        return ScoredFacility(
          facility: f,
          departmentScore: 1,
          matchedDepartmentBn: rec.departments.first.nameBn,
          matchedDepartmentEn: rec.departments.first.nameEn,
        );
      }
      return ScoredFacility(facility: f, departmentScore: 0);
    }).toList();

    scored.sort((a, b) {
      final byScore = b.departmentScore.compareTo(a.departmentScore);
      if (byScore != 0) return byScore;
      return a.facility.distanceKm.compareTo(b.facility.distanceKm);
    });
    return scored;
  }
}

class FindCareNotifier extends StateNotifier<FindCareState> {
  FindCareNotifier(this._ref, LatLng initialLoc, String initialAddr)
      : super(
          FindCareState(
            userLocation: initialLoc,
            userAddressLabel: initialAddr,
            facilities: _offlineSeedAsNearby(initialLoc),
          ),
        );

  final Ref _ref;

  static List<NearbyFacility> _offlineSeedAsNearby(LatLng origin) {
    final items = UpazilaClinicsSeed.facilities
        .where((f) => f.type != CareFacilityType.nationalHelpline)
        .map((f) {
          final km = OsmService.haversineKm(
            origin.latitude,
            origin.longitude,
            f.latitude,
            f.longitude,
          );
          return NearbyFacility(
            id: f.id,
            name: f.nameEn,
            kind: f.type == CareFacilityType.upazilaHealthComplex
                ? 'hospital'
                : 'clinic',
            lat: f.latitude,
            lng: f.longitude,
            distanceKm: km,
            phone: f.phone,
            address: f.addressEn,
            specialities: f.servicesEn.map((e) => e.toLowerCase()).toList(),
            emergency: f.open24x7,
            open24x7: f.open24x7,
            fromOfflineDirectory: true,
          );
        })
        .toList()
      ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    return items;
  }

  /// Syncs FindCare's center with the user's saved address and fetches real nearby
  /// hospitals/clinics from free OpenStreetMap APIs.
  Future<void> loadNearbyForCurrentLocation({LatLng? overrideLocation, String? overrideLabel}) async {
    final loc = overrideLocation ?? state.userLocation;
    final label = overrideLabel ?? state.userAddressLabel;
    final allowNetwork = !_ref.read(offlineSyncProvider).simulatedOffline;

    state = state.copyWith(
      userLocation: loc,
      userAddressLabel: label,
      isLoadingNearby: true,
      clearSelectedFacility: true,
      clearRoutes: true,
    );

    List<NearbyFacility>? live;
    if (allowNetwork) {
      live = await OsmService.instance.nearbyFacilities(
        lat: loc.latitude,
        lng: loc.longitude,
        radiusMeters: 6000,
      );
    }

    if (!mounted) return;
    final offline = _offlineSeedAsNearby(loc);

    if (live != null && live.isNotEmpty) {
      // Merge any very close curated facilities (< 8km) not already in OSM list
      final seen = live.map((e) => e.name.toLowerCase()).toSet();
      final combined = <NearbyFacility>[
        ...live,
        ...offline.where(
          (f) => f.distanceKm <= 8.0 && !seen.contains(f.name.toLowerCase()),
        ),
      ]..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

      state = state.copyWith(
        facilities: combined.take(25).toList(),
        isLoadingNearby: false,
        usedLiveOsm: true,
        statusNote: 'Live OpenStreetMap hospitals & clinics near you',
      );
    } else {
      state = state.copyWith(
        facilities: offline,
        isLoadingNearby: false,
        usedLiveOsm: false,
        statusNote: 'Showing offline Bangladesh clinic directory',
      );
    }
  }

  /// Uses live device GPS, reverse-geocodes it via Nominatim, saves it, and reloads nearby hospitals.
  Future<void> refreshGpsProximity() async {
    state = state.copyWith(isLocating: true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        state = state.copyWith(
          isLocating: false,
          statusNote: 'GPS disabled — using saved location',
        );
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        state = state.copyWith(
          isLocating: false,
          statusNote: 'Location permission denied — set address manually',
        );
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      final pt = LatLng(pos.latitude, pos.longitude);
      final addr = await OsmService.instance.reverseGeocode(
            pt.latitude,
            pt.longitude,
          ) ??
          '${pt.latitude.toStringAsFixed(4)}, ${pt.longitude.toStringAsFixed(4)}';

      await _ref.read(userSessionProvider.notifier).updateLocation(
            address: addr,
            latitude: pt.latitude,
            longitude: pt.longitude,
          );
      if (!mounted) return;
      state = state.copyWith(isLocating: false);
      await loadNearbyForCurrentLocation(
        overrideLocation: pt,
        overrideLabel: addr,
      );
    } catch (e) {
      debugPrint('Geolocator fallback: $e');
      if (!mounted) return;
      state = state.copyWith(
        isLocating: false,
        statusNote: 'Could not read GPS — using saved location',
      );
    }
  }

  /// Searches by disease or symptoms using Groq AI to suggest hospital departments
  /// and rank matching nearby hospitals.
  Future<void> searchByDiseaseOrSymptom(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) {
      clearSymptomSearch();
      return;
    }

    final allowNetwork = !_ref.read(offlineSyncProvider).simulatedOffline;
    state = state.copyWith(
      symptomQuery: clean,
      isSearchingDepartments: true,
    );

    final rec = await GeminiAiService.instance.suggestDepartmentsForQuery(
      query: clean,
      isOnline: allowNetwork,
    );

    if (!mounted) return;
    state = state.copyWith(
      departmentRec: rec,
      isSearchingDepartments: false,
    );
  }

  void clearSymptomSearch() {
    state = state.copyWith(
      symptomQuery: '',
      isSearchingDepartments: false,
      clearDepartmentRec: true,
    );
  }

  /// Selects a hospital and fetches live street-by-street Foot & Car routes + ETA
  /// via free OSRM routing servers.
  Future<void> selectFacilityAndRoute(NearbyFacility facility) async {
    state = state.copyWith(
      selectedFacility: facility,
      isLoadingRoute: true,
      clearRoutes: true,
    );

    final allowNetwork = !_ref.read(offlineSyncProvider).simulatedOffline;
    if (!allowNetwork) {
      final km = facility.distanceKm * OsmService.roadFactor;
      state = state.copyWith(
        carRoute: RouteInfo(
          distanceKm: km,
          durationMin: OsmService.estimateMinutes(facility.distanceKm, TravelMode.car),
          points: [state.userLocation, facility.point],
          isLiveRoute: false,
        ),
        footRoute: RouteInfo(
          distanceKm: km,
          durationMin: OsmService.estimateMinutes(facility.distanceKm, TravelMode.foot),
          points: [state.userLocation, facility.point],
          isLiveRoute: false,
        ),
        isLoadingRoute: false,
      );
      return;
    }

    final results = await Future.wait([
      OsmService.instance.route(
        from: state.userLocation,
        to: facility.point,
        mode: TravelMode.car,
      ),
      OsmService.instance.route(
        from: state.userLocation,
        to: facility.point,
        mode: TravelMode.foot,
      ),
    ]);

    if (!mounted) return;
    state = state.copyWith(
      carRoute: results[0],
      footRoute: results[1],
      isLoadingRoute: false,
    );
  }

  void setTravelMode(TravelMode mode) {
    state = state.copyWith(travelMode: mode);
  }

  /// One-tap helpline & clinic phone dialer using `url_launcher`.
  static Future<bool> dialPhoneNumber(String number) async {
    final cleaned = number.replaceAll(RegExp(r'[^0-9+*#]'), '');
    if (cleaned.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: cleaned);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) return true;
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri);
      }
    } catch (e) {
      debugPrint('Dialer launch note: $e');
    }
    return false;
  }

  /// Opens free OpenStreetMap turn-by-turn directions in browser / maps app.
  static Future<bool> openExternalDirections({
    required LatLng from,
    required LatLng to,
    required TravelMode mode,
  }) async {
    final engine =
        mode == TravelMode.foot ? 'fossgis_osrm_foot' : 'fossgis_osrm_car';
    final uri = Uri.parse(
      'https://www.openstreetmap.org/directions?engine=$engine&route=${from.latitude}%2C${from.longitude}%3B${to.latitude}%2C${to.longitude}',
    );
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('External map launch note: $e');
      return false;
    }
  }
}

final findCareProvider =
    StateNotifierProvider<FindCareNotifier, FindCareState>((ref) {
  final session = ref.watch(userSessionProvider);
  final initialLoc = (session.latitude != 0.0 || session.longitude != 0.0)
      ? LatLng(session.latitude, session.longitude)
      : const LatLng(23.7461, 90.3742); // Dhaka default until address set
  final initialLabel = session.hasSetLocation
      ? session.address
      : session.upazila;
  return FindCareNotifier(ref, initialLoc, initialLabel);
});
