import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../view_models/shop_view_model.dart';

/// Modal pemilih cabang NutriFresh (muncul bila ada ≥ 2 cabang aktif di `store_settings.branches`).
class BranchPickerSheet extends StatefulWidget {
  const BranchPickerSheet({super.key, required this.shopVm});

  final ShopViewModel shopVm;

  static Future<void> show(BuildContext context, ShopViewModel shopVm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => BranchPickerSheet(shopVm: shopVm),
    );
  }

  @override
  State<BranchPickerSheet> createState() => _BranchPickerSheetState();
}

class _BranchPickerSheetState extends State<BranchPickerSheet> {
  bool _selecting = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final shopVm = widget.shopVm;
    final addr = shopVm.selectedAddress;
    final maxH = MediaQuery.sizeOf(context).height * 0.78;

    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: ListenableBuilder(
              listenable: shopVm,
              builder: (context, _) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 10, 6),
                      child: Row(
                        children: [
                          Icon(
                            Icons.storefront_rounded,
                            color: isDark ? NfColors.mint : NfColors.forest,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Pilih Gerai NutriFresh',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                        children: [
                          for (final br in shopVm.branches)
                            NfPressScale(
                              onTap: _selecting
                                  ? null
                                  : () async {
                                      setState(() => _selecting = true);
                                      NfMotion.tap();
                                      try {
                                        await shopVm.selectBranch(br.id);
                                        if (context.mounted) {
                                          Navigator.of(context).pop();
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() => _selecting = false);
                                        }
                                      }
                                    },
                              child: AnimatedContainer(
                                duration: NfMotion.d(NfMotion.fast),
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: br.id == shopVm.activeBranch.id
                                      ? NfColors.leaf.withValues(
                                          alpha: isDark ? 0.22 : 0.10,
                                        )
                                      : (isDark
                                          ? NfColors.elevatedDark
                                          : NfColors.ivory),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    width:
                                        br.id == shopVm.activeBranch.id ? 1.8 : 1,
                                    color: br.id == shopVm.activeBranch.id
                                        ? NfColors.leaf
                                        : (isDark
                                            ? NfColors.hairlineDark
                                            : NfColors.hairlineLight),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  br.name,
                                                  style: const TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              if (addr != null &&
                                                  addr.hasPin) ...[
                                                const SizedBox(width: 6),
                                                Text(
                                                  '• ${(br.distanceKmFrom(addr.lat!, addr.lng!) * 1.28).clamp(0.1, 200.0).toStringAsFixed(1)} km',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: isDark
                                                        ? NfColors.mint
                                                        : NfColors.forest,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          if (br.address.isNotEmpty)
                                            Text(
                                              br.address,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: isDark
                                                    ? NfColors.mutedDark
                                                    : NfColors.mutedLight,
                                              ),
                                            ),
                                          const SizedBox(height: 4),
                                          Text(
                                            br.deliveryChannel == 'ojol'
                                                ? 'Pengiriman Maxim / Ojol'
                                                : 'Kurir Toko • Mulai ${formatRupiah(br.shippingBaseFee)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isDark
                                                  ? NfColors.mint
                                                  : NfColors.pine,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (br.id == shopVm.activeBranch.id)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: NfColors.leaf,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
