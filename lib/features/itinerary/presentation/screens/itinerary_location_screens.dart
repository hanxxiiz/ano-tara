import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../data/place_service.dart';
import '../../data/itinerary_entry.dart';
import '../widgets/itinerary_entry_widgets.dart';
import '../widgets/itinerary_map.dart';
import '../widgets/place_search_overlay.dart';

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
    title: Text(
      title,
      style: AppTypography.h3.copyWith(color: AppColors.secondaryDark),
    ),
    actions: actions,
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, thickness: 1, color: AppColors.secondaryDark),
    ),
  );
}

/// Pops with the confirmed [PlaceResult], or `null` if the user backs out.
class LocationSearchScreen extends StatefulWidget {
  final String destination;
  final PlaceService? placeService;
  final ItineraryEntryType? entryType;
  final PlaceResult? initialPlace;

  const LocationSearchScreen({
    super.key,
    required this.destination,
    this.placeService,
    this.entryType,
    this.initialPlace,
  });

  @override
  State<LocationSearchScreen> createState() => _LocationSearchScreenState();
}

class _LocationSearchScreenState extends State<LocationSearchScreen> {
  late final PlaceService _service = widget.placeService ?? defaultPlaceService;
  final _query = TextEditingController();
  List<PlaceResult> _topPicks = const [];
  List<PlaceResult> _results = const [];
  PlaceResult? _selected;
  int _searchToken = 0;
  bool _showResults = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialPlace;
    _loadTopPicks();
  }

  Future<void> _loadTopPicks() async {
    try {
      final picks = await _service.topPicks(widget.destination);
      if (mounted) {
        setState(() => _topPicks = uniquePlaces(picks).take(5).toList());
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not load places. Check your TomTom key and connection.',
            ),
          ),
        );
      }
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
      _showResults = text.trim().isNotEmpty;
      _results = [];
    });
    if (text.trim().isEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || token != _searchToken) return;
    try {
      final results = await _service.search(widget.destination, text);
      if (!mounted || token != _searchToken) return;
      setState(() => _results = uniquePlaces(results));
    } catch (_) {
      if (mounted && token == _searchToken) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Place search failed. Check your TomTom key and connection.',
            ),
          ),
        );
      }
    }
  }

  void _select(PlaceResult place) {
    FocusScope.of(context).unfocus();
    _searchToken++;
    setState(() {
      _selected = place;
      _showResults = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final center = _service.centerFor(widget.destination);
    final selected = _selected;
    final visiblePlaces = _showResults
        ? _results.take(5)
        : selected == null
        ? _topPicks
        : [selected];
    final places = {for (final p in visiblePlaces) p.id: p};
    final pins = [
      for (final p in places.values)
        if (p.hasCoordinates)
          ItineraryMapPin(
            id: p.id,
            latitude: p.latitude!,
            longitude: p.longitude!,
            label: p.name,
            neobrutalist: true,
            badgeType: widget.entryType,
          ),
    ];

    return PopScope(
      // Back from "Selected Location" returns to the list first.
      canPop: selected == null && !_showResults,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() {
            if (_showResults) {
              _showResults = false;
              FocusScope.of(context).unfocus();
            } else {
              _selected = null;
            }
          });
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: itineraryAppBar(
          context,
          widget.initialPlace == null ? 'Add Entry' : 'Change Location',
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: ItineraryMap(
                // Reuse the native map; ItineraryMap moves its camera in place.
                centerLatitude: selected?.latitude ?? center.latitude,
                centerLongitude: selected?.longitude ?? center.longitude,
                zoom: selected?.hasCoordinates == true ? 16 : 13,
                highlightedId: selected?.id,
                entryType: widget.entryType,
                pins: pins,
                onPinTap: (pin) => _select(places[pin.id]!),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: selected == null
                  ? _buildListSheet(context)
                  : _buildSelectedSheet(selected),
            ),
            if (_showResults)
              Positioned.fill(
                child: GestureDetector(
                  key: const Key('itinerary_search_dismiss'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    setState(() => _showResults = false);
                  },
                ),
              ),
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              bottom: _showResults ? 12 : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlaceSearchBar(
                    fieldKey: const ValueKey('itinerary-place-search'),
                    controller: _query,
                    hint: 'Search for a place...',
                    onChanged: _onQueryChanged,
                    onTap: () {
                      if (_query.text.trim().isNotEmpty) {
                        setState(() => _showResults = true);
                      }
                    },
                    onClear: () {
                      _query.clear();
                      _onQueryChanged('');
                    },
                  ),
                  if (_showResults) ...[
                    const SizedBox(height: 8),
                    Flexible(
                      child: PlaceSearchResults(
                        key: const Key('itinerary_place_results'),
                        results: _results,
                        typed: _query.text.trim(),
                        noun: 'location',
                        onSelect: _select,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListSheet(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.5;

    return MapBottomSheet(
      title: 'Top Picks Nearby',
      maxHeight: maxHeight,
      scrollable: true,
      children: [
        for (final place in _topPicks) ...[
          PlaceCard(
            name: place.name,
            address: place.address,
            onTap: () => _select(place),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildSelectedSheet(PlaceResult place) {
    return MapBottomSheet(
      title: 'Selected Location',
      maxHeight: MediaQuery.of(context).size.height * 0.65,
      scrollable: true,
      children: [
        PlaceCard(name: place.name, address: place.address),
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
class ViewInMapScreen extends StatefulWidget {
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

  @override
  State<ViewInMapScreen> createState() => _ViewInMapScreenState();
}

class _ViewInMapScreenState extends State<ViewInMapScreen> {
  bool _selected = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: itineraryAppBar(context, 'View in Map'),
      body: Stack(
        children: [
          Positioned.fill(
            child: ItineraryMap(
              centerLatitude: widget.latitude,
              centerLongitude: widget.longitude,
              zoom: 16,
              highlightedId: _selected ? 'entry' : null,
              entryType: widget.entryType,
              onPinTap: (_) => setState(() => _selected = true),
              pins: [
                ItineraryMapPin(
                  id: 'entry',
                  latitude: widget.latitude,
                  longitude: widget.longitude,
                  label: widget.placeName,
                  neobrutalist: true,
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: MapBottomSheet(
              title: 'Location Details',
              children: [
                PlaceCard(name: widget.placeName, address: widget.address),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
