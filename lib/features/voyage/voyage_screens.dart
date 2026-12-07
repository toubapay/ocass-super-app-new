import 'package:sixam_mart/common/widgets/noor_google_map.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:sixam_mart/api/api_client.dart';
import 'package:sixam_mart/features/auth/controllers/auth_controller.dart';
import 'package:sixam_mart/features/splash/controllers/splash_controller.dart';
import 'package:sixam_mart/features/noor_shop/noor_module_slides.dart';
import 'package:sixam_mart/features/profile/controllers/profile_controller.dart';
import 'package:sixam_mart/helper/live_sync.dart';
import 'package:sixam_mart/helper/price_converter.dart';
import 'package:sixam_mart/helper/route_helper.dart';
import 'package:sixam_mart/theme/light_theme.dart';
import 'package:sixam_mart/features/voyage/voyage_reminders.dart';
import 'package:sixam_mart/util/app_constants.dart';

/// Je Voyage, customer side: trips between cities posted by Noor Pro
/// drivers. Browse (the 5 latest trips, search by cities and date), book
/// seats paid by wallet or cash, follow the car on the map, Mes voyages.

const _teal = Color(0xFF0E7490);
const _tealSoft = Color(0xFFECFEFF);
const _okGreen = Color(0xFF22C55E);

String _money(dynamic v) => PriceConverter.convertPrice(v is num ? v.toDouble() : double.tryParse('$v') ?? 0, forDM: true);
int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
double? _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

/// Calls to /api/v1/voyage (public) and /api/v1/customer/voyage (signed in).
class VoyageApi {
  static ApiClient get _api => Get.find<ApiClient>();

  static dynamic _body(Response r) {
    if (r.statusCode == 200 || r.statusCode == 201) return r.body;
    String msg = 'Une erreur est survenue. Réessaie.';
    final b = r.body;
    if (b is Map && b['errors'] is List && (b['errors'] as List).isNotEmpty) msg = '${b['errors'][0]['message']}';
    if (r.statusCode == 1 || r.statusCode == null) msg = 'Pas de connexion internet.';
    throw msg;
  }

  static Future<dynamic> config() async => _body(await _api.getData('/api/v1/voyage/config', handleError: false));
  static Future<dynamic> latest() async => _body(await _api.getData('/api/v1/voyage/trips/latest', handleError: false));
  static Future<dynamic> search({int? from, int? to, String? date}) async => _body(await _api.getData('/api/v1/voyage/trips',
      query: {if (from != null) 'from': '$from', if (to != null) 'to': '$to', if (date != null) 'date': date}, handleError: false));
  static Future<dynamic> trip(int id) async => _body(await _api.getData('/api/v1/voyage/trips/$id', handleError: false));
  static Future<dynamic> book(int id, int seats, String method) async =>
      _body(await _api.postData('/api/v1/customer/voyage/trips/$id/book', {'seats': seats, 'payment_method': method}, handleError: false));
  static Future<dynamic> bookings() async => _body(await _api.getData('/api/v1/customer/voyage/bookings', handleError: false));
  static Future<dynamic> cancel(int id) async => _body(await _api.postData('/api/v1/customer/voyage/bookings/$id/cancel', {}, handleError: false));
  static Future<dynamic> rate(int id, int stars, {String? comment}) async => _body(await _api.postData(
      '/api/v1/customer/voyage/bookings/$id/rate', {'rating': stars, if (comment != null && comment.isNotEmpty) 'comment': comment}, handleError: false));
  static Future<dynamic> messages(int id, {int after = 0}) async =>
      _body(await _api.getData('/api/v1/customer/voyage/bookings/$id/messages?after=$after', handleError: false));
  static Future<dynamic> sendMessage(int id, String message) async =>
      _body(await _api.postData('/api/v1/customer/voyage/bookings/$id/messages', {'message': message}, handleError: false));
}

void _toast(Object e) => Get.snackbar('Je Voyage', '$e', snackPosition: SnackPosition.BOTTOM, margin: const EdgeInsets.all(12));

bool get _loggedIn => Get.find<AuthController>().isLoggedIn();

const _days = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

/// "Aujourd'hui", "Demain" or "mar. 25 nov.".
String voyageDay(dynamic date) {
  final d = DateTime.tryParse('${date ?? ''}');
  if (d == null) return '';
  final today = DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(today.year, today.month, today.day)).inDays;
  if (diff == 0) return 'Aujourd’hui';
  if (diff == 1) return 'Demain';
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String voyageTime(dynamic t) => '${t ?? ''}'.replaceAll(':', 'h');

const _statusLabels = {
  'scheduled': 'Places disponibles',
  'full': 'Complet',
  'boarding': 'Embarquement',
  'in_progress': 'En route',
  'completed': 'Arrivé',
  'cancelled': 'Annulé',
  'confirmed': 'Confirmée',
  'boarded': 'À bord',
  'no_show': 'Absent',
};

Color _statusColor(String? s) => switch (s) {
      'scheduled' || 'confirmed' || 'completed' => const Color(0xFF15803D),
      'full' || 'cancelled' || 'no_show' => NoorTheme.danger,
      'boarding' => const Color(0xFF92400E),
      'in_progress' || 'boarded' => const Color(0xFF0369A1),
      _ => NoorTheme.muted,
    };

class _Chip extends StatelessWidget {
  final String? status;
  const _Chip(this.status);
  @override
  Widget build(BuildContext context) {
    final c = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
      child: Text(_statusLabels[status] ?? '$status', style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12.5)),
    );
  }
}

/// Seats left: green while open, red and flashing on the last seat, grey when full.
class VoyageSeatBar extends StatefulWidget {
  final Map trip;
  final bool compact;
  const VoyageSeatBar({super.key, required this.trip, this.compact = false});
  @override
  State<VoyageSeatBar> createState() => _VoyageSeatBarState();
}

class _VoyageSeatBarState extends State<VoyageSeatBar> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant VoyageSeatBar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.trip['seat_state'] == 'last') {
      if (!_blink.isAnimating) _blink.repeat(reverse: true);
    } else {
      _blink.stop();
      _blink.value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _i(widget.trip['total_seats']);
    final left = _i(widget.trip['available_seats']);
    final booked = total - left;
    final state = widget.trip['seat_state'];
    final size = widget.compact ? 11.0 : 14.0;
    final text = state == 'full' ? 'Complet' : state == 'last' ? 'Dernière place !' : '$left places restantes sur $total';
    final color = state == 'full' ? NoorTheme.muted : state == 'last' ? NoorTheme.danger : const Color(0xFF15803D);
    return AnimatedBuilder(
      animation: _blink,
      builder: (ctx, child) {
        final fade = state == 'last' ? 1 - _blink.value * 0.75 : 1.0;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (var i = 0; i < total.clamp(0, 16); i++)
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: i < booked ? const Color(0xFFD4D4D8) : (state == 'last' ? NoorTheme.danger.withValues(alpha: fade) : _okGreen),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ]),
          const SizedBox(height: 5),
          Opacity(opacity: fade, child: Text(text, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: color))),
        ]);
      },
    );
  }
}

