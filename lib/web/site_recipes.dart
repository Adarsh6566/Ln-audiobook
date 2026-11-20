/// Per-site memory of where the story lives. After the AI has picked the
/// story once on a site, later chapters from the same site are extracted
/// from the same container with no AI call at all.
library;

import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';

import 'page_blocks.dart';

class SiteRecipe {
  final String host;

  /// CSS selector of the element that wraps the story text.
  final String container;

  /// Normalised texts of blocks inside the container that are not story
  /// (credits, "support me" lines, inline nav). Skipped wherever they appear.
  final Set<String> dropTexts;

  const SiteRecipe(this.host, this.container, this.dropTexts);

  Map<String, Object> toJson() =>
      {'host': host, 'container': container, 'dropTexts': dropTexts.toList()};

  factory SiteRecipe.fromJson(Map json) => SiteRecipe(
        json['host'] as String,
        json['container'] as String,
        {...(json['dropTexts'] as List).cast<String>()},
      );

  /// Learns a recipe from the blocks the AI chose. Returns null when no
  /// selector picks out the story container unambiguously.
  static SiteRecipe? learn(PageBlocks page, List<(int, int)> ranges) {
    final chosen = <int>{
      for (final (start, end) in ranges)
        for (var i = start; i <= end; i++) i,
    };
    final first = page.blocks[chosen.reduce((a, b) => a < b ? a : b)];
    final last = page.blocks[chosen.reduce((a, b) => a > b ? a : b)];
    Element? container = first.owner;
    while (container != null && !isWithin(last.owner, container)) {
      container = container.parent;
    }
    if (container == null || container.localName == 'body') return null;

    final selector = selectorFor(container);
    if (selector == null) return null;
    final drop = <String>{
      for (final b in page.blocksWithin(container))
        if (!chosen.contains(b.index)) normalizeForMatch(b.text),
    }..removeWhere((t) => t.isEmpty || t.length > 200);
    return SiteRecipe(page.url.host, selector, drop.take(60).toSet());
  }

  /// Story blocks on [page] according to this recipe, or null if the page
  /// doesn't have the expected shape (site redesign, different page type).
  List<Block>? apply(PageBlocks page) {
    final matches = page.document.querySelectorAll(container);
    if (matches.length != 1) return null;
    final blocks = page
        .blocksWithin(matches.single)
        .where((b) => !dropTexts.contains(normalizeForMatch(b.text)))
        .toList();
    // Inline navigation at the edges that wasn't seen when learning.
    while (blocks.isNotEmpty && blocks.first.linkDensity > 0.5) {
      blocks.removeAt(0);
    }
    while (blocks.isNotEmpty && blocks.last.linkDensity > 0.5) {
      blocks.removeLast();
    }
    final chars = blocks.fold(0, (n, b) => n + b.text.length);
    return chars < 500 ? null : blocks;
  }
}

/// Lowercased, digits folded, so "Chapter 12 translated by X" matches the
/// same line on chapter 13.
String normalizeForMatch(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'\d+'), '#')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _plainName = RegExp(r'^[A-Za-z_][\w-]*$');

/// A selector that matches exactly [target] in its document, built from ids
/// and class names (skipping utility classes with odd characters).
String? selectorFor(Element target) {
  final document = _root(target);
  final parts = <String>[];
  for (Element? e = target; e != null && e.localName != 'body'; e = e.parent) {
    final id = e.id;
    if (id.isNotEmpty && _plainName.hasMatch(id) && !RegExp(r'\d{4,}').hasMatch(id)) {
      parts.insert(0, '#$id');
      break;
    }
    final classes = e.classes.where(_plainName.hasMatch).take(3);
    parts.insert(0, [e.localName, ...classes].join('.'));
    final selector = parts.join(' > ');
    final found = document.querySelectorAll(selector);
    if (found.length == 1 && identical(found.single, target)) return selector;
  }
  final selector = parts.join(' > ');
  final found = document.querySelectorAll(selector);
  return found.length == 1 && identical(found.single, target) ? selector : null;
}

Element _root(Element e) {
  var cur = e;
  while (cur.parent != null) {
    cur = cur.parent!;
  }
  return cur;
}

class RecipeStore {
  final File file;
  final Map<String, SiteRecipe> _byHost;

  RecipeStore._(this.file, this._byHost);

  static Future<RecipeStore> open(File file) async {
    final byHost = <String, SiteRecipe>{};
    if (await file.exists()) {
      try {
        for (final r in jsonDecode(await file.readAsString()) as List) {
          final recipe = SiteRecipe.fromJson(r as Map);
          byHost[recipe.host] = recipe;
        }
      } on FormatException {
        // A corrupt file only costs relearning; never block reading.
      } on TypeError {
        // Right shape, wrong types (corrupt or newer file): same deal.
      }
    }
    return RecipeStore._(file, byHost);
  }

  SiteRecipe? forHost(String host) => _byHost[host];

  Future<void> save(SiteRecipe recipe) async {
    _byHost[recipe.host] = recipe;
    await _write();
  }

  Future<void> clear() async {
    _byHost.clear();
    await _write();
  }

  Future<void> _write() async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
        jsonEncode([for (final r in _byHost.values) r.toJson()]));
    await tmp.rename(file.path); // atomic: crashes leave the old file
  }
}
