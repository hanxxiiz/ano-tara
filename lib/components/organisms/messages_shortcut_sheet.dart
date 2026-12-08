import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_typography.dart';
import '../../features/group_chat/presentation/state/group_messages_store.dart';
import '../../features/group_chat/models/group_chat_models.dart';
import '../../features/group_chat/presentation/screens/group_chat_screen.dart';
import '../molecules/message_thread_tile.dart';

class MessagesShortcutPanel extends StatefulWidget {
  const MessagesShortcutPanel({
    super.key,
    required this.onClose,
    required this.isExpanded,
    required this.onToggleExpanded,
    required this.navigator,
  });

  final VoidCallback onClose;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;
  final NavigatorState navigator;

  @override
  State<MessagesShortcutPanel> createState() => _MessagesShortcutPanelState();
}

class _MessagesShortcutPanelState extends State<MessagesShortcutPanel> {
  final GroupMessagesStore _store = GroupMessagesStore.instance;
  final TextEditingController _searchController = TextEditingController();

  String _query = '';
  bool _isLoading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _store.watchThreads();
      _loadThreads();
    });
  }

  Future<void> _loadThreads() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      await Future.wait<void>([
        _store.loadThreads(),
        Future<void>.delayed(const Duration(milliseconds: 350)),
      ]);
    } catch (_) {
      _loadFailed = true;
    }
    if (!mounted) return;
    setState(() => _isLoading = false);
  }

  void _onStoreChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  List<GroupMessageThread> get _filteredThreads {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _store.threads;
    return _store.threads.where((thread) {
      return thread.groupName.toLowerCase().contains(q) ||
          thread.previewText.toLowerCase().contains(q);
    }).toList();
  }

  void _openThread(GroupMessageThread thread) {
    _store.markAsRead(thread.id);
    widget.onClose();
    widget.navigator.push(
      MaterialPageRoute(builder: (_) => GroupChatScreen(threadId: thread.id)),
    );
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final threads = _filteredThreads;
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.secondaryDark, width: 2.0),
          boxShadow: const [
            BoxShadow(
              color: AppColors.secondaryDark,
              offset: Offset(0, 4),
              blurRadius: 0,
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
        child: CustomScrollView(
          primary: false,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  // Header: "Messages" + Expand + Close
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Messages',
                          style: AppTypography.h2.copyWith(
                            color: AppColors.secondaryDark,
                            fontWeight: FontWeight.w800,
                            fontSize: 23,
                          ),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        child: IconButton(
                          tooltip: widget.isExpanded
                              ? 'Collapse Messages panel'
                              : 'Expand Messages panel',
                          onPressed: widget.onToggleExpanded,
                          icon: Icon(
                            widget.isExpanded
                                ? Icons.close_fullscreen_rounded
                                : Icons.open_in_full_rounded,
                            color: AppColors.secondaryDark,
                            size: 20,
                          ),
                          splashRadius: 20,
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        child: IconButton(
                          tooltip: 'Close',
                          onPressed: widget.onClose,
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppColors.secondaryDark,
                            size: 24,
                          ),
                          splashRadius: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Search bar
                  GroupMessagesSearchBar(
                    controller: _searchController,
                    hintText: 'Search group',
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
            if (_isLoading)
              SliverList.separated(
                itemCount: 4,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, _) => const MessageThreadTileSkeleton(),
              )
            else if (_loadFailed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Could not load group messages.',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodySmall,
                      ),
                      TextButton(
                        onPressed: _loadThreads,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              )
            else if (threads.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Iconsax.search_normal,
                        size: 32,
                        color: AppColors.shayne,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _query.trim().isNotEmpty
                            ? 'No groups found'
                            : 'No messages yet',
                        style: AppTypography.titleLarge.copyWith(
                          color: AppColors.secondaryDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _query.trim().isNotEmpty
                            ? 'Try a different group name.'
                            : 'Your group chats will appear here.',
                        style: AppTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverList.separated(
                itemCount: threads.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final thread = threads[index];
                  return MessageThreadTile(
                    thread: thread,
                    onTap: () => _openThread(thread),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