Widget _card({required Widget child, VoidCallback? onTap, EdgeInsets padding = const EdgeInsets.all(16), Color? border}) => Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: border ?? NoorTheme.line, width: border != null ? 2 : 1)),
          child: child,
        ),
      ),
    );

PreferredSizeWidget _appBar(String title, {List<Widget>? actions}) => AppBar(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19, color: Colors.white)),
      iconTheme: const IconThemeData(color: Colors.white),
      flexibleSpace: Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0B5D73), _teal]))),
      backgroundColor: _teal,
      elevation: 0,
      actions: actions,
    );

/// One trip in a list: route, day and time, seats, price, Réserver.
class VoyageTripCard extends StatelessWidget {
  final Map trip;
  final VoidCallback onOpen;
  final VoidCallback onBook;
  const VoyageTripCard({super.key, required this.trip, required this.onOpen, required this.onBook});

  @override
  Widget build(BuildContext context) {
    final open = trip['status'] == 'scheduled' && _i(trip['available_seats']) > 0;
    final rating = _d(trip['driver']?['rating']) ?? 0;
    return _card(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${trip['origin']?['name']}'),
              const WidgetSpan(child: Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward, size: 16))),
              TextSpan(text: '${trip['destination']?['name']}'),
            ]), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          Text(_money(trip['price_per_seat']), style: const TextStyle(fontWeight: FontWeight.w800, color: _teal, fontSize: 16)),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          const Icon(Icons.schedule, size: 15, color: NoorTheme.muted),
          const SizedBox(width: 4),
          Text('${voyageDay(trip['departure_date'])} · ', style: const TextStyle(color: NoorTheme.muted)),
          Text(voyageTime(trip['departure_time']), style: const TextStyle(fontWeight: FontWeight.w800)),
          const Spacer(),
          const Icon(Icons.star_rounded, size: 17, color: Color(0xFFF5B301)),
          Text(rating > 0 ? rating.toStringAsFixed(1) : 'Nouveau', style: const TextStyle(fontSize: 13.5)),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: VoyageSeatBar(trip: trip, compact: true)),
          const SizedBox(width: 10),
          if (trip['my_booking'] != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(999)),
              child: const Text('Réservé', style: TextStyle(color: Color(0xFF15803D), fontWeight: FontWeight.w800)),
            )
          else
            ElevatedButton(
              onPressed: open ? onBook : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                elevation: 0,
              ),
              child: Text(open ? 'Réserver' : 'Complet', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
        ]),
      ]),
    );
  }
}

/// Seats and payment, then one tap. In the quick booking sheet and on the trip page.
class VoyageBookingForm extends StatefulWidget {
  final Map trip;
  final Map? config;
  final ValueChanged<Map> onBooked;
  const VoyageBookingForm({super.key, required this.trip, required this.config, required this.onBooked});
  @override
  State<VoyageBookingForm> createState() => _VoyageBookingFormState();
}

class _VoyageBookingFormState extends State<VoyageBookingForm> {
  int _seats = 1;
  String? _method;
  bool _busy = false;

  List<String> get _methods => List<String>.from(widget.config?['payment_methods'] ?? ['cash']);
  double get _balance => Get.find<ProfileController>().userInfoModel?.walletBalance ?? 0;

  @override
  void initState() {
    super.initState();
    final price = _d(widget.trip['price_per_seat']) ?? 0;
    _method = _methods.contains('wallet') && _balance >= price ? 'wallet' : (_methods.isNotEmpty ? _methods.first : 'cash');
  }

  Future<void> _book() async {
    if (!_loggedIn) {
      Get.toNamed(RouteHelper.getSignInRoute(RouteHelper.voyage));
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await VoyageApi.book(_i(widget.trip['id']), _seats, _method!);
      Get.find<ProfileController>().getUserInfo();
      widget.onBooked(Map.from(r['booking'] ?? {}));
    } catch (e) {
      _toast(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _payOption(String method, IconData icon, String title, String sub) {
    final active = _method == method;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _method = method),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: active ? _tealSoft : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: active ? _teal : NoorTheme.line, width: 1.5),
          ),
          child: Row(children: [
            Icon(icon, color: active ? _teal : NoorTheme.text),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(sub, style: const TextStyle(color: NoorTheme.muted, fontSize: 12)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final price = _d(widget.trip['price_per_seat']) ?? 0;
    final max = _i(widget.trip['available_seats']).clamp(0, _i(widget.config?['max_seats_per_booking'] ?? 6));
    final total = price * _seats;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        const Icon(Icons.people_outline),
        const SizedBox(width: 8),
        const Text('Places', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const Spacer(),
        IconButton.outlined(onPressed: _seats > 1 ? () => setState(() => _seats--) : null, icon: const Icon(Icons.remove)),
        SizedBox(width: 34, child: Text('$_seats', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        IconButton.outlined(onPressed: _seats < max ? () => setState(() => _seats++) : null, icon: const Icon(Icons.add)),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        if (_methods.contains('wallet')) _payOption('wallet', Icons.account_balance_wallet_outlined, 'Portefeuille Noor', 'Solde : ${_money(_balance)}'),
        if (_methods.length > 1) const SizedBox(width: 8),
        if (_methods.contains('cash')) _payOption('cash', Icons.payments_outlined, 'Espèces', 'À payer au chauffeur'),
      ]),
      if (_method == 'wallet' && _loggedIn && _balance < total)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Solde insuffisant : recharge ton portefeuille ou paie en espèces.', style: TextStyle(color: NoorTheme.danger)),
        ),
      const SizedBox(height: 14),
      SizedBox(
        height: 54,
        child: ElevatedButton(
          onPressed: _busy || max < 1 ? null : _book,
          style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white, shape: const StadiumBorder(), elevation: 0),
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : Text('Réserver $_seats place(s) · ${_money(total)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
      ),
    ]);
  }
}

Future<Map?> _quickBook(BuildContext context, Map trip, Map? config) => showModalBottomSheet<Map>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${trip['origin']?['name']} → ${trip['destination']?['name']}', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
            ),
            IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
          ]),
          Text('${voyageDay(trip['departure_date'])} · ${voyageTime(trip['departure_time'])} · ${_money(trip['price_per_seat'])} par place',
              style: const TextStyle(color: NoorTheme.muted)),
          const SizedBox(height: 12),
          VoyageSeatBar(trip: trip),
          const SizedBox(height: 16),
          VoyageBookingForm(trip: trip, config: config, onBooked: (b) => Navigator.pop(ctx, b)),
        ]),
      ),
    );

/// Je Voyage home: search, then the 5 latest trips (or the results).
class VoyageHomeScreen extends StatefulWidget {
  const VoyageHomeScreen({super.key});
  @override
  State<VoyageHomeScreen> createState() => _VoyageHomeScreenState();
}

