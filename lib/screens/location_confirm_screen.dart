import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../data/api_config.dart';
import '../data/app_storage.dart';
import '../data/seller_profile_store.dart';
import '../data/supabase_product_api.dart';
import '../services/auth_flow.dart';
import '../services/backend_service.dart';
import '../services/osm_geocoder.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/hover_press.dart';
import '../widgets/keyboard_aware_canvas.dart';
import 'seller_type_screen.dart';

import '../widgets/app_notice.dart';
/// "STEP 01 â€” Is this your location?" â€” Zeplin "Android Compact - 261".
///
/// Sits between [Step01LocationScreen] and [Step02SellerTypeScreen]. The map
/// is a real OpenStreetMap view: the design pin stays glued to the card
/// centre while the seller drags ("Drag the map to adjust"), the address
/// card is editable and both directions stay in sync through Nominatim
/// geocoding. "Confirm location" persists the pick to [SellerProfileStore]
/// (shared with Business Details), writes it to Supabase
/// (`seller_profiles.location` / `business_address` plus the pin
/// coordinates) with a pending-retry marker left behind when the write
/// fails, and opens STEP 02 only after the server confirmed it â€” a failed
/// save keeps the seller here with the real error instead of a fake
/// success.
///
/// Built against a 412x917 artboard, so every offset below is taken straight
/// from the design PNG.
class LocationConfirmScreen extends StatefulWidget {
  const LocationConfirmScreen({super.key, this.useCurrentLocation = false});

  static const double designWidth = 412;
  static const double designHeight = 917;

  /// True when the seller arrived here through Step 01's "Use my current
  /// location": the screen then fixes the GPS position on open (services
  /// check, permission prompt and settings guidance included) instead of
  /// only geocoding the stored address text.
  ///
  /// The "Select it Manually" link and every other entry point (onboarding
  /// resume, Business Details) keep the default `false`, so they never
  /// trigger a permission dialog on their own.
  final bool useCurrentLocation;

  /// Retries a location write that failed while offline.
  ///
  /// The State's `_persistLocation` stores a `{label, address, latitude,
  /// longitude}` marker BEFORE attempting the write and clears it only on
  /// success, so a seller who confirmed their address with no connectivity
  /// keeps it for the next login. Called from Splash (Firebase session
  /// resume) and the OTP login (logout -> login again, where Splash does not
  /// re-run). Failure leaves the marker in place for the next attempt.
  static void retryPendingLocation({required String uid, String? phone}) {
    final AppStorage? storage = AppStorage.current;
    final String raw =
        storage?.readString(StorageKeys.pendingLocationKey) ?? '';
    if (raw.trim().isEmpty) return;
    unawaited(() async {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is! Map) {
          await storage?.remove(StorageKeys.pendingLocationKey);
          return;
        }
        final String label = (decoded['label'] ?? '').toString().trim();
        final String address = (decoded['address'] ?? '').toString().trim();
        final double? latitude = _doubleOrNull(decoded['latitude']);
        final double? longitude = _doubleOrNull(decoded['longitude']);
        if (label.isEmpty && address.isEmpty) {
          await storage?.remove(StorageKeys.pendingLocationKey);
          return;
        }
        final api = SupabaseProductApi();
        api.userId = uid;
        await api
            .saveLocationDetails(
              label: label,
              address: address,
              latitude: latitude,
              longitude: longitude,
              phone: (phone ?? '').trim().isNotEmpty
                  ? phone!.trim()
                  : AuthFlow.instance.currentUserPhone,
            )
            .timeout(const Duration(seconds: 15));
        await storage?.remove(StorageKeys.pendingLocationKey);
        debugPrint('[LocationConfirm] pending location saved');
        // Keep the freshly saved address visible without waiting for the
        // next profile fetch.
        SellerProfileStore.instance.setBusinessLocation(
          location: label,
          address: address,
        );
      } catch (error) {
        debugPrint('[LocationConfirm] pending location retry failed: $error');
      }
    }());
  }

  /// Marker values are written by this app only, but a hand-edited or
  /// truncated marker must never crash the retry.
  static double? _doubleOrNull(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse((value ?? '').toString().trim());
  }

  @override
  State<LocationConfirmScreen> createState() => _LocationConfirmScreenState();
}

