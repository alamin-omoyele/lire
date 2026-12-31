import 'dart:convert';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hive_flutter/hive_flutter.dart';

late Box box;
late List<Map<String, dynamic>> items;
late Map<String, dynamic> info, state;
final tts = FlutterTts();
final wordRe = RegExp(r"\p{L}+(?:-\p{L}+)*'?", unicode: true);
const gaps = [0, 1, 3, 7, 14, 30, 60, 120];
const tenseNames = ['present', 'past (j’ai …)', 'past (j’étais …)', 'future', 'conditional', 'subjunctive'];
const big = TextStyle(fontSize: 28, height: 1.35, fontWeight: FontWeight.w600);
const dim = TextStyle(color: CupertinoColors.systemGrey);

Map get met => state['words'];
int now() => DateTime.now().millisecondsSinceEpoch;
String norm(String s) => s.toLowerCase().replaceAll('’', "'");
List<String> unitsOf(Map item) => (item['u'] as List).cast<String>();
String english(Map item) => (item['e'] as List).first as String;
void save() => box.put('v2', jsonEncode(state));
void say(String text, [double rate = 0.45]) async {
  await tts.setLanguage('fr-FR');
  await tts.setSpeechRate(rate);
  await tts.speak(text);
}

bool learned(Map w) => (w['days'] as List).length >= 3 && (w['ctx'] as List).length >= 3;
int unlocked() => min(5, met.values.where((w) => w['b'] >= 2).length ~/ 40);
int unmet(Map item) => unitsOf(item).where((u) => !met.containsKey(u)).toSet().length;
bool heldOut(int i) => i % 25 == 7;

/// The next practice sentence, or null when nothing is left.
int? pick(Set<int> used, int newLeft, String? focus) {
  bool free(int i) => !used.contains(i) && !heldOut(i);
  final due = focus != null
      ? [focus]
      : (met.keys.cast<String>().where((k) => met[k]['due'] <= now()).toList()..sort((a, b) => (met[a]['due'] as int).compareTo(met[b]['due'] as int)));
  for (final word in due) {
    int? best;
    var bestScore = 1 << 30;
    for (var i = 0; i < items.length; i++) {
      if (!free(i) || !unitsOf(items[i]).contains(word)) continue;
      final seenBefore = (met[word]?['ctx'] as List?)?.contains(items[i]['f']) ?? false;
      final score = unmet(items[i]) * 100 + (seenBefore ? 50 : 0) + (items[i]['n'] as int);
      if (score < bestScore) { best = i; bestScore = score; }
    }
    if (best != null) return best;
  }
  if (newLeft <= 0 || focus != null) return null;
  final level = unlocked();
  for (var want = 1; want <= 3; want++) {
    int? best;
    var bestScore = 1 << 30;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (!free(i) || item['t'] > level || unmet(item) != want) continue;
      // short and common first, preferring a newly unlocked tense
      final score = (item['n'] as int) * 1000 + (item['r'] as int) - (item['t'] == level ? 500 : 0);
      if (score < bestScore) { best = i; bestScore = score; }
    }
    if (best != null) return best;
  }
  return null;
}

/// A short sentence using another form of one of the same verbs.
Map<String, dynamic>? contrast(Map item) {
  for (final u in unitsOf(item)) {
    final w = info[u];
    if (w['d'] == '') continue;
    Map<String, dynamic>? fallback;
    for (final other in items) {
      if (other['f'] == item['f'] || other['n'] > 4 || other['t'] > unlocked() || english(other) == english(item)) continue;
      final differs = unitsOf(other).any((x) => x != u && info[x]['l'] == w['l']);
      if (!differs) continue;
      if (unmet(other) == 0) return other;
      if (unmet(other) <= 2 && (other['n'] - item['n']).abs() <= 1) fallback ??= other;
    }
    if (fallback != null) return fallback;
  }
  return null;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  box = await Hive.openBox('lire');
  final data = jsonDecode(await rootBundle.loadString('assets/data.json'));
  items = (data['items'] as List).cast<Map<String, dynamic>>();
  info = data['words'];
  state = jsonDecode(box.get('v2', defaultValue: '{"words":{},"log":[],"checks":[],"checked":0}'));
  runApp(const CupertinoApp(title: 'Lire', theme: CupertinoThemeData(primaryColor: CupertinoColors.systemIndigo), home: Home()));
}

