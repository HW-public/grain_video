import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 显式以 [MaterialPage] 包装页面的 [GoRoute]。
///
/// go_router 17.x 通过 `findAncestorWidgetOfExactType<MaterialApp>` 探测应用类型，
/// 但只识别 Flutter SDK 内的 `MaterialApp`，识别不到 `package:material_ui` 的同名组件，
/// 会把路由静默回退为无转场的 `NoTransitionPage`，导致 `PageTransitionsTheme` 与
/// 预测性返回转场均不挂载。使用本类后不再依赖该探测。
class MaterialGoRoute extends GoRoute {
  MaterialGoRoute({
    required super.path,
    super.name,
    required Widget Function(BuildContext context, GoRouterState state) builder,
    super.parentNavigatorKey,
    super.redirect,
    super.onExit,
    super.caseSensitive = true,
    super.routes = const <RouteBase>[],
  }) : super(
         pageBuilder: (context, state) => MaterialPage<void>(
           key: state.pageKey,
           name: state.name,
           arguments: state.extra,
           restorationId: state.pageKey.value,
           child: builder(context, state),
         ),
       );
}
