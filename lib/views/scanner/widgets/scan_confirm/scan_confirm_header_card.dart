import 'package:flutter/material.dart';

import 'scan_confirm_shared_widgets.dart';

class ScanConfirmHeaderCard extends StatelessWidget {
  const ScanConfirmHeaderCard({
    super.key,
    required this.tipoDocumento,
    required this.clasificacion,
  });

  final String tipoDocumento;
  final String clasificacion;

  @override
  Widget build(BuildContext context) {
    return ScanConfirmSectionCard(
      child: Row(
        children: [
          const CircleAvatar(
            radius: 18,
            backgroundColor: Color(0xFFF5BD28),
            child: Icon(Icons.fact_check_outlined, color: Color(0xFF1B305F)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Revisa y corrige los datos',
                  style: TextStyle(
                    color: Color(0xFF1B305F),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tipo: $tipoDocumento',
                  style: TextStyle(
                    color: const Color(0xFF1B305F).withAlpha(230),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'CLASIFICACION: $clasificacion',
                  style: TextStyle(
                    color: const Color(0xFF1B305F).withAlpha(230),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