class _LocationConfirmScreenState extends State<LocationConfirmScreen> {
  static const LatLng _salem = LatLng(11.6643, 78.1460);
  static const double _defaultZoom = 14;

  final MapController _mapController = MapController();
  final TextEditingController _labelController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final FocusNode _labelFocus = FocusNode();
  final FocusNode _addressFocus = FocusNode();

  LatLng _center = _salem;
  double _zoom = _defaultZoom;
  bool _mapReady = false;

  /// True while text is being written from the map, so the controller
  /// listeners don't treat it as a typed address.
  bool _fromMap = false;

  int _geocodeSeq = 0;
  Timer? _searchDebounce;
  Timer? _reverseDebounce;
  Timer? _startupLocateTimer;

  /// True while a "use my current location" fix is running: it drives the
  /// map-card spinner and doubles as the in-flight guard, so a double tap
  /// (or the auto-run racing the recenter button) can never fire a second
  /// permission dialog or a second GPS request.
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    final SellerProfileStore store = SellerProfileStore.instance;
    _labelController.text =
        store.pickedLocation.isNotEmpty
            ? store.pickedLocation
            : (store.businessLocation.isNotEmpty
                ? store.businessLocation
                : 'Salem, Tamil Nadu');
    _addressController.text =
        store.pickedAddress.isNotEmpty
            ? store.pickedAddress
            : (store.businessAddress.isNotEmpty
                ? store.businessAddress
                : 'Fairlands, Salem · 636016');
    if (store.pickedLatitude != null && store.pickedLongitude != null) {
      _center = LatLng(store.pickedLatitude!, store.pickedLongitude!);
    }
    _labelController.addListener(_onLabelEdited);
    _addressController.addListener(_onAddressEdited);

