// Anzeigegröße (ab 0.4.0): verkleinert/vergrößert die ganze Oberfläche, z. B. 90 %,
// damit auf Tablets alle Knöpfe sichtbar bleiben. Einstellung: Einstellungen › Darstellung.

import 'package:flutter/material.dart';

class AppZoom extends StatelessWidget {
  final double zoom;
  final Widget child;
  const AppZoom({super.key, required this.zoom, required this.child});

  @override
  Widget build(BuildContext context) {
    if ((zoom - 1).abs() < 0.001) return child;
    final mq = MediaQuery.of(context);
    final size = mq.size / zoom;
    return MediaQuery(
      data: mq.copyWith(
        size: size,
        padding: mq.padding / zoom,
        viewPadding: mq.viewPadding / zoom,
        viewInsets: mq.viewInsets / zoom,
        systemGestureInsets: mq.systemGestureInsets / zoom,
        devicePixelRatio: mq.devicePixelRatio * zoom,
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: size.width,
          maxWidth: size.width,
          minHeight: size.height,
          maxHeight: size.height,
          child: Transform.scale(scale: zoom, alignment: Alignment.topLeft, child: child),
        ),
      ),
    );
  }
}
