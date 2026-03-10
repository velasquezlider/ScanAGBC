import 'package:flutter/material.dart';

import 'scan_confirm_shared_widgets.dart';

class ScanConfirmOcrSection extends StatelessWidget {
  const ScanConfirmOcrSection({super.key, required this.ocrRaw});

  final String ocrRaw;

  @override
  Widget build(BuildContext context) {
    return ScanConfirmSectionCard(
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text(
          'Ver OCR completo',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: Color(0xFF1B305F),
          ),
        ),
        iconColor: const Color(0xFF1B305F),
        collapsedIconColor: const Color(0xFF1B305F),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1CF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF1B305F)),
            ),
            child: SelectableText(
              ocrRaw,
              style: const TextStyle(color: Color(0xFF1B305F), height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
