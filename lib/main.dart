import 'dart:convert';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hive_flutter/hive_flutter.dart';

late Box box;
late Map<String, dynamic> data, state;
final tts = FlutterTts();
final wordRe = RegExp(r"\p{L}+(?:-\p{L}+)*'?", unicode: true);
String norm(String s) => s.toLowerCase().replaceAll('’', "'");
List<String> units(String s) => wordRe.allMatches(norm(s)).map((m) => m[0]!).toList();
String lemma(String w) => data['forms'][w] ?? w;
Map get words => state['words'];
Map get seen => state['seen'];
void save() => box.put('state', jsonEncode(state));
void say(String t, [double rate = 0.45]) async {
  await tts.setLanguage('fr-FR');
  await tts.setSpeechRate(rate);
  await tts.speak(t);
}

bool known(String l) => (words[l] ?? -1) >= 2 || (words[l] == null && (data['rank'][l] ?? 0) < state['level']);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  box = await Hive.openBox('lire');
  data = jsonDecode(await rootBundle.loadString('assets/data.json'));
  state = jsonDecode(box.get('state', defaultValue: '{"level":null,"words":{},"seen":{}}'));
  runApp(const CupertinoApp(title: 'Lire', home: Home()));
}

List<Map> session() {
  final now = DateTime.now().millisecondsSinceEpoch;
  final all = (data['sentences'] as List).cast<Map>();
  final reverse = all.where((s) => seen[s['f']] != null && seen[s['f']] > 0 && seen[s['f']] <= now).take(2).map((s) => {...s, 'rev': true}).toList();
  final unseen = all.where((s) => seen[s['f']] == null).toList()..shuffle();
  double score(Map s) {
    final ls = units(s['f']).where(data['forms'].containsKey).map(lemma).toSet();
    final fresh = ls.where((l) => !known(l)).length;
    final weak = ls.where((l) => words[l] != null && words[l] < 2).length;
    return ((fresh >= 1 && fresh <= 2 ? 10 : -fresh.toDouble()) + min(weak, 2) * 5 - (s['r'] - state['level']).abs() / 1000.0).toDouble();
  }
  final scored = [for (final s in unseen.take(1500)) (score(s), s)]..sort((a, b) => b.$1.compareTo(a.$1));
  return [...scored.take(10 - reverse.length).map((e) => e.$2), ...reverse];
}

List<Map> placement() {
  final all = (data['sentences'] as List).cast<Map>();
  return [for (final r in [150, 300, 500, 800, 1200, 1700, 2300, 3000, 4000, 5500])
    {...all.firstWhere((s) => s['r'] >= r && units(s['f']).length >= 5, orElse: () => all.last), 'band': r}];
}

Widget button(String label, VoidCallback onTap, {bool filled = false}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: SizedBox(width: double.infinity, child: filled ? CupertinoButton.filled(onPressed: onTap, child: Text(label)) : CupertinoButton(onPressed: onTap, child: Text(label))));

Widget page(String title, List<Widget> children) => CupertinoPageScaffold(
    navigationBar: CupertinoNavigationBar(middle: Text(title)),
    child: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: children)));

const big = TextStyle(fontSize: 26, height: 1.4);
const dim = TextStyle(color: CupertinoColors.systemGrey);

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  Future<void> open(List<Map> items, bool test) async {
    await Navigator.push(context, CupertinoPageRoute(builder: (_) => Practice(items, test)));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final weak = words.entries.where((e) => e.value < 2).map((e) => e.key).take(20).join(', ');
    final learned = words.values.where((v) => v >= 2).length;
    final placed = state['level'] != null;
    return page('Lire', [
      Text('${seen.length} sentences read · $learned words learned', style: dim),
      button(placed ? 'Start' : 'Find my level', () => open(placed ? session() : placement(), !placed), filled: true),
      if (weak.isNotEmpty) ...[const SizedBox(height: 24), const Text('Weak words', style: dim), Text(weak)],
      const SizedBox(height: 32),
      button('Copy backup', () => Clipboard.setData(ClipboardData(text: jsonEncode(state)))),
      button('Restore from clipboard', () async {
        try {
          final j = jsonDecode((await Clipboard.getData('text/plain'))!.text!);
          if (j['words'] is! Map || j['seen'] is! Map) return;
          setState(() => state = j);
          save();
        } catch (_) {}
      }),
      const SizedBox(height: 24),
      const Text('Sentences: Tatoeba (CC BY 2.0 FR). Dictionary: Wiktionary via kaikki.org (CC BY-SA).', style: dim),
    ]);
  }
}

class Practice extends StatefulWidget {
  final List<Map> items;
  final bool test;
  const Practice(this.items, this.test, {super.key});
  @override
  State<Practice> createState() => _Practice();
}

