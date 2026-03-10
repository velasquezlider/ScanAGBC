String displayNameFromEmail(String email) {
  final localPart = email.split('@').first.trim();
  if (localPart.isEmpty) return 'USUARIO';
  final cleaned = localPart.replaceAll(RegExp(r'[._-]+'), ' ');
  return cleaned.toUpperCase();
}
