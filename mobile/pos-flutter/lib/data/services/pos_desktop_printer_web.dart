import 'dart:typed_data';

import '../../domain/models/pos_models.dart';

bool get posIsDesktopPrinterSupported => false;

Future<List<PosBluetoothPrinter>> posListDesktopPrinters() async => const [];

Future<void> posTestDesktopPrinter(String printerName) async {
  throw Exception('Printer desktop tidak tersedia di browser.');
}

Future<void> posPrintDesktopRawBytes({
  required String printerName,
  required Uint8List bytes,
}) async {
  throw Exception('Printer desktop tidak tersedia di browser.');
}
