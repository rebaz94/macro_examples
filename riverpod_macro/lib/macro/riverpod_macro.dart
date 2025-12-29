// ignore: depend_on_referenced_packages
import 'package:collection/collection.dart';
import 'package:macro_kit/macro_kit.dart';

class RiverpodMacro extends MacroGenerator {
  const RiverpodMacro({super.capability = riverpodMacroCapability, this.keepAlive = false});

  static RiverpodMacro initialize(MacroConfig config) {
    final key = config.key;
    final props = Map.fromEntries(key.properties.map((e) => MapEntry(e.name, e)));

    return RiverpodMacro(capability: config.capability, keepAlive: props['keepAlive']?.asBoolConstantValue() ?? false);
  }

  final bool keepAlive;

  @override
  GeneratedType get generatedType => GeneratedType.function;

  @override
  String get suffixName => '';

  @override
  Future<void> init(MacroState state) async {
    if (state.targetType != TargetType.function && state.targetType != TargetType.clazz) {
      throw MacroException(
        'RiverpodMacro can only be applied on function or class but applied on: ${state.targetType}',
      );
    }
  }

  @override
  Future<void> onTopLevelFunctionTypeParameter(MacroState state, List<MacroProperty> typeParameters) async {
    state.set('typeParams', typeParameters);
  }

  @override
  Future<void> onTopLevelFunction(MacroState state, MacroMethod function) async {
    state.set('function', function);
  }

  @override
  Future<void> onClassMethods(MacroState state, List<MacroMethod> names) async {
    final method = names.firstWhereOrNull((m) => m.name == 'build');
    if (method != null) {
      state.set('buildMethod', method);
    }
  }

  @override
  Future<void> onGenerate(MacroState state) async {
    if (state.targetType == TargetType.clazz) {
      await _generateClassBasedProvider(state);
    } else {
      await _generateFunctionBasedProvider(state);
    }
  }

