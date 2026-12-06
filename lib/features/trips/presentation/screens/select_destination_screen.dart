import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/organisms/app_top_bar.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../itinerary/data/place_service.dart';
import '../../../itinerary/presentation/widgets/itinerary_map.dart';
import '../../../itinerary/presentation/widgets/place_search_overlay.dart';

/// Select Destination: map with a search bar and a "Selected Location"
/// sheet. Pops with the confirmed [PlaceResult], or null on Cancel / back.
///
/// Also picks the Meeting Place: pass [label] "Meeting Place" to change the
/// title, search hint and helper copy.
class SelectDestinationScreen extends StatefulWidget {
  final PlaceResult? initial;
  final PlaceService? placeService;

  /// What is being picked, e.g. "Destination" or "Meeting Place".
  final String label;

  const SelectDestinationScreen({
    super.key,
    this.initial,
    this.placeService,
    this.label = 'Destination',
  });

  @override
  State<SelectDestinationScreen> createState() =>
      _SelectDestinationScreenState();
}

class _SelectDestinationScreenState extends State<SelectDestinationScreen> {
  /// "destination" / "meeting place" for the hint and helper copy.
  String get _noun => widget.label.toLowerCase();

  // Roughly the middle of the Philippines, zoomed out.
  static const _defaultLat = 11.8;
  static const _defaultLng = 122.6;

  late final PlaceService _service = widget.placeService ?? defaultPlaceService;
  late final _query = TextEditingController(
    text: widget.initial?.hasCoordinates == true ? '' : widget.initial?.name,
  );
  late PlaceResult? _selected = widget.initial;
  List<PlaceResult> _popular = const [];
  List<PlaceResult> _results = const [];
  bool _showResults = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _loadPopular();
  }

  Future<void> _loadPopular() async {
    try {
      final list = await _service.popularDestinations();
      if (mounted) setState(() => _popular = uniquePlaces(list));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not load destinations. Check your TomTom key and connection.',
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
    final token = ++_token;
    setState(() {
      _showResults = text.trim().isNotEmpty;
      _results = [];
    });
    if (text.trim().isEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || token != _token) return;
    try {
      final results = await _service.search('', text);
      if (!mounted || token != _token) return;
      setState(() => _results = uniquePlaces(results));
    } catch (_) {
      if (mounted && token == _token) {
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
    _token++;
    setState(() {
      _selected = place;
      _showResults = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final pins = uniquePlaces([
      ?selected,
      if (selected == null || _showResults) ...[..._results, ..._popular],
    ]).where((p) => p.hasCoordinates).toList();
    final focus = selected != null && selected.hasCoordinates;
    final typed = _query.text.trim();

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(57),
        child: Column(
          children: [
            AppTopBar(title: 'Select ${widget.label}'),
            const ColoredBox(
              color: AppColors.secondaryDark,
              child: SizedBox(height: 1, width: double.infinity),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ItineraryMap(
                    centerLatitude: focus ? selected.latitude! : _defaultLat,
                    centerLongitude: focus ? selected.longitude! : _defaultLng,
                    zoom: focus ? 12 : 5.5,
                    highlightedId: selected?.id,
                    pins: [
                      for (final p in pins)
                        ItineraryMapPin(
                          id: p.id,
                          latitude: p.latitude!,
                          longitude: p.longitude!,
                          label: p.name,
                          neobrutalist: true,
                        ),
                    ],
                    onPinTap: (pin) =>
                        _select(pins.firstWhere((p) => p.id == pin.id)),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PlaceSearchBar(
                        controller: _query,
                        hint: 'Search a $_noun',
                        onChanged: _onQueryChanged,
                        onClear: () {
                          _query.clear();
                          _onQueryChanged('');
                        },
                      ),
                      if (_showResults) ...[
                        const SizedBox(height: 8),
                        PlaceSearchResults(
                          results: _results,
                          noun: _noun,
                          typed: typed,
                          onSelect: _select,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          _SelectedLocationSheet(
            place: selected,
            noun: _noun,
            onConfirm: selected == null
                ? null
                : () => Navigator.of(context).pop(selected),
            onCancel: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// White sheet under the map: "Selected Location", the place card,
/// Confirm Location and Cancel.
class _SelectedLocationSheet extends StatelessWidget {
  final PlaceResult? place;
  final String noun;
  final VoidCallback? onConfirm;
  final VoidCallback onCancel;

  const _SelectedLocationSheet({
    required this.place,
    required this.noun,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottomInset),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(17)),
        border: Border(
          top: BorderSide(color: AppColors.secondaryDark, width: 2),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 45,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.secondaryDark,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Selected Location',
            style: AppTypography.h3.copyWith(
              color: AppColors.secondaryDark,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          place == null
              ? Text(
                  'Search for a $noun or tap a pin on the map.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.slate,
                  ),
                )
              : _PlaceCard(place: place!),
          const SizedBox(height: 18),
          AppButton(
            key: const ValueKey('confirm-destination'),
            text: 'Confirm Location',
            customHeight: 46,
            borderRadius: 14,
            isDisabled: onConfirm == null,
            onPressed: onConfirm,
          ),
          const SizedBox(height: 12),
          AppButton(
            text: 'Cancel',
            variant: AppButtonVariant.secondary,
            customHeight: 46,
            borderRadius: 14,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  final PlaceResult place;

  const _PlaceCard({required this.place});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.secondaryDark, width: 2),
        boxShadow: const [
          BoxShadow(
            color: AppColors.secondaryDark,
            offset: Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 66,
            height: 58,
            decoration: BoxDecoration(
              color: AppColors.secondaryDark,
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: const AppIcon(
              Iconsax.routing5,
              size: 24,
              color: AppColors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleMedium.copyWith(
                    color: AppColors.secondaryDark,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                if (place.address.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const AppIcon(
                        Iconsax.location5,
                        size: 13,
                        color: AppColors.primaryOrange,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          place.address,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(
                            color: AppColors.slate,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (place.rating != null) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const AppIcon(
                        Iconsax.star_15,
                        size: 13,
                        color: AppColors.semanticYellow,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${place.rating!.toStringAsFixed(1)} stars',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.slate,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