Widget button(String label, VoidCallback onTap, {bool filled = false}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: SizedBox(width: double.infinity, child: filled ? CupertinoButton.filled(onPressed: onTap, child: Text(label)) : CupertinoButton(onPressed: onTap, child: Text(label))));

Widget page(String title, List<Widget> children, {double? progress, List<Widget> footer = const []}) => CupertinoPageScaffold(
    backgroundColor: CupertinoColors.systemGroupedBackground,
    navigationBar: CupertinoNavigationBar(middle: Text(title)),
    child: SafeArea(child: Column(children: [
      if (progress != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: Stack(children: [
                Container(color: CupertinoColors.systemGrey4),
                AnimatedFractionallySizedBox(alignment: Alignment.centerLeft, duration: const Duration(milliseconds: 350), widthFactor: progress, heightFactor: 1, child: Container(color: CupertinoColors.systemIndigo)),
              ]),
            ),
          ),
        ),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: children)),
      if (footer.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), child: Column(mainAxisSize: MainAxisSize.min, children: footer)),
    ])));

Widget card(List<Widget> children) => Builder(
    builder: (context) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context), borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ));

/// Turns a dictionary label into everyday English.
String plain(String d) {
  if (d.isEmpty) return '';
  if (d.contains('participle')) return d.contains('past') ? 'done (used in past forms)' : '-ing form';
  final plural = d.contains('plural');
  final who = [
    if (d.contains('first')) plural ? 'we' : 'I',
    if (d.contains('second')) 'you',
    if (d.contains('third')) plural ? 'they' : 'he / she',
  ].join(' or ');
  final when = d.contains('imperfect') ? 'used to / was doing'
      : d.contains('conditional') ? 'would'
      : d.contains('subjunctive') ? 'after words like “that”'
      : d.contains('future') ? 'will'
      : d.contains('imperative') ? 'a command'
      : d.contains('present') ? 'now' : '';
  final text = [who, when].where((x) => x.isNotEmpty).join(', ');
  return text.isEmpty ? d : text;
}

/// The sentence with whatever differs from [other] coloured.
Widget marked(Map item, Map? other) {
  final text = item['f'] as String;
  final spans = <TextSpan>[];
  var last = 0;
  for (final m in wordRe.allMatches(text)) {
    final u = norm(m[0]!);
    var from = u.length;
    if (other != null && !unitsOf(other).contains(u) && info[u] != null) {
      for (final x in unitsOf(other)) {
        if (info[x]['l'] != info[u]['l']) continue;
        var n = 0;
        while (n < min(u.length, x.length) && u[n] == x[n]) {
          n++;
        }
        from = n >= 2 ? min(n, u.length - 1) : 0;
      }
    }
    spans.add(TextSpan(text: text.substring(last, m.start + from)));
    spans.add(TextSpan(text: text.substring(m.start + from, m.end), style: const TextStyle(color: CupertinoColors.systemOrange)));
    last = m.end;
  }
  spans.add(TextSpan(text: text.substring(last)));
  return Builder(builder: (context) => Text.rich(TextSpan(style: CupertinoTheme.of(context).textTheme.textStyle.merge(big), children: spans)));
}

