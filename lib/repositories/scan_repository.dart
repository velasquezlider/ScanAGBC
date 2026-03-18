import '../models/scan_result.dart';
import '../models/user_credentials.dart';
import '../models/ventanilla_option.dart';

abstract class ScanRepository {
  Future<bool> authenticateUser(UserCredentials credentials);
  Future<void> ensureConnection();
  Future<void> saveScan(ScanResult result);
  Future<List<VentanillaOption>> getVentanillas();
}
