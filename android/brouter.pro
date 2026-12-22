# The upstream car profile names this package-private model by string.
# Preserve the caller too so reflection can still access its constructor.
-keep class btools.router.KinematicModel { <init>(); }
-keep class btools.router.RoutingContext { *; }
