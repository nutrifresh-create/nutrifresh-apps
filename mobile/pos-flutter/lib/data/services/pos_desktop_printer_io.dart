import 'dart:io';
import 'dart:typed_data';

import '../../domain/models/pos_models.dart';

/// Dukungan Direct Thermal RAW Print untuk PC Windows (WinSpool) & MacBook (CUPS `lp`).
bool get posIsDesktopPrinterSupported =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;

Future<List<PosBluetoothPrinter>> posListDesktopPrinters() async {
  if (Platform.isWindows) {
    final res = await Process.run('powershell', const [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      'Get-Printer | Select-Object -ExpandProperty Name',
    ]);
    if (res.exitCode != 0) return const [];
    return '${res.stdout}'
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((name) => PosBluetoothPrinter(name: name, address: 'DESKTOP::$name', majorClass: 1536))
        .toList();
  }
  if (Platform.isMacOS || Platform.isLinux) {
    final res = await Process.run('lpstat', const ['-a']);
    if (res.exitCode != 0) return const [];
    final out = <PosBluetoothPrinter>[];
    for (final line in '${res.stdout}'.split(RegExp(r'\r?\n'))) {
      final clean = line.trim();
      if (clean.isEmpty) continue;
      final name = clean.split(RegExp(r'\s+')).first.trim();
      if (name.isNotEmpty) {
        out.add(PosBluetoothPrinter(name: name, address: 'DESKTOP::$name', majorClass: 1536));
      }
    }
    return out;
  }
  return const [];
}

String _unwrapName(String rawAddress) =>
    rawAddress.startsWith('DESKTOP::') ? rawAddress.substring('DESKTOP::'.length) : rawAddress;

Future<void> posTestDesktopPrinter(String rawAddress) async {
  final target = _unwrapName(rawAddress).trim();
  if (target.isEmpty) throw Exception('Nama printer desktop kosong.');
  final list = await posListDesktopPrinters();
  final exists = list.any((p) => p.name.toLowerCase() == target.toLowerCase());
  if (!exists) {
    throw Exception('Printer "$target" tidak ditemukan di daftar printer sistem.');
  }
}

Future<void> posPrintDesktopRawBytes({
  required String printerName,
  required Uint8List bytes,
}) async {
  final target = _unwrapName(printerName).trim();
  if (target.isEmpty) throw Exception('Nama printer belum dipilih.');

  final tmp = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}nf_pos_raw_${DateTime.now().millisecondsSinceEpoch}.bin',
  );
  await tmp.writeAsBytes(bytes, flush: true);

  try {
    if (Platform.isMacOS || Platform.isLinux) {
      final res = await Process.run('lp', ['-d', target, '-o', 'raw', tmp.path]);
      if (res.exitCode != 0) {
        throw Exception('CUPS gagal mencetak ke "$target": ${res.stderr}'.trim());
      }
      return;
    }

    if (Platform.isWindows) {
      final safeName = target.replaceAll("'", "''");
      final safeFile = tmp.path.replaceAll("'", "''");
      final psScript = '''
\$code = @"
using System;
using System.IO;
using System.Runtime.InteropServices;
public class NfRawPrint {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public class DOCINFOA {
    [MarshalAs(UnmanagedType.LPWStr)] public string pDocName;
    [MarshalAs(UnmanagedType.LPWStr)] public string pOutputFile;
    [MarshalAs(UnmanagedType.LPWStr)] public string pDataType;
  }
  [DllImport("winspool.Drv", EntryPoint="OpenPrinterW", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool OpenPrinter(string src, out IntPtr hPrinter, IntPtr pd);
  [DllImport("winspool.Drv", EntryPoint="ClosePrinter", SetLastError=true)]
  public static extern bool ClosePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="StartDocPrinterW", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern int StartDocPrinter(IntPtr hPrinter, int level, [In] DOCINFOA di);
  [DllImport("winspool.Drv", EntryPoint="EndDocPrinter", SetLastError=true)]
  public static extern bool EndDocPrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="StartPagePrinter", SetLastError=true)]
  public static extern bool StartPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="EndPagePrinter", SetLastError=true)]
  public static extern bool EndPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="WritePrinter", SetLastError=true)]
  public static extern bool WritePrinter(IntPtr hPrinter, byte[] bytes, int count, out int written);
  public static void Send(string printer, string filePath) {
    byte[] data = File.ReadAllBytes(filePath);
    IntPtr h;
    if (!OpenPrinter(printer, out h, IntPtr.Zero)) throw new Exception("Printer tidak ditemukan / offline: " + printer);
    try {
      var di = new DOCINFOA { pDocName = "NutriFresh POS Struk", pDataType = "RAW" };
      if (StartDocPrinter(h, 1, di) <= 0) throw new Exception("StartDocPrinter gagal.");
      if (!StartPagePrinter(h)) throw new Exception("StartPagePrinter gagal.");
      int written;
      if (!WritePrinter(h, data, data.Length, out written)) throw new Exception("WritePrinter gagal.");
      EndPagePrinter(h);
      EndDocPrinter(h);
    } finally { ClosePrinter(h); }
  }
}
"@
Add-Type -TypeDefinition \$code -Language CSharp
[NfRawPrint]::Send('$safeName', '$safeFile')
''';
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        psScript,
      ]);
      if (res.exitCode != 0) {
        throw Exception('Gagal cetak RAW ke "$target": ${res.stderr}'.trim());
      }
      return;
    }
    throw Exception('Platform desktop tidak mendukung cetak RAW.');
  } finally {
    try {
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
  }
}
