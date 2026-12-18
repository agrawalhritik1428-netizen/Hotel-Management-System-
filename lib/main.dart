import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';

const kCategories = [
  'Starters',
  'Continental',
  'Rice & Biryani',
  'Beverages & Water',
  'Desserts',
];

const String kServerOrigin = 'http://10.80.101.99:8080';

Uri apiUri() {
  if (Uri.base.scheme == 'http' || Uri.base.scheme == 'https') {
    return Uri.base.resolve('/api');
  }
  return Uri.parse('$kServerOrigin/api');
}

Future api(Map body) async {
  final res = await http.post(apiUri(), body: jsonEncode(body));
  final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
  if (res.statusCode != 200) throw data['error'] ?? 'Request failed';
  return data;
}

void toast(BuildContext c, Object msg) => ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        content: Text('$msg'),
      ),
    );

Future<List<String>?> ask(
    BuildContext context, String title, List<String> labels) {
  final fields = [for (final _ in labels) TextEditingController()];
  return showDialog<List<String>>(
    context: context,
    builder: (c) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: fields[i],
                decoration: InputDecoration(labelText: labels[i]),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () =>
              Navigator.pop(c, [for (final f in fields) f.text.trim()]),
          child: const Text('Save'),
        ),
      ],
    ),
  ).whenComplete(() {
    for (final f in fields) {
      f.dispose();
    }
  });
}

Future<String?> askCategory(BuildContext context, String itemName) {
  var selected = kCategories.first;
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setModalState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Category for "$itemName"'),
        content: DropdownButtonFormField<String>(
          value: selected,
          items: [
            for (final cat in kCategories)
              DropdownMenuItem(value: cat, child: Text(cat)),
          ],
          onChanged: (val) {
            if (val != null) setModalState(() => selected = val);
          },
          decoration: const InputDecoration(labelText: 'Select Category'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, selected),
            child: const Text('Add Item'),
          ),
        ],
      ),
    ),
  );
}

typedef Send = Future<bool> Function(Map extra);

class Live extends StatefulWidget {
  const Live({
    super.key,
    required this.base,
    required this.load,
    required this.builder,
  });
  final Map base;
  final String load;
  final Widget Function(BuildContext, Map, Send) builder;
  @override
  State<Live> createState() => _LiveState();
}

class _LiveState extends State<Live> {
  Map? data;
  String? error;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final d = await api({...widget.base, 'action': widget.load});
      if (mounted) {
        setState(() {
          data = d;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<bool> send(Map extra) async {
    try {
      await api({...widget.base, ...extra});
      await refresh();
      return true;
    } catch (e) {
      if (mounted) toast(context, e);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (data == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (error == null) const CircularProgressIndicator(),
            if (error == null) const SizedBox(height: 12),
            Text(error ?? 'Loading live data...'),
          ],
        ),
      );
    }
    return Column(children: [
      if (error != null)
        MaterialBanner(
          backgroundColor: Theme.of(context).colorScheme.errorContainer,
          content: Text(error!),
          actions: const [SizedBox()],
        ),
      Expanded(child: widget.builder(context, data!, send)),
    ]);
  }
}

Widget pageContainer({required Widget child}) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: child,
      ),
    );

Widget heading(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
      ),
    );

Widget categoryHeader(BuildContext context, String title) {
  final cs = Theme.of(context).colorScheme;
  return Container(
    margin: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: cs.secondaryContainer.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
    ),
    child: Row(
      children: [
        Icon(Icons.restaurant_menu_rounded,
            size: 18, color: cs.onSecondaryContainer),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: cs.onSecondaryContainer,
          ),
        ),
      ],
    ),
  );
}

String itemsText(Map o) => (o['items'] as List)
    .map((i) => '${i['qty']} × ${i['name']}')
    .join(', ');

Color statusColor(String status) {
  switch (status) {
    case 'New':
      return Colors.amber.shade700;
    case 'Preparing':
      return Colors.blue.shade700;
    case 'Served':
      return Colors.teal.shade700;
    default:
      return Colors.grey.shade700;
  }
}

