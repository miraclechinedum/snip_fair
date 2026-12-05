import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';

/// Whether the app may read the device position.
enum LocationAccess { granted, denied, deniedForever, serviceDisabled }

/// The device location, behind a seam so tests never touch real location.
///
/// Foreground ("while in use") only: nothing here asks for background
/// location.
abstract class AppointmentLocationProvider {
  Future<LocationAccess> checkAccess();

  /// Asks for "while in use" permission when it can still be asked.
  Future<LocationAccess> requestAccess();

  /// Position updates every [distanceFilterMeters] of movement, while the
  /// subscription lives.
  Stream<LocationFix> positionStream({int distanceFilterMeters = 50});

  /// One fresh fix, or null when none arrives in time.
  Future<LocationFix?> currentPosition();

  Future<bool> openAppSettings();
  Future<bool> openLocationSettings();
}

@LazySingleton(as: AppointmentLocationProvider)
class GeolocatorAppointmentLocationProvider
    implements AppointmentLocationProvider {
  static const _fixTimeLimit = Duration(seconds: 15);

  LocationAccess _map(LocationPermission permission) {
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationAccess.granted;
      case LocationPermission.deniedForever:
        return LocationAccess.deniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationAccess.denied;
    }
  }

  @override
  Future<LocationAccess> checkAccess() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationAccess.serviceDisabled;
      }
      return _map(await Geolocator.checkPermission());
    } catch (_) {
      return LocationAccess.denied;
    }
  }

  @override
  Future<LocationAccess> requestAccess() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationAccess.serviceDisabled;
      }
      final current = await Geolocator.checkPermission();
      if (current == LocationPermission.deniedForever) {
        return LocationAccess.deniedForever;
      }
      if (_map(current) == LocationAccess.granted) {
        return LocationAccess.granted;
      }
      // geolocator asks for "while in use" (iOS) / fine+coarse (Android);
      // background location is never requested.
      return _map(await Geolocator.requestPermission());
    } catch (_) {
      return LocationAccess.denied;
    }
  }

  LocationFix _fix(Position position) => LocationFix(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        recordedAt: position.timestamp.toUtc(),
      );

  @override
  Stream<LocationFix> positionStream({int distanceFilterMeters = 50}) =>
      Geolocator.getPositionStream(
        locationSettings: LocationSettings(
          distanceFilter: distanceFilterMeters,
        ),
      ).map(_fix);

  @override
  Future<LocationFix?> currentPosition() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: _fixTimeLimit),
      );
      return _fix(position);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }
}