class _VoyageHomeScreenState extends State<VoyageHomeScreen> {
  Map? _config;
  List<Map> _latest = [];
  List<Map>? _results;
  bool _loading = true;
  int? _from;
  int? _to;
  DateTime? _date;
  Map? _booked;
  Map? _mine; // my bookings: upcoming, past, stats

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loggedIn) {
      VoyageApi.bookings().then((r) {
        VoyageReminders.sync(List<Map>.from(r['upcoming'] ?? []));
        if (mounted) setState(() => _mine = Map.from(r));
      }).catchError((_) {});
    }
    try {
      final c = await VoyageApi.config();
      final l = await VoyageApi.latest();
      if (!mounted) return;
      setState(() {
        _config = Map.from(c);
        _latest = List<Map>.from(l['trips'] ?? []);
      });
      if (_results != null) await _search();
    } catch (e) {
      _toast(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _search() async {
    setState(() => _results = null);
    try {
      final r = await VoyageApi.search(from: _from, to: _to, date: _date == null ? null : DateFormat('yyyy-MM-dd').format(_date!));
      if (mounted) setState(() => _results = List<Map>.from(r['trips'] ?? []));
    } catch (e) {
      _toast(e);
      if (mounted) setState(() => _results = []);
    }
  }

  bool get _searching => _from != null || _to != null || _date != null;

  Future<void> _book(Map trip) async {
    final b = await _quickBook(context, trip, _config);
    if (b != null) {
      setState(() => _booked = b);
      _load();
    }
  }

  void _open(Map trip) async {
    await Get.to(() => VoyageTripScreen(tripId: _i(trip['id'])));
    _load();
  }

  /// An active booking: route, departure, meeting point, phone reminders.
  Widget _resaCard(Map b, VoidCallback onTap) {
    final t = Map.from(b['trip'] ?? {});
    final place = (t['meeting_point'] ?? '').toString().isNotEmpty ? t['meeting_point'] : 'Départ de ${t['origin']?['name'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${t['origin']?['name']} → ${t['destination']?['name']}', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
            _Chip('confirmed'),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            const Icon(Icons.event_outlined, size: 17),
            const SizedBox(width: 6),
            Text('${voyageDay(t['departure_date'])} · ${voyageTime(t['departure_time'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.place_outlined, size: 17, color: NoorTheme.muted),
            const SizedBox(width: 6),
            Expanded(child: Text('$place · ${b['seats']} place(s)', style: const TextStyle(color: NoorTheme.muted))),
          ]),
          const SizedBox(height: 6),
          const Row(children: [
            Icon(Icons.notifications_active_outlined, size: 16, color: _teal),
            SizedBox(width: 6),
            Expanded(child: Text('Rappels sur ton téléphone 12 h et 1 h avant le départ', style: TextStyle(color: _teal, fontSize: 12.5, fontWeight: FontWeight.w600))),
          ]),
        ]),
      ),
    );
  }

  /// My trips at the top: follow one on the road live, the next departure,
  /// a trip to rate, and the history.
  List<Widget> _myVoyages() {
    final upcoming = List<Map>.from(_mine!['upcoming'] ?? []);
    final past = List<Map>.from(_mine!['past'] ?? []);
    bool onRoad(Map b) => ['boarding', 'in_progress'].contains(b['trip']?['status']);
    final live = upcoming.where(onRoad).toList();
    final booked = upcoming.where((b) => !onRoad(b)).toList();
    final toRate = past.where((b) => b['can_rate'] == true).firstOrNull;
    String route(Map b) => '${b['trip']?['origin']?['name']} → ${b['trip']?['destination']?['name']}';
    Widget item(IconData icon, String title, String sub, VoidCallback onTap, {Color? bg, Color fg = Colors.black87, Color? border}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: bg ?? Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border ?? const Color(0xFFE5E5EA))),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Icon(icon, color: fg),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: fg)),
                      Text(sub, style: TextStyle(fontSize: 13, color: fg.withValues(alpha: 0.75))),
                    ]),
                  ),
                  Icon(Icons.chevron_right, color: fg),
                ]),
              ),
            ),
          ),
        );
    void openTrip(Map b) => _open(Map.from(b['trip'] ?? {}));
    return [
      for (final b in live)
        item(Icons.navigation_rounded, b['trip']?['status'] == 'boarding' ? 'Embarquement en cours' : 'En route vers ${b['trip']?['destination']?['name']}',
            'Suivre le trajet en direct', () => openTrip(b), bg: _teal, fg: Colors.white, border: _teal),
      if (booked.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 2),
          child: Text('Mes réservations (${booked.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        for (final b in booked) _resaCard(b, () => openTrip(b)),
      ],
      if (toRate != null)
        item(Icons.star_rounded, 'Note ton voyage ${route(toRate)}', 'Ton avis aide les autres voyageurs', () => openTrip(toRate),
            bg: const Color(0xFFFFFAF0), fg: const Color(0xFF8A6508), border: const Color(0xFFF5D77A)),
      if (past.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 4),
          child: Row(children: [
            const Expanded(child: Text('Mes voyages passés', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            TextButton(
              onPressed: () async {
                await Get.to(() => const VoyageBookingsScreen(history: true));
                _load();
              },
              child: Text('Tout voir (${past.length})'),
            ),
          ]),
        ),
        for (final b in past.take(3))
          item(
            b['status'] == 'completed' ? Icons.check_circle_outline : b['status'] == 'cancelled' ? Icons.cancel_outlined : Icons.history_rounded,
            route(b),
            '${voyageDay(b['trip']?['departure_date'])} · ${voyageTime(b['trip']?['departure_time'])} · ${_statusLabels[b['status']] ?? b['status']} · ${_money(b['total'])}',
            () => openTrip(b),
          ),
      ],
      const SizedBox(height: 6),
    ];
  }

  Widget _cityPicker(String hint, int? value, Color pin, ValueChanged<int?> onChanged) => Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(border: Border.all(color: NoorTheme.line, width: 1.5), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(Icons.location_on_outlined, color: pin),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int?>(
                value: value,
                isExpanded: true,
                hint: Text(hint),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(hint, style: const TextStyle(color: NoorTheme.muted))),
                  for (final c in List<Map>.from(_config?['cities'] ?? [])) DropdownMenuItem<int?>(value: _i(c['id']), child: Text('${c['name']}')),
                ],
                onChanged: onChanged,
              ),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final list = _searching && _results != null ? _results! : _latest;
    return Scaffold(
      backgroundColor: NoorTheme.bg,
      appBar: _appBar('Je Voyage', actions: [
        if (_loggedIn)
          TextButton.icon(
            onPressed: () => Get.to(() => const VoyageBookingsScreen()),
            icon: const Icon(Icons.confirmation_number_outlined, color: Colors.white),
            label: const Text('Mes voyages', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                // Je Voyage's slide show (admin: Module home slides manager).
                NoorModuleSlides(moduleId: Get.find<SplashController>().voyageModule?.id, padding: const EdgeInsets.only(bottom: 14)),
                if (_mine != null) ..._myVoyages(),
                if (_config?['enabled'] == false)
                  const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Je Voyage est momentanément indisponible.', style: TextStyle(color: NoorTheme.danger))),
                _card(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if ((_config?['tagline'] ?? '').toString().isNotEmpty)
                      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('${_config!['tagline']}', style: const TextStyle(color: NoorTheme.muted))),
                    Stack(children: [
                      Column(children: [
                        _cityPicker('Ville de départ', _from, const Color(0xFF16A34A), (v) => setState(() => _from = v)),
                        const SizedBox(height: 8),
                        _cityPicker('Ville d’arrivée', _to, NoorTheme.danger, (v) => setState(() => _to = v)),
                      ]),
                      Positioned(
                        right: 40,
                        top: 39,
                        child: Material(
                          color: Colors.white,
                          shape: const CircleBorder(side: BorderSide(color: NoorTheme.line, width: 1.5)),
                          child: IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() {
                              final f = _from;
                              _from = _to;
                              _to = f;
                            }),
                            icon: const Icon(Icons.swap_vert, color: _teal),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 90)), initialDate: _date ?? DateTime.now());
                            setState(() => _date = d);
                          },
                          child: Container(
                            height: 54,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(border: Border.all(color: NoorTheme.line, width: 1.5), borderRadius: BorderRadius.circular(14)),
                            child: Row(children: [
                              const Icon(Icons.calendar_today_outlined, color: NoorTheme.muted, size: 20),
                              const SizedBox(width: 8),
                              Text(_date == null ? 'Toutes les dates' : voyageDay(_date!.toIso8601String())),
                            ]),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 54,
                        child: ElevatedButton.icon(
                          onPressed: _search,
                          style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 0),
                          icon: const Icon(Icons.search),
                          label: const Text('Rechercher', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ]),
                  ]),
                ),
                if (_booked != null) ...[
                  const SizedBox(height: 12),
                  _card(
                    border: const Color(0xFF86EFAC),
                    onTap: () => _open(Map.from(_booked!['trip'] ?? {})),
                    child: Row(children: [
                      const Icon(Icons.check_circle, color: Color(0xFF15803D)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Place réservée ! ${_booked!['trip']?['origin']?['name']} → ${_booked!['trip']?['destination']?['name']}. '
                          '${_booked!['payment_method'] == 'cash' ? 'Tu paies le chauffeur au départ.' : 'Payé par portefeuille.'}',
                          style: const TextStyle(color: Color(0xFF14532D)),
                        ),
                      ),
                    ]),
                  ),
                ],
                const SizedBox(height: 18),
                Row(children: [
                  Text(_searching && _results != null ? 'Trajets trouvés' : 'Derniers trajets publiés', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  if (_searching)
                    TextButton(
                      onPressed: () => setState(() {
                        _from = null;
                        _to = null;
                        _date = null;
                        _results = null;
                      }),
                      child: const Text('Effacer', style: TextStyle(color: _teal)),
                    ),
                ]),
                const SizedBox(height: 8),
                if (_searching && _results == null && _loading) const Center(child: CircularProgressIndicator()),
                if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Column(children: [
                      Icon(Icons.directions_bus_outlined, size: 44, color: NoorTheme.muted),
                      SizedBox(height: 8),
                      Text('Aucun trajet pour le moment', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text('Les chauffeurs Noor Pro publient leurs départs ici.', style: TextStyle(color: NoorTheme.muted)),
                    ]),
                  ),
                for (final t in list)
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: VoyageTripCard(trip: t, onOpen: () => _open(t), onBook: () => _book(t))),
              ]),
            ),
    );
  }
}

