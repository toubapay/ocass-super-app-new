import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sixam_mart/features/noor_points/noor_points_api.dart';
import 'package:url_launcher/url_launcher.dart';

const Color _green = Color(0xFF0F4D3A);
const Color _sand = Color(0xFFF3EEE0);

/// "Mes points Noor": total, referral link, how to earn, redeeming, history.
class NoorPointsScreen extends StatefulWidget {
  const NoorPointsScreen({super.key});

  @override
  State<NoorPointsScreen> createState() => _NoorPointsScreenState();
}

class _NoorPointsScreenState extends State<NoorPointsScreen> {
  Map<String, dynamic>? _info;
  Map<String, dynamic>? _log;
  bool _loading = true;

  static const Map<String, (IconData, String, bool)> _options = {
    'airtime': (Icons.phone_android, 'Crédit téléphonique', true),
    'voucher': (Icons.local_offer_outlined, "Bon d'achat", false),
    'payout': (Icons.payments_outlined, 'Paiement Wave / Orange Money', true),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([NoorPointsApi.summary(), NoorPointsApi.history()]);
    if (!mounted) return;
    setState(() {
      _info = results[0];
      _log = results[1];
      _loading = false;
    });
  }

  String get _shareText => (_info?['share_text'] ?? '').toString();

  Future<void> _whatsapp() async {
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(_shareText)}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      SharePlus.instance.share(ShareParams(text: _shareText));
    }
  }

  void _redeem(String type, int min) {
    final pointsCtl = TextEditingController(text: '$min');
    final phoneCtl = TextEditingController();
    final needsPhone = _options[type]!.$3;
    final double rate = ((_info?['point_value_fcfa'] as num?) ?? 0).toDouble();
    String? error;
    bool busy = false;

    Get.bottomSheet(
      StatefulBuilder(builder: (context, setSheet) {
        final pts = int.tryParse(pointsCtl.text) ?? 0;
        return Container(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_options[type]!.$2, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            TextField(
              controller: pointsCtl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setSheet(() {}),
              decoration: InputDecoration(labelText: 'Points à utiliser (min. ${groupPoints(min)})', border: const OutlineInputBorder()),
            ),
            if (needsPhone) ...[
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: type == 'airtime' ? 'Numéro à recharger' : 'Numéro Wave ou Orange Money',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text('Valeur : ${groupPoints(pts * rate)} FCFA', style: const TextStyle(color: Color(0xFF5C6A64))),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white, padding: const EdgeInsets.all(14)),
                onPressed: busy
                    ? null
                    : () async {
                        setSheet(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          final msg = await NoorPointsApi.redeem(type, int.tryParse(pointsCtl.text) ?? 0, needsPhone ? phoneCtl.text.trim() : null);
                          Get.back();
                          Get.snackbar('Points Noor', msg, backgroundColor: _green, colorText: Colors.white, duration: const Duration(seconds: 6));
                          _load();
                        } catch (e) {
                          setSheet(() {
                            busy = false;
                            error = e.toString();
                          });
                        }
                      },
                child: Text(busy ? '…' : 'Valider'),
              ),
            ),
          ]),
        );
      }),
      isScrollControlled: true,
    );
  }

  Widget _card({required String title, required List<Widget> children}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _green)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _row(String left, String right, {String? sub, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(left),
              if (sub != null) Text(sub, style: const TextStyle(fontSize: 12, color: Color(0xFF8A958F))),
            ]),
          ),
          Text(right, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(title: const Text('Mes points Noor'), backgroundColor: _green, foregroundColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : info == null
              ? const Center(child: Text('Impossible de charger tes points. Réessaie.'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF6E500A), Color(0xFFB8901F), Color(0xFFC9A23C), Color(0xFF86650F)]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(children: [
                        const Text('Total de mes points', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        Text('${groupPoints(info['points'] as num?)} pts',
                            style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
                        Text('≈ ${groupPoints(info['value_fcfa'] as num?)} FCFA · ${groupPoints(info['earned_total'] as num?)} gagnés au total',
                            style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ]),
                    ),
                    _card(title: 'Mon lien de parrainage', children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: _sand, borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          Expanded(child: Text((info['share_link'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                          IconButton(
                            icon: const Icon(Icons.copy, size: 18),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: (info['share_link'] ?? '').toString()));
                              Get.snackbar('Points Noor', 'Lien copié');
                            },
                          ),
                        ]),
                      ),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _whatsapp,
                            icon: const Icon(Icons.chat, size: 18),
                            label: const Text('WhatsApp'),
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => SharePlus.instance.share(ShareParams(text: _shareText)),
                            icon: const Icon(Icons.share, size: 18),
                            label: const Text('Partager'),
                            style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      Text('Code : ${info['ref_code']} · ${info['friends_joined']} inscrit(s) · ${info['friends_ordered']} ont commandé',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF5C6A64))),
                    ]),
                    if ((info['rules'] as List?)?.isNotEmpty ?? false)
                      _card(title: 'Comment gagner des points', children: [
                        for (final r in info['rules'] as List) _row(r['label'].toString(), '+${groupPoints(r['points'] as num?)}'),
                      ]),
                    if ((info['redeem'] as List?)?.isNotEmpty ?? false)
                      _card(title: 'Utiliser mes points', children: [
                        Row(children: [
                          for (final o in info['redeem'] as List)
                            if (_options.containsKey(o['type']))
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: Opacity(
                                    opacity: (info['points'] as num) >= (o['min_points'] as num) ? 1 : 0.45,
                                    child: InkWell(
                                      onTap: (info['points'] as num) >= (o['min_points'] as num) ? () => _redeem(o['type'], (o['min_points'] as num).toInt()) : null,
                                      child: Container(
                                        height: 104,
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(color: _sand, borderRadius: BorderRadius.circular(12)),
                                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                          Icon(_options[o['type']]!.$1, color: _green),
                                          const SizedBox(height: 4),
                                          Text(_options[o['type']]!.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                          Text('dès ${groupPoints(o['min_points'] as num?)} pts', style: const TextStyle(fontSize: 11)),
                                        ]),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                        ]),
                      ]),
                    if (((_log?['requests'] as List?) ?? []).isNotEmpty)
                      _card(title: 'Mes demandes', children: [
                        for (final r in _log!['requests'] as List)
                          _row(
                            '${_options[r['type']]?.$2 ?? r['type']} · ${groupPoints(num.tryParse('${r['amount']}'))} FCFA${r['coupon_code'] != null ? ' · ${r['coupon_code']}' : ''}',
                            {'pending': 'En cours', 'done': 'Fait', 'rejected': 'Refusée'}[r['status']] ?? '${r['status']}',
                            sub: '${r['created_at']}'.split('T').first,
                            color: {'pending': Colors.orange, 'done': Colors.green, 'rejected': Colors.red}[r['status']],
                          ),
                      ]),
                    _card(title: 'Historique', children: [
                      if (((_log?['history'] as List?) ?? []).isEmpty)
                        const Text('Pas encore de points. Partage ton lien pour commencer !', style: TextStyle(color: Color(0xFF5C6A64))),
                      for (final h in (_log?['history'] as List?) ?? [])
                        _row(
                          '${h['label']}${h['reference'] != null ? ' · ${h['reference']}' : ''}',
                          '${(h['points'] as num) >= 0 ? '+' : '−'}${groupPoints((h['points'] as num).abs())}',
                          sub: '${h['date']}'.split(' ').first.split('T').first,
                          color: (h['points'] as num) >= 0 ? Colors.green[700] : Colors.red[700],
                        ),
                    ]),
                    const SizedBox(height: 24),
                  ]),
                ),
    );
  }
}
