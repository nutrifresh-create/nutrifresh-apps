import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../data/services/staff_storage_service.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';

/// Modal Bacaan Dzikir Pagi (20) & Petang (18) Interaktif Rumaysho.com
/// dengan huruf Arab Amiri RTL, Latin, Arti & Faedah, A-/A+, tasbih +1/+10 haptic, & Auto-Ceklis Absen!
class DzikirReaderSheet extends StatefulWidget {
  const DzikirReaderSheet({
    super.key,
    required this.vm,
    required this.initialPeriod,
  });

  final StaffViewModel vm;
  final String initialPeriod; // 'pagi' | 'petang'

  static Future<void> show(
    BuildContext context, {
    required StaffViewModel vm,
    String initialPeriod = 'pagi',
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => DzikirReaderSheet(vm: vm, initialPeriod: initialPeriod),
    );
  }

  @override
  State<DzikirReaderSheet> createState() => _DzikirReaderSheetState();
}

class _DzikirReaderSheetState extends State<DzikirReaderSheet> {
  final _storage = StaffStorageService();
  late String _period = widget.initialPeriod;
  bool _showLatin = true;
  bool _showArti = true;
  double _fontSize = 24.0;
  Map<String, int> _progress = {};
  bool _marking = false;

  List<DzikirItem> get _items => _period == 'pagi'
      ? widget.vm.dzikirPagiItems
      : widget.vm.dzikirPetangItems;

  int get _completedCount => _items
      .where((it) => (_progress[it.id] ?? 0) >= it.count)
      .length;

  @override
  void initState() {
    super.initState();
    _loadPrefsAndProgress();
  }

  Future<void> _loadPrefsAndProgress() async {
    final prefs = await _storage.readDzikirReaderPrefs();
    final prog = await _storage.readDzikirProgress(todayWibYmd(), _period);
    if (!mounted) return;
    setState(() {
      _showLatin = prefs['showLatin'] != false;
      _showArti = prefs['showArti'] != false;
      _fontSize = ((prefs['fontSize'] as num?)?.toDouble() ?? 24.0).clamp(18.0, 34.0);
      _progress = prog;
    });
  }

  Future<void> _switchPeriod(String next) async {
    if (_period == next) return;
    NfMotion.tap();
    final prog = await _storage.readDzikirProgress(todayWibYmd(), next);
    if (!mounted) return;
    setState(() {
      _period = next;
      _progress = prog;
    });
  }

  void _savePrefs() {
    _storage.saveDzikirReaderPrefs({
      'showLatin': _showLatin,
      'showArti': _showArti,
      'fontSize': _fontSize,
    });
  }

  void _increment(DzikirItem item, int delta) {
    NfMotion.tap();
    final cur = _progress[item.id] ?? 0;
    final next = (cur + delta).clamp(0, item.count);
    setState(() => _progress[item.id] = next);
    _storage.saveDzikirProgress(todayWibYmd(), _period, _progress);
  }

  void _toggleDone(DzikirItem item) {
    NfMotion.tap();
    final cur = _progress[item.id] ?? 0;
    setState(() => _progress[item.id] = cur >= item.count ? 0 : item.count);
    _storage.saveDzikirProgress(todayWibYmd(), _period, _progress);
  }

  void _resetAll() {
    NfMotion.tap();
    setState(() => _progress = {});
    _storage.saveDzikirProgress(todayWibYmd(), _period, _progress);
  }

