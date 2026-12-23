import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../l10n/app_strings.dart';

enum AppNoticeType { error, success, info }

class AppNotice {
  static OverlayEntry? _entry;
  static Timer? _timer;
  static int _noticeId = 0;
  static final RouteObserver<ModalRoute<void>> routeObserver =
      RouteObserver<ModalRoute<void>>();

  static void hide() {
    _noticeId++;
    _timer?.cancel();
    _timer = null;
    final OverlayEntry? entry = _entry;
    _entry = null;
    entry?.remove();
    entry?.dispose();
  }

  static void _onBannerDisposed(int id) {
    if (id == _noticeId) hide();
  }

  static void show(
    BuildContext context,
    String message, {
    AppNoticeType? type,
    Duration duration = const Duration(seconds: 5),
  }) {
    final lower = message.toLowerCase();
    final resolvedType = type ?? (() {
      if (lower.contains('success') ||
          lower.contains('saved') ||
          lower.contains('submitted') ||
          lower.contains('updated') ||
          lower.contains('copied') ||
          lower.contains('sent') ||
          lower.contains('verified')) {
        return AppNoticeType.success;
      }
      if (lower.contains('fail') ||
          lower.contains('error') ||
          lower.contains('could not') ||
          lower.contains('unable') ||
          lower.contains('please') ||
          lower.contains('invalid') ||
          lower.contains('required') ||
          lower.contains('denied') ||
          lower.contains('no internet') ||
          lower.contains('already')) {
        return AppNoticeType.error;
      }
      return AppNoticeType.info;
    })();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    hide();

    final Color accent = switch (resolvedType) {
      AppNoticeType.error => AppColors.limeAccent,
      AppNoticeType.success => AppColors.limeAccent,
      AppNoticeType.info => const Color(0xFF7CC7FF),
    };
    final Color bg = switch (resolvedType) {
      AppNoticeType.error => const Color(0xFF1A1A1A),
      AppNoticeType.success => const Color(0xFF1A1A1A),
      AppNoticeType.info => const Color(0xFF1A1A1A),
    };
    final IconData icon = switch (resolvedType) {
      AppNoticeType.error => Icons.error_rounded,
      AppNoticeType.success => Icons.check_circle_rounded,
      AppNoticeType.info => Icons.info_rounded,
    };
    final String title = switch (resolvedType) {
      AppNoticeType.error => AppStrings.trOf(context, 'Error'),
      AppNoticeType.success => AppStrings.trOf(context, 'Success'),
      AppNoticeType.info => AppStrings.trOf(context, 'Notice'),
    };

    final int id = ++_noticeId;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _AppNoticeBanner(
        id: id,
        message: message,
        title: title,
        accent: accent,
        bg: bg,
        icon: icon,
        onClose: hide,
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    _timer = Timer(duration, () {
      if (id == _noticeId) hide();
    });
  }
}

class _AppNoticeBanner extends StatefulWidget {
  const _AppNoticeBanner({
    required this.id,
    required this.message,
    required this.title,
    required this.accent,
    required this.bg,
    required this.icon,
    required this.onClose,
  });

  final int id;
  final String message;
  final String title;
  final Color accent;
  final Color bg;
  final IconData icon;
  final VoidCallback onClose;

  @override
  State<_AppNoticeBanner> createState() => _AppNoticeBannerState();
}

class _AppNoticeBannerState extends State<_AppNoticeBanner>
    with SingleTickerProviderStateMixin
    implements RouteAware {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, -0.35),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  late final Animation<double> _fade =
      CurvedAnimation(parent: _controller, curve: Curves.easeOut);

  ModalRoute<void>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void> && route != _route) {
      if (_route != null) AppNotice.routeObserver.unsubscribe(this);
      _route = route;
      AppNotice.routeObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    if (_route != null) AppNotice.routeObserver.unsubscribe(this);
    _controller.dispose();
    AppNotice._onBannerDisposed(widget.id);
    super.dispose();
  }

  void _close() async {
    try {
      await _controller.reverse();
    } catch (_) {}
    widget.onClose();
  }

  @override
  void didPushNext() => widget.onClose();
  @override
  void didPopNext() {}
  @override
  void didPop() => widget.onClose();
  @override
  void didPush() {}

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top + 10;
    return Positioned(
      top: top,
      left: 14,
      right: 14,
      child: SafeArea(
        bottom: false,
        child: SlideTransition(
          position: _slide,
          child: FadeTransition(
            opacity: _fade,
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                decoration: BoxDecoration(
                  color: widget.bg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: widget.accent.withValues(alpha: 0.45)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: widget.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(widget.icon, color: widget.accent, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: widget.accent,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.message,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: _close,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded, size: 18, color: widget.accent.withValues(alpha: 0.8)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
