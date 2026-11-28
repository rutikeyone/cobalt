import 'package:cobalt/src/graph/layered_levels.dart';

/// Returns the nodes [node] must wait for.
@Deprecated('Not meant for applications. Removed in 2.0.')
typedef CobaltDependenciesOf<T> = Iterable<T> Function(T node);

@Deprecated('Not meant for applications. Removed in 2.0.')
List<List<T>> layeredTopologicalSort<T extends Object>(
  Iterable<T> nodes,
  CobaltDependenciesOf<T> dependenciesOf, {
  required String Function(T node) labelOf,
}) => sortIntoLevels(nodes, dependenciesOf, labelOf: labelOf);
