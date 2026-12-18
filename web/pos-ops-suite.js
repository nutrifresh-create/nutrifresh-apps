// ============================================================================
// NUTRIFRESH v162.2 — POS OPERATIONAL READINESS SUITE (TAHAP 1, 2 & 3)
// + Menu Stok Bottom Sheet (Opsi 1) & Universal Searchable Fruit Picker
// ============================================================================

const DURIAN_REGEX = /(durian|duren|bawor|musang\s*king|duri\s*hitam|montong|manohara|ochee|black\s*thorn)/i;

export const DEFAULT_CLOSING_CHECKLIST = [
    { id: 'fan_light', label: 'Kipas angin, lampu & showcase sudah dicek/dimatikan seperlunya' },
    { id: 'window_lock', label: 'Jendela depan (area jus) & pintu belakang sudah dikunci rapat' },
    { id: 'padlock_dir', label: 'Gembok luar terpasang benar (menghadap ke dalam, bukan keluar)' },
    { id: 'chiller_fruit', label: 'Buah potong (melon/semangka) & pisang sudah masuk chiller' },
    { id: 'avocado_tarp', label: 'Alpukat & display buah malam sudah ditutup terpal/rapi' },
    { id: 'trash_clean', label: 'Sampah area toko, jus & ruang sholat sudah dibuang & bersih' },
    { id: 'pln_supply', label: 'Token listrik PLN, stok es kristal & plastik untuk besok sudah dicek' }
];

export function isDurianItem(item) {
    if (!item) return false;
    const cat = String(item.category || '');
    const name = String(item.name || '');
    return DURIAN_REGEX.test(cat) || DURIAN_REGEX.test(name);
}

export function computeTxPaymentBreakdown(tx) {
    if (!tx || tx.status === 'cancelled') {
        return { cash: 0, qris: 0, transfer: 0, piutang: 0, effectiveCashInShift: 0 };
    }
    const total = Math.max(0, Number(tx.total) || 0);
    const netDue = tx.remainingDue !== undefined ? Math.max(0, Number(tx.remainingDue) || 0) : total;
    const pm = String(tx.paymentMethod || 'Tunai');

    if (pm === 'Split' && tx.splitPayments && typeof tx.splitPayments === 'object') {
        const sc = Math.max(0, Number(tx.splitPayments.cash) || 0);
        const sq = Math.max(0, Number(tx.splitPayments.qris) || 0);
        const st = Math.max(0, Number(tx.splitPayments.transfer) || 0);
        const sum = sc + sq + st;
        if (sum > 0) {
            return { cash: sc, qris: sq, transfer: st, piutang: 0, effectiveCashInShift: sc };
        }
    }
    if (pm === 'Piutang') {
        if (tx.piutangStatus === 'lunas') {
            const paidVia = String(tx.piutangPaidMethod || 'Transfer');
            if (paidVia === 'Tunai') return { cash: total, qris: 0, transfer: 0, piutang: 0, effectiveCashInShift: netDue };
            if (paidVia === 'QRIS') return { cash: 0, qris: total, transfer: 0, piutang: 0, effectiveCashInShift: 0 };
            return { cash: 0, qris: 0, transfer: total, piutang: 0, effectiveCashInShift: 0 };
        }
        return { cash: 0, qris: 0, transfer: 0, piutang: total, effectiveCashInShift: 0 };
    }
    if (pm === 'QRIS') return { cash: 0, qris: total, transfer: 0, piutang: 0, effectiveCashInShift: 0 };
    if (pm === 'Transfer' || pm === 'Debit') return { cash: 0, qris: 0, transfer: total, piutang: 0, effectiveCashInShift: 0 };
    return { cash: total, qris: 0, transfer: 0, piutang: 0, effectiveCashInShift: netDue };
}

export function computeTransactionDurianSlice(tx) {
    if (!tx || tx.status === 'cancelled') return null;
    const items = Array.isArray(tx.items) ? tx.items : [];
    const durianItems = items.filter(isDurianItem);
    if (durianItems.length === 0) return null;

    const nonDurianItems = items.filter(it => !isDurianItem(it));
    const isMixedReceipt = nonDurianItems.length > 0;
    const grossItemsSum = items.reduce((s, it) => s + Math.max(0, Number(it.subtotal) || 0), 0);
    const durSub = durianItems.reduce((s, it) => s + Math.max(0, Number(it.subtotal) || 0), 0);
    const txTotal = Math.max(0, Number(tx.total) || 0);
    const ratio = grossItemsSum > 0 ? Math.min(1, durSub / grossItemsSum) : 1;
    const durianNet = isMixedReceipt ? Math.round(txTotal * ratio) : txTotal;
    const nonDurianNet = Math.max(0, txTotal - durianNet);

    let durianCost = 0;
    const rawItemCosts = durianItems.map(it => {
        const u = String(it.unit || 'Gram');
        const div = (u === 'Gram' || u === 'ml') ? 1000 : 1;
        const c = (it.totalLineCost !== undefined && it.totalLineCost !== null)
            ? Math.max(0, Number(it.totalLineCost) || 0)
            : Math.round(((Number(it.cost) || 0) * ((Number(it.qty) || 0) / div)));
        durianCost += c;
        return c;
    });

    const rawFee = Math.max(0, Number(tx.platformFee) || 0);
    const durianPlatformFee = isMixedReceipt ? Math.round(rawFee * ratio) : rawFee;
    const durianProfit = Math.round(durianNet - durianCost - durianPlatformFee);

    let allocatedRev = 0;
    const itemSlices = durianItems.map((it, idx) => {
        const sub = Math.max(0, Number(it.subtotal) || 0);
        let netRev = 0;
        if (idx === durianItems.length - 1) {
            netRev = Math.max(0, durianNet - allocatedRev);
        } else {
            netRev = durSub > 0 ? Math.round(durianNet * (sub / durSub)) : 0;
            allocatedRev += netRev;
        }
        const cost = rawItemCosts[idx] || 0;
        const itemFee = durianNet > 0 ? Math.round(durianPlatformFee * (netRev / durianNet)) : 0;
        return {
            item: it,
            grossSub: sub,
            netRevenue: netRev,
            cost,
            profit: Math.round(netRev - cost - itemFee)
        };
    });

    const brk = computeTxPaymentBreakdown(tx);
    const brkSum = brk.cash + brk.qris + brk.transfer + brk.piutang;
    let pCash = 0, pQris = 0, pTransfer = 0, pPiutang = 0;
    if (brkSum > 0) {
        pCash = Math.round(durianNet * (brk.cash / brkSum));
        pQris = Math.round(durianNet * (brk.qris / brkSum));
        pTransfer = Math.round(durianNet * (brk.transfer / brkSum));
        pPiutang = Math.round(durianNet * (brk.piutang / brkSum));
        const diff = durianNet - (pCash + pQris + pTransfer + pPiutang);
        if (diff !== 0) {
            if (brk.cash >= brk.qris && brk.cash >= brk.transfer && brk.cash >= brk.piutang) pCash += diff;
            else if (brk.qris >= brk.transfer && brk.qris >= brk.piutang) pQris += diff;
            else if (brk.transfer >= brk.piutang) pTransfer += diff;
            else pPiutang += diff;
        }
    } else {
        pCash = durianNet;
    }

    return {
        tx,
        durianItems,
        nonDurianItems,
        isMixedReceipt,
        durSub,
        durianNet,
        nonDurianNet,
        durianCost,
        durianPlatformFee,
        durianProfit,
        paymentSlice: { cash: pCash, qris: pQris, transfer: pTransfer, piutang: pPiutang },
        itemSlices
    };
}

export function computeDurianRecap(transactions = [], sinceDate = null) {
    let totalOmset = 0, cashOmset = 0, qrisOmset = 0, transferOmset = 0, piutangOmset = 0;
    let totalCost = 0, totalProfit = 0;
    let txCount = 0, pureTxCount = 0, mixedTxCount = 0;
    let totalGram = 0, totalButir = 0, totalPcs = 0;
    const unitTotals = {};
    const itemMap = {};
    const txSlices = [];

    (transactions || []).forEach(tx => {
        if (!tx || tx.status === 'cancelled') return;
        if (sinceDate && new Date(tx.date) < sinceDate) return;
        const sl = computeTransactionDurianSlice(tx);
        if (!sl) return;

        txSlices.push(sl);
        txCount++;
        if (sl.isMixedReceipt) mixedTxCount++;
        else pureTxCount++;

        totalOmset += sl.durianNet;
        totalCost += sl.durianCost;
        totalProfit += sl.durianProfit;
        cashOmset += sl.paymentSlice.cash;
        qrisOmset += sl.paymentSlice.qris;
        transferOmset += sl.paymentSlice.transfer;
        piutangOmset += sl.paymentSlice.piutang;

        sl.itemSlices.forEach(({ item: it, netRevenue, cost, profit }) => {
            const u = String(it.unit || 'Gram');
            const q = Number(it.qty) || 0;
            unitTotals[u] = (unitTotals[u] || 0) + q;
            if (u === 'Gram') totalGram += q;
            else {
                totalPcs += q;
                if (u === 'Butir') totalButir += q;
            }
            const k = it.name || 'Durian';
            if (!itemMap[k]) itemMap[k] = { name: k, qty: 0, unit: u, revenue: 0, netRevenue: 0, cost: 0, profit: 0 };
            itemMap[k].qty += q;
            itemMap[k].revenue += netRevenue;
            itemMap[k].netRevenue += netRevenue;
            itemMap[k].cost += cost;
            itemMap[k].profit += profit;
        });
    });

    return {
        totalOmset,
        cashOmset,
        qrisOmset,
        transferOmset,
        piutangOmset,
        totalCost,
        totalProfit,
        txCount,
        pureTxCount,
        mixedTxCount,
        totalGram,
        totalButir,
        totalPcs,
        unitTotals,
        txSlices,
        items: Object.values(itemMap).sort((a, b) => b.revenue - a.revenue)
    };
}

export function buildDurianExportSheets(transactions = [], opts = {}) {
    const {
        periodLabel = 'Periode Aktif',
        includeCost = false,
        wasteLogs = [],
        durianHolds = [],
        formatDate = (d) => new Date(d).toLocaleString('id-ID'),
        formatStockDisplay = (q, u) => u === 'Gram' ? `${(Number(q) || 0) / 1000} Kg` : `${Number(q) || 0} ${u || 'Butir'}`
    } = opts || {};

    const rec = computeDurianRecap(transactions, null);
    const weightTxt = rec.totalGram > 0 ? `${(rec.totalGram / 1000).toFixed(2).replace(/\.?0+$/, '')} Kg` : '';
    const unitParts = Object.entries(rec.unitTotals || {})
        .filter(([u, q]) => u !== 'Gram' && q > 0)
        .map(([u, q]) => `${Number(q).toLocaleString('id-ID')} ${u}`);
    const volumeSummary = [weightTxt, ...unitParts].filter(Boolean).join(' + ') || '0 terjual';

    const durWaste = (wasteLogs || []).filter(w => w && w.status !== 'voided' && isDurianItem({ name: w.productName, category: w.category || '' }));
    const durWasteLoss = durWaste.reduce((s, w) => s + (Number(w.totalLoss) || 0), 0);

    const summaryRows = [
        { 'Indikator Laporan Durian': 'Periode / Scope', 'Keterangan / Nilai': periodLabel },
        { 'Indikator Laporan Durian': 'Total Nota Mengandung Durian', 'Keterangan / Nilai': `${rec.txCount} Nota (${rec.pureTxCount} khusus durian, ${rec.mixedTxCount} nota campur buah lain dipisahkan)` },
        { 'Indikator Laporan Durian': 'Total Volume Durian Terjual', 'Keterangan / Nilai': volumeSummary },
        { 'Indikator Laporan Durian': 'TOTAL OMSET DURIAN BERSIH (MURNI)', 'Keterangan / Nilai': rec.totalOmset },
        { 'Indikator Laporan Durian': 'Pemasukan Tunai Durian', 'Keterangan / Nilai': rec.cashOmset },
        { 'Indikator Laporan Durian': 'Pemasukan QRIS Durian', 'Keterangan / Nilai': rec.qrisOmset },
        { 'Indikator Laporan Durian': 'Pemasukan Transfer / EDC Durian', 'Keterangan / Nilai': rec.transferOmset },
        { 'Indikator Laporan Durian': 'Piutang Durian', 'Keterangan / Nilai': rec.piutangOmset }
    ];
    if (includeCost) {
        summaryRows.push({ 'Indikator Laporan Durian': 'Total Modal HPP Durian', 'Keterangan / Nilai': rec.totalCost });
        summaryRows.push({ 'Indikator Laporan Durian': 'Susut / Garansi Rusak Durian (HPP)', 'Keterangan / Nilai': durWasteLoss });
        summaryRows.push({ 'Indikator Laporan Durian': 'LABA KOTOR DURIAN (MURNI)', 'Keterangan / Nilai': rec.totalProfit });
        summaryRows.push({ 'Indikator Laporan Durian': 'Estimasi Laba Setelah Susut Durian', 'Keterangan / Nilai': rec.totalProfit - durWasteLoss });
    }

    const itemRows = [];
    let rowIdx = 1;
    rec.txSlices.forEach(sl => {
        const tx = sl.tx;
        const mixedLabel = sl.isMixedReceipt
            ? `Nota Campur (${sl.nonDurianItems.length} buah lain dipisahkan)`
            : 'Nota Khusus Durian';
        sl.itemSlices.forEach(is => {
            const it = is.item;
            const priceType = it.isCustomPrice
                ? (tx.buyerMode === 'karyawan' || tx.buyerMode === 'reseller' ? `Khusus (${tx.buyerMode})` : 'Harga Kasir / Nego')
                : 'Harga Standar / Paket';
            const rowObj = {
                'No': rowIdx++,
                'Waktu': formatDate(new Date(tx.date)),
                'ID Nota': tx.id || '-',
                'Kasir': tx.cashier || '-',
                'Pelanggan': tx.customerName || '-',
                'Mode Pembeli': tx.buyerMode || 'reguler',
                'Metode Bayar': tx.paymentMethod || 'Tunai',
                'Status Pemisahan': mixedLabel,
                'Nama Item Durian': it.name || 'Durian',
                'Qty / Berat': formatStockDisplay(it.qty, it.unit),
                'Harga Satuan (Rp)': Number(it.price) || 0,
                'Tipe Harga': priceType,
                'Diskon Item (Rp)': Number(it.itemDiscount) || 0,
                'Omset Durian Murni (Rp)': is.netRevenue
            };
            if (includeCost) {
                rowObj['HPP Durian (Rp)'] = is.cost;
                rowObj['Laba Kotor Durian (Rp)'] = is.profit;
            }
            rowObj['Total Nota Asli (Info Campur)'] = sl.isMixedReceipt ? (Number(tx.total) || 0) : is.netRevenue;
            itemRows.push(rowObj);
        });
    });

    const skuRows = rec.items.map((it, idx) => {
        const r = {
            'No': idx + 1,
            'Produk Durian': it.name,
            'Satuan': it.unit,
            'Total Terjual': formatStockDisplay(it.qty, it.unit),
            'Omset Durian Murni (Rp)': it.revenue
        };
        if (includeCost) {
            r['Total HPP (Rp)'] = it.cost;
            r['Laba Kotor (Rp)'] = it.profit;
        }
        return r;
    });

    const holdRows = (durianHolds || []).map((h, idx) => ({
        'No': idx + 1,
        'Tanggal': h.createdAt ? formatDate(new Date(h.createdAt)) : '-',
        'Tipe': h.holdType === 'garansi' ? 'Retur Garansi' : 'Keep / Titip',
        'Pelanggan': h.customerName || '-',
        'No. WA': h.customerPhone || '-',
        'Item Durian': h.itemLabel || '-',
        'Nominal (Rp)': Number(h.totalPrice) || 0,
        'Pembayaran': h.paymentStatus || '-',
        'Status': h.status === 'active' ? 'Aktif' : 'Selesai',
        'Catatan': h.note || '-'
    }));

    return { rec, summaryRows, itemRows, skuRows, holdRows };
}

export function buildStockFlowReport({
    inventory = [],
    transactions = [],
    purchases = [],
    wasteLogs = [],
    supplyUsages = [],
    cfdSessions = [],
    filterDate = () => true
} = {}) {
    const map = new Map();
    const byName = new Map();
    const ensureRow = (pid, fallbackName = '', fallbackUnit = 'Gram', fallbackCat = 'Buah Lokal') => {
        const key = String(pid || fallbackName || '').trim();
        if (!key) return null;
        let row = map.get(key);
        if (!row && fallbackName) {
            const nameKey = String(fallbackName).trim().toLowerCase();
            if (byName.has(nameKey)) row = byName.get(nameKey);
        }
        if (!row) {
            row = {
                id: key,
                name: fallbackName || key,
                category: fallbackCat || 'Buah Lokal',
                unit: fallbackUnit || 'Gram',
                currentStock: 0,
                active: true,
                inKulak: 0,
                outSold: 0,
                outWaste: 0,
                outOther: 0,
                lastMoveAt: ''
            };
            map.set(key, row);
            if (row.name) byName.set(String(row.name).trim().toLowerCase(), row);
        }
        return row;
    };
    const touchTs = (row, ts) => {
        if (!row || !ts) return;
        const s = String(ts);
        if (!row.lastMoveAt || s > row.lastMoveAt) row.lastMoveAt = s;
    };

    (inventory || []).forEach((p) => {
        if (!p || !p.id) return;
        const r = ensureRow(p.id, p.name, p.unit, p.category);
        if (!r) return;
        r.name = p.name || r.name;
        r.unit = p.unit || r.unit;
        r.category = p.category || r.category;
        r.currentStock = Math.round(Number(p.stock) || 0);
        r.active = p.active !== false;
        if (r.name) byName.set(String(r.name).trim().toLowerCase(), r);
    });

    (purchases || []).forEach((p) => {
        if (!p || p.status === 'voided' || !filterDate(p.date)) return;
        if (Array.isArray(p.items) && p.items.length > 0) {
            p.items.forEach((it) => {
                const qty = Math.round(Number(it.baseQty ?? it.qty) || 0);
                if (qty <= 0) return;
                const r = ensureRow(it.productId || it.id, it.productName, it.unit || 'Gram', 'Buah Lokal');
                if (r) { r.inKulak += qty; touchTs(r, p.date); }
            });
        } else {
            const qty = Math.round(Number(p.qty) || 0);
            if (qty > 0) {
                const r = ensureRow(p.productId, p.productName, p.unit || 'Gram', 'Buah Lokal');
                if (r) { r.inKulak += qty; touchTs(r, p.date); }
            }
        }
    });

    (transactions || []).forEach((tx) => {
        if (!tx || tx.status === 'cancelled' || !filterDate(tx.date)) return;
        (tx.items || []).forEach((it) => {
            if (!it || it.skipStockDeduction) return;
            const qty = Math.round(Number(it.qty) || 0);
            if (qty <= 0) return;
            const r = ensureRow(it.id, it.name, it.unit || 'Gram', it.category || 'Buah Lokal');
            if (r) { r.outSold += qty; touchTs(r, tx.date); }
        });
    });

    (wasteLogs || []).forEach((w) => {
        if (!w || w.status === 'voided' || !filterDate(w.date)) return;
        const qty = Math.round(Number(w.qty) || 0);
        if (qty <= 0) return;
        const act = String(w.actionType || '');
        const r = ensureRow(w.productId, w.productName, w.unit || 'Gram', 'Buah Lokal');
        if (!r) return;
        if (act.includes('Timbang Ulang (+)')) {
            r.inKulak += qty;
        } else if (act.includes('Produksi') || act.includes('Rakit') || act.includes('Promo') || w.logCategory === 'prive_owner') {
            r.outOther += qty;
        } else {
            r.outWaste += qty;
        }
        touchTs(r, w.date);
    });

    (supplyUsages || []).forEach((u) => {
        if (!u || u.status === 'voided' || !filterDate(u.date)) return;
        const qty = Math.round(Number(u.qty) || 0);
        if (qty <= 0) return;
        const r = ensureRow(u.productId, u.productName, u.unit || 'Pcs', '📦 Bahan & Perlengkapan');
        if (r) { r.outOther += qty; touchTs(r, u.date); }
    });

    (cfdSessions || []).forEach((s) => {
        if (!s || !filterDate(s.closedAt || s.departedAt || s.eventDate)) return;
        (s.items || []).forEach((it) => {
            const brought = Math.round(Number(it.broughtQty) || 0);
            const left = s.status === 'closed' ? Math.round(Number(it.remainingQty) || 0) : 0;
            const netOut = Math.max(0, brought - left);
            if (netOut <= 0) return;
            const r = ensureRow(it.productId, it.productName, it.unit || 'Gram', 'Buah Lokal');
            if (r) { r.outOther += netOut; touchTs(r, s.closedAt || s.departedAt || s.eventDate); }
        });
    });

    const summary = {
        inGram: 0, inCount: 0,
        soldGram: 0, soldCount: 0,
        otherOutGram: 0, otherOutCount: 0,
        minusSkus: 0,
        activeMovementSkus: 0
    };

    const productRows = Array.from(map.values()).map((r) => {
        const totalOut = r.outSold + r.outWaste + r.outOther;
        const netPeriod = r.inKulak - totalOut;
        const hasMove = r.inKulak > 0 || totalOut > 0;
        if (hasMove) summary.activeMovementSkus++;
        if (r.currentStock < 0) summary.minusSkus++;
        if (r.unit === 'Gram') {
            summary.inGram += r.inKulak;
            summary.soldGram += r.outSold;
            summary.otherOutGram += (r.outWaste + r.outOther);
        } else {
            summary.inCount += r.inKulak;
            summary.soldCount += r.outSold;
            summary.otherOutCount += (r.outWaste + r.outOther);
        }
        return { ...r, totalOut, netPeriod, hasMove };
    });

    productRows.sort((a, b) => {
        if ((a.currentStock < 0) !== (b.currentStock < 0)) return a.currentStock < 0 ? -1 : 1;
        const magA = a.inKulak + a.totalOut;
        const magB = b.inKulak + b.totalOut;
        if (magB !== magA) return magB - magA;
        return String(a.name).localeCompare(String(b.name), 'id');
    });

    return { summary, productRows };
}

export function numberToTerbilang(num) {
    const n = Math.floor(Math.abs(Number(num) || 0));
    if (n === 0) return 'Nol rupiah';
    const words = ['', 'satu', 'dua', 'tiga', 'empat', 'lima', 'enam', 'tujuh', 'delapan', 'sembilan', 'sepuluh', 'sebelas'];
    const rec = (x) => {
        if (x < 12) return words[x];
        if (x < 20) return rec(x - 10) + ' belas';
        if (x < 100) return rec(Math.floor(x / 10)) + ' puluh' + (x % 10 ? ' ' + rec(x % 10) : '');
        if (x < 200) return 'seratus' + (x - 100 ? ' ' + rec(x - 100) : '');
        if (x < 1000) return rec(Math.floor(x / 100)) + ' ratus' + (x % 100 ? ' ' + rec(x % 100) : '');
        if (x < 2000) return 'seribu' + (x - 1000 ? ' ' + rec(x - 1000) : '');
        if (x < 1000000) return rec(Math.floor(x / 1000)) + ' ribu' + (x % 1000 ? ' ' + rec(x % 1000) : '');
        if (x < 1000000000) return rec(Math.floor(x / 1000000)) + ' juta' + (x % 1000000 ? ' ' + rec(x % 1000000) : '');
        return rec(Math.floor(x / 1000000000)) + ' miliar' + (x % 1000000000 ? ' ' + rec(x % 1000000000) : '');
    };
    const s = rec(n).replace(/\s+/g, ' ').trim();
    return s.charAt(0).toUpperCase() + s.slice(1) + ' rupiah';
}