/// A trip: route and time, seats, driver and car, map, booking; once booked,
/// the driver's phone and plate, the live position and cancellation.
class VoyageTripScreen extends StatefulWidget {
  final int tripId;
  const VoyageTripScreen({super.key, required this.tripId});
  @override
  State<VoyageTripScreen> createState() => _VoyageTripScreenState();
}

class _VoyageTripScreenState extends State<VoyageTripScreen> {
  Map? _trip;
  Map? _config;
  bool _busy = false;
  bool _justBooked = false;
  Timer? _poll;
  GoogleMapController? _map;

  @override
  void initState() {
    super.initState();
    _load();
    VoyageApi.config().then((c) => mounted ? setState(() => _config = Map.from(c)) : null).catchError((_) => null);
    // Live updates: any change to the trip or the booking reloads it at once
    // (LiveSync); on the road, the car's position every 30 s as a fallback.
    _unlive = LiveSync.instance.subscribe(_load);
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_trip?['live'] != null || ['boarding', 'in_progress'].contains(_trip?['status'])) _load();
    });
  }

  VoidCallback? _unlive;

  @override
  void dispose() {
    _poll?.cancel();
    _unlive?.call();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await VoyageApi.trip(widget.tripId);
      if (!mounted) return;
      setState(() => _trip = Map.from(r['trip']));
      final live = _trip!['live'];
      if (live != null) _map?.animateCamera(CameraUpdate.newLatLng(LatLng(_d(live['lat'])!, _d(live['lng'])!)));
    } catch (e) {
      _toast(e);
    }
  }

  Future<void> _cancel(Map mine) async {
    final ok = await Get.dialog<bool>(AlertDialog(
      content: const Text('Annuler ta réservation ? Si tu as payé par portefeuille, tu es remboursé tout de suite.'),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: const Text('Non')),
        TextButton(onPressed: () => Get.back(result: true), child: const Text('Oui, annuler', style: TextStyle(color: NoorTheme.danger))),
      ],
    ));
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await VoyageApi.cancel(_i(mine['id']));
      Get.find<ProfileController>().getUserInfo();
      await _load();
    } catch (e) {
      _toast(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _section(IconData icon, String title, List<Widget> children, {Color? border}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _card(
          border: border,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(icon, size: 20), const SizedBox(width: 8), Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5))]),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );

  Widget _mapView(Map t) {
    final origin = t['meeting_lat'] != null
        ? LatLng(_d(t['meeting_lat'])!, _d(t['meeting_lng'])!)
        : (t['origin']?['lat'] != null ? LatLng(_d(t['origin']['lat'])!, _d(t['origin']['lng'])!) : null);
    final dest = t['destination']?['lat'] != null ? LatLng(_d(t['destination']['lat'])!, _d(t['destination']['lng'])!) : null;
    final live = t['live'];
    final car = live != null ? LatLng(_d(live['lat'])!, _d(live['lng'])!) : null;
    final center = car ?? origin ?? dest;
    if (center == null) return const SizedBox.shrink();
    final markers = <Marker>{
      if (origin != null) Marker(markerId: const MarkerId('from'), position: origin, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen), infoWindow: InfoWindow(title: '${t['origin']?['name']}')),
      if (dest != null) Marker(markerId: const MarkerId('to'), position: dest, infoWindow: InfoWindow(title: '${t['destination']?['name']}')),
      if (car != null) Marker(markerId: const MarkerId('car'), position: car, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure), rotation: _d(live['heading']) ?? 0, infoWindow: const InfoWindow(title: 'Ton chauffeur')),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 220,
        child: NoorGoogleMap(
          initialCameraPosition: CameraPosition(target: center, zoom: car != null ? 11 : 9),
          markers: markers,
          polylines: {
            if (origin != null && dest != null)
              Polyline(polylineId: const PolylineId('route'), points: [origin, if (car != null) car, dest], color: _teal, width: 4, patterns: [PatternItem.dash(18), PatternItem.gap(10)]),
          },
          zoomControlsEnabled: false,
          myLocationButtonEnabled: false,
          mapToolbarEnabled: false,
          onMapCreated: (m) {
            _map = m;
            if (origin != null && dest != null && car == null) {
              final b = LatLngBounds(
                southwest: LatLng(origin.latitude < dest.latitude ? origin.latitude : dest.latitude, origin.longitude < dest.longitude ? origin.longitude : dest.longitude),
                northeast: LatLng(origin.latitude > dest.latitude ? origin.latitude : dest.latitude, origin.longitude > dest.longitude ? origin.longitude : dest.longitude),
              );
              Future.delayed(const Duration(milliseconds: 300), () => m.animateCamera(CameraUpdate.newLatLngBounds(b, 40)));
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _trip;
    if (t == null) return Scaffold(appBar: _appBar('Trajet'), body: const Center(child: CircularProgressIndicator()));
    final d = Map.from(t['driver'] ?? {});
    final mine = t['my_booking'] as Map?;
    final bookable = mine == null && t['status'] == 'scheduled' && _i(t['available_seats']) > 0;
    final rating = _d(d['rating']) ?? 0;

    return Scaffold(
      backgroundColor: NoorTheme.bg,
      appBar: _appBar('${t['origin']?['name']} → ${t['destination']?['name']}'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_justBooked)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _card(
                border: const Color(0xFF86EFAC),
                child: const Row(children: [
                  Icon(Icons.check_circle, color: Color(0xFF15803D)),
                  SizedBox(width: 10),
                  Expanded(child: Text('Place réservée ! Le chauffeur est prévenu. Tu recevras une notification à l’embarquement.')),
                ]),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _card(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const Icon(Icons.circle, size: 12, color: Color(0xFF16A34A)),
                        const SizedBox(width: 8),
                        Text('${t['origin']?['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      ]),
                      Padding(
                        padding: const EdgeInsets.only(left: 20),
                        child: Text('${voyageDay(t['departure_date'])} · ${voyageTime(t['departure_time'])}', style: const TextStyle(color: NoorTheme.muted)),
                      ),
                      const Icon(Icons.arrow_downward, size: 16, color: NoorTheme.muted),
                      Row(children: [
                        const Icon(Icons.square_rounded, size: 12, color: NoorTheme.danger),
                        const SizedBox(width: 8),
                        Text('${t['destination']?['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      ]),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(_money(t['price_per_seat']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _teal)),
                    const Text('par place', style: TextStyle(color: NoorTheme.muted)),
                    const SizedBox(height: 6),
                    _Chip(t['status']),
                  ]),
                ]),
                const SizedBox(height: 12),
                VoyageSeatBar(trip: t),
              ]),
            ),
          ),
          if (mine != null)
            _section(Icons.verified_user_outlined, 'Ma réservation · ${_statusLabels[mine['status']] ?? mine['status']}', [
              Text('${mine['seats']} place(s) · ${_money(mine['total'])} · '
                  '${mine['payment_method'] == 'cash' ? 'espèces, à payer au chauffeur' : mine['payment_status'] == 'refunded' ? 'remboursé' : 'payé par portefeuille'}'),
              Text('Référence ${mine['reference']}', style: const TextStyle(color: NoorTheme.muted, fontSize: 12.5)),
              if (mine['status'] == 'confirmed' && ['scheduled', 'full'].contains(t['status'])) ...[
                const SizedBox(height: 10),
                const Row(children: [
                  Icon(Icons.notifications_active_outlined, size: 17, color: _teal),
                  SizedBox(width: 6),
                  Expanded(child: Text('Rappels programmés sur ton téléphone 12 h et 1 h avant le départ.', style: TextStyle(color: _teal, fontSize: 13, fontWeight: FontWeight.w600))),
                ]),
                if (mine['calendar_url'] != null)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('${AppConstants.baseUrl}${mine['calendar_url']}'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.event_available_outlined, size: 18),
                    label: const Text('Ajouter aussi à mon agenda'),
                  ),
              ],
              if (mine['can_chat'] == true) ...[
                const SizedBox(height: 10),
                VoyageChatButton(booking: mine, onBack: _load),
              ],
              if (mine['can_cancel'] == true) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _cancel(mine),
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: const Text('Annuler ma réservation'),
                  ),
                ),
              ],
            ], border: _teal),
          if (mine != null && t['status'] == 'completed' && (mine['can_rate'] == true || mine['rating'] != null))
            Padding(padding: const EdgeInsets.only(bottom: 12), child: VoyageRateCard(booking: mine, onDone: _load)),
          _section(Icons.place_outlined, t['live'] != null ? 'Le trajet en direct' : 'Départ', [
            if (t['live'] != null) VoyageLiveProgress(trip: t),
            if (t['live'] == null && (t['meeting_point'] ?? '').toString().isNotEmpty)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Rendez-vous : ${t['meeting_point']}', style: const TextStyle(color: NoorTheme.muted))),
            _mapView(t),
            if (t['live']?['updated_at'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Position mise à jour à ${DateFormat('HH:mm').format(DateTime.parse(t['live']['updated_at']).toLocal())}',
                    style: const TextStyle(color: NoorTheme.muted, fontSize: 12.5)),
              ),
          ]),
          _section(Icons.person_outline, 'Le chauffeur', [
            Row(children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: _tealSoft,
                backgroundImage: d['image'] != null ? NetworkImage('${d['image']}') : null,
                child: d['image'] == null ? const Icon(Icons.person, color: _teal) : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  Row(children: [
                    const Icon(Icons.star_rounded, size: 17, color: Color(0xFFF5B301)),
                    Text(' ${rating > 0 ? '${rating.toStringAsFixed(1)} (${d['rating_count']})' : 'Nouveau chauffeur'} · ${d['total_trips'] ?? 0} trajet(s)'),
                  ]),
                ]),
              ),
            ]),
            if (d['phone'] != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:${d['phone']}')),
                    icon: const Icon(Icons.phone),
                    label: const Text('Appeler'),
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse('https://wa.me/${'${d['phone']}'.replaceAll(RegExp(r'\D'), '')}?text=${Uri.encodeComponent('Bonjour, j’ai réservé sur ton trajet ${t['origin']?['name']} → ${t['destination']?['name']} (Noor Je Voyage).')}'),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.chat_outlined),
                    label: const Text('WhatsApp'),
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                ),
              ]),
            ],
          ]),
          _section(Icons.directions_car_outlined, 'Le véhicule', [
            if (d['vehicle_photo'] != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network('${d['vehicle_photo']}', height: 190, width: double.infinity, fit: BoxFit.cover, errorBuilder: (ctx, err, st) => const SizedBox.shrink()),
                ),
              ),
            Text(
              [
                [d['vehicle_make'], d['vehicle_model']].where((e) => e != null && '$e'.isNotEmpty).join(' '),
                d['vehicle_color'],
                d['category'],
              ].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            if (d['plate_number'] != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(border: Border.all(width: 2), borderRadius: BorderRadius.circular(6)),
                child: Text('${d['plate_number']}', style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
              )
            else
              const Text('La plaque s’affiche après la réservation.', style: TextStyle(color: NoorTheme.muted)),
          ]),
          _section(Icons.info_outline, 'Bon à savoir', [
            Text('Réservation possible jusqu’à ${_config?['booking_cutoff_minutes'] ?? 15} min avant le départ.', style: const TextStyle(color: NoorTheme.muted)),
            Text('Annulation gratuite jusqu’à ${((_i(_config?['free_cancel_minutes'] ?? 120)) / 60).round()} h avant le départ.', style: const TextStyle(color: NoorTheme.muted)),
            if ((t['notes'] ?? '').toString().isNotEmpty) Text('${t['notes']}'),
          ]),
          if (bookable)
            _section(Icons.event_seat_outlined, 'Réserver', [
              VoyageBookingForm(
                trip: t,
                config: _config,
                onBooked: (_) async {
                  setState(() => _justBooked = true);
                  await _load();
                },
              ),
            ]),
        ]),
      ),
    );
  }
}

