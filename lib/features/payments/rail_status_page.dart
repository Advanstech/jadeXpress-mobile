import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// What the bank has actually switched on for the Stanbic/N-Genius outlet.
/// The app reports the outlet truth rather than offering an unusable button.
class RailStatusPage extends StatefulWidget {
  const RailStatusPage({super.key, required this.session});

  final SessionController session;

  @override
  State<RailStatusPage> createState() => _RailStatusPageState();
}

class _RailStatusPageState extends State<RailStatusPage> {
  Map<String, dynamic>? _capabilities;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool probe = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.session.api.get(
        'payments/gateway/capabilities',
        query: probe ? {'probe': 'true'} : null,
      );
      if (!mounted) return;
      setState(
        () =>
            _capabilities = raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    // The staff endpoint answers `{ methods: { card: ['VISA'] } }` while the
    // public storefront one flattens it to `cardSchemes` — accept both.
    final methods = _capabilities?['methods'];
    final methodCards = methods is Map && methods['card'] is List
        ? (methods['card'] as List).map((e) => '$e').toList()
        : const <String>[];
    final card =
        _capabilities?['cardAvailable'] == true || methodCards.isNotEmpty;
    final momo = _capabilities?['mobileMoneyAvailable'] == true;
    final schemes = (_capabilities?['cardSchemes'] is List)
        ? (_capabilities!['cardSchemes'] as List).map((e) => '$e').toList()
        : methodCards;
    final observedAt = _capabilities?['observedAt'];
    final liveCount = (card ? 1 : 0) + (momo ? 1 : 0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment rail'),
        actions: [
          IconButton(
            tooltip: 'Re-check with the bank',
            onPressed: _loading ? null : () => _load(probe: true),
            icon: _loading
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(probe: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ResponsiveLayout.listPadding(context),
          children: [
            const PageIntro(
              eyebrow: 'STANBIC · N-GENIUS',
              title: 'Know what customers can pay with.',
              subtitle:
                  'Live capabilities reported by the bank for this outlet.',
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            const SizedBox(height: 22),
            if (_error != null)
              InlineError(message: _error!, onRetry: () => _load())
            else if (_loading && _capabilities == null)
              const Padding(
                padding: EdgeInsets.only(top: 50),
                child: LoadingState(label: 'Checking with the bank…'),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: JadeTheme.heroGradient,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    Container(
                      height: 52,
                      width: 52,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.account_balance_outlined,
                        color: JadeTheme.goldSoft,
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$liveCount of 2 methods live',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            liveCount == 2
                                ? 'The outlet is ready for every supported method.'
                                : 'Only enabled methods appear at checkout.',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(
                'Accepted methods',
                subtitle: 'Observed directly from gateway capabilities',
              ),
              const SizedBox(height: 12),
              _RailCard(
                title: 'Cards',
                subtitle: schemes.isEmpty
                    ? 'No card scheme reported'
                    : schemes.join(' · '),
                description: card
                    ? 'Customers can continue to the hosted card payment page.'
                    : 'Card payments are not currently available on this outlet.',
                live: card,
                icon: Icons.credit_card_outlined,
              ),
              const SizedBox(height: 12),
              _RailCard(
                title: 'Mobile money',
                subtitle: momo
                    ? 'MTN · Vodafone · AirtelTigo'
                    : 'Not provisioned yet',
                description: momo
                    ? 'Wallet choices are available on the bank’s hosted pay page.'
                    : 'Wallet options appear automatically when Stanbic enables them.',
                live: momo,
                icon: Icons.phone_iphone_outlined,
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.lightbulb_outline, size: 20),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Why is a method missing?',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Text(
                      'The hosted pay page only offers what Stanbic has enabled for this N-Genius outlet. No app update is needed when the bank turns on another method — re-check here and it appears.',
                      style: TextStyle(height: 1.5, fontSize: 14),
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Storefront checkout uses the same probe, so a customer never taps a wallet the bank cannot charge.',
                      style: TextStyle(
                        height: 1.5,
                        fontSize: 13,
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.schedule_outlined, size: 13, color: colors.muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      '${_capabilities?['gateway'] ?? 'ngenius'} · checked ${observedAt == null ? 'never' : dateTimeLabel(observedAt)}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RailCard extends StatelessWidget {
  const _RailCard({
    required this.title,
    required this.subtitle,
    required this.description,
    required this.live,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final String description;
  final bool live;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final color = live ? colors.primary : colors.warning;
    final background = (live ? colors.primary : colors.warning).withValues(
      alpha: 0.12,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                JadeIconBox(
                  icon,
                  size: 44,
                  color: color,
                  background: background,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 13, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                StatusChip(status: live ? 'live' : 'off', compact: true),
              ],
            ),
            const SizedBox(height: 13),
            Text(
              description,
              style: TextStyle(color: colors.muted, fontSize: 13, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}
