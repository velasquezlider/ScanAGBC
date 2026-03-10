import 'package:flutter/material.dart';

import '../../../../models/ventanilla_option.dart';
import 'scan_confirm_shared_widgets.dart';

class ScanConfirmFieldsSection extends StatelessWidget {
  const ScanConfirmFieldsSection({
    super.key,
    required this.barcodeController,
    required this.nombreController,
    required this.telefonoController,
    required this.zonaController,
    required this.observacionesController,
    required this.pesoController,
    required this.barcodeFocusNode,
    required this.nombreFocusNode,
    required this.telefonoFocusNode,
    required this.zonaFocusNode,
    required this.observacionesFocusNode,
    required this.pesoFocusNode,
    required this.clasificacion,
    required this.selectedCiudad,
    required this.selectedTipoDocumento,
    required this.isAduana,
    required this.loadingVentanillas,
    required this.ventanillas,
    required this.selectedVentanillaId,
    required this.departamentos,
    required this.tipoDocumentoOpciones,
    required this.onCiudadChanged,
    required this.onTipoDocumentoChanged,
    required this.onAduanaChanged,
    required this.onVentanillaChanged,
    this.barcodeFieldKey,
    this.nombreFieldKey,
    this.telefonoFieldKey,
    this.zonaFieldKey,
    this.observacionesFieldKey,
    this.pesoFieldKey,
  });

  final TextEditingController barcodeController;
  final TextEditingController nombreController;
  final TextEditingController telefonoController;
  final TextEditingController zonaController;
  final TextEditingController observacionesController;
  final TextEditingController pesoController;
  final FocusNode barcodeFocusNode;
  final FocusNode nombreFocusNode;
  final FocusNode telefonoFocusNode;
  final FocusNode zonaFocusNode;
  final FocusNode observacionesFocusNode;
  final FocusNode pesoFocusNode;
  final String clasificacion;
  final String selectedCiudad;
  final String selectedTipoDocumento;
  final bool isAduana;
  final bool loadingVentanillas;
  final List<VentanillaOption> ventanillas;
  final int? selectedVentanillaId;
  final List<String> departamentos;
  final List<String> tipoDocumentoOpciones;
  final ValueChanged<String> onCiudadChanged;
  final ValueChanged<String> onTipoDocumentoChanged;
  final ValueChanged<bool> onAduanaChanged;
  final ValueChanged<int> onVentanillaChanged;
  final Key? barcodeFieldKey;
  final Key? nombreFieldKey;
  final Key? telefonoFieldKey;
  final Key? zonaFieldKey;
  final Key? observacionesFieldKey;
  final Key? pesoFieldKey;

  @override
  Widget build(BuildContext context) {
    return ScanConfirmSectionCard(
      child: Column(
        children: [
          ScanConfirmInfoField(
            key: barcodeFieldKey,
            label: 'Codigo de barras',
            icon: Icons.qr_code_2_rounded,
            controller: barcodeController,
            focusNode: barcodeFocusNode,
            textInputAction: TextInputAction.next,
            onEditingComplete: () {
              nombreFocusNode.requestFocus();
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmInfoField(
            key: nombreFieldKey,
            label: 'Nombre',
            icon: Icons.badge_outlined,
            controller: nombreController,
            focusNode: nombreFocusNode,
            textInputAction: TextInputAction.next,
            onEditingComplete: () {
              telefonoFocusNode.requestFocus();
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmInfoField(
            key: telefonoFieldKey,
            label: 'Telefono',
            icon: Icons.phone_outlined,
            controller: telefonoController,
            focusNode: telefonoFocusNode,
            keyboardType: TextInputType.phone,
            forceUppercase: false,
            textInputAction: TextInputAction.next,
            onEditingComplete: () {
              zonaFocusNode.requestFocus();
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmCityDropdownField(
            value: selectedCiudad,
            options: departamentos,
            onChanged: (value) {
              if (value == null) return;
              onCiudadChanged(value);
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmStringDropdownField(
            label: 'Tipo',
            icon: Icons.category_outlined,
            value: selectedTipoDocumento,
            options: tipoDocumentoOpciones,
            onChanged: (value) {
              if (value == null) return;
              onTipoDocumentoChanged(value);
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmBooleanDropdownField(
            label: 'Aduana',
            icon: Icons.gavel_outlined,
            value: isAduana,
            onChanged: (value) {
              if (value == null) return;
              onAduanaChanged(value);
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmVentanillaDropdownField(
            loading: loadingVentanillas,
            options: ventanillas,
            value: selectedVentanillaId,
            onChanged: (value) {
              if (value == null) return;
              onVentanillaChanged(value);
            },
          ),
          const SizedBox(height: 10),
          ScanConfirmInfoField(
            key: zonaFieldKey,
            label: 'Zona',
            icon: Icons.map_outlined,
            controller: zonaController,
            focusNode: zonaFocusNode,
            textInputAction: TextInputAction.next,
            onEditingComplete: () {
              if (clasificacion == 'ORDINARIO') {
                observacionesFocusNode.requestFocus();
              } else {
                pesoFocusNode.requestFocus();
              }
            },
          ),
          if (clasificacion == 'ORDINARIO') ...[
            const SizedBox(height: 10),
            ScanConfirmInfoField(
              key: observacionesFieldKey,
              label: 'Observaciones',
              icon: Icons.note_alt_outlined,
              controller: observacionesController,
              focusNode: observacionesFocusNode,
              textInputAction: TextInputAction.next,
              onEditingComplete: () {
                pesoFocusNode.requestFocus();
              },
            ),
          ],
          const SizedBox(height: 10),
          ScanConfirmInfoField(
            key: pesoFieldKey,
            label: 'Peso (manual)',
            icon: Icons.monitor_weight_outlined,
            controller: pesoController,
            focusNode: pesoFocusNode,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            forceUppercase: false,
            textInputAction: TextInputAction.done,
            onEditingComplete: () => FocusScope.of(context).unfocus(),
          ),
        ],
      ),
    );
  }
}
