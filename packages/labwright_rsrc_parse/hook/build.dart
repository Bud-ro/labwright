import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

const _library = 'labwright_rsrc';
const _buildStep = 'lib';
const _implementationDefine = 'implementation';
const _zigDefine = 'zig';
const _defaultZig = 'zig';
const _optimizeDefine = 'optimize';
const _defaultOptimize = 'ReleaseFast';
const _optimizeModes = {'Debug', 'ReleaseSafe', 'ReleaseFast', 'ReleaseSmall'};
const _codecDefine = 'codec';
const _codecs = {'zlib', 'libdeflate', 'zig'};
const _baselineCpu = '-Dcpu=baseline';

final _zigArchitectures = {
  Architecture.arm: 'arm',
  Architecture.arm64: 'aarch64',
  Architecture.ia32: 'x86',
  Architecture.riscv32: 'riscv32',
  Architecture.riscv64: 'riscv64',
  Architecture.x64: 'x86_64',
};

String _zigTarget(OS os, Architecture architecture) {
  final cpu = _zigArchitectures[architecture];
  final system = switch (os) {
    OS.linux => architecture == Architecture.arm ? 'linux-gnueabihf' : 'linux-gnu',
    OS.macOS => 'macos',
    OS.windows => 'windows-gnu',
    OS.android => architecture == Architecture.arm ? 'linux-androideabi' : 'linux-android',
    _ => null,
  };
  if (cpu == null || system == null) throw UnsupportedError('no Zig target for $os on $architecture');
  return '$cpu-$system';
}

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final library = code.targetOS.dylibFileName(_library);
    if (input.userDefines.path(_implementationDefine) case final implementation?) {
      final prebuilt = Directory.fromUri(implementation).uri.resolve(library);
      if (!File.fromUri(prebuilt).existsSync()) {
        throw StateError(
          'the `$_implementationDefine` user-define of labwright_rsrc_parse names ${implementation.toFilePath()}, '
          'which holds no $library',
        );
      }
      output.assets.code.add(
        CodeAsset(package: input.packageName, name: _library, linkMode: DynamicLoadingBundled(), file: prebuilt),
      );
      output.dependencies.add(prebuilt);
      return;
    }
    final optimize = input.userDefines[_optimizeDefine] as String? ?? _defaultOptimize;
    if (!_optimizeModes.contains(optimize)) {
      throw ArgumentError.value(optimize, _optimizeDefine, 'not one of ${_optimizeModes.join(', ')}');
    }
    final zig = input.userDefines[_zigDefine] as String? ?? _defaultZig;
    final codec = input.userDefines[_codecDefine] as String?;
    if (codec != null && !_codecs.contains(codec)) {
      throw ArgumentError.value(codec, _codecDefine, 'not one of ${_codecs.join(', ')}');
    }
    final hosted =
        code.targetOS == OS.current && code.targetArchitecture == Architecture.current && code.targetOS != OS.windows;
    final source = Directory.fromUri(input.packageRoot.resolve('native/zig/'));
    final prefix = input.outputDirectory.resolve('zig-out/');
    final arguments = [
      'build',
      _buildStep,
      hosted ? _baselineCpu : '-Dtarget=${_zigTarget(code.targetOS, code.targetArchitecture)}',
      if (codec != null) '-Dcodec=$codec',
      '-Doptimize=$optimize',
      '--prefix',
      prefix.toFilePath(),
      '--cache-dir',
      input.outputDirectoryShared.resolve('zig-cache/').toFilePath(),
    ];
    final ProcessResult result;
    try {
      result = await Process.run(zig, arguments, workingDirectory: source.path);
    } on ProcessException catch (error) {
      throw StateError(
        'labwright_rsrc_parse builds its parser with Zig 0.17.1 and `$zig` did not start (${error.message}). '
        'Put `zig` on PATH, or name the executable in the `$_zigDefine` user-define of this package.',
      );
    }
    if (result.exitCode != 0) {
      throw StateError('`$zig ${arguments.join(' ')}` failed in ${source.path}:\n${result.stdout}\n${result.stderr}');
    }
    final folder = code.targetOS == OS.windows ? 'bin/' : 'lib/';
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: _library,
        linkMode: DynamicLoadingBundled(),
        file: prefix.resolve(folder).resolve(library),
      ),
    );
    output.dependencies.addAll([
      for (final entity in source.listSync(recursive: true))
        if (entity is File && !entity.path.contains('zig-out') && !entity.path.contains('.zig-cache')) entity.uri,
    ]);
  });
}
