import 'package:flutter/material.dart';

class SmartPlanTutorialStep {
  final GlobalKey target;
  final String title;
  final String description;

  const SmartPlanTutorialStep({
    required this.target,
    required this.title,
    required this.description,
  });
}

class _GuideHighlightPainter extends CustomPainter {
  final Rect target;

  const _GuideHighlightPainter(this.target);

  @override
  void paint(Canvas canvas, Size size) {
    final highlighted = target.inflate(6);

    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(
        RRect.fromRectAndRadius(highlighted, const Radius.circular(14)),
      );

    canvas.drawPath(path, Paint()..color = const Color(0xBB000000));

    canvas.drawRRect(
      RRect.fromRectAndRadius(highlighted, const Radius.circular(14)),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _GuideHighlightPainter oldDelegate) {
    return oldDelegate.target != target;
  }
}

Future<void> showSmartPlanTutorial(
  BuildContext context,
  List<SmartPlanTutorialStep> steps,
) async {
  if (steps.isEmpty) return;

  Future<void> reveal(int index) async {
    final targetContext = steps[index].target.currentContext;

    if (targetContext != null) {
      await Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 220),
        alignment: 0.3,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
  }

  await reveal(0);
  if (!context.mounted) return;

  var index = 0;

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Study Plan Tutorial',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (dialogContext, _, _) {
      return StatefulBuilder(
        builder: (dialogContext, updateGuide) {
          final screen = MediaQuery.sizeOf(dialogContext);
          final renderObject = steps[index].target.currentContext
              ?.findRenderObject();

          Rect target;

          if (renderObject is RenderBox && renderObject.hasSize) {
            final origin = renderObject.localToGlobal(Offset.zero);

            target = origin & renderObject.size;
          } else {
            target = Rect.fromLTWH(
              screen.width / 2 - 35,
              screen.height / 2,
              70,
              40,
            );
          }

          final showBelow = target.bottom + 230 < screen.height;

          final desiredTop = showBelow ? target.bottom + 23 : target.top - 220;

          final maximumTop = screen.height > 240 ? screen.height - 225.0 : 12.0;

          final cardTop = desiredTop.clamp(12.0, maximumTop).toDouble();

          Future<void> next() async {
            if (index == steps.length - 1) {
              Navigator.of(dialogContext).pop();
              return;
            }

            final nextIndex = index + 1;

            await reveal(nextIndex);

            if (dialogContext.mounted) {
              updateGuide(() => index = nextIndex);
            }
          }

          Future<void> previous() async {
            if (index == 0) return;

            final previousIndex = index - 1;

            await reveal(previousIndex);

            if (dialogContext.mounted) {
              updateGuide(() => index = previousIndex);
            }
          }

          return PopScope(
            canPop: false,
            child: Material(
              color: Colors.transparent,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _GuideHighlightPainter(target),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (screen.width / 2) - 13,
                    top: showBelow
                        ? target.bottom + 1
                        : (target.top - 30).clamp(0.0, screen.height),
                    child: Icon(
                      showBelow ? Icons.arrow_downward : Icons.arrow_upward,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    top: cardTop,
                    child: Card(
                      elevation: 8,
                      color: const Color(0xFFF5F6FD),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'GUIDE ${index + 1} OF ${steps.length}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF3157C7),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              steps[index].title,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              steps[index].description,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(),
                                  child: const Text('Skip'),
                                ),
                                const Spacer(),
                                if (index > 0)
                                  TextButton(
                                    onPressed: previous,
                                    child: const Text('Back'),
                                  ),
                                const SizedBox(width: 6),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF3157C7),
                                  ),
                                  onPressed: next,
                                  child: Text(
                                    index == steps.length - 1
                                        ? 'Got it!'
                                        : 'Next',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