/// "Mes voyages": upcoming trips (follow live) and the history of past trips
/// (driver, vehicle, price, times, rating).
class VoyageBookingsScreen extends StatefulWidget {
  const VoyageBookingsScreen({super.key, this.history = false});
  final bool history;
  @override
  State<VoyageBookingsScreen> createState() => _VoyageBookingsScreenState();
}

class _VoyageBookingsScreenState extends State<VoyageBookingsScreen> {
  List<Map>? _upcoming;
  List<Map> _past = [];
  Map _stats = {};
  late bool _history = widget.history;
  bool _picked = false;
  VoidCallback? _unlive;

  @override
  void initState() {
    super.initState();
    _picked = widget.history;
    _load();
    // Live updates: boarding, departure, arrival, a driver's message.
    _unlive = LiveSync.instance.subscribe(_load);
  }

  @override
  void dispose() {
    _unlive?.call();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await VoyageApi.bookings();
      if (!mounted) return;
      setState(() {
        _upcoming = List<Map>.from(r['upcoming'] ?? []);
        _past = List<Map>.from(r['past'] ?? []);
        _stats = Map.from(r['stats'] ?? {});
        VoyageReminders.sync(_upcoming!);
        // Nothing upcoming: open the history directly.
        if (!_picked && _upcoming!.isEmpty && _past.isNotEmpty) _history = true;
      });
    } catch (e) {
      _toast(e);
      if (mounted) setState(() => _upcoming = []);
    }
  }

  Future<void> _openTrip(Map t) async {
    await Get.to(() => VoyageTripScreen(tripId: _i(t['id'])));
    _load();
  }

  static String _hour(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    return d == null ? '' : DateFormat('HH:mm').format(d.toLocal());
  }

  Widget _upcomingRow(Map b) {
    final t = Map.from(b['trip'] ?? {});
    final shown = b['status'] == 'confirmed' ? t['status'] : b['status'];
    final live = ['boarding', 'in_progress'].contains(t['status']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        onTap: () => _openTrip(t),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${t['origin']?['name']} → ${t['destination']?['name']}', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
            _Chip(shown),
          ]),
          const SizedBox(height: 4),
          Text('${voyageDay(t['departure_date'])} · ${voyageTime(t['departure_time'])} · ${b['seats']} place(s) · ${_money(b['total'])}',
              style: const TextStyle(color: NoorTheme.muted)),
          if (live || b['can_chat'] == true) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (live)
                FilledButton.icon(
                  onPressed: () => _openTrip(t),
                  style: FilledButton.styleFrom(backgroundColor: _teal, shape: const StadiumBorder(), visualDensity: VisualDensity.compact),
                  icon: const Icon(Icons.navigation_rounded, size: 18),
                  label: const Text('Suivre en direct'),
                ),
              if (b['can_chat'] == true) VoyageChatButton(booking: b, onBack: _load, compact: true),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _fact(String label, String value, {IconData? icon, bool bold = false}) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (icon != null) ...[Icon(icon, size: 15, color: NoorTheme.muted), const SizedBox(width: 4)],
          Text(label, style: const TextStyle(color: NoorTheme.muted, fontSize: 13.5)),
          const SizedBox(width: 12),
          Expanded(child: Text(value, textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
        ]),
      );

  Widget _pastRow(Map b) {
    final t = Map.from(b['trip'] ?? {});
    final d = Map.from(t['driver'] ?? {});
    final car = [d['vehicle_make'], d['vehicle_model'], d['vehicle_color']].where((e) => (e ?? '').toString().isNotEmpty).join(' ');
    final vehicle = [car.isNotEmpty ? car : (t['vehicle'] ?? ''), d['plate_number'] ?? ''].where((e) => e.toString().isNotEmpty).join(' · ');
    const pay = {'cash': 'Espèces', 'wallet': 'Portefeuille'};
    const by = {'rider': 'par toi', 'driver': 'par le chauffeur', 'admin': 'par le service client', 'system': 'départ dépassé'};
    final rating = b['rating'] == null ? 0 : _i(b['rating']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        onTap: () => _openTrip(t),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${t['origin']?['name']} → ${t['destination']?['name']}', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
            _Chip(b['status']),
          ]),
          const SizedBox(height: 4),
          Text(
            '${voyageDay(t['departure_date'])} · départ prévu ${voyageTime(t['departure_time'])}'
            '${b['status'] == 'completed' && b['completed_at'] != null ? ' · arrivé à ${_hour(b['completed_at'])}' : ''}',
            style: const TextStyle(color: NoorTheme.muted),
          ),
          const SizedBox(height: 6),
          if ((d['name'] ?? '').toString().isNotEmpty)
            _fact('Chauffeur', '${d['name']}${d['rating'] != null && _d(d['rating'])! > 0 ? ' · ★ ${_d(d['rating'])!.toStringAsFixed(1)}' : ''}', icon: Icons.person_outline),
          if (vehicle.isNotEmpty) _fact('Véhicule', vehicle, icon: Icons.directions_car_outlined),
          _fact('Places', '${b['seats']} × ${_money(b['price_per_seat'])}'),
          _fact('Total', '${_money(b['total'])} · ${pay[b['payment_method']] ?? b['payment_method']}', bold: true),
          if (b['boarded_at'] != null) _fact('Embarqué', _hour(b['boarded_at'])),
          if (b['status'] == 'cancelled')
            _fact('Annulé', '${by[b['cancelled_by']] ?? ''}${b['cancelled_at'] != null ? ' · ${DateFormat('dd/MM/yyyy').format(DateTime.parse(b['cancelled_at']).toLocal())}' : ''}'),
          _fact('Réservation', '${b['reference'] ?? ''}'),
          if (b['status'] == 'completed' || b['can_chat'] == true) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (rating > 0)
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Ta note : ${'★' * rating}${'☆' * (5 - rating)}', style: const TextStyle(color: Color(0xFFF5B301), fontWeight: FontWeight.w700)),
                  if ((b['rating_comment'] ?? '').toString().isNotEmpty)
                    Text('« ${b['rating_comment']} »', style: const TextStyle(color: NoorTheme.muted, fontStyle: FontStyle.italic, fontSize: 13)),
                ])
              else if (b['can_rate'] == true)
                FilledButton.icon(
                  onPressed: () => _openTrip(t),
                  style: FilledButton.styleFrom(backgroundColor: NoorTheme.green, shape: const StadiumBorder(), visualDensity: VisualDensity.compact),
                  icon: const Icon(Icons.star_rounded, size: 18),
                  label: const Text('Noter le chauffeur'),
                ),
              if (b['can_chat'] == true) VoyageChatButton(booking: b, onBack: _load, compact: true),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _tab(String label, bool on, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: on ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: on ? const Border(bottom: BorderSide(color: Color(0xFFC9961A), width: 2.5)) : null,
            ),
            alignment: Alignment.center,
            child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: on ? NoorTheme.green : NoorTheme.muted)),
          ),
        ),
      );

  Widget _stat(String value, String label) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5E5EA))),
          child: Column(children: [
            Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: NoorTheme.muted)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = _history ? _past : (_upcoming ?? []);
    return Scaffold(
      backgroundColor: NoorTheme.bg,
      appBar: _appBar('Mes voyages'),
      body: _upcoming == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (_upcoming!.isEmpty && _past.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 60),
                    child: Column(children: [
                      const Icon(Icons.directions_bus_outlined, size: 48, color: NoorTheme.muted),
                      const SizedBox(height: 8),
                      const Text('Aucun voyage pour le moment', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => Get.back(),
                        style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white, shape: const StadiumBorder()),
                        child: const Text('Trouver un trajet'),
                      ),
                    ]),
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: const Color(0xFFE9E9EE), borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      _tab('Mes réservations (${_upcoming!.length})', !_history, () => setState(() { _history = false; _picked = true; })),
                      _tab('Historique (${_past.length})', _history, () => setState(() { _history = true; _picked = true; })),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (_history && _stats.isNotEmpty) ...[
                    Row(children: [
                      _stat('${_stats['trips_done'] ?? 0}', 'voyage(s) effectué(s)'),
                      const SizedBox(width: 8),
                      _stat(_money(_stats['spent']), 'dépensés'),
                      const SizedBox(width: 8),
                      _stat('${_stats['to_rate'] ?? 0}', 'à noter'),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(_history ? 'Pas encore de voyage passé.' : 'Aucun voyage à venir. Réserve ta place depuis Je Voyage.',
                          textAlign: TextAlign.center, style: const TextStyle(color: NoorTheme.muted)),
                    ),
                  for (final b in list) _history ? _pastRow(b) : _upcomingRow(b),
                ],
              ]),
            ),
    );
  }
}