  Future<void> _generateClassBasedProvider(MacroState state) async {
    final buildMethod = state.getOrNull<MacroMethod>('buildMethod');
    if (buildMethod == null) {
      throw MacroException('RiverpodMacro on class requires a build method');
    }

    final fnReturn = buildMethod.returns.firstOrNull;
    if (fnReturn == null) {
      throw MacroException('RiverpodMacro build method requires a return type');
    }

    final buff = StringBuffer();
    final dcp = state.imports[r"import dart:core"] ?? '';

    final className = state.targetName;
    final baseClassName = '_\$$className';
    final providerName = '${FieldRename.camelCase.renameOf(className)}Provider';
    final providerClassName = '${className}Provider';
    final familyClassName = '${className}Family';

    // Determine if async and extract return type
    final bool isFuture;
    final MacroProperty returnType;

    if (fnReturn.typeInfo == TypeInfo.future) {
      isFuture = true;
      returnType = fnReturn.typeArguments?.firstOrNull ?? fnReturn;
    } else {
      isFuture = false;
      returnType = fnReturn;
    }

    final returnTypeStr = returnType.getDartType(dcp);
    final isAutoDispose = !keepAlive;

    // Separate ref parameter from other parameters
    final params = buildMethod.params.where((p) => p.name != 'ref').toList();
    final hasParams = params.isNotEmpty;

    // Generate hash
    final configStr = 'RiverpodMacro(keepAlive: $keepAlive, class: $className)';
    final hash = _generateHash(configStr);

    // Determine argument type for family
    final String argumentType;
    final String argumentTypeFormatted;

    if (hasParams) {
      if (params.length == 1) {
        argumentType = params[0].getDartType(dcp);
        argumentTypeFormatted = argumentType;
      } else {
        // Multiple parameters - use record type
        final recordFields = params
            .map((p) {
              final type = p.getDartType(dcp);
              return '$type ${p.name}';
            })
            .join(', ');
        argumentType = '({$recordFields})';
        argumentTypeFormatted = argumentType;
      }
    } else {
      argumentType = 'void';
      argumentTypeFormatted = 'void';
    }

    final exposedType = isFuture ? 'AsyncValue<$returnTypeStr>' : returnTypeStr;
    final createReturnType = isFuture ? '${dcp}FutureOr<$returnTypeStr>' : returnTypeStr;
    final notifierBaseType = isFuture ? '\$AsyncNotifierProvider' : '\$NotifierProvider';

    // Start generation
    buff.writeln('@ProviderFor($className)');
    buff.writeln('final $providerName = ${hasParams ? '$familyClassName._()' : '$providerClassName._()'};\n');

    if (hasParams) {
      // Generate Provider class for family
      buff.writeln('final class $providerClassName');
      buff.writeln('    extends $notifierBaseType<$className, $returnTypeStr> {');
      buff.writeln('  $providerClassName._({');
      buff.writeln('    required $familyClassName super.from,');
      buff.writeln('    required $argumentTypeFormatted super.argument,');
      buff.writeln('  }) : super(');
      buff.writeln('         retry: null,');
      buff.writeln('         name: r\'$providerName\',');
      buff.writeln('         isAutoDispose: $isAutoDispose,');
      buff.writeln('         dependencies: null,');
      buff.writeln('         \$allTransitiveDependencies: null,');
      buff.writeln('       );');

      buff.writeln('  @override');
      buff.writeln('  String debugGetCreateSourceHash() => _\$${FieldRename.camelCase.renameOf(className)}Hash();');

      buff.writeln('  @override');
      buff.writeln('  String toString() {');
      if (params.length == 1) {
        buff.writeln('    return r\'$providerName\'');
        buff.writeln('        \'\'');
        buff.writeln('        \'(\$argument)\';');
      } else {
        buff.writeln('    return r\'$providerName\'');
        buff.writeln('        \'\'');
        buff.writeln('        \'\$argument\';');
      }
      buff.writeln('  }');

      buff.writeln('  @\$internal');
      buff.writeln('  @override');
      buff.writeln('  $className create() => $className();');

      buff.writeln('  @override');
      buff.writeln('  bool operator ==(Object other) {');
      buff.writeln('    return other is $providerClassName && other.argument == argument;');
      buff.writeln('  }');

      buff.writeln('  @override');
      buff.writeln('  int get hashCode {');
      buff.writeln('    return argument.hashCode;');
      buff.writeln('  }');

      buff.writeln('}\n');

      // Generate hash function
      buff.writeln('String _\$${FieldRename.camelCase.renameOf(className)}Hash() => r\'$hash\';\n');

      // Generate Family class
      buff.writeln('final class $familyClassName extends \$Family');
      buff.writeln('    with');
      buff.writeln('        \$ClassFamilyOverride<');
      buff.writeln('          $className,');
      buff.writeln('          $exposedType,');
      buff.writeln('          $returnTypeStr,');
      buff.writeln('          $createReturnType,');
      buff.writeln('          $argumentTypeFormatted');
      buff.writeln('        > {');
      buff.writeln('  $familyClassName._()');
      buff.writeln('    : super(');
      buff.writeln('        retry: null,');
      buff.writeln('        name: r\'$providerName\',');
      buff.writeln('        dependencies: null,');
      buff.writeln('        \$allTransitiveDependencies: null,');
      buff.writeln('        isAutoDispose: $isAutoDispose,');
      buff.writeln('      );');

      // Generate call method
      final callParams = params
          .map((p) {
            final type = p.getDartType(dcp);
            final required = p.modifier.isRequiredNamed || (!p.isNullable && p.constantValue == null)
                ? 'required '
                : '';
            final defaultVal = p.constantValue != null ? ' = ${MacroProperty.toLiteralValue(p)}' : '';
            return '$required$type ${p.name}$defaultVal';
          })
          .join(', ');

      buff.writeln('  $providerClassName call({$callParams}) =>');
      buff.writeln('      $providerClassName._(');

      if (params.length == 1) {
        buff.writeln('        argument: ${params[0].name},');
      } else {
        final recordArgs = params.map((p) => '${p.name}: ${p.name}').join(', ');
        buff.writeln('        argument: ($recordArgs),');
      }

      buff.writeln('        from: this,');
      buff.writeln('      );');

      buff.writeln('  @override');
      buff.writeln('  String toString() => r\'$providerName\';');
      buff.writeln('}\n');
    } else {
      // Generate simple provider class (no family)
      buff.writeln('final class $providerClassName');
      buff.writeln('    extends $notifierBaseType<$className, $returnTypeStr> {');
      buff.writeln('  $providerClassName._()');
      buff.writeln('    : super(');
      buff.writeln('        from: null,');
      buff.writeln('        argument: null,');
      buff.writeln('        retry: null,');
      buff.writeln('        name: r\'$providerName\',');
      buff.writeln('        isAutoDispose: $isAutoDispose,');
      buff.writeln('        dependencies: null,');
      buff.writeln('        \$allTransitiveDependencies: null,');
      buff.writeln('      );');

      buff.writeln('  @override');
      buff.writeln('  String debugGetCreateSourceHash() => _\$${FieldRename.camelCase.renameOf(className)}Hash();');

      buff.writeln('  @\$internal');
      buff.writeln('  @override');
      buff.writeln('  $className create() => $className();');

      buff.writeln('}\n');

      // Generate hash function
      buff.writeln('String _\$${FieldRename.camelCase.renameOf(className)}Hash() => r\'$hash\';\n');
    }

    // Generate base class
    final notifierType = isFuture ? '\$AsyncNotifier<$returnTypeStr>' : '\$Notifier<$returnTypeStr>';

    buff.writeln('abstract class $baseClassName extends $notifierType {');

    if (hasParams) {
      // Generate argument handling
      if (params.length == 1) {
        final param = params[0];
        final paramType = param.getDartType(dcp);
        buff.writeln('  late final _\$args = ref.\$arg as $paramType;');
        buff.writeln('  $paramType get ${param.name} => _\$args;');
      } else {
        // Multiple parameters - use record type
        final recordFields = params
            .map((p) {
              final type = p.getDartType(dcp);
              return '$type ${p.name}';
            })
            .join(', ');
        final recordType = '({$recordFields})';
        buff.writeln('  late final _\$args = ref.\$arg as $recordType;');

        for (final param in params) {
          final paramType = param.getDartType(dcp);
          buff.writeln('  $paramType get ${param.name} => _\$args.${param.name};');
        }
      }
      buff.writeln();
    }

    // Generate build method signature
    final buildParams = params
        .map((p) {
          final type = p.getDartType(dcp);
          final required = p.modifier.isRequiredNamed || (!p.isNullable && p.constantValue == null) ? 'required ' : '';
          final defaultVal = p.constantValue != null ? ' = ${MacroProperty.toLiteralValue(p)}' : '';
          return '$required$type ${p.name}$defaultVal';
        })
        .join(', ');

    final buildParamsStr = buildParams.isNotEmpty ? '{$buildParams}' : '';
    buff.writeln('  $createReturnType build($buildParamsStr);');

    // Generate runBuild method
    buff.writeln('  @\$mustCallSuper');
    buff.writeln('  @override');
    buff.writeln('  void runBuild() {');
    buff.writeln('    final ref =');
    buff.writeln('        this.ref as \$Ref<$exposedType, $returnTypeStr>;');
    buff.writeln('    final element =');
    buff.writeln('        ref.element');
    buff.writeln('            as \$ClassProviderElement<');
    buff.writeln('              AnyNotifier<$exposedType, $returnTypeStr>,');
    buff.writeln('              $exposedType,');
    buff.writeln('              Object?,');
    buff.writeln('              Object?');
    buff.writeln('            >;');

    if (hasParams) {
      if (params.length == 1) {
        buff.writeln('    element.handleCreate(ref, () => build(${params[0].name}: _\$args));');
      } else {
        final buildArgs = params.map((p) => '${p.name}: _\$args.${p.name}').join(', ');
        buff.writeln('    element.handleCreate(ref, () => build($buildArgs));');
      }
    } else {
      buff.writeln('    element.handleCreate(ref, () => build());');
    }

    buff.writeln('  }');
    buff.writeln('}');

    state.reportGenerated(buff.toString(), canBeCombined: false);
  }

