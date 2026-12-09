import 'dart:math' as math;

import 'relationship_graph_models.dart';

/// 相関図ノードの自動配置（力学モデル・同心円配置）を計算する純粋 Dart エンジンです。
class GraphLayoutEngine {
  GraphLayoutEngine._();

  static const double _minNodeSeparation = 110.0;
  static const int _forceIterations = 100;
  static const int _overlapPasses = 32;

  /// Fruchterman-Reingold 力学モデルと重なり解消を用いて決定的にノードを配置します。
  ///
  /// `existing` 内で `pinned == true` のノードは座標を変更せず固定します。
  static Map<String, GraphNodePosition> computeForceDirected({
    required List<String> nodeIds,
    required List<({String source, String target})> edges,
    Map<String, GraphNodePosition> existing = const {},
    double width = 800,
    double height = 600,
  }) {
    final sortedIds = nodeIds.toSet().toList()..sort();
    final n = sortedIds.length;
    if (n == 0) return const {};

    final safeWidth = width.isFinite && width >= 200 ? width : 800.0;
    final safeHeight = height.isFinite && height >= 200 ? height : 600.0;

    if (n == 1) {
      final id = sortedIds.first;
      final prior = existing[id];
      if (prior != null && prior.pinned) {
        return {id: prior};
      }
      return {id: const GraphNodePosition(x: 0.0, y: 0.0, pinned: false)};
    }

    final indexById = <String, int>{
      for (var i = 0; i < n; i++) sortedIds[i]: i,
    };
    final isPinned = <bool>[
      for (final id in sortedIds) existing[id]?.pinned == true,
    ];

    // 重複エッジと自己ループを除き、決定的な順序で無向エッジを構築します。
    final pairSet = <(int, int)>{};
    for (final edge in edges) {
      final a = indexById[edge.source];
      final b = indexById[edge.target];
      if (a == null || b == null || a == b) continue;
      pairSet.add(a < b ? (a, b) : (b, a));
    }
    final sortedPairs = pairSet.toList()
      ..sort((a, b) {
        final cmp = a.$1.compareTo(b.$1);
        return cmp != 0 ? cmp : a.$2.compareTo(b.$2);
      });

    // 固定ノードの重心を計算し、未固定ノードを周囲に決定的配置します。
    var anchorX = 0.0;
    var anchorY = 0.0;
    var pinnedCount = 0;
    for (var i = 0; i < n; i++) {
      if (isPinned[i]) {
        final pos = existing[sortedIds[i]]!;
        anchorX += pos.x.isFinite ? pos.x : 0.0;
        anchorY += pos.y.isFinite ? pos.y : 0.0;
        pinnedCount++;
      }
    }
    if (pinnedCount > 0) {
      anchorX /= pinnedCount;
      anchorY /= pinnedCount;
    }

    final px = List<double>.filled(n, 0.0);
    final py = List<double>.filled(n, 0.0);
    final initialRadius = math.min(safeWidth, safeHeight) * 0.34;
    final unpinnedIndices = <int>[
      for (var i = 0; i < n; i++)
        if (!isPinned[i]) i,
    ];

    for (var i = 0; i < n; i++) {
      if (isPinned[i]) {
        final pos = existing[sortedIds[i]]!;
        px[i] = pos.x.isFinite ? pos.x : 0.0;
        py[i] = pos.y.isFinite ? pos.y : 0.0;
      }
    }
    for (var k = 0; k < unpinnedIndices.length; k++) {
      final idx = unpinnedIndices[k];
      final angle = -math.pi / 2 + (2 * math.pi * k) / unpinnedIndices.length;
      px[idx] = anchorX + initialRadius * math.cos(angle);
      py[idx] = anchorY + initialRadius * math.sin(angle);
    }

    if (unpinnedIndices.isNotEmpty) {
      final idealDistance = math
          .sqrt((safeWidth * safeHeight) / n)
          .clamp(95.0, 220.0)
          .toDouble();
      final maxHalfW = safeWidth * 0.65;
      final maxHalfH = safeHeight * 0.65;
      final maxTemp = math.max(safeWidth, safeHeight) * 0.14;

      for (var iter = 0; iter < _forceIterations; iter++) {
        final dispX = List<double>.filled(n, 0.0);
        final dispY = List<double>.filled(n, 0.0);

        // 全ノード対に斥力を加えます。
        for (var i = 0; i < n; i++) {
          for (var j = i + 1; j < n; j++) {
            if (isPinned[i] && isPinned[j]) continue;
            final dx = px[i] - px[j];
            final dy = py[i] - py[j];
            final rawDist = math.sqrt(dx * dx + dy * dy);
            final double ux;
            final double uy;
            final double dist;
            if (rawDist < 1e-3) {
              final fallbackAngle = (i + j + 1) * 0.61803398875;
              ux = math.cos(fallbackAngle);
              uy = math.sin(fallbackAngle);
              dist = 1e-3;
            } else {
              ux = dx / rawDist;
              uy = dy / rawDist;
              dist = rawDist;
            }
            final force = (idealDistance * idealDistance) / dist;
            if (!isPinned[i]) {
              dispX[i] += ux * force;
              dispY[i] += uy * force;
            }
            if (!isPinned[j]) {
              dispX[j] -= ux * force;
              dispY[j] -= uy * force;
            }
          }
        }

        // エッジで接続されたノード対に引力を加えます。
        for (final pair in sortedPairs) {
          final u = pair.$1;
          final v = pair.$2;
          if (isPinned[u] && isPinned[v]) continue;
          final dx = px[u] - px[v];
          final dy = py[u] - py[v];
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist < 1e-3) continue;
          final force = (dist * dist) / idealDistance;
          final ux = dx / dist;
          final uy = dy / dist;
          if (!isPinned[u]) {
            dispX[u] -= ux * force;
            dispY[u] -= uy * force;
          }
          if (!isPinned[v]) {
            dispX[v] += ux * force;
            dispY[v] += uy * force;
          }
        }

        // 孤立ノードが遠方へ拡散しすぎないよう中心方向へ弱い引力を加えます。
        for (final idx in unpinnedIndices) {
          dispX[idx] += (anchorX - px[idx]) * 0.08;
          dispY[idx] += (anchorY - py[idx]) * 0.08;
        }

        final temp = maxTemp * (1.0 - iter / _forceIterations);
        for (final idx in unpinnedIndices) {
          final dispLen = math.sqrt(
            dispX[idx] * dispX[idx] + dispY[idx] * dispY[idx],
          );
          if (dispLen < 1e-6) continue;
          final step = math.min(dispLen, temp);
          px[idx] = (px[idx] + (dispX[idx] / dispLen) * step)
              .clamp(anchorX - maxHalfW, anchorX + maxHalfW)
              .toDouble();
          py[idx] = (py[idx] + (dispY[idx] / dispLen) * step)
              .clamp(anchorY - maxHalfH, anchorY + maxHalfH)
              .toDouble();
        }
      }

      // 固定ノードがいない場合は全体重心を (0, 0) へ寄せ、画面中央に見やすく収めます。
      if (pinnedCount == 0) {
        var sumX = 0.0;
        var sumY = 0.0;
        for (var i = 0; i < n; i++) {
          sumX += px[i];
          sumY += py[i];
        }
        final meanX = sumX / n;
        final meanY = sumY / n;
        for (var i = 0; i < n; i++) {
          px[i] -= meanX;
          py[i] -= meanY;
        }
      }

      _resolveOverlaps(px: px, py: py, isPinned: isPinned);
    }

