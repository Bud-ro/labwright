import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

import 'zig_version.dart';

const _library = 'labwright_rsrc';
const _zigEnvironment = 'ZIG';
const _zigDefine = 'zig';
const _defaultZig = 'zig';
const _source = '../../native/rsrc/';
const _buildDirectory = 'zig/';
const _sourceDirectories = ['zig/src/', 'include/', 'schema/'];
const _buildZon = 'zig/build.zig.zon';
const _buildFiles = ['zig/build.zig', _buildZon, 'zig/exports.map'];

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
    final zig = input.userDefines[_zigDefine] as String? ?? Platform.environment[_zigEnvironment] ?? _defaultZig;
    final source = input.packageRoot.resolve(_source);
    final prefix = input.outputDirectory.resolve('zig-out/');
    final arguments = [
      'build',
      '-Doptimize=ReleaseFast',
      '-Dverify-decode=false',
      '-Dtarget=${_zigTarget(code.targetOS, code.targetArchitecture)}',
      '--prefix',
      prefix.toFilePath(),
      '--cache-dir',
      input.outputDirectoryShared.resolve('zig-cache/').toFilePath(),
    ];
    final working = source.resolve(_buildDirectory).toFilePath();
    final pinned = pinnedZigVersion(File.fromUri(source.resolve(_buildZon)).readAsStringSync());
    if (pinned == null) throw StateError('$_buildZon states no minimum_zig_version');
    final ProcessResult result;
    try {
      final version = await Process.run(zig, ['version']);
      final mismatch = zigVersionMismatch(
        found: '${version.stdout}',
        pinned: pinned,
        path: locateExecutable(zig),
        environment: _zigEnvironment,
        define: _zigDefine,
      );
      if (mismatch != null) throw StateError(mismatch);
      result = await Process.run(zig, arguments, workingDirectory: working);
    } on ProcessException catch (error) {
      throw StateError(
        'labwright_rsrc builds its native library with Zig $pinned and `$zig` did not start (${error.message}). '
        'Put `zig` on PATH, set $_zigEnvironment, or name the executable in the `$_zigDefine` user-define.',
      );
    }
    if (result.exitCode != 0) {
      throw StateError('`$zig ${arguments.join(' ')}` failed in $working:\n${result.stdout}\n${result.stderr}');
    }
    final folder = code.targetOS == OS.windows ? 'bin/' : 'lib/';
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: _library,
        linkMode: DynamicLoadingBundled(),
        file: prefix.resolve(folder).resolve(code.targetOS.dylibFileName(_library)),
      ),
    );
    output.dependencies.addAll([
      for (final file in _buildFiles) source.resolve(file),
      for (final directory in _sourceDirectories)
        for (final entity in Directory.fromUri(source.resolve(directory)).listSync(recursive: true))
          if (entity is File) entity.uri,
    ]);
  });
}