// ------------------------------------------------------------------ live

String _hm(String? iso) {
  final d = DateTime.tryParse(iso ?? '')?.toLocal();
  return d == null ? '' : DateFormat('HH:mm').format(d);
}

/// On the road: how far the vehicle is between the two cities, the
/// kilometres left and the estimated arrival (as LiveProgress in the web app).
class VoyageLiveProgress extends StatelessWidget {
  final Map trip;
  const VoyageLiveProgress({super.key, required this.trip});

  @override
  Widget build(BuildContext context) {
    final live = Map.from(trip['live'] ?? {});
    final progress = _d(live['progress']);
    final updated = DateTime.tryParse('${live['updated_at'] ?? ''}')?.toLocal();
    Widget fact(String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: NoorTheme.bg, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: NoorTheme.muted, fontSize: 12)),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const _LiveDot(),
          const SizedBox(width: 8),
          Expanded(
            child: Text(trip['status'] == 'boarding' ? 'Embarquement en cours' : 'En route vers ${trip['destination']?['name']}',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
        if (progress != null) ...[
          const SizedBox(height: 12),
          Row(children: [
            Text('${trip['origin']?['name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(builder: (_, c) {
                final x = (c.maxWidth * progress).clamp(0.0, c.maxWidth);
                return SizedBox(
                  height: 28,
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                    Container(height: 8, decoration: BoxDecoration(color: NoorTheme.line, borderRadius: BorderRadius.circular(4))),
                    AnimatedContainer(duration: const Duration(milliseconds: 600), height: 8, width: x, decoration: BoxDecoration(color: NoorTheme.green, borderRadius: BorderRadius.circular(4))),
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 600),
                      left: x - 14,
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(color: NoorTheme.green, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 6)]),
                        child: const Icon(Icons.directions_bus_rounded, size: 16, color: Colors.white),
                      ),
                    ),
                  ]),
                );
              }),
            ),
            const SizedBox(width: 10),
            Text('${trip['destination']?['name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ]),
        ],
        const SizedBox(height: 12),
        Row(children: [
          if (live['eta_at'] != null) ...[fact('Arrivée estimée', 'vers ${_hm(live['eta_at'])}'), const SizedBox(width: 8)],
          if (live['remaining_km'] != null) ...[fact('Reste', '${(_d(live['remaining_km']) ?? 0).round()} km'), const SizedBox(width: 8)],
          if (progress != null) fact('Parcouru', '${(progress * 100).round()} %'),
        ]),
        if (live['stale'] == true && updated != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Dernière position reçue il y a ${DateTime.now().difference(updated).inMinutes} min (réseau du chauffeur).',
                style: const TextStyle(color: Color(0xFF9A6700), fontSize: 13)),
          ),
      ]),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: const Color(0xFF16A34A),
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: const Color(0xFF16A34A).withValues(alpha: 0.5 * (1 - _c.value)), spreadRadius: 8 * _c.value)],
          ),
        ),
      );
}

