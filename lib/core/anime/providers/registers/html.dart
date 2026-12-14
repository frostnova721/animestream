import 'package:eira_dart/eira_dart.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// Synchronous DOM operations for one provider runtime. Declare the spells a
/// provider uses, for example:
///
/// ```eira
/// ethereal spell htmlParse(markup: Text):: Num;
/// ethereal spell htmlQuery(root: Num, selector: Text):: Maybe<Num>;
/// ethereal spell htmlQueryAll(root: Num, selector: Text):: Deck<Num>;
/// ethereal spell htmlText(node: Num):: Text;
/// ethereal spell htmlAttributes(node: Num):: Vault<Text, Text>;
/// ethereal spell htmlRelease(document: Num):: Empty;
/// ```
/// Call htmlRelease on the document after extracting provider data. It also
/// releases its element handles. Other parsed documents remain usable.
class HtmlRegisters {
  static void register(EiraRuntime runtime) {
    final dom = _ProviderDom();
    void registerSpell(String name, Object? Function(List<Object?>) handler) {
      runtime.registerSync('provins.html.$name', handler);
      runtime.registerSync(name, handler);
    }

    registerSpell('htmlParse', (args) => dom.parse(args.single as String));
    registerSpell('htmlRelease', (args) {
      dom.release(args.single);
      return null;
    });

    registerSpell('htmlQuery', (args) {
      final root = dom.lookup(args[0]);
      final selector = args[1] as String;
      final node = switch (root.node) {
        Document doc => doc.querySelector(selector),
        Element el => el.querySelector(selector),
        _ => throw StateError('Expected a document or element'),
      };
      return dom.handle(root.document, node);
    });
    registerSpell('htmlQueryAll', (args) {
      final root = dom.lookup(args[0]);
      final selector = args[1] as String;
      final nodes = switch (root.node) {
        Document doc => doc.querySelectorAll(selector),
        Element el => el.querySelectorAll(selector),
        _ => throw StateError('Expected a document or element'),
      };
      return [for (final el in nodes) dom.handle(root.document, el)];
    });

    void relative(String name, Node? Function(Node) select) {
      registerSpell(name, (args) {
        final root = dom.lookup(args.single);
        return dom.handle(root.document, select(root.node));
      });
    }

    relative('htmlBody', (node) => (node as Document).body);
    relative('htmlHead', (node) => (node as Document).head);
    relative(
      'htmlDocumentElement',
      (node) => (node as Document).documentElement,
    );
    relative('htmlParent', (node) => node.parentNode);
    relative(
      'htmlPreviousSibling',
      (node) => (node as Element).previousElementSibling,
    );
    relative('htmlNextSibling', (node) => (node as Element).nextElementSibling);
    registerSpell('htmlChildren', (args) {
      final root = dom.lookup(args.single);
      return [
        for (final child in root.node.children)
          dom.handle(root.document, child),
      ];
    });

    Node nodeOf(List<Object?> args) => dom.lookup(args.single).node;
    registerSpell('htmlText', (args) {
      final node = nodeOf(args);
      return node is Document
          ? node.documentElement?.text ?? ''
          : node.text ?? '';
    });
    registerSpell(
      'htmlOuterHtml',
      (args) => switch (nodeOf(args)) {
        Document doc => doc.outerHtml,
        Element el => el.outerHtml,
        _ => throw StateError('Expected a document or element'),
      },
    );
    registerSpell(
      'htmlInnerHtml',
      (args) => (nodeOf(args) as Element).innerHtml,
    );
    registerSpell(
      'htmlLocalName',
      (args) => (nodeOf(args) as Element).localName,
    );
    registerSpell(
      'htmlClassName',
      (args) => (nodeOf(args) as Element).className,
    );
    registerSpell(
      'htmlNamespaceUri',
      (args) => (nodeOf(args) as Element).namespaceUri,
    );
    registerSpell(
      'htmlAttributes',
      (args) => {
        for (final entry in nodeOf(args).attributes.entries)
          entry.key.toString(): entry.value,
      },
    );
  }
}

typedef _NodeRef = ({Document document, Node node});

class _ProviderDom {
  final _nodes = <int, _NodeRef>{};
  final _handles = <Document, Map<Node, int>>{};
  int _next = 1;

  int parse(String markup) {
    final document = html.parse(markup);
    _handles[document] = Map.identity();
    return handle(document, document)!;
  }

  _NodeRef lookup(Object? id) =>
      _nodes[id] ?? (throw ArgumentError('Unknown HTML node handle: $id'));

  int? handle(Document document, Node? node) {
    if (node == null) return null;
    return _handles[document]!.putIfAbsent(node, () {
      final id = _next++;
      _nodes[id] = (document: document, node: node);
      return id;
    });
  }

  void release(Object? id) {
    final ref = lookup(id);
    if (ref.node != ref.document)
      throw ArgumentError('htmlRelease expects a document handle');
    for (final handle in _handles.remove(ref.document)!.values) {
      _nodes.remove(handle);
    }
  }
}
