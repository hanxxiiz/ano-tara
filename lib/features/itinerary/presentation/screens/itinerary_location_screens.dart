import 'package:flutter/material.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_input_field.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../data/place_service.dart';
import '../../data/itinerary_entry.dart';
import '../widgets/itinerary_entry_widgets.dart';
import '../widgets/itinerary_map.dart';

/// App bar shared by the itinerary entry screens: back arrow, title, ink rule.
PreferredSizeWidget itineraryAppBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
}) {
  return AppBar(
    backgroundColor: AppColors.background,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleSpacing: 0,
    leading: IconButton(
      tooltip: 'Back',
      icon: const Icon(Iconsax.arrow_left, color: AppColors.secondaryDark),
      onPressed: () => Navigator.of(context).maybePop(),
    ),
    title: Text(title, style: AppTypography.topBarTitle),
    actions: actions,
    shape: const Border(
      bottom: BorderSide(
        color: AppTypography.topBarDividerColor,
        width: AppTypography.topBarDividerThickness,
      ),
    ),
  );
}

/// Pops with the confirmed [PlaceResult], or `null` if the user backs out.
class LocationSearchScreen extends StatefulWidget {
  final String destination;
  final PlaceService? placeService;
  final ItineraryEntryType? entryType;

  const LocationSearchScreen({
    super.key,
    required this.destination,
    this.placeService,
    this.entryType,
  });

  @override
  State<LocationSearchScreen> createState() => _LocationSearchScreenState();
}

class _LocationSearchScreenState extends State<LocationSearchScreen> {
  late final PlaceService _service = widget.placeService ?? defaultPlaceService;
  final _query = TextEditingController();
  List<PlaceResult> _topPicks = const [];
  List<PlaceResult> _results = const [];
  List<PlaceResult> _badgePlaces = const [];
  PlaceResult? _selected;
  int _searchToken = 0;

  bool get _searching => _query.text.trim().isNotEmpty;
  List<PlaceResult> get _shown => _searching ? _results : _topPicks;

  @override
  void initState() {
    super.initState();
    _loadTopPicks();
    _loadBadgePlaces();
  }

  Future<void> _loadTopPicks() async {
    try {
      final picks = await _service.topPicks(widget.destination);
      if (mounted) setState(() => _topPicks = picks);
    } catch (_) {
      if (mounted) {
        showAppToast(
          context,
          'Could not load places. Check your TomTom key and connection.',
        );
      }
    }
  }

