import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:sixam_mart/api/api_client.dart';
import 'package:sixam_mart/common/widgets/custom_snackbar.dart';
import 'package:sixam_mart/features/splash/controllers/splash_controller.dart';
import 'package:sixam_mart/helper/price_converter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Airtime and bills paid directly (Wave, Orange Money, card) through
/// PayDunya, without the wallet. The backend records the purchase and returns
/// the payment page; once paid, the operator delivers it.
class ServicePay {
  static const String airtimeUri = '/api/v1/customer/service-pay/airtime';
  static const String billUri = '/api/v1/customer/service-pay/bill';
  static String statusUri(int id) => '/api/v1/customer/service-pay/$id';

  /// The wallet (electronic money) is switched off in the admin.
  static bool get walletOn => Get.find<SplashController>().configModel?.customerWalletStatus == 1;

  /// Starts the payment: opens PayDunya, then the waiting screen.
  /// Returns true when the payment page was opened.
  static Future<bool> start({required String type, required Map<String, dynamic> body}) async {
    final response = await Get.find<ApiClient>().postData(
      type == 'bill' ? billUri : airtimeUri,
      {...body, 'platform': 'app'},
      handleError: false,
    );
    final data = response.body;
    if (response.statusCode != 200 || data is! Map || data['redirect_link'] == null) {
      showCustomSnackBar(_error(data) ?? "Le paiement n'a pas pu démarrer. Réessaie.");
      return false;
    }
    final int id = int.tryParse('${data['id']}') ?? 0;
    final ok = await launchUrl(Uri.parse('${data['redirect_link']}'), mode: LaunchMode.externalApplication);
    if (!ok) {
      showCustomSnackBar("Impossible d'ouvrir la page de paiement.");
      return false;
    }
    Get.to(() => ServicePayStatusScreen(id: id, type: type));
    return true;
  }

  static String? _error(dynamic body) {
    if (body is! Map) return null;
    if (body['errors'] is List && (body['errors'] as List).isNotEmpty) {
      return '${(body['errors'] as List).first['message']}';
    }
    return body['message']?.toString();
  }
}

/// Follows the purchase after PayDunya: waiting, delivered, failed or to be
/// refunded. Checks every few seconds and when the app comes back on screen.
class ServicePayStatusScreen extends StatefulWidget {
  final int id;
  final String type;
  const ServicePayStatusScreen({super.key, required this.id, required this.type});

  @override
  State<ServicePayStatusScreen> createState() => _ServicePayStatusScreenState();
}

class _ServicePayStatusScreenState extends State<ServicePayStatusScreen> with WidgetsBindingObserver {
  Map<String, dynamic>? _s;
  Timer? _timer;
  bool _busy = false;

  bool get _waiting => _s == null || _s!['status'] == 'pending' || _s!['status'] == 'paid';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_waiting) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await Get.find<ApiClient>().getData(ServicePay.statusUri(widget.id), handleError: false);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.statusCode == 200 && r.body is Map) _s = Map<String, dynamic>.from(r.body);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final status = s?['status'];
    final ok = status == 'done';
    final bad = status == 'failed' || status == 'refund_needed' || status == 'refunded';
    final color = ok ? const Color(0xFF0F5A3C) : bad ? const Color(0xFFB3261E) : const Color(0xFF9A7209);
    final d = (s?['details'] as Map?) ?? {};
    final what = widget.type == 'airtime' ? 'Crédit · ${d['phone'] ?? ''}' : '${d['product_id'] ?? ''} · ${d['account_number'] ?? ''}';
    double num(String k) => double.tryParse('${s?[k] ?? 0}') ?? 0;

    return Scaffold(
      appBar: AppBar(title: Text(widget.type == 'airtime' ? 'Crédit téléphonique' : 'Payer une facture')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              if (s == null || (_waiting && !bad))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: SizedBox(width: 40, height: 40, child: CircularProgressIndicator(color: color)))
              else
                Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: color, size: 52),
              const SizedBox(height: 8),
              Text(s?['message']?.toString() ?? 'Paiement en attente de confirmation.',
                  textAlign: TextAlign.center, style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w800)),
              if (s != null) ...[
                const SizedBox(height: 6),
                Text('${PriceConverter.convertPrice(num('amount'))} · $what', textAlign: TextAlign.center, style: TextStyle(color: color)),
              ],
              if (s?['reference'] != null) Text('Référence : ${s!['reference']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
          ),
          if (s != null && num('fees') > 0) ...[
            const SizedBox(height: 16),
            _row('Montant', num('amount')),
            _row('Frais', num('fees')),
            const Divider(),
            _row('Total payé', num('total'), strong: true),
          ],
          if (_waiting) ...[
            const SizedBox(height: 16),
            const Text('Termine le paiement dans Wave ou Orange Money, puis reviens ici.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), label: const Text('Actualiser le statut')),
          ],
          if (widget.type == 'bill' && ok)
            const Padding(padding: EdgeInsets.only(top: 12), child: Text('Le code Woyofal et le reçu sont dans l’historique des factures.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54))),
          const SizedBox(height: 20),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F5A3C), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => Get.back(),
            child: const Text('Fermer'),
          ),
        ]),
      ),
    );
  }

  Widget _row(String label, double v, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w400))),
          Text(PriceConverter.convertPrice(v), style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w400)),
        ]),
      );
}