  Future<void> _generateFunctionBasedProvider(MacroState state) async {
    final function = state.get<MacroMethod>('function');
    final fnReturn = function.returns.firstOrNull;

    if (fnReturn == null) {
      throw MacroException('RiverpodMacro requires a function with a return type');
    }

    final buff = StringBuffer();
    final dcp = state.imports[r"import dart:core"] ?? '';

    // Parse function details
    final originalName = state.targetName;
    final providerName = '${originalName}Provider';
    final className = '${FieldRename.pascal.renameOf(originalName)}Provider';
    final familyClassName = '${FieldRename.pascal.renameOf(originalName)}Family';

    // Determine if async and extract return type
    final bool isFuture;
    final MacroProperty returnType;

    if (fnReturn.typeInfo == TypeInfo.future) {
      isFuture = true;
      returnType = fnReturn.typeArguments?.firstOrNull ?? fnReturn;
    } else {
      isFuture = false;
      returnType = fnReturn;
    }

    final returnTypeStr = returnType.getDartType(dcp);
    final isAutoDispose = !keepAlive;

    // Separate Ref parameter from other parameters
    final params = function.params.where((p) => p.name != 'ref').toList();
    final hasParams = params.isNotEmpty;

    // Generate hash
    final configStr = 'RiverpodMacro(keepAlive: $keepAlive)';
    final hash = _generateHash(configStr);

    // Start generation
    buff.writeln('@ProviderFor($originalName)');
    buff.writeln('final $providerName = ${hasParams ? '$familyClassName._()' : '$className._()'};\n');

    if (hasParams) {
      // Generate Family Provider
      _generateFamilyProvider(
        buff,
        className,
        familyClassName,
        originalName,
        providerName,
        returnTypeStr,
        isFuture,
        isAutoDispose,
        params,
        hash,
        dcp,
      );
    } else {
      // Generate Simple Provider
      _generateSimpleProvider(
        buff,
        className,
        originalName,
        providerName,
        returnTypeStr,
        isFuture,
        isAutoDispose,
        hash,
        dcp,
      );
    }

    state.reportGenerated(buff.toString(), canBeCombined: false);
  }

