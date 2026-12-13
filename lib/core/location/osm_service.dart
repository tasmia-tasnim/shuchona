import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// A place returned by the free OpenStreetMap Nominatim geocoder.
class PlaceResult {
  const PlaceResult({
    required this.displayName,
    required this.shortName,
    required this.lat,
    required this.lng,
  });

  final String displayName;
  final String shortName;
  final double lat;
  final double lng;

  LatLng get point => LatLng(lat, lng);
}

/// A real nearby healthcare facility from OpenStreetMap (via Overpass API).
class NearbyFacility {
  const NearbyFacility({
    required this.id,
    required this.name,
    required this.kind,
    required this.lat,
    required this.lng,
    required this.distanceKm,
    this.phone = '',
    this.address = '',
    this.specialities = const [],
    this.emergency = false,
    this.open24x7 = false,
    this.fromOfflineDirectory = false,
  });

  final String id;
  final String name;

  /// hospital | clinic | doctors | dentist
  final String kind;
  final double lat;
  final double lng;
  final double distanceKm;
  final String phone;
  final String address;
  final List<String> specialities;
  final bool emergency;
  final bool open24x7;
  final bool fromOfflineDirectory;

  LatLng get point => LatLng(lat, lng);

  bool get isHospital => kind == 'hospital';

  NearbyFacility withDistance(double km) => NearbyFacility(
        id: id,
        name: name,
        kind: kind,
        lat: lat,
        lng: lng,
        distanceKm: km,
        phone: phone,
        address: address,
        specialities: specialities,
        emergency: emergency,
        open24x7: open24x7,
        fromOfflineDirectory: fromOfflineDirectory,
      );
}

/// Real road route (distance + duration + polyline) from free OSRM servers.
class RouteInfo {
  const RouteInfo({
    required this.distanceKm,
    required this.durationMin,
    required this.points,
    required this.isLiveRoute,
  });

  final double distanceKm;
  final double durationMin;
  final List<LatLng> points;

  /// false when we fell back to a straight-line estimate (no internet / server busy)
  final bool isLiveRoute;
}

enum TravelMode { foot, car }

/// Free, key-less map services (no paid Google Maps API):
/// - Nominatim (OpenStreetMap) for address search & reverse geocoding
/// - Overpass API (OpenStreetMap) for nearby hospitals & clinics
/// - OSRM (routing.openstreetmap.de) for walking & driving routes + ETA
class OsmService {
  OsmService._();

  static final OsmService instance = OsmService._();

  static const _headers = {
    'User-Agent': 'SHUCHONA-Healthcare-App/1.0 (bd.org.shuchona.shuchona)',
    'Accept-Language': 'en,bn',
  };