Widget breakdown(Map item) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final u in unitsOf(item))
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('$u  ·  ${info[u]['g']}${info[u]['d'] != '' ? '  (${info[u]['l']}: ${plain(info[u]['d'])})' : ''}')),
      for (final p in item['p'] as List)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('Together, ${p[0]}: ${p[1]}', style: dim)),
    ]);

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  String note = '';
  Future<void> open(Widget screen) async {
    await Navigator.push(context, CupertinoPageRoute(builder: (_) => screen));
    setState(() {});
  }

  Future<void> restore() async {
    try {
      final j = jsonDecode((await Clipboard.getData('text/plain'))!.text!);
      if (j['words'] is! Map || j['log'] is! List) throw const FormatException();
      if (!mounted) return;
      final ok = await showCupertinoDialog<bool>(context: context, builder: (c) => CupertinoAlertDialog(
            title: const Text('Replace your progress?'),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(c, true), child: const Text('Replace')),
            ],
          ));
      if (ok != true) return;
      state = j;
      save();
      setState(() => note = 'Backup restored.');
    } catch (_) {
      setState(() => note = 'The clipboard has no Lire backup.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final weak = met.keys.where((k) => met[k]['miss'] >= 2 && !learned(met[k])).take(20).join(', ');
    return page('Lire', [
      Text('${met.length} words met · ${met.values.where((w) => learned(w)).length} learned', style: dim),
      Text('Up to: ${tenseNames[unlocked()]}', style: dim),
      button('Start', () => open(const Practice()), filled: true),
      button('My words', () => open(const Words())),
      button('Progress check', () => open(const Check())),
      for (final c in state['checks'] as List) Text('${c['date']}: understood ${c['score']} of ${c['of']}', style: dim),
      if (weak.isNotEmpty) ...[const SizedBox(height: 20), const Text('Struggling with', style: dim), Text(weak)],
      const SizedBox(height: 20),
      button('Copy backup', () {
        Clipboard.setData(ClipboardData(text: jsonEncode(state)));
        setState(() => note = 'Backup copied. Paste it somewhere safe.');
      }),
      button('Restore from clipboard', restore),
      Text(note, style: dim),
      const Text('Sentences: Tatoeba (CC BY 2.0 FR). Dictionary: Wiktionary via kaikki.org (CC BY-SA).', style: dim),
    ]);
  }
}

class Words extends StatefulWidget {
  const Words({super.key});
  @override
  State<Words> createState() => _Words();
}

class _Words extends State<Words> {
  String status(Map w) {
    final days = (((w['due'] as int) - now()) / 86400000).ceil();
    final kind = learned(w) ? 'learned' : (w['b'] == 0 ? 'new' : 'learning');
    return '$kind · ${days <= 0 ? 'due now' : 'in $days d'}';
  }

  @override
  Widget build(BuildContext context) {
    final keys = met.keys.cast<String>().toList()..sort();
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(middle: Text('My words')),
      child: SafeArea(child: ListView.builder(
        itemCount: keys.length,
        itemBuilder: (c, i) => CupertinoListTile(
          title: Text(keys[i]),
          subtitle: Text(status(met[keys[i]])),
          onTap: () async {
            await Navigator.push(context, CupertinoPageRoute(builder: (_) => Practice(focus: keys[i])));
            setState(() {});
          },
        ),
      )),
    );
  }
}

class Practice extends StatefulWidget {
  final String? focus;
  const Practice({this.focus, super.key});
  @override
  State<Practice> createState() => _Practice();
}

class _Practice extends State<Practice> {
  final input = TextEditingController();
  final used = <int>{};
  final trouble = <String>{};
  int done = 0, newLeft = 4;
  int? index;
  bool meeting = false, shown = false, why = false;
  String? verdict, answer;
  Map<String, dynamic>? pair;
  bool askPair = false;

  @override
  void initState() {
    super.initState();
    // slow down when recent answers go badly
    final log = (state['log'] as List).cast<num>();
    if (log.length >= 10) {
      final rate = log.reduce((a, b) => a + b) / log.length;
      newLeft = rate < 0.7 ? 0 : (rate < 0.8 ? 2 : 4);
    }
    load();
  }

