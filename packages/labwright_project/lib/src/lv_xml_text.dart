final _entity = RegExp('&(lt|gt|amp|quot|apos|#[0-9]+|#x[0-9a-fA-F]+);');

const _named = {'lt': '<', 'gt': '>', 'amp': '&', 'quot': '"', 'apos': "'"};

String lvXmlUnescape(String text) => !text.contains('&')
    ? text
    : text.replaceAllMapped(_entity, (match) {
        final name = match[1]!;
        if (_named[name] case final named?) return named;
        return String.fromCharCode(
          name.startsWith('#x') ? int.parse(name.substring(2), radix: 16) : int.parse(name.substring(1)),
        );
      });

String lvXmlEscape(String text, {bool attribute = false}) {
  final escaped = text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  return attribute ? escaped.replaceAll('"', '&quot;') : escaped;
}