class CustomerPage extends StatefulWidget {
  const CustomerPage({super.key, required this.table, required this.token});
  final int table;
  final String token;
  @override
  State<CustomerPage> createState() => _CustomerPageState();
}

class _CustomerPageState extends State<CustomerPage> {
  final Map<String, int> cart = {};
  String selectedCategory = 'All';
  bool sending = false;

  void change(String id, int by) => setState(() {
        cart[id] = ((cart[id] ?? 0) + by).clamp(0, 50);
        if (cart[id] == 0) cart.remove(id);
      });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Menu & Order')),
      body: Live(
        base: {'table': widget.table, 'token': widget.token},
        load: 'customer',
        builder: (context, d, send) {
          final menu = (d['menu'] as List).cast();
          final categories =
              (d['categories'] as List?)?.cast<String>() ?? kCategories;
          var total = 0;
          var itemCount = 0;
          for (final m in menu) {
            final q = cart['${m['id']}'] ?? 0;
            total += (m['price'] as int) * q;
            itemCount += q;
          }

          final activeCategories =
              selectedCategory == 'All' ? categories : [selectedCategory];

          return Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(children: [
                for (final chip in ['All', ...categories])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(chip),
                      selected: selectedCategory == chip,
                      onSelected: (_) =>
                          setState(() => selectedCategory = chip),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: pageContainer(
                child: ListView(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: cs.primaryContainer,
                          child: Icon(Icons.table_restaurant_rounded,
                              color: cs.onPrimaryContainer),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Table ${d['name']}',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w800)),
                            Text('Select dishes below to add to your order',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: cs.onSurfaceVariant)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (menu.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Menu is currently empty')),
                    ),
                  for (final cat in activeCategories) ...[
                    Builder(builder: (context) {
                      final items = menu
                          .where((m) => (m['category'] ?? 'Starters') == cat)
                          .toList();
                      if (items.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          categoryHeader(context, cat),
                          for (final m in items)
                            Card(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 5),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 6),
                                title: Text(m['name'],
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16)),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '₹${m['price']}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: cs.primary,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                trailing: Container(
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerHighest
                                        .withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        onPressed: () =>
                                            change('${m['id']}', -1),
                                        icon: const Icon(Icons.remove, size: 18),
                                      ),
                                      SizedBox(
                                        width: 24,
                                        child: Center(
                                          child: Text(
                                            '${cart['${m['id']}'] ?? 0}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () =>
                                            change('${m['id']}', 1),
                                        icon: const Icon(Icons.add, size: 18),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    }),
                  ],
                  heading(context, 'Your Orders'),
                  if ((d['orders'] as List).isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: Text('No active orders yet.',
                          style: TextStyle(color: cs.onSurfaceVariant)),
                    ),
                  for (final o in d['orders'])
                    Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 5),
                      child: ListTile(
                        title: Text(itemsText(o),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        trailing: Chip(
                          label: Text(o['status'],
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600)),
                          backgroundColor: statusColor('${o['status']}'),
                          side: BorderSide.none,
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                ]),
              ),
            ),
            Surface(
              color: cs.surfaceContainerLow,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.shopping_bag_outlined),
                          onPressed: cart.isEmpty || sending
                              ? null
                              : () async {
                                  setState(() => sending = true);
                                  final ok = await send(
                                      {'action': 'order', 'cart': cart});
                                  if (mounted) {
                                    setState(() {
                                      sending = false;
                                      if (ok) cart.clear();
                                    });
                                  }
                                },
                          label: Text(
                            itemCount == 0
                                ? 'Select items to order'
                                : 'Place Order • $itemCount items (₹$total)',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class Surface extends StatelessWidget {
  const Surface({super.key, required this.color, required this.child});
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        border: Border(
          top: BorderSide(
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant
                  .withValues(alpha: 0.6)),
        ),
      ),
      child: child,
    );
  }
}

class StaffPage extends StatefulWidget {
  const StaffPage({super.key, required this.pin});
  final String pin;
  @override
  State<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends State<StaffPage> {
  String filter = 'All';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Staff Console')),
      body: Live(
        base: {'pin': widget.pin},
        load: 'data',
        builder: (context, d, send) {
          final orders = (d['orders'] as List)
              .where((o) =>
                  o['status'] != 'Served' &&
                  (filter == 'All' || o['type'] == filter))
              .toList();
          return pageContainer(
            child: ListView(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Wrap(spacing: 8, children: [
                  for (final f in ['All', 'Food', 'Water'])
                    ChoiceChip(
                      label: Text(f),
                      selected: filter == f,
                      onSelected: (_) => setState(() => filter = f),
                    ),
                ]),
              ),
              heading(context, 'Active Orders'),
              if (orders.isEmpty)
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: const ListTile(title: Text('No pending orders right now')),
                ),
              for (final o in orders)
                Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  color: o['status'] == 'New'
                      ? Colors.amber.shade50
                      : Colors.blue.shade50,
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(14),
                    textColor: Colors.black87,
                    title: Row(
                      children: [
                        Text('Table ${o['tableName']}',
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 10),
                        Chip(
                          label: Text('${o['type']} • ${o['status']}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12)),
                          backgroundColor: statusColor('${o['status']}'),
                          side: BorderSide.none,
                        ),
                      ],
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(itemsText(o),
                          style: const TextStyle(fontSize: 15)),
                    ),
                    trailing: FilledButton(
                      onPressed: () =>
                          send({'action': 'advance', 'id': o['id']}),
                      child: Text(
                          o['status'] == 'New' ? 'Start Prep' : 'Mark Served'),
                    ),
                    onLongPress: () => send({'action': 'cancel', 'id': o['id']}),
                  ),
                ),
              heading(context, 'Tables'),
              for (final t in d['tables'])
                Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                  child: ListTile(
                    leading: Icon(
                      Icons.table_restaurant_rounded,
                      color: t['occupied'] ? cs.error : cs.primary,
                    ),
                    title: Text('Table ${t['name']} (${t['seats']} seats)',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        t['occupied'] ? 'Occupied' : 'Available',
                        style: TextStyle(
                          color: t['occupied'] ? cs.error : cs.primary,
                          fontWeight: FontWeight.w600,
                        )),
                    trailing: OutlinedButton(
                      onPressed: () => send({
                        'action': t['occupied'] ? 'clear' : 'seat',
                        'id': t['id'],
                      }),
                      child: Text(
                          t['occupied'] ? 'Clear Table' : 'Seat Guests'),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
            ]),
          );
        },
      ),
    );
  }
}