    if (widget.useCurrentLocation) {
      // Explicit "Use my current location" tap: fix the GPS position as soon
      // as the screen is up. The label geocode below is skipped on this path
      // because the GPS result supersedes whatever text the store already
      // carried â€” the two lookups can never overwrite each other.
      _startupLocateTimer = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        unawaited(_recenter());
      });
    } else if (store.pickedLatitude == null) {
      // No coordinates yet: geocode the label so the map opens on the address
      // the seller already typed elsewhere (e.g. Business Details).
      _startupLocateTimer = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        unawaited(_initialLocate());
      });
    }
  }

  @override
  void dispose() {
    _startupLocateTimer?.cancel();
    _searchDebounce?.cancel();
    _reverseDebounce?.cancel();
    _labelController.dispose();
    _addressController.dispose();
    _labelFocus.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Address <-> map two-way sync (Nominatim â€” free OSM geocoder)
  // ---------------------------------------------------------------------------

  void _onLabelEdited() {
    if (_fromMap) return;
    SellerProfileStore.instance.setPickedLocation(
      label: _labelController.text,
    );
    _geocodeSeq++;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 800),
      () => _searchTyped(_labelController.text),
    );
  }

  void _onAddressEdited() {
    if (_fromMap) return;
    SellerProfileStore.instance.setPickedLocation(
      address: _addressController.text,
    );
    _geocodeSeq++;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 800),
      () => _searchTyped(_addressController.text),
    );
  }

  /// First open without coordinates: move the map to whatever location text
  /// the store already carries. Text stays untouched (it came from the
  /// seller), only the detail line is filled in when the store has none.
  Future<void> _initialLocate() async {
    final SellerProfileStore store = SellerProfileStore.instance;
    if (store.pickedLatitude != null) return;
    final String query = _labelController.text.trim();
    if (query.length < 3) return;
    final int seq = ++_geocodeSeq;
    final LatLng? hit = await OsmGeocoder.instance.search(query);
    if (!mounted || seq != _geocodeSeq || hit == null) return;
    _moveTo(hit);
    if (store.pickedAddress.isEmpty) {
      final OsmPlace? place = await OsmGeocoder.instance.reverse(hit);
      if (!mounted || seq != _geocodeSeq || place == null) return;
      _fromMap = true;
      _addressController.text = place.address;
      _fromMap = false;
      store.setPickedLocation(
        address: place.address,
        latitude: place.point.latitude,
        longitude: place.point.longitude,
      );
    }
  }

  /// Debounced forward geocode of a typed address: moves the map + pin.
  Future<void> _searchTyped(String query) async {
    if (query.trim().length < 3) return;
    final int seq = ++_geocodeSeq;
    final LatLng? hit = await OsmGeocoder.instance.search(query);
    if (!mounted || seq != _geocodeSeq) return;
    if (hit == null) {
      AppNotice.show(context, "Couldn't find this address on the map");
      return;
    }
    _moveTo(hit);
    SellerProfileStore.instance.setPickedLocation(
      latitude: hit.latitude,
      longitude: hit.longitude,
    );
  }

  /// Reverse geocodes the current pin centre into both address-card lines.
  Future<void> _reverseCurrent() async {
    final LatLng point = _center;
    _searchDebounce?.cancel();
    final int seq = ++_geocodeSeq;
    final OsmPlace? place = await OsmGeocoder.instance.reverse(point);
    if (!mounted || seq != _geocodeSeq) return;
    if (place == null) {
      // Keep the seller's text; just remember where the pin sits.
      SellerProfileStore.instance.setPickedLocation(
        latitude: point.latitude,
        longitude: point.longitude,
      );
      return;
    }
    _fromMap = true;
    _labelController.text = place.label;
    _addressController.text = place.address;
    _fromMap = false;
    SellerProfileStore.instance.setPickedLocation(
      label: place.label,
      address: place.address,
      latitude: point.latitude,
      longitude: point.longitude,
    );
  }

  /// The latest pin -> address lookup, so Confirm can wait for it.
  Future<void>? _lookup;

  void _scheduleReverse() {
    _reverseDebounce?.cancel();
    _reverseDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _lookup = _reverseCurrent();
    });
  }

  void _moveTo(LatLng point, {double? zoom}) {
    if (_mapReady) {
      _mapController.move(point, zoom ?? _zoom);
    }
    setState(() {
      _center = point;
      if (zoom != null) _zoom = zoom;
    });
  }

  // ---------------------------------------------------------------------------
  // Overlays
  // ---------------------------------------------------------------------------

  void _onMapMoved(MapPosition position, bool hasGesture) {
    final LatLng? center = position.center;
    if (center == null) return;
    if (position.zoom != null) _zoom = position.zoom!;
    setState(() => _center = center);
    if (hasGesture) _scheduleReverse();
  }

  void _onMapTapped(TapPosition tapPosition, LatLng point) {
    _moveTo(point);
    _scheduleReverse();
  }

  /// Recentre on the seller's GPS position â€” the map card's recenter button,
  /// and (with [LocationConfirmScreen.useCurrentLocation]) automatically when
  /// the screen was opened from Step 01's "Use my current location".
  ///
  /// Order of operations: location services -> permission -> fix ->
  /// reverse geocode. Disabled services and a permanently denied permission
  /// both open a dialog that hands the user to the OS settings instead of
  /// failing silently; a plain denial gets an explanatory message.
  ///
  /// [_locating] is set synchronously before the first await (so nothing can
  /// run this twice) and cleared in `finally`; every await is followed by a
  /// `mounted` check, so a fix resolving after disposal never touches a dead
  /// widget. Falls back to no movement rather than pinning stale coordinates.
  Future<void> _recenter() async {
    if (_locating || !mounted) return;
    setState(() => _locating = true);
    try {
      // GPS off: say so and offer the OS location settings, instead of
      // letting getCurrentPosition fail into a silent catch.
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (!mounted) return;
        await _guideToSettings(
          title: 'Location services are off',
          message:
              'Turn on GPS (location services) to use your current location, '
              'then try again.',
          actionLabel: 'Open settings',
          open: Geolocator.openLocationSettings,
        );
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (!mounted) return;
      }
      if (permission == LocationPermission.deniedForever) {
        await _guideToSettings(
          title: 'Location permission denied',
          message:
              'Location access was permanently denied. Allow it for this app '
              'in your device settings to use your current location.',
          actionLabel: 'Open settings',
          open: Geolocator.openAppSettings,
        );
        return;
      }
      if (permission == LocationPermission.denied) {
        _showMessage(
          'Location permission denied. Allow it to use your current location.',
        );
        return;
      }

      try {
        final Position position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        ).timeout(const Duration(seconds: 8));
        if (!mounted) return;
        _moveTo(LatLng(position.latitude, position.longitude));
        _scheduleReverse();
      } on TimeoutException {
        if (mounted) {
          _showMessage('Could not get your location (timed out). Try again.');
        }
      } on LocationServiceDisabledException {
        if (mounted) {
          _showMessage(
            'Location services were turned off. Enable GPS and try again.',
          );
        }
      } on PermissionDeniedException {
        if (mounted) {
          _showMessage('Location permission was denied.');
        }
      } catch (_) {
        if (mounted) {
          _showMessage("Couldn't get your location. Please try again.");
        }
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Explains why a setting has to change and, on the confirm tap, hands the
  /// user to the OS. The dialog is only shown while mounted, and the settings
  /// intent itself needs no BuildContext, so a disposal during the await
  /// cannot leak a dead context.
  Future<void> _guideToSettings({
    required String title,
    required String message,
    required String actionLabel,
    required Future<bool> Function() open,
  }) async {
    if (!mounted) return;
    final bool confirmed =
        await showDialog<bool>(
              context: context,
              builder: (BuildContext context) => AlertDialog(
                title: Text(title),
                content: Text(message),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(actionLabel),
                  ),
                ],
              ),
            ) ??
            false;
    if (!confirmed || !mounted) return;
    try {
      await open();
    } catch (_) {
      _showMessage('Could not open the device settings from here.');
    }
  }

  // ---------------------------------------------------------------------------
  // Confirm
  // ---------------------------------------------------------------------------

  /// True while STEP 01 is being written to Supabase: the confirm button
  /// turns into a spinner and ignores taps, so a double tap cannot submit
  /// the step twice.
  bool _saving = false;

  void _showMessage(String message) {
    AppNotice.show(context, message);
  }

  /// Saves the confirmed pick and only then opens STEP 02: nothing
  /// navigates forward before the server acknowledged the write, so a step
  /// is never marked done on an unconfirmed save and no success is faked.
  Future<void> _confirm() async {
    if (_saving) return;
    if (_locating) {
      _showMessage('Still finding your location. Please wait a moment.');
      return;
    }
    // A lookup still pending for the moved pin would otherwise finish after
    // the old address was saved, and later screens would show a different one.
    setState(() => _saving = true);
    if (_reverseDebounce?.isActive ?? false) {
      _reverseDebounce!.cancel();
      _lookup = _reverseCurrent();
    }
    await _lookup;
    if (!mounted) return;
    _searchDebounce?.cancel();
    _geocodeSeq++;
    final SellerProfileStore store = SellerProfileStore.instance;
    final String label = _labelController.text.trim();
    final String address = _addressController.text.trim();
    if (label.isEmpty && address.isEmpty) {
      setState(() => _saving = false);
      _showMessage('Move the pin or enter an address to continue.');
      return;
    }
    store.setPickedLocation(
      label: label,
      address: address,
      latitude: _center.latitude,
      longitude: _center.longitude,
    );
    // Every location display (home, profile, orders, Business & Farm)
    // reads businessLocation/businessAddress â€” mirror the pick so all of
    // them switch to it right away (this is the local half of the save).
    store.setBusinessLocation(location: label, address: address);

    FocusScope.of(context).unfocus();

    // Best-effort `PUT /onboarding/location` for the legacy backend: it must
    // never gate navigation, so it runs alongside the Supabase write.
    unawaited(_saveLocation());

    final bool saved = await _persistLocation(
      label: label,
      address: address,
      phone: store.mobile,
      latitude: _center.latitude,
      longitude: _center.longitude,
    );
    if (!mounted) return;
    setState(() => _saving = false);

    if (!saved) {
      // Real error surfaced; the pending marker written above stays in
      // place for the retry on the next login. The seller remains on
      // STEP 01 â€” nothing was marked complete without a confirmed write.
      _showMessage(
        'Could not save your location to the server. '
        'Check your connection and try again.',
      );
      return;
    }

    // STEP 01 is done the moment the pick is confirmed AND saved â€” record
    // it so a relaunch mid-onboarding resumes on the next unfinished page.
    store.setLocationComplete(true);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const Step02SellerTypeScreen()),
    );
  }

  /// Writes the confirmed address to `seller_profiles.location` /
  /// `business_address` (with the map coordinates) and returns whether the
  /// server accepted it.
  ///
  /// A pending marker is stored BEFORE the attempt and cleared only on
  /// success, so a failed write is retried on the next login instead of
  /// being lost. The caller decides what a `false` means for navigation â€”
  /// here it always means "stay on this step".
  static Future<bool> _persistLocation({
    required String label,
    required String address,
    required String phone,
    double? latitude,
    double? longitude,
  }) async {
    if (!ApiConfig.hasSupabaseCredentials) return true;
    final AppStorage? storage = AppStorage.current;
    const String key = StorageKeys.pendingLocationKey;
    try {
      await storage?.writeString(
        key,
        jsonEncode(<String, Object?>{
          'label': label,
          'address': address,
          'latitude': ?latitude,
          'longitude': ?longitude,
        }),
      );
    } catch (_) {
      // Marker is best-effort; the direct attempt below still runs.
    }
    try {
      await SupabaseProductApi()
          .saveLocationDetails(
            label: label,
            address: address,
            latitude: latitude,
            longitude: longitude,
            phone: phone,
          )
          .timeout(const Duration(seconds: 15));
      try {
        await storage?.remove(key);
      } catch (_) {}
      debugPrint('[LocationConfirm] location saved');
      return true;
    } catch (error) {
      debugPrint('[LocationConfirm] saveLocationDetails failed: $error');
      return false;
    }
  }

  /// Best-effort `PUT /onboarding/location` so the backend marks the step;
  /// failures are logged and swallowed so onboarding never regresses.
  static Future<void> _saveLocation() async {
    try {
      final String? token = await AuthFlow.instance.getIdToken();
      if (token == null || token.isEmpty) return;
      final SellerProfileStore store = SellerProfileStore.instance;
      final String label = store.pickedLocation;
      final String address = store.pickedAddress;
      final List<String> parts = label.split(',');
      final String city = parts.first.trim();
      final String state = parts.skip(1).join(',').trim();
      final Match? pinMatch = RegExp(r'\b\d{6}\b').firstMatch(address);
      await BackendService.saveLocation(
        token,
        city: city.isEmpty ? null : city,
        state: state.isEmpty ? null : state,
        address: address.isEmpty ? null : address,
        pincode: pinMatch?.group(0),
        latitude: store.pickedLatitude,
        longitude: store.pickedLongitude,
      ).timeout(const Duration(seconds: 15));
    } catch (error) {
      debugPrint('[LocationConfirm] saveLocation failed: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: KeyboardAwareCanvas(
        designWidth: LocationConfirmScreen.designWidth,
        designHeight: LocationConfirmScreen.designHeight,
        child: Stack(
          children: [
            const Positioned(left: -94.2, top: -159.5, child: _PaleBlob()),
            const Positioned(right: 29, top: 76, child: _StepLabel()),
            if (Localizations.localeOf(context).languageCode == 'ta')
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 114, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(AppStrings.trOf(context, 'Is this your location?'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, height: 1.15, color: AppColors.textPrimary), softWrap: true),
                      const SizedBox(height: 10),
                      Text(AppStrings.trOf(context, "Move the map if the pin isn\u2019t exact, Buyers use this to find you."), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w400, height: 22 / 17, color: AppColors.textSecondary), softWrap: true),
                      const SizedBox(height: 20),
                      Center(child: _MapCard(map: _buildMap(), onRecenter: _recenter, locating: _locating)),
                      const SizedBox(height: 20),
                      Center(
                        child: _LocationCard(
                          labelController: _labelController, addressController: _addressController, labelFocus: _labelFocus, addressFocus: _addressFocus,
                          onChange: () { _labelFocus.requestFocus(); _labelController.selection = TextSelection.collapsed(offset: _labelController.text.length); },
                        ),
                      ),
                      const SizedBox(height: 24),
                      Center(child: _ConfirmButton(onConfirm: _confirm, saving: _saving)),
                    ],
                  ),
                ),
              )
            else ...[
              const Positioned(left: 25, top: 113.5, child: _Title()),
              const Positioned(left: 25, right: 25, top: 151, child: _Subtitle()),
              Positioned(left: 28, top: 247, child: _MapCard(map: _buildMap(), onRecenter: _recenter, locating: _locating)),
              Positioned(
                left: 24, top: 561,
                child: _LocationCard(
                  labelController: _labelController, addressController: _addressController, labelFocus: _labelFocus, addressFocus: _addressFocus,
                  onChange: () { _labelFocus.requestFocus(); _labelController.selection = TextSelection.collapsed(offset: _labelController.text.length); },
                ),
              ),
              Positioned(left: 24, top: 731, child: _ConfirmButton(onConfirm: _confirm, saving: _saving)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMap() {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _center,
        initialZoom: _zoom,
        onMapReady: () => _mapReady = true,
        onPositionChanged: _onMapMoved,
        onTap: _onMapTapped,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.seller_app.seller',
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: _center,
              alignment: Alignment.bottomCenter,
              child: const _DesignPin(),
            ),
          ],
        ),
        const RichAttributionWidget(
          attributions: [
            TextSourceAttribution('OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }
}

class _PaleBlob extends StatelessWidget {
  const _PaleBlob();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 300,
      height: 300,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.paleCircle,
            AppColors.paleCircle,
            Color(0xFFE5F8EA),
          ],
          stops: [0, 0.55, 1],
        ),
      ),
    );
  }
}