  Future<void> _loadBadgePlaces() async {
    final type = widget.entryType;
    if (type == null) return;
    final query = switch (type) {
      ItineraryEntryType.dining => 'restaurant',
      ItineraryEntryType.accommodation => 'hotel',
      ItineraryEntryType.activity => 'tourist attraction',
    };
    try {
      final places = await _service.search(widget.destination, query);
      if (mounted) setState(() => _badgePlaces = places);
    } catch (_) {
      // Search results and the rest of the map remain available.
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _onQueryChanged(String text) async {
    final token = ++_searchToken;
    setState(() {
      _selected = null;
      _results = [];
    });
    if (text.trim().isEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || token != _searchToken) return;
    try {
      final results = await _service.search(widget.destination, text);
      if (!mounted || token != _searchToken) return;
      setState(() => _results = results);
    } catch (_) {
      if (mounted && token == _searchToken) {
        showAppToast(
          context,
          'Place search failed. Check your TomTom key and connection.',
        );
      }
    }
  }

  void _select(PlaceResult place) {
    FocusScope.of(context).unfocus();
    setState(() => _selected = place);
  }

  @override
  Widget build(BuildContext context) {
    final center = _service.centerFor(widget.destination);
    final selected = _selected;
    final visiblePlaces = selected == null ? _shown : [selected];
    final badgeIds = _badgePlaces.map((place) => place.id).toSet();
    final pins = [
      if (selected == null)
        for (final p in _badgePlaces)
          if (p.hasCoordinates)
            ItineraryMapPin(
              id: p.id,
              latitude: p.latitude!,
              longitude: p.longitude!,
              label: p.name,
              badgeType: widget.entryType,
            ),
      for (final p in visiblePlaces)
        if (p.hasCoordinates && (selected != null || !badgeIds.contains(p.id)))
          ItineraryMapPin(
            id: p.id,
            latitude: p.latitude!,
            longitude: p.longitude!,
            label: p.name,
          ),
    ];

    return PopScope(
      // Back from "Selected Location" returns to the list first.
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selected = null);
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: itineraryAppBar(context, 'Add Entry'),
        body: Stack(
          children: [
            Positioned.fill(
              child: ItineraryMap(
                // Re-center when switching between the list and a place.
                key: ValueKey(selected?.id ?? 'list'),
                centerLatitude: selected?.latitude ?? center.latitude,
                centerLongitude: selected?.longitude ?? center.longitude,
                zoom: selected?.hasCoordinates == true ? 16 : 13,
                highlightedId: selected?.id,
                entryType: widget.entryType,
                pins: pins,
                onPinTap: selected != null
                    ? null
                    : (pin) => _select(
                        [
                          ..._shown,
                          ..._badgePlaces,
                        ].firstWhere((p) => p.id == pin.id),
                      ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _SearchBar(
                controller: _query,
                hint: 'Search for a place...',
                onChanged: _onQueryChanged,
                onClear: () {
                  _query.clear();
                  _onQueryChanged('');
                },
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: selected == null
                  ? _buildListSheet(context)
                  : _buildSelectedSheet(selected),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListSheet(BuildContext context) {
    final shown = _shown;
    final typed = _query.text.trim();
    final maxHeight = MediaQuery.of(context).size.height * 0.5;

    return MapBottomSheet(
      title: _searching ? 'Results' : 'Top Picks Nearby',
      maxHeight: maxHeight,
      scrollable: true,
      children: [
        for (final place in shown) ...[
          PlaceCard(
            name: place.name,
            address: place.address,
            openingHours: place.openingHours,
            onTap: () => _select(place),
          ),
          const SizedBox(height: 12),
        ],
        if (_searching && shown.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'No places match "$typed" near ${widget.destination}.',
              style: AppTypography.bodySmall.copyWith(color: AppColors.slate),
            ),
          ),
        if (_searching)
          PlaceCard(
            name: 'Use "$typed" as the location',
            address: '',
            icon: Iconsax.edit_25,
            onTap: () => Navigator.of(context).pop(PlaceResult.custom(typed)),
          ),
      ],
    );
  }

  Widget _buildSelectedSheet(PlaceResult place) {
    return MapBottomSheet(
      title: 'Selected Location',
      maxHeight: MediaQuery.of(context).size.height * 0.65,
      scrollable: true,
      children: [
        PlaceCard(
          name: place.name,
          address: place.address,
          openingHours: place.openingHours,
        ),
        const SizedBox(height: 12),
        Text(
          'Phone: ${place.phone?.isNotEmpty == true ? place.phone : 'Not available'}',
          style: AppTypography.bodySmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Opening hours (local time, next 7 days)',
          style: AppTypography.bodySmall,
        ),
        Text(
          place.openingHours.isEmpty
              ? 'Not available'
              : place.openingHours.join('\n'),
          style: AppTypography.bodySmall,
        ),
        const SizedBox(height: 20),
        AppButton(
          text: 'Confirm Location',
          customHeight: 46,
          borderRadius: 14,
          onPressed: () => Navigator.of(context).pop(place),
        ),
        const SizedBox(height: 12),
        AppButton(
          text: 'Cancel',
          variant: AppButtonVariant.secondary,
          customHeight: 46,
          borderRadius: 14,
          onPressed: () => setState(() => _selected = null),
        ),
      ],
    );
  }
}

/// Rounded search field floating over the map.
class _SearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _SearchBar({
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 4),
            blurRadius: 0,
          ),
        ],
      ),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => AppInputField(
          controller: controller,
          hint: hint,
          borderRadius: 15,
          prefixIcon: const Icon(
            Iconsax.search_normal_1,
            size: 18,
            color: AppColors.secondaryDark,
          ),
          suffixIcon: value.text.trim().isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppColors.secondaryDark,
                  ),
                  onPressed: onClear,
                ),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// White sheet docked to the bottom of the map screens: drag handle,
/// title, then [children].
class MapBottomSheet extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final double? maxHeight;

  /// Scroll [children] when they don't fit in [maxHeight].
  final bool scrollable;

  const MapBottomSheet({
    super.key,
    required this.title,
    required this.children,
    this.maxHeight,
    this.scrollable = false,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight ?? double.infinity),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(color: AppColors.secondaryDark, width: 2),
          left: BorderSide(color: AppColors.secondaryDark, width: 2),
          right: BorderSide(color: AppColors.secondaryDark, width: 2),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.secondaryDark,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Text(
              title,
              style: AppTypography.h3.copyWith(
                color: AppColors.secondaryDark,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Flexible(
            child: scrollable
                ? SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
                    child: body,
                  )
                : Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
                    child: body,
                  ),
          ),
        ],
      ),
    );
  }
}

/// View in Map (07.19): the entry's place on a full-screen map with a
/// "Location Details" sheet.
class ViewInMapScreen extends StatelessWidget {
  final String placeName;
  final String address;
  final double latitude;
  final double longitude;
  final double? rating;
  final List<String> openingHours;
  final PlaceService? placeService;
  final ItineraryEntryType? entryType;

  final String? entrySummary;

  const ViewInMapScreen({
    super.key,
    required this.placeName,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.rating,
    this.entrySummary,
    this.openingHours = const [],
    this.placeService,
    this.entryType,
  });

  Future<List<String>> _loadHours() async {
    if (openingHours.isNotEmpty) return openingHours;
    try {
      final places = await (placeService ?? defaultPlaceService).search(
        address,
        placeName,
      );
      for (final place in places) {
        if (place.name.toLowerCase() == placeName.toLowerCase() &&
            place.hasCoordinates &&
            distanceKm(latitude, longitude, place.latitude!, place.longitude!) <
                0.2) {
          return place.openingHours;
        }
      }
    } catch (_) {
      // Hours are optional; keep the location visible if the lookup fails.
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: itineraryAppBar(context, 'View in Map'),
      body: Stack(
        children: [
          Positioned.fill(
            child: ItineraryMap(
              centerLatitude: latitude,
              centerLongitude: longitude,
              zoom: 16,
              highlightedId: 'entry',
              entryType: entryType,
              pins: [
                ItineraryMapPin(
                  id: 'entry',
                  latitude: latitude,
                  longitude: longitude,
                  label: placeName,
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: MapBottomSheet(
              title: 'Location Details',
              children: [
                FutureBuilder<List<String>>(
                  future: _loadHours(),
                  builder: (context, snapshot) => PlaceCard(
                    name: placeName,
                    address: address,
                    openingHours: snapshot.data ?? openingHours,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