  void _generateSimpleProvider(
    StringBuffer buff,
    String className,
    String originalName,
    String providerName,
    String returnTypeStr,
    bool isFuture,
    bool isAutoDispose,
    String hash,
    String dcp,
  ) {
    final exposedType = isFuture ? 'AsyncValue<$returnTypeStr>' : returnTypeStr;
    final createReturnType = isFuture ? '${dcp}FutureOr<$returnTypeStr>' : returnTypeStr;
    final providerMixin = isFuture
        ? '\$FutureModifier<$returnTypeStr>, \$FutureProvider<$returnTypeStr>'
        : '\$Provider<$returnTypeStr>';

    buff.writeln('final class $className');
    buff.writeln('    extends \$FunctionalProvider<$exposedType, $returnTypeStr, $createReturnType>');
    buff.writeln('    with $providerMixin {');
    buff.writeln('  $className._()');
    buff.writeln('    : super(');
    buff.writeln('        from: null,');
    buff.writeln('        argument: null,');
    buff.writeln('        retry: null,');
    buff.writeln('        name: r\'$providerName\',');
    buff.writeln('        isAutoDispose: $isAutoDispose,');
    buff.writeln('        dependencies: null,');
    buff.writeln('        \$allTransitiveDependencies: null,');
    buff.writeln('      );');

    buff.writeln('  @override');
    buff.writeln('  String debugGetCreateSourceHash() => _\$${originalName}Hash();');

    buff.writeln('  @\$internal');
    buff.writeln('  @override');
    final elementType = isFuture ? '\$FutureProviderElement<$returnTypeStr>' : '\$ProviderElement<$returnTypeStr>';
    buff.writeln('  $elementType \$createElement(\$ProviderPointer pointer) =>');
    buff.writeln('      ${isFuture ? '\$FutureProviderElement' : '\$ProviderElement'}(pointer);');

    buff.writeln('  @override');
    buff.writeln('  $createReturnType create(Ref ref) {');
    buff.writeln('    return $originalName(ref);');
    buff.writeln('  }');

    if (!isFuture) {
      buff.writeln('  /// {@macro riverpod.override_with_value}');
      buff.writeln('  Override overrideWithValue($returnTypeStr value) {');
      buff.writeln('    return \$ProviderOverride(');
      buff.writeln('      origin: this,');
      buff.writeln('      providerOverride: \$SyncValueProvider<$returnTypeStr>(value),');
      buff.writeln('    );');
      buff.writeln('  }');
    }

    buff.writeln('}\n');
    buff.writeln('String _\$${originalName}Hash() => r\'$hash\';');
  }