class _StepLabel extends StatelessWidget {
  const _StepLabel();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'STEP 01'), style: AppTextStyles.stepLabel);
  }
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppStrings.trOf(context, 'Is this your location?'),
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        height: 1,
        color: AppColors.textPrimary,
      ),
    );
  }
}

class _Subtitle extends StatelessWidget {
  const _Subtitle();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppStrings.trOf(
        context,
        'Move the map if the pin isn\u2019t exact, Buyers use this to find you.',
      ),
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w400,
        height: 22 / 17,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _MapCard extends StatelessWidget {
  const _MapCard({
    required this.map,
    required this.onRecenter,
    this.locating = false,
  });

  final Widget map;
  final VoidCallback onRecenter;

  /// Shown while a GPS fix is running: a scrim + spinner over the map. It
  /// ignores pointer input, so the seller can still drag the map meanwhile â€”
  /// the sequence guards in the geocode path already handle that race.
  final bool locating;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('locationMapCard'),
      width: 360,
      height: 283,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 30,
            offset: Offset(0, 12),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0x99FFFFFF), width: 1.2),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Positioned.fill(child: map),
            const Positioned(left: 9, top: 22, child: IgnorePointer(child: _DragPill())),
            Positioned(left: 300, top: 245, child: _RecenterButton(onTap: onRecenter)),
            if (locating)
              const Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Color(0x2E000000),
                    child: Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DragPill extends StatelessWidget {
  const _DragPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.location_on_outlined,
            size: 11,
            color: Color(0xFF3E9B4E),
          ),
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Text(
              AppStrings.trOf(context, 'Drag the map to adjust'),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1,
                color: Color(0xFF6B6C6E),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecenterButton extends StatelessWidget {
  const _RecenterButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: HoverPress.icon(
        child: Container(
          width: 26,
          height: 26,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0x1F000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: const Icon(
            Icons.my_location,
            size: 15,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.labelController,
    required this.addressController,
    required this.labelFocus,
    required this.addressFocus,
    required this.onChange,
  });

  final TextEditingController labelController;
  final TextEditingController addressController;
  final FocusNode labelFocus;
  final FocusNode addressFocus;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('locationCard'),
      width: 364,
      height: 46,
      decoration: BoxDecoration(
        color: const Color(0xFFFDFDFD),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF2F3F1)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 16,
            top: 11.5,
            child: Container(
              width: 23,
              height: 23,
              decoration: const BoxDecoration(
                color: Color(0xFFE4F4E5),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.location_on_outlined,
                size: 13,
                color: Color(0xFF3E9B4E),
              ),
            ),
          ),
          Positioned(
            left: 59,
            top: 7,
            child: Text(
              AppStrings.trOf(context, 'Your location'),
              style: const TextStyle(
                fontSize: 9,
                height: 1,
                color: Color(0xFF9A9B9D),
              ),
            ),
          ),
          Positioned(
            left: 59,
            top: 15.5,
            child: SizedBox(
              width: 230,
              height: 12,
              child: TextField(
                key: const Key('locationLabelField'),
                controller: labelController,
                focusNode: labelFocus,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1,
                  color: Color(0xFF707173),
                ),
                cursorColor: AppColors.primary,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  isCollapsed: true,
                ),
              ),
            ),
          ),
          Positioned(
            left: 59,
            top: 28,
            child: SizedBox(
              width: 230,
              height: 10,
              child: TextField(
                key: const Key('locationAddressField'),
                controller: addressController,
                focusNode: addressFocus,
                keyboardType: TextInputType.streetAddress,
                style: const TextStyle(
                  fontSize: 9,
                  height: 1,
                  color: Color(0xFFB0B1B3),
                ),
                cursorColor: AppColors.primary,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  isCollapsed: true,
                ),
              ),
            ),
          ),
          Positioned(
            right: 16,
            top: 16,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onChange,
              child: Text(
                AppStrings.trOf(context, 'Change'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  height: 1,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({required this.onConfirm, this.saving = false});

  final VoidCallback onConfirm;

  /// True while STEP 01 is being written: the label swaps for a spinner and
  /// taps are ignored, so the step can never be submitted twice.
  final bool saving;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: saving ? null : onConfirm,
      child: HoverPress.button(
        enabled: !saving,
        child: Container(
          key: const Key('confirmLocationButton'),
          width: 364,
          height: 54,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.all(Radius.circular(16)),
            boxShadow: [
              BoxShadow(
                color: Color(0x1C000000),
                blurRadius: 120,
                offset: Offset(0, 30),
              ),
            ],
          ),
          child: saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.surface,
                  ),
                )
              : Text(
                  AppStrings.trOf(context, 'Confirm location'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    height: 1,
                    letterSpacing: 0.2,
                    color: AppColors.surface,
                  ),
                ),
        ),
      ),
    );
  }
}