  void load() {
    index = done < 12 ? pick(used, newLeft, widget.focus) : null;
    meeting = false; shown = false; why = false; verdict = null; answer = null; pair = null;
    trouble.clear(); input.clear();
    if (index == null) return;
    final item = items[index!];
    used.add(index!);
    if (unmet(item) > 0 && widget.focus == null) {
      meeting = true;
      newLeft--;
      pair = contrast(item);
      askPair = Random().nextBool();
    }
  }

  void advance() {
    done++;
    setState(load);
  }

  void remember(String u) {
    met.putIfAbsent(u, () => {'b': 0, 'due': now(), 'days': [], 'ctx': [], 'miss': 0});
  }

  void finishMeet() {
    unitsOf(items[index!]).forEach(remember);
    save();
    advance();
  }

  void grade() {
    final item = items[index!];
    final today = DateTime.now().toIso8601String().substring(0, 10);
    for (final u in unitsOf(item).toSet()) {
      remember(u);
      final w = met[u];
      if (trouble.contains(u) || (verdict == 'missed' && trouble.isEmpty && w['b'] < 3)) {
        w['miss'] = w['miss'] + 1;
        w['b'] = max(0, (w['b'] as int) - 2);
        w['due'] = now() + 600000;
      } else if (verdict == 'got' && w['due'] <= now()) {
        w['b'] = min(gaps.length, (w['b'] as int) + 1);
        w['due'] = now() + (w['b'] == 1 ? 600000 : gaps[(w['b'] as int) - 1] * 86400000);
        if (!(w['days'] as List).contains(today)) (w['days'] as List).add(today);
        if (!(w['ctx'] as List).contains(item['f'])) (w['ctx'] as List).add(item['f']);
      }
    }
    final log = state['log'] as List;
    log.add(verdict == 'got' ? 1 : (verdict == 'partly' ? 0.5 : 0));
    if (log.length > 20) log.removeAt(0);
    save();
    advance();
  }

  Widget play(String text, [double rate = 0.45]) => CupertinoButton(
        padding: const EdgeInsets.only(right: 16),
        onPressed: () => say(text, rate),
        child: Icon(rate < 0.4 ? CupertinoIcons.tortoise : CupertinoIcons.speaker_2_fill),
      );

