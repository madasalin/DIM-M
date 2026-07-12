import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';

/// 데스크톱 AppSettings(dim_settings.json)에 대응.
class AppSettings {
  int baudRate;
  int dataBits;
  String parity; // N/E/O
  int stopBits; // 1,2 (1.5는 안드로이드 USB serial에서 잘 안 쓰여 정수로 단순화)
  String zeroCmd;
  String clearCmd;
  String deviceId;

  double scanDurationSec;
  double derivK;
  double recoveryK;

  Map<String, List<double>> tol;

  AppSettings({
    this.baudRate = 9600,
    this.dataBits = 8,
    this.parity = "N",
    this.stopBits = 1,
    this.zeroCmd = "MZERO",
    this.clearCmd = "MCLEAR",
    this.deviceId = "01",
    this.scanDurationSec = 2.0,
    this.derivK = 4.0,
    this.recoveryK = 2.0,
    Map<String, List<double>>? tol,
  }) : tol = tol ?? {for (final ch in chNames) ch: [0.0, 100.0]};

  Map<String, dynamic> toJson() => {
        "baudRate": baudRate,
        "dataBits": dataBits,
        "parity": parity,
        "stopBits": stopBits,
        "zeroCmd": zeroCmd,
        "clearCmd": clearCmd,
        "deviceId": deviceId,
        "scanDurationSec": scanDurationSec,
        "derivK": derivK,
        "recoveryK": recoveryK,
        "tol": tol.map((k, v) => MapEntry(k, v)),
      };

  static AppSettings fromJson(Map<String, dynamic> j) {
    final s = AppSettings();
    s.baudRate = j["baudRate"] ?? 9600;
    s.dataBits = j["dataBits"] ?? 8;
    s.parity = j["parity"] ?? "N";
    s.stopBits = j["stopBits"] ?? 1;
    s.zeroCmd = j["zeroCmd"] ?? "MZERO";
    s.clearCmd = j["clearCmd"] ?? "MCLEAR";
    s.deviceId = j["deviceId"] ?? "01";
    s.scanDurationSec = (j["scanDurationSec"] ?? 2.0).toDouble();
    s.derivK = (j["derivK"] ?? 4.0).toDouble();
    s.recoveryK = (j["recoveryK"] ?? 2.0).toDouble();
    if (j["tol"] != null) {
      final m = <String, List<double>>{};
      (j["tol"] as Map).forEach((k, v) {
        m[k as String] = (v as List).map((e) => (e as num).toDouble()).toList();
      });
      s.tol = m;
    }
    return s;
  }

  static const _key = "dim_settings_json";

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      return AppSettings();
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(toJson()));
  }
}