// ------------------------------------------------------------------ chat

/// « Écrire au chauffeur », with the number of unread messages.
class VoyageChatButton extends StatelessWidget {
  final Map booking;
  final VoidCallback? onBack;
  final bool compact;
  const VoyageChatButton({super.key, required this.booking, this.onBack, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final unread = _i(booking['unread_messages']);
    return OutlinedButton.icon(
      onPressed: () async {
        await Get.to(() => VoyageChatScreen(bookingId: _i(booking['id'])));
        onBack?.call();
      },
      style: OutlinedButton.styleFrom(
        foregroundColor: NoorTheme.green,
        side: const BorderSide(color: NoorTheme.green, width: 1.5),
        shape: const StadiumBorder(),
        visualDensity: compact ? VisualDensity.compact : null,
        padding: compact ? null : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.chat_bubble_outline, size: 20)),
      label: const Text('Écrire au chauffeur', style: TextStyle(fontWeight: FontWeight.w700)),
    );
  }
}

/// The passenger's conversation with the driver of the trip (one per booking).
class VoyageChatScreen extends StatefulWidget {
  final int bookingId;
  const VoyageChatScreen({super.key, required this.bookingId});
  @override
  State<VoyageChatScreen> createState() => _VoyageChatScreenState();
}

class _VoyageChatScreenState extends State<VoyageChatScreen> {
  final List<Map> _messages = [];
  Map? _driver;
  String? _route;
  bool _open = true;
  bool _loaded = false;
  int _last = 0;
  bool _sending = false;
  Timer? _timer;
  final _text = TextEditingController();
  final _scroll = ScrollController();

