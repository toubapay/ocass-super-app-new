import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sixam_mart/features/noor_points/noor_points_api.dart';
import 'package:sixam_mart/features/noor_points/noor_points_screen.dart';
import 'package:sixam_mart/helper/auth_helper.dart';
import 'package:sixam_mart/helper/route_helper.dart';

/// White text that stays readable on the gold card.
const List<Shadow> _onGold = [Shadow(color: Color(0x99281A00), blurRadius: 3, offset: Offset(0, 1))];

/// The gold card at the top of the home screen: the customer's Noor points
/// (never the wallet: electronic money is not shown), the app share link with
/// their referral code in the QR, and compact shortcuts to airtime, bills,
/// the points screen and sharing. Same place and look as the former wallet card.
class PointsCard extends StatefulWidget {
  final int fallbackPoints;
  final String? refCode;
  const PointsCard({super.key, this.fallbackPoints = 0, this.refCode});

  @override
  State<PointsCard> createState() => _PointsCardState();
}

class _PointsCardState extends State<PointsCard> {
  Map<String, dynamic>? _info = NoorPointsApi.last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PointsCard old) {
    super.didUpdateWidget(old);
    if (old.fallbackPoints != widget.fallbackPoints) _load();
  }

  Future<void> _load() async {
    if (!AuthHelper.isLoggedIn()) return;
    final info = await NoorPointsApi.summary();
    if (mounted && info != null) setState(() => _info = info);
  }

  bool get _in => AuthHelper.isLoggedIn();
  String get _link => (_info?['share_link'] ??
          'https://www.marcheocass.com/marcheocass/?installer=1${widget.refCode != null ? '&ref=${widget.refCode}' : ''}')
      .toString();

  void _signIn() => Get.toNamed(RouteHelper.getSignInRoute(RouteHelper.main));

  void _share() {
    if (!_in) return _signIn();
    SharePlus.instance.share(ShareParams(text: (_info?['share_text'] ?? 'Rejoins Noor : $_link').toString()));
  }

  void _openPoints() => _in ? Get.to(() => const NoorPointsScreen())?.then((_) => _load()) : _signIn();

  void _bigQr() {
    Get.dialog(Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Installer Noor', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          QrImageView(data: _link, size: 220, backgroundColor: Colors.white),
          const SizedBox(height: 8),
          Text(
            _info?['ref_code'] != null ? 'Scanne pour installer Noor avec le code ${_info!['ref_code']}.' : 'Scanne pour installer Noor.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF5C6A64)),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _share,
              icon: const Icon(Icons.share, size: 18),
              label: const Text('Partager le lien'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F4D3A), foregroundColor: Colors.white, padding: const EdgeInsets.all(12)),
            ),
          ),
        ]),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final int points = (_info?['points'] as num?)?.toInt() ?? widget.fallbackPoints;
    final num value = (_info?['value_fcfa'] as num?) ?? 0;
    final int friends = (_info?['friends_joined'] as num?)?.toInt() ?? 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6E500A), Color(0xFF97731A), Color(0xFFB8901F), Color(0xFFC9A23C), Color(0xFFB8901F), Color(0xFF86650F)],
          stops: [0, 0.22, 0.42, 0.58, 0.74, 1],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: const Color(0xFFB8901F).withOpacity(0.35), blurRadius: 16, offset: const Offset(0, 8))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
            child: InkWell(
              onTap: _openPoints,
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), shape: BoxShape.circle),
                  child: const Icon(Icons.workspace_premium, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    const Text('Mes points Noor', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white, shadows: _onGold)),
                    Text(_in ? '${groupPoints(points)} pts' : 'Connecte-toi',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white, shadows: _onGold)),
                    if (_in && _info != null)
                      Text('≈ ${groupPoints(value)} FCFA · ${friends == 1 ? '1 ami inscrit' : '$friends amis inscrits'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white, shadows: _onGold)),
                  ]),
                ),
              ]),
            ),
          ),
          GestureDetector(
            onTap: _bigQr,
            child: Container(
              width: 46,
              height: 46,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
              child: QrImageView(data: _link, padding: EdgeInsets.zero, backgroundColor: Colors.white),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          _Action(icon: Icons.phone_android, label: 'Crédit', onTap: () => _in ? Get.toNamed(RouteHelper.getAirtimeRoute()) : _signIn()),
          _Action(icon: Icons.receipt_long, label: 'Factures', onTap: () => _in ? Get.toNamed(RouteHelper.getBillPaymentRoute()) : _signIn()),
          _Action(icon: Icons.stars_rounded, label: 'Points', badge: _in ? groupPoints(points) : null, onTap: _openPoints),
          _Action(icon: Icons.person_add_alt_1, label: 'Parrainer', onTap: _share),
        ]),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? badge;
  final VoidCallback onTap;
  const _Action({required this.icon, required this.label, required this.onTap, this.badge});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withOpacity(0.25)),
              ),
              child: Icon(icon, color: Colors.white, size: 17),
            ),
            if (badge != null)
              Positioned(
                top: -8,
                right: -16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xFF0F4D3A), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)),
                  child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white, shadows: _onGold)),
        ]),
      ),
    );
  }
}
