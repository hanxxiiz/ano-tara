import 'package:flutter/material.dart';
import '../../../../components/atoms/app_skeleton.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:iconsax/iconsax.dart';

import '../../../../components/atoms/app_button.dart';
import '../../../../components/atoms/app_icon.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../../trips/data/trip_repository.dart';
import '../../data/ai_itinerary_service.dart';
import '../../data/itinerary_entry.dart';
import '../../data/place_service.dart';
import '../widgets/itinerary_entry_widgets.dart';
import '../widgets/itinerary_widgets.dart';
import 'ai_itinerary_flow_screen.dart';
import 'entry_added_screen.dart';
import 'itinerary_empty_day_screen.dart';
import 'itinerary_entry_form_screen.dart';
import 'itinerary_location_screens.dart';

/// View Itinerary (07.11 – 07.14): day navigator, the day's entries (or the
/// empty state), Add to Itinerary, select mode with "Delete (N)", and the AI
/// button.
class ItineraryScreen extends StatefulWidget {
  final String? tripId;
  final String destination;

  /// Calendar dates for Day 1…N. Must not be empty.
  final List<DateTime> tripDays;
  final int initialDay;
  final AiItineraryService? aiService;
  final PlaceService? placeService;
  final TripRepository? repository;
  final bool canManage;

  const ItineraryScreen({
    super.key,
    this.tripId,
    required this.destination,
    required this.tripDays,
    this.initialDay = 1,
    this.aiService,
    this.placeService,
    this.repository,
    this.canManage = true,
  });

  @override
  State<ItineraryScreen> createState() => _ItineraryScreenState();
}

class _ItineraryScreenState extends State<ItineraryScreen> {
  late final TripRepository _repo =
      widget.repository ?? TripRepository.instance;
  late int _day = widget.initialDay.clamp(1, widget.tripDays.length);
  bool _selecting = false;
  bool _loadingItinerary = false;
  final Set<String> _selected = {};

  int get _dayCount => widget.tripDays.length;
  DateTime get _date => widget.tripDays[_day - 1];

  @override
  void initState() {
    super.initState();
    _loadItinerary();
  }

