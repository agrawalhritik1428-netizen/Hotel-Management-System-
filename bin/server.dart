import 'dart:convert';
import 'dart:io';
import 'dart:math';

final db = File('data.json');
Map<String, dynamic> s = {
  'ownerPin': null,
  'staffPin': null,
  'menu': [],
  'tables': [],
  'orders': [],
  'sales': 0,
  'nextId': 1,
};

const menuCategories = [
  'Starters',
  'Continental',
  'Rice & Biryani',
  'Beverages & Water',
  'Desserts',
];

int newId() => s['nextId']++;

Map find(String list, dynamic id) =>
    (s[list] as List).firstWhere((e) => e['id'] == id,
        orElse: () => throw 'Record not found');

String streamForCategory(String category) =>
    category.toLowerCase().contains('water') ? 'Water' : 'Food';

Map handle(Map r) {
  final a = r['action'];
  if (a == 'status') return {'setup': s['ownerPin'] != null};
  if (a == 'setup') {
    if (s['ownerPin'] != null) throw 'Setup is already complete';
    if ('${r['ownerPin']}'.trim().length < 4 ||
        '${r['staffPin']}'.trim().length < 4) {
      throw 'PIN must be at least 4 characters';
    }
    s['ownerPin'] = '${r['ownerPin']}'.trim();
    s['staffPin'] = '${r['staffPin']}'.trim();
    return {};
  }

  // Customer endpoints require matching table ID and QR token
  if (a == 'customer' || a == 'order') {
    final t = find('tables', r['table']);
    if (t['token'] != r['token']) {
      throw 'Invalid QR code, please scan again';
    }
    if (a == 'order') {
      final rawCart = r['cart'];
      if (rawCart is! Map || rawCart.isEmpty) {
        throw 'Your cart is empty';
      }
      final items = [];
      rawCart.forEach((id, qty) {
        final itemId = id is int ? id : int.tryParse('$id');
        if (itemId == null) return;
        final m = find('menu', itemId);
        if (qty is int && qty > 0 && qty <= 50) {
          final cat = '${m['category'] ?? 'Starters'}';
          items.add({
            'name': m['name'],
            'price': m['price'],
            'qty': qty,
            'category': cat,
            'type': streamForCategory(cat),
          });
        }
      });
      if (items.isEmpty) throw 'No valid items in order';

      for (final stream in ['Food', 'Water']) {
        final part = items.where((i) => i['type'] == stream).toList();
        if (part.isEmpty) continue;
        s['orders'].add({
          'id': newId(),
          'table': t['id'],
          'tableName': t['name'],
          'type': stream,
          'items': part,
          'status': 'New',
        });
        t['occupied'] = true;
      }
    }
    return {
      'name': t['name'],
      'categories': menuCategories,
      'menu': s['menu'],
      'orders': s['orders'].where((o) => o['table'] == t['id']).toList(),
    };
  }

  final owner = r['pin'] == s['ownerPin'] && s['ownerPin'] != null;
  final staff = r['pin'] == s['staffPin'] && s['staffPin'] != null;
  if (!owner && !staff) throw 'Invalid PIN';

  switch (a) {
    case 'data':
      break;
    case 'advance':
      final o = find('orders', r['id']);
      if (o['status'] == 'New') {
        o['status'] = 'Preparing';
      } else {
        o['status'] = 'Served';
      }
    case 'cancel':
      s['orders'].removeWhere((o) => o['id'] == r['id'] && o['status'] == 'New');
    case 'seat':
      find('tables', r['id'])['occupied'] = true;
    case 'clear':
      final mine = s['orders'].where((o) => o['table'] == r['id']).toList();
      if (mine.any((o) => o['status'] != 'Served')) {
        throw 'Serve all orders before clearing the table';
      }
      for (final o in mine) {
        for (final i in o['items']) {
          s['sales'] += (i['price'] as int) * (i['qty'] as int);
        }
      }
      s['orders'].removeWhere((o) => o['table'] == r['id']);
      find('tables', r['id'])['occupied'] = false;
    case 'addItem' when owner:
      final name = '${r['name'] ?? ''}'.trim();
      final price = int.tryParse('${r['price'] ?? ''}');
      final category = '${r['category'] ?? 'Starters'}'.trim();
      if (name.isEmpty || price == null || price < 0) {
        throw 'Enter a valid item name and price';
      }
      final validCategory =
          menuCategories.contains(category) ? category : 'Starters';
      s['menu'].add({
        'id': newId(),
        'name': name,
        'price': price,
        'category': validCategory,
        'type': streamForCategory(validCategory),
      });
    case 'deleteItem' when owner:
      s['menu'].removeWhere((m) => m['id'] == r['id']);
    case 'addTable' when owner:
      final name = '${r['name'] ?? ''}'.trim();
      final seats = int.tryParse('${r['seats'] ?? ''}');
      if (name.isEmpty || seats == null || seats < 1) {
        throw 'Enter a valid table name and seat count';
      }
      s['tables'].add({
        'id': newId(),
        'name': name,
        'seats': seats,
        'occupied': false,
        'token': '${Random.secure().nextInt(1 << 32)}',
      });
    case 'deleteTable' when owner:
      if (find('tables', r['id'])['occupied']) {
        throw 'Cannot delete an occupied table';
      }
      s['tables'].removeWhere((t) => t['id'] == r['id']);
    default:
      throw 'Permission denied';
  }

  return {
    'owner': owner,
    'categories': menuCategories,
    'menu': s['menu'],
    'orders': s['orders'],
    'tables': owner
        ? s['tables']
        : s['tables'].map((t) => {...t as Map}..remove('token')).toList(),
    if (owner) 'sales': s['sales'],
  };
}

Future<void> main() async {
  if (db.existsSync()) {
    s = jsonDecode(db.readAsStringSync()) as Map<String, dynamic>;
  }
  final server = await HttpServer.bind(InternetAddress.anyIPv4, 8080);
  for (final n in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    for (final ip in n.addresses) {
      print('Open: http://${ip.address}:8080');
    }
  }
  await for (final req in server) {
    final res = req.response;
    try {
      if (req.uri.path == '/api' && req.method == 'POST') {
        res.headers.contentType = ContentType.json;
        try {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
          final out = handle(body);
          db.writeAsStringSync(jsonEncode(s));
          res.write(jsonEncode(out));
        } catch (e) {
          res.statusCode = 400;
          res.write(jsonEncode({'error': '$e'}));
        }
      } else {
        final parts = req.uri.pathSegments;
        if (parts.any(
            (p) => p.contains('..') || p.contains('/') || p.contains('\\'))) {
          res.statusCode = 404;
        } else {
          var file = File('build/web/${parts.join('/')}');
          if (!file.existsSync()) file = File('build/web/index.html');
          final ext = file.path.split('.').last;
          const types = {
            'html': 'text/html',
            'js': 'text/javascript',
            'json': 'application/json',
            'wasm': 'application/wasm',
            'png': 'image/png',
          };
          res.headers
              .set('content-type', types[ext] ?? 'application/octet-stream');
          await res.addStream(file.openRead());
        }
      }
      await res.close();
    } catch (e) {
      print(e);
    }
  }
}