class OwnerPage extends StatelessWidget {
  const OwnerPage({super.key, required this.pin});
  final String pin;

  void showQr(BuildContext context, Map t) {
    final origin =
        (Uri.base.scheme == 'http' || Uri.base.scheme == 'https')
            ? Uri.base.origin
            : kServerOrigin;
    final url = '$origin/?table=${t['id']}&token=${t['token']}';
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Table ${t['name']} QR Code'),
        content: SizedBox(
          width: 270,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SizedBox(
                width: 210,
                height: 210,
                child: QrImageView(data: url, backgroundColor: Colors.white),
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(url, textAlign: TextAlign.center),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Owner Dashboard')),
      body: Live(
        base: {'pin': pin},
        load: 'data',
        builder: (context, d, send) {
          final tables = (d['tables'] as List).cast();
          final menu = (d['menu'] as List).cast();
          final categories =
              (d['categories'] as List?)?.cast<String>() ?? kCategories;
          final free = tables.where((t) => !t['occupied']).toList();
          final seats = free.fold<int>(0, (n, t) => n + (t['seats'] as int));

          return pageContainer(
            child: ListView(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _StatCard(
                      label: 'Free Tables',
                      value: '${free.length} / ${tables.length}',
                      icon: Icons.event_seat_rounded,
                      color: cs.primary,
                    ),
                    _StatCard(
                      label: 'Open Seats',
                      value: '$seats',
                      icon: Icons.groups_rounded,
                      color: cs.secondary,
                    ),
                    _StatCard(
                      label: 'Total Sales',
                      value: '₹${d['sales']}',
                      icon: Icons.payments_rounded,
                      color: cs.tertiary,
                    ),
                  ],
                ),
              ),
              heading(context, 'Menu by Category'),
              for (final cat in categories) ...[
                categoryHeader(context, cat),
                ...menu
                    .where((m) => (m['category'] ?? 'Starters') == cat)
                    .map(
                      (m) => Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 4),
                        child: ListTile(
                          title: Text(m['name'],
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('₹${m['price']}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () =>
                                send({'action': 'deleteItem', 'id': m['id']}),
                          ),
                        ),
                      ),
                    ),
              ],
              const SizedBox(height: 12),
              Center(
                child: FilledButton.icon(
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    final v = await ask(
                        context, 'New Menu Item', ['Item Name', 'Price (₹)']);
                    if (v == null || v[0].isEmpty) return;
                    if (!context.mounted) return;
                    final cat = await askCategory(context, v[0]);
                    if (cat != null) {
                      await send({
                        'action': 'addItem',
                        'name': v[0],
                        'price': v[1],
                        'category': cat,
                      });
                    }
                  },
                  label: const Text('Add Menu Item'),
                ),
              ),
              heading(context, 'Tables & QR Codes'),
              for (final t in tables)
                Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: ListTile(
                    title: Text('Table ${t['name']} (${t['seats']} seats)',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(t['occupied'] ? 'Occupied' : 'Available'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: 'Show QR',
                        icon: const Icon(Icons.qr_code_2_rounded),
                        onPressed: () => showQr(context, t),
                      ),
                      IconButton(
                        tooltip: 'Delete Table',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () =>
                            send({'action': 'deleteTable', 'id': t['id']}),
                      ),
                    ]),
                  ),
                ),
              const SizedBox(height: 8),
              Center(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    final v = await ask(
                        context, 'Add Table', ['Table Number', 'Seats']);
                    if (v != null) {
                      await send(
                          {'action': 'addTable', 'name': v[0], 'seats': v[1]});
                    }
                  },
                  label: const Text('Add Table'),
                ),
              ),
              const SizedBox(height: 28),
            ]),
          );
        },
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 2),
                  Text(value,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

ThemeData buildAppTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F6B5B),
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    ),
  );
}

