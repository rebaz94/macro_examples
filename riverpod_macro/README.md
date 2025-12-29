# Riverpod Macro

POC implementation of [Riverpod](https://pub.dev/packages/riverpod) code generation
using [macro_kit](https://pub.dev/packages/macro_kit).

## Usage

### Function Providers

```dart
@riverpodMacro
Future<List<Package>> fetchPackages(Ref ref, {required int page}) async {
  // implementation
}

// Use: ref.watch(fetchPackagesProvider(page: 1))
```

### Class Notifiers

```dart
@riverpodMacro
class PackageMetrics extends _$PackageMetrics {
  @override
  Future<PackageMetricsScore> build({required String packageName}) async {
    return await ref.watch(pubRepositoryProvider).getMetrics(packageName);
  }
}

// Use: ref.watch(packageMetricsProvider(packageName: 'http'))
```

## Features

- Function-based providers
- Class-based notifiers with `build()` method
- Automatic family generation for parameters
- Support for sync and async providers
- `keepAlive` option