  static const _quick = ['Je suis au point de rendez-vous', 'J’ai un bagage en plus', 'J’arrive dans 5 minutes', 'Merci !'];

  @override
  void initState() {
    super.initState();
    _load();
    // Live updates: a new message (or « lu ») at once; every 30 s as a fallback.
    _unlive = LiveSync.instance.subscribe(_load);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  VoidCallback? _unlive;

  @override
  void dispose() {
    _timer?.cancel();
    _unlive?.call();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _add(Iterable list) {
    var grew = false;
    for (final e in list) {
      final m = Map.from(e);
      if (_messages.any((x) => x['id'] == m['id'])) continue;
      _messages.add(m);
      if (_i(m['id']) > _last) _last = _i(m['id']);
      grew = true;
    }
    if (grew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  Future<void> _load() async {
    try {
      final r = await VoyageApi.messages(widget.bookingId, after: _last);
      if (!mounted) return;
      setState(() {
        _add(r['messages'] ?? []);
        _open = r['can_chat'] == true;
        _driver = r['driver'] is Map ? Map.from(r['driver']) : _driver;
        _route = r['trip']?['route']?.toString() ?? _route;
        _loaded = true;
      });
    } catch (e) {
      if (mounted && !_loaded) _toast(e);
    }
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final r = await VoyageApi.sendMessage(widget.bookingId, text.trim());
      _text.clear();
      if (r?['message'] != null && mounted) setState(() => _add([r['message']]));
    } catch (e) {
      _toast(e);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final phone = _driver?['phone']?.toString();
    return Scaffold(
      backgroundColor: NoorTheme.bg,
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_driver?['name'] ?? 'Ton chauffeur'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          if (_route != null) Text('Je Voyage · $_route', style: const TextStyle(fontSize: 12.5, color: Color(0xFFE4F1EA))),
        ]),
        actions: [
          if (phone != null && phone.isNotEmpty) IconButton(onPressed: () => launchUrl(Uri.parse('tel:$phone')), icon: const Icon(Icons.phone), tooltip: 'Appeler'),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : _messages.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Écris au chauffeur : bagages, point de rendez-vous, retard…', textAlign: TextAlign.center, style: TextStyle(color: NoorTheme.muted)),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(14),
                      itemCount: _messages.length,
                      itemBuilder: (_, i) {
                        final m = _messages[i];
                        final mine = m['mine'] == true;
                        return Align(
                          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                            decoration: BoxDecoration(
                              color: mine ? NoorTheme.green : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: mine ? null : Border.all(color: NoorTheme.line),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${m['body']}', style: TextStyle(color: mine ? Colors.white : NoorTheme.text, fontSize: 15)),
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text('${_hm(m['created_at'])}${mine && m['read'] == true ? ' · lu' : ''}',
                                    style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : NoorTheme.muted)),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
        ),
        if (_loaded && !_open)
          const Padding(padding: EdgeInsets.all(16), child: Text('La messagerie de ce voyage est fermée.', style: TextStyle(color: NoorTheme.muted)))
        else ...[
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
              for (final q in _quick)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ActionChip(label: Text(q), onPressed: () => _send(q))),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 10),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLength: 1000,
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                    textCapitalization: TextCapitalization.sentences,
                    onSubmitted: _send,
                    decoration: InputDecoration(
                      hintText: 'Ton message…',
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: NoorTheme.line)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: NoorTheme.line)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _sending ? null : () => _send(_text.text),
                  style: IconButton.styleFrom(backgroundColor: NoorTheme.green),
                  icon: const Icon(Icons.send),
                ),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- rating

/// After arrival: stars, quick tags and a comment (as RateCard in the web app).
class VoyageRateCard extends StatefulWidget {
  final Map booking;
  final VoidCallback? onDone;
  const VoyageRateCard({super.key, required this.booking, this.onDone});
  @override
  State<VoyageRateCard> createState() => _VoyageRateCardState();
}

class _VoyageRateCardState extends State<VoyageRateCard> {
  int _stars = 0;
  final Set<String> _tags = {};
  final _comment = TextEditingController();
  bool _busy = false;

  static const _tagList = ['Ponctuel', 'Conduite prudente', 'Véhicule propre', 'Sympathique', 'Trajet confortable'];
  static const _words = ['Touche une étoile', 'Très mauvais', 'Mauvais', 'Correct', 'Bien', 'Excellent'];

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final text = [if (_tags.isNotEmpty) _tags.join(', '), if (_comment.text.trim().isNotEmpty) _comment.text.trim()].join(' · ');
      await VoyageApi.rate(_i(widget.booking['id']), _stars, comment: text);
      widget.onDone?.call();
    } catch (e) {
      _toast(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _starRow(int value, {double size = 36, bool tap = false}) => Row(
        mainAxisAlignment: tap ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          for (var n = 1; n <= 5; n++)
            tap
                ? IconButton(
                    onPressed: () => setState(() => _stars = n),
                    icon: Icon(n <= value ? Icons.star_rounded : Icons.star_border_rounded, size: size, color: const Color(0xFFF5B301)),
                  )
                : Icon(n <= value ? Icons.star_rounded : Icons.star_border_rounded, size: size, color: const Color(0xFFF5B301)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final rated = b['rating'] != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFFFAF0), Colors.white], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF5D77A), width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.star_rounded, color: Color(0xFFF5B301)),
          const SizedBox(width: 8),
          Expanded(child: Text(rated ? 'Ton avis' : 'Comment s’est passé ton voyage ?', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5))),
        ]),
        if (rated) ...[
          const SizedBox(height: 6),
          _starRow(_i(b['rating']), size: 24),
          if ((b['rating_comment'] ?? '').toString().isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('« ${b['rating_comment']} »', style: const TextStyle(color: NoorTheme.muted))),
          const SizedBox(height: 4),
          const Text('Merci ! Ton avis aide les autres voyageurs.', style: TextStyle(color: NoorTheme.muted, fontSize: 12.5)),
        ] else ...[
          const SizedBox(height: 4),
          const Text('Note ton chauffeur : ton avis est visible par les autres voyageurs.', style: TextStyle(color: NoorTheme.muted, fontSize: 13)),
          const SizedBox(height: 4),
          _starRow(_stars, tap: true),
          Text(_words[_stars], textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (_stars > 0) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final t in _tagList)
                FilterChip(
                  label: Text(t),
                  selected: _tags.contains(t),
                  selectedColor: NoorTheme.goldSoft,
                  onSelected: (on) => setState(() => on ? _tags.add(t) : _tags.remove(t)),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _comment,
              maxLines: 3,
              maxLength: 220,
              decoration: InputDecoration(
                hintText: 'Un commentaire pour le chauffeur (facultatif)',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: NoorTheme.line)),
              ),
            ),
            FilledButton(
              onPressed: _busy ? null : _send,
              style: FilledButton.styleFrom(backgroundColor: NoorTheme.green, shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text(_busy ? 'Envoi…' : 'Envoyer mon avis', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ]),
    );
  }
}
