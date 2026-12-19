import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'referrers.dart';
import 'row_tree.dart';

const double treeLineHeight = 22;
const double _indent = 14;
const int _ownerSteps = 16;
const int _indentLevels = 12;

class SectionTree extends StatefulWidget {
  const SectionTree({
    super.key,
    required this.document,
    required this.root,
    required this.selected,
    required this.onSelect,
  });

  final LwDocument document;
  final RowNode root;
  final RowNode? selected;
  final ValueChanged<RowNode> onSelect;

  @override
  State<SectionTree> createState() => _SectionTreeState();
}

class _SectionTreeState extends State<SectionTree> {
  final _scroll = ScrollController();
  final _expanded = <int>{};
  HeapOutline? _outline;
  List<TreeLine>? _lines;
  int _reveal = 0;

  LwDocument get _doc => widget.document;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(SectionTree old) {
    super.didUpdateWidget(old);
    if (!identical(old.document, widget.document) || old.root != widget.root) {
      _expanded.clear();
      _outline = null;
      _start();
    } else if (old.selected != widget.selected) {
      _revealSelected();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _start() {
    _expanded.add(widget.root.key);
    _lines = null;
    final root = widget.root;
    if (root.table == LwTable.heaps) {
      final heap = root.row;
      heapOutlineOf(_doc, heap).then((o) {
        if (!mounted || widget.root != root) return;
        setState(() => _outline = o);
        _revealSelected();
      });
    }
    _revealSelected();
  }

  List<TreeLine> get _visible =>
      _lines ??= flatten(_doc, widget.root, _expanded);

  void _toggle(TreeNode node) => setState(() {
    if (!_expanded.remove(node.key)) _expanded.add(node.key);
    _lines = null;
  });

  Future<void> _revealSelected() async {
    final target = widget.selected;
    if (target == null) return;
    final ticket = ++_reveal;
    final path = await _pathTo(target);
    if (!mounted || ticket != _reveal || path == null) return;
    setState(() {
      for (final n in path.take(path.length - 1)) {
        _expanded.add(n.key);
      }
      _lines = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(path.last));
  }

  void _scrollTo(TreeNode node) {
    if (!_scroll.hasClients) return;
    final i = _visible.indexWhere((l) => l.node == node);
    if (i < 0) return;
    final top = i * treeLineHeight;
    final view = _scroll.position.viewportDimension;
    if (top >= _scroll.offset &&
        top + treeLineHeight <= _scroll.offset + view) {
      return;
    }
    _scroll.jumpTo(
      (top - view / 3).clamp(0.0, _scroll.position.maxScrollExtent),
    );
  }

  Future<List<TreeNode>?> _pathTo(RowNode target) async {
    final root = widget.root;
    var node = target;
    if (node.table == LwTable.objects && root.table == LwTable.heaps) {
      node = RowNode(LwTable.records, _doc.objects.record(node.row));
    }
    if (node == root) return [root];
    if (node.table == LwTable.records && root.table == LwTable.heaps) {
      final outline = _outline;
      if (outline == null || !outline.holds(node.row)) return null;
      final chain = <TreeNode>[node];
      for (
        var r = outline.parentOf(node.row);
        r >= 0;
        r = outline.parentOf(r)
      ) {
        chain.add(RowNode(LwTable.records, r));
      }
      final run = childrenOf(
        _doc,
        root,
      ).whereType<RunNode>().firstWhere((n) => n.table == LwTable.records);
      return [root, run, ...chain.reversed];
    }
    final chain = <TreeNode>[node];
    var at = node;
    for (var step = 0; step < _ownerSteps && at != root; step++) {
      final refs = (await referrersOf(_doc, at.table)).of(at.row);
      final owner = refs.where((r) {
        final info = lwDescribeTable(r.table);
        return info.layerName == 'stored' &&
            info.fields[r.field].type == LwFieldType.rows;
      }).firstOrNull;
      if (owner == null) return null;
      final run = childrenOf(
        _doc,
        RowNode(owner.table, owner.row),
      ).whereType<RunNode>().firstWhere((n) => n.field == owner.field);
      at = RowNode(owner.table, owner.row);
      chain
        ..add(run)
        ..add(at);
    }
    return at == root ? chain.reversed.toList() : null;
  }

  @override
  Widget build(BuildContext context) {
    final lines = _visible;
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return ListView.builder(
      key: const Key('tree'),
      controller: _scroll,
      itemCount: lines.length,
      itemExtent: treeLineHeight,
      itemBuilder: (context, i) {
        final (:node, :depth) = lines[i];
        final selected = node == widget.selected;
        final open = _expanded.contains(node.key);
        final branch = hasChildren(_doc, node);
        return InkWell(
          key: ValueKey('tree-${node.key}'),
          onTap: () => switch (node) {
            final RowNode r => widget.onSelect(r),
            RunNode() => _toggle(node),
          },
          child: Container(
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: 0.18)
                : null,
            padding: EdgeInsets.only(
              left:
                  4 + (depth < _indentLevels ? depth : _indentLevels) * _indent,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: branch
                      ? InkWell(
                          key: ValueKey('toggle-${node.key}'),
                          onTap: () => _toggle(node),
                          child: Icon(
                            open ? Icons.expand_more : Icons.chevron_right,
                            size: 16,
                            color: secondary,
                          ),
                        )
                      : null,
                ),
                Expanded(
                  child: Text(
                    depth > _indentLevels
                        ? '$depth · ${lineText(_doc, node, _outline)}'
                        : lineText(_doc, node, _outline),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: node is RunNode ? secondary : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