class _Practice extends State<Practice> {
  int i = 0, misses = 0, level = 100;
  bool shown = false;
  final input = TextEditingController();
  final Set<String> trouble = {};
  String? verdict;
  Map get item => widget.items[i];

  void lookup(String w) {
    final f = item['f'] as String;
    final phrases = <String>[];
    final m = wordRe.allMatches(norm(f)).toList();
    for (var n = 4; n > 1; n--) {
      for (var a = 0; a + n <= m.length; a++) {
        final p = norm(f).substring(m[a].start, m[a + n - 1].end);
        if (data['gloss'][lemma(p)] != null && m.sublist(a, a + n).any((x) => x[0] == w)) phrases.add(p);
      }
    }
    setState(() => trouble.add(lemma(w)));
    showCupertinoModalPopup(context: context, builder: (c) => CupertinoActionSheet(
      title: Text(w, style: big),
      message: Text([
        for (final p in [...phrases, w]) '$p${lemma(p) != p ? ' (from ${lemma(p)})' : ''}: ${data['gloss'][lemma(p)] ?? 'not in dictionary'}'
      ].join('\n\n')),
      actions: [CupertinoActionSheetAction(onPressed: () => say(w), child: const Text('Hear it'))],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(c), child: const Text('Close')),
    ));
  }

  void choose(String v) {
    verdict = v;
    if (widget.test) {
      next();
    } else {
      setState(() {});
    }
  }

  void next() {
    final v = verdict!;
    final rev = item['rev'] == true;
    if (widget.test) {
      if (v == 'got') { level = item['band']; misses = 0; }
      if (v == 'missed') misses++; else misses = 0;
    }
    for (final l in units(item['f']).where(data['forms'].containsKey).map(lemma).toSet()) {
      if (trouble.contains(l)) { words[l] = 0; }
      else if (v == 'got' && !widget.test) { words[l] = (words[l] ?? (known(l) ? 2 : 0)) + 1; }
    }
    if (!widget.test) {
      // 0 means never repeat; otherwise the time it may come back reversed
      seen[item['f']] = v == 'got' && !rev ? DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch : 0;
    }
    final done = i + 1 >= widget.items.length || (widget.test && misses >= 2);
    if (done && widget.test) state['level'] = level;
    save();
    if (done) { Navigator.pop(context); return; }
    setState(() { i++; shown = false; verdict = null; trouble.clear(); input.clear(); });
  }

  Widget french(String f) {
    final out = <Widget>[];
    for (final token in f.split(' ')) {
      final w = units(token);
      out.add(Wrap(children: w.isEmpty ? [Text(token, style: big)] : _parts(token)));
    }
    return Wrap(spacing: 7, children: out);
  }

  List<Widget> _parts(String token) {
    final out = <Widget>[];
    var last = 0;
    for (final m in wordRe.allMatches(token)) {
      if (m.start > last) out.add(Text(token.substring(last, m.start), style: big));
      final w = norm(m[0]!);
      out.add(GestureDetector(onTap: () => lookup(w), child: Text(m[0]!, style: trouble.contains(lemma(w)) ? big.copyWith(color: CupertinoColors.activeOrange) : big)));
      last = m.end;
    }
    if (last < token.length) out.add(Text(token.substring(last), style: big));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final rev = item['rev'] == true;
    final f = item['f'] as String;
    final en = (item['e'] as List).join('\n');
    return page('${i + 1} of ${widget.items.length}', [
      Text(rev ? 'Write this in French' : 'What does this mean?', style: dim),
      const SizedBox(height: 12),
      if (rev) Text((item['e'] as List).first, style: big) else french(f),
      const SizedBox(height: 20),
      if (!shown) ...[
        CupertinoTextField(controller: input, placeholder: rev ? 'En français' : 'In English', minLines: 2, maxLines: 4, padding: const EdgeInsets.all(14), autocorrect: !rev, enableSuggestions: !rev),
        button('Check', () { setState(() => shown = true); say(f); }, filled: true),
        if (!rev && !widget.test) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Tap any French word for help.', style: dim)),
      ] else ...[
        const Text('Yours', style: dim), Text(input.text.isEmpty ? '—' : input.text),
        const SizedBox(height: 14),
        const Text('Reference', style: dim),
        if (rev) french(f) else Text(en, style: const TextStyle(fontSize: 20)),
        Row(children: [
          CupertinoButton(onPressed: () => say(f), child: const Text('Play')),
          CupertinoButton(onPressed: () => say(f, 0.25), child: const Text('Slow')),
        ]),
        if (verdict == null) ...[
          button('Got it', () { verdict = 'got'; next(); }, filled: true),
          button('Partly', () => choose('partly')),
          button('Missed it', () => choose('missed')),
        ] else ...[
          const Text('Tap the words that troubled you, then continue.', style: dim),
          french(f),
          button('Continue', next, filled: true),
        ],
      ],
    ]);
  }
}