  @override
  Widget build(BuildContext context) {
    if (index == null) {
      return page('Done', [
        const SizedBox(height: 60),
        const Icon(CupertinoIcons.checkmark_circle_fill, size: 88, color: CupertinoColors.systemGreen),
        const SizedBox(height: 16),
        Text(done == 0 ? 'Nothing due right now.' : '$done done. Nice work.', textAlign: TextAlign.center, style: big),
      ], footer: [button('Back', () => Navigator.pop(context), filled: true)]);
    }
    final item = items[index!];
    final f = item['f'] as String;
    final body = <Widget>[];
    final footer = <Widget>[];

    if (meeting) {
      final other = pair;
      final quizzing = other != null && answer == null;
      final target = askPair && other != null ? other : item;
      body.add(const Text('NEW · just look and listen', style: dim));
      body.add(const SizedBox(height: 12));
      for (final x in [item, if (other != null) other]) {
        body.add(card([
          marked(x, x == item ? other : item),
          if (!quizzing) Text(english(x), style: dim),
          play(x['f']),
        ]));
      }
      if (other != null && quizzing) {
        body.add(Text('Which one means “${english(target)}”?'));
        for (final x in [item, other]) {
          footer.add(button(x['f'], () => setState(() => answer = x['f'])));
        }
      } else {
        if (other != null) body.add(Text(answer == target['f'] ? '✓ Yes. The orange part is what changes.' : 'It was “${target['f']}”. The orange part is what changes.'));
        body.add(card([breakdown(item), if (other != null) breakdown(other)]));
        footer.add(button('Continue', finishMeet, filled: true));
        footer.add(button('I already know this', () {
          for (final u in unitsOf(item)) {
            remember(u);
            met[u]['b'] = max(met[u]['b'] as int, 3);
            met[u]['due'] = now() + 7 * 86400000;
          }
          save();
          advance();
        }));
      }
    } else {
      body.add(card([const Text('What does this mean?', style: dim), const SizedBox(height: 10), marked(item, null), play(f)]));
      if (!shown) {
        body.add(CupertinoTextField(controller: input, placeholder: 'In English', padding: const EdgeInsets.all(16)));
        footer.add(button('Check', () { setState(() => shown = true); say(f); }, filled: true));
      } else {
        body.add(card([
          const Text('Yours', style: dim), Text(input.text.isEmpty ? '—' : input.text),
          const SizedBox(height: 12),
          const Text('Reference', style: dim),
          Text((item['e'] as List).join('\n'), style: const TextStyle(fontSize: 20)),
          Row(children: [play(f, 0.25), CupertinoButton(padding: EdgeInsets.zero, onPressed: () => setState(() => why = !why), child: const Text('Why?'))]),
          if (why) breakdown(item),
        ]));
        if (verdict == null) {
          footer.add(button('Got it', () { HapticFeedback.lightImpact(); verdict = 'got'; grade(); }, filled: true));
          footer.add(Row(children: [
            Expanded(child: button('Partly', () => setState(() => verdict = 'partly'))),
            Expanded(child: button('Missed it', () => setState(() => verdict = 'missed'))),
          ]));
        } else {
          body.add(const Text('Which words troubled you?', style: dim));
          body.add(Wrap(spacing: 8, children: [
            for (final u in unitsOf(item).toSet())
              CupertinoButton(
                onPressed: () => setState(() { if (!trouble.remove(u)) trouble.add(u); }),
                child: Text(trouble.contains(u) ? '✓ $u' : u),
              ),
          ]));
          footer.add(button('Continue', grade, filled: true));
        }
      }
    }

    return page('${done + 1} of 12', [
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: Column(key: ValueKey(index), crossAxisAlignment: CrossAxisAlignment.start, children: body),
      ),
    ], progress: done / 12, footer: footer);
  }
}

class Check extends StatefulWidget {
  const Check({super.key});
  @override
  State<Check> createState() => _Check();
}

class _Check extends State<Check> {
  late final List<Map<String, dynamic>> quiz;
  int i = 0;
  double score = 0;
  bool shown = false;

  @override
  void initState() {
    super.initState();
    // fresh held-out sentences each time, spread from easy to harder
    final pool = [for (var k = 0; k < items.length; k++) if (heldOut(k) && items[k]['n'] >= 2 && items[k]['t'] <= 2) items[k]];
    pool.shuffle(Random(1));
    quiz = pool.skip(state['checked'] as int).take(20).toList();
  }

  void mark(double v) {
    score += v;
    if (i + 1 < quiz.length) {
      setState(() { i++; shown = false; });
      return;
    }
    (state['checks'] as List).add({'date': DateTime.now().toIso8601String().substring(0, 10), 'score': score, 'of': quiz.length});
    state['checked'] = (state['checked'] as int) + quiz.length;
    save();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (quiz.isEmpty) return page('Progress check', [const Text('No unused check sentences left.')]);
    return page('Check ${i + 1} of ${quiz.length}', [
      const Text('No help here. Do you understand it?', style: dim),
      const SizedBox(height: 12),
      Text(quiz[i]['f'], style: big),
      if (!shown)
        button('Show meaning', () => setState(() => shown = true), filled: true)
      else ...[
        Text(english(quiz[i]), style: const TextStyle(fontSize: 20)),
        button('Got it', () => mark(1), filled: true),
        button('Partly', () => mark(0.5)),
        button('Missed it', () => mark(0)),
      ],
    ]);
  }
}
