class AppStrings {
  const AppStrings._();

  static const String labelBarcode = 'Codigo de barras';
  static const String labelNombre = 'Nombre';
  static const String labelTelefono = 'Telefono';
  static const String labelCiudad = 'Ciudad';
  static const String labelTipo = 'Tipo';
  static const String labelAduana = 'Aduana';
  static const String labelVentanilla = 'Ventanilla';
  static const String labelZona = 'Zona';
  static const String labelPesoManual = 'Peso (manual)';

  static const String hintSelectVentanilla = 'SELECCIONA VENTANILLA';

  static const String errorSelectVentanilla = 'Selecciona una ventanilla.';
  static const String errorBarcodeRequired =
      'El codigo de barras es obligatorio.';
  static const String errorBarcodeInvalid = 'Codigo de barra incorrecto.';
  static const String errorNombreRequired = 'El nombre es obligatorio.';
  static const String errorZonaRequired = 'La zona es obligatoria.';
  static const String errorPesoRequired = 'El peso es obligatorio.';
  static const String errorPesoNumeric = 'El peso debe ser numerico.';
}