    return {
      for (var i = 0; i < n; i++)
        sortedIds[i]: isPinned[i]
            ? existing[sortedIds[i]]!
            : GraphNodePosition(
                x: GraphNodePosition.roundCoordinate(px[i]),
                y: GraphNodePosition.roundCoordinate(py[i]),
                pinned: false,
              ),
    };
  }

  /// 中心ノードを `(0, 0)` に配置し、BFS ホップ数ごとに同心円上へノードを配置します。
  ///
  /// `existing` 内で `pinned == true` のノードは座標を変更せず固定します。
  static Map<String, GraphNodePosition> computeRadial({
    required List<String> nodeIds,
    required List<({String source, String target})> edges,
    String? centerNodeId,
    Map<String, GraphNodePosition> existing = const {},
    double radiusStep = 170,
  }) {
    final sortedIds = nodeIds.toSet().toList()..sort();
    final n = sortedIds.length;
    if (n == 0) return const {};

    final safeRadiusStep = radiusStep.isFinite && radiusStep >= 60
        ? radiusStep
        : 170.0;

    final idSet = sortedIds.toSet();
    final adjacency = <String, Set<String>>{
      for (final id in sortedIds) id: <String>{},
    };
    for (final edge in edges) {
      if (edge.source == edge.target) continue;
      if (!idSet.contains(edge.source) || !idSet.contains(edge.target)) {
        continue;
      }
      adjacency[edge.source]!.add(edge.target);
      adjacency[edge.target]!.add(edge.source);
    }

    final sortedNeighbors = <String, List<String>>{
      for (final id in sortedIds) id: adjacency[id]!.toList()..sort(),
    };

    final String center;
    if (centerNodeId != null && idSet.contains(centerNodeId)) {
      center = centerNodeId;
    } else {
      center = sortedIds.reduce((best, candidate) {
        final bestDeg = sortedNeighbors[best]!.length;
        final candDeg = sortedNeighbors[candidate]!.length;
        if (candDeg != bestDeg) return candDeg > bestDeg ? candidate : best;
        return candidate.compareTo(best) < 0 ? candidate : best;
      });
    }

    // BFS で中心からのホップ数を求めます。
    final depthById = <String, int>{center: 0};
    final parentById = <String, String>{};
    final queue = <String>[center];
    var head = 0;
    var maxReachableDepth = 0;

    while (head < queue.length) {
      final current = queue[head++];
      final nextDepth = depthById[current]! + 1;
      for (final neighbor in sortedNeighbors[current]!) {
        if (!depthById.containsKey(neighbor)) {
          depthById[neighbor] = nextDepth;
          parentById[neighbor] = current;
          if (nextDepth > maxReachableDepth) {
            maxReachableDepth = nextDepth;
          }
          queue.add(neighbor);
        }
      }
    }

    // 到達不能な孤立ノードは最外周リングへまとめます。
    final disconnectedDepth = maxReachableDepth + 1;
    for (final id in sortedIds) {
      depthById.putIfAbsent(id, () => disconnectedDepth);
    }

    final rings = <int, List<String>>{};
    for (final id in sortedIds) {
      rings.putIfAbsent(depthById[id]!, () => []).add(id);
    }

    final indexById = <String, int>{
      for (var i = 0; i < n; i++) sortedIds[i]: i,
    };
    final isPinned = <bool>[
      for (final id in sortedIds) existing[id]?.pinned == true,
    ];
    final px = List<double>.filled(n, 0.0);
    final py = List<double>.filled(n, 0.0);
    final angleById = <String, double>{center: -math.pi / 2};

    for (var i = 0; i < n; i++) {
      if (isPinned[i]) {
        final pos = existing[sortedIds[i]]!;
        px[i] = pos.x.isFinite ? pos.x : 0.0;
        py[i] = pos.y.isFinite ? pos.y : 0.0;
      }
    }

    // 中心ノードの配置（未固定なら必ず (0, 0)）。
    final centerIdx = indexById[center]!;
    if (!isPinned[centerIdx]) {
      px[centerIdx] = 0.0;
      py[centerIdx] = 0.0;
    }

    final sortedDepths = rings.keys.where((d) => d > 0).toList()..sort();
    for (final depth in sortedDepths) {
      final ringNodes = rings[depth]!;
      ringNodes.sort((a, b) {
        final pa = parentById[a];
        final pb = parentById[b];
        final angleA = pa != null ? (angleById[pa] ?? 0.0) : 0.0;
        final angleB = pb != null ? (angleById[pb] ?? 0.0) : 0.0;
        final cmp = angleA.compareTo(angleB);
        return cmp != 0 ? cmp : a.compareTo(b);
      });

      final unpinnedOnRing = <String>[
        for (final id in ringNodes)
          if (!isPinned[indexById[id]!]) id,
      ];
      if (unpinnedOnRing.isEmpty) continue;

      final minCircumference = unpinnedOnRing.length * _minNodeSeparation;
      final radius = math.max(
        depth * safeRadiusStep,
        minCircumference / (2 * math.pi),
      );
      for (var k = 0; k < unpinnedOnRing.length; k++) {
        final id = unpinnedOnRing[k];
        final idx = indexById[id]!;
        final angle = -math.pi / 2 + (2 * math.pi * k) / unpinnedOnRing.length;
        angleById[id] = angle;
        px[idx] = radius * math.cos(angle);
        py[idx] = radius * math.sin(angle);
      }
    }

    if (isPinned.any((pinned) => pinned)) {
      _resolveOverlaps(px: px, py: py, isPinned: isPinned);
    }

    return {
      for (var i = 0; i < n; i++)
        sortedIds[i]: isPinned[i]
            ? existing[sortedIds[i]]!
            : GraphNodePosition(
                x: GraphNodePosition.roundCoordinate(px[i]),
                y: GraphNodePosition.roundCoordinate(py[i]),
                pinned: false,
              ),
    };
  }

  static void _resolveOverlaps({
    required List<double> px,
    required List<double> py,
    required List<bool> isPinned,
  }) {
    final n = px.length;
    for (var pass = 0; pass < _overlapPasses; pass++) {
      var moved = false;
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          if (isPinned[i] && isPinned[j]) continue;
          final dx = px[i] - px[j];
          final dy = py[i] - py[j];
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist >= _minNodeSeparation) continue;
          moved = true;

          final double ux;
          final double uy;
          if (dist < 1e-3) {
            final angle = (i + j + 1) * 0.61803398875;
            ux = math.cos(angle);
            uy = math.sin(angle);
          } else {
            ux = dx / dist;
            uy = dy / dist;
          }

          final gap = _minNodeSeparation - dist;
          if (isPinned[i]) {
            px[j] -= ux * gap * 0.9;
            py[j] -= uy * gap * 0.9;
          } else if (isPinned[j]) {
            px[i] += ux * gap * 0.9;
            py[i] += uy * gap * 0.9;
          } else {
            px[i] += ux * gap * 0.55;
            py[i] += uy * gap * 0.55;
            px[j] -= ux * gap * 0.55;
            py[j] -= uy * gap * 0.55;
          }
        }
      }
      if (!moved) break;
    }
  }
}
