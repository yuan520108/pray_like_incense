import 'package:flutter/material.dart';

import '../core/app_theme.dart';

Future<void> showAppDetailDialog(
  BuildContext context, {
  required String title,
  required Widget content,
  double maxWidth = 560,
  double maxHeight = 520,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final screen = MediaQuery.sizeOf(dialogContext);
      final dialogWidth = screen.width < maxWidth + 32
          ? screen.width - 32
          : maxWidth;
      final dialogHeight = (screen.height * 0.72).clamp(280.0, maxHeight);

      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Material(
            color: appCream,
            elevation: 18,
            shadowColor: Colors.black54,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: dialogWidth,
              height: dialogHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 68,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    alignment: Alignment.center,
                    color: appBackground,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
                      child: DefaultTextStyle(
                        style: const TextStyle(
                          color: Color(0xFF343434),
                          fontSize: 16,
                          height: 1.55,
                        ),
                        child: content,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        style: FilledButton.styleFrom(
                          backgroundColor: appGold,
                          foregroundColor: appIconBrown,
                          minimumSize: const Size(96, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                        child: const Text(
                          'Close',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