  void _generateFamilyProvider(
    StringBuffer buff,
    String className,
    String familyClassName,
    String originalName,
    String providerName,
    String returnTypeStr,
    bool isFuture,
    bool isAutoDispose,
    List<MacroProperty> params,
    String hash,
    String dcp,
  ) {
    // Determine argument type
    final String argumentType;
    final String argumentTypeFormatted;

    if (params.length == 1) {
      argumentType = params[0].getDartType(dcp);
      argumentTypeFormatted = argumentType;
    } else {
      // Multiple parameters - use record type
      final recordFields = params
          .map((p) {
            final type = p.getDartType(dcp);
            return '$type ${p.name}';
          })
          .join(', ');
      argumentType = '({$recordFields})';
      argumentTypeFormatted = argumentType;
    }

    final exposedType = isFuture ? 'AsyncValue<$returnTypeStr>' : returnTypeStr;
    final createReturnType = isFuture ? '${dcp}FutureOr<$returnTypeStr>' : returnTypeStr;
    final providerMixin = isFuture
        ? '\$FutureModifier<$returnTypeStr>, \$FutureProvider<$returnTypeStr>'
        : '\$Provider<$returnTypeStr>';

    // Generate Provider class
    buff.writeln('final class $className');
    buff.writeln('    extends');
    buff.writeln('        \$FunctionalProvider<');
    buff.writeln('          $exposedType,');
    buff.writeln('          $returnTypeStr,');
    buff.writeln('          $createReturnType');
    buff.writeln('        >');
    buff.writeln('    with $providerMixin {');
    buff.writeln('  $className._({');
    buff.writeln('    required $familyClassName super.from,');
    buff.writeln('    required $argumentTypeFormatted super.argument,');
    buff.writeln('  }) : super(');
    buff.writeln('         retry: null,');
    buff.writeln('         name: r\'$providerName\',');
    buff.writeln('         isAutoDispose: $isAutoDispose,');
    buff.writeln('         dependencies: null,');
    buff.writeln('         \$allTransitiveDependencies: null,');
    buff.writeln('       );');

    buff.writeln('  @override');
    buff.writeln('  String debugGetCreateSourceHash() => _\$${originalName}Hash();');

    buff.writeln('  @override');
    buff.writeln('  String toString() {');
    if (params.length == 1) {
      buff.writeln('    return r\'$providerName\'');
      buff.writeln('        \'\'');
      buff.writeln('        \'(\$argument)\';');
    } else {
      buff.writeln('    return r\'$providerName\'');
      buff.writeln('        \'\'');
      buff.writeln('        \'\$argument\';');
    }
    buff.writeln('  }');

    buff.writeln('  @\$internal');
    buff.writeln('  @override');
    final elementType = isFuture ? '\$FutureProviderElement<$returnTypeStr>' : '\$ProviderElement<$returnTypeStr>';
    buff.writeln('  $elementType \$createElement(');
    buff.writeln('    \$ProviderPointer pointer,');
    buff.writeln('  ) => ${isFuture ? '\$FutureProviderElement' : '\$ProviderElement'}(pointer);');

    buff.writeln('  @override');
    buff.writeln('  $createReturnType create(Ref ref) {');
    buff.writeln('    final argument = this.argument as $argumentTypeFormatted;');

    // Build function call
    final argsStr = params
        .map((p) {
          if (params.length == 1) {
            return '${p.name}: argument';
          } else {
            return '${p.name}: argument.${p.name}';
          }
        })
        .join(', ');

    buff.writeln('    return $originalName(ref, $argsStr);');
    buff.writeln('  }');

    buff.writeln('  @override');
    buff.writeln('  bool operator ==(Object other) {');
    buff.writeln('    return other is $className && other.argument == argument;');
    buff.writeln('  }');

    buff.writeln('  @override');
    buff.writeln('  int get hashCode {');
    buff.writeln('    return argument.hashCode;');
    buff.writeln('  }');

    buff.writeln('}\n');

    // Generate hash function
    buff.writeln('String _\$${originalName}Hash() => r\'$hash\';');

    // Generate Family class
    buff.writeln('final class $familyClassName extends \$Family');
    buff.writeln('    with');
    buff.writeln('        \$FunctionalFamilyOverride<');
    buff.writeln('          $createReturnType,');
    buff.writeln('          $argumentTypeFormatted');
    buff.writeln('        > {');
    buff.writeln('  $familyClassName._()');
    buff.writeln('    : super(');
    buff.writeln('        retry: null,');
    buff.writeln('        name: r\'$providerName\',');
    buff.writeln('        dependencies: null,');
    buff.writeln('        \$allTransitiveDependencies: null,');
    buff.writeln('        isAutoDispose: $isAutoDispose,');
    buff.writeln('      );');

    // Generate call method
    final callParams = params
        .map((p) {
          final type = p.getDartType(dcp);
          final required = p.modifier.isRequiredNamed || (!p.isNullable && p.constantValue == null) ? 'required ' : '';
          final defaultVal = p.constantValue != null ? ' = ${MacroProperty.toLiteralValue(p)}' : '';
          return '$required$type ${p.name}$defaultVal';
        })
        .join(', ');

    buff.writeln('  $className call({$callParams}) =>');
    buff.writeln('      $className._(');

    if (params.length == 1) {
      buff.writeln('        argument: ${params[0].name},');
    } else {
      final recordArgs = params.map((p) => '${p.name}: ${p.name}').join(', ');
      buff.writeln('        argument: ($recordArgs),');
    }

    buff.writeln('        from: this,');
    buff.writeln('      );');

    buff.writeln('  @override');
    buff.writeln('  String toString() => r\'$providerName\';');
    buff.writeln('}');
  }

  String _generateHash(String input) {
    // Simple hash implementation using XX32
    int hash = 0;
    for (int i = 0; i < input.length; i++) {
      hash = ((hash << 5) - hash) + input.codeUnitAt(i);
      hash = hash & hash; // Convert to 32bit integer
    }
    return hash.abs().toRadixString(16).padLeft(40, '0').substring(0, 40);
  }
}

/// Shorthand annotation for [RiverpodMacro]
const riverpodMacro = Macro(RiverpodMacro(capability: riverpodMacroCapability));

const riverpodMacroCapability = MacroCapability(
  classMethods: true,
  topLevelFunctions: true,
  filterClassInstanceMethod: true,
  filterMethods: 'build',
);