/// The Zeplin pin, redrawn as a marker: tip/shadow anchored to the geographic
/// point (flutter_map [Alignment.bottomCenter]), gradient body from the
/// design's yellow-through-green ramp.
class _DesignPin extends StatelessWidget {
  const _DesignPin();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: const Size(44, 60), painter: const _PinPainter());
  }
}

class _PinPainter extends CustomPainter {
  const _PinPainter();

  static const double _cx = 22;
  static const double _cy = 18;
  static const double _radius = 18;
  static const double _tip = 55;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(_cx, _tip + 4),
        width: 24,
        height: 5,
      ),
      Paint()
        ..color = const Color(0x1A000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );

    final Path pin = Path()
      ..moveTo(_cx, _tip)
      ..cubicTo(_cx - 6, 42, _cx - _radius, 34, _cx - _radius, _cy)
      ..arcToPoint(
        Offset(_cx + _radius, _cy),
        radius: const Radius.circular(_radius),
        clockwise: true,
      )
      ..cubicTo(_cx + _radius, 34, _cx + 6, 42, _cx, _tip)
      ..close();

    canvas.drawPath(
      pin,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFF6DC6B),
            Color(0xFFEFD264),
            Color(0xFF8FBF55),
            Color(0xFF3E9B4E),
          ],
          stops: [0, 0.4, 0.62, 0.9],
        ).createShader(Rect.fromLTRB(_cx - _radius, 0, _cx + _radius, _tip)),
    );

    final RRect square = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(_cx, _cy), width: 26, height: 26),
      const Radius.circular(7),
    );
    canvas.drawRRect(square, Paint()..color = AppColors.surface);

    final Paint glyph = Paint()..color = const Color(0xFF3E9B4E);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(_cx, _cy),
          width: 14,
          height: 14,
        ),
        const Radius.circular(2.5),
      ),
      glyph,
    );
    final Paint glyphWhite = Paint()..color = AppColors.surface;
    canvas.drawCircle(Offset(_cx, _cy - 1.2), 2.6, glyphWhite);
    final Path glyphTail = Path()
      ..moveTo(_cx - 2.1, _cy + 0.6)
      ..lineTo(_cx + 2.1, _cy + 0.6)
      ..lineTo(_cx, _cy + 3.4)
      ..close();
    canvas.drawPath(glyphTail, glyphWhite);
  }

  @override
  bool shouldRepaint(covariant _PinPainter oldDelegate) => false;
}