  Future<void> _loadItinerary() async {
    final tripId = widget.tripId;
    if (tripId == null || tripId.isEmpty) return;
    _loadingItinerary = true;
    try {
      final skipped = await _repo.loadItinerary(tripId, widget.tripDays);
      if (mounted && skipped > 0) {
        _showMessage(
          'Some saved entries are outside the trip days or have no scheduled time.',
        );
      }
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Could not load the saved itinerary. Check your connection and trip access.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingItinerary = false);
      } else {
        _loadingItinerary = false;
      }
    }
  }

  List<ItineraryItemModel> get _tripItems =>
      _repo.itineraryItemsForTrip(widget.tripId);

  void _showMessage(String text) {
    showAppToast(context, text);
  }

  void _goToDay(int day) => setState(() => _day = day);

  void _startSelecting() => setState(() {
    _selecting = true;
    _selected.clear();
  });

  void _stopSelecting() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  Future<void> _openAdd() async {
    if (_loadingItinerary) {
      _showMessage('Please wait for the itinerary to load.');
      return;
    }
    final result = await Navigator.of(context).push<EntryFormResult>(
      MaterialPageRoute(
        builder: (_) => ItineraryEntryFormScreen(
          tripId: widget.tripId,
          destination: widget.destination,
          dayNumber: _day,
          date: _date,
          placeService: widget.placeService,
          repository: _repo,
        ),
      ),
    );
    if (result == null || !mounted) return;

    final action = await Navigator.of(context).push<EntryAddedAction>(
      MaterialPageRoute(
        builder: (_) => EntryAddedScreen(item: result.item, date: _date),
      ),
    );
    if (action == EntryAddedAction.addAnother && mounted) _openAdd();
  }

  Future<void> _openEdit(ItineraryItemModel entry) async {
    if (_loadingItinerary) {
      _showMessage('Please wait for the itinerary to load.');
      return;
    }
    final result = await Navigator.of(context).push<EntryFormResult>(
      MaterialPageRoute(
        builder: (_) => ItineraryEntryFormScreen(
          tripId: widget.tripId,
          destination: widget.destination,
          dayNumber: entry.dayNumber,
          date: widget.tripDays[entry.dayNumber - 1],
          entry: entry,
          readOnly: !widget.canManage,
          placeService: widget.placeService,
          repository: _repo,
        ),
      ),
    );
    if (result == null || !mounted) return;
    _showMessage(result.deleted ? 'Entry deleted' : 'Changes saved');
  }

  Future<void> _generateWithAi() async {
    if (_loadingItinerary) {
      _showMessage('Please wait for the itinerary to load.');
      return;
    }
    final result = await startAiItineraryFlow(
      context: context,
      tripId: widget.tripId,
      destination: widget.destination,
      tripDays: widget.tripDays,
      selectedDay: _day,
      existingItems: _tripItems,
      service: widget.aiService,
    );
    if (result == null || !mounted) return;
    if (result.action == AiItineraryFlowAction.backToTrip) {
      Navigator.of(context).maybePop();
      return;
    }
    // Jump to the first day that got suggestions if this one got none.
    final days = result.savedItems.map((i) => i.dayNumber).toSet();
    if (days.isNotEmpty && !days.contains(_day)) {
      _goToDay((days.toList()..sort()).first.clamp(1, _dayCount));
    }
  }

  Future<void> _deleteSelected() async {
    if (_loadingItinerary) {
      _showMessage('Please wait for the itinerary to load.');
      return;
    }
    final count = _selected.length;
    if (count == 0) return;
    final confirmed = await showDeleteEntriesSheet(
      context: context,
      title: 'Delete Entries',
      message:
          '${count == 1 ? '1 entry' : '$count entries'} will be '
          'permanently removed from Day $_day. This can\'t be undone.',
    );
    if (!confirmed || !mounted) return;
    try {
      await _repo.deleteItineraryItems(_selected.toList());
      if (!mounted) return;
      _stopSelecting();
      _showMessage(count == 1 ? 'Deleted 1 entry' : 'Deleted $count entries');
    } catch (_) {
      if (!mounted) return;
      _stopSelecting();
      _showMessage(
        'Could not delete all selected entries. Some may have been removed.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<ItineraryItemModel>>(
      valueListenable: _repo.manualItineraryItemsNotifier,
      builder: (context, _, _) {
        final entries = entriesForDay(_tripItems, _day);
        // Drop selections for entries that no longer exist.
        _selected.removeWhere((id) => !entries.any((e) => e.id == id));
        final allSelected =
            entries.isNotEmpty && _selected.length == entries.length;

        return PopScope(
          canPop: !_selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selecting) _stopSelecting();
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            appBar: _selecting
                ? _selectionAppBar(entries, allSelected)
                : itineraryAppBar(context, 'View Itinerary'),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(13, 18, 13, 0),
                    child: ItineraryDayHeader(
                      dayNumber: _day,
                      dayCount: _dayCount,
                      date: _date,
                      muted: _selecting,
                      onPrevious: _day > 1 ? () => _goToDay(_day - 1) : null,
                      onNext: _day < _dayCount
                          ? () => _goToDay(_day + 1)
                          : null,
                    ),
                  ),
                  Expanded(
                    child: _loadingItinerary && entries.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.fromLTRB(15, 22, 13, 0),
                            child: AppSkeleton(
                              label: 'Loading itinerary',
                              child: Column(
                                spacing: 16,
                                children: [
                                  AppSkeletonListCard(),
                                  AppSkeletonListCard(),
                                  AppSkeletonListCard(),
                                ],
                              ),
                            ),
                          )
                        : entries.isEmpty && !_selecting
                        ? widget.canManage
                              ? ItineraryEmptyDayBody(
                                  dayNumber: _day,
                                  onGenerateWithAi: _generateWithAi,
                                  onAddManually: _openAdd,
                                )
                              : MemberItineraryEmptyDayBody(dayNumber: _day)
                        : RefreshIndicator(
                            color: AppColors.primaryNavy,
                            onRefresh: _loadItinerary,
                            child: _buildEntries(entries),
                          ),
                  ),
                  if (_selecting)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 15, 24),
                      child: AppButton(
                        key: const ValueKey('delete-selected'),
                        text: 'Delete (${_selected.length})',
                        variant: AppButtonVariant.primaryOrange,
                        customHeight: 50,
                        borderRadius: 16,
                        isDisabled: _selected.isEmpty,
                        iconLeading: const Icon(
                          Iconsax.trash,
                          size: 20,
                          color: AppColors.white,
                        ),
                        onPressed: _deleteSelected,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _selectionAppBar(
    List<ItineraryItemModel> entries,
    bool allSelected,
  ) {
    return AppBar(
      backgroundColor: AppColors.background,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      leading: IconButton(
        tooltip: 'Cancel selection',
        icon: const Icon(Icons.close_rounded, color: AppColors.primaryOrange),
        onPressed: _stopSelecting,
      ),
      title: Text(
        '${_selected.length} Selected',
        style: AppTypography.h3.copyWith(color: AppColors.primaryOrange),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Center(
            child: AppButton(
              text: allSelected ? 'Deselect All' : 'Select All',
              variant: AppButtonVariant.secondary,
              size: AppButtonSize.small,
              isFullWidth: false,
              width: 112,
              customHeight: 36,
              borderRadius: 10,
              onPressed: entries.isEmpty
                  ? null
                  : () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(entries.map((e) => e.id));
                      }
                    }),
            ),
          ),
        ),
      ],
      shape: const Border(
        bottom: BorderSide(
          color: AppTypography.topBarDividerColor,
          width: AppTypography.topBarDividerThickness,
        ),
      ),
    );
  }

  Widget _buildEntries(List<ItineraryItemModel> entries) {
    final headingColor = _selecting
        ? AppColors.shayne
        : AppColors.secondaryDark;
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(15, 22, 13, 120),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "Today's Plans",
                    style: AppTypography.h1.copyWith(
                      color: headingColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 28,
                    ),
                  ),
                ),
                if (widget.canManage && !_selecting && entries.isNotEmpty)
                  ItinerarySelectChip(onTap: _startSelecting),
              ],
            ),
            const SizedBox(height: 16),
            for (final entry in entries) ...[
              _entryCard(entry),
              const SizedBox(height: 24),
            ],
            if (widget.canManage && !_selecting)
              AddToItineraryTile(onTap: _openAdd),
          ],
        ),
        if (widget.canManage && !_selecting)
          Positioned(
            right: 13,
            bottom: 24,
            child: ItineraryAiFab(onPressed: _generateWithAi),
          ),
      ],
    );
  }

  Widget _entryCard(ItineraryItemModel entry) {
    final selected = _selected.contains(entry.id);
    return ItineraryEntryCard(
      key: ValueKey('entry-${entry.id}'),
      category: entry.category,
      title: entry.title,
      location: entry.location,
      timeRange: entry.timeRange,
      background: _selecting && selected
          ? AppColors.secondaryLight
          : AppColors.white,
      semanticLabel: _selecting
          ? '${selected ? 'Deselect' : 'Select'} ${entry.title}'
          : '${widget.canManage ? 'Edit' : 'View'} ${entry.title}',
      onTap: _selecting ? () => _toggle(entry.id) : () => _openEdit(entry),
      trailing: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: _selecting
              ? (selected
                    ? const AppIcon(
                        Iconsax.tick_square5,
                        size: 24,
                        color: AppColors.secondaryDark,
                      )
                    : const Icon(
                        Iconsax.stop,
                        size: 24,
                        color: AppColors.secondaryDark,
                      ))
              : const Icon(
                  Iconsax.arrow_right_3,
                  size: 20,
                  color: AppColors.secondaryDark,
                ),
        ),
      ),
    );
  }
}
