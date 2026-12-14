String _norm(String s) {
  s = s.toLowerCase().replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
  const map = {'أ':'ا','إ':'ا','آ':'ا','ٱ':'ا','ى':'ي','ئ':'ي','ؤ':'و','ة':'ه','گ':'ك','ک':'ك','ی':'ي',
    '0':'o','1':'i','3':'e','4':'a','5':'s','7':'h'};
  s = s.split('').map((c) => map[c] ?? c).join();
  return s.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
}
// كلمات قصيرة: تطابق كامل فقط حتى لا تُرفض أسماء مثل "عكس"
const _exact = ['كس','زب','طيز','خرا','خرى','كلب','حمار','عير','قحبه','sex','xx','ass','kos','zb'];
// كلمات تُرفض أينما وردت
const _inside = ['نيك','منيوك','متناك','شرموط','عرص','معرص','قحاب','عاهر','منيك','طيزك','كسم','كسك','كسخت','زبي','ايري','خول','لوطي','ديوث','قواد','عبيط','اهبل','حيوان','خنزير','زفت','وسخ','منايك','مقود','زامل','قحبون','عطاي','ترمه','مكوه','بعبوص','لحس','مص_','fuck','porn','bitch','dick','pusy','nik','sharmot','xnx','nude'];

String? checkName(String raw) {
  final name = raw.trim();
  if (name.length < 3 || name.length > 16) return 'الاسم من 3 إلى 16 حرفاً';
  if (!RegExp(r'^[a-zA-Z0-9_ .\u0621-\u065F\u0670-\u06D3]+$').hasMatch(name)) {
    return 'ممنوع الرموز والإيموجي';
  }
  final tokens = name.split(RegExp(r'[ _.]+')).map(_norm).toList();
  final joined = _norm(name.replaceAll(RegExp(r'[ _.]'), ''));
  final bad = _exact.map(_norm).any((w) => joined == w || tokens.contains(w)) ||
      _inside.map(_norm).any(joined.contains);
  return bad ? 'هذا الاسم ممنوع' : null;
}
String nameKey(String s) => _norm(s.replaceAll(RegExp(r'[ _.]'), ''));