  Future<void> _finishAndMark() async {
    if (_marking) return;
    NfMotion.tap();
    setState(() => _marking = true);
    try {
      await widget.vm.toggleDzikirToday(_period, forceValue: true);
      if (mounted) {
        Navigator.of(context).pop();
        NfToast.show(
          context,
          _period == 'pagi'
              ? 'Alhamdulillah, Dzikir Pagi tercatat!'
              : 'Alhamdulillah, Dzikir Petang tercatat!',
        );
      }
    } catch (e) {
      if (mounted) {
        NfToast.show(context, 'Gagal mencatat dzikir: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _period == 'pagi'
        ? const Color(0xFFD97706)
        : const Color(0xFF4F46E5);
    final total = _items.length;
    final ratio = total == 0 ? 0.0 : (_completedCount / total).clamp(0.0, 1.0);

    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (ctx, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? NfColors.surfaceDark : NfColors.surfaceLight,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Bacaan Dzikir Pagi & Petang',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                'Sesuai Sunnah (Rumaysho.com) • $_completedCount / $total Selesai',
                                style: TextStyle(
                                  fontSize: 11.2,
                                  color: isDark
                                      ? NfColors.mutedDark
                                      : NfColors.mutedLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Period segmented switcher
                    Row(
                      children: [
                        Expanded(
                          child: _PeriodBtn(
                            label: '☀️ Dzikir Pagi (${widget.vm.dzikirPagiItems.length})',
                            selected: _period == 'pagi',
                            color: const Color(0xFFD97706),
                            onTap: () => _switchPeriod('pagi'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _PeriodBtn(
                            label: '🌆 Dzikir Petang (${widget.vm.dzikirPetangItems.length})',
                            selected: _period == 'petang',
                            color: const Color(0xFF4F46E5),
                            onTap: () => _switchPeriod('petang'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        backgroundColor: accent.withValues(alpha: 0.14),
                        valueColor: AlwaysStoppedAnimation(accent),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Toolbar: Latin, Arti, A-, A+, Reset
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          StaffPillChip(
                            label: 'Latin',
                            selected: _showLatin,
                            color: accent,
                            compact: true,
                            icon: _showLatin ? Icons.check_rounded : null,
                            onTap: () {
                              setState(() => _showLatin = !_showLatin);
                              _savePrefs();
                            },
                          ),
                          const SizedBox(width: 6),
                          StaffPillChip(
                            label: 'Arti & Faedah',
                            selected: _showArti,
                            color: accent,
                            compact: true,
                            icon: _showArti ? Icons.check_rounded : null,
                            onTap: () {
                              setState(() => _showArti = !_showArti);
                              _savePrefs();
                            },
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () {
                              setState(() => _fontSize = (_fontSize - 2).clamp(18.0, 34.0));
                              _savePrefs();
                            },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(38, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: const Text('A-', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 4),
                          OutlinedButton(
                            onPressed: () {
                              setState(() => _fontSize = (_fontSize + 2).clamp(18.0, 34.0));
                              _savePrefs();
                            },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(38, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: const Text('A+', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 6),
                          TextButton.icon(
                            onPressed: _resetAll,
                            icon: const Icon(Icons.refresh_rounded, size: 15),
                            label: const Text('Reset', style: TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final it = _items[i];
                    final cur = _progress[it.id] ?? 0;
                    final done = cur >= it.count;
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? NfColors.cardDark : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: done
                              ? accent.withValues(alpha: 0.65)
                              : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
                          width: done ? 1.6 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: done ? accent : accent.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  done ? '✓' : '${i + 1}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                    color: done ? Colors.white : accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  it.title,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '$cur / ${it.count}x',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (it.note.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              it.note,
                              style: TextStyle(
                                fontSize: 11,
                                fontStyle: FontStyle.italic,
                                color: accent,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Directionality(
                            textDirection: TextDirection.rtl,
                            child: Text(
                              it.arabic,
                              textAlign: TextAlign.right,
                              style: GoogleFonts.amiri(
                                fontSize: _fontSize,
                                height: 1.9,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_showLatin && it.latin.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              it.latin,
                              style: TextStyle(
                                fontSize: 12.2,
                                fontStyle: FontStyle.italic,
                                height: 1.45,
                                color: isDark
                                    ? const Color(0xFF99F6E4)
                                    : const Color(0xFF0F766E),
                              ),
                            ),
                          ],
                          if (_showArti && it.arti.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Artinya: ${it.arti}',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: isDark ? Colors.white70 : NfColors.inkLight,
                              ),
                            ),
                          ],
                          if (_showArti && it.faedah.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Faedah: ${it.faedah}',
                                style: TextStyle(
                                  fontSize: 11.4,
                                  height: 1.4,
                                  color: isDark ? Colors.white70 : NfColors.inkLight,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonal(
                                  onPressed: () =>
                                      it.count == 1 ? _toggleDone(it) : _increment(it, 1),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: done
                                        ? accent
                                        : accent.withValues(alpha: 0.14),
                                    foregroundColor: done ? Colors.white : accent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: Text(
                                    done
                                        ? 'Selesai ✓'
                                        : (it.count == 1 ? 'Tandai Dibaca' : 'Tasbih +1 ($cur/${it.count})'),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                                  ),
                                ),
                              ),
                              if (it.count >= 10 && !done) ...[
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: () => _increment(it, 10),
                                  style: OutlinedButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: const Text('+10', style: TextStyle(fontWeight: FontWeight.w900)),
                                ),
                              ],
                              if (it.count > 1) ...[
                                const SizedBox(width: 6),
                                IconButton(
                                  onPressed: () => _toggleDone(it),
                                  icon: Icon(
                                    done ? Icons.replay_rounded : Icons.done_all_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                  tooltip: done ? 'Ulangi' : 'Tandai Selesai',
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                decoration: BoxDecoration(
                  color: isDark ? NfColors.cardDark : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => nfOpenExternalUrl(
                        context,
                        'https://rumaysho.com/1636-bacaan-dzikir-pagi.html',
                      ),
                      child: const Text('Sumber: Rumaysho', style: TextStyle(fontSize: 11.5)),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _marking ? null : _finishAndMark,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _marking
                          ? const NfFruitMorphLoader(
                              size: 16,
                              strokeWidth: 1.8,
                              color: Colors.white,
                            )
                          : const Icon(Icons.check_circle_rounded, size: 17),
                      label: const Text(
                        'Selesai & Ceklis Absen',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PeriodBtn extends StatelessWidget {
  const _PeriodBtn({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : color,
          ),
        ),
      ),
    );
  }
}