export function initPosOpsSuite(app, ctx) {
    const {
        getDb, getUser, getAppId,
        doc, setDoc, collection, query, orderBy, limit, onSnapshot,
        uploadDataUrlToStorage, batchAdjustStockAtomicRpc,
        getStockMovementsReportRpc, getActiveBranchId,
        bridgeTempoPurchaseToOfficeRpc, bridgePiutangToOfficeRpc,
        bridgeSettlePiutangSyncRpc, bridgePriveToOfficeRpc, bridgeCfdToOfficeRpc,
        ensureXlsxLoaded, downloadBlobSmart
    } = ctx;

    // Pastikan state baru selalu terinisialisasi
    if (!Array.isArray(app.state.cfdSessions)) app.state.cfdSessions = [];
    if (!Array.isArray(app.state.durianHolds)) app.state.durianHolds = [];
    app.state.reportQuickFilter = 'ALL'; // ALL | UNVERIFIED_QRIS | PIUTANG | DURIAN
    app.state.smartPurMode = 'import'; // import | local | regular
    app.state.smartPurItems = [];
    app.state.smartPurPetiRows = [{ gross: '', tare: 5 }];
    app.state.smartPurPhotos = { invoice: '', proof: '', reject: '' };
    app.state.cfdDraftItems = [];
    app.state.durianHoldFilter = 'active';
    app.state.closingChecklistState = {};

    const esc = (s) => app.escapeHtml(s == null ? '' : String(s));
    const escJs = (s) => app.escapeJs(s == null ? '' : String(s));
    const rp = (n) => app.formatCurrency(Number(n) || 0);
    const parseRp = (v) => app.parseRupiahInput(v);

    async function readAndCompressImageFile(file, maxW = 1280, quality = 0.78) {
        return new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onerror = () => reject(new Error('Gagal membaca file foto'));
            reader.onload = () => {
                const img = new Image();
                img.onerror = () => resolve(String(reader.result || ''));
                img.onload = () => {
                    let w = img.width, h = img.height;
                    if (w > maxW) { h = Math.round((h * maxW) / w); w = maxW; }
                    const c = document.createElement('canvas');
                    c.width = w; c.height = h;
                    const g = c.getContext('2d');
                    g.drawImage(img, 0, 0, w, h);
                    resolve(c.toDataURL('image/jpeg', quality));
                };
                img.src = String(reader.result || '');
            };
            reader.readAsDataURL(file);
        });
    }

    // =========================================================================
    // 1. INJEKSI MODAL-MODAL BARU (TEMA NATURAL & DARK HARMONIS)
    // =========================================================================
    function injectOpsModalsOnce() {
        if (document.getElementById('nfOpsModalsRoot')) return;
        const wrap = document.createElement('div');
        wrap.id = 'nfOpsModalsRoot';
        wrap.innerHTML = `
<!-- MODAL 1: AMBIL KE RUMAH / PRIVE OWNER (KHUSUS TAB STOK, BUKAN KASIR) -->
<div id="priveTakeModal" class="fixed inset-0 bg-black/60 z-[78] hidden flex items-center justify-center fade-in backdrop-blur-sm p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-md mx-auto overflow-hidden border border-purple-200 max-h-[90vh] flex flex-col">
    <div class="p-4 border-b bg-gradient-to-r from-purple-700 to-indigo-700 text-white flex justify-between items-center flex-shrink-0">
      <div>
        <h3 class="text-sm font-extrabold flex items-center gap-1.5"><i class="fa-solid fa-house-user"></i> Ambil ke Rumah / Prive Owner</h3>
        <p class="text-[11px] text-purple-100">Potong stok fisik tanpa masuk omset kasir • Otomatis catat Prive Office</p>
      </div>
      <button type="button" onclick="document.getElementById('priveTakeModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-lg"></i></button>
    </div>
    <form id="priveTakeForm" class="p-5 space-y-3.5 text-xs overflow-y-auto" onsubmit="event.preventDefault(); posOps.processPriveTake();">
      <div>
        <label for="priveProdSelect" class="block font-bold text-gray-700 mb-1">Pilih Buah / Produk *</label>
        <select id="priveProdSelect" onchange="posOps.onPriveProductChange()" required class="w-full px-3 py-2.5 border border-gray-300 rounded-xl font-bold bg-white outline-none"></select>
        <p id="priveStockHint" class="text-[11px] text-gray-500 mt-1">Stok tersedia: -</p>
      </div>
      <div class="grid grid-cols-2 gap-3">
        <div>
          <label for="priveQtyInput" class="block font-bold text-gray-700 mb-1">Perkiraan Jumlah *</label>
          <input type="number" step="any" min="0.01" id="priveQtyInput" required oninput="posOps.updatePrivePreview()" placeholder="Misal: 1.5" class="w-full px-3 py-2.5 border-2 border-purple-200 rounded-xl font-black text-sm outline-none nf-num">
        </div>
        <div>
          <label for="priveUnitSelect" class="block font-bold text-gray-700 mb-1">Satuan</label>
          <select id="priveUnitSelect" onchange="posOps.updatePrivePreview()" class="w-full px-3 py-2.5 border border-gray-300 rounded-xl font-bold bg-white outline-none">
            <option value="Kg">Kg</option>
            <option value="gr">Gram</option>
          </select>
        </div>
      </div>
      <div>
        <label for="priveRecipientInput" class="block font-bold text-gray-700 mb-1">Untuk / Keterangan *</label>
        <input type="text" id="priveRecipientInput" required placeholder="Misal: Ke rumah Mba Etik (tidak ditimbang, estimasi)" class="w-full px-3.5 py-2.5 border border-gray-300 rounded-xl outline-none">
      </div>
      <div class="p-3 rounded-2xl bg-purple-50 border border-purple-200 flex items-center justify-between">
        <div>
          <span class="text-[11px] font-bold text-purple-900 block">Estimasi Nilai Modal (HPP Prive):</span>
          <span class="text-[10px] text-purple-700">Masuk Prive Office, TIDAK mengurangi Laba Operasional Toko</span>
        </div>
        <span id="priveEstHppDisplay" class="text-sm font-black text-purple-800 nf-num">Rp 0</span>
      </div>
      <button type="submit" data-nf-spin="Menyimpan Prive..." class="w-full bg-purple-700 hover:bg-purple-800 text-white font-extrabold py-3 rounded-xl shadow text-xs">Simpan Prive & Potong Stok</button>
    </form>
  </div>
</div>

<!-- MODAL 2: DAFTAR HARGA CEPAT 1-LAYAR (UMUM / RESELLER / KARYAWAN / BATCH) -->
<div id="quickPricelistModal" class="fixed inset-0 bg-black/60 z-[78] hidden flex items-center justify-center fade-in backdrop-blur-sm p-3 sm:p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-4xl mx-auto overflow-hidden border border-gray-200 max-h-[92vh] flex flex-col">
    <div class="p-4 border-b bg-gradient-to-r from-emerald-700 to-green-700 text-white flex justify-between items-center gap-2 flex-shrink-0">
      <div>
        <h3 class="text-sm md:text-base font-extrabold flex items-center gap-1.5"><i class="fa-solid fa-tags"></i> Daftar Harga Cepat 1-Layar</h3>
        <p class="text-[11px] text-emerald-100">Harga Umum, Reseller, Karyawan &amp; Catatan Stok Lama/Baru — sinkron otomatis ke kasir</p>
      </div>
      <button type="button" onclick="document.getElementById('quickPricelistModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-xl"></i></button>
    </div>
    <div class="p-3.5 border-b bg-gray-50 flex flex-wrap items-center justify-between gap-2 flex-shrink-0">
      <div class="flex flex-wrap items-center gap-2 flex-1 min-w-[200px]">
        <div class="relative flex-1 min-w-[160px]">
          <i class="fa-solid fa-magnifying-glass absolute left-3 top-1/2 -translate-y-1/2 text-gray-400 text-xs"></i>
          <input type="search" id="qplSearchInput" oninput="posOps.renderQuickPricelistTable()" placeholder="Cari buah, durian, parsel..." class="w-full pl-8 pr-3 py-2 text-xs bg-white border border-gray-300 rounded-xl outline-none">
        </div>
        <select id="qplCatFilter" onchange="posOps.renderQuickPricelistTable()" aria-label="Filter kategori harga" class="px-3 py-2 text-xs bg-white border border-gray-300 rounded-xl font-bold outline-none">
          <option value="ALL">Semua Kategori</option>
          <option value="DURIAN">Khusus Durian</option>
          <option value="Buah Lokal">Buah Lokal</option>
          <option value="Buah Impor">Buah Impor</option>
          <option value="Buah Potong / Pack">Buah Potong / Pack</option>
          <option value="🍹 Aneka Jus Buah">Aneka Jus</option>
          <option value="Parsel & Gift">Parsel &amp; Gift</option>
        </select>
      </div>
      <div class="flex flex-wrap items-center gap-1.5">
        <button type="button" onclick="posOps.copyPricelistToWa()" class="px-3 py-2 rounded-xl bg-emerald-50 hover:bg-emerald-100 text-emerald-800 border border-emerald-300 text-xs font-extrabold"><i class="fa-brands fa-whatsapp mr-1"></i> Salin WA</button>
        <button type="button" id="qplEditToggleBtn" onclick="posOps.toggleQuickPricelistEdit()" class="hidden px-3 py-2 rounded-xl bg-amber-50 hover:bg-amber-100 text-amber-900 border border-amber-300 text-xs font-extrabold"><i class="fa-solid fa-pen-to-square mr-1"></i> Edit Harga</button>
        <button type="button" id="qplSaveAllBtn" data-nf-spin="Menyimpan..." onclick="posOps.saveQuickPricelistChanges()" class="hidden px-3.5 py-2 rounded-xl bg-nutri-green hover:bg-nutri-dark text-white text-xs font-extrabold shadow-sm"><i class="fa-solid fa-floppy-disk mr-1"></i> Simpan Semua</button>
      </div>
    </div>
    <div tabindex="0" role="region" aria-label="Tabel daftar harga cepat" class="overflow-auto flex-1">
      <table class="w-full text-left border-collapse text-xs">
        <thead class="sticky top-0 z-10 bg-gray-100 text-gray-600 uppercase text-[11px] border-b">
          <tr>
            <th class="p-3 font-extrabold">Produk &amp; Catatan Batch</th>
            <th class="p-3 font-extrabold text-right">Harga Umum</th>
            <th class="p-3 font-extrabold text-right text-purple-800">Reseller</th>
            <th class="p-3 font-extrabold text-right text-blue-800">Karyawan</th>
            <th class="p-3 font-extrabold text-right">Stok</th>
          </tr>
        </thead>
        <tbody id="qplTableBody" class="divide-y divide-gray-100"></tbody>
      </table>
    </div>
  </div>
</div>

<!-- MODAL 3: PELUNASAN PIUTANG PELANGGAN -->
<div id="settlePiutangModal" class="fixed inset-0 bg-black/60 z-[82] hidden flex items-center justify-center fade-in backdrop-blur-sm p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-sm mx-auto overflow-hidden border border-emerald-200">
    <div class="p-4 border-b bg-emerald-700 text-white flex justify-between items-center">
      <h3 class="text-sm font-extrabold"><i class="fa-solid fa-hand-holding-dollar mr-1.5"></i> Lunasi Piutang Pelanggan</h3>
      <button type="button" onclick="document.getElementById('settlePiutangModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-lg"></i></button>
    </div>
    <div class="p-5 space-y-3.5 text-xs">
      <input type="hidden" id="settlePiutangTxId">
      <div class="p-3 rounded-2xl bg-emerald-50 border border-emerald-200">
        <div id="settlePiutangSummary" class="font-extrabold text-gray-900">-</div>
        <div id="settlePiutangAmount" class="text-lg font-black text-emerald-700 mt-0.5 nf-num">Rp 0</div>
      </div>
      <div>
        <label for="settlePiutangMethod" class="block font-bold text-gray-700 mb-1">Dibayar Menggunakan *</label>
        <select id="settlePiutangMethod" class="w-full px-3 py-2.5 border border-gray-300 rounded-xl font-bold bg-white outline-none">
          <option value="Transfer">Transfer Bank</option>
          <option value="QRIS">QRIS</option>
          <option value="Tunai">Tunai (Masuk Laci Kasir)</option>
        </select>
      </div>
      <div>
        <label for="settlePiutangNote" class="block font-bold text-gray-700 mb-1">Catatan Pelunasan</label>
        <input type="text" id="settlePiutangNote" placeholder="Misal: Transfer BCA sudah dicek Mba Etik" class="w-full px-3 py-2 border border-gray-300 rounded-xl outline-none">
      </div>
      <button type="button" data-nf-spin="Melunasi..." onclick="posOps.confirmSettlePiutang()" class="w-full bg-emerald-600 hover:bg-emerald-700 text-white font-extrabold py-3 rounded-xl shadow">Tandai Lunas Sekarang</button>
    </div>
  </div>
</div>

<!-- MODAL 4: KULAKAN 3 POLA MULTI-ITEM 1 FAKTUR (TAHAP 2) -->
<div id="smartPurchaseModal" class="fixed inset-0 bg-black/60 z-[79] hidden flex items-center justify-center fade-in backdrop-blur-sm p-2 sm:p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-3xl mx-auto overflow-hidden border border-amber-200 max-h-[94vh] flex flex-col">
    <div class="p-4 border-b bg-gradient-to-r from-amber-700 to-orange-700 text-white flex justify-between items-center flex-shrink-0">
      <div>
        <h3 class="text-sm md:text-base font-extrabold flex items-center gap-1.5"><i class="fa-solid fa-truck-ramp-box"></i> Kulakan &amp; Bongkar Barang (3 Pola)</h3>
        <p class="text-[11px] text-amber-100">Impor Karton/CAR (auto HPP/kg) • Petani Lokal Multi-Peti + Tare + Susut %/kg • Reguler &amp; Kemasan</p>
      </div>
      <button type="button" onclick="document.getElementById('smartPurchaseModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-xl"></i></button>
    </div>
    <div class="p-4 sm:p-5 overflow-y-auto space-y-4 text-xs flex-1">
      <!-- Info Faktur -->
      <div class="bg-gray-50 p-3 rounded-2xl border border-gray-200 space-y-2.5">
        <div class="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
          <div>
            <label for="spSupplierSelect" class="block font-bold text-gray-700 mb-1">Supplier / Petani *</label>
            <select id="spSupplierSelect" onchange="posOps.onSmartPurSupplierChange()" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none"></select>
          </div>
          <div>
            <label for="spInvoiceNo" class="block font-bold text-gray-700 mb-1">No. Nota / Surat Jalan</label>
            <input type="text" id="spInvoiceNo" placeholder="Misal: INV-LMU / Nota Mangga" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white outline-none">
          </div>
          <div>
            <label for="spDateInput" class="block font-bold text-gray-700 mb-1">Tanggal Datang</label>
            <input type="date" id="spDateInput" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
          </div>
        </div>
        <div id="spSupplierInfoStrip" class="hidden rounded-xl bg-blue-50/80 border border-blue-200 px-3 py-2 flex flex-wrap items-center justify-between gap-2 text-[11px]"></div>
      </div>

      <!-- Mode Switcher 3 Pola -->
      <div class="border border-amber-200 rounded-2xl p-3.5 bg-amber-50/40 space-y-3">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <span class="font-extrabold text-amber-950">Tambah Item ke Faktur:</span>
          <div class="grid grid-cols-3 gap-1.5 w-full sm:w-auto">
            <button type="button" id="spModeBtn-import" onclick="posOps.setSmartPurMode('import')" class="px-2.5 py-2 rounded-xl text-[11px] font-extrabold border bg-amber-600 text-white border-amber-600">1. Impor Karton</button>
            <button type="button" id="spModeBtn-local" onclick="posOps.setSmartPurMode('local')" class="px-2.5 py-2 rounded-xl text-[11px] font-bold border bg-white text-gray-700 border-gray-300">2. Petani Multi-Peti</button>
            <button type="button" id="spModeBtn-regular" onclick="posOps.setSmartPurMode('regular')" class="px-2.5 py-2 rounded-xl text-[11px] font-bold border bg-white text-gray-700 border-gray-300">3. Reguler / Roll</button>
          </div>
        </div>

        <div>
          <label for="spProductSelect" class="block font-bold text-gray-700 mb-1">Pilih Produk / Bahan *</label>
          <select id="spProductSelect" onchange="posOps.onSmartPurProductChange()" class="w-full px-3 py-2.5 border border-gray-300 rounded-xl font-bold bg-white outline-none"></select>
        </div>

        <!-- PANEL POLA 1: IMPOR KARTON (LMU / CV RAYA SEGAR ABADI) -->
        <div id="spPane-import" class="space-y-2.5">
          <div class="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
            <div>
              <label for="spImpCartons" class="block font-bold text-gray-700 mb-1">Jumlah Karton / Krat (CAR)</label>
              <input type="number" step="1" min="1" id="spImpCartons" oninput="posOps.recalcSmartPurPreview()" placeholder="Misal: 10" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none nf-num">
            </div>
            <div>
              <label for="spImpPricePerCarton" class="block font-bold text-gray-700 mb-1">Harga per Karton (Rp)</label>
              <input type="text" inputmode="numeric" id="spImpPricePerCarton" oninput="app.formatCurrencyInputEl(this); posOps.recalcSmartPurPreview()" placeholder="250.000" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none nf-num">
            </div>
            <div>
              <label for="spImpNetWeightKg" class="block font-bold text-gray-700 mb-1" id="spImpNetLabel">Total Berat Bersih (Kg) *</label>
              <input type="number" step="any" min="0.01" id="spImpNetWeightKg" oninput="posOps.recalcSmartPurPreview()" placeholder="Hasil timbang ACAS" class="w-full px-3 py-2 border-2 border-amber-300 rounded-xl font-black bg-white outline-none nf-num">
            </div>
          </div>
          <p class="text-[11px] text-amber-900 bg-white/80 border border-amber-200 rounded-xl px-3 py-2">
            <i class="fa-solid fa-calculator mr-1 text-amber-600"></i>
            Otomatis hitung modal HPP/kg dari <strong>Total Harga Karton ÷ Berat Bersih Timbang</strong>.
          </p>
        </div>

        <!-- PANEL POLA 2: PETANI LOKAL MULTI-PETI + TARE + SUSUT %/KG + PEMBULATAN -->
        <div id="spPane-local" class="hidden space-y-2.5">
          <div class="bg-white rounded-xl border border-amber-200 p-3 space-y-2">
            <div class="flex items-center justify-between">
              <span class="font-extrabold text-gray-800">Timbangan per Peti / Karung (Kotor − Tare Peti)</span>
              <button type="button" onclick="posOps.addSmartPurPetiRow()" class="px-2.5 py-1 rounded-lg bg-amber-100 hover:bg-amber-200 text-amber-900 font-extrabold text-[11px]"><i class="fa-solid fa-plus mr-1"></i>Tambah Peti</button>
            </div>
            <div id="spPetiRowsContainer" class="space-y-1.5"></div>
            <div class="flex justify-between pt-2 border-t text-[11px] font-extrabold text-gray-700">
              <span>Total Berat Setelah Potong Peti (Tare):</span>
              <span id="spLocalSubtotalKg" class="text-amber-800 nf-num">0 kg</span>
            </div>
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-4 gap-2">
            <div>
              <label for="spLocalShrinkType" class="block font-bold text-gray-700 mb-1">Potongan Susut</label>
              <select id="spLocalShrinkType" onchange="posOps.recalcSmartPurPreview()" class="w-full px-2.5 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none">
                <option value="percent">Persen (%)</option>
                <option value="kg">Manual (Kg)</option>
                <option value="none">Tanpa Potongan</option>
              </select>
            </div>
            <div>
              <label for="spLocalShrinkVal" class="block font-bold text-gray-700 mb-1">Nilai Susut</label>
              <input type="number" step="any" min="0" id="spLocalShrinkVal" value="5" oninput="posOps.recalcSmartPurPreview()" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none nf-num">
            </div>
            <div>
              <label for="spLocalPriceKg" class="block font-bold text-gray-700 mb-1">Harga Beli / Kg (Rp)</label>
              <input type="text" inputmode="numeric" id="spLocalPriceKg" oninput="app.formatCurrencyInputEl(this); posOps.recalcSmartPurPreview()" placeholder="11.000" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none nf-num">
            </div>
            <div>
              <label for="spLocalRoundedTotal" class="block font-bold text-gray-700 mb-1">Total Bayar (Bulat)</label>
              <input type="text" inputmode="numeric" id="spLocalRoundedTotal" oninput="this.dataset.manual='1'; app.formatCurrencyInputEl(this); posOps.recalcSmartPurPreview(true)" placeholder="Otomatis" class="w-full px-3 py-2 border-2 border-emerald-300 rounded-xl font-black text-emerald-800 bg-white outline-none nf-num">
            </div>
          </div>
        </div>

        <!-- PANEL POLA 3: REGULER / KEMASAN / ROLL -->
        <div id="spPane-regular" class="hidden grid grid-cols-1 sm:grid-cols-3 gap-2.5">
          <div>
            <label for="spRegQty" class="block font-bold text-gray-700 mb-1">Jumlah Masuk</label>
            <input type="number" step="any" min="0.01" id="spRegQty" oninput="posOps.recalcSmartPurPreview()" placeholder="0" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none nf-num">
          </div>
          <div>
            <label for="spRegUnit" class="block font-bold text-gray-700 mb-1">Satuan Input</label>
            <select id="spRegUnit" onchange="posOps.recalcSmartPurPreview()" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none">
              <option value="Kg">Kg</option>
              <option value="gr">Gram</option>
              <option value="unit">Pcs / Roll / Pack</option>
            </select>
          </div>
          <div>
            <label for="spRegUnitCost" class="block font-bold text-gray-700 mb-1">Harga Beli Satuan (Rp)</label>
            <input type="text" inputmode="numeric" id="spRegUnitCost" oninput="app.formatCurrencyInputEl(this); posOps.recalcSmartPurPreview()" placeholder="0" class="w-full px-3 py-2 border border-gray-300 rounded-xl font-bold bg-white outline-none nf-num">
          </div>
        </div>

        <!-- Bar Ringkasan Item + Tombol Tambah ke Daftar -->
        <div class="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-amber-200">
          <div class="text-[11px] font-bold text-gray-700">
            Masuk Stok: <strong id="spItemPreviewQty" class="text-nutri-dark">0</strong> •
            HPP Baru: <strong id="spItemPreviewHpp" class="text-blue-700">Rp 0</strong> •
            Subtotal: <strong id="spItemPreviewSubtotal" class="text-nutri-brown text-xs">Rp 0</strong>
          </div>
          <button type="button" onclick="posOps.addCurrentItemToSmartPurchase()" class="px-4 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 text-white font-extrabold text-xs shadow-sm"><i class="fa-solid fa-plus mr-1"></i> Tambah ke Faktur</button>
        </div>
      </div>

      <!-- Daftar Item Dalam Faktur -->
      <div class="space-y-2">
        <div class="flex items-center justify-between">
          <h4 class="font-extrabold text-gray-800">Daftar Barang di Faktur Ini (<span id="spItemCount">0</span>)</h4>
          <span class="text-sm font-black text-nutri-brown nf-num">Total Faktur: <span id="spGrandTotalDisplay">Rp 0</span></span>
        </div>
        <div id="spItemsList" class="space-y-1.5"></div>
      </div>

      <!-- Pembayaran Split Supplier (Cash Laci + Transfer Owner + Tempo) -->
      <div class="bg-slate-50 border border-slate-200 rounded-2xl p-3.5 space-y-3">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h4 class="font-extrabold text-slate-800"><i class="fa-solid fa-money-bill-transfer text-emerald-600 mr-1.5"></i> Sumber Pembayaran Faktur (Bisa Split)</h4>
          <div class="flex flex-wrap gap-1.5">
            <button type="button" onclick="posOps.fillSmartPurPayPreset('transfer')" class="px-2.5 py-1 rounded-lg bg-blue-100 text-blue-800 font-bold text-[10.5px]">Lunas TF Owner</button>
            <button type="button" onclick="posOps.fillSmartPurPayPreset('cash')" class="px-2.5 py-1 rounded-lg bg-emerald-100 text-emerald-800 font-bold text-[10.5px]">Lunas Cash Laci</button>
            <button type="button" onclick="posOps.fillSmartPurPayPreset('tempo')" class="px-2.5 py-1 rounded-lg bg-red-100 text-red-700 font-bold text-[10.5px]">Full Tempo</button>
          </div>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
          <div>
            <label for="spPayCashDrawer" class="block font-bold text-emerald-800 mb-1">Cash dari Laci Kasir (Rp)</label>
            <input type="text" inputmode="numeric" id="spPayCashDrawer" oninput="app.formatCurrencyInputEl(this, {allowZero:true}); posOps.recalcSmartPurPayment()" placeholder="0" class="w-full px-3 py-2 border border-emerald-300 rounded-xl font-extrabold bg-white outline-none nf-num">
            <span class="text-[10px] text-emerald-700">Otomatis potong kas laci shift</span>
          </div>
          <div>
            <label for="spPayTransferOwner" class="block font-bold text-blue-800 mb-1">Transfer Owner (Rp)</label>
            <input type="text" inputmode="numeric" id="spPayTransferOwner" oninput="app.formatCurrencyInputEl(this, {allowZero:true}); posOps.recalcSmartPurPayment()" placeholder="0" class="w-full px-3 py-2 border border-blue-300 rounded-xl font-extrabold bg-white outline-none nf-num">
            <span class="text-[10px] text-blue-700">Livin' / BCA / Rekening Owner</span>
          </div>
          <div>
            <label for="spPayTempoDisplay" class="block font-bold text-red-700 mb-1">Sisa Tempo / Hutang (Rp)</label>
            <input type="text" id="spPayTempoDisplay" readonly value="Rp 0" class="w-full px-3 py-2 border border-red-200 rounded-xl font-black bg-red-50/70 text-red-700 outline-none nf-num">
          </div>
        </div>
        <div id="spDueDateWrap" class="hidden grid grid-cols-1 sm:grid-cols-2 gap-2.5">
          <div>
            <label for="spDueDateInput" class="block font-bold text-red-700 mb-1">Tanggal Jatuh Tempo Hutang *</label>
            <input type="date" id="spDueDateInput" class="w-full px-3 py-2 border border-red-300 rounded-xl font-bold bg-white outline-none">
          </div>
          <div class="flex items-end text-[11px] text-red-700 font-semibold pb-2">Sisa tempo otomatis dikirim ke NutriFresh Office → Hutang Supplier.</div>
        </div>
      </div>

      <!-- Lampiran Foto Nota, Bukti TF & Buah Rijek (Kamera Langsung & Galeri) -->
      <div class="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
        <div class="p-3 rounded-2xl border border-dashed border-gray-300 bg-white text-center space-y-2">
          <span class="font-bold text-gray-700 block">Foto Nota / Surat Jalan</span>
          <input type="file" id="spCamInvoice" accept="image/*" capture="environment" class="hidden" onchange="posOps.handleSmartPurPhoto('invoice', event)">
          <input type="file" id="spFileInvoice" accept="image/*" class="hidden" onchange="posOps.handleSmartPurPhoto('invoice', event)">
          <div class="flex items-center justify-center gap-1.5">
            <button type="button" onclick="posOps.triggerSmartPurPhoto('invoice', 'camera')" class="px-2.5 py-1.5 rounded-xl bg-nutri-light hover:bg-green-100 text-nutri-dark border border-green-300 font-extrabold text-[11px]"><i class="fa-solid fa-camera mr-1"></i> Kamera</button>
            <button type="button" onclick="posOps.triggerSmartPurPhoto('invoice', 'gallery')" class="px-2.5 py-1.5 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-800 border border-gray-200 font-bold text-[11px]"><i class="fa-regular fa-images mr-1"></i> Galeri</button>
          </div>
          <img id="spPrev-invoice" src="" alt="" class="hidden max-h-24 mx-auto rounded-lg border">
          <button type="button" id="spClear-invoice" onclick="posOps.clearSmartPurPhoto('invoice')" class="hidden text-[10.5px] font-bold text-red-600 hover:underline"><i class="fa-solid fa-trash-can mr-0.5"></i> Hapus Foto</button>
        </div>
        <div class="p-3 rounded-2xl border border-dashed border-blue-200 bg-white text-center space-y-2">
          <span class="font-bold text-blue-800 block">Bukti Transfer (Livin')</span>
          <input type="file" id="spCamProof" accept="image/*" capture="environment" class="hidden" onchange="posOps.handleSmartPurPhoto('proof', event)">
          <input type="file" id="spFileProof" accept="image/*" class="hidden" onchange="posOps.handleSmartPurPhoto('proof', event)">
          <div class="flex items-center justify-center gap-1.5">
            <button type="button" onclick="posOps.triggerSmartPurPhoto('proof', 'camera')" class="px-2.5 py-1.5 rounded-xl bg-nutri-light hover:bg-green-100 text-nutri-dark border border-green-300 font-extrabold text-[11px]"><i class="fa-solid fa-camera mr-1"></i> Kamera</button>
            <button type="button" onclick="posOps.triggerSmartPurPhoto('proof', 'gallery')" class="px-2.5 py-1.5 rounded-xl bg-blue-50 hover:bg-blue-100 text-blue-800 border border-blue-200 font-bold text-[11px]"><i class="fa-regular fa-images mr-1"></i> Galeri</button>
          </div>
          <img id="spPrev-proof" src="" alt="" class="hidden max-h-24 mx-auto rounded-lg border">
          <button type="button" id="spClear-proof" onclick="posOps.clearSmartPurPhoto('proof')" class="hidden text-[10.5px] font-bold text-red-600 hover:underline"><i class="fa-solid fa-trash-can mr-0.5"></i> Hapus Foto</button>
        </div>
        <div class="p-3 rounded-2xl border border-dashed border-red-200 bg-white text-center space-y-2">
          <span class="font-bold text-red-700 block">Foto Buah Rijek (Klaim)</span>
          <input type="file" id="spCamReject" accept="image/*" capture="environment" class="hidden" onchange="posOps.handleSmartPurPhoto('reject', event)">
          <input type="file" id="spFileReject" accept="image/*" class="hidden" onchange="posOps.handleSmartPurPhoto('reject', event)">
          <div class="flex items-center justify-center gap-1.5">
            <button type="button" onclick="posOps.triggerSmartPurPhoto('reject', 'camera')" class="px-2.5 py-1.5 rounded-xl bg-red-600 hover:bg-red-700 text-white font-extrabold text-[11px]"><i class="fa-solid fa-camera mr-1"></i> Kamera</button>
            <button type="button" onclick="posOps.triggerSmartPurPhoto('reject', 'gallery')" class="px-2.5 py-1.5 rounded-xl bg-red-50 hover:bg-red-100 text-red-700 border border-red-200 font-bold text-[11px]"><i class="fa-regular fa-images mr-1"></i> Galeri</button>
          </div>
          <img id="spPrev-reject" src="" alt="" class="hidden max-h-24 mx-auto rounded-lg border">
          <button type="button" id="spClear-reject" onclick="posOps.clearSmartPurPhoto('reject')" class="hidden text-[10.5px] font-bold text-red-600 hover:underline"><i class="fa-solid fa-trash-can mr-0.5"></i> Hapus Foto</button>
        </div>
      </div>

      <div>
        <label for="spRejectNote" class="block font-bold text-gray-700 mb-1">Catatan Bongkar / Klaim Rijek (Opsional)</label>
        <input type="text" id="spRejectNote" placeholder="Misal: Muscat rijek 3 pack, sudah foto merk untuk klaim LMU" class="w-full px-3.5 py-2 border border-gray-300 rounded-xl outline-none">
      </div>
    </div>
    <div class="p-4 border-t bg-gray-50 flex items-center justify-between gap-2 flex-shrink-0">
      <button type="button" onclick="document.getElementById('smartPurchaseModal').classList.add('hidden')" class="px-4 py-2.5 rounded-xl bg-white border border-gray-300 font-bold text-gray-700 text-xs">Batal</button>
      <button type="button" id="btnSaveSmartPurchase" data-nf-spin="Menyimpan Faktur..." onclick="posOps.saveSmartPurchase()" class="flex-1 sm:flex-none px-6 py-2.5 rounded-xl bg-nutri-brown hover:bg-amber-900 text-white font-extrabold text-xs shadow">Simpan Faktur, Tambah Stok &amp; Catat Pembayaran</button>
    </div>
  </div>
</div>

<!-- MODAL 5: EVENT CFD — BERANGKAT & PULANG (DI TAB STOK, BUKAN KASIR) -->
<div id="cfdEventModal" class="fixed inset-0 bg-black/60 z-[79] hidden flex items-center justify-center fade-in backdrop-blur-sm p-3 sm:p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-3xl mx-auto overflow-hidden border border-emerald-200 max-h-[93vh] flex flex-col">
    <div class="p-4 border-b bg-gradient-to-r from-teal-700 to-emerald-700 text-white flex justify-between items-center flex-shrink-0">
      <div>
        <h3 class="text-sm md:text-base font-extrabold flex items-center gap-1.5"><i class="fa-solid fa-store"></i> Event CFD — Berangkat &amp; Pulang</h3>
        <p class="text-[11px] text-emerald-100">Pisahkan buah yang dibawa ke CFD, lalu input sisa pulang &amp; total uang — otomatis hitung laku &amp; laba</p>
      </div>
      <button type="button" onclick="document.getElementById('cfdEventModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-xl"></i></button>
    </div>
    <div class="p-4 overflow-y-auto space-y-4 text-xs flex-1">
      <!-- Sesi CFD Aktif -->
      <div id="cfdActiveBanner" class="hidden space-y-3"></div>

      <!-- Form Berangkat CFD Baru -->
      <div id="cfdDepartSection" class="bg-emerald-50/60 border border-emerald-200 rounded-2xl p-3.5 space-y-3">
        <h4 class="font-extrabold text-emerald-950 flex items-center gap-1.5"><i class="fa-solid fa-truck-fast text-emerald-600"></i> 1. Catat Berangkat CFD (Sisihkan Stok dari Toko)</h4>
        <div class="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
          <div>
            <label for="cfdTitleInput" class="block font-bold text-gray-700 mb-1">Nama Event</label>
            <input type="text" id="cfdTitleInput" placeholder="CFD Minggu" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
          </div>
          <div>
            <label for="cfdDateInput" class="block font-bold text-gray-700 mb-1">Tanggal CFD</label>
            <input type="date" id="cfdDateInput" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
          </div>
          <div>
            <label for="cfdCrewInput" class="block font-bold text-gray-700 mb-1">Petugas Lapangan</label>
            <input type="text" id="cfdCrewInput" placeholder="Misal: Widi & Ubay" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white outline-none">
          </div>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-12 gap-2 items-end">
          <div class="sm:col-span-6">
            <label for="cfdPickProduct" class="block font-bold text-gray-700 mb-1">Pilih Buah yang Dibawa</label>
            <select id="cfdPickProduct" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none"></select>
          </div>
          <div class="sm:col-span-3">
            <label for="cfdPickQty" class="block font-bold text-gray-700 mb-1">Jumlah (Kg / Pcs)</label>
            <input type="number" step="any" min="0.1" id="cfdPickQty" placeholder="Misal: 15" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none nf-num">
          </div>
          <div class="sm:col-span-3">
            <button type="button" onclick="posOps.addCfdDraftItem()" class="w-full py-2 px-3 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white font-extrabold"><i class="fa-solid fa-plus mr-1"></i> Tambah</button>
          </div>
        </div>
        <div id="cfdDraftItemsList" class="space-y-1.5"></div>
        <button type="button" data-nf-spin="Memproses Berangkat..." onclick="posOps.startCfdSession()" class="w-full py-3 rounded-xl bg-teal-700 hover:bg-teal-800 text-white font-extrabold shadow text-xs">Simpan Berangkat CFD &amp; Pisahkan Stok Toko</button>
      </div>

      <!-- Riwayat CFD -->
      <div class="space-y-2">
        <h4 class="font-extrabold text-gray-800"><i class="fa-solid fa-clock-rotate-left text-gray-500 mr-1"></i> Riwayat Event CFD Terakhir</h4>
        <div id="cfdHistoryList" class="space-y-2"></div>
      </div>
    </div>
  </div>
</div>

<!-- MODAL 6: DURIAN TITIP (KEEP MATANG) & RETUR GARANSI (TAHAP 3) -->
<div id="durianHoldsModal" class="fixed inset-0 bg-black/60 z-[79] hidden flex items-center justify-center fade-in backdrop-blur-sm p-3 sm:p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-2xl mx-auto overflow-hidden border border-amber-300 max-h-[92vh] flex flex-col">
    <div class="p-4 border-b bg-gradient-to-r from-amber-600 to-yellow-600 text-white flex justify-between items-center flex-shrink-0">
      <div>
        <h3 class="text-sm md:text-base font-extrabold flex items-center gap-1.5"><i class="fa-solid fa-box-archive"></i> Durian Titip (Keep) &amp; Retur Garansi</h3>
        <p class="text-[11px] text-amber-50">Biar tidak tertukar lintas shift — catat titipan matang &amp; garansi tukar durian di sini</p>
      </div>
      <button type="button" onclick="document.getElementById('durianHoldsModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-xl"></i></button>
    </div>
    <div class="p-4 overflow-y-auto space-y-4 text-xs flex-1">
      <form id="durianHoldForm" onsubmit="event.preventDefault(); posOps.saveDurianHold();" class="bg-amber-50/70 border border-amber-200 rounded-2xl p-3.5 space-y-2.5">
        <div class="grid grid-cols-2 sm:grid-cols-4 gap-2">
          <div>
            <label for="dhType" class="block font-bold text-gray-700 mb-1">Jenis Catatan</label>
            <select id="dhType" class="w-full px-2.5 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
              <option value="keep">Titip / Keep Matang</option>
              <option value="retur">Retur / Garansi Durian</option>
            </select>
          </div>
          <div>
            <label for="dhCustomer" class="block font-bold text-gray-700 mb-1">Nama Pelanggan *</label>
            <input type="text" id="dhCustomer" required placeholder="Misal: ND Ibnu Tri" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
          </div>
          <div>
            <label for="dhPhone" class="block font-bold text-gray-700 mb-1">No. WA</label>
            <input type="tel" id="dhPhone" placeholder="08..." class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white outline-none">
          </div>
          <div>
            <label for="dhPayStatus" class="block font-bold text-gray-700 mb-1">Status Bayar</label>
            <select id="dhPayStatus" class="w-full px-2.5 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
              <option value="Lunas">Sudah Lunas</option>
              <option value="DP">DP</option>
              <option value="Belum Bayar">Belum Bayar</option>
              <option value="Garansi Tukar">Garansi Tukar Baru</option>
            </select>
          </div>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-4 gap-2">
          <div class="sm:col-span-4">
            <label for="dhQuickPickProdSelect" class="block font-bold text-gray-700 mb-1">Cari &amp; Pilih Cepat dari Daftar Durian / Buah (Opsional)</label>
            <select id="dhQuickPickProdSelect" onchange="posOps.onDurianQuickPickChange()" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none"></select>
          </div>
          <div class="sm:col-span-2">
            <label for="dhItemLabel" class="block font-bold text-gray-700 mb-1">Jenis Durian &amp; Tanda/Lokasi *</label>
            <input type="text" id="dhItemLabel" required placeholder="Misal: Bawor 3.8kg (Tali merah, rak kanan)" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none">
          </div>
          <div>
            <label for="dhPrice" class="block font-bold text-gray-700 mb-1">Nilai (Rp)</label>
            <input type="text" inputmode="numeric" id="dhPrice" oninput="app.formatCurrencyInputEl(this, {allowZero:true})" placeholder="0" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white font-bold outline-none nf-num">
          </div>
          <div>
            <label for="dhPickupEst" class="block font-bold text-gray-700 mb-1">Estimasi Ambil</label>
            <input type="text" id="dhPickupEst" placeholder="Besok / pas matang" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white outline-none">
          </div>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <input type="text" id="dhNote" placeholder="Catatan tambahan (misal: hambar diganti baru, jangan dibongkar!)" class="flex-1 min-w-[200px] px-3 py-2 border border-gray-300 rounded-xl bg-white outline-none">
          <button type="submit" data-nf-spin="Menyimpan..." class="px-4 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 text-white font-extrabold shadow-sm"><i class="fa-solid fa-plus mr-1"></i> Simpan Catatan</button>
        </div>
      </form>

      <div class="flex items-center justify-between gap-2">
        <div class="flex gap-1.5">
          <button type="button" id="dhFilter-active" onclick="posOps.setDurianHoldFilter('active')" class="px-3 py-1.5 rounded-xl text-xs font-extrabold bg-amber-600 text-white">Aktif di Toko</button>
          <button type="button" id="dhFilter-done" onclick="posOps.setDurianHoldFilter('done')" class="px-3 py-1.5 rounded-xl text-xs font-bold bg-gray-100 text-gray-700">Selesai / Diambil</button>
        </div>
        <span id="dhCountLabel" class="text-[11px] font-bold text-gray-500">0 catatan</span>
      </div>
      <div id="durianHoldsList" class="space-y-2"></div>
    </div>
  </div>
</div>

<!-- MODAL 7: DAFTAR MINTA KULAKAN (STOK MENIPIS DARI STAF) -->
<div id="restockRequestModal" class="fixed inset-0 bg-black/60 z-[79] hidden flex items-center justify-center fade-in backdrop-blur-sm p-3 sm:p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-lg mx-auto overflow-hidden border border-rose-200 max-h-[88vh] flex flex-col">
    <div class="p-4 border-b bg-gradient-to-r from-rose-600 to-orange-600 text-white flex justify-between items-center flex-shrink-0">
      <div>
        <h3 class="text-sm font-extrabold flex items-center gap-1.5"><i class="fa-solid fa-clipboard-list"></i> Daftar Minta Kulakan (Stok Menipis)</h3>
        <p class="text-[11px] text-rose-100">Gantikan ketikan manual di WA — klik item untuk langsung kulakan atau salin ke WA</p>
      </div>
      <button type="button" onclick="document.getElementById('restockRequestModal').classList.add('hidden')" class="text-white/80 hover:text-white p-1" aria-label="Tutup"><i class="fa-solid fa-xmark text-lg"></i></button>
    </div>
    <div class="p-3.5 border-b bg-rose-50/50 space-y-2 text-xs flex-shrink-0">
      <label class="block font-extrabold text-rose-950"><i class="fa-solid fa-plus-circle text-rose-600 mr-1"></i> Cari &amp; Tandai Buah Stok Menipis:</label>
      <select id="reqQuickAddProdSelect" class="w-full px-3 py-2 border border-rose-200 rounded-xl bg-white font-bold outline-none"></select>
      <div class="flex gap-2">
        <input type="text" id="reqQuickAddNote" placeholder="Catatan butuh berapa (misal: 1 krat / habis sore)..." class="flex-1 min-w-0 px-3 py-2 border border-rose-200 rounded-xl bg-white text-xs outline-none">
        <button type="button" data-nf-spin="Menambah..." onclick="posOps.quickAddRestockRequest()" class="px-3.5 py-2 rounded-xl bg-rose-600 hover:bg-rose-700 text-white font-extrabold text-xs whitespace-nowrap shadow-sm"><i class="fa-solid fa-plus mr-1"></i> Tandai</button>
      </div>
    </div>
    <div class="p-4 overflow-y-auto space-y-2.5 text-xs flex-1" id="restockRequestList"></div>
    <div class="p-3.5 border-t bg-gray-50 flex flex-wrap items-center justify-between gap-2 flex-shrink-0">
      <button type="button" onclick="posOps.copyRestockRequestsWa()" class="px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white font-extrabold text-xs"><i class="fa-brands fa-whatsapp mr-1"></i> Salin List WA</button>
      <button type="button" onclick="posOps.clearAllRestockRequests()" class="px-3.5 py-2 rounded-xl bg-white border border-gray-300 text-gray-700 font-bold text-xs">Bersihkan Semua</button>
    </div>
  </div>
</div>

<!-- MODAL 8: BOTTOM SHEET MENU STOK TERKELOMPOK (OPSI 1 — BERSIH & RINGKAS) -->
<div id="stockActionsSheetModal" data-nf-swipe-close="1" class="nf-mode-quicksheet fixed inset-0 bg-black/55 z-[77] hidden flex items-end sm:items-center justify-center sm:p-4" onclick="if(event.target===this)posOps.closeStockActionsSheet()">
  <div data-nf-sheet="1" class="bg-white shadow-2xl w-full sm:max-w-lg mx-auto overflow-hidden border border-slate-200/80 max-h-[88vh] flex flex-col">
    <div class="pt-2.5 px-4 pb-3 border-b border-slate-100 flex items-center justify-between gap-3 flex-shrink-0">
      <div class="min-w-0">
        <h3 class="text-sm sm:text-base font-extrabold text-slate-900">Menu Stok &amp; Operasional</h3>
        <p class="text-[11px] text-slate-500">Pilih aktivitas harga, stok non-kasir, atau produksi</p>
      </div>
      <button type="button" onclick="posOps.closeStockActionsSheet()" aria-label="Tutup" class="w-8 h-8 rounded-full bg-slate-100 hover:bg-slate-200 text-slate-500 flex items-center justify-center flex-shrink-0"><i class="fa-solid fa-xmark text-sm"></i></button>
    </div>
    <div class="p-4 overflow-y-auto space-y-4 text-xs flex-1">
      <!-- GRUP 1: BELANJA & HARGA -->
      <div class="space-y-2">
        <div class="text-[10.5px] font-black uppercase tracking-wider text-slate-400 px-1">Belanja &amp; Harga</div>
        <div class="space-y-1.5">
          <button type="button" onclick="posOps.closeStockActionsSheet(); posOps.openQuickPricelistModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-emerald-100 text-emerald-700"><i class="fa-solid fa-tags"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs">Daftar Harga Cepat (1 Layar)</span>
              <span class="block text-[11px] text-slate-500 truncate">Cek cepat harga Umum, Reseller, Karyawan &amp; batch</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" id="btnToggleQuickPrice" onclick="posOps.closeStockActionsSheet(); app.toggleQuickPriceEditMode();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-amber-100 text-amber-700"><i class="fa-solid fa-bolt"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs" id="lblQuickPriceBtn">Edit Harga Massal</span>
              <span class="block text-[11px] text-slate-500 truncate">Ubah harga banyak buah sekaligus langsung di tabel</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" onclick="posOps.closeStockActionsSheet(); posOps.openRestockRequestBoard();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-rose-100 text-rose-600"><i class="fa-solid fa-clipboard-list"></i></span>
            <span class="min-w-0 flex-1">
              <span class="flex items-center gap-1.5 font-extrabold text-slate-900 text-xs"><span>Daftar Minta Kulakan</span><span id="btnRestockReqBadge" class="hidden bg-rose-600 text-white text-[9.5px] font-black px-1.5 py-0.5 rounded-full nf-num"></span></span>
              <span class="block text-[11px] text-slate-500 truncate">Catat &amp; pantau buah yang stoknya mulai menipis</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" id="btnStockOpenSuppliers" onclick="posOps.closeStockActionsSheet(); app.switchAdminTab('pengaturan'); app.switchSettingsGroup('supplier','supplierlist',true);" class="hidden nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-orange-100 text-orange-700"><i class="fa-solid fa-truck-field"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs">Data Supplier &amp; Petani</span>
              <span class="block text-[11px] text-slate-500 truncate">Kelola nama &amp; kontak agen buah langganan</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
        </div>
      </div>

      <!-- GRUP 2: STOK NON-KASIR & EVENT -->
      <div class="space-y-2">
        <div class="text-[10.5px] font-black uppercase tracking-wider text-slate-400 px-1">Stok Non-Kasir &amp; Event</div>
        <div class="space-y-1.5">
          <button type="button" onclick="posOps.closeStockActionsSheet(); posOps.openCfdModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-teal-100 text-teal-700"><i class="fa-solid fa-store"></i></span>
            <span class="min-w-0 flex-1">
              <span class="flex items-center gap-1.5 font-extrabold text-slate-900 text-xs"><span>Event CFD (Berangkat / Pulang)</span><span id="btnCfdActiveBadge" class="hidden bg-amber-400 text-slate-950 text-[9.5px] font-black px-1.5 py-0.5 rounded-full"></span></span>
              <span class="block text-[11px] text-slate-500 truncate">Pisah stok ke CFD &amp; hitung sisa pulang otomatis</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" onclick="posOps.closeStockActionsSheet(); posOps.openDurianHoldsModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-amber-100 text-amber-800"><i class="fa-solid fa-box-archive"></i></span>
            <span class="min-w-0 flex-1">
              <span class="flex items-center gap-1.5 font-extrabold text-slate-900 text-xs"><span>Durian Titip &amp; Retur Garansi</span><span id="btnDurianHoldBadge" class="hidden bg-amber-600 text-white text-[9.5px] font-black px-1.5 py-0.5 rounded-full nf-num"></span></span>
              <span class="block text-[11px] text-slate-500 truncate">Keep matang &amp; garansi tukar durian lintas shift</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" onclick="posOps.closeStockActionsSheet(); posOps.openPriveTakeModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-purple-100 text-purple-700"><i class="fa-solid fa-house-user"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs">Ambil ke Rumah / Prive Owner</span>
              <span class="block text-[11px] text-slate-500 truncate">Potong stok fisik tanpa masuk omset kasir</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
        </div>
      </div>

      <!-- GRUP 3: PRODUKSI & LABEL -->
      <div class="space-y-2 pb-2">
        <div class="text-[10.5px] font-black uppercase tracking-wider text-slate-400 px-1">Produksi &amp; Label</div>
        <div class="space-y-1.5">
          <button type="button" onclick="posOps.closeStockActionsSheet(); app.openJuiceModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-green-100 text-green-700"><i class="fa-solid fa-blender"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs">Buat Jus Buah Segar</span>
              <span class="block text-[11px] text-slate-500 truncate">Olah stok buah jadi cup jus &amp; saran harga</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" onclick="posOps.closeStockActionsSheet(); app.openParcelModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-indigo-100 text-indigo-700"><i class="fa-solid fa-gift"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs">Rakit Parsel &amp; Paket</span>
              <span class="block text-[11px] text-slate-500 truncate">Rakit parsel buah &amp; otomatis potong bahan</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
          <button type="button" onclick="posOps.closeStockActionsSheet(); app.openBatchLabelModal();" class="nf-stock-sheet-item">
            <span class="nf-stock-sheet-ico bg-slate-100 text-slate-700"><i class="fa-solid fa-barcode"></i></span>
            <span class="min-w-0 flex-1">
              <span class="block font-extrabold text-slate-900 text-xs">Cetak Label Harga / Barcode</span>
              <span class="block text-[11px] text-slate-500 truncate">Cetak stiker rak &amp; barcode banyak buah sekaligus</span>
            </span>
            <i class="fa-solid fa-chevron-right text-[11px] text-slate-400"></i>
          </button>
        </div>
      </div>
    </div>
  </div>
</div>

<!-- MODAL 9: PRATINJAU & CETAK NOTA RESMI A4 (PO PARSEL & TRANSAKSI KASIR — v161.4) -->
<div id="officialInvoicePreviewModal" class="fixed inset-0 bg-black/60 z-[96] hidden flex items-center justify-center p-2 sm:p-4" onclick="if(event.target===this)this.classList.add('hidden')">
  <div class="bg-white rounded-3xl shadow-2xl w-full max-w-3xl mx-auto overflow-hidden border border-slate-200 h-[90vh] flex flex-col">
    <div class="px-4 py-3 border-b bg-gradient-to-r from-[#3f7a20] to-emerald-700 text-white flex items-center justify-between gap-2 flex-shrink-0">
      <div class="min-w-0">
        <h3 class="text-sm sm:text-base font-extrabold flex items-center gap-1.5 truncate"><i class="fa-solid fa-file-invoice"></i> <span id="officialInvModalTitle">Pratinjau Nota Resmi A4</span></h3>
        <p class="text-[11px] text-emerald-100 truncate">Berlogo resmi NutriFresh • Siap cetak A4 atau simpan PDF</p>
      </div>
      <button type="button" onclick="document.getElementById('officialInvoicePreviewModal').classList.add('hidden')" aria-label="Tutup" class="w-8 h-8 rounded-full bg-white/15 hover:bg-white/25 text-white flex items-center justify-center flex-shrink-0"><i class="fa-solid fa-xmark"></i></button>
    </div>
    <div class="flex-1 bg-slate-100 overflow-hidden">
      <iframe id="officialInvPreviewFrame" title="Pratinjau Nota Resmi A4" class="w-full h-full border-0 bg-slate-100"></iframe>
    </div>
    <div class="p-3 sm:p-4 border-t bg-white flex items-center justify-between gap-2 flex-shrink-0">
      <button type="button" onclick="document.getElementById('officialInvoicePreviewModal').classList.add('hidden')" class="px-4 py-2.5 rounded-xl bg-gray-100 hover:bg-gray-200 text-gray-700 font-bold text-xs">Tutup</button>
      <button type="button" onclick="posOps.executeOfficialInvoicePrint()" class="px-5 py-2.5 rounded-xl bg-nutri-green hover:bg-nutri-dark text-white font-extrabold text-xs shadow flex items-center gap-1.5"><i class="fa-solid fa-print"></i> <span>Cetak / Simpan PDF (A4)</span></button>
    </div>
  </div>
</div>
        `;
        document.body.appendChild(wrap);
    }

    // =========================================================================
    // 1B. BOTTOM SHEET MENU STOK & UNIVERSAL SEARCHABLE FRUIT PICKER (v161.2)
    // =========================================================================
    function openStockActionsSheet() {
        injectOpsModalsOnce();
        const canMgmt = typeof app.hasStoreManagementAccess === 'function' ? app.hasStoreManagementAccess() : !!app.state.isOwnerUnlocked;
        document.getElementById('btnToggleQuickPrice')?.classList.toggle('hidden', !canMgmt);
        document.getElementById('btnStockOpenSuppliers')?.classList.toggle('hidden', !canMgmt);
        updateBadgesAndWidgets();
        const modal = document.getElementById('stockActionsSheetModal');
        if (modal) modal.classList.remove('hidden');
    }

    function closeOpsModal(idOrEl) {
        const modal = typeof idOrEl === 'string' ? document.getElementById(idOrEl) : idOrEl;
        if (!modal || modal.classList.contains('hidden')) return;
        if (window.nfMotion && typeof window.nfMotion.closeModal === 'function') {
            window.nfMotion.closeModal(modal);
        } else {
            modal.classList.add('hidden');
        }
    }

    function closeStockActionsSheet() {
        closeOpsModal('stockActionsSheetModal');
    }

    const fruitPickerRegistry = new Map();
    let fruitPickerOutsideBound = false;

    function ensureFruitPickerOutsideClick() {
        if (fruitPickerOutsideBound) return;
        fruitPickerOutsideBound = true;
        document.addEventListener('click', (e) => {
            fruitPickerRegistry.forEach((inst) => {
                if (!inst.wrap || !inst.wrap.isConnected) return;
                if (!inst.wrap.contains(e.target)) {
                    inst.closeList();
                }
            });
        });
    }

    /**
     * Ubah <select> produk/buah apa pun menjadi Pemilih Buah dengan Pencarian Instan.
     * Tetap sinkron 100% dengan <select> asli (value + onchange event) agar form lain aman.
     */
    function bindFruitPicker(selectId, opts = {}) {
        const sel = document.getElementById(selectId);
        if (!sel) return null;
        ensureFruitPickerOutsideClick();

        let inst = fruitPickerRegistry.get(selectId);
        if (!inst || !inst.wrap || !inst.wrap.isConnected) {
            sel.classList.add('hidden');
            const wrap = document.createElement('div');
            wrap.className = 'nf-fp-wrap';
            wrap.dataset.nfFpFor = selectId;
            wrap.innerHTML = `
              <div class="nf-fp-trigger-row">
                <div class="nf-fp-search-box">
                  <i class="fa-solid fa-magnifying-glass absolute left-3 top-1/2 -translate-y-1/2 text-slate-400 text-[11px] pointer-events-none"></i>
                  <input type="search" autocomplete="off" class="nf-fp-search-input" placeholder="${esc(opts.placeholder || 'Ketik nama buah, kategori, atau PLU...')}">
                  <button type="button" class="nf-fp-clear hidden absolute right-2 top-1/2 -translate-y-1/2 w-5 h-5 rounded-full bg-slate-200/80 text-slate-600 hover:text-slate-900 flex items-center justify-center text-[10px]" aria-label="Hapus pencarian"><i class="fa-solid fa-xmark"></i></button>
                </div>
              </div>
              <div class="nf-fp-selected-pill hidden" role="button" tabindex="0">
                <span class="nf-fp-sel-text font-extrabold truncate"></span>
                <span class="text-[10.5px] font-bold opacity-80 flex items-center gap-1 flex-shrink-0"><span class="nf-fp-sel-stock"></span> <i class="fa-solid fa-chevron-down text-[9px]"></i></span>
              </div>
              <div class="nf-fp-dropdown hidden">
                <div class="nf-fp-dropdown-head">
                  <span class="nf-fp-count">0 buah</span>
                  <button type="button" class="nf-fp-close-btn text-slate-500 hover:text-slate-800 font-bold">Tutup</button>
                </div>
                <div class="nf-fp-list"></div>
              </div>
            `;
            sel.parentNode.insertBefore(wrap, sel);

            const searchInp = wrap.querySelector('.nf-fp-search-input');
            const clearBtn = wrap.querySelector('.nf-fp-clear');
            const selPill = wrap.querySelector('.nf-fp-selected-pill');
            const selText = wrap.querySelector('.nf-fp-sel-text');
            const selStock = wrap.querySelector('.nf-fp-sel-stock');
            const dropdown = wrap.querySelector('.nf-fp-dropdown');
            const countEl = wrap.querySelector('.nf-fp-count');
            const closeBtn = wrap.querySelector('.nf-fp-close-btn');
            const listEl = wrap.querySelector('.nf-fp-list');

            inst = {
                selectId, sel, wrap, searchInp, clearBtn, selPill, selText, selStock, dropdown, countEl, listEl,
                items: [],
                opts,
                isOpen: false,
                openList() {
                    this.isOpen = true;
                    this.dropdown.classList.remove('hidden');
                    this.renderList();
                },
                closeList() {
                    this.isOpen = false;
                    this.dropdown.classList.add('hidden');
                },
                syncSelectedPill() {
                    const curVal = this.sel.value;
                    const found = this.items.find(x => String(x.id) === String(curVal));
                    if (found) {
                        this.selText.textContent = `✓ ${found.name}`;
                        this.selStock.textContent = found.meta || '';
                        this.selPill.classList.remove('hidden');
                    } else {
                        this.selPill.classList.add('hidden');
                    }
                },
                pickItem(id) {
                    this.sel.value = id;
                    this.searchInp.value = '';
                    this.clearBtn.classList.add('hidden');
                    this.syncSelectedPill();
                    this.closeList();
                    this.sel.dispatchEvent(new Event('change', { bubbles: true }));
                    if (typeof this.opts.onPick === 'function') {
                        const found = this.items.find(x => String(x.id) === String(id));
                        this.opts.onPick(found || null, id);
                    }
                },
                renderList() {
                    const rawQ = (this.searchInp.value || '').trim().toLowerCase();
                    const tokens = rawQ ? rawQ.split(/\s+/).filter(Boolean) : [];
                    const filtered = tokens.length === 0
                        ? this.items
                        : this.items.filter(it => {
                            const hay = `${it.name || ''} ${it.category || ''} ${it.barcode || ''} ${it.meta || ''}`.toLowerCase();
                            return tokens.every(tk => hay.includes(tk));
                        }).sort((a, b) => {
                            const an = String(a.name || '').toLowerCase();
                            const bn = String(b.name || '').toLowerCase();
                            const as = an.startsWith(rawQ) ? 0 : (an.includes(rawQ) ? 1 : 2);
                            const bs = bn.startsWith(rawQ) ? 0 : (bn.includes(rawQ) ? 1 : 2);
                            if (as !== bs) return as - bs;
                            return an.localeCompare(bn, 'id');
                        });
                    const shown = filtered.slice(0, 60);
                    this.countEl.textContent = rawQ
                        ? `Cocok ${filtered.length} dari ${this.items.length} item`
                        : `Total ${this.items.length} item • Ketik untuk mencari`;
                    if (shown.length === 0) {
                        this.listEl.innerHTML = `<div class="p-4 text-center text-[11px] text-slate-400">Tidak ada buah cocok dengan "${esc(this.searchInp.value)}".</div>`;
                        return;
                    }
                    const curVal = String(this.sel.value || '');
                    this.listEl.innerHTML = shown.map(it => {
                        const active = String(it.id) === curVal;
                        return `<button type="button" data-fp-id="${esc(it.id)}" class="nf-fp-option ${active ? 'is-selected' : ''}">
                          <span class="min-w-0 flex-1">
                            <span class="block text-xs font-extrabold truncate">${active ? '✓ ' : ''}${esc(it.name)}</span>
                            <span class="block text-[10.5px] text-slate-500 truncate">${esc(it.category || 'Buah')}${it.barcode ? ` • PLU ${esc(it.barcode)}` : ''}</span>
                          </span>
                          <span class="text-right flex-shrink-0">
                            ${it.meta ? `<span class="block text-[10.5px] font-extrabold ${it.lowStock ? 'text-rose-600' : 'text-emerald-700'} nf-num">${esc(it.meta)}</span>` : ''}
                            ${it.priceText ? `<span class="block text-[10px] text-slate-500 nf-num">${esc(it.priceText)}</span>` : ''}
                          </span>
                        </button>`;
                    }).join('');
                }
            };

            searchInp.addEventListener('focus', () => inst.openList());
            searchInp.addEventListener('input', () => {
                clearBtn.classList.toggle('hidden', !searchInp.value);
                if (!inst.isOpen) inst.openList();
                else inst.renderList();
            });
            searchInp.addEventListener('keydown', (ev) => {
                if (ev.key === 'Enter') {
                    ev.preventDefault();
                    const firstBtn = listEl.querySelector('.nf-fp-option[data-fp-id]');
                    if (firstBtn) inst.pickItem(firstBtn.getAttribute('data-fp-id'));
                } else if (ev.key === 'Escape') {
                    inst.closeList();
                    searchInp.blur();
                }
            });
            clearBtn.addEventListener('click', (ev) => {
                ev.stopPropagation();
                searchInp.value = '';
                clearBtn.classList.add('hidden');
                inst.openList();
                searchInp.focus();
            });
            closeBtn.addEventListener('click', (ev) => {
                ev.stopPropagation();
                inst.closeList();
            });
            selPill.addEventListener('click', (ev) => {
                ev.stopPropagation();
                if (inst.isOpen) inst.closeList();
                else { inst.openList(); searchInp.focus(); }
            });
            listEl.addEventListener('click', (ev) => {
                const btn = ev.target && ev.target.closest ? ev.target.closest('.nf-fp-option[data-fp-id]') : null;
                if (btn) {
                    ev.stopPropagation();
                    inst.pickItem(btn.getAttribute('data-fp-id'));
                }
            });
            fruitPickerRegistry.set(selectId, inst);
        }

        inst.opts = { ...inst.opts, ...opts };
        if (opts.placeholder) inst.searchInp.placeholder = opts.placeholder;

        // Build structured items from opts.products OR fall back to native <option> tags
        if (Array.isArray(opts.products)) {
            inst.items = opts.products.map(p => ({
                id: p.id,
                name: p.name || '-',
                category: p.category || '',
                barcode: p.barcode || '',
                meta: `Stok: ${app.formatStockDisplay(p.stock, p.unit)}`,
                priceText: p.price ? rp(p.price) : '',
                lowStock: Number(p.stock) <= 0 || (typeof app.isProductCriticalStock === 'function' && app.isProductCriticalStock(p)),
                raw: p
            }));
        } else {
            inst.items = Array.from(sel.options)
                .filter(o => o.value !== '')
                .map(o => ({ id: o.value, name: o.textContent.trim(), category: '', barcode: '', meta: '', priceText: '', lowStock: false }));
        }
        inst.searchInp.value = '';
        inst.clearBtn.classList.add('hidden');
        inst.closeList();
        inst.syncSelectedPill();
        return inst;
    }

    // =========================================================================
    // 2. CLOUD LISTENERS (nf_cfd_sessions & nf_durian_holds)
    // =========================================================================
    function bindCloudListeners() {
        const db = getDb();
        const appId = getAppId();
        if (!db || app.state.isOfflineMode) return [];
        const unsubs = [];
        try {
            const uCfd = onSnapshot(
                query(collection(db, 'artifacts', appId, 'public', 'data', 'cfd_sessions'), orderBy('eventDate', 'desc'), limit(40)),
                (s) => {
                    app.state.cfdSessions = s.docs.map(d => ({ id: d.id, ...d.data() }));
                    updateBadgesAndWidgets();
                    if (!document.getElementById('cfdEventModal')?.classList.contains('hidden')) renderCfdModal();
                    if (app.state.currentAdminTab === 'laporan') renderReportExtras();
                },
                (err) => console.warn('[OPS] cfd_sessions listener:', err?.message || err)
            );
            unsubs.push(uCfd);
        } catch (_) {}

        try {
            const uDh = onSnapshot(
                query(collection(db, 'artifacts', appId, 'public', 'data', 'durian_holds'), limit(120)),
                (s) => {
                    app.state.durianHolds = s.docs.map(d => ({ id: d.id, ...d.data() }))
                        .sort((a, b) => String(b.updatedAt || b.createdAt || '').localeCompare(String(a.updatedAt || a.createdAt || '')));
                    updateBadgesAndWidgets();
                    if (!document.getElementById('durianHoldsModal')?.classList.contains('hidden')) renderDurianHoldsList();
                },
                (err) => console.warn('[OPS] durian_holds listener:', err?.message || err)
            );
            unsubs.push(uDh);
        } catch (_) {}
        return unsubs;
    }

    // =========================================================================
    // 3. TAHAP 1: REKAP DURIAN, QRIS VERIFIKASI, PIUTANG, PRIVE & PRICELIST
    // =========================================================================
    function renderDurianRecapWidget(targetElId, transactions, sinceDate = null, titlePrefix = 'Rekap Khusus Nutri Durian', opts = {}) {
        const el = document.getElementById(targetElId);
        if (!el) return;
        const { showDownload = false } = opts || {};
        const rec = computeDurianRecap(transactions, sinceDate);
        const weightTxt = rec.totalGram > 0 ? `${(rec.totalGram / 1000).toFixed(2).replace(/\.?0+$/, '')} Kg` : '';
        const countParts = Object.entries(rec.unitTotals || {})
            .filter(([u, q]) => u !== 'Gram' && q > 0)
            .map(([u, q]) => `${Number(q).toLocaleString('id-ID')} ${u}`);
        const qtySummary = [weightTxt, ...countParts].filter(Boolean).join(' + ') || '0 terjual';
        const mixNote = rec.mixedTxCount > 0 ? ` (${rec.mixedTxCount} nota campur dipisahkan)` : '';
        const isOwner = !!app.state.isOwnerUnlocked;

        el.innerHTML = `
          <div class="bg-gradient-to-br from-amber-50 via-yellow-50/70 to-white border border-amber-300/90 rounded-2xl p-3.5 shadow-sm">
            <div class="flex flex-wrap items-center justify-between gap-2 mb-2.5">
              <div class="flex items-center gap-2">
                <span class="w-8 h-8 rounded-xl bg-amber-500 text-white flex items-center justify-center shadow-sm flex-shrink-0"><i class="fa-solid fa-crown"></i></span>
                <div>
                  <h4 class="text-xs font-black text-amber-950 uppercase tracking-wide">${esc(titlePrefix)}</h4>
                  <p class="text-[10.5px] text-amber-800 font-semibold">${rec.txCount} nota${esc(mixNote)} • ${esc(qtySummary)} • Murni item durian</p>
                </div>
              </div>
              <div class="flex flex-wrap items-center gap-2">
                <div class="text-right">
                  <span class="text-base md:text-lg font-black text-amber-900 nf-num block leading-tight">${rp(rec.totalOmset)}</span>
                  ${isOwner && rec.txCount > 0 ? `<span class="text-[10px] font-extrabold text-emerald-700 block nf-num">Est. Laba: ${rp(rec.totalProfit)}</span>` : ''}
                </div>
                ${showDownload ? `
                <div class="flex items-center gap-1.5">
                  <button type="button" onclick="window.posOps?.jumpToDurianSalesTable()" class="px-2.5 py-1.5 rounded-xl bg-white hover:bg-amber-100 text-amber-900 border border-amber-300 font-extrabold text-[11px] transition whitespace-nowrap"><i class="fa-solid fa-filter mr-1"></i>Nota Murni</button>
                  <button type="button" id="btnDownloadDurianReport" onclick="window.posOps?.exportDurianReportExcel()" class="px-3 py-1.5 rounded-xl bg-amber-600 hover:bg-amber-700 text-white font-extrabold text-[11px] shadow-sm transition whitespace-nowrap inline-flex items-center gap-1"><i class="fa-solid fa-file-arrow-down"></i><span>Unduh Durian (.xlsx)</span></button>
                </div>` : ''}
              </div>
            </div>
            <div class="grid grid-cols-2 sm:grid-cols-4 gap-2 text-center">
              <div class="bg-white/90 border border-amber-200 rounded-xl p-2">
                <span class="text-[10px] font-bold text-gray-500 block">Tunai Durian</span>
                <span class="text-xs font-black text-emerald-700 nf-num">${rp(rec.cashOmset)}</span>
              </div>
              <div class="bg-white/90 border border-amber-200 rounded-xl p-2">
                <span class="text-[10px] font-bold text-gray-500 block">QRIS Durian</span>
                <span class="text-xs font-black text-blue-700 nf-num">${rp(rec.qrisOmset)}</span>
              </div>
              <div class="bg-white/90 border border-amber-200 rounded-xl p-2">
                <span class="text-[10px] font-bold text-gray-500 block">Transfer / EDC</span>
                <span class="text-xs font-black text-slate-800 nf-num">${rp(rec.transferOmset)}</span>
              </div>
              <div class="bg-white/90 border border-amber-200 rounded-xl p-2">
                <span class="text-[10px] font-bold text-gray-500 block">Piutang Durian</span>
                <span class="text-xs font-black ${rec.piutangOmset > 0 ? 'text-red-600' : 'text-gray-400'} nf-num">${rp(rec.piutangOmset)}</span>
              </div>
            </div>
            ${rec.items.length > 0 ? `<div class="mt-2 pt-2 border-t border-amber-200/70 flex flex-wrap gap-1.5">${rec.items.slice(0, 8).map(it => `<span class="text-[10px] font-bold px-2 py-0.5 rounded-full bg-amber-100/90 text-amber-950">${esc(it.name)}: ${app.formatStockDisplay(it.qty, it.unit)} (${rp(it.revenue)})</span>`).join('')}${rec.items.length > 8 ? `<span class="text-[10px] font-bold px-2 py-0.5 rounded-full bg-white text-amber-800 border border-amber-200">+${rec.items.length - 8} varian di Excel</span>` : ''}</div>` : ''}
          </div>
        `;
    }

    function jumpToDurianSalesTable() {
        app.switchReportSubTab('penjualan');
        setReportQuickFilter('DURIAN');
        setTimeout(() => {
            document.getElementById('reportSubContent-penjualan')?.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
        }, 60);
    }

    async function exportDurianReportExcel() {
        const isStrictOwner = !!app.state.isOwnerUnlocked;
        const canRep = isStrictOwner || app.hasStoreManagementAccess() || app.getAllowedTabsForCurrentStaff().includes('laporan');
        const periodTx = (app.state.transactions || []).filter(t =>
            t && t.status !== 'cancelled' && app.filterDateByPeriod(t.date)
            && (canRep || t.cashier === app.state.currentCashier)
        );
        const periodWaste = (app.state.wasteLogs || []).filter(w => w && w.status !== 'voided' && app.filterDateByPeriod(w.date));
        const periodHolds = (app.state.durianHolds || []).filter(h => !h.createdAt || app.filterDateByPeriod(h.createdAt));

        const periodLabel = `${String(app.state.reportPeriod || 'today').toUpperCase()}${canRep ? '' : ' (Kasir: ' + (app.state.currentCashier || 'Aktif') + ')'}`;
        const { summaryRows, itemRows, skuRows, holdRows } = buildDurianExportSheets(periodTx, {
            periodLabel,
            includeCost: isStrictOwner,
            wasteLogs: periodWaste,
            durianHolds: periodHolds,
            formatDate: (d) => app.formatDate(d),
            formatStockDisplay: (q, u) => app.formatStockDisplay(q, u)
        });

        const btn = document.getElementById('btnDownloadDurianReport');
        const prevTxt = btn ? btn.innerHTML : '';
        if (btn) { btn.disabled = true; btn.innerHTML = '<i class="fa-solid fa-spinner fa-spin"></i><span>Menyiapkan...</span>'; }
        const dateTag = app.getTodayDateStr();
        const baseName = `Laporan_Nutri_Durian_${app.state.reportPeriod || 'today'}_${dateTag}`;

        try {
            if (typeof ensureXlsxLoaded === 'function') {
                await ensureXlsxLoaded();
            }
            if (typeof XLSX !== 'undefined' && XLSX && XLSX.utils && XLSX.write && typeof downloadBlobSmart === 'function') {
                const wb = XLSX.utils.book_new();
                const makeSheet = (rows, headers, curCols, name) => {
                    const ws = rows.length > 0 ? XLSX.utils.json_to_sheet(rows) : XLSX.utils.aoa_to_sheet([headers]);
                    app.styleExcelWorksheet(ws, curCols);
                    XLSX.utils.book_append_sheet(wb, ws, name);
                };
                makeSheet(summaryRows, ['Indikator Laporan Durian', 'Keterangan / Nilai'], [1], 'Ringkasan_Durian');
                const itemHeaders = isStrictOwner
                    ? ['No', 'Waktu', 'ID Nota', 'Kasir', 'Pelanggan', 'Mode Pembeli', 'Metode Bayar', 'Status Pemisahan', 'Nama Item Durian', 'Qty / Berat', 'Harga Satuan (Rp)', 'Tipe Harga', 'Diskon Item (Rp)', 'Omset Durian Murni (Rp)', 'HPP Durian (Rp)', 'Laba Kotor Durian (Rp)', 'Total Nota Asli (Info Campur)']
                    : ['No', 'Waktu', 'ID Nota', 'Kasir', 'Pelanggan', 'Mode Pembeli', 'Metode Bayar', 'Status Pemisahan', 'Nama Item Durian', 'Qty / Berat', 'Harga Satuan (Rp)', 'Tipe Harga', 'Diskon Item (Rp)', 'Omset Durian Murni (Rp)', 'Total Nota Asli (Info Campur)'];
                const itemCurCols = isStrictOwner ? [10, 12, 13, 14, 15, 16] : [10, 12, 13, 14];
                makeSheet(itemRows, itemHeaders, itemCurCols, 'Penjualan_Durian_Murni');

                const skuHeaders = isStrictOwner
                    ? ['No', 'Produk Durian', 'Satuan', 'Total Terjual', 'Omset Durian Murni (Rp)', 'Total HPP (Rp)', 'Laba Kotor (Rp)']
                    : ['No', 'Produk Durian', 'Satuan', 'Total Terjual', 'Omset Durian Murni (Rp)'];
                const skuCurCols = isStrictOwner ? [4, 5, 6] : [4];
                makeSheet(skuRows, skuHeaders, skuCurCols, 'Rekap_Per_Produk');

                if (holdRows.length > 0) {
                    makeSheet(holdRows, ['No', 'Tanggal', 'Tipe', 'Pelanggan', 'No. WA', 'Item Durian', 'Nominal (Rp)', 'Pembayaran', 'Status', 'Catatan'], [6], 'Keep_Retur_Garansi');
                }
                const wbOut = XLSX.write(wb, { bookType: 'xlsx', type: 'array' });
                const blob = new Blob([wbOut], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
                const dlRes = await downloadBlobSmart(blob, `${baseName}.xlsx`, { folder: 'exports', shareTitle: `${baseName}.xlsx` });
                if (dlRes && dlRes.method === 'android_external_url') {
                    app.showAlert(`Laporan Khusus Durian siap diunduh!\nFile: ${baseName}.xlsx`);
                }
                return;
            }
            // Fallback CSV jika offline dan SheetJS belum ter-cache
            const cols = itemRows.length > 0 ? Object.keys(itemRows[0]) : ['Indikator', 'Nilai'];
            const srcRows = itemRows.length > 0 ? itemRows : summaryRows;
            const csv = [cols.join(','), ...srcRows.map(r => cols.map(c => `"${String(r[c] ?? '').replace(/"/g, '""')}"`).join(','))].join('\n');
            const csvBlob = new Blob(['\uFEFF' + csv], { type: 'text/csv;charset=utf-8;' });
            if (typeof downloadBlobSmart === 'function') {
                await downloadBlobSmart(csvBlob, `${baseName}.csv`, { folder: 'exports', shareTitle: `${baseName}.csv` });
            }
        } catch (err) {
            app.showAlert('Gagal mengunduh Laporan Khusus Durian: ' + (err?.message || err));
        } finally {
            if (btn) { btn.disabled = false; btn.innerHTML = prevTxt; }
        }
    }

    let _stockFlowServerLogs = [];
    let _stockFlowServerMissingRpc = false;
    let _stockFlowServerLoadedSig = '';

    function getReportPeriodRangeIso() {
        const p = String(app.state.reportPeriod || 'today');
        const now = new Date();
        let startIso = null, endIso = null;
        if (p === 'today') {
            startIso = new Date(now.getFullYear(), now.getMonth(), now.getDate()).toISOString();
        } else if (p === '7days') {
            startIso = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 6).toISOString();
        } else if (p === 'month') {
            startIso = new Date(now.getFullYear(), now.getMonth(), 1).toISOString();
        } else if (p === 'custom' && app.state.reportDateStart && app.state.reportDateEnd) {
            startIso = new Date(app.state.reportDateStart + 'T00:00:00').toISOString();
            endIso = new Date(app.state.reportDateEnd + 'T23:59:59').toISOString();
        }
        return { period: p, startIso, endIso };
    }

    function fmtQtyMetric(gramQty, countQty) {
        const parts = [];
        if (gramQty > 0) parts.push(`${(gramQty / 1000).toLocaleString('id-ID', { maximumFractionDigits: 2 })} Kg`);
        if (countQty > 0) parts.push(`${countQty.toLocaleString('id-ID')} Pcs/Pack`);
        return parts.join(' + ') || '0';
    }

    function computeCurrentStockFlowReport() {
        return buildStockFlowReport({
            inventory: app.state.inventory || [],
            transactions: app.state.transactions || [],
            purchases: app.state.purchases || [],
            wasteLogs: app.state.wasteLogs || [],
            supplyUsages: app.state.supplyUsages || [],
            cfdSessions: app.state.cfdSessions || [],
            filterDate: (dt) => app.filterDateByPeriod(dt)
        });
    }

    function renderStockFlowTableOnly() {
        const tbody = document.getElementById('sfProductTableBody');
        const mBody = document.getElementById('sfServerLogsBody');
        if (!tbody) return;
        const { summary, productRows } = computeCurrentStockFlowReport();
        const q = (document.getElementById('sfSearchInput')?.value || '').toLowerCase().trim();
        const mode = document.getElementById('sfFilterSelect')?.value || 'moved';

        const filtered = productRows.filter((r) => {
            if (q && !String(r.name || '').toLowerCase().includes(q) && !String(r.category || '').toLowerCase().includes(q)) return false;
            if (mode === 'moved') return r.hasMove || r.currentStock < 0;
            if (mode === 'minus') return r.currentStock < 0;
            if (mode === 'in') return r.inKulak > 0;
            return true;
        });

        const kpiIn = document.getElementById('sfKpiIn');
        const kpiSold = document.getElementById('sfKpiSold');
        const kpiOther = document.getElementById('sfKpiOther');
        const kpiMinus = document.getElementById('sfKpiMinus');
        if (kpiIn) kpiIn.textContent = fmtQtyMetric(summary.inGram, summary.inCount);
        if (kpiSold) kpiSold.textContent = fmtQtyMetric(summary.soldGram, summary.soldCount);
        if (kpiOther) kpiOther.textContent = fmtQtyMetric(summary.otherOutGram, summary.otherOutCount);
        if (kpiMinus) kpiMinus.textContent = `${summary.minusSkus} Produk`;

        tbody.innerHTML = filtered.map((r) => {
            const isMinus = r.currentStock < 0;
            const netPrefix = r.netPeriod > 0 ? '+' : '';
            const netCls = r.netPeriod > 0 ? 'text-emerald-700' : (r.netPeriod < 0 ? 'text-red-600' : 'text-gray-500');
            const outWasteTot = r.outWaste + r.outOther;
            return `<tr class="hover:bg-gray-50 ${isMinus ? 'bg-rose-50/50' : ''}">
                <td class="p-3">
                    <div class="font-extrabold text-gray-900">${esc(r.name)}</div>
                    <div class="text-[10px] text-gray-500 font-semibold">${esc(r.category)}</div>
                </td>
                <td class="p-3 text-right font-extrabold nf-num ${r.inKulak > 0 ? 'text-emerald-700' : 'text-gray-400'}">${r.inKulak > 0 ? '+' + esc(app.formatStockDisplay(r.inKulak, r.unit)) : '-'}</td>
                <td class="p-3 text-right font-extrabold nf-num ${r.outSold > 0 ? 'text-blue-700' : 'text-gray-400'}">${r.outSold > 0 ? '-' + esc(app.formatStockDisplay(r.outSold, r.unit)) : '-'}</td>
                <td class="p-3 text-right font-bold nf-num ${outWasteTot > 0 ? 'text-amber-700' : 'text-gray-400'}">${outWasteTot > 0 ? '-' + esc(app.formatStockDisplay(outWasteTot, r.unit)) : '-'}</td>
                <td class="p-3 text-right font-black nf-num ${netCls}">${netPrefix}${esc(app.formatStockDisplay(r.netPeriod, r.unit))}</td>
                <td class="p-3 text-right font-black nf-num ${isMinus ? 'text-rose-700' : 'text-gray-900'}">
                    ${isMinus ? `<span class="px-2 py-0.5 rounded-full bg-rose-600 text-white text-[10px] font-black inline-block">MINUS ${esc(app.formatStockDisplay(r.currentStock, r.unit))}</span>` : esc(app.formatStockDisplay(r.currentStock, r.unit))}
                </td>
                <td class="p-3 text-center whitespace-nowrap space-x-1">
                    <button type="button" onclick="app.openStockCardModal('${escJs(r.id)}')" class="px-2 py-1 rounded-lg bg-slate-100 hover:bg-slate-200 text-slate-800 font-bold text-[10.5px]">Kartu</button>
                    <button type="button" onclick="app.openRestockModal('${escJs(r.id)}')" class="px-2 py-1 rounded-lg bg-amber-100 hover:bg-amber-200 text-amber-900 font-extrabold text-[10.5px]">+ Kulak</button>
                </td>
            </tr>`;
        }).join('') || '<tr><td colspan="7" class="p-6 text-center text-gray-400">Belum ada pergerakan buah sesuai filter ini.</td></tr>';

        if (mBody) {
            const logsFiltered = (_stockFlowServerLogs || []).filter((lg) => {
                if (!q) return true;
                return String(lg.product_name || '').toLowerCase().includes(q)
                    || String(lg.reason || '').toLowerCase().includes(q)
                    || String(lg.actor || '').toLowerCase().includes(q);
            });
            if (_stockFlowServerMissingRpc) {
                mBody.innerHTML = '<tr><td colspan="6" class="p-4 text-center text-amber-800 bg-amber-50/70 text-[11px] font-semibold">Rekap buah per produk di atas sudah aktif penuh. Untuk menampilkan log menit-per-menit (termasuk Timbang Ulang &amp; Transfer), jalankan <code>sql/migration_v164_0_negative_stock_and_stock_flow.sql</code> di Supabase SQL Editor.</td></tr>';
            } else if (logsFiltered.length === 0) {
                mBody.innerHTML = '<tr><td colspan="6" class="p-4 text-center text-gray-400">Belum ada catatan mutasi server di periode ini.</td></tr>';
            } else {
                mBody.innerHTML = logsFiltered.slice(0, 150).map((r) => {
                    const delta = Number(r.delta_qty) || 0;
                    const pos = delta >= 0;
                    const u = r.unit || 'Gram';
                    const dt = r.created_at ? app.formatDate(new Date(r.created_at)) : '-';
                    return `<tr class="hover:bg-gray-50">
                        <td class="p-2.5 font-mono text-[10.5px] text-gray-600 whitespace-nowrap">${esc(dt)}</td>
                        <td class="p-2.5 font-extrabold text-gray-900">${esc(r.product_name || r.product_id)}</td>
                        <td class="p-2.5"><div class="font-bold text-gray-800">${esc(r.reason || '-')}</div>${r.ref_id ? `<div class="text-[10px] font-mono text-gray-400">${esc(r.ref_id)}</div>` : ''}</td>
                        <td class="p-2.5 text-gray-700 font-semibold">${esc(r.actor || 'Sistem')}</td>
                        <td class="p-2.5 text-right font-black font-mono ${pos ? 'text-emerald-700' : 'text-red-600'}">${pos ? '+' : ''}${esc(app.formatStockDisplay(delta, u))}</td>
                        <td class="p-2.5 text-right font-extrabold font-mono ${Number(r.stock_after) < 0 ? 'text-rose-700' : 'text-gray-900'}">${esc(app.formatStockDisplay(r.stock_after, u))}</td>
                    </tr>`;
                }).join('');
            }
        }
    }

    async function renderStockFlowReport(forceServerFetch = false) {
        const host = document.getElementById('reportSubContent-keluarmasuk');
        if (!host) return;
        if (!host.dataset.sfInitialized) {
            host.dataset.sfInitialized = '1';
            host.innerHTML = `
              <div class="space-y-4">
                <div class="flex flex-wrap items-center justify-between gap-2 bg-teal-50/80 border border-teal-200 rounded-2xl p-3.5">
                  <div>
                    <h4 class="text-xs font-black text-teal-950 uppercase tracking-wide flex items-center gap-1.5"><i class="fa-solid fa-arrows-up-down text-teal-600"></i> Laporan Pergerakan Buah Keluar &amp; Masuk</h4>
                    <p class="text-[11px] text-teal-900 mt-0.5">Rekap total buah <strong>Masuk Kulak (+)</strong>, <strong>Terjual (−)</strong>, <strong>Rusak/Susut/CFD</strong>, dan pemantauan <strong>Stok Minus</strong>.</p>
                  </div>
                  <div class="flex items-center gap-1.5">
                    <button type="button" onclick="window.posOps?.renderStockFlowReport(true)" class="px-3 py-1.5 rounded-xl bg-white hover:bg-teal-100 text-teal-900 border border-teal-300 font-bold text-[11px]"><i class="fa-solid fa-rotate mr-1"></i>Muat Server</button>
                    <button type="button" id="btnDownloadStockFlowExcel" onclick="window.posOps?.exportStockFlowExcel()" class="px-3 py-1.5 rounded-xl bg-teal-700 hover:bg-teal-800 text-white font-extrabold text-[11px] shadow-sm inline-flex items-center gap-1"><i class="fa-solid fa-file-excel"></i><span>Unduh Keluar-Masuk (.xlsx)</span></button>
                  </div>
                </div>
                <div class="grid grid-cols-2 sm:grid-cols-4 gap-2.5 text-center">
                  <div class="bg-emerald-50/80 border border-emerald-200 p-3 rounded-2xl"><span class="text-[10.5px] font-bold text-emerald-800 block">Masuk (Kulak / Retur)</span><span id="sfKpiIn" class="text-sm md:text-base font-black text-emerald-700 mt-0.5 block nf-num">0</span></div>
                  <div class="bg-blue-50/80 border border-blue-200 p-3 rounded-2xl"><span class="text-[10.5px] font-bold text-blue-800 block">Keluar Terjual</span><span id="sfKpiSold" class="text-sm md:text-base font-black text-blue-700 mt-0.5 block nf-num">0</span></div>
                  <div class="bg-amber-50/80 border border-amber-200 p-3 rounded-2xl"><span class="text-[10.5px] font-bold text-amber-900 block">Rusak / Dapur / CFD</span><span id="sfKpiOther" class="text-sm md:text-base font-black text-amber-800 mt-0.5 block nf-num">0</span></div>
                  <div class="bg-rose-50/80 border border-rose-200 p-3 rounded-2xl"><span class="text-[10.5px] font-bold text-rose-800 block">Stok Minus (Belum Kulak)</span><span id="sfKpiMinus" class="text-sm md:text-base font-black text-rose-700 mt-0.5 block nf-num">0 Produk</span></div>
                </div>
                <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-2 bg-gray-50 p-3 rounded-2xl border border-gray-200">
                  <input type="text" id="sfSearchInput" oninput="window.posOps?.renderStockFlowTableOnly()" placeholder="Cari nama buah, keterangan, atau petugas..." class="w-full sm:w-72 px-3 py-1.5 border rounded-xl text-xs bg-white outline-none">
                  <select id="sfFilterSelect" onchange="window.posOps?.renderStockFlowTableOnly()" class="w-full sm:w-56 px-3 py-1.5 border rounded-xl text-xs bg-white font-bold outline-none">
                    <option value="moved">Yang Ada Pergerakan &amp; Minus</option>
                    <option value="minus">Khusus Stok Minus (Belum Kulak)</option>
                    <option value="in">Khusus Masuk Kulakan (+)</option>
                    <option value="all">Semua Buah Aktif</option>
                  </select>
                </div>
                <div class="overflow-x-auto border border-gray-200 rounded-2xl">
                  <table class="w-full text-left border-collapse">
                    <thead>
                      <tr class="bg-gray-100 text-gray-600 text-[11px] uppercase tracking-wider">
                        <th class="p-3 font-bold">Nama Buah</th>
                        <th class="p-3 font-bold text-right">Masuk (+)</th>
                        <th class="p-3 font-bold text-right">Terjual (−)</th>
                        <th class="p-3 font-bold text-right">Rusak / Lain (−)</th>
                        <th class="p-3 font-bold text-right">Net Periode</th>
                        <th class="p-3 font-bold text-right">Stok Saat Ini</th>
                        <th class="p-3 font-bold text-center">Aksi</th>
                      </tr>
                    </thead>
                    <tbody id="sfProductTableBody" class="divide-y divide-gray-100 text-xs"></tbody>
                  </table>
                </div>
                <div>
                  <h5 class="text-xs font-extrabold text-gray-800 uppercase tracking-wider mb-2"><i class="fa-solid fa-clock-rotate-left text-teal-600 mr-1.5"></i> Log Mutasi Keluar-Masuk Rinci (Server)</h5>
                  <div class="overflow-x-auto border border-gray-200 rounded-2xl">
                    <table class="w-full text-left border-collapse">
                      <thead>
                        <tr class="bg-slate-50 text-slate-600 text-[11px] uppercase tracking-wider">
                          <th class="p-2.5 font-bold">Waktu</th>
                          <th class="p-2.5 font-bold">Buah</th>
                          <th class="p-2.5 font-bold">Keterangan / Ref</th>
                          <th class="p-2.5 font-bold">Petugas</th>
                          <th class="p-2.5 font-bold text-right">Keluar/Masuk</th>
                          <th class="p-2.5 font-bold text-right">Saldo Akhir</th>
                        </tr>
                      </thead>
                      <tbody id="sfServerLogsBody" class="divide-y divide-gray-100 text-xs"></tbody>
                    </table>
                  </div>
                </div>
              </div>
            `;
        }
        renderStockFlowTableOnly();

        const rng = getReportPeriodRangeIso();
        const branchId = typeof getActiveBranchId === 'function' ? getActiveBranchId() : '';
        const sig = `${rng.period}|${rng.startIso || ''}|${rng.endIso || ''}|${branchId}`;
        if ((forceServerFetch || _stockFlowServerLoadedSig !== sig) && typeof getStockMovementsReportRpc === 'function' && !app.state.isOfflineMode && navigator.onLine) {
            _stockFlowServerLoadedSig = sig;
            const res = await getStockMovementsReportRpc({
                startIso: rng.startIso,
                endIso: rng.endIso,
                branchId,
                limitCount: 600
            });
            _stockFlowServerMissingRpc = !!res.missingRpc;
            _stockFlowServerLogs = Array.isArray(res.rows) ? res.rows : [];
            renderStockFlowTableOnly();
        }
    }

    async function exportStockFlowExcel() {
        const btn = document.getElementById('btnDownloadStockFlowExcel');
        const prevTxt = btn ? btn.innerHTML : '';
        if (btn) { btn.disabled = true; btn.innerHTML = '<i class="fa-solid fa-spinner fa-spin"></i><span>Menyiapkan...</span>'; }
        try {
            const { productRows } = computeCurrentStockFlowReport();
            const recapRows = productRows.filter(r => r.hasMove || r.currentStock < 0 || r.currentStock !== 0).map((r, idx) => ({
                'No': idx + 1,
                'Kategori': r.category,
                'Nama Buah': r.name,
                'Satuan Dasar': r.unit,
                'Masuk Kulak': app.formatStockDisplay(r.inKulak, r.unit),
                'Keluar Terjual': app.formatStockDisplay(r.outSold, r.unit),
                'Rusak / Susut / Lain': app.formatStockDisplay(r.outWaste + r.outOther, r.unit),
                'Selisih Net Periode': `${r.netPeriod > 0 ? '+' : ''}${app.formatStockDisplay(r.netPeriod, r.unit)}`,
                'Stok Saat Ini': app.formatStockDisplay(r.currentStock, r.unit),
                'Status': r.currentStock < 0 ? 'STOK MINUS (BELUM KULAK)' : (r.currentStock === 0 ? 'HABIS' : 'AMAN')
            }));
            const detailRows = (_stockFlowServerLogs || []).map((r, idx) => ({
                'No': idx + 1,
                'Waktu': r.created_at ? app.formatDate(new Date(r.created_at)) : '-',
                'Nama Buah': r.product_name || r.product_id,
                'Keterangan': r.reason || '-',
                'No Ref': r.ref_id || '-',
                'Petugas': r.actor || 'Sistem',
                'Sebelum': app.formatStockDisplay(r.stock_before, r.unit || 'Gram'),
                'Perubahan': `${Number(r.delta_qty) >= 0 ? '+' : ''}${app.formatStockDisplay(r.delta_qty, r.unit || 'Gram')}`,
                'Saldo Akhir': app.formatStockDisplay(r.stock_after, r.unit || 'Gram')
            }));
            const dateTag = app.getTodayDateStr();
            const baseName = `Laporan_Buah_Keluar_Masuk_${app.state.reportPeriod || 'today'}_${dateTag}`;
            if (typeof ensureXlsxLoaded === 'function') await ensureXlsxLoaded();
            if (typeof XLSX !== 'undefined' && XLSX?.utils && typeof downloadBlobSmart === 'function') {
                const wb = XLSX.utils.book_new();
                const makeSheet = (rows, headers, name) => {
                    const ws = rows.length > 0 ? XLSX.utils.json_to_sheet(rows) : XLSX.utils.aoa_to_sheet([headers]);
                    app.styleExcelWorksheet(ws, []);
                    XLSX.utils.book_append_sheet(wb, ws, name);
                };
                makeSheet(recapRows, ['No', 'Kategori', 'Nama Buah', 'Satuan Dasar', 'Masuk Kulak', 'Keluar Terjual', 'Rusak / Susut / Lain', 'Selisih Net Periode', 'Stok Saat Ini', 'Status'], 'Buah_Keluar_Masuk');
                if (detailRows.length > 0) {
                    makeSheet(detailRows, ['No', 'Waktu', 'Nama Buah', 'Keterangan', 'No Ref', 'Petugas', 'Sebelum', 'Perubahan', 'Saldo Akhir'], 'Mutasi_Rinci_Server');
                }
                const wbOut = XLSX.write(wb, { bookType: 'xlsx', type: 'array' });
                const blob = new Blob([wbOut], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
                const dlRes = await downloadBlobSmart(blob, `${baseName}.xlsx`, { folder: 'exports', shareTitle: `${baseName}.xlsx` });
                if (dlRes && dlRes.method === 'android_external_url') {
                    app.showAlert(`Laporan Buah Keluar-Masuk siap diunduh!\nFile: ${baseName}.xlsx`);
                }
                return;
            }
        } catch (err) {
            app.showAlert('Gagal mengunduh Laporan Buah Keluar-Masuk: ' + (err?.message || err));
        } finally {
            if (btn) { btn.disabled = false; btn.innerHTML = prevTxt; }
        }
    }

    function renderReportExtras() {
        const isStrictOwner = !!app.state.isOwnerUnlocked;
        const canViewRep = isStrictOwner || app.hasStoreManagementAccess() || app.getAllowedTabsForCurrentStaff().includes('laporan');
        const fTx = (app.state.transactions || []).filter(t => app.filterDateByPeriod(t.date) && (canViewRep || t.cashier === app.state.currentCashier));
        renderDurianRecapWidget('posDurianRecapContainer', fTx, null, canViewRep ? 'Rekap Khusus Nutri Durian (Periode Aktif)' : 'Rekap Khusus Nutri Durian (Shift / Hari Ini)', { showDownload: true });
        if (canViewRep && app.state.currentReportSubTab === 'keluarmasuk') {
            renderStockFlowReport(false);
        }

        // Kartu Ringkasan Event CFD di Laporan
        const cfdBox = document.getElementById('posCfdRecapContainer');
        if (cfdBox) {
            const periodCfd = (app.state.cfdSessions || []).filter(s => s.status === 'closed' && app.filterDateByPeriod(s.closedAt || s.eventDate));
            const activeCfd = (app.state.cfdSessions || []).find(s => s.status === 'active');
            if (periodCfd.length === 0 && !activeCfd) {
                cfdBox.classList.add('hidden');
            } else {
                const cashSum = periodCfd.reduce((s, x) => s + (Number(x.cashTotal) || 0), 0);
                const qrisSum = periodCfd.reduce((s, x) => s + (Number(x.qrisTotal) || 0), 0);
                const expSum = periodCfd.reduce((s, x) => s + (Number(x.expenseTotal) || 0), 0);
                const profitSum = periodCfd.reduce((s, x) => s + (Number(x.netProfit) || 0), 0);
                cfdBox.classList.remove('hidden');
                cfdBox.innerHTML = `
                  <div class="bg-gradient-to-br from-teal-50 via-emerald-50/60 to-white border border-teal-300 rounded-2xl p-3.5 shadow-sm">
                    <div class="flex flex-wrap items-center justify-between gap-2 mb-2">
                      <div class="flex items-center gap-2">
                        <span class="w-8 h-8 rounded-xl bg-teal-600 text-white flex items-center justify-center"><i class="fa-solid fa-store"></i></span>
                        <div>
                          <h4 class="text-xs font-black text-teal-950 uppercase tracking-wide">Rekap Event CFD (Terpisah dari Toko)</h4>
                          <p class="text-[10.5px] text-teal-800 font-semibold">${periodCfd.length} event selesai${activeCfd ? ` • 1 event sedang aktif (${esc(activeCfd.title)})` : ''}</p>
                        </div>
                      </div>
                      <button type="button" onclick="posOps.openCfdModal()" class="px-3 py-1.5 rounded-xl bg-teal-700 hover:bg-teal-800 text-white font-extrabold text-[11px]">Buka Event CFD</button>
                    </div>
                    <div class="grid grid-cols-2 sm:grid-cols-4 gap-2 text-center">
                      <div class="bg-white border border-teal-200 rounded-xl p-2"><span class="text-[10px] font-bold text-gray-500 block">Tunai CFD</span><span class="text-xs font-black text-emerald-700 nf-num">${rp(cashSum)}</span></div>
                      <div class="bg-white border border-teal-200 rounded-xl p-2"><span class="text-[10px] font-bold text-gray-500 block">QRIS CFD</span><span class="text-xs font-black text-blue-700 nf-num">${rp(qrisSum)}</span></div>
                      <div class="bg-white border border-teal-200 rounded-xl p-2"><span class="text-[10px] font-bold text-gray-500 block">Biaya Lapangan</span><span class="text-xs font-black text-amber-700 nf-num">${rp(expSum)}</span></div>
                      <div class="bg-white border border-teal-200 rounded-xl p-2 owner-only-col ${app.state.isOwnerUnlocked ? '' : 'hidden'}"><span class="text-[10px] font-bold text-gray-500 block">Est. Laba CFD</span><span class="text-xs font-black text-teal-800 nf-num">${rp(profitSum)}</span></div>
                    </div>
                  </div>
                `;
            }
        }

        // Hitung badge filter cepat penjualan (QRIS belum dicek, Piutang belum lunas, Durian)
        const unvCount = fTx.filter(t => t.status !== 'cancelled' && (t.paymentMethod === 'QRIS' || (t.paymentMethod === 'Split' && Number(t.splitPayments?.qris || 0) > 0)) && !t.qrisVerified).length;
        const piuCount = fTx.filter(t => t.status !== 'cancelled' && t.paymentMethod === 'Piutang' && t.piutangStatus !== 'lunas').length;
        const durCount = fTx.filter(t => t.status !== 'cancelled' && (t.items || []).some(isDurianItem)).length;
        const bUnv = document.getElementById('repQFilterBadge-UNVERIFIED_QRIS');
        const bPiu = document.getElementById('repQFilterBadge-PIUTANG');
        const bDur = document.getElementById('repQFilterBadge-DURIAN');
        if (bUnv) bUnv.textContent = unvCount > 0 ? `(${unvCount})` : '';
        if (bPiu) bPiu.textContent = piuCount > 0 ? `(${piuCount})` : '';
        if (bDur) bDur.textContent = durCount > 0 ? `(${durCount})` : '';
    }

    function setReportQuickFilter(code) {
        app.state.reportQuickFilter = code || 'ALL';
        ['ALL', 'UNVERIFIED_QRIS', 'PIUTANG', 'DURIAN'].forEach(k => {
            const btn = document.getElementById(`repQFilter-${k}`);
            if (!btn) return;
            const active = k === app.state.reportQuickFilter;
            btn.className = active
                ? 'px-2.5 py-1 rounded-full text-[11px] font-extrabold bg-nutri-green text-white shadow-sm transition'
                : 'px-2.5 py-1 rounded-full text-[11px] font-bold bg-white border border-gray-200 text-gray-700 hover:bg-gray-100 transition';
        });
        app.renderReports();
    }

    async function toggleQrisVerified(txId) {
        const tx = (app.state.transactions || []).find(t => t.id === txId);
        if (!tx) return;
        const nextVal = !tx.qrisVerified;
        tx.qrisVerified = nextVal;
        tx.qrisVerifiedBy = nextVal ? (app.state.currentCashier || 'Petugas') : '';
        tx.qrisVerifiedAt = nextVal ? new Date().toISOString() : null;
        if (app.state.isOfflineMode) {
            app.saveOfflineState();
        } else if (getUser() && getDb()) {
            await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'transactions', tx.id), tx, { merge: true });
        }
        app.renderReports();
    }

    function openSettlePiutangModal(txId) {
        injectOpsModalsOnce();
        const tx = (app.state.transactions || []).find(t => t.id === txId);
        if (!tx) return;
        document.getElementById('settlePiutangTxId').value = tx.id;
        document.getElementById('settlePiutangSummary').textContent = `${tx.id} • ${tx.customerName || 'Pelanggan'}`;
        document.getElementById('settlePiutangAmount').textContent = rp(tx.total);
        document.getElementById('settlePiutangMethod').value = 'Transfer';
        document.getElementById('settlePiutangNote').value = '';
        document.getElementById('settlePiutangModal').classList.remove('hidden');
    }

    async function confirmSettlePiutang() {
        const txId = document.getElementById('settlePiutangTxId').value;
        const paidMethod = document.getElementById('settlePiutangMethod').value || 'Transfer';
        const note = document.getElementById('settlePiutangNote').value.trim();
        const tx = (app.state.transactions || []).find(t => t.id === txId);
        if (!tx) return;
        tx.piutangStatus = 'lunas';
        tx.piutangPaidMethod = paidMethod;
        tx.piutangPaidAt = new Date().toISOString();
        tx.piutangPaidBy = app.state.currentCashier || 'Kasir';
        if (paidMethod === 'QRIS') tx.qrisVerified = true;
        if (note) tx.piutangSettleNote = note;
        if (app.state.isOfflineMode) {
            app.saveOfflineState();
        } else if (getUser() && getDb()) {
            await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'transactions', tx.id), tx, { merge: true });
            await bridgeSettlePiutangSyncRpc({ txId: tx.id, paidMethod, actorName: app.state.currentCashier || 'Kasir' }).catch(() => {});
        }
        closeOpsModal('settlePiutangModal');
        app.recalculateShiftCash();
        app.renderReports();
        app.showAlert(`Piutang ${tx.id} (${rp(tx.total)}) ditandai LUNAS via ${paidMethod}!`);
    }

    // --- AMBIL KE RUMAH / PRIVE OWNER (KHUSUS TAB STOK) ---
    function openPriveTakeModal(preselectedId = '') {
        injectOpsModalsOnce();
        const sel = document.getElementById('priveProdSelect');
        const items = [...(app.state.inventory || [])]
            .filter(i => i.category !== '📦 Bahan & Perlengkapan' && Number(i.stock) > 0)
            .sort((a, b) => (a.name || '').localeCompare(b.name || '', 'id'));
        sel.innerHTML = items.map(p => `<option value="${esc(p.id)}">${esc(p.name)} (Stok: ${esc(app.formatStockDisplay(p.stock, p.unit))})</option>`).join('')
            || '<option value="">Tidak ada produk berstok</option>';
        if (preselectedId && items.some(p => p.id === preselectedId)) sel.value = preselectedId;
        bindFruitPicker('priveProdSelect', {
            products: items,
            placeholder: 'Cari buah yang diambil ke rumah...'
        });
        document.getElementById('priveQtyInput').value = '';
        document.getElementById('priveRecipientInput').value = 'Ke rumah Owner (Mba Etik / Mas Huda)';
        onPriveProductChange();
        document.getElementById('priveTakeModal').classList.remove('hidden');
    }

    function onPriveProductChange() {
        const pid = document.getElementById('priveProdSelect')?.value;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        const hint = document.getElementById('priveStockHint');
        const uSel = document.getElementById('priveUnitSelect');
        if (!p) { if (hint) hint.textContent = 'Stok tersedia: -'; return; }
        if (hint) hint.textContent = `Stok tersedia: ${app.formatStockDisplay(p.stock, p.unit)}`;
        if (uSel) {
            if (p.unit === 'Gram') { uSel.innerHTML = '<option value="Kg">Kg</option><option value="gr">Gram</option>'; uSel.value = 'Kg'; }
            else { uSel.innerHTML = `<option value="unit">${esc(p.unit || 'Pcs')}</option>`; uSel.value = 'unit'; }
        }
        updatePrivePreview();
    }

    function getPriveBaseQty(p) {
        const raw = Number(document.getElementById('priveQtyInput')?.value) || 0;
        const mode = document.getElementById('priveUnitSelect')?.value || 'unit';
        if (p.unit === 'Gram' && mode === 'Kg') return Math.round(raw * 1000);
        return Math.round(raw);
    }

    function updatePrivePreview() {
        const pid = document.getElementById('priveProdSelect')?.value;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        const disp = document.getElementById('priveEstHppDisplay');
        if (!p || !disp) return;
        const qty = getPriveBaseQty(p);
        const div = app.getUnitDivisor(p.unit);
        const hpp = Math.round((qty / div) * (Number(p.cost) || 0));
        disp.textContent = rp(hpp);
    }

    async function processPriveTake() {
        const pid = document.getElementById('priveProdSelect')?.value;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        if (!p) return app.showAlert('Pilih produk terlebih dahulu.');
        const qty = getPriveBaseQty(p);
        const note = (document.getElementById('priveRecipientInput')?.value || '').trim() || 'Ambil ke rumah Owner';
        if (qty <= 0 || qty > (Number(p.stock) || 0)) return app.showAlert(`Jumlah tidak valid atau melebihi stok (${app.formatStockDisplay(p.stock, p.unit)}).`);
        const div = app.getUnitDivisor(p.unit);
        const estHpp = Math.round((qty / div) * (Number(p.cost) || 0));
        const refId = app.generateUniqueId('PRV');

        await app.adjustStockAtomic(p.id, -qty, null, false, `Prive / Ke Rumah (${note})`, refId);
        await app.saveWasteLogToCloud({
            id: refId,
            date: new Date().toISOString(),
            cashier: app.state.currentCashier || 'Staf',
            productId: p.id,
            productName: p.name,
            qty,
            unit: p.unit || 'Gram',
            costPrice: p.cost || 0,
            logCategory: 'prive_owner',
            actionType: `🏠 Prive / Ke Rumah Owner (${note})`,
            totalLoss: estHpp
        });
        if (estHpp > 0 && !app.state.isOfflineMode && getUser()) {
            await bridgePriveToOfficeRpc({
                refId,
                priveKind: 'Prive Buah / Ke Rumah Owner',
                amount: estHpp,
                note: `${p.name} ${app.formatStockDisplay(qty, p.unit)} — ${note}`,
                staffName: app.state.currentCashier || 'Staf'
            }).catch(() => {});
        }
        closeOpsModal('priveTakeModal');
        await app.syncInventoryFromServer(false).catch(() => {});
        app.showAlert(`Berhasil dicatat! Stok ${p.name} berkurang ${app.formatStockDisplay(qty, p.unit)} sebagai Prive Owner (tidak mengganggu omset kasir).`);
    }

    // --- DAFTAR HARGA CEPAT 1-LAYAR (UMUM / RESELLER / KARYAWAN / BATCH) ---
    let qplEditMode = false;
    function openQuickPricelistModal() {
        injectOpsModalsOnce();
        qplEditMode = false;
        const canEdit = app.hasStoreManagementAccess();
        document.getElementById('qplEditToggleBtn')?.classList.toggle('hidden', !canEdit);
        document.getElementById('qplSaveAllBtn')?.classList.add('hidden');
        document.getElementById('qplSearchInput').value = '';
        document.getElementById('qplCatFilter').value = 'ALL';
        renderQuickPricelistTable();
        document.getElementById('quickPricelistModal').classList.remove('hidden');
    }

    function toggleQuickPricelistEdit() {
        if (!app.hasStoreManagementAccess()) return;
        qplEditMode = !qplEditMode;
        const tBtn = document.getElementById('qplEditToggleBtn');
        const sBtn = document.getElementById('qplSaveAllBtn');
        if (tBtn) tBtn.innerHTML = qplEditMode ? '<i class="fa-solid fa-xmark mr-1"></i> Batal Edit' : '<i class="fa-solid fa-pen-to-square mr-1"></i> Edit Harga';
        if (sBtn) sBtn.classList.toggle('hidden', !qplEditMode);
        renderQuickPricelistTable();
    }

    function renderQuickPricelistTable() {
        const tb = document.getElementById('qplTableBody');
        if (!tb) return;
        const q = (document.getElementById('qplSearchInput')?.value || '').toLowerCase().trim();
        const cat = document.getElementById('qplCatFilter')?.value || 'ALL';
        const list = (app.state.inventory || [])
            .filter(p => p.active !== false && p.category !== '📦 Bahan & Perlengkapan')
            .filter(p => {
                if (cat === 'DURIAN') return isDurianItem(p);
                if (cat !== 'ALL' && p.category !== cat) return false;
                if (!q) return true;
                return (p.name || '').toLowerCase().includes(q) || (p.priceNote || '').toLowerCase().includes(q) || (p.barcode || '').includes(q);
            })
            .sort((a, b) => (a.name || '').localeCompare(b.name || ''));

        if (list.length === 0) {
            tb.innerHTML = '<tr><td colspan="5" class="p-6 text-center text-gray-400">Tidak ada produk yang cocok.</td></tr>';
            return;
        }
        tb.innerHTML = list.map(p => {
            const unitLbl = app.formatCatalogPriceUnit(p.unit || 'Gram');
            const norm = Number(p.price) || 0;
            const resP = Number(p.resellerPrice) || 0;
            const empP = Number(p.employeePrice) || 0;
            const note = String(p.priceNote || '');
            const isDur = isDurianItem(p);
            const resDiff = resP > 0 && resP < norm ? `<span class="text-[10px] text-purple-600 block">(-${Math.round((norm - resP) / 1000)}rb)</span>` : '';
            const empDiff = empP > 0 && empP < norm ? `<span class="text-[10px] text-blue-600 block">(-${Math.round((norm - empP) / 1000)}rb)</span>` : '';

            if (qplEditMode) {
                return `<tr class="hover:bg-amber-50/40" data-qpl-id="${esc(p.id)}">
                  <td class="p-2.5">
                    <div class="font-extrabold text-gray-900">${esc(p.name)} <span class="text-[10px] text-gray-400">/${esc(unitLbl)}</span></div>
                    <input type="text" data-qpl-field="priceNote" value="${esc(note)}" placeholder="Catatan batch (lama/baru/butiran)" class="mt-1 w-full px-2 py-1 border border-gray-300 rounded-lg text-[11px] bg-white">
                  </td>
                  <td class="p-2.5 text-right"><input type="number" step="500" data-qpl-field="price" value="${norm}" class="w-24 text-right px-2 py-1 border-2 border-amber-300 rounded-lg font-extrabold nf-num bg-white"></td>
                  <td class="p-2.5 text-right"><input type="number" step="500" data-qpl-field="resellerPrice" value="${resP || ''}" placeholder="${norm}" class="w-24 text-right px-2 py-1 border border-purple-300 rounded-lg font-bold nf-num bg-purple-50/30"></td>
                  <td class="p-2.5 text-right"><input type="number" step="500" data-qpl-field="employeePrice" value="${empP || ''}" placeholder="${norm}" class="w-24 text-right px-2 py-1 border border-blue-300 rounded-lg font-bold nf-num bg-blue-50/30"></td>
                  <td class="p-2.5 text-right font-mono text-gray-600">${esc(app.formatStockDisplay(p.stock, p.unit))}</td>
                </tr>`;
            }
            return `<tr class="hover:bg-gray-50">
              <td class="p-2.5">
                <div class="font-extrabold text-gray-900 flex items-center gap-1.5">
                  ${isDur ? '<span class="px-1.5 py-0.5 rounded bg-amber-100 text-amber-900 text-[9px] font-black">DURIAN</span>' : ''}
                  ${p.isDynamicPrice ? '<span class="px-1.5 py-0.5 rounded bg-orange-100 text-orange-900 text-[9px] font-black">HARGA KASIR</span>' : ''}
                  <span>${esc(p.name)}</span>
                  <span class="text-[10px] font-normal text-gray-400">/${esc(unitLbl)}</span>
                </div>
                ${note ? `<div class="text-[10.5px] text-amber-800 font-semibold mt-0.5"><i class="fa-solid fa-note-sticky mr-1 text-amber-500"></i>${esc(note)}</div>` : ''}
              </td>
              <td class="p-2.5 text-right font-black text-nutri-brown nf-num">${p.isDynamicPrice ? `<span class="text-[10px] text-amber-700 font-bold mr-0.5">Mulai </span>` : ''}${rp(norm)}</td>
              <td class="p-2.5 text-right font-extrabold text-purple-800 nf-num">${resP > 0 ? rp(resP) : '<span class="text-gray-400 font-normal">Sama umum</span>'}${resDiff}</td>
              <td class="p-2.5 text-right font-extrabold text-blue-800 nf-num">${empP > 0 ? rp(empP) : '<span class="text-gray-400 font-normal">Sama umum</span>'}${empDiff}</td>
              <td class="p-2.5 text-right font-mono font-bold ${app.isProductCriticalStock(p) ? 'text-red-600' : 'text-gray-700'}">${esc(app.formatStockDisplay(p.stock, p.unit))}</td>
            </tr>`;
        }).join('');
    }

    async function saveQuickPricelistChanges() {
        const rows = document.querySelectorAll('#qplTableBody tr[data-qpl-id]');
        let changed = 0;
        for (const tr of rows) {
            const id = tr.getAttribute('data-qpl-id');
            const p = (app.state.inventory || []).find(i => i.id === id);
            if (!p) continue;
            const nPrice = Math.max(0, Math.round(Number(tr.querySelector('[data-qpl-field="price"]')?.value) || 0));
            const nRes = Math.max(0, Math.round(Number(tr.querySelector('[data-qpl-field="resellerPrice"]')?.value) || 0));
            const nEmp = Math.max(0, Math.round(Number(tr.querySelector('[data-qpl-field="employeePrice"]')?.value) || 0));
            const nNote = String(tr.querySelector('[data-qpl-field="priceNote"]')?.value || '').trim();
            if (nPrice !== (Number(p.price) || 0) || nRes !== (Number(p.resellerPrice) || 0) || nEmp !== (Number(p.employeePrice) || 0) || nNote !== String(p.priceNote || '')) {
                await app.saveProductToCloud({ ...p, price: nPrice || p.price, resellerPrice: nRes, employeePrice: nEmp, priceNote: nNote });
                changed++;
            }
        }
        qplEditMode = false;
        document.getElementById('qplEditToggleBtn').innerHTML = '<i class="fa-solid fa-pen-to-square mr-1"></i> Edit Harga';
        document.getElementById('qplSaveAllBtn')?.classList.add('hidden');
        await app.syncInventoryFromServer(false).catch(() => {});
        renderQuickPricelistTable();
        app.showAlert(changed > 0 ? `${changed} produk berhasil diperbarui harga & catatan batch-nya!` : 'Tidak ada perubahan harga.');
    }

    function copyPricelistToWa() {
        const items = (app.state.inventory || [])
            .filter(p => p.active !== false && p.category !== '📦 Bahan & Perlengkapan' && Number(p.stock) > 0)
            .sort((a, b) => (a.category || '').localeCompare(b.category || '') || (a.name || '').localeCompare(b.name || ''));
        const today = new Date().toLocaleDateString('id-ID', { weekday: 'long', day: 'numeric', month: 'short', year: 'numeric' });
        const lines = [`*PRICELIST NUTRIFRESH (${today})*`, ''];
        items.forEach(p => {
            const u = app.formatCatalogPriceUnit(p.unit || 'Gram');
            const normK = (Number(p.price) || 0) >= 1000 && (Number(p.price) % 1000 === 0) ? `${p.price / 1000}k` : rp(p.price);
            const resDiff = Number(p.resellerPrice) > 0 && Number(p.resellerPrice) < Number(p.price) ? ` (-${Math.round((p.price - p.resellerPrice) / 1000)})` : '';
            const note = p.priceNote ? ` [${p.priceNote}]` : '';
            lines.push(`• ${p.name}: *${normK}/${u}*${resDiff}${note}`);
        });
        navigator.clipboard?.writeText(lines.join('\n')).then(
            () => app.showAlert('Daftar harga berhasil disalin! Siap ditempel ke WhatsApp.'),
            () => app.showAlert('Gagal menyalin otomatis. Coba izinkan clipboard browser.')
        );
    }

    // =========================================================================
    // 4. TAHAP 2: KULAKAN 3 POLA MULTI-ITEM 1 FAKTUR
    // =========================================================================
    function openSmartPurchaseModal(preselectedProdId = '') {
        injectOpsModalsOnce();
        app.state.smartPurItems = [];
        app.state.smartPurPetiRows = [{ gross: '', tare: 5 }];
        app.state.smartPurPhotos = { invoice: '', proof: '', reject: '' };

        const supSel = document.getElementById('spSupplierSelect');
        const sups = (app.state.suppliers || []).filter(s => s && s.archived !== true);
        supSel.innerHTML = '<option value="Pasar Induk / Petani Umum">Pasar Induk / Petani Umum</option>' +
            sups.map(s => `<option value="${esc(s.name)}">${esc(s.name)}</option>`).join('');
        onSmartPurSupplierChange();

        const prodSel = document.getElementById('spProductSelect');
        const inv = [...(app.state.inventory || [])].sort((a, b) => (a.name || '').localeCompare(b.name || '', 'id'));
        prodSel.innerHTML = inv.map(p => `<option value="${esc(p.id)}">${esc(p.name)} (${esc(app.formatStockDisplay(p.stock, p.unit))})</option>`).join('');
        if (preselectedProdId && inv.some(p => p.id === preselectedProdId)) prodSel.value = preselectedProdId;
        bindFruitPicker('spProductSelect', {
            products: inv,
            placeholder: 'Cari buah, bahan, atau PLU untuk dikulak...'
        });

        document.getElementById('spDateInput').value = new Date().toISOString().slice(0, 10);
        document.getElementById('spInvoiceNo').value = '';
        document.getElementById('spRejectNote').value = '';
        document.getElementById('spPayCashDrawer').value = '';
        document.getElementById('spPayTransferOwner').value = '';
        document.getElementById('spDueDateInput').value = '';
        ['invoice', 'proof', 'reject'].forEach(k => {
            const img = document.getElementById(`spPrev-${k}`);
            if (img) { img.src = ''; img.classList.add('hidden'); }
            document.getElementById(`spClear-${k}`)?.classList.add('hidden');
        });

        setSmartPurMode('import');
        onSmartPurProductChange();
        renderSmartPurItemsList();
        document.getElementById('smartPurchaseModal').classList.remove('hidden');
    }

    function onSmartPurSupplierChange() {
        const strip = document.getElementById('spSupplierInfoStrip');
        if (!strip) return;
        const name = document.getElementById('spSupplierSelect')?.value || '';
        const sup = (app.state.suppliers || []).find(s => s && s.archived !== true && s.name === name);
        if (!sup || (!sup.bankAccount && !sup.address && !sup.picName)) {
            strip.classList.add('hidden');
            strip.innerHTML = '';
            return;
        }
        const leftParts = [];
        if (sup.picName) leftParts.push(`<span><i class="fa-solid fa-user-tie mr-1 text-blue-700"></i><strong>${esc(sup.picName)}</strong></span>`);
        if (sup.address) leftParts.push(`<span class="text-slate-600"><i class="fa-solid fa-location-dot mr-1 text-slate-400"></i>${esc(sup.address)}</span>`);
        const bankBlock = sup.bankAccount
            ? `<div class="flex items-center gap-2 flex-wrap"><span class="font-extrabold text-blue-900"><i class="fa-solid fa-building-columns mr-1"></i>${esc(sup.bankName || 'Bank')}: <span class="font-mono">${esc(sup.bankAccount)}</span>${sup.bankHolder ? ` a.n. ${esc(sup.bankHolder)}` : ''}</span><button type="button" onclick="app.copySupplierBank('${escJs(sup.id)}')" class="px-2 py-0.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white font-extrabold text-[10.5px]"><i class="fa-regular fa-copy mr-1"></i>Salin Rek</button></div>`
            : '';
        strip.innerHTML = `<div class="space-y-1 flex-1 min-w-0"><div class="flex flex-wrap gap-x-3 gap-y-0.5">${leftParts.join('')}</div>${bankBlock}</div>`;
        strip.classList.remove('hidden');
    }

    function setSmartPurMode(mode) {
        app.state.smartPurMode = mode;
        ['import', 'local', 'regular'].forEach(m => {
            const b = document.getElementById(`spModeBtn-${m}`);
            const p = document.getElementById(`spPane-${m}`);
            if (b) b.className = m === mode
                ? 'px-2.5 py-2 rounded-xl text-[11px] font-extrabold border bg-amber-600 text-white border-amber-600 shadow-sm'
                : 'px-2.5 py-2 rounded-xl text-[11px] font-bold border bg-white text-gray-700 border-gray-300';
            if (p) p.classList.toggle('hidden', m !== mode);
        });
        if (mode === 'local') renderSmartPurPetiRows();
        recalcSmartPurPreview();
    }

    function onSmartPurProductChange() {
        const pid = document.getElementById('spProductSelect')?.value;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        if (!p) return;
        const isGram = p.unit === 'Gram';
        const impLbl = document.getElementById('spImpNetLabel');
        if (impLbl) impLbl.textContent = isGram ? 'Total Berat Bersih (Kg) *' : `Total Isi (${p.unit || 'Pcs'}) *`;
        const regU = document.getElementById('spRegUnit');
        if (regU) {
            if (isGram) { regU.innerHTML = '<option value="Kg">Kg</option><option value="gr">Gram</option>'; regU.value = 'Kg'; }
            else { regU.innerHTML = `<option value="unit">${esc(p.unit || 'Pcs')}</option>`; regU.value = 'unit'; }
        }
        recalcSmartPurPreview();
    }

    function renderSmartPurPetiRows() {
        const box = document.getElementById('spPetiRowsContainer');
        if (!box) return;
        box.innerHTML = app.state.smartPurPetiRows.map((row, idx) => {
            const net = Math.max(0, (Number(row.gross) || 0) - (Number(row.tare) || 0));
            return `<div class="grid grid-cols-12 gap-1.5 items-center">
              <span class="col-span-2 text-[11px] font-extrabold text-gray-500">Peti ${idx + 1}</span>
              <input type="number" step="any" placeholder="Kotor (kg)" value="${esc(row.gross)}" oninput="posOps.updatePetiRow(${idx},'gross',this.value)" class="col-span-3 px-2 py-1.5 border border-gray-300 rounded-lg font-bold nf-num">
              <input type="number" step="any" placeholder="Tare" value="${esc(row.tare)}" oninput="posOps.updatePetiRow(${idx},'tare',this.value)" class="col-span-3 px-2 py-1.5 border border-gray-300 rounded-lg font-bold nf-num">
              <span class="col-span-3 text-right font-black text-amber-800 nf-num">${net.toFixed(2).replace(/\.?0+$/, '')} kg</span>
              <button type="button" onclick="posOps.removePetiRow(${idx})" class="col-span-1 text-red-500 hover:text-red-700 font-bold" aria-label="Hapus peti"><i class="fa-solid fa-xmark"></i></button>
            </div>`;
        }).join('');
    }

    function addSmartPurPetiRow() {
        const lastTare = app.state.smartPurPetiRows[app.state.smartPurPetiRows.length - 1]?.tare ?? 5;
        app.state.smartPurPetiRows.push({ gross: '', tare: lastTare });
        renderSmartPurPetiRows();
        recalcSmartPurPreview();
    }

    function updatePetiRow(idx, field, val) {
        if (!app.state.smartPurPetiRows[idx]) return;
        app.state.smartPurPetiRows[idx][field] = val;
        recalcSmartPurPreview();
        // Update angka net baris ini tanpa mereset fokus input
        const box = document.getElementById('spPetiRowsContainer');
        const rowEl = box?.children[idx];
        if (rowEl) {
            const net = Math.max(0, (Number(app.state.smartPurPetiRows[idx].gross) || 0) - (Number(app.state.smartPurPetiRows[idx].tare) || 0));
            const span = rowEl.querySelectorAll('span')[1];
            if (span) span.textContent = `${net.toFixed(2).replace(/\.?0+$/, '')} kg`;
        }
    }

    function removePetiRow(idx) {
        if (app.state.smartPurPetiRows.length <= 1) return;
        app.state.smartPurPetiRows.splice(idx, 1);
        renderSmartPurPetiRows();
        recalcSmartPurPreview();
    }

    function computeCurrentSmartPurItem(keepManualRound = false) {
        const pid = document.getElementById('spProductSelect')?.value;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        if (!p) return null;
        const mode = app.state.smartPurMode;
        const isGram = p.unit === 'Gram';
        const div = app.getUnitDivisor(p.unit);

        if (mode === 'import') {
            const cartons = Math.max(0, Number(document.getElementById('spImpCartons')?.value) || 0);
            const pricePerCarton = parseRp(document.getElementById('spImpPricePerCarton')?.value);
            const netInput = Math.max(0, Number(document.getElementById('spImpNetWeightKg')?.value) || 0);
            const baseQty = isGram ? Math.round(netInput * 1000) : Math.round(netInput);
            const subtotal = Math.round(cartons * pricePerCarton);
            const unitCost = baseQty > 0 ? Math.round(subtotal / (baseQty / div)) : 0;
            return {
                productId: p.id, productName: p.name, unit: p.unit || 'Gram',
                mode: 'import', baseQty, unitCost, subtotal,
                detailNote: `${cartons} Karton @${rp(pricePerCarton)} → Bersih ${app.formatStockDisplay(baseQty, p.unit)}`
            };
        }
        if (mode === 'local') {
            const grossAfterTareKg = app.state.smartPurPetiRows.reduce((s, r) => s + Math.max(0, (Number(r.gross) || 0) - (Number(r.tare) || 0)), 0);
            const shrinkType = document.getElementById('spLocalShrinkType')?.value || 'percent';
            const shrinkVal = Math.max(0, Number(document.getElementById('spLocalShrinkVal')?.value) || 0);
            let finalKg = grossAfterTareKg;
            if (shrinkType === 'percent' && shrinkVal > 0) finalKg = Math.max(0, Math.floor(grossAfterTareKg * (1 - shrinkVal / 100) * 100) / 100);
            else if (shrinkType === 'kg' && shrinkVal > 0) finalKg = Math.max(0, grossAfterTareKg - shrinkVal);
            const priceKg = parseRp(document.getElementById('spLocalPriceKg')?.value);
            const rawSub = Math.round(finalKg * priceKg);
            const roundInp = document.getElementById('spLocalRoundedTotal');
            let subtotal = rawSub;
            if (roundInp) {
                if (keepManualRound && roundInp.dataset.manual === '1') {
                    subtotal = parseRp(roundInp.value);
                } else {
                    roundInp.dataset.manual = '';
                    subtotal = Math.floor(rawSub / 1000) * 1000 || rawSub;
                    if (rawSub > 0) app.setCurrencyInputVal(roundInp, subtotal, { allowZero: true });
                    else roundInp.value = '';
                }
            }
            const baseQty = isGram ? Math.round(finalKg * 1000) : Math.round(finalKg);
            const unitCost = baseQty > 0 ? Math.round(subtotal / (baseQty / div)) : priceKg;
            const shrinkTxt = shrinkType === 'percent' ? `-${shrinkVal}%` : (shrinkType === 'kg' ? `-${shrinkVal}kg` : 'tanpa susut');
            return {
                productId: p.id, productName: p.name, unit: p.unit || 'Gram',
                mode: 'local', baseQty, unitCost, subtotal,
                grossAfterTareKg,
                detailNote: `${app.state.smartPurPetiRows.length} peti (${grossAfterTareKg.toFixed(1)}kg, ${shrinkTxt} → ${finalKg.toFixed(2).replace(/\.?0+$/, '')}kg @${rp(priceKg)})`
            };
        }
        // Regular
        const rawQty = Math.max(0, Number(document.getElementById('spRegQty')?.value) || 0);
        const uMode = document.getElementById('spRegUnit')?.value || 'unit';
        const baseQty = (isGram && uMode === 'Kg') ? Math.round(rawQty * 1000) : Math.round(rawQty);
        const unitCost = parseRp(document.getElementById('spRegUnitCost')?.value);
        const subtotal = Math.round((baseQty / div) * unitCost);
        return {
            productId: p.id, productName: p.name, unit: p.unit || 'Gram',
            mode: 'regular', baseQty, unitCost, subtotal,
            detailNote: `${app.formatStockDisplay(baseQty, p.unit)} @${rp(unitCost)}`
        };
    }

    function recalcSmartPurPreview(keepManualRound = false) {
        const it = computeCurrentSmartPurItem(keepManualRound);
        if (!it) return;
        const subKgEl = document.getElementById('spLocalSubtotalKg');
        if (subKgEl && it.mode === 'local') subKgEl.textContent = `${(it.grossAfterTareKg || 0).toFixed(2).replace(/\.?0+$/, '')} kg`;
        document.getElementById('spItemPreviewQty').textContent = app.formatStockDisplay(it.baseQty, it.unit);
        document.getElementById('spItemPreviewHpp').textContent = `${rp(it.unitCost)}/${app.formatCatalogPriceUnit(it.unit)}`;
        document.getElementById('spItemPreviewSubtotal').textContent = rp(it.subtotal);
    }

    function addCurrentItemToSmartPurchase() {
        const it = computeCurrentSmartPurItem(true);
        if (!it || it.baseQty <= 0) return app.showAlert('Isi berat/jumlah masuk lebih dari 0 terlebih dahulu.');
        if (it.subtotal <= 0) return app.showAlert('Isi harga beli agar subtotal > Rp 0.');
        app.state.smartPurItems.push(it);
        // Reset input item untuk barang selanjutnya
        ['spImpCartons', 'spImpPricePerCarton', 'spImpNetWeightKg', 'spLocalPriceKg', 'spLocalRoundedTotal', 'spRegQty', 'spRegUnitCost'].forEach(id => {
            const el = document.getElementById(id);
            if (el) { el.value = ''; if (el.dataset) el.dataset.manual = ''; }
        });
        app.state.smartPurPetiRows = [{ gross: '', tare: 5 }];
        if (app.state.smartPurMode === 'local') renderSmartPurPetiRows();
        renderSmartPurItemsList();
        recalcSmartPurPreview();
    }

    function removeSmartPurItem(idx) {
        app.state.smartPurItems.splice(idx, 1);
        renderSmartPurItemsList();
    }

    function renderSmartPurItemsList() {
        const list = app.state.smartPurItems || [];
        const grand = list.reduce((s, it) => s + (Number(it.subtotal) || 0), 0);
        document.getElementById('spItemCount').textContent = String(list.length);
        document.getElementById('spGrandTotalDisplay').textContent = rp(grand);
        const box = document.getElementById('spItemsList');
        if (!box) return;
        box.innerHTML = list.length === 0
            ? '<div class="p-4 rounded-xl border border-dashed border-gray-300 text-center text-gray-400">Belum ada barang di faktur. Isi form di atas lalu klik <strong>"+ Tambah ke Faktur"</strong>.</div>'
            : list.map((it, idx) => `<div class="p-2.5 rounded-xl bg-white border border-gray-200 flex items-center justify-between gap-2">
                <div class="min-w-0">
                  <div class="font-extrabold text-gray-900">${esc(it.productName)} <span class="text-[10px] font-bold px-1.5 py-0.5 rounded bg-amber-100 text-amber-900">${esc(app.formatStockDisplay(it.baseQty, it.unit))}</span></div>
                  <div class="text-[10.5px] text-gray-500">${esc(it.detailNote)} • HPP: ${rp(it.unitCost)}</div>
                </div>
                <div class="flex items-center gap-2 flex-shrink-0">
                  <span class="font-black text-nutri-brown nf-num">${rp(it.subtotal)}</span>
                  <button type="button" onclick="posOps.removeSmartPurItem(${idx})" class="text-red-500 hover:text-red-700 p-1" aria-label="Hapus"><i class="fa-solid fa-trash-can"></i></button>
                </div>
              </div>`).join('');
        recalcSmartPurPayment();
    }

    function fillSmartPurPayPreset(kind) {
        const grand = (app.state.smartPurItems || []).reduce((s, it) => s + (Number(it.subtotal) || 0), 0);
        app.setCurrencyInputVal('spPayCashDrawer', kind === 'cash' ? grand : 0, { allowZero: true });
        app.setCurrencyInputVal('spPayTransferOwner', kind === 'transfer' ? grand : 0, { allowZero: true });
        recalcSmartPurPayment();
    }

    function recalcSmartPurPayment() {
        const grand = (app.state.smartPurItems || []).reduce((s, it) => s + (Number(it.subtotal) || 0), 0);
        const cashD = parseRp(document.getElementById('spPayCashDrawer')?.value);
        const tfO = parseRp(document.getElementById('spPayTransferOwner')?.value);
        const tempo = Math.max(0, grand - cashD - tfO);
        const tDisp = document.getElementById('spPayTempoDisplay');
        if (tDisp) tDisp.value = rp(tempo);
        document.getElementById('spDueDateWrap')?.classList.toggle('hidden', tempo <= 0);
    }

    function triggerSmartPurPhoto(kind, source = 'gallery') {
        const cap = kind.charAt(0).toUpperCase() + kind.slice(1);
        const inputId = source === 'camera' ? `spCam${cap}` : `spFile${cap}`;
        if (source === 'camera' && window.NfAndroidNative) {
            try {
                if (typeof window.NfAndroidNative.hasCameraPermission === 'function' && !window.NfAndroidNative.hasCameraPermission()) {
                    if (typeof window.NfAndroidNative.requestCameraPermission === 'function') {
                        window.NfAndroidNative.requestCameraPermission();
                    }
                }
            } catch (_) {}
        }
        const inp = document.getElementById(inputId);
        if (inp) {
            inp.value = '';
            inp.click();
        }
    }

    function clearSmartPurPhoto(kind) {
        if (!app.state.smartPurPhotos) app.state.smartPurPhotos = {};
        app.state.smartPurPhotos[kind] = '';
        const img = document.getElementById(`spPrev-${kind}`);
        if (img) { img.src = ''; img.classList.add('hidden'); }
        document.getElementById(`spClear-${kind}`)?.classList.add('hidden');
    }

    async function handleSmartPurPhoto(kind, ev) {
        const file = ev?.target?.files?.[0];
        if (!file) return;
        const dataUrl = await readAndCompressImageFile(file);
        app.state.smartPurPhotos[kind] = dataUrl;
        const img = document.getElementById(`spPrev-${kind}`);
        if (img) { img.src = dataUrl; img.classList.remove('hidden'); }
        document.getElementById(`spClear-${kind}`)?.classList.remove('hidden');
        if (ev && ev.target) ev.target.value = '';
    }

    async function saveSmartPurchase() {
        return app.runWithActionLock('smart_purchase', async () => {
            if (app.state.smartPurItems.length === 0) {
                const draft = computeCurrentSmartPurItem(true);
                if (draft && draft.baseQty > 0 && draft.subtotal > 0) {
                    app.state.smartPurItems.push(draft);
                } else {
                    return app.showAlert('Tambahkan minimal 1 barang ke dalam faktur terlebih dahulu.');
                }
            }
            const items = app.state.smartPurItems;
            const supplierName = document.getElementById('spSupplierSelect')?.value || 'Pasar Induk / Petani Umum';
            const invoiceNo = (document.getElementById('spInvoiceNo')?.value || '').trim();
            const invDateStr = document.getElementById('spDateInput')?.value || new Date().toISOString().slice(0, 10);
            const rejectNote = (document.getElementById('spRejectNote')?.value || '').trim();
            const grandTotal = items.reduce((s, it) => s + (Number(it.subtotal) || 0), 0);
            const cashFromDrawer = parseRp(document.getElementById('spPayCashDrawer')?.value);
            const transferByOwner = parseRp(document.getElementById('spPayTransferOwner')?.value);
            const tempoAmount = Math.max(0, grandTotal - cashFromDrawer - transferByOwner);
            const dueDate = document.getElementById('spDueDateInput')?.value || '';
            if (tempoAmount > 0 && !dueDate) return app.showAlert('Karena ada sisa Tempo/Hutang, pilih Tanggal Jatuh Tempo terlebih dahulu!');

            const purId = app.generateUniqueId('PUR');
            const photoUrls = { invoice: '', proof: '', reject: '' };
            if (!app.state.isOfflineMode && getUser()) {
                for (const k of ['invoice', 'proof', 'reject']) {
                    const raw = app.state.smartPurPhotos[k];
                    if (raw && raw.startsWith('data:image/')) {
                        photoUrls[k] = await uploadDataUrlToStorage(raw, 'purchases', `${purId}_${k}`).catch(() => '');
                    }
                }
            }

            // 1. Tambah stok & update HPP moving-average secara atomik untuk semua barang
            const stockPayload = items.map(it => ({
                productId: it.productId,
                deltaQty: it.baseQty,
                newUnitCost: it.unitCost,
                reason: `Kulakan ${supplierName}${invoiceNo ? ` (${invoiceNo})` : ''}`
            }));
            if (app.state.isOfflineMode) {
                for (const it of stockPayload) {
                    await app.adjustStockAtomic(it.productId, it.deltaQty, it.newUnitCost, true, it.reason, purId);
                }
            } else if (getUser()) {
                await batchAdjustStockAtomicRpc({
                    items: stockPayload,
                    reason: `Kulakan ${supplierName}`,
                    refId: purId,
                    actor: app.state.currentCashier || 'Staf',
                    preventNegative: false
                });
                // Pastikan semua produk aktif
                for (const it of items) {
                    const inv = (app.state.inventory || []).find(x => x.id === it.productId);
                    if (inv && (inv.active === false || inv.lowStockRequested)) {
                        await app.saveProductToCloud({ ...inv, active: true, lowStockRequested: false, lowStockNote: '' }).catch(() => {});
                    }
                }
            }

            // 2. Simpan 1 record Faktur Multi-Item ke nf_purchases
            const paymentStatus = tempoAmount > 0 ? 'Tempo' : 'Lunas';
            const summaryName = items.length === 1
                ? items[0].productName
                : `${items[0].productName} (+${items.length - 1} item lain)`;
            const rec = {
                id: purId,
                date: new Date(invDateStr + 'T' + new Date().toTimeString().slice(0, 8)).toISOString(),
                staffName: app.state.currentCashier || 'Staf',
                supplierName,
                invoiceNo: invoiceNo || '-',
                productId: items[0].productId,
                productName: summaryName,
                qty: items[0].baseQty,
                unit: items[0].unit,
                unitCost: items[0].unitCost,
                totalCost: grandTotal,
                items,
                cashFromDrawer,
                transferByOwner,
                tempoAmount,
                paymentStatus,
                dueDate: tempoAmount > 0 ? dueDate : '-',
                paidDate: tempoAmount === 0 ? new Date().toISOString() : null,
                invoicePhotoUrl: photoUrls.invoice,
                paymentProofUrl: photoUrls.proof,
                rejectPhotoUrl: photoUrls.reject,
                rejectNote,
                status: 'active'
            };
            await app.savePurchaseToCloud(rec);

            // 3. Jika ada Cash diambil dari Laci Kasir -> otomatis catat Kas Keluar Shift!
            if (cashFromDrawer > 0) {
                const expRec = {
                    id: app.generateUniqueId('EXP'),
                    date: new Date().toISOString(),
                    cashier: app.state.currentCashier || 'Staf',
                    category: 'kulakan_cash',
                    linkedPurchaseId: purId,
                    desc: `Bayar Cash Kulakan ${supplierName} (${summaryName})`,
                    amount: cashFromDrawer
                };
                if (app.state.isOfflineMode) { app.state.expenses.unshift(expRec); app.saveOfflineState(); }
                else if (getUser() && getDb()) await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'expenses', expRec.id), expRec);
                app.recalculateShiftCash();
            }

            // 4. Jika ada sisa Tempo -> otomatis kirim Hutang Supplier ke Office!
            if (tempoAmount > 0 && !app.state.isOfflineMode && getUser()) {
                await bridgeTempoPurchaseToOfficeRpc({
                    purchaseId: purId,
                    supplierName,
                    amount: tempoAmount,
                    dueDate,
                    note: `${summaryName}${invoiceNo ? ` [${invoiceNo}]` : ''}`,
                    staffName: app.state.currentCashier || 'Staf'
                }).catch(() => {});
            }

            closeOpsModal('smartPurchaseModal');
            await app.syncInventoryFromServer(false).catch(() => {});
            app.showAlert(
                `Faktur Kulakan ${purId} tersimpan!\n• ${items.length} barang ditambahkan ke stok\n• Total Faktur: ${rp(grandTotal)}` +
                (cashFromDrawer > 0 ? `\n• Cash Laci Kasir terpotong: ${rp(cashFromDrawer)}` : '') +
                (transferByOwner > 0 ? `\n• Transfer Owner: ${rp(transferByOwner)}` : '') +
                (tempoAmount > 0 ? `\n• Hutang Tempo dikirim ke Office: ${rp(tempoAmount)}` : '')
            );
        });
    }

    // =========================================================================
    // 5. TAHAP 2: EVENT CFD (BERANGKAT -> PULANG, DI TAB STOK)
    // =========================================================================
    function openCfdModal() {
        injectOpsModalsOnce();
        app.state.cfdDraftItems = [];
        const sel = document.getElementById('cfdPickProduct');
        const inv = [...(app.state.inventory || [])]
            .filter(p => p.active !== false && p.category !== '📦 Bahan & Perlengkapan' && Number(p.stock) > 0)
            .sort((a, b) => (a.name || '').localeCompare(b.name || '', 'id'));
        sel.innerHTML = inv.map(p => `<option value="${esc(p.id)}">${esc(p.name)} (Stok: ${esc(app.formatStockDisplay(p.stock, p.unit))})</option>`).join('')
            || '<option value="">Tidak ada stok aktif</option>';
        bindFruitPicker('cfdPickProduct', {
            products: inv,
            placeholder: 'Cari buah yang akan dibawa ke CFD...'
        });
        const today = new Date().toISOString().slice(0, 10);
        document.getElementById('cfdDateInput').value = today;
        document.getElementById('cfdTitleInput').value = `CFD Minggu (${today})`;
        document.getElementById('cfdCrewInput').value = '';
        renderCfdModal();
        document.getElementById('cfdEventModal').classList.remove('hidden');
    }

    function addCfdDraftItem() {
        const pid = document.getElementById('cfdPickProduct')?.value;
        const rawQty = Number(document.getElementById('cfdPickQty')?.value) || 0;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        if (!p || rawQty <= 0) return app.showAlert('Pilih buah dan isi jumlah yang dibawa ke CFD.');
        const baseQty = p.unit === 'Gram' ? Math.round(rawQty * 1000) : Math.round(rawQty);
        if (baseQty > (Number(p.stock) || 0)) return app.showAlert(`Jumlah melebihi stok toko (${app.formatStockDisplay(p.stock, p.unit)}).`);
        const existing = app.state.cfdDraftItems.find(x => x.productId === p.id);
        if (existing) existing.broughtQty += baseQty;
        else app.state.cfdDraftItems.push({
            productId: p.id, productName: p.name, unit: p.unit || 'Gram',
            unitCost: Number(p.cost) || 0, unitPrice: Number(p.price) || 0,
            broughtQty: baseQty, returnedQty: 0
        });
        document.getElementById('cfdPickQty').value = '';
        renderCfdDraftItems();
    }

    function removeCfdDraftItem(idx) {
        app.state.cfdDraftItems.splice(idx, 1);
        renderCfdDraftItems();
    }

    function renderCfdDraftItems() {
        const box = document.getElementById('cfdDraftItemsList');
        if (!box) return;
        box.innerHTML = app.state.cfdDraftItems.map((it, idx) => `
          <div class="p-2 rounded-xl bg-white border border-emerald-200 flex items-center justify-between gap-2">
            <span class="font-bold text-gray-800">${esc(it.productName)} — <strong class="text-teal-700">${esc(app.formatStockDisplay(it.broughtQty, it.unit))}</strong></span>
            <button type="button" onclick="posOps.removeCfdDraftItem(${idx})" class="text-red-500 px-1.5" aria-label="Hapus"><i class="fa-solid fa-xmark"></i></button>
          </div>
        `).join('');
    }

    async function startCfdSession() {
        if (app.state.cfdDraftItems.length === 0) return app.showAlert('Tambahkan minimal 1 buah yang dibawa ke CFD.');
        const cfdId = app.generateUniqueId('CFD');
        const title = (document.getElementById('cfdTitleInput')?.value || '').trim() || 'Event CFD';
        const eventDate = document.getElementById('cfdDateInput')?.value || new Date().toISOString().slice(0, 10);
        const crew = (document.getElementById('cfdCrewInput')?.value || '').trim() || (app.state.currentCashier || 'Tim CFD');
        const items = JSON.parse(JSON.stringify(app.state.cfdDraftItems));

        const deductions = items.map(it => ({
            productId: it.productId,
            deltaQty: -Math.round(it.broughtQty),
            reason: `Berangkat CFD (${title})`
        }));
        if (app.state.isOfflineMode) {
            for (const d of deductions) await app.adjustStockAtomic(d.productId, d.deltaQty, null, false, d.reason, cfdId);
        } else if (getUser()) {
            await batchAdjustStockAtomicRpc({
                items: deductions, reason: `Berangkat CFD (${title})`, refId: cfdId,
                actor: app.state.currentCashier || 'Staf', preventNegative: true
            });
        }
        const rec = {
            id: cfdId, title, eventDate, crew, status: 'active',
            departedAt: new Date().toISOString(), departedBy: app.state.currentCashier || 'Staf',
            items, cashTotal: 0, qrisTotal: 0, expenseTotal: 0, estHpp: 0, netProfit: 0
        };
        if (app.state.isOfflineMode) { app.state.cfdSessions.unshift(rec); app.saveOfflineState(); }
        else if (getUser() && getDb()) await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'cfd_sessions', cfdId), rec);

        app.state.cfdDraftItems = [];
        await app.syncInventoryFromServer(false).catch(() => {});
        renderCfdModal();
        updateBadgesAndWidgets();
        app.showAlert(`Berangkat CFD "${title}" dicatat! Stok toko sudah dipisahkan (${items.length} jenis buah). Saat pulang, tinggal masukkan sisa barang & uang yang didapat.`);
    }

    function renderCfdModal() {
        renderCfdDraftItems();
        const activeBanner = document.getElementById('cfdActiveBanner');
        const activeList = (app.state.cfdSessions || []).filter(s => s.status === 'active');
        if (activeBanner) {
            if (activeList.length === 0) {
                activeBanner.classList.add('hidden');
            } else {
                activeBanner.classList.remove('hidden');
                activeBanner.innerHTML = activeList.map(sess => `
                  <div class="bg-amber-50 border-2 border-amber-300 rounded-2xl p-3.5 space-y-3" data-cfd-close-id="${esc(sess.id)}">
                    <div class="flex flex-wrap items-center justify-between gap-2">
                      <div>
                        <span class="px-2 py-0.5 rounded-full bg-amber-500 text-white text-[10px] font-black">SEDANG BERLANGSUNG</span>
                        <h4 class="text-sm font-black text-amber-950 mt-1">${esc(sess.title)} • ${esc(sess.crew || '-')}</h4>
                      </div>
                      <span class="text-[11px] font-bold text-amber-800">${esc(sess.eventDate)}</span>
                    </div>
                    <div class="bg-white rounded-xl border border-amber-200 p-2.5 space-y-2">
                      <div class="text-[11px] font-extrabold text-gray-700">2. Input Sisa Buah yang Kembali ke Toko (biarkan 0 jika habis laku):</div>
                      ${(sess.items || []).map((it, idx) => `
                        <div class="grid grid-cols-12 gap-2 items-center text-[11px]">
                          <div class="col-span-5 font-bold text-gray-800">${esc(it.productName)}<span class="block text-[10px] text-gray-500">Dibawa: ${esc(app.formatStockDisplay(it.broughtQty, it.unit))}</span></div>
                          <div class="col-span-4 flex items-center gap-1">
                            <input type="number" step="any" min="0" value="0" data-cfd-ret-idx="${idx}" oninput="posOps.recalcCfdClosePreview('${escJs(sess.id)}')" class="w-full px-2 py-1.5 border border-gray-300 rounded-lg font-bold nf-num">
                            <span class="text-gray-500 font-bold">${it.unit === 'Gram' ? 'Kg' : esc(it.unit)}</span>
                          </div>
                          <div class="col-span-3 text-right font-extrabold text-teal-700" id="cfdSoldLbl-${esc(sess.id)}-${idx}">Laku semua</div>
                        </div>
                      `).join('')}
                    </div>
                    <div class="grid grid-cols-1 sm:grid-cols-3 gap-2">
                      <div>
                        <label class="block font-bold text-gray-700 mb-1">Uang Tunai CFD (Rp)</label>
                        <input type="text" inputmode="numeric" id="cfdCash-${esc(sess.id)}" oninput="app.formatCurrencyInputEl(this,{allowZero:true}); posOps.recalcCfdClosePreview('${escJs(sess.id)}')" placeholder="0" class="w-full px-3 py-2 border border-emerald-300 rounded-xl font-black bg-white nf-num">
                      </div>
                      <div>
                        <label class="block font-bold text-gray-700 mb-1">Uang QRIS CFD (Rp)</label>
                        <input type="text" inputmode="numeric" id="cfdQris-${esc(sess.id)}" oninput="app.formatCurrencyInputEl(this,{allowZero:true}); posOps.recalcCfdClosePreview('${escJs(sess.id)}')" placeholder="0" class="w-full px-3 py-2 border border-blue-300 rounded-xl font-black bg-white nf-num">
                      </div>
                      <div>
                        <label class="block font-bold text-gray-700 mb-1">Biaya CFD / Parkir (Rp)</label>
                        <input type="text" inputmode="numeric" id="cfdExp-${esc(sess.id)}" oninput="app.formatCurrencyInputEl(this,{allowZero:true}); posOps.recalcCfdClosePreview('${escJs(sess.id)}')" placeholder="0" class="w-full px-3 py-2 border border-amber-300 rounded-xl font-bold bg-white nf-num">
                      </div>
                    </div>
                    <div id="cfdCloseSummary-${esc(sess.id)}" class="p-2.5 rounded-xl bg-white border border-emerald-200 text-[11px] font-bold text-gray-700">Isi total uang Tunai &amp; QRIS yang didapat untuk lihat estimasi laba CFD.</div>
                    <input type="text" id="cfdNote-${esc(sess.id)}" placeholder="Catatan pulang CFD (opsional)" class="w-full px-3 py-2 border border-gray-300 rounded-xl bg-white outline-none">
                    <button type="button" data-nf-spin="Menyelesaikan CFD..." onclick="posOps.closeCfdSession('${escJs(sess.id)}')" class="w-full py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white font-extrabold shadow">Selesaikan CFD, Kembalikan Sisa Stok &amp; Setor ke Office</button>
                  </div>
                `).join('');
                activeList.forEach(s => recalcCfdClosePreview(s.id));
            }
        }

        const histBox = document.getElementById('cfdHistoryList');
        const closed = (app.state.cfdSessions || []).filter(s => s.status === 'closed');
        if (histBox) {
            histBox.innerHTML = closed.length === 0
                ? '<div class="p-4 rounded-xl border border-gray-200 text-center text-gray-400">Belum ada riwayat CFD yang selesai.</div>'
                : closed.slice(0, 10).map(s => `
                  <div class="p-3 rounded-2xl bg-gray-50 border border-gray-200 flex flex-wrap items-center justify-between gap-2">
                    <div>
                      <div class="font-extrabold text-gray-900">${esc(s.title)} <span class="text-[10px] text-gray-500">(${esc(s.eventDate)})</span></div>
                      <div class="text-[10.5px] text-gray-600">Tunai ${rp(s.cashTotal)} + QRIS ${rp(s.qrisTotal)}${s.expenseTotal > 0 ? ` − Biaya ${rp(s.expenseTotal)}` : ''} • Petugas: ${esc(s.crew || '-')}</div>
                    </div>
                    <div class="text-right">
                      <span class="text-xs font-black text-teal-800 block nf-num">Omset: ${rp((Number(s.cashTotal) || 0) + (Number(s.qrisTotal) || 0))}</span>
                      <span class="text-[10.5px] font-bold text-emerald-700 nf-num">Est. Laba: ${rp(s.netProfit)}</span>
                    </div>
                  </div>
                `).join('');
        }
    }

    function recalcCfdClosePreview(cfdId) {
        const sess = (app.state.cfdSessions || []).find(s => s.id === cfdId);
        if (!sess) return;
        const box = document.querySelector(`[data-cfd-close-id="${cfdId}"]`);
        if (!box) return;
        let estHpp = 0, estRev = 0;
        (sess.items || []).forEach((it, idx) => {
            const inp = box.querySelector(`[data-cfd-ret-idx="${idx}"]`);
            const rawRet = Math.max(0, Number(inp?.value) || 0);
            const retBase = it.unit === 'Gram' ? Math.round(rawRet * 1000) : Math.round(rawRet);
            const clampedRet = Math.min(it.broughtQty, retBase);
            const sold = Math.max(0, it.broughtQty - clampedRet);
            const div = app.getUnitDivisor(it.unit);
            estHpp += Math.round((sold / div) * (Number(it.unitCost) || 0));
            estRev += Math.round((sold / div) * (Number(it.unitPrice) || 0));
            const lbl = document.getElementById(`cfdSoldLbl-${cfdId}-${idx}`);
            if (lbl) lbl.textContent = `Laku: ${app.formatStockDisplay(sold, it.unit)}`;
        });
        const cash = parseRp(document.getElementById(`cfdCash-${cfdId}`)?.value);
        const qris = parseRp(document.getElementById(`cfdQris-${cfdId}`)?.value);
        const exp = parseRp(document.getElementById(`cfdExp-${cfdId}`)?.value);
        const gross = cash + qris;
        const netProfit = gross - exp - estHpp;
        const sumEl = document.getElementById(`cfdCloseSummary-${cfdId}`);
        if (sumEl) {
            sumEl.innerHTML = `Total Uang: <strong class="text-emerald-700">${rp(gross)}</strong> • Est. Harga Normal Laku: <strong>${rp(estRev)}</strong> • HPP Modal: <strong>${rp(estHpp)}</strong> • <strong class="${netProfit >= 0 ? 'text-teal-800' : 'text-red-600'}">Est. Laba Bersih CFD: ${rp(netProfit)}</strong>`;
        }
    }

    async function closeCfdSession(cfdId) {
        const sess = (app.state.cfdSessions || []).find(s => s.id === cfdId);
        if (!sess) return;
        const box = document.querySelector(`[data-cfd-close-id="${cfdId}"]`);
        if (!box) return;
        const returnAdds = [];
        let estHpp = 0, estRev = 0;
        const updatedItems = (sess.items || []).map((it, idx) => {
            const inp = box.querySelector(`[data-cfd-ret-idx="${idx}"]`);
            const rawRet = Math.max(0, Number(inp?.value) || 0);
            const retBase = Math.min(it.broughtQty, it.unit === 'Gram' ? Math.round(rawRet * 1000) : Math.round(rawRet));
            const sold = Math.max(0, it.broughtQty - retBase);
            const div = app.getUnitDivisor(it.unit);
            estHpp += Math.round((sold / div) * (Number(it.unitCost) || 0));
            estRev += Math.round((sold / div) * (Number(it.unitPrice) || 0));
            if (retBase > 0) returnAdds.push({ productId: it.productId, deltaQty: retBase, reason: `Sisa Pulang CFD (${sess.title})` });
            return { ...it, returnedQty: retBase, soldQty: sold };
        });

        const cashTotal = parseRp(document.getElementById(`cfdCash-${cfdId}`)?.value);
        const qrisTotal = parseRp(document.getElementById(`cfdQris-${cfdId}`)?.value);
        const expenseTotal = parseRp(document.getElementById(`cfdExp-${cfdId}`)?.value);
        const closeNote = (document.getElementById(`cfdNote-${cfdId}`)?.value || '').trim();
        const netProfit = (cashTotal + qrisTotal) - expenseTotal - estHpp;

        if (returnAdds.length > 0) {
            if (app.state.isOfflineMode) {
                for (const a of returnAdds) await app.adjustStockAtomic(a.productId, a.deltaQty, null, false, a.reason, cfdId);
            } else if (getUser()) {
                await batchAdjustStockAtomicRpc({
                    items: returnAdds, reason: `Sisa Pulang CFD (${sess.title})`, refId: cfdId,
                    actor: app.state.currentCashier || 'Staf', preventNegative: false
                });
            }
        }

        const updated = {
            ...sess, items: updatedItems, status: 'closed',
            cashTotal, qrisTotal, expenseTotal, estHpp, estRevenue: estRev, netProfit,
            closeNote, closedAt: new Date().toISOString(), closedBy: app.state.currentCashier || 'Staf'
        };
        if (app.state.isOfflineMode) {
            const idx = app.state.cfdSessions.findIndex(x => x.id === cfdId);
            if (idx > -1) app.state.cfdSessions[idx] = updated;
            app.saveOfflineState();
        } else if (getUser() && getDb()) {
            await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'cfd_sessions', cfdId), updated, { merge: true });
            await bridgeCfdToOfficeRpc({
                cfdId, cashAmount: cashTotal, qrisAmount: qrisTotal, expenseAmount: expenseTotal,
                note: closeNote || sess.title, staffName: app.state.currentCashier || 'Staf', entryDate: sess.eventDate
            }).catch(() => {});
        }
        await app.syncInventoryFromServer(false).catch(() => {});
        renderCfdModal();
        updateBadgesAndWidgets();
        app.showAlert(`Rekap CFD "${sess.title}" selesai!\n• Sisa ${returnAdds.length} item dikembalikan ke stok toko\n• Omset CFD: ${rp(cashTotal + qrisTotal)} (Est. Laba: ${rp(netProfit)})\n• Otomatis tercatat di Buku Kas Office.`);
    }

    // =========================================================================
    // 6. TAHAP 3: CLOSING CHECKLIST, DURIAN HOLDS, PO UPGRADES, MINTA KULAKAN
    // =========================================================================
    function getClosingChecklistItems() {
        const custom = app.state.settings?.closingChecklistItems;
        return (Array.isArray(custom) && custom.length > 0) ? custom : DEFAULT_CLOSING_CHECKLIST;
    }

    function renderShiftOpsEnhancements() {
        // 1. Durian Recap di dalam modal Tutup Shift
        const sinceStr = app.state.shift?.openedAt || app.state.shift?.lastClosedAt;
        const sinceDate = sinceStr ? new Date(sinceStr) : null;
        renderDurianRecapWidget('shiftDurianRecapContainer', app.state.transactions || [], sinceDate, 'Rekap Nutri Durian Shift Ini');

        // 2. Checklist Tutup Toko wajib di dalam modal Tutup Shift
        const box = document.getElementById('shiftClosingChecklistBox');
        if (!box) return;
        const items = getClosingChecklistItems();
        if (!app.state.closingChecklistState) app.state.closingChecklistState = {};
        const doneCount = items.filter(it => !!app.state.closingChecklistState[it.id]).length;
        box.innerHTML = `
          <div class="bg-slate-50 border border-slate-200 rounded-2xl p-3 space-y-2">
            <div class="flex items-center justify-between">
              <h4 class="font-extrabold text-slate-800 text-[11.5px]"><i class="fa-solid fa-clipboard-check text-nutri-green mr-1"></i> Checklist Tutup Toko (SOP Wajib)</h4>
              <span class="text-[10.5px] font-black px-2 py-0.5 rounded-full ${doneCount === items.length ? 'bg-emerald-100 text-emerald-800' : 'bg-amber-100 text-amber-900'}">${doneCount}/${items.length} dicek</span>
            </div>
            <div class="space-y-1.5">
              ${items.map(it => {
                  const checked = !!app.state.closingChecklistState[it.id];
                  return `<label class="flex items-start gap-2 p-2 rounded-xl border cursor-pointer transition ${checked ? 'bg-emerald-50/70 border-emerald-200 text-emerald-950' : 'bg-white border-gray-200 text-gray-700'}">
                    <input type="checkbox" ${checked ? 'checked' : ''} onchange="posOps.toggleClosingCheck('${escJs(it.id)}', this.checked)" class="mt-0.5 w-4 h-4 accent-emerald-600 flex-shrink-0">
                    <span class="text-[11px] font-semibold leading-snug">${esc(it.label)}</span>
                  </label>`;
              }).join('')}
            </div>
          </div>
        `;
    }

    function toggleClosingCheck(id, val) {
        if (!app.state.closingChecklistState) app.state.closingChecklistState = {};
        app.state.closingChecklistState[id] = !!val;
        renderShiftOpsEnhancements();
    }

    function validateClosingChecklist() {
        const items = getClosingChecklistItems();
        const missing = items.filter(it => !app.state.closingChecklistState?.[it.id]);
        return { ok: missing.length === 0, missing, total: items.length, checkedIds: items.filter(it => app.state.closingChecklistState?.[it.id]).map(it => it.label) };
    }

    // --- DURIAN TITIP (KEEP) & RETUR GARANSI ---
    function openDurianHoldsModal() {
        injectOpsModalsOnce();
        const dhSel = document.getElementById('dhQuickPickProdSelect');
        if (dhSel) {
            const allFruits = [...(app.state.inventory || [])]
                .filter(p => p.category !== '📦 Bahan & Perlengkapan')
                .sort((a, b) => {
                    const da = isDurianItem(a) ? 0 : 1;
                    const db = isDurianItem(b) ? 0 : 1;
                    if (da !== db) return da - db;
                    return (a.name || '').localeCompare(b.name || '', 'id');
                });
            dhSel.innerHTML = '<option value="">-- Pilih cepat jenis durian/buah --</option>' +
                allFruits.map(p => `<option value="${esc(p.id)}">${esc(p.name)}</option>`).join('');
            dhSel.value = '';
            bindFruitPicker('dhQuickPickProdSelect', {
                products: allFruits,
                placeholder: 'Cari durian (Bawor, Montong, Musang King) atau buah...'
            });
        }
        renderDurianHoldsList();
        document.getElementById('durianHoldsModal').classList.remove('hidden');
    }

    function onDurianQuickPickChange() {
        const pid = document.getElementById('dhQuickPickProdSelect')?.value;
        const p = (app.state.inventory || []).find(i => i.id === pid);
        if (!p) return;
        const lblInp = document.getElementById('dhItemLabel');
        if (lblInp) {
            lblInp.value = `${p.name} — `;
            lblInp.focus();
        }
        const priceInp = document.getElementById('dhPrice');
        if (priceInp && !priceInp.value.trim() && Number(p.price) > 0) {
            app.setCurrencyInputVal(priceInp, Number(p.price), { allowZero: true });
        }
    }

    function setDurianHoldFilter(st) {
        app.state.durianHoldFilter = st;
        ['active', 'done'].forEach(k => {
            const b = document.getElementById(`dhFilter-${k}`);
            if (b) b.className = k === st ? 'px-3 py-1.5 rounded-xl text-xs font-extrabold bg-amber-600 text-white' : 'px-3 py-1.5 rounded-xl text-xs font-bold bg-gray-100 text-gray-700';
        });
        renderDurianHoldsList();
    }

    async function saveDurianHold() {
        const holdType = document.getElementById('dhType').value || 'keep';
        const customerName = (document.getElementById('dhCustomer').value || '').trim();
        const customerPhone = (document.getElementById('dhPhone').value || '').trim();
        const paymentStatus = document.getElementById('dhPayStatus').value || 'Lunas';
        const itemLabel = (document.getElementById('dhItemLabel').value || '').trim();
        const totalPrice = parseRp(document.getElementById('dhPrice').value);
        const pickupEst = (document.getElementById('dhPickupEst').value || '').trim() || '-';
        const note = (document.getElementById('dhNote').value || '').trim();
        if (!customerName || !itemLabel) return app.showAlert('Nama pelanggan dan jenis durian wajib diisi.');

        const id = app.generateUniqueId('DUR');
        const rec = {
            id, holdType, customerName, customerPhone, itemLabel, totalPrice,
            paymentStatus, pickupEst, note, status: 'active',
            createdAt: new Date().toISOString(), createdBy: app.state.currentCashier || 'Staf',
            updatedAt: new Date().toISOString()
        };
        if (app.state.isOfflineMode) { app.state.durianHolds.unshift(rec); app.saveOfflineState(); }
        else if (getUser() && getDb()) await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'durian_holds', id), rec);

        document.getElementById('durianHoldForm').reset();
        renderDurianHoldsList();
        updateBadgesAndWidgets();
    }

    async function markDurianHoldDone(id) {
        const rec = (app.state.durianHolds || []).find(x => x.id === id);
        if (!rec) return;
        rec.status = 'picked_up';
        rec.resolvedAt = new Date().toISOString();
        rec.resolvedBy = app.state.currentCashier || 'Staf';
        rec.updatedAt = rec.resolvedAt;
        if (app.state.isOfflineMode) app.saveOfflineState();
        else if (getUser() && getDb()) await setDoc(doc(getDb(), 'artifacts', getAppId(), 'public', 'data', 'durian_holds', id), rec, { merge: true });
        renderDurianHoldsList();
        updateBadgesAndWidgets();
    }

    function renderDurianHoldsList() {
        const box = document.getElementById('durianHoldsList');
        if (!box) return;
        const isAct = app.state.durianHoldFilter === 'active';
        const rows = (app.state.durianHolds || []).filter(r => isAct ? r.status === 'active' : r.status !== 'active');
        const cnt = document.getElementById('dhCountLabel');
        if (cnt) cnt.textContent = `${rows.length} catatan`;
        box.innerHTML = rows.length === 0
            ? `<div class="p-5 rounded-2xl border border-gray-200 text-center text-gray-400">Belum ada catatan ${isAct ? 'aktif di toko' : 'yang selesai'}.</div>`
            : rows.map(r => `
              <div class="p-3 rounded-2xl border ${r.holdType === 'retur' ? 'bg-red-50/50 border-red-200' : 'bg-white border-amber-200'} flex flex-wrap items-center justify-between gap-2">
                <div class="space-y-0.5 min-w-0">
                  <div class="flex flex-wrap items-center gap-1.5">
                    <span class="px-2 py-0.5 rounded-full text-[10px] font-black ${r.holdType === 'retur' ? 'bg-red-100 text-red-700' : 'bg-amber-100 text-amber-900'}">${r.holdType === 'retur' ? 'RETUR / GARANSI' : 'TITIP / KEEP'}</span>
                    <span class="font-extrabold text-gray-900">${esc(r.customerName)}</span>
                    ${r.customerPhone ? `<span class="text-[10.5px] font-mono text-gray-500">${esc(r.customerPhone)}</span>` : ''}
                    <span class="px-1.5 py-0.5 rounded bg-gray-100 text-gray-700 text-[10px] font-bold">${esc(r.paymentStatus)}</span>
                  </div>
                  <div class="font-bold text-gray-800">${esc(r.itemLabel)} ${r.totalPrice > 0 ? `• <span class="text-nutri-brown">${rp(r.totalPrice)}</span>` : ''}</div>
                  <div class="text-[10.5px] text-gray-500">Ambil: <strong>${esc(r.pickupEst || '-')}</strong> • Dicatat: ${esc(r.createdBy || '-')}${r.note ? ` • 📝 ${esc(r.note)}` : ''}</div>
                </div>
                ${r.status === 'active' ? `<button type="button" onclick="posOps.markDurianHoldDone('${escJs(r.id)}')" class="px-3 py-1.5 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white font-extrabold text-[11px] shadow-sm whitespace-nowrap"><i class="fa-solid fa-check mr-1"></i> Selesai / Diambil</button>` : `<span class="text-[10.5px] font-bold text-emerald-700">✅ Selesai (${esc(r.resolvedBy || '-')})</span>`}
              </div>
            `).join('');
    }

    // --- TOMBOL STOK MENIPIS / MINTA KULAKAN ---
    async function toggleLowStockRequest(productId) {
        const p = (app.state.inventory || []).find(i => i.id === productId);
        if (!p) return;
        const currentlyFlagged = !!p.lowStockRequested;
        if (currentlyFlagged) {
            await app.saveProductToCloud({ ...p, lowStockRequested: false, lowStockNote: '', lowStockRequestedBy: '', lowStockRequestedAt: '' });
            await app.syncInventoryFromServer(false).catch(() => {});
            updateBadgesAndWidgets();
            return;
        }
        app.showPrompt(`Tandai "${p.name}" untuk Daftar Minta Kulakan?\nTulis catatan jumlah/kebutuhan (misal: "1 krat" atau "habis sore ini"):`, async (noteVal) => {
            await app.saveProductToCloud({
                ...p,
                lowStockRequested: true,
                lowStockNote: String(noteVal || '').trim() || 'Stok menipis',
                lowStockRequestedBy: app.state.currentCashier || 'Staf',
                lowStockRequestedAt: new Date().toISOString()
            });
            await app.syncInventoryFromServer(false).catch(() => {});
            updateBadgesAndWidgets();
            app.showAlert(`"${p.name}" masuk Daftar Minta Kulakan Owner!`);
        }, false);
    }

    async function quickAddRestockRequest() {
        const pid = document.getElementById('reqQuickAddProdSelect')?.value;
        const noteInp = document.getElementById('reqQuickAddNote');
        const p = (app.state.inventory || []).find(i => i.id === pid);
        if (!p) return app.showAlert('Cari dan pilih buah yang ingin ditandai terlebih dahulu.');
        const noteVal = (noteInp?.value || '').trim() || 'Stok menipis';
        await app.saveProductToCloud({
            ...p,
            lowStockRequested: true,
            lowStockNote: noteVal,
            lowStockRequestedBy: app.state.currentCashier || 'Staf',
            lowStockRequestedAt: new Date().toISOString()
        });
        await app.syncInventoryFromServer(false).catch(() => {});
        if (noteInp) noteInp.value = '';
        updateBadgesAndWidgets();
        openRestockRequestBoard();
    }

    function openRestockRequestBoard() {
        injectOpsModalsOnce();
        const reqSel = document.getElementById('reqQuickAddProdSelect');
        if (reqSel) {
            const unflagged = [...(app.state.inventory || [])]
                .filter(p => p.active !== false && !p.lowStockRequested)
                .sort((a, b) => (a.name || '').localeCompare(b.name || '', 'id'));
            reqSel.innerHTML = '<option value="">-- Cari buah yang perlu dikulak --</option>' +
                unflagged.map(p => `<option value="${esc(p.id)}">${esc(p.name)}</option>`).join('');
            reqSel.value = '';
            bindFruitPicker('reqQuickAddProdSelect', {
                products: unflagged,
                placeholder: 'Cari nama buah / bahan yang mulai habis...'
            });
        }
        const box = document.getElementById('restockRequestList');
        const flagged = (app.state.inventory || []).filter(p => p.lowStockRequested);
        if (box) {
            box.innerHTML = flagged.length === 0
                ? '<div class="p-6 text-center text-gray-400">Belum ada permintaan kulakan. Cari &amp; tandai buah di atas bila ada stok mulai menipis.</div>'
                : flagged.map(p => `
                  <div class="p-3 rounded-2xl border border-rose-200 bg-rose-50/40 flex items-center justify-between gap-2">
                    <div class="min-w-0">
                      <div class="font-extrabold text-gray-900">${esc(p.name)}</div>
                      <div class="text-[11px] text-rose-700 font-bold">Catatan: ${esc(p.lowStockNote || 'Menipis')} • Sisa: ${esc(app.formatStockDisplay(p.stock, p.unit))}</div>
                      <div class="text-[10px] text-gray-500">Dilaporkan: ${esc(p.lowStockRequestedBy || 'Staf')}</div>
                    </div>
                    <div class="flex items-center gap-1.5 flex-shrink-0">
                      <button type="button" onclick="document.getElementById('restockRequestModal').classList.add('hidden'); posOps.openSmartPurchaseModal('${escJs(p.id)}');" class="px-2.5 py-1.5 rounded-xl bg-amber-600 text-white font-extrabold text-[11px]">Kulak</button>
                      <button type="button" onclick="posOps.toggleLowStockRequest('${escJs(p.id)}').then(() => posOps.openRestockRequestBoard())" class="px-2 py-1.5 rounded-xl bg-white border border-gray-300 text-gray-600 font-bold text-[11px]" title="Hapus tanda"><i class="fa-solid fa-check"></i></button>
                    </div>
                  </div>
                `).join('');
        }
        document.getElementById('restockRequestModal').classList.remove('hidden');
    }

    function copyRestockRequestsWa() {
        const flagged = (app.state.inventory || []).filter(p => p.lowStockRequested);
        if (flagged.length === 0) return app.showAlert('Belum ada daftar minta kulakan.');
        const lines = ['*DAFTAR MINTA KULAKAN NUTRIFRESH*', ...flagged.map(p => `• ${p.name} (${p.lowStockNote || 'menipis'}, sisa ${app.formatStockDisplay(p.stock, p.unit)})`)];
        navigator.clipboard?.writeText(lines.join('\n')).then(() => app.showAlert('Daftar minta kulakan disalin ke clipboard!'));
    }

    async function clearAllRestockRequests() {
        const flagged = (app.state.inventory || []).filter(p => p.lowStockRequested);
        for (const p of flagged) {
            await app.saveProductToCloud({ ...p, lowStockRequested: false, lowStockNote: '' });
        }
        await app.syncInventoryFromServer(false).catch(() => {});
        updateBadgesAndWidgets();
        openRestockRequestBoard();
    }

    // --- UPGRADE PO PARSEL: PENGINGAT BAHAN PO BESOK, MULTI-HARI, & NOTA A4 RESMI PT ---
    function renderPoStockAlertBanner() {
        const box = document.getElementById('poTomorrowStockAlertBox');
        if (!box) return;
        const today = app.getDateStrOffset(0);
        const tomorrow = app.getDateStrOffset(1);
        const upcoming = (app.state.parcelOrders || []).filter(po =>
            !['Selesai', 'Dibatalkan'].includes(po.orderStatus) &&
            (po.items || []).some(it => it.deliveryDate === today || it.deliveryDate === tomorrow)
        );
        if (upcoming.length === 0) { box.classList.add('hidden'); return; }
        let totalPcs = 0, paketAcara = 0, parsel = 0;
        const notes = [];
        upcoming.forEach(po => {
            (po.items || []).forEach(it => {
                if (it.deliveryDate !== today && it.deliveryDate !== tomorrow) return;
                const q = Math.max(1, parseInt(it.qty, 10) || 1);
                totalPcs += q;
                if (/paket/i.test(it.parcelType || '')) paketAcara += q; else parsel += q;
                if (it.note) notes.push(it.note);
            });
        });
        const lowFruits = (app.state.inventory || []).filter(p =>
            p.active !== false && ['Buah Lokal', 'Buah Impor'].includes(p.category) && app.isProductCriticalStock(p)
        ).slice(0, 6);
        box.classList.remove('hidden');
        box.innerHTML = `
          <div class="bg-amber-50 border border-amber-300 rounded-2xl p-3.5 flex flex-col sm:flex-row sm:items-center justify-between gap-2.5 text-xs">
            <div class="space-y-1">
              <div class="font-black text-amber-950 flex items-center gap-1.5">
                <i class="fa-solid fa-bell text-amber-600"></i>
                <span>Pengingat Stok Bahan PO (Hari Ini &amp; Besok): ${totalPcs} unit (${parsel} Parsel, ${paketAcara} Paket Acara)</span>
              </div>
              <p class="text-[11px] text-amber-900">Pastikan stok pisang, anggur, kelengkeng, jeruk, keranjang &amp; box aman sebelum dirakit.${lowFruits.length > 0 ? ` <strong class="text-red-700">Stok tipis saat ini: ${lowFruits.map(f => esc(f.name)).join(', ')}.</strong>` : ''}</p>
            </div>
            <button type="button" onclick="posOps.openSmartPurchaseModal()" class="px-3.5 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 text-white font-extrabold text-[11px] whitespace-nowrap self-start sm:self-center">Catat Kulakan</button>
          </div>
        `;
    }

    function repeatPosPoDraftMultiDays() {
        const countStr = prompt('Ulangi item PO terakhir untuk berapa hari berturut-turut ke depan? (Misal: 3 untuk +3 hari berikutnya seperti pesanan rutin Tue–Fri)', '3');
        const days = Math.min(14, Math.max(1, parseInt(countStr || '0', 10) || 0));
        if (!days) return;
        if (!Array.isArray(app.state.posPoDraftItems) || app.state.posPoDraftItems.length === 0) {
            const built = app.buildPosPoItemFromForm();
            if (!built) return;
            app.state.posPoDraftItems.push(built);
        }
        const base = app.state.posPoDraftItems[app.state.posPoDraftItems.length - 1];
        const baseDate = new Date((base.deliveryDate || app.getDateStrOffset(1)) + 'T00:00:00');
        for (let i = 1; i <= days; i++) {
            const d = new Date(baseDate.getTime() + i * 86400000);
            const nextStr = d.toISOString().slice(0, 10);
            const clone = JSON.parse(JSON.stringify(base));
            clone.deliveryDate = nextStr;
            app.state.posPoDraftItems.push(clone);
        }
        app.renderPosPoDraftItems();
        app.showAlert(`Berhasil menggandakan jadwal untuk ${days} hari berikutnya!`);
    }

    let _lastOfficialInvoiceJob = { name: 'Nota_Resmi_NutriFresh', html: '' };

    function buildOfficialInvoiceHtml(payload, logoSrc) {
        const shopAddr = app.state.settings?.shopAddress || 'Jl. Rinjani, Kec. Cilacap Tengah, Kab. Cilacap';
        const shopWa = app.state.settings?.waNumber || '0856-4760-6292';
        const bankInfo = app.state.settings?.bankTransferInfo || 'Bank Mandiri / BCA a.n. NutriFresh Cilacap';
        const total = Number(payload.total) || 0;
        const subtotal = Number(payload.subtotal != null ? payload.subtotal : total) || total;
        const discount = Number(payload.discount) || 0;
        const paid = Number(payload.paid) || 0;
        const remaining = Math.max(0, total - paid);
        const statusText = String(payload.status || (remaining <= 0 ? 'LUNAS' : (paid > 0 ? 'DP' : 'BELUM BAYAR')));
        const isLunas = /lunas/i.test(statusText);
        const isDp = /^dp$/i.test(statusText.trim());
        const stBg = isLunas ? '#dcfce7' : (isDp ? '#fef3c7' : '#fee2e2');
        const stFg = isLunas ? '#166534' : (isDp ? '#92400e' : '#b91c1c');
        const stBd = isLunas ? '#86efac' : (isDp ? '#fcd34d' : '#fca5a5');
        const logoHtml = logoSrc
            ? `<img src="${esc(logoSrc)}" alt="NutriFresh" style="height:58px;width:auto;object-fit:contain;display:block;margin-bottom:6px;">`
            : `<h1 style="margin:0;font-size:21px;color:#1b5e20;letter-spacing:.4px;">NUTRIFRESH BUAH &amp; PARSEL</h1>`;

        const rowsHtml = (payload.rows || []).map((r, idx) => `
          <tr style="background:${idx % 2 === 1 ? '#f8fafc' : '#ffffff'};">
            <td style="padding:9px 8px;border:1px solid #cbd5e1;text-align:center;color:#475569;font-weight:700;">${idx + 1}</td>
            <td style="padding:9px 10px;border:1px solid #cbd5e1;">
              <div style="font-weight:800;color:#0f172a;">${esc(r.title)}</div>
              ${r.sub ? `<div style="font-size:11px;color:#64748b;margin-top:2px;line-height:1.4;">${esc(r.sub)}</div>` : ''}
            </td>
            <td style="padding:9px 8px;border:1px solid #cbd5e1;text-align:center;white-space:nowrap;font-weight:700;">${esc(r.qtyLabel)}</td>
            <td style="padding:9px 8px;border:1px solid #cbd5e1;text-align:right;white-space:nowrap;">${rp(r.unitPrice)}</td>
            <td style="padding:9px 10px;border:1px solid #cbd5e1;text-align:right;white-space:nowrap;font-weight:800;color:#0f172a;">${rp(r.subtotal)}</td>
          </tr>`).join('');

        return `<!DOCTYPE html><html lang="id"><head><meta charset="utf-8"><title>Nota Resmi ${esc(payload.code)}</title>
        <style>
          @page { size: A4; margin: 12mm; }
          * { box-sizing: border-box; }
          body { font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Arial, sans-serif; color: #0f172a; margin: 0; padding: 18px; background: #f1f5f9; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
          .sheet { max-width: 780px; margin: 0 auto; background: #ffffff; border: 1.5px solid #cbd5e1; border-radius: 16px; overflow: hidden; box-shadow: 0 12px 32px -12px rgba(15,23,42,.14); }
          .accent { height: 7px; background: linear-gradient(90deg, #3f7a20 0%, #65a30d 65%, #a3e635 100%); }
          .inner { padding: 24px 28px 26px; }
          .head { display: flex; justify-content: space-between; align-items: flex-start; gap: 18px; border-bottom: 2px solid #e2e8f0; padding-bottom: 14px; margin-bottom: 16px; }
          .brand p { margin: 2px 0 0; font-size: 11.5px; color: #475569; line-height: 1.45; }
          .meta { text-align: right; font-size: 11.5px; color: #334155; line-height: 1.55; flex-shrink: 0; }
          .meta h2 { margin: 0 0 4px; font-size: 17px; font-weight: 900; letter-spacing: .04em; color: #0f172a; white-space: nowrap; }
          .status-badge { display: inline-block; margin-top: 4px; padding: 3px 11px; border-radius: 999px; font-size: 10.5px; font-weight: 900; letter-spacing: .04em; background: ${stBg}; color: ${stFg}; border: 1px solid ${stBd}; }
          .cust-card { display: flex; justify-content: space-between; gap: 16px; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 12px; padding: 11px 14px; font-size: 12px; margin-bottom: 14px; }
          table { width: 100%; border-collapse: collapse; font-size: 12px; font-variant-numeric: tabular-nums; }
          th { background: #eef6e7; color: #1f440e; padding: 9px 8px; border: 1px solid #cbd5e1; text-align: left; font-weight: 800; text-transform: uppercase; font-size: 10.5px; letter-spacing: .04em; }
          .summary { display: flex; justify-content: space-between; gap: 18px; margin-top: 16px; font-size: 12px; }
          .terbilang { flex: 1; background: #f8fafc; border: 1px dashed #94a3b8; padding: 11px 13px; border-radius: 10px; }
          .totals { width: 270px; font-variant-numeric: tabular-nums; }
          .totals .trow { display: flex; justify-content: space-between; padding: 5px 0; border-bottom: 1px solid #f1f5f9; }
          .grand { margin-top: 8px; padding: 10px 12px; border-radius: 10px; background: #eef6e7; border: 1.5px solid #86c157; display: flex; justify-content: space-between; font-size: 14.5px; font-weight: 900; color: #1f440e; }
          .signs { display: flex; justify-content: space-between; margin-top: 34px; text-align: center; font-size: 11.5px; color: #475569; }
          .signs > div { width: 210px; }
          .sigline { margin-top: 52px; border-top: 1px solid #64748b; padding-top: 5px; font-weight: 800; color: #0f172a; }
          .foot { margin-top: 18px; padding-top: 10px; border-top: 1px dashed #e2e8f0; display: flex; justify-content: space-between; font-size: 10px; color: #94a3b8; }
          @media print { body { background: #fff; padding: 0; } .sheet { border: none; border-radius: 0; box-shadow: none; } .inner { padding: 8px 4px; } }
        </style></head><body>
          <div class="sheet">
            <div class="accent"></div>
            <div class="inner">
              <div class="head">
                <div class="brand">
                  ${logoHtml}
                  <p><strong>NutriFresh Buah &amp; Parsel</strong><br>${esc(shopAddr)}<br>WhatsApp: ${esc(shopWa)}</p>
                </div>
                <div class="meta">
                  <h2>INVOICE / NOTA RESMI</h2>
                  <div>No. Nota: <strong>${esc(payload.code)}</strong></div>
                  <div>Tanggal: ${esc(payload.dateText)}</div>
                  <div><span class="status-badge">${esc(statusText.toUpperCase())}</span></div>
                </div>
              </div>

              <div class="cust-card">
                <div>
                  <div style="font-size:10px;font-weight:800;color:#64748b;text-transform:uppercase;letter-spacing:.04em;">Kepada Yth.</div>
                  <div style="font-size:13.5px;font-weight:900;color:#0f172a;margin-top:2px;">${esc(payload.customerName)}${payload.institution ? ` — ${esc(payload.institution)}` : ''}</div>
                  ${payload.customerPhone ? `<div style="font-size:11.5px;color:#475569;margin-top:2px;">Kontak: ${esc(payload.customerPhone)}</div>` : ''}
                </div>
                ${payload.paymentMethod ? `<div style="text-align:right;"><div style="font-size:10px;font-weight:800;color:#64748b;text-transform:uppercase;letter-spacing:.04em;">Metode Bayar</div><div style="font-size:12.5px;font-weight:800;color:#0f172a;margin-top:2px;">${esc(payload.paymentMethod)}</div>${payload.cashier ? `<div style="font-size:11px;color:#64748b;margin-top:2px;">Kasir: ${esc(payload.cashier)}</div>` : ''}</div>` : ''}
              </div>

              <table>
                <thead>
                  <tr>
                    <th style="width:36px;text-align:center;">No</th>
                    <th>Uraian Pesanan / Produk</th>
                    <th style="width:74px;text-align:center;">Qty</th>
                    <th style="width:112px;text-align:right;">Harga Satuan</th>
                    <th style="width:124px;text-align:right;">Jumlah</th>
                  </tr>
                </thead>
                <tbody>${rowsHtml}</tbody>
              </table>

              <div class="summary">
                <div class="terbilang">
                  <div style="font-size:10px;color:#64748b;font-weight:800;letter-spacing:.04em;">TERBILANG:</div>
                  <div style="font-style:italic;font-weight:800;color:#1e293b;margin-top:3px;line-height:1.4;">"${esc(numberToTerbilang(total))}"</div>
                  <div style="font-size:11px;color:#475569;margin-top:9px;padding-top:7px;border-top:1px solid #e2e8f0;"><strong>Pembayaran Transfer:</strong><br>${esc(bankInfo)}</div>
                </div>
                <div class="totals">
                  ${discount > 0 ? `<div class="trow"><span>Subtotal</span><span>${rp(subtotal)}</span></div><div class="trow" style="color:#15803d;font-weight:700;"><span>Diskon</span><span>- ${rp(discount)}</span></div>` : ''}
                  <div class="trow"><span>Total Tagihan</span><strong>${rp(total)}</strong></div>
                  <div class="trow"><span>${payload.paidLabel || 'Uang Muka / DP'}</span><span>${rp(paid)}</span></div>
                  <div class="grand"><span>${remaining <= 0 ? 'Status' : 'Sisa Tagihan'}</span><span>${remaining <= 0 ? 'LUNAS' : rp(remaining)}</span></div>
                </div>
              </div>

              <div class="signs">
                <div>Penerima / Pemesan,<div class="sigline">${esc(payload.customerName)}</div></div>
                <div>Hormat Kami,<div class="sigline">NutriFresh Cilacap</div></div>
              </div>

              <div class="foot">
                <span>Terima kasih atas kepercayaan Anda berbelanja di NutriFresh.</span>
                <span>Nota Resmi A4 • ${esc(payload.code)}</span>
              </div>
            </div>
          </div>
        </body></html>`;
    }

    function openOfficialInvoicePreview(title, jobName, html) {
        injectOpsModalsOnce();
        _lastOfficialInvoiceJob = { name: jobName, html };
        const tEl = document.getElementById('officialInvModalTitle');
        if (tEl) tEl.textContent = title || 'Pratinjau Nota Resmi A4';
        const fr = document.getElementById('officialInvPreviewFrame');
        if (fr) fr.srcdoc = html;
        const modal = document.getElementById('officialInvoicePreviewModal');
        if (modal) modal.classList.remove('hidden');
    }

    function executeOfficialInvoicePrint() {
        if (!_lastOfficialInvoiceJob || !_lastOfficialInvoiceJob.html) return;
        if (typeof window.nfPrintHtmlSafe === 'function') {
            window.nfPrintHtmlSafe(_lastOfficialInvoiceJob.name, _lastOfficialInvoiceJob.html);
            return;
        }
        const win = window.open('', '_blank', 'width=860,height=900');
        if (win) {
            win.document.open();
            win.document.write(_lastOfficialInvoiceJob.html);
            win.document.close();
        } else {
            app.showAlert('Pop-up cetak diblokir browser. Izinkan pop-up untuk mencetak Nota A4.');
        }
    }

    async function printOfficialPoInvoice(poId) {
        const po = (app.state.parcelOrders || []).find(x => x.id === poId);
        if (!po) return app.showAlert('Data PO tidak ditemukan.');
        const total = Number(po.totalAmount) || 0;
        const dp = po.paymentStatus === 'Lunas' ? total : (Number(po.dpAmount) || 0);
        const rows = (po.items || []).map((it) => {
            const addons = (it.addons || []).length ? ` (${it.addons.join(', ')})` : '';
            const dests = it.deliveryMode === 'Diantar' && Array.isArray(it.destinations)
                ? it.destinations.map(d => `${d.qty}x ${d.address}`).join('; ')
                : 'Diambil di Toko';
            return {
                title: `${it.parcelType || 'Parsel'}${addons}`,
                sub: `Jadwal: ${it.deliveryDate || po.deliveryDate || '-'} ${it.deliveryTime || ''} • ${dests}${it.note ? ` • ${it.note}` : ''}`.trim(),
                qtyLabel: `${it.qty || 1} Pkt`,
                unitPrice: Number(it.unitPrice) || 0,
                subtotal: Number(it.subtotal) || 0
            };
        });
        const logoSrc = typeof window.nfGetLogoDataUrl === 'function' ? await window.nfGetLogoDataUrl() : '';
        const html = buildOfficialInvoiceHtml({
            code: po.orderCode || po.id,
            dateText: new Date().toLocaleDateString('id-ID', { day: 'numeric', month: 'long', year: 'numeric' }),
            status: po.paymentStatus || 'Belum Bayar',
            customerName: po.customerName || 'Pelanggan',
            institution: po.institution || '',
            customerPhone: po.customerPhone && po.customerPhone !== '-' ? po.customerPhone : '',
            rows,
            total,
            paid: dp,
            paidLabel: po.paymentStatus === 'Lunas' ? 'Dibayar (Lunas)' : 'Uang Muka / DP'
        }, logoSrc);
        openOfficialInvoicePreview(`Nota Resmi A4 • ${po.orderCode || po.id}`, `Nota_Resmi_${po.orderCode || po.id}`, html);
    }

    async function printOfficialTxInvoice(txOrId) {
        const tx = (typeof txOrId === 'string')
            ? (app.state.transactions || []).find(x => x.id === txOrId)
            : (txOrId || app.state.activeDigitalReceiptTx);
        if (!tx) return app.showAlert('Data transaksi tidak ditemukan.');
        const items = Array.isArray(tx.items) ? tx.items : [];
        const rows = items.map((it) => ({
            title: it.name || 'Produk',
            sub: it.itemNote ? String(it.itemNote) : '',
            qtyLabel: typeof app.formatStockDisplay === 'function' ? app.formatStockDisplay(it.qty, it.unit) : String(it.qty || 1),
            unitPrice: Number(it.price) || 0,
            subtotal: Number(it.subtotal) || 0
        }));
        const total = Number(tx.total) || 0;
        const discount = Number(tx.totalDiscount) || 0;
        const subtotal = total + discount;
        const isUnpaid = /piutang|tempo|belum/i.test(String(tx.paymentStatus || tx.paymentMethod || '')) && !tx.piutangPaidAt;
        const paid = isUnpaid ? 0 : total;
        const logoSrc = typeof window.nfGetLogoDataUrl === 'function' ? await window.nfGetLogoDataUrl() : '';
        const txDate = tx.date ? new Date(tx.date) : new Date();
        const html = buildOfficialInvoiceHtml({
            code: tx.id || 'TRX',
            dateText: txDate.toLocaleDateString('id-ID', { day: 'numeric', month: 'long', year: 'numeric' }),
            status: isUnpaid ? 'PIUTANG / TEMPO' : 'LUNAS',
            customerName: (tx.customerName && tx.customerName !== '-') ? tx.customerName : 'Pelanggan NutriFresh',
            institution: tx.institution || '',
            customerPhone: (tx.customerPhone && tx.customerPhone !== '-') ? tx.customerPhone : '',
            paymentMethod: tx.paymentMethod || 'Tunai',
            cashier: tx.cashier || '',
            rows,
            subtotal,
            discount,
            total,
            paid,
            paidLabel: isUnpaid ? 'Sudah Dibayar' : 'Dibayar'
        }, logoSrc);
        openOfficialInvoicePreview(`Nota Resmi A4 • ${tx.id || 'TRX'}`, `Nota_Resmi_${tx.id || 'TRX'}`, html);
    }

    // --- UPDATE BADGES ---
    function updateBadgesAndWidgets() {
        const activeCfdList = (app.state.cfdSessions || []).filter(s => s.status === 'active');
        const activeCfd = activeCfdList.length;
        const cfdBadge = document.getElementById('btnCfdActiveBadge');
        if (cfdBadge) {
            cfdBadge.textContent = activeCfd > 0 ? `${activeCfd} AKTIF` : '';
            cfdBadge.classList.toggle('hidden', activeCfd === 0);
        }
        const activeDh = (app.state.durianHolds || []).filter(r => r.status === 'active').length;
        const dhBadge = document.getElementById('btnDurianHoldBadge');
        if (dhBadge) {
            dhBadge.textContent = activeDh > 0 ? String(activeDh) : '';
            dhBadge.classList.toggle('hidden', activeDh === 0);
        }
        const reqCount = (app.state.inventory || []).filter(p => p.lowStockRequested).length;
        const reqBadge = document.getElementById('btnRestockReqBadge');
        if (reqBadge) {
            reqBadge.textContent = reqCount > 0 ? String(reqCount) : '';
            reqBadge.classList.toggle('hidden', reqCount === 0);
        }
        // Gabungan lencana di tombol ringkas "Menu Stok" (Opsi 1)
        const totalAlerts = activeCfd + activeDh + reqCount;
        const menuTotalBadge = document.getElementById('btnStockMenuTotalBadge');
        if (menuTotalBadge) {
            menuTotalBadge.textContent = totalAlerts > 0 ? String(totalAlerts) : '';
            menuTotalBadge.classList.toggle('hidden', totalAlerts === 0);
        }
        // Strip tipis pengingat jika CFD sedang berlangsung (langsung bisa klik input pulang!)
        const strip = document.getElementById('stockOpsActiveStrip');
        if (strip) {
            if (activeCfd > 0) {
                const cur = activeCfdList[0];
                strip.classList.remove('hidden');
                strip.innerHTML = `<button type="button" onclick="posOps.openCfdModal()" class="w-full px-3.5 py-2 bg-teal-50 hover:bg-teal-100 border-b border-teal-200 text-teal-900 text-xs font-extrabold flex items-center justify-between gap-2 transition">
                    <span class="flex items-center gap-2 min-w-0 truncate"><span class="w-2 h-2 rounded-full bg-teal-600 flex-shrink-0"></span><span class="truncate">Event CFD sedang berlangsung: ${esc(cur.title || 'CFD')}</span></span>
                    <span class="text-[11px] text-teal-700 whitespace-nowrap flex-shrink-0">Input Pulang →</span>
                </button>`;
            } else {
                strip.classList.add('hidden');
                strip.innerHTML = '';
            }
        }
        renderPoStockAlertBanner();
    }

    // =========================================================================
    // 7. SPLIT BAYAR KASIR HELPER
    // =========================================================================
    function syncSplitPaymentFields(changed = 'qris') {
        const prepaidDpVal = Math.min(app.state.posTotal || 0, Math.max(0, Number(app.state.posPrepaidDpAmount) || 0));
        const netDue = Math.max(0, (app.state.posTotal || 0) - prepaidDpVal);
        const qInp = document.getElementById('paySplitQrisInput');
        const cInp = document.getElementById('paySplitCashInput');
        if (!qInp || !cInp) return;
        let qVal = parseRp(qInp.value);
        let cVal = parseRp(cInp.value);
        if (changed === 'qris') {
            qVal = Math.min(netDue, qVal);
            cVal = Math.max(0, netDue - qVal);
            app.setCurrencyInputVal(cInp, cVal, { allowZero: true });
        } else {
            cVal = Math.min(netDue, cVal);
            qVal = Math.max(0, netDue - cVal);
            app.setCurrencyInputVal(qInp, qVal, { allowZero: true });
        }
        const remEl = document.getElementById('paySplitStatusHint');
        const ok = (qVal + cVal) === netDue && qVal > 0 && cVal > 0;
        if (remEl) {
            remEl.textContent = ok
                ? `Pas: QRIS ${rp(qVal)} + Tunai ${rp(cVal)} = ${rp(netDue)}`
                : `Isi kedua nominal (QRIS > 0 & Tunai > 0) dengan total ${rp(netDue)}.`;
            remEl.className = ok ? 'text-[11px] font-extrabold text-emerald-700' : 'text-[11px] font-bold text-amber-700';
        }
        const btn = document.getElementById('btnProcessPayment');
        if (btn && app.state.posPaymentMethod === 'Split') btn.disabled = !ok;
        if (qVal > 0 && app.state.posPaymentMethod === 'Split') {
            app.renderPosDynamicQrisPreview(qVal, 'SPLIT-QRIS', true);
        }
    }

    function setSplitQrisPreset(qrisAmt) {
        const prepaidDpVal = Math.min(app.state.posTotal || 0, Math.max(0, Number(app.state.posPrepaidDpAmount) || 0));
        const netDue = Math.max(0, (app.state.posTotal || 0) - prepaidDpVal);
        const val = qrisAmt === 'half' ? Math.round(netDue / 2000) * 1000 : Math.min(Math.max(1000, netDue - 1000), qrisAmt);
        app.setCurrencyInputVal('paySplitQrisInput', val, { allowZero: true });
        syncSplitPaymentFields('qris');
    }

    const api = {
        isDurianItem,
        computeTxPaymentBreakdown,
        computeTransactionDurianSlice,
        computeDurianRecap,
        buildDurianExportSheets,
        buildStockFlowReport,
        numberToTerbilang,
        bindCloudListeners,
        renderReportExtras,
        renderStockFlowReport,
        renderStockFlowTableOnly,
        exportStockFlowExcel,
        setReportQuickFilter,
        jumpToDurianSalesTable,
        exportDurianReportExcel,
        toggleQrisVerified,
        openSettlePiutangModal,
        confirmSettlePiutang,
        openPriveTakeModal,
        onPriveProductChange,
        updatePrivePreview,
        processPriveTake,
        openQuickPricelistModal,
        toggleQuickPricelistEdit,
        renderQuickPricelistTable,
        saveQuickPricelistChanges,
        copyPricelistToWa,
        openSmartPurchaseModal,
        onSmartPurSupplierChange,
        setSmartPurMode,
        onSmartPurProductChange,
        addSmartPurPetiRow,
        updatePetiRow,
        removePetiRow,
        recalcSmartPurPreview,
        addCurrentItemToSmartPurchase,
        removeSmartPurItem,
        fillSmartPurPayPreset,
        recalcSmartPurPayment,
        triggerSmartPurPhoto,
        clearSmartPurPhoto,
        handleSmartPurPhoto,
        saveSmartPurchase,
        openCfdModal,
        addCfdDraftItem,
        removeCfdDraftItem,
        startCfdSession,
        recalcCfdClosePreview,
        closeCfdSession,
        renderShiftOpsEnhancements,
        toggleClosingCheck,
        validateClosingChecklist,
        openStockActionsSheet,
        closeStockActionsSheet,
        bindFruitPicker,
        openDurianHoldsModal,
        onDurianQuickPickChange,
        setDurianHoldFilter,
        saveDurianHold,
        markDurianHoldDone,
        toggleLowStockRequest,
        quickAddRestockRequest,
        openRestockRequestBoard,
        copyRestockRequestsWa,
        clearAllRestockRequests,
        renderPoStockAlertBanner,
        repeatPosPoDraftMultiDays,
        printOfficialPoInvoice,
        printOfficialTxInvoice,
        executeOfficialInvoicePrint,
        updateBadgesAndWidgets,
        syncSplitPaymentFields,
        setSplitQrisPreset,
        bridgePiutangToOfficeRpc,
        bridgePriveToOfficeRpc
    };

    window.posOps = api;
    return api;
}