void main() {
  final q = Uri.base.queryParameters;
  final table = int.tryParse(q['table'] ?? '');
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Hotel Manager',
    theme: buildAppTheme(Brightness.light),
    darkTheme: buildAppTheme(Brightness.dark),
    home: table != null
        ? CustomerPage(table: table, token: q['token'] ?? '')
        : const HomePage(),
  ));
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  Future<void> open(BuildContext context, bool owner) async {
    try {
      final status = await api({'action': 'status'});
      if (!context.mounted) return;
      if (!status['setup']) {
        final v = await ask(context, 'Initial Setup: Set PINs',
            ['Owner PIN', 'Staff PIN']);
        if (v == null) return;
        await api({'action': 'setup', 'ownerPin': v[0], 'staffPin': v[1]});
        if (context.mounted) {
          toast(context, 'PINs saved. Please log in.');
        }
        return;
      }
      final v =
          await ask(context, owner ? 'Owner Login' : 'Staff Login', ['PIN']);
      if (v == null) return;
      final d = await api({'action': 'data', 'pin': v[0]});
      if (!context.mounted) return;
      if (owner && !d['owner']) throw 'This is not an Owner PIN';
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => owner ? OwnerPage(pin: v[0]) : StaffPage(pin: v[0]),
        ),
      );
    } catch (e) {
      if (context.mounted) toast(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Hotel Manager')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: cs.primaryContainer,
                      child: Icon(Icons.hotel_rounded,
                          size: 30, color: cs.onPrimaryContainer),
                    ),
                    const SizedBox(height: 14),
                    Text('Hotel Manager',
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text('Select your role to continue',
                        style: TextStyle(color: cs.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.admin_panel_settings_outlined),
                        onPressed: () => open(context, true),
                        label: const Text('Owner'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.badge_outlined),
                        onPressed: () => open(context, false),
                        label: const Text('Staff'),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Customers: Scan your table QR code to view menu & order',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}