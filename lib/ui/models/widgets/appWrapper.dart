import 'dart:io';

import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/ui/models/providers/appProvider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

class AppWrapper extends StatelessWidget {
  final Widget firstPage;
  const AppWrapper({super.key, required this.firstPage});

  static final navKey = GlobalKey<NavigatorState>();

  static final _isDesktop =
      defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux;

  static const Set<String> _knownTilers = {'i3', 'sway', 'hyprland', 'bspwm', 'awesome', 'qtile', 'xmonad'};

  bool isLinuxTilingWM() {
    if (!Platform.isLinux) return false;

    final env = Platform.environment;
    if (env.containsKey('SWAYSOCK') || env.containsKey('HYPRLAND_INSTANCE_SIGNATURE')) return true;

    final currentDesktop = (env['XDG_CURRENT_DESKTOP'] ?? '').toLowerCase();
    final desktopSession = (env['DESKTOP_SESSION'] ?? '').toLowerCase();

    for (final wm in _knownTilers) {
      if (currentDesktop.contains(wm) || desktopSession.contains(wm)) return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: (_isDesktop &&
              !Provider.of<AppProvider>(context).isFullScreen &&
              !Provider.of<AppProvider>(context).showTitleBar &&
              !isLinuxTilingWM())
          ? PreferredSize(
              preferredSize: const Size(double.maxFinite, 33),
              child: Container(
                color: Provider.of<AppProvider>(context).titleBarColor ?? appTheme.backgroundColor.withAlpha(150),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: DragToMoveArea(child: Container()),
                    ),
                    Row(
                      children: [
                        WindowButton(
                          onClick: () => windowManager.minimize(),
                          icon: WindowIcon.minimize,
                        ),
                        WindowButton(
                          onClick: () async {
                            await windowManager.isMaximized() ? windowManager.unmaximize() : windowManager.maximize();
                          },
                          icon: WindowIcon.maximize,
                        ),
                        WindowButton(
                          onClick: () => windowManager.close(),
                          hoverColor: const Color(0xffE81123),
                          iconColorOnHover: Colors.white,
                          icon: WindowIcon.close,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: StatefulBuilder(builder: (context, setState) {
        return Listener(
          onPointerDown: (event) {
            if (event.buttons == kBackMouseButton) {
              Navigator.of(navKey.currentState!.context).maybePop();
              setState(() {});
            }
          },
          child: Navigator(
            key: navKey,
            onGenerateRoute: (settings) {
              Widget page = firstPage;
              return MaterialPageRoute(builder: (context) => page);
            },
          ),
        );
      }),
    );
  }
}

enum WindowIcon { minimize, maximize, close }

class _WindowIconPainter extends CustomPainter {
  final WindowIcon icon;
  final Color color;

  const _WindowIconPainter(this.icon, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = icon == WindowIcon.maximize ? 1.25 : 1
      ..strokeCap = StrokeCap.round;

    canvas.save();
    canvas.scale(size.width / 16, size.height / 16);
    switch (icon) {
      case WindowIcon.minimize:
        canvas.drawLine(const Offset(3.5, 8), const Offset(12.5, 8), stroke);
      case WindowIcon.maximize:
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(3.5, 3.5, 9, 9), const Radius.circular(1.25)),
          stroke,
        );
      case WindowIcon.close:
        canvas.drawLine(const Offset(3, 3), const Offset(13, 13), stroke);
        canvas.drawLine(const Offset(13, 3), const Offset(3, 13), stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WindowIconPainter oldDelegate) => icon != oldDelegate.icon || color != oldDelegate.color;
}

class WindowButton extends StatefulWidget {
  final void Function() onClick;
  final WindowIcon icon;
  final Color hoverColor;
  final Color? iconColorOnHover;
  final double? size;
  const WindowButton({
    super.key,
    required this.onClick,
    this.hoverColor = const Color.fromARGB(122, 56, 56, 56),
    this.iconColorOnHover,
    required this.icon,
    this.size,
  });

  @override
  State<WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<WindowButton> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (event) {
        hovered = true;
        setState(() {});
      },
      onExit: (event) {
        hovered = false;
        setState(() {});
      },
      child: GestureDetector(
        onTap: widget.onClick,
        child: Container(
          width: 45,
          height: 33,
          alignment: Alignment.center,
          color: hovered ? widget.hoverColor : Colors.transparent,
          child: CustomPaint(
            size: Size.square(widget.size ?? 16),
            painter: _WindowIconPainter(
              widget.icon,
              hovered ? (widget.iconColorOnHover ?? appTheme.textMainColor) : appTheme.textMainColor,
            ),
          ),
        ),
      ),
    );
  }
}