  static const _overpassMirrors = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
  ];

  /// Average speeds used for estimates (Bangladesh city traffic is slow).
  static const double walkKmh = 4.5;
  static const double carKmh = 18.0;

  /// Roads are rarely straight; multiply straight-line distance by this.
  static const double roadFactor = 1.3;

  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _rad(double deg) => deg * math.pi / 180;

  /// Quick ETA estimate in minutes from straight-line distance.
  static double estimateMinutes(double straightKm, TravelMode mode) {
    final roadKm = straightKm * roadFactor;
    final speed = mode == TravelMode.foot ? walkKmh : carKmh;
    return (roadKm / speed) * 60;
  }

  Future<List<PlaceResult>> searchPlaces(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': q,
      'format': 'json',
      'limit': '8',
      'countrycodes': 'bd',
      'addressdetails': '0',
    });
    try {
      final res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
      return list.whereType<Map<String, dynamic>>().map((m) {
        final display = (m['display_name'] as String? ?? '').trim();
        return PlaceResult(
          displayName: display,
          shortName: display.split(',').take(2).join(',').trim(),
          lat: double.tryParse('${m['lat']}') ?? 0,
          lng: double.tryParse('${m['lon']}') ?? 0,
        );
      }).toList();
    } catch (e) {
      debugPrint('SHUCHONA Nominatim search error: $e');
      return const [];
    }
  }

  /// Converts a map pin position into a human-readable address.
  Future<String?> reverseGeocode(double lat, double lng) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'lat': lat.toStringAsFixed(6),
      'lon': lng.toStringAsFixed(6),
      'format': 'json',
      'zoom': '18',
    });
    try {
      final res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final m = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final display = (m['display_name'] as String? ?? '').trim();
      if (display.isEmpty) return null;
      // Keep the first 4 parts — short & readable like delivery apps.
      return display.split(',').map((e) => e.trim()).take(4).join(', ');
    } catch (e) {
      debugPrint('SHUCHONA Nominatim reverse error: $e');
      return null;
    }
  }

  /// Finds real hospitals, clinics, and doctors near a point from OpenStreetMap.
  /// Primary: Fast Nominatim bounded viewbox search (`hospital` + `clinic`)
  /// Secondary: Overpass API mirrors (adds extra `healthcare:speciality` tags when responsive)
  /// Returns null if offline / all free OSM endpoints failed (caller falls back offline).
  Future<List<NearbyFacility>?> nearbyFacilities({
    required double lat,
    required double lng,
    int radiusMeters = 5000,
  }) async {
    final merged = <String, NearbyFacility>{};
    var anyOnlineSuccess = false;

    // 1. Fast Nominatim bounded viewbox search (typically responds in ~1-2s)
    final delta = (radiusMeters / 111000.0).clamp(0.02, 0.12);
    final viewbox =
        '${(lng - delta).toStringAsFixed(5)},${(lat + delta).toStringAsFixed(5)},${(lng + delta).toStringAsFixed(5)},${(lat - delta).toStringAsFixed(5)}';

    for (final term in ['hospital', 'clinic']) {
      try {
        final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': term,
          'format': 'json',
          'limit': '25',
          'bounded': '1',
          'viewbox': viewbox,
          'extratags': '1',
        });
        final res = await http
            .get(uri, headers: _headers)
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          anyOnlineSuccess = true;
          final list = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
          for (final item in parseNominatimFacilities(
            list,
            originLat: lat,
            originLng: lng,
            fallbackKind: term,
          )) {
            merged.putIfAbsent(item.name.toLowerCase(), () => item);
          }
        }
      } catch (e) {
        debugPrint('SHUCHONA Nominatim nearby ($term) error: $e');
      }
    }

    // 2. If Nominatim returned fewer than 6 places, also query Overpass mirrors
    if (merged.length < 6) {
      final around = '(around:$radiusMeters,$lat,$lng)';
      final query = '[out:json][timeout:14];('
          'node["amenity"~"^(hospital|clinic|doctors|dentist)\$"]$around;'
          'way["amenity"~"^(hospital|clinic|doctors|dentist)\$"]$around;'
          'node["healthcare"~"^(hospital|clinic|centre)\$"]$around;'
          ');out center tags 60;';

      for (final mirror in _overpassMirrors) {
        try {
          final res = await http
              .post(
                Uri.parse(mirror),
                headers: {
                  ..._headers,
                  'Content-Type': 'application/x-www-form-urlencoded',
                },
                body: 'data=${Uri.encodeQueryComponent(query)}',
              )
              .timeout(const Duration(seconds: 12));
          if (res.statusCode != 200) continue;
          final bodyText = utf8.decode(res.bodyBytes).trim();
          if (!bodyText.startsWith('{')) continue;
          anyOnlineSuccess = true;
          final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
          final items = parseOverpassElements(
            decoded['elements'] as List<dynamic>? ?? const [],
            originLat: lat,
            originLng: lng,
          );
          for (final item in items) {
            merged[item.name.toLowerCase()] = item;
          }
          if (items.isNotEmpty) break;
        } catch (e) {
          debugPrint('SHUCHONA Overpass ($mirror) error: $e');
        }
      }
    }

    if (!anyOnlineSuccess && merged.isEmpty) return null;
    final list = merged.values.toList()
      ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    return list;
  }

  /// Parses Nominatim search results with `extratags=1` into [NearbyFacility].
  List<NearbyFacility> parseNominatimFacilities(
    List<dynamic> elements, {
    required double originLat,
    required double originLng,
    String fallbackKind = 'hospital',
  }) {
    final out = <NearbyFacility>[];
    for (final raw in elements) {
      if (raw is! Map<String, dynamic>) continue;
      final display = (raw['display_name'] as String? ?? '').trim();
      final explicitName = (raw['name'] as String? ?? '').trim();
      final name = explicitName.isNotEmpty
          ? explicitName
          : display.split(',').first.trim();
      if (name.isEmpty) continue;

      final lat = double.tryParse('${raw['lat']}');
      final lng = double.tryParse('${raw['lon']}');
      if (lat == null || lng == null) continue;

      final typeStr = (raw['type'] as String? ?? fallbackKind).toLowerCase();
      final kind = switch (typeStr) {
        'hospital' => 'hospital',
        'doctors' => 'doctors',
        'dentist' => 'dentist',
        'clinic' => 'clinic',
        _ => name.toLowerCase().contains('hospital') ? 'hospital' : fallbackKind,
      };

      final extra = (raw['extratags'] as Map<String, dynamic>?) ?? const {};
      final specRaw = (extra['healthcare:speciality'] ?? '').toString();
      final specialities = specRaw
          .split(RegExp(r'[;,]'))
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();

      final shortAddr = display
          .split(',')
          .skip(1)
          .map((e) => e.trim())
          .take(3)
          .join(', ');

      out.add(
        NearbyFacility(
          id: 'nom_${raw['place_id'] ?? name.hashCode}',
          name: name,
          kind: kind,
          lat: lat,
          lng: lng,
          distanceKm: haversineKm(originLat, originLng, lat, lng),
          phone: (extra['phone'] ?? extra['contact:phone'] ?? '')
              .toString()
              .split(';')
              .first
              .trim(),
          address: shortAddr,
          specialities: specialities,
          emergency: extra['emergency'] == 'yes',
          open24x7: (extra['opening_hours'] ?? '').toString().contains('24/7'),
        ),
      );
    }
    return out;
  }

  /// Parses raw Overpass elements (exposed for unit tests).
  List<NearbyFacility> parseOverpassElements(
    List<dynamic> elements, {
    required double originLat,
    required double originLng,
  }) {
    final seen = <String>{};
    final out = <NearbyFacility>[];
    for (final raw in elements) {
      if (raw is! Map<String, dynamic>) continue;
      final tags = (raw['tags'] as Map<String, dynamic>?) ?? const {};
      final name = (tags['name:en'] ?? tags['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;

      final center = raw['center'] as Map<String, dynamic>?;
      final lat = (raw['lat'] ?? center?['lat']) as num?;
      final lng = (raw['lon'] ?? center?['lon']) as num?;
      if (lat == null || lng == null) continue;

      final key = name.toLowerCase();
      if (!seen.add(key)) continue;

      final amenity = (tags['amenity'] ?? tags['healthcare'] ?? 'clinic')
          .toString()
          .toLowerCase();
      final kind = switch (amenity) {
        'hospital' => 'hospital',
        'doctors' => 'doctors',
        'dentist' => 'dentist',
        _ => 'clinic',
      };

      final specRaw = (tags['healthcare:speciality'] ?? '').toString();
      final specialities = specRaw
          .split(RegExp(r'[;,]'))
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();

      final addrParts = [
        tags['addr:housenumber'],
        tags['addr:street'],
        tags['addr:suburb'] ?? tags['addr:city'],
      ].whereType<Object>().map((e) => e.toString()).toList();

      final opening = (tags['opening_hours'] ?? '').toString();

      out.add(
        NearbyFacility(
          id: '${raw['type']}_${raw['id']}',
          name: name,
          kind: kind,
          lat: lat.toDouble(),
          lng: lng.toDouble(),
          distanceKm: haversineKm(originLat, originLng, lat.toDouble(), lng.toDouble()),
          phone: (tags['phone'] ?? tags['contact:phone'] ?? '')
              .toString()
              .split(';')
              .first
              .trim(),
          address: addrParts.join(', '),
          specialities: specialities,
          emergency: tags['emergency'] == 'yes',
          open24x7: opening.contains('24/7'),
        ),
      );
    }
    out.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    return out;
  }

  /// Real road route + travel time using free OSRM servers (walking or car).
  /// Falls back to a straight-line estimate if the server is unreachable.
  Future<RouteInfo> route({
    required LatLng from,
    required LatLng to,
    required TravelMode mode,
  }) async {
    final svc = mode == TravelMode.foot ? 'routed-foot' : 'routed-car';
    final profile = mode == TravelMode.foot ? 'foot' : 'driving';
    final coords =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    final uri = Uri.parse(
      'https://routing.openstreetmap.de/$svc/route/v1/$profile/$coords?overview=full&geometries=geojson',
    );
    try {
      final res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final routes = decoded['routes'] as List<dynamic>? ?? const [];
        if (routes.isNotEmpty) {
          final r = routes.first as Map<String, dynamic>;
          final geometry = r['geometry'] as Map<String, dynamic>?;
          final pts = (geometry?['coordinates'] as List<dynamic>? ?? const [])
              .whereType<List<dynamic>>()
              .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
              .toList();
          final distKm = ((r['distance'] as num?) ?? 0) / 1000;
          var durMin = ((r['duration'] as num?) ?? 0) / 60;
          // OSRM car times assume free-flowing roads; adjust for city traffic.
          if (mode == TravelMode.car) {
            durMin = math.max(durMin * 1.6, (distKm / carKmh) * 60);
          }
          return RouteInfo(
            distanceKm: distKm,
            durationMin: durMin,
            points: pts,
            isLiveRoute: true,
          );
        }
      }
    } catch (e) {
      debugPrint('SHUCHONA OSRM ($svc) error: $e');
    }
    final straight =
        haversineKm(from.latitude, from.longitude, to.latitude, to.longitude);
    return RouteInfo(
      distanceKm: straight * roadFactor,
      durationMin: estimateMinutes(straight, mode),
      points: [from, to],
      isLiveRoute: false,
    );
  }
